--!strict
--[[
	RequestHandler.luau
	Everything the server does with ONE request, as pure logic. It never touches
	Roblox directly: the outside world (clock, characters, raycasts, scheduler)
	is passed in as a `World`, so all of it can be tested outside Roblox.
	Net/Server.luau is the thin Roblox layer that supplies the real World.

	The client sends INTENT only: an ability id, an aim direction and a timestamp.
	Anything else a client sends (targets, damage, ...) is never read.

	Checks, in this order (cheap ones first, so spam is dropped early):
	  1. RateLimited    token bucket per player
	  2. BadArgs        wrong types, NaN, huge or zero aim, ...
	  3. Dead           attacker is dead, unknown, or has no character
	  4. UnknownAbility the id is not registered
	  5. StaleRequest   the timestamp is too far from server time
	  6. Cooldown       the ability is still cooling down
	Only when all of those pass is the cooldown started and the ability used.

	Then the SERVER finds the targets itself (World.getTargets), tests each against
	the ability's shape and line of sight, and runs the damage pipeline.
	  - Sphere / Cone hit everything they reach. Ray hits only the closest target.
	  - The attacker never hits themself, and each target is hit at most once.
	  - Dead and invulnerable targets are skipped.
	  - If nobody is hit the request is still "accepted" (the cooldown is spent)
	    with reason "OutOfRange" or "NoLineOfSight".
	  - With a `windup`, the hit is resolved later by the scheduler; the attacker
	    must still be alive then, and positions are re-read at that moment.
]]

local Types = require("../Types")
local Registry = require("../Abilities/Registry")
local CombatState = require("./CombatState")
local Cooldowns = require("./Cooldowns")
local DamagePipeline = require("./DamagePipeline")
local HitValidator = require("./HitValidator")
local Logger = require("./Logger")
local RateLimiter = require("./RateLimiter")

type Vec3 = Types.Vec3
type AbilityDef = Types.AbilityDef
type HitResult = Types.HitResult
type HitInfo = Types.HitInfo
type RejectReason = Types.RejectReason
type DamageContext = Types.DamageContext

local MAX_ABILITY_ID_LENGTH = 64 -- same limit as ability ids in Validate.luau

-- The outside world. In Roblox, Net/Server supplies real versions of these.
export type World = {
	now: () -> number, -- steady clock in seconds (os.clock) for cooldowns and rate limits
	serverTime: () -> number, -- shared clock (workspace:GetServerTimeNow) for the time window
	getOrigin: (attackerId: number) -> Vec3?, -- where the attacker is; nil when they have no character
	getTargets: (attackerId: number) -> { Types.Target }, -- everything that could be hit
	hasLineOfSight: Types.LineOfSightFn,
	schedule: (seconds: number, callback: () -> ()) -> (), -- run `callback` after `seconds`
}

export type Callbacks = {
	onHit: (attackerId: number, victimId: number, damage: number, abilityId: string, killed: boolean) -> (),
	onRejected: (attackerId: number, reason: RejectReason) -> (),
	-- Only for abilities with a windup: the final result, once it resolves.
	onResolved: (attackerId: number, abilityId: string, result: HitResult) -> (),
}

export type Parts = {
	registry: Registry.Registry,
	cooldowns: Cooldowns.Cooldowns,
	rateLimiter: RateLimiter.RateLimiter,
	combat: CombatState.CombatState,
	pipeline: DamagePipeline.DamagePipeline,
	config: Types.Config,
	logger: Logger.Logger,
	world: World,
	callbacks: Callbacks,
}

local RequestHandler = {}
RequestHandler.__index = RequestHandler

export type RequestHandler = typeof(setmetatable(
	{} :: {
		_parts: Parts,
	},
	RequestHandler
))

function RequestHandler.new(parts: Parts): RequestHandler
	return setmetatable({
		_parts = parts,
	}, RequestHandler)
end

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

-- Calls one of the game's callbacks without letting its errors break combat.
local function safeCall(self: RequestHandler, name: string, callback: (...any) -> (), ...: any)
	local ok, err = pcall(callback :: any, ...)
	if not ok then
		self._parts.logger:warn(string.format("%s callback errored: %s", name, tostring(err)))
	end
end

local function reject(self: RequestHandler, attackerId: number, reason: RejectReason): HitResult
	local parts = self._parts
	parts.logger:debug(string.format("request from %d rejected: %s", attackerId, reason))
	safeCall(self, "onRejected", parts.callbacks.onRejected, attackerId, reason)
	return { accepted = false, reason = reason, hits = {} }
end

-- Reads the three fields we care about. Anything wrong -> nil (BadArgs).
local function parse(raw: any): (string?, Vec3?, number?)
	if type(raw) ~= "table" then
		return nil, nil, nil
	end

	local abilityId = raw.abilityId
	if type(abilityId) ~= "string" or abilityId == "" or #abilityId > MAX_ABILITY_ID_LENGTH then
		return nil, nil, nil
	end

	local aim = raw.aim
	if type(aim) ~= "table" or type(aim.x) ~= "number" or type(aim.y) ~= "number" or type(aim.z) ~= "number" then
		return nil, nil, nil
	end

	local clientTime = raw.clientTime
	if type(clientTime) ~= "number" or not isFinite(clientTime) then
		return nil, nil, nil
	end

	return abilityId, { x = aim.x, y = aim.y, z = aim.z }, clientTime
