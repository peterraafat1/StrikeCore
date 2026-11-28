--!strict
--[[
	CombatState.luau
	Health and state for every entity that can fight (players and NPCs).

	- Entities are identified by a number (a player's UserId, or any id you
	  choose for NPCs), so this is pure logic that tests can run outside Roblox.
	  Net/Server later copies the health onto the real Humanoid.
	- A dead entity cannot be damaged or healed again. Call `register` again to
	  respawn it (that also resets invulnerability).
	- `killed` is true only for the single hit that takes health to 0.
]]

local Types = require("../Types")

type DamageResult = Types.DamageResult
type BlockReason = "Dead" | "Invulnerable" | "Unknown"

type Entity = {
	health: number,
	maxHealth: number,
	invulnerable: boolean,
}

local CombatState = {}
CombatState.__index = CombatState

export type CombatState = typeof(setmetatable(
	{} :: {
		_entities: { [number]: Entity },
	},
	CombatState
))

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

function CombatState.new(): CombatState
	return setmetatable({
		_entities = {},
	}, CombatState)
end

-- Adds an entity (or respawns it). `health` defaults to `maxHealth`.
function CombatState.register(self: CombatState, entityId: number, maxHealth: number, health: number?)
	if not isFinite(maxHealth) or maxHealth <= 0 then
		error("StrikeCore: maxHealth must be a finite number > 0", 2)
	end
	local startHealth = if health ~= nil then health else maxHealth
	if not isFinite(startHealth) or startHealth <= 0 or startHealth > maxHealth then
		error("StrikeCore: health must be a finite number > 0 and <= maxHealth", 2)
	end

	self._entities[entityId] = {
		health = startHealth,
		maxHealth = maxHealth,
		invulnerable = false,
	}
end

function CombatState.remove(self: CombatState, entityId: number)
	self._entities[entityId] = nil
end

function CombatState.isRegistered(self: CombatState, entityId: number): boolean
	return self._entities[entityId] ~= nil
end

function CombatState.getHealth(self: CombatState, entityId: number): number?
	local entity = self._entities[entityId]
	return if entity then entity.health else nil
end

function CombatState.getMaxHealth(self: CombatState, entityId: number): number?
	local entity = self._entities[entityId]
	return if entity then entity.maxHealth else nil
end

-- Registered and still has health.
function CombatState.isAlive(self: CombatState, entityId: number): boolean
	local entity = self._entities[entityId]
	return entity ~= nil and entity.health > 0
end

-- Returns false if the entity does not exist (nothing was changed).
function CombatState.setInvulnerable(self: CombatState, entityId: number, invulnerable: boolean): boolean
	local entity = self._entities[entityId]
	if entity == nil then
		return false
	end
	entity.invulnerable = invulnerable
	return true
end

function CombatState.isInvulnerable(self: CombatState, entityId: number): boolean
	local entity = self._entities[entityId]
	return entity ~= nil and entity.invulnerable
end

-- Why damage cannot be applied right now, or nil if it can.
function CombatState.blockReason(self: CombatState, entityId: number): BlockReason?
	local entity = self._entities[entityId]
	if entity == nil then
		return "Unknown"
	end
	if entity.health <= 0 then
		return "Dead"
	end
	if entity.invulnerable then
		return "Invulnerable"
	end
	return nil
end

-- Removes health. `amount` must be a finite number >= 0 (zero is allowed);
-- anything else is a programming error, because the DamagePipeline cleans
-- damage before it gets here.
function CombatState.applyDamage(self: CombatState, entityId: number, amount: number): DamageResult
	if not isFinite(amount) or amount < 0 then
		error("StrikeCore: damage amount must be a finite number >= 0", 2)
	end

	local reason = self:blockReason(entityId)
	if reason ~= nil then
		local entity = self._entities[entityId]
		local blockedResult: DamageResult = {
			applied = 0,
			health = if entity then entity.health else 0,
			killed = false,
			blocked = reason :: BlockReason,
		}
		return blockedResult
	end

	local entity = self._entities[entityId]
	local applied = math.min(amount, entity.health)
	entity.health -= applied

	return {
		applied = applied,
		health = entity.health,
		killed = entity.health <= 0 and applied > 0,
		blocked = nil,
	}
end

-- Sets the health directly, for syncing with a Humanoid (regeneration, other scripts, ...).
-- The value is clamped to 0..maxHealth. A dead entity stays dead (use `register` to
-- respawn). Returns false if nothing was changed.
function CombatState.setHealth(self: CombatState, entityId: number, health: number): boolean
	if not isFinite(health) then
		error("StrikeCore: health must be a finite number", 2)
	end

	local entity = self._entities[entityId]
	if entity == nil or entity.health <= 0 then
		return false
	end

	entity.health = math.clamp(health, 0, entity.maxHealth)
	return true
end

-- Kills an entity no matter what (even if invulnerable), e.g. when its Humanoid died.
-- Returns true if it was alive.
function CombatState.kill(self: CombatState, entityId: number): boolean
	local entity = self._entities[entityId]
	if entity == nil or entity.health <= 0 then
		return false
	end

	entity.health = 0
	return true
end

-- Adds health up to the maximum. Returns how much was actually healed.
-- Dead or unknown entities cannot be healed (use `register` to respawn).
function CombatState.heal(self: CombatState, entityId: number, amount: number): number
	if not isFinite(amount) or amount < 0 then
		error("StrikeCore: heal amount must be a finite number >= 0", 2)
	end

	local entity = self._entities[entityId]
	if entity == nil or entity.health <= 0 then
		return 0
	end

	local healed = math.min(amount, entity.maxHealth - entity.health)
	entity.health += healed
	return healed
end

return CombatState
