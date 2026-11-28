--!strict
--[[
	Framework.luau
	The logic behind the public API (see init.luau). It holds the registry, the
	modifiers and the signals, and moves between two states: "not started" and
	"started" (after `init`).

	Everything Roblox-specific comes in through `Dependencies`, so the tests
	can run this file outside Roblox with fakes.

	Order of use:
	  - registerAbility / addModifier / onHit / onRejected work any time,
	    including BEFORE `init` (abilities can also be added later).
	  - `init` starts the server side. Once only.
	  - `request` and the NPC helpers need `init` first.
]]

local Types = require("./Types")
local Registry = require("./Abilities/Registry")
local Config = require("./Config")
local Logger = require("./Core/Logger")
local Modifiers = require("./Core/Modifiers")
local Signal = require("./Core/Signal")
local Client = require("./Net/Client")
local Server = require("./Net/Server")

type AbilityDef = Types.AbilityDef
type Modifier = Types.Modifier
type PartialConfig = Types.PartialConfig
type HitResult = Types.HitResult

export type Dependencies = {
	createServer: (options: Server.Options) -> Server.Server,
	createClient: () -> Client.Client,
	isServer: () -> boolean,
	sink: Logger.Sink, -- where log messages go (warn / print in Roblox)
}

-- The public API: plain functions (no `self`), so you call `StrikeCore.init(...)` with a dot.
export type API = {
	onHit: Signal.Signal<Player, Instance, number>,
	onRejected: Signal.Signal<Player, string>,
	registerAbility: (def: AbilityDef) -> (),
	addModifier: (mod: Modifier) -> (),
	removeModifier: (id: string) -> boolean,
	init: (config: PartialConfig?) -> (),
	isInitialized: () -> boolean,
	request: (player: Player, req: Server.HitRequest) -> HitResult,
	registerNpc: (model: Model) -> number,
	unregisterNpc: (id: number) -> (),
	setInvulnerable: (entityId: number, invulnerable: boolean) -> boolean,
	connectClient: () -> Client.Client,
	shutdown: () -> (),
}

local Framework = {}

function Framework.new(deps: Dependencies): API
	local registry = Registry.new()
	local modifiers = Modifiers.new()
	local logger = Logger.new(deps.sink, false)
	local server: Server.Server? = nil

	-- A game's listener that errors must not break StrikeCore: report it and carry on.
	-- (`logger` is looked up when the error happens, so it picks up the logger made by init.)
	local function reportListenerError(message: string)
		logger:warn("a listener errored: " .. message)
	end

	local onHit = Signal.new(reportListenerError) :: Signal.Signal<Player, Instance, number>
	local onRejected = Signal.new(reportListenerError) :: Signal.Signal<Player, string>

	local function requireServer(what: string): Server.Server
		local current = server
		if current == nil then
			error(string.format("StrikeCore: call StrikeCore.init() on the server before %s", what), 3)
		end
		return current
	end

	local api = {} :: API
	api.onHit = onHit
	api.onRejected = onRejected

	function api.registerAbility(def: AbilityDef)
		registry:register(def)
	end

	function api.addModifier(mod: Modifier)
		modifiers:add(mod)
	end

	function api.removeModifier(id: string): boolean
		return modifiers:remove(id)
	end

	function api.init(partial: PartialConfig?)
		if not deps.isServer() then
			error("StrikeCore: init must be called on the server", 2)
		end
		if server ~= nil then
			error("StrikeCore: init was already called", 2)
		end

		-- Validate the settings first, so a typo fails before anything is created.
		local config = Config.resolve(partial)
		logger = Logger.new(deps.sink, config.debugLogging)

		server = deps.createServer({
			registry = registry,
			modifiers = modifiers,
			config = config,
			logger = logger,
			signals = { onHit = onHit, onRejected = onRejected },
		})
	end

	function api.isInitialized(): boolean
		return server ~= nil
	end

	function api.request(player: Player, req: Server.HitRequest): HitResult
		local current = requireServer("request")
		-- A request that is not even a table is just "bad arguments", handled by the server.
		local raw: any = req
		if type(raw) ~= "table" then
			return current:request(player, nil, nil, nil)
		end
		return current:request(player, raw.abilityId, raw.aimDirection, raw.clientTime)
	end

	function api.registerNpc(model: Model): number
		return requireServer("registerNpc"):registerNpc(model)
	end

	function api.unregisterNpc(id: number)
		requireServer("unregisterNpc"):unregisterNpc(id)
	end

	-- `entityId` is a player's UserId, or the id returned by registerNpc.
	-- Returns false if there is no such fighter right now.
	function api.setInvulnerable(entityId: number, invulnerable: boolean): boolean
		return requireServer("setInvulnerable").combat:setInvulnerable(entityId, invulnerable)
	end

	function api.connectClient(): Client.Client
		if deps.isServer() then
			error("StrikeCore: connectClient must be called on the client", 2)
		end
		return deps.createClient()
	end

	-- Stops the server side (abilities and modifiers are kept). `init` can be called again.
	function api.shutdown()
		local current = server
		if current ~= nil then
			server = nil
			current:destroy()
		end
	end

	return api
end

return Framework
