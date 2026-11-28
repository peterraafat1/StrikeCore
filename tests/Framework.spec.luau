--!strict
local Harness = require("./Harness")
local CombatState = require("../src/Core/CombatState")
local Framework = require("../src/Framework")
local Server = require("../src/Net/Server")
local Types = require("../src/Types")

type HitResult = Types.HitResult

local ACCEPTED: HitResult = { accepted = true, reason = nil, hits = {} }

type State = {
	created: number,
	lastOptions: Server.Options?,
	requests: { { player: any, abilityId: any, aim: any, clientTime: any } },
	npcs: { any },
	unregistered: number?,
	destroyed: number,
	clientsCreated: number,
	isServer: boolean,
	log: { string },
	combat: CombatState.CombatState,
}

local function build()
	local state: State = {
		created = 0,
		lastOptions = nil,
		requests = {},
		npcs = {},
		unregistered = nil,
		destroyed = 0,
		clientsCreated = 0,
		isServer = true,
		log = {},
		combat = CombatState.new(),
	}

	local fakeServer = {
		combat = state.combat,
		request = function(_self: any, player: any, abilityId: any, aim: any, clientTime: any): HitResult
			table.insert(state.requests, { player = player, abilityId = abilityId, aim = aim, clientTime = clientTime })
			return ACCEPTED
		end,
		registerNpc = function(_self: any, model: any): number
			table.insert(state.npcs, model)
			return -1
		end,
		unregisterNpc = function(_self: any, id: number)
			state.unregistered = id
		end,
		destroy = function(_self: any)
			state.destroyed += 1
		end,
	}
	local fakeClient = { marker = "client" }

	local api = Framework.new({
		createServer = function(options: Server.Options): Server.Server
			state.created += 1
			state.lastOptions = options
			return fakeServer :: any
		end,
		createClient = function(): any
			state.clientsCreated += 1
			return fakeClient :: any
		end,
		isServer = function()
			return state.isServer
		end,
		sink = function(level: string, message: string)
			table.insert(state.log, level .. ": " .. message)
		end,
	})

	return api, state, fakeClient
end

local function slash(): Types.AbilityDef
	return { id = "Slash", damage = 10, range = 8, cooldown = 1, hitShape = "Ray" }
end

local function options(state: State): Server.Options
	local o = state.lastOptions
	assert(o, "createServer was not called")
	return o
end

