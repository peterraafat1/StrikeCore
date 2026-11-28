--!strict
local Harness = require("./Harness")
local CombatState = require("../src/Core/CombatState")
local Config = require("../src/Config")
local Cooldowns = require("../src/Core/Cooldowns")
local DamagePipeline = require("../src/Core/DamagePipeline")
local Logger = require("../src/Core/Logger")
local Modifiers = require("../src/Core/Modifiers")
local RateLimiter = require("../src/Core/RateLimiter")
local Registry = require("../src/Abilities/Registry")
local RequestHandler = require("../src/Core/RequestHandler")
local Types = require("../src/Types")

type Vec3 = Types.Vec3
type HitResult = Types.HitResult

local ALICE = 1 -- the attacker, standing at the origin and aiming along +X
local BOB = 2
local CAROL = 3

local function v(x: number, y: number, z: number): Vec3
	return { x = x, y = y, z = z }
end

type State = {
	now: number,
	serverTime: number,
	origin: Vec3?,
	targets: { Types.Target },
	losBlocked: ((to: Vec3) -> boolean)?,
	losCalls: number,
	scheduled: { { seconds: number, callback: () -> () } },
	hits: { string },
	rejected: { string },
	resolved: { HitResult },
	log: { string },
}

type Fixture = {
	handler: RequestHandler.RequestHandler,
	state: State,
	combat: CombatState.CombatState,
	modifiers: Modifiers.Modifiers,
	callbacks: RequestHandler.Callbacks,
}

local function build(configOverrides: { [string]: any }?): Fixture
	local state: State = {
		now = 100,
		serverTime = 100,
		origin = v(0, 0, 0),
		targets = {
			{ id = ALICE, position = v(0, 0, 0) },
			{ id = BOB, position = v(5, 0, 0) },
		},
		losBlocked = nil,
		losCalls = 0,
		scheduled = {},
		hits = {},
		rejected = {},
		resolved = {},
		log = {},
	}

	local registry = Registry.new()
	registry:register({ id = "Slash", damage = 10, range = 8, cooldown = 1, hitShape = "Cone", coneAngle = 90, tags = { "melee" } })
	registry:register({ id = "Bolt", damage = 25, range = 50, cooldown = 2, hitShape = "Ray", requiresLineOfSight = true })
	registry:register({ id = "Slam", damage = 30, range = 6, cooldown = 3, hitShape = "Sphere", windup = 0.5 })

	local config = Config.resolve(configOverrides :: any)
	local combat = CombatState.new()
	combat:register(ALICE, 100)
	combat:register(BOB, 100)
	combat:register(CAROL, 100)

	local logger = Logger.new(function(level: string, message: string)
		table.insert(state.log, level .. ": " .. message)
	end)
	local modifiers = Modifiers.new()

	local callbacks: RequestHandler.Callbacks = {
		onHit = function(attackerId, victimId, damage, abilityId, killed)
			table.insert(state.hits, string.format("%d>%d:%s:%d:%s", attackerId, victimId, abilityId, damage, tostring(killed)))
		end,
		onRejected = function(attackerId, reason)
			table.insert(state.rejected, attackerId .. ":" .. reason)
		end,
		onResolved = function(_attackerId, _abilityId, result)
			table.insert(state.resolved, result)
		end,
	}

	local world: RequestHandler.World = {
		now = function()
			return state.now
		end,
		serverTime = function()
			return state.serverTime
		end,
		getOrigin = function(_attackerId)
			return state.origin
		end,
		getTargets = function(_attackerId)
			return state.targets
		end,
		hasLineOfSight = function(_from, to)
			state.losCalls += 1
			local blocked = state.losBlocked
			return not (blocked ~= nil and blocked(to))
		end,
		schedule = function(seconds, callback)
			table.insert(state.scheduled, { seconds = seconds, callback = callback })
		end,
	}

	local handler = RequestHandler.new({
		registry = registry,
		cooldowns = Cooldowns.new(),
		rateLimiter = RateLimiter.new(config.rateLimitBurst, config.rateLimitRefillPerSecond),
		combat = combat,
		pipeline = DamagePipeline.new(modifiers, combat, logger),
		config = config,
		logger = logger,
		world = world,
		callbacks = callbacks,
	})

	return { handler = handler, state = state, combat = combat, modifiers = modifiers, callbacks = callbacks }
end

