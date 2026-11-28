--!strict
--[[
	Server.luau
	The thin layer between Roblox and the pure logic in Core/. It supplies the
	real "World" to RequestHandler:
	  - listens to the Request RemoteEvent and converts its arguments
	  - finds each fighter's character position (players and NPCs)
	  - raycasts for line of sight
	  - copies health between CombatState and the Humanoid
	  - sends feedback to the client and fires the onHit / onRejected signals

	SERVER ONLY. Create exactly one with Server.new (StrikeCore.init does this).

	Health: before every request the server reads each Humanoid's Health, so
	normal Roblox regeneration and other scripts keep working. After a hit, the
	new health is written back to the Humanoid.
	Invulnerability lives in CombatState (`server.combat:setInvulnerable`).

	NPCs: call `server:registerNpc(model)`. The model needs a Humanoid and a
	HumanoidRootPart. NPCs get negative ids (players use their UserId).
]]

local Types = require("../Types")
local Registry = require("../Abilities/Registry")
local CombatState = require("../Core/CombatState")
local Cooldowns = require("../Core/Cooldowns")
local DamagePipeline = require("../Core/DamagePipeline")
local Logger = require("../Core/Logger")
local Modifiers = require("../Core/Modifiers")
local RateLimiter = require("../Core/RateLimiter")
local RequestHandler = require("../Core/RequestHandler")
local Signal = require("../Core/Signal")
local Protocol = require("./Protocol")

type HitResult = Types.HitResult
type Vec3 = Types.Vec3

export type Signals = {
	onHit: Signal.Signal<Player, Instance, number>, -- attacker, victim (its character/model), damage
	onRejected: Signal.Signal<Player, string>, -- player, reason
}

export type Options = {
	registry: Registry.Registry,
	modifiers: Modifiers.Modifiers,
	config: Types.Config,
	logger: Logger.Logger,
	signals: Signals,
}

-- What StrikeCore.request takes. `targetIds` is accepted for convenience but IGNORED:
-- the server always finds the targets itself.
export type HitRequest = {
	abilityId: string,
	aimDirection: Vector3,
	clientTime: number,
	targetIds: { number }?,
}

export type Server = {
	combat: CombatState.CombatState,
	-- Runs one request exactly like a remote would (also sends feedback to the player).
	request: (self: Server, player: Player, abilityId: unknown, aimDirection: unknown, clientTime: unknown) -> HitResult,
	registerNpc: (self: Server, model: Model) -> number,
	unregisterNpc: (self: Server, id: number) -> (),
	destroy: (self: Server) -> (),
}

type Body = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	diedConnection: RBXScriptConnection,
}

local Server = {}

local MAX_ABILITY_ID_LENGTH = 64

local function toVec3(position: Vector3): Vec3
	return { x = position.X, y = position.Y, z = position.Z }
end