end

type Candidate = { id: number, distance: number }

-- Finds who the ability hits from `origin` along `dir`, applies the damage, reports each hit.
local function resolve(self: RequestHandler, attackerId: number, def: AbilityDef, dir: Vec3, origin: Vec3): HitResult
	local parts = self._parts
	local radius = parts.config.targetRadius

	local valid: { Candidate } = {}
	local seen: { [number]: boolean } = {}
	local blockedBySight = false

	for _, target in parts.world.getTargets(attackerId) do
		if target.id ~= attackerId and not seen[target.id] and parts.combat:blockReason(target.id) == nil then
			seen[target.id] = true
			local ok, why =
				HitValidator.evaluateTarget(def, origin, dir, target.position, radius, parts.world.hasLineOfSight)
			if ok then
				local dx = target.position.x - origin.x
				local dy = target.position.y - origin.y
				local dz = target.position.z - origin.z
				table.insert(valid, { id = target.id, distance = math.sqrt(dx * dx + dy * dy + dz * dz) })
			elseif why == "NoLineOfSight" then
				blockedBySight = true
			end
		end
	end

	-- Closest first (ties by id), so the result never depends on list order.
	table.sort(valid, function(a: Candidate, b: Candidate)
		if a.distance ~= b.distance then
			return a.distance < b.distance
		end
		return a.id < b.id
	end)

	if def.hitShape == "Ray" and #valid > 1 then
		valid = { valid[1] }
	end

	local hits: { HitInfo } = {}
	for _, candidate in valid do
		local ctx: DamageContext = {
			attackerId = attackerId,
			victimId = candidate.id,
			abilityId = def.id,
			tags = def.tags or {},
			baseDamage = def.damage,
		}
		local outcome = parts.pipeline:apply(def.damage, ctx)
		if outcome.result.blocked == nil then
			table.insert(hits, {
				targetId = candidate.id,
				finalDamage = outcome.finalDamage,
				killed = outcome.result.killed,
			})
			safeCall(
				self,
				"onHit",
				parts.callbacks.onHit,
				attackerId,
				candidate.id,
				outcome.finalDamage,
				def.id,
				outcome.result.killed
			)
		end
	end

	local reason: RejectReason? = nil
	if #hits == 0 then
		reason = if blockedBySight then "NoLineOfSight" else "OutOfRange"
	end

	return { accepted = true, reason = reason, hits = hits }
end

-- Called by the scheduler when a windup ends.
local function finishWindup(self: RequestHandler, attackerId: number, def: AbilityDef, dir: Vec3)
	local parts = self._parts

	if not parts.combat:isAlive(attackerId) then
		parts.logger:debug(string.format("windup of '%s' cancelled: %d is no longer alive", def.id, attackerId))
		return
	end

	local origin = parts.world.getOrigin(attackerId)
	if origin == nil then
		parts.logger:debug(string.format("windup of '%s' cancelled: %d has no character", def.id, attackerId))
		return
	end

	local result = resolve(self, attackerId, def, dir, origin)
	safeCall(self, "onResolved", parts.callbacks.onResolved, attackerId, def.id, result)
end

-- Handles one request from `attackerId`. `raw` is the decoded request:
--   { abilityId = string, aim = { x, y, z }, clientTime = number }
-- Never errors, whatever `raw` contains.
function RequestHandler.handle(self: RequestHandler, attackerId: number, raw: any): HitResult
	local parts = self._parts
	local now = parts.world.now()

	if not parts.rateLimiter:tryConsume(attackerId, now) then
		return reject(self, attackerId, "RateLimited")
	end

	local abilityId, aim, clientTime = parse(raw)
	if abilityId == nil or aim == nil or clientTime == nil then
		return reject(self, attackerId, "BadArgs")
	end

	local dir = HitValidator.normalizeAim(aim)
	if dir == nil then
		return reject(self, attackerId, "BadArgs")
	end

	if not parts.combat:isAlive(attackerId) then
		return reject(self, attackerId, "Dead")
	end

	local def = parts.registry:get(abilityId)
	if def == nil then
		return reject(self, attackerId, "UnknownAbility")
	end

	if not HitValidator.isWithinTimeWindow(clientTime, parts.world.serverTime(), parts.config.timeToleranceSeconds) then
		return reject(self, attackerId, "StaleRequest")
	end

	local origin = parts.world.getOrigin(attackerId)
	if origin == nil then
		return reject(self, attackerId, "Dead") -- no character to attack from
	end

	-- Last gate: this also starts the cooldown, so it runs only after everything else passed.
	if not parts.cooldowns:tryUse(attackerId, def.id, def.cooldown, now) then
		return reject(self, attackerId, "Cooldown")
	end

	local windup = def.windup
	if windup ~= nil and windup > 0 then
		parts.world.schedule(windup, function()
			finishWindup(self, attackerId, def, dir)
		end)
		return { accepted = true, reason = nil, hits = {} }
	end

	return resolve(self, attackerId, def, dir, origin)
end

-- Call when a player leaves: forgets their cooldowns, rate limit and combat state.
function RequestHandler.clearPlayer(self: RequestHandler, playerId: number)
	local parts = self._parts
	parts.cooldowns:clearPlayer(playerId)
	parts.rateLimiter:clearPlayer(playerId)
	parts.combat:remove(playerId)
end

return RequestHandler