-- A valid request; `overrides` replaces fields (use `false` to remove one).
local function request(f: Fixture, overrides: { [string]: any }?, attackerId: number?): HitResult
	local raw: { [string]: any } = {
		abilityId = "Slash",
		aim = v(1, 0, 0),
		clientTime = f.state.serverTime,
	}
	if overrides then
		for key, value in overrides do
			raw[key] = if value == false then nil else value
		end
	end
	return f.handler:handle(attackerId or ALICE, raw)
end

local function health(f: Fixture, id: number): number
	return f.combat:getHealth(id) or -1
end

return function(t: Harness.Suite)
	-- A request that works ---------------------------------------------------

	t.test("a valid Slash hits the target in front", function()
		local f = build()
		local result = request(f)
		Harness.expectTrue(result.accepted)
		Harness.expectNil(result.reason)
		Harness.expectEqual(#result.hits, 1)
		Harness.expectEqual(result.hits[1].targetId, BOB)
		Harness.expectEqual(result.hits[1].finalDamage, 10)
		Harness.expectFalse(result.hits[1].killed)
		Harness.expectEqual(health(f, BOB), 90)
		Harness.expectEqual(health(f, ALICE), 100)
		Harness.expectEqual(f.state.hits[1], "1>2:Slash:10:false")
		Harness.expectEqual(#f.state.rejected, 0)
	end)

	t.test("modifiers change the damage that is applied", function()
		local f = build()
		f.modifiers:add({
			id = "crit",
			priority = 1,
			apply = function(d: number, _ctx: Types.DamageContext)
				return d * 2
			end,
		})
		local result = request(f)
		Harness.expectEqual(result.hits[1].finalDamage, 20)
		Harness.expectEqual(health(f, BOB), 80)
	end)

	t.test("a killing blow is reported", function()
		local f = build()
		f.combat:register(BOB, 100, 5)
		local result = request(f)
		Harness.expectTrue(result.hits[1].killed)
		Harness.expectFalse(f.combat:isAlive(BOB))
		Harness.expectEqual(f.state.hits[1], "1>2:Slash:10:true")
	end)

	-- BadArgs ------------------------------------------------------------------

	t.test("BadArgs: a request that is not a table", function()
		local f = build()
		local inputs: { any } = { "Slash", 5, true, false }
		for _, raw in inputs do
			local result = f.handler:handle(ALICE, raw)
			Harness.expectFalse(result.accepted)
			Harness.expectEqual(result.reason, "BadArgs")
		end
		Harness.expectEqual(f.handler:handle(ALICE, nil).reason, "BadArgs")
	end)

	t.test("BadArgs: a bad ability id", function()
		local f = build()
		local ids: { any } = { 42, "", string.rep("a", 65), true }
		for _, id in ids do
			Harness.expectEqual(request(f, { abilityId = id }).reason, "BadArgs")
		end
		Harness.expectEqual(request(f, { abilityId = false }).reason, "BadArgs")
	end)

	t.test("BadArgs: a bad aim", function()
		local f = build()
		Harness.expectEqual(request(f, { aim = false }).reason, "BadArgs")
		Harness.expectEqual(request(f, { aim = "forward" }).reason, "BadArgs")
		Harness.expectEqual(request(f, { aim = { x = 1, y = 0 } }).reason, "BadArgs")
		Harness.expectEqual(request(f, { aim = { x = "1", y = 0, z = 0 } }).reason, "BadArgs")
		Harness.expectEqual(request(f, { aim = v(0 / 0, 0, 0) }).reason, "BadArgs")
		Harness.expectEqual(request(f, { aim = v(math.huge, 0, 0) }).reason, "BadArgs")
		Harness.expectEqual(request(f, { aim = v(1e9, 0, 0) }).reason, "BadArgs")
		Harness.expectEqual(request(f, { aim = v(0, 0, 0) }).reason, "BadArgs")
	end)

	t.test("BadArgs: a bad timestamp", function()
		local f = build()
		Harness.expectEqual(request(f, { clientTime = false }).reason, "BadArgs")
		Harness.expectEqual(request(f, { clientTime = "now" }).reason, "BadArgs")
		Harness.expectEqual(request(f, { clientTime = 0 / 0 }).reason, "BadArgs")
		Harness.expectEqual(request(f, { clientTime = math.huge }).reason, "BadArgs")
	end)

	t.test("bad requests change nothing: no damage, no cooldown", function()
		local f = build()
		request(f, { abilityId = 42 })
		request(f, { aim = v(0, 0, 0) })
		Harness.expectEqual(health(f, BOB), 100)
		-- the real request right after still works (no cooldown was spent)
		Harness.expectTrue(request(f).accepted)
	end)

	-- RateLimited -----------------------------------------------------------------

	t.test("RateLimited: spam is dropped after the burst", function()
		local f = build({ rateLimitBurst = 3, rateLimitRefillPerSecond = 1 })
		-- Bolt needs line of sight and a long cooldown; use bad requests to isolate the limiter
		for _ = 1, 3 do
			Harness.expectEqual(request(f, { abilityId = 42 }).reason, "BadArgs")
		end
		local result = request(f, { abilityId = 42 })
		Harness.expectFalse(result.accepted)
		Harness.expectEqual(result.reason, "RateLimited")
	end)

	t.test("RateLimited: garbage costs tokens, so it cannot be used to spam for free", function()
		local f = build({ rateLimitBurst = 2, rateLimitRefillPerSecond = 1 })
		request(f, { abilityId = 42 })
		request(f, { abilityId = 42 })
		Harness.expectEqual(request(f).reason, "RateLimited")
	end)

	t.test("RateLimited: tokens come back over time", function()
		local f = build({ rateLimitBurst = 1, rateLimitRefillPerSecond = 1 })
		Harness.expectTrue(request(f).accepted)
		Harness.expectEqual(request(f).reason, "RateLimited")
		f.state.now += 1
		f.state.serverTime += 1
		Harness.expectTrue(request(f).accepted)
	end)

	t.test("RateLimited: players are limited separately", function()
		local f = build({ rateLimitBurst = 1, rateLimitRefillPerSecond = 1 })
		Harness.expectTrue(request(f, nil, ALICE).accepted)
		Harness.expectEqual(request(f, nil, ALICE).reason, "RateLimited")
		Harness.expectTrue(request(f, nil, CAROL).accepted)
	end)

	-- Dead ------------------------------------------------------------------------

	t.test("Dead: a dead attacker cannot attack", function()
		local f = build()
		f.combat:applyDamage(ALICE, 100)
		local result = request(f)
		Harness.expectFalse(result.accepted)
		Harness.expectEqual(result.reason, "Dead")
		Harness.expectEqual(health(f, BOB), 100)
	end)

	t.test("Dead: an attacker the server does not know cannot attack", function()
		local f = build()
		Harness.expectEqual(request(f, nil, 999).reason, "Dead")
	end)

	t.test("Dead: an attacker without a character cannot attack, and no cooldown starts", function()
		local f = build()
		f.state.origin = nil
		Harness.expectEqual(request(f).reason, "Dead")
		f.state.origin = v(0, 0, 0)
		Harness.expectTrue(request(f).accepted)
	end)

	-- UnknownAbility -------------------------------------------------------------------

	t.test("UnknownAbility: the id is not registered", function()
		local f = build()
		local result = request(f, { abilityId = "Fireball" })
		Harness.expectFalse(result.accepted)
		Harness.expectEqual(result.reason, "UnknownAbility")
		Harness.expectEqual(#result.hits, 0)
	end)

	-- StaleRequest -----------------------------------------------------------------------

	t.test("StaleRequest: old and future timestamps are rejected", function()
		local f = build() -- tolerance 0.25 s
		Harness.expectEqual(request(f, { clientTime = 99 }).reason, "StaleRequest")
		Harness.expectEqual(request(f, { clientTime = 101 }).reason, "StaleRequest")
		Harness.expectEqual(health(f, BOB), 100)
	end)

	t.test("StaleRequest: a timestamp inside the tolerance is accepted", function()
		local f = build()
		Harness.expectTrue(request(f, { clientTime = 99.75 }).accepted)
	end)

	t.test("StaleRequest: the tolerance comes from the config", function()
		local f = build({ timeToleranceSeconds = 2 })
		Harness.expectTrue(request(f, { clientTime = 98.5 }).accepted)
	end)

	t.test("StaleRequest: a stale request starts no cooldown", function()
		local f = build()
		request(f, { clientTime = 50 })
		Harness.expectTrue(request(f).accepted)
	end)

	-- Cooldown --------------------------------------------------------------------------------

	t.test("Cooldown: a second request inside the cooldown is rejected", function()
		local f = build()
		Harness.expectTrue(request(f).accepted)
		local result = request(f)
		Harness.expectFalse(result.accepted)
		Harness.expectEqual(result.reason, "Cooldown")
		Harness.expectEqual(health(f, BOB), 90, "the blocked request did no damage")
	end)

	t.test("Cooldown: the ability works again when the cooldown ends", function()
		local f = build() -- Slash: 1 second
		request(f)
		f.state.now += 0.5
		f.state.serverTime += 0.5
		Harness.expectEqual(request(f).reason, "Cooldown")
		f.state.now += 0.5
		f.state.serverTime += 0.5
		Harness.expectTrue(request(f).accepted)
		Harness.expectEqual(health(f, BOB), 80)
	end)

	t.test("Cooldown: abilities and players have separate cooldowns", function()
		local f = build()
		request(f) -- Alice's Slash
		Harness.expectTrue(request(f, { abilityId = "Bolt" }).accepted)
		Harness.expectTrue(request(f, nil, CAROL).accepted)
	end)

	-- Misses (accepted, nobody hit) ------------------------------------------------------------

	t.test("OutOfRange: a target too far away is not hit, and the cooldown is spent", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(30, 0, 0) } }
		local result = request(f)
		Harness.expectTrue(result.accepted)
		Harness.expectEqual(result.reason, "OutOfRange")
		Harness.expectEqual(#result.hits, 0)
		Harness.expectEqual(health(f, BOB), 100)
		Harness.expectEqual(request(f).reason, "Cooldown")
	end)

	t.test("OutOfRange: nothing around at all", function()
		local f = build()
		f.state.targets = {}
		local result = request(f)
		Harness.expectTrue(result.accepted)
		Harness.expectEqual(result.reason, "OutOfRange")
	end)

	t.test("Cone: a target behind the attacker is not hit", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(-5, 0, 0) } }
		local result = request(f)
		Harness.expectEqual(#result.hits, 0)
		Harness.expectEqual(health(f, BOB), 100)
	end)

	t.test("the aim direction decides who is hit", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(5, 0, 0) }, { id = CAROL, position = v(0, 0, 5) } }
		local result = request(f, { aim = v(0, 0, 1) })
		Harness.expectEqual(#result.hits, 1)
		Harness.expectEqual(result.hits[1].targetId, CAROL)
	end)

	t.test("NoLineOfSight: a wall in the way blocks a Bolt", function()
		local f = build()
		f.state.losBlocked = function(_to)
			return true
		end
		local result = request(f, { abilityId = "Bolt" })
		Harness.expectTrue(result.accepted)
		Harness.expectEqual(result.reason, "NoLineOfSight")
		Harness.expectEqual(#result.hits, 0)
		Harness.expectEqual(health(f, BOB), 100)
	end)

	t.test("a Bolt with a clear view hits", function()
		local f = build()
		local result = request(f, { abilityId = "Bolt" })
		Harness.expectEqual(#result.hits, 1)
		Harness.expectEqual(result.hits[1].finalDamage, 25)
		Harness.expectEqual(health(f, BOB), 75)
	end)

	t.test("line of sight is not checked for abilities that do not need it", function()
		local f = build()
		f.state.losBlocked = function(_to)
			return true
		end
		Harness.expectEqual(#request(f).hits, 1) -- Slash does not require line of sight
		Harness.expectEqual(f.state.losCalls, 0)
	end)

	-- Ray hits only the closest -------------------------------------------------------------------

	t.test("Ray: only the closest target in line is hit", function()
		local f = build()
		f.state.targets = { { id = CAROL, position = v(20, 0, 0) }, { id = BOB, position = v(5, 0, 0) } }
		local result = request(f, { abilityId = "Bolt" })
		Harness.expectEqual(#result.hits, 1)
		Harness.expectEqual(result.hits[1].targetId, BOB)
		Harness.expectEqual(health(f, CAROL), 100)
	end)

	t.test("Ray: the closest target that can actually be seen is hit", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(5, 0, 0) }, { id = CAROL, position = v(20, 0, 0) } }
		f.state.losBlocked = function(to)
			return to.x == 5
		end
		local result = request(f, { abilityId = "Bolt" })
		Harness.expectEqual(#result.hits, 1)
		Harness.expectEqual(result.hits[1].targetId, CAROL)
	end)

	-- Who can be hit ---------------------------------------------------------------------------------

	t.test("Sphere: hits everyone in range, in every direction", function()
		local f = build()
		f.state.targets = {
			{ id = BOB, position = v(-4, 0, 0) },
			{ id = CAROL, position = v(0, 0, 3) },
		}
		local result = request(f, { abilityId = "Slam" })
		f.state.scheduled[1].callback()
		local final = f.state.resolved[1]
		Harness.expectEqual(#final.hits, 2)
		Harness.expectEqual(health(f, BOB), 70)
		Harness.expectEqual(health(f, CAROL), 70)
		Harness.expectTrue(result.accepted)
	end)

	t.test("the attacker never hits themself", function()
		local f = build()
		f.state.targets = { { id = ALICE, position = v(0, 0, 0) } }
		local result = request(f)
		Harness.expectEqual(#result.hits, 0)
		Harness.expectEqual(health(f, ALICE), 100)
	end)

	t.test("a target listed twice is hit only once", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(5, 0, 0) }, { id = BOB, position = v(5, 0, 0) } }
		local result = request(f)
		Harness.expectEqual(#result.hits, 1)
		Harness.expectEqual(health(f, BOB), 90)
	end)

	t.test("dead and invulnerable targets are skipped, without a raycast", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(5, 0, 0) }, { id = CAROL, position = v(6, 0, 0) } }
		f.combat:applyDamage(BOB, 100)
		f.combat:setInvulnerable(CAROL, true)
		local result = request(f, { abilityId = "Bolt" })
		Harness.expectEqual(#result.hits, 0)
		Harness.expectEqual(result.reason, "OutOfRange")
		Harness.expectEqual(health(f, CAROL), 100)
		Harness.expectEqual(f.state.losCalls, 0)
	end)

	-- Cheating: the client cannot choose targets or damage -----------------------------------------------

	t.test("a client-supplied target hint is ignored", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(5, 0, 0) }, { id = CAROL, position = v(40, 0, 0) } }
		-- claims to hit Carol, who is far out of range
		local result = request(f, { targetIds = { CAROL } })
		Harness.expectEqual(#result.hits, 1)
		Harness.expectEqual(result.hits[1].targetId, BOB)
		Harness.expectEqual(health(f, CAROL), 100)
	end)

	t.test("a hint cannot hit someone who is out of range", function()
		local f = build()
		f.state.targets = { { id = CAROL, position = v(40, 0, 0) } }
		local result = request(f, { targetIds = { CAROL, BOB, 999 } })
		Harness.expectEqual(#result.hits, 0)
		Harness.expectEqual(health(f, CAROL), 100)
	end)

	t.test("a client-supplied damage value is ignored", function()
		local f = build()
		local result = request(f, { damage = 9999, finalDamage = 9999, baseDamage = 9999, origin = v(5, 0, 0) })
		Harness.expectEqual(result.hits[1].finalDamage, 10)
		Harness.expectEqual(health(f, BOB), 90)
	end)

	t.test("a client-supplied origin is ignored: the server uses its own", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(40, 0, 0) } }
		-- the client claims to stand next to Bob
		local result = request(f, { origin = v(39, 0, 0), position = v(39, 0, 0) })
		Harness.expectEqual(#result.hits, 0)
		Harness.expectEqual(health(f, BOB), 100)
	end)

	-- Windup ---------------------------------------------------------------------------------------------

	t.test("Windup: the request is accepted at once, the hit comes later", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(3, 0, 0) } }
		local result = request(f, { abilityId = "Slam" })
		Harness.expectTrue(result.accepted)
		Harness.expectEqual(#result.hits, 0)
		Harness.expectEqual(health(f, BOB), 100)
		Harness.expectEqual(#f.state.scheduled, 1)
		Harness.expectEqual(f.state.scheduled[1].seconds, 0.5)

		f.state.scheduled[1].callback()
		Harness.expectEqual(health(f, BOB), 70)
		Harness.expectEqual(f.state.hits[1], "1>2:Slam:30:false")
		Harness.expectEqual(#f.state.resolved, 1)
		Harness.expectEqual(f.state.resolved[1].hits[1].targetId, BOB)
	end)

	t.test("Windup: the cooldown starts at the request, not at the hit", function()
		local f = build()
		request(f, { abilityId = "Slam" })
		Harness.expectEqual(request(f, { abilityId = "Slam" }).reason, "Cooldown")
		Harness.expectEqual(#f.state.scheduled, 1)
	end)

	t.test("Windup: a target that walks away before the hit is missed", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(3, 0, 0) } }
		request(f, { abilityId = "Slam" })
		f.state.targets = { { id = BOB, position = v(30, 0, 0) } }
		f.state.scheduled[1].callback()
		Harness.expectEqual(health(f, BOB), 100)
		Harness.expectEqual(f.state.resolved[1].reason, "OutOfRange")
	end)

	t.test("Windup: the hit is cancelled if the attacker dies first", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(3, 0, 0) } }
		request(f, { abilityId = "Slam" })
		f.combat:applyDamage(ALICE, 100)
		f.state.scheduled[1].callback()
		Harness.expectEqual(health(f, BOB), 100)
		Harness.expectEqual(#f.state.resolved, 0)
	end)

	t.test("Windup: the hit is cancelled if the attacker has no character any more", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(3, 0, 0) } }
		request(f, { abilityId = "Slam" })
		f.state.origin = nil
		f.state.scheduled[1].callback()
		Harness.expectEqual(health(f, BOB), 100)
		Harness.expectEqual(#f.state.resolved, 0)
	end)

	t.test("Windup: the attacker's position is read again when the hit lands", function()
		local f = build()
		f.state.targets = { { id = BOB, position = v(20, 0, 0) } }
		request(f, { abilityId = "Slam" }) -- Bob is out of range now
		f.state.origin = v(18, 0, 0) -- the attacker walked next to him during the windup
		f.state.scheduled[1].callback()
		Harness.expectEqual(health(f, BOB), 70)
	end)

	-- Callbacks ---------------------------------------------------------------------------------------------

	t.test("onRejected fires for every rejection with the reason", function()
		local f = build()
		request(f, { abilityId = 42 })
		request(f, { abilityId = "Fireball" })
		request(f)
		request(f)
		Harness.expectEqual(table.concat(f.state.rejected, ","), "1:BadArgs,1:UnknownAbility,1:Cooldown")
	end)

	t.test("onRejected does not fire for accepted requests, even when nobody is hit", function()
		local f = build()
		f.state.targets = {}
		request(f)
		Harness.expectEqual(#f.state.rejected, 0)
	end)

	t.test("a callback that errors is logged and does not break the request", function()
		local f = build()
		f.callbacks.onHit = (function()
			error("game bug")
		end :: any)
		f.callbacks.onRejected = (function()
			error("another bug")
		end :: any)
		local result = request(f)
		Harness.expectTrue(result.accepted)
		Harness.expectEqual(#result.hits, 1)
		Harness.expectEqual(health(f, BOB), 90)
		request(f) -- Cooldown -> onRejected throws
		local warnings = 0
		for _, line in f.state.log do
			if string.find(line, "warn:", 1, true) then
				warnings += 1
			end
		end
		Harness.expectEqual(warnings, 2)
	end)

	-- Cleanup -------------------------------------------------------------------------------------------------

	t.test("clearPlayer forgets cooldowns, the rate limit and the combat state", function()
		local f = build({ rateLimitBurst = 2, rateLimitRefillPerSecond = 1 })
		Harness.expectTrue(request(f).accepted)
		Harness.expectEqual(request(f).reason, "Cooldown")
		Harness.expectEqual(request(f).reason, "RateLimited")

		f.handler:clearPlayer(ALICE)
		Harness.expectFalse(f.combat:isRegistered(ALICE))
		f.combat:register(ALICE, 100) -- respawn
		Harness.expectTrue(request(f).accepted)
	end)

	t.test("handle never errors, whatever it is given", function()
		local f = build()
		local garbage: { any } = {
			{},
			{ abilityId = {} },
			{ abilityId = "Slash", aim = {} },
			{ abilityId = "Slash", aim = { x = 1, y = 1, z = 1 }, clientTime = {} },
			{ abilityId = "Slash", aim = { x = 1e308, y = 1e308, z = 1e308 }, clientTime = 100 },
			setmetatable({}, { __index = function() return nil end }),
		}
		for _, raw in garbage do
			local ok, result = pcall(function()
				return f.handler:handle(BOB, raw)
			end)
			Harness.expectTrue(ok, "handle must not throw")
			Harness.expectFalse((result :: HitResult).accepted)
		end
	end)
end