function Server.new(options: Options): Server
	-- Looked up here, not at the top of the file, so merely requiring this module
	-- (for example in tests outside Roblox) never touches Roblox services.
	local Players = game:GetService("Players")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Workspace = game:GetService("Workspace")

	local logger = options.logger
	local signals = options.signals

	if ReplicatedStorage:FindFirstChild(Protocol.FolderName) ~= nil then
		error("StrikeCore: the server was already started (" .. Protocol.FolderName .. " already exists)", 2)
	end

	local combat = CombatState.new()
	local bodies: { [number]: Body } = {}
	local players: { [number]: Player } = {}
	local playerConnections: { [number]: { RBXScriptConnection } } = {}
	local serviceConnections: { RBXScriptConnection } = {}
	local nextNpcId = -1

	-- Characters must not block line of sight, so they are excluded from the rays.
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.RespectCanCollide = true
	rayParams.IgnoreWater = true

	local function rebuildRayFilter()
		local models: { Instance } = {}
		for _, body in bodies do
			table.insert(models, body.model)
		end
		rayParams.FilterDescendantsInstances = models
	end

	-- Copies the Humanoid's health into CombatState (regeneration, other scripts, ...).
	local function syncFromHumanoid(id: number)
		local body = bodies[id]
		if body == nil then
			return
		end
		if body.humanoid.Health <= 0 then
			combat:kill(id)
		else
			combat:setHealth(id, body.humanoid.Health)
		end
	end

	-- Copies CombatState's health back to the Humanoid after a hit.
	local function writeToHumanoid(id: number)
		local body = bodies[id]
		if body == nil then
			return
		end
		body.humanoid.Health = combat:getHealth(id) or 0
	end

	local function addBody(id: number, model: Model, humanoid: Humanoid, root: BasePart)
		local old = bodies[id]
		if old ~= nil then
			old.diedConnection:Disconnect()
		end

		local maxHealth = math.max(humanoid.MaxHealth, 1)
		if humanoid.Health > 0 then
			combat:register(id, maxHealth, math.min(humanoid.Health, maxHealth))
		else
			combat:register(id, maxHealth)
			combat:kill(id)
		end

		bodies[id] = {
			model = model,
			humanoid = humanoid,
			root = root,
			diedConnection = humanoid.Died:Connect(function()
				combat:kill(id)
			end),
		}
		rebuildRayFilter()
	end

	local function removeBody(id: number)
		local body = bodies[id]
		if body ~= nil then
			body.diedConnection:Disconnect()
			bodies[id] = nil
		end
		combat:remove(id)
		rebuildRayFilter()
	end

	-- The real world, as the pure RequestHandler sees it ---------------------------

	local feedbackRemote: RemoteEvent

	local world: RequestHandler.World = {
		now = os.clock,

		serverTime = function()
			return Workspace:GetServerTimeNow()
		end,

		getOrigin = function(attackerId)
			syncFromHumanoid(attackerId)
			local body = bodies[attackerId]
			if body == nil or not combat:isAlive(attackerId) then
				return nil
			end
			return toVec3(body.root.Position)
		end,

		getTargets = function(_attackerId)
			local list: { Types.Target } = {}
			for id, body in bodies do
				syncFromHumanoid(id)
				table.insert(list, { id = id, position = toVec3(body.root.Position) })
			end
			return list
		end,

		hasLineOfSight = function(from, to)
			local origin = Vector3.new(from.x, from.y, from.z)
			local direction = Vector3.new(to.x, to.y, to.z) - origin
			if direction.Magnitude < 0.001 then
				return true
			end
			return Workspace:Raycast(origin, direction, rayParams) == nil
		end,

		schedule = function(seconds, callback)
			task.delay(seconds, callback)
		end,
	}

	local callbacks: RequestHandler.Callbacks = {
		onHit = function(attackerId, victimId, damage, _abilityId, _killed)
			writeToHumanoid(victimId)
			local attacker: Player? = players[attackerId]
			local victim: Body? = bodies[victimId]
			if attacker ~= nil and victim ~= nil then
				signals.onHit:Fire(attacker, victim.model, damage)
			end
		end,

		onRejected = function(attackerId, reason)
			local attacker: Player? = players[attackerId]
			if attacker ~= nil then
				signals.onRejected:Fire(attacker, reason)
			end
		end,

		onResolved = function(attackerId, abilityId, result)
			local attacker: Player? = players[attackerId]
			if attacker ~= nil then
				feedbackRemote:FireClient(attacker, Protocol.KindResolved, abilityId, result)
			end
		end,
	}

	local handler = RequestHandler.new({
		registry = options.registry,
		cooldowns = Cooldowns.new(),
		rateLimiter = RateLimiter.new(options.config.rateLimitBurst, options.config.rateLimitRefillPerSecond),
		combat = combat,
		pipeline = DamagePipeline.new(options.modifiers, combat, logger),
		config = options.config,
		logger = logger,
		world = world,
		callbacks = callbacks,
	})

	-- Remotes ----------------------------------------------------------------------

	local folder = Instance.new("Folder")
	folder.Name = Protocol.FolderName

	local requestRemote = Instance.new("RemoteEvent")
	requestRemote.Name = Protocol.RequestName
	requestRemote.Parent = folder

	feedbackRemote = Instance.new("RemoteEvent")
	feedbackRemote.Name = Protocol.FeedbackName
	feedbackRemote.Parent = folder

	folder.Parent = ReplicatedStorage

	-- The object we hand back -------------------------------------------------------

	local self = {} :: Server
	self.combat = combat

	function self.request(_self: Server, player: Player, abilityId: unknown, aimDirection: unknown, clientTime: unknown): HitResult
		-- Roblox types are checked HERE; everything else is checked by RequestHandler.
		local aim: Vec3? = nil
		local rawAim: any = aimDirection
		if typeof(rawAim) == "Vector3" then
			aim = toVec3(rawAim :: Vector3)
		end

		local result = handler:handle(player.UserId, {
			abilityId = abilityId,
			aim = aim,
			clientTime = clientTime,
		})

		-- Do not answer rate-limited spam: that would just send the spammer more traffic.
		if result.reason ~= "RateLimited" then
			local idForFeedback = ""
			local rawId: any = abilityId
			if type(rawId) == "string" and #rawId <= MAX_ABILITY_ID_LENGTH then
				idForFeedback = rawId
			end
			feedbackRemote:FireClient(player, Protocol.KindResult, idForFeedback, result)
		end

		return result
	end

	function self.registerNpc(_self: Server, model: Model): number
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		local root = model:FindFirstChild("HumanoidRootPart")
		if humanoid == nil or root == nil or not root:IsA("BasePart") then
			error("StrikeCore: an NPC model needs a Humanoid and a HumanoidRootPart", 2)
		end

		local id = nextNpcId
		nextNpcId -= 1
		addBody(id, model, humanoid, root)
		return id
	end

	function self.unregisterNpc(_self: Server, id: number)
		if id < 0 then
			removeBody(id)
		end
	end

	-- Players -----------------------------------------------------------------------

	local function trackCharacter(player: Player, character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		local root = character:WaitForChild("HumanoidRootPart", 10)
		if humanoid == nil or not humanoid:IsA("Humanoid") or root == nil or not root:IsA("BasePart") then
			logger:warn(string.format("character of %s has no Humanoid/HumanoidRootPart; they cannot fight", player.Name))
			return
		end
		if player.Character ~= character or players[player.UserId] ~= player then
			return -- they respawned or left while we were waiting
		end
		addBody(player.UserId, character, humanoid, root)
	end

	local function onPlayerAdded(player: Player)
		local id = player.UserId
		players[id] = player

		local connections: { RBXScriptConnection } = {}
		playerConnections[id] = connections

		table.insert(
			connections,
			player.CharacterAdded:Connect(function(character)
				trackCharacter(player, character)
			end)
		)
		table.insert(
			connections,
			player.CharacterRemoving:Connect(function()
				removeBody(id)
			end)
		)

		local existing = player.Character
		if existing ~= nil then
			task.spawn(trackCharacter, player, existing)
		end
	end

	local function onPlayerRemoving(player: Player)
		local id = player.UserId
		local connections = playerConnections[id]
		if connections ~= nil then
			for _, connection in connections do
				connection:Disconnect()
			end
		end
		playerConnections[id] = nil
		players[id] = nil
		removeBody(id)
		handler:clearPlayer(id) -- cooldowns, rate limit and combat state
	end

	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	table.insert(serviceConnections, Players.PlayerAdded:Connect(onPlayerAdded))
	table.insert(serviceConnections, Players.PlayerRemoving:Connect(onPlayerRemoving))

	table.insert(
		serviceConnections,
		requestRemote.OnServerEvent:Connect(function(player: Player, abilityId: any, aimDirection: any, clientTime: any)
			self:request(player, abilityId, aimDirection, clientTime)
		end)
	)

	function self.destroy(_self: Server)
		for _, connection in serviceConnections do
			connection:Disconnect()
		end
		table.clear(serviceConnections)
		for _, connections in playerConnections do
			for _, connection in connections do
				connection:Disconnect()
			end
		end
		table.clear(playerConnections)
		for _, body in bodies do
			body.diedConnection:Disconnect()
		end
		table.clear(bodies)
		folder:Destroy()
	end

	return self
end

return Server