return function(t: Harness.Suite)
	t.test("the API exists before init, and nothing is started", function()
		local api = build()
		Harness.expectFalse(api.isInitialized())
		Harness.expectEqual(typeof(api.registerAbility), "function")
		Harness.expectEqual(typeof(api.addModifier), "function")
		Harness.expectEqual(typeof(api.init), "function")
		Harness.expectEqual(typeof(api.request), "function")
		Harness.expectEqual(typeof(api.onHit), "table")
		Harness.expectEqual(typeof(api.onRejected), "table")
	end)

	t.test("abilities registered before init reach the server", function()
		local api, state = build()
		api.registerAbility(slash())
		api.init()
		Harness.expectTrue(options(state).registry:has("Slash"))
	end)

	t.test("abilities can also be registered after init", function()
		local api, state = build()
		api.init()
		api.registerAbility(slash())
		Harness.expectTrue(options(state).registry:has("Slash"))
	end)

	t.test("registerAbility rejects bad and duplicate abilities", function()
		local api = build()
		api.registerAbility(slash())
		Harness.expectThrows(function()
			api.registerAbility(slash())
		end, "already registered")
		Harness.expectThrows(function()
			api.registerAbility({ id = "Bad", damage = -1, range = 5, cooldown = 1, hitShape = "Ray" })
		end, "invalid ability 'Bad'")
	end)

	t.test("modifiers can be added and removed, before and after init", function()
		local api, state = build()
		local function mod(id: string): Types.Modifier
			return {
				id = id,
				priority = 1,
				apply = function(d: number, _ctx: Types.DamageContext)
					return d
				end,
			}
		end
		api.addModifier(mod("before"))
		api.init()
		api.addModifier(mod("after"))
		Harness.expectEqual(options(state).modifiers:count(), 2)
		Harness.expectTrue(api.removeModifier("before"))
		Harness.expectFalse(api.removeModifier("before"))
		Harness.expectEqual(options(state).modifiers:count(), 1)
		Harness.expectThrows(function()
			api.addModifier(mod("after"))
		end, "already added")
	end)

	t.test("init starts the server once, with the resolved config", function()
		local api, state = build()
		api.init({ rateLimitBurst = 4 })
		Harness.expectTrue(api.isInitialized())
		Harness.expectEqual(state.created, 1)
		Harness.expectEqual(options(state).config.rateLimitBurst, 4)
		Harness.expectEqual(options(state).config.timeToleranceSeconds, 0.25)
	end)

	t.test("init without a config uses the defaults", function()
		local api, state = build()
		api.init()
		Harness.expectEqual(options(state).config.rateLimitBurst, 10)
	end)

	t.test("init twice is an error", function()
		local api, state = build()
		api.init()
		Harness.expectThrows(function()
			api.init()
		end, "already called")
		Harness.expectEqual(state.created, 1)
	end)

	t.test("init is server only", function()
		local api, state = build()
		state.isServer = false
		Harness.expectThrows(function()
			api.init()
		end, "on the server")
		Harness.expectEqual(state.created, 0)
		Harness.expectFalse(api.isInitialized())
	end)

	t.test("a bad config fails before anything is created, and init can be retried", function()
		local api, state = build()
		Harness.expectThrows(function()
			api.init({ rateLimitBurst = 0 })
		end, "rateLimitBurst")
		Harness.expectThrows(function()
			api.init({ typo = 1 } :: any)
		end, "unknown config key")
		Harness.expectEqual(state.created, 0)
		Harness.expectFalse(api.isInitialized())
		api.init({ rateLimitBurst = 3 })
		Harness.expectTrue(api.isInitialized())
	end)

	t.test("request before init is an error that mentions init", function()
		local api = build()
		Harness.expectThrows(function()
			api.request("alice" :: any, { abilityId = "Slash", aimDirection = {} :: any, clientTime = 1 })
		end, "init")
	end)

	t.test("request passes the player and the three fields to the server", function()
		local api, state = build()
		api.init()
		local aim = { marker = "aim" }
		local result = api.request("alice" :: any, { abilityId = "Slash", aimDirection = aim :: any, clientTime = 5 })
		Harness.expectEqual(result, ACCEPTED)
		Harness.expectEqual(#state.requests, 1)
		Harness.expectEqual(state.requests[1].player, "alice")
		Harness.expectEqual(state.requests[1].abilityId, "Slash")
		Harness.expectEqual(state.requests[1].aim, aim)
		Harness.expectEqual(state.requests[1].clientTime, 5)
	end)

	t.test("request never forwards a target hint or any extra field", function()
		local api, state = build()
		api.init()
		api.request("alice" :: any, {
			abilityId = "Slash",
			aimDirection = {} :: any,
			clientTime = 5,
			targetIds = { 1, 2, 3 },
			damage = 9999,
		} :: any)
		local sent = state.requests[1]
		-- the fake server only receives the 4 values, nothing else exists to read
		Harness.expectEqual(sent.abilityId, "Slash")
		Harness.expectEqual(sent.clientTime, 5)
	end)

	t.test("a request that is not a table reaches the server as empty arguments", function()
		local api, state = build()
		api.init()
		api.request("alice" :: any, nil :: any)
		api.request("alice" :: any, "Slash" :: any)
		Harness.expectEqual(#state.requests, 2)
		Harness.expectNil(state.requests[1].abilityId)
		Harness.expectNil(state.requests[2].abilityId)
	end)

	t.test("NPC helpers need init and are forwarded to the server", function()
		local api, state = build()
		Harness.expectThrows(function()
			api.registerNpc({} :: any)
		end, "init")
		api.init()
		local model = { marker = "npc" }
		Harness.expectEqual(api.registerNpc(model :: any), -1)
		Harness.expectEqual(state.npcs[1], model)
		api.unregisterNpc(-1)
		Harness.expectEqual(state.unregistered, -1)
	end)

	t.test("setInvulnerable reaches the combat state", function()
		local api, state = build()
		Harness.expectThrows(function()
			api.setInvulnerable(5, true)
		end, "init")
		api.init()
		state.combat:register(5, 100)
		Harness.expectTrue(api.setInvulnerable(5, true))
		Harness.expectTrue(state.combat:isInvulnerable(5))
		Harness.expectTrue(api.setInvulnerable(5, false))
		Harness.expectFalse(state.combat:isInvulnerable(5))
		Harness.expectFalse(api.setInvulnerable(999, true), "unknown fighter")
	end)

	t.test("the server fires the same signals the game connected to", function()
		local api, state = build()
		local seen: { string } = {}
		api.onHit:Connect(function(attacker, victim, damage)
			table.insert(seen, string.format("hit:%s:%s:%d", tostring(attacker), tostring(victim), damage))
		end)
		api.onRejected:Connect(function(player, reason)
			table.insert(seen, string.format("rej:%s:%s", tostring(player), reason))
		end)
		api.init()
		options(state).signals.onHit:Fire("alice" :: any, "bob" :: any, 10)
		options(state).signals.onRejected:Fire("alice" :: any, "Cooldown")
		Harness.expectEqual(table.concat(seen, ","), "hit:alice:bob:10,rej:alice:Cooldown")
	end)

	t.test("a listener that errors is logged and does not stop the others", function()
		local api, state = build()
		local ran = 0
		api.onHit:Connect((function()
			error("game bug")
		end :: any))
		api.onHit:Connect(function()
			ran += 1
		end)
		api.init()
		options(state).signals.onHit:Fire("alice" :: any, "bob" :: any, 10)
		Harness.expectEqual(ran, 1)
		Harness.expectEqual(#state.log, 1)
		Harness.expectTrue(string.find(state.log[1], "warn:", 1, true) ~= nil)
		Harness.expectTrue(string.find(state.log[1], "game bug", 1, true) ~= nil)
	end)

	t.test("listener errors are logged even before init", function()
		local api, state = build()
		api.onRejected:Connect((function()
			error("early bug")
		end :: any))
		api.onRejected:Fire("alice" :: any, "Cooldown")
		Harness.expectEqual(#state.log, 1)
		Harness.expectTrue(string.find(state.log[1], "early bug", 1, true) ~= nil)
	end)

	t.test("debug logging follows the config", function()
		local quiet, quietState = build()
		quiet.init()
		options(quietState).logger:debug("hidden")
		Harness.expectEqual(#quietState.log, 0)

		local loud, loudState = build()
		loud.init({ debugLogging = true })
		options(loudState).logger:debug("shown")
		Harness.expectEqual(loudState.log[1], "debug: shown")
	end)

	t.test("shutdown stops the server, keeps abilities, and allows init again", function()
		local api, state = build()
		api.registerAbility(slash())
		api.init()
		api.shutdown()
		Harness.expectEqual(state.destroyed, 1)
		Harness.expectFalse(api.isInitialized())
		Harness.expectThrows(function()
			api.registerNpc({} :: any)
		end, "init")

		api.init()
		Harness.expectEqual(state.created, 2)
		Harness.expectTrue(options(state).registry:has("Slash"), "abilities survive a shutdown")
	end)

	t.test("shutdown without init does nothing, and twice is harmless", function()
		local api, state = build()
		api.shutdown()
		api.init()
		api.shutdown()
		api.shutdown()
		Harness.expectEqual(state.destroyed, 1)
	end)

	t.test("connectClient is client only", function()
		local api, state, fakeClient = build()
		Harness.expectThrows(function()
			api.connectClient()
		end, "on the client")
		Harness.expectEqual(state.clientsCreated, 0)

		state.isServer = false
		Harness.expectEqual(api.connectClient(), fakeClient :: any)
		Harness.expectEqual(state.clientsCreated, 1)
	end)

	t.test("two frameworks do not share state", function()
		local a = build()
		local b = build()
		a.registerAbility(slash())
		b.registerAbility(slash()) -- would be a duplicate if they shared a registry
	end)
end
