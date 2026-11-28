--!strict
--[[
	Client.luau
	The client side of StrikeCore. It does exactly two things:
	  1. sends a request (which ability, which direction)
	  2. tells you what the server answered, so you can play animations and effects

	It NEVER decides whether something hit. Show effects when the server says so.
	CLIENT ONLY.

		local client = Client.new()
		client.onResult:Connect(function(abilityId, result)
			if result.accepted then ... else warn(result.reason) end
		end)
		client:request("Slash", camera.CFrame.LookVector)

	onResult   : the immediate answer to every request
	onResolved : the final answer of an ability with a windup (when it lands)
]]

local Types = require("../Types")
local Signal = require("../Core/Signal")
local Protocol = require("./Protocol")

type HitResult = Types.HitResult

export type Client = {
	onResult: Signal.Signal<string, HitResult>,
	onResolved: Signal.Signal<string, HitResult>,
	-- `aimDirection` should be a unit vector (for example the camera's LookVector).
	request: (self: Client, abilityId: string, aimDirection: Vector3) -> (),
	destroy: (self: Client) -> (),
}

local Client = {}

-- Makes sure what the server sent looks like a HitResult before we pass it on.
local function readResult(value: any): HitResult?
	if type(value) ~= "table" or type(value.accepted) ~= "boolean" or type(value.hits) ~= "table" then
		return nil
	end
	return value :: HitResult
end

function Client.new(): Client
	-- Looked up here so requiring this module outside Roblox is harmless.
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Workspace = game:GetService("Workspace")

	local folder = ReplicatedStorage:WaitForChild(Protocol.FolderName, 30)
	if folder == nil then
		error("StrikeCore: the server did not start StrikeCore (no " .. Protocol.FolderName .. " found)", 2)
	end

	local requestRemote = folder:WaitForChild(Protocol.RequestName, 10)
	local feedbackRemote = folder:WaitForChild(Protocol.FeedbackName, 10)
	if requestRemote == nil or not requestRemote:IsA("RemoteEvent") then
		error("StrikeCore: the Request remote is missing", 2)
	end
	if feedbackRemote == nil or not feedbackRemote:IsA("RemoteEvent") then
		error("StrikeCore: the Feedback remote is missing", 2)
	end

	local onResult = Signal.new() :: Signal.Signal<string, HitResult>
	local onResolved = Signal.new() :: Signal.Signal<string, HitResult>

	local connection = feedbackRemote.OnClientEvent:Connect(function(kind: any, abilityId: any, result: any)
		local parsed = readResult(result)
		if type(abilityId) ~= "string" or parsed == nil then
			return
		end
		if kind == Protocol.KindResult then
			onResult:Fire(abilityId, parsed)
		elseif kind == Protocol.KindResolved then
			onResolved:Fire(abilityId, parsed)
		end
	end)

	local self = {} :: Client
	self.onResult = onResult
	self.onResolved = onResolved

	function self.request(_self: Client, abilityId: string, aimDirection: Vector3)
		requestRemote:FireServer(abilityId, aimDirection, Workspace:GetServerTimeNow())
	end

	function self.destroy(_self: Client)
		connection:Disconnect()
		onResult:DisconnectAll()
		onResolved:DisconnectAll()
	end

	return self
end

return Client
