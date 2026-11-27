--!strict
--[[
	DamagePipeline.luau
	Turns an ability's base damage into the damage that is really applied.

	Steps, in order:
	  1. Start from the ability's base damage (must be a finite number >= 0).
	  2. Run every modifier in priority order (see Modifiers.luau).
	     After each one the damage is clamped to >= 0, so damage is never negative
	     at any point and a later modifier cannot "use up" a negative number.
	  3. Apply the result to the victim's health (see CombatState.luau).

	When a modifier misbehaves (throws an error, or returns something that is not
	a finite number) the pipeline LOGS it and SKIPS THAT MODIFIER ONLY. The hit
	still lands with the damage from the base value and the other modifiers, so one
	broken modifier cannot switch combat off, and a cheater cannot use a crash to
	dodge damage.

	Modifiers get a read-only copy of the context, so they cannot tamper with it.
	Modifiers must not yield.
]]

local Types = require("../Types")
local CombatState = require("./CombatState")
local Logger = require("./Logger")
local Modifiers = require("./Modifiers")

type DamageContext = Types.DamageContext
type DamageResult = Types.DamageResult

local DamagePipeline = {}
DamagePipeline.__index = DamagePipeline

export type Outcome = {
	finalDamage: number, -- damage after all modifiers (0 if the victim could not be hit)
	result: DamageResult, -- what happened to the victim's health
}

export type DamagePipeline = typeof(setmetatable(
	{} :: {
		_modifiers: Modifiers.Modifiers,
		_combat: CombatState.CombatState,
		_logger: Logger.Logger,
	},
	DamagePipeline
))

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

function DamagePipeline.new(
	modifiers: Modifiers.Modifiers,
	combat: CombatState.CombatState,
	logger: Logger.Logger
): DamagePipeline
	return setmetatable({
		_modifiers = modifiers,
		_combat = combat,
		_logger = logger,
	}, DamagePipeline)
end

local function checkBaseDamage(baseDamage: number)
	if not isFinite(baseDamage) or baseDamage < 0 then
		error("StrikeCore: base damage must be a finite number >= 0", 3)
	end
end

-- A read-only copy of the context to hand to modifiers.
local function frozenContext(ctx: DamageContext): DamageContext
	return (
		table.freeze({
			attackerId = ctx.attackerId,
			victimId = ctx.victimId,
			abilityId = ctx.abilityId,
			tags = table.freeze(table.clone(ctx.tags)),
			baseDamage = ctx.baseDamage,
		}) :: any
	) :: DamageContext
end

-- Runs the modifiers and returns the final damage. Does not touch health.
function DamagePipeline.calculate(self: DamagePipeline, baseDamage: number, ctx: DamageContext): number
	checkBaseDamage(baseDamage)

	local safeCtx = frozenContext(ctx)
	local damage = baseDamage

	for _, modifier in self._modifiers:list() do
		local ok, result = pcall(modifier.apply, damage, safeCtx)
		if not ok then
			self._logger:warn(string.format("modifier '%s' errored and was skipped: %s", modifier.id, tostring(result)))
		elseif type(result) ~= "number" or not isFinite(result) then
			self._logger:warn(
				string.format(
					"modifier '%s' returned an invalid value (%s) and was skipped",
					modifier.id,
					tostring(result)
				)
			)
		else
			damage = math.max(0, result)
		end
	end

	return damage
end

-- Calculates the damage and applies it to the victim in `ctx.victimId`.
-- If the victim cannot be hit (unknown, dead or invulnerable) the modifiers are
-- not run at all, nothing changes, and `result.blocked` says why.
function DamagePipeline.apply(self: DamagePipeline, baseDamage: number, ctx: DamageContext): Outcome
	checkBaseDamage(baseDamage)

	if self._combat:blockReason(ctx.victimId) ~= nil then
		return {
			finalDamage = 0,
			result = self._combat:applyDamage(ctx.victimId, 0),
		}
	end

	local finalDamage = self:calculate(baseDamage, ctx)
	return {
		finalDamage = finalDamage,
		result = self._combat:applyDamage(ctx.victimId, finalDamage),
	}
end

return DamagePipeline
