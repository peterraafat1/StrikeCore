--!strict
--[[
	StrikeCore
	A server-authoritative combat framework for Roblox.
	The client sends intent (ability + aim). The server decides everything else.

	SERVER
		local StrikeCore = require(path.to.StrikeCore)

		StrikeCore.registerAbility({
			id = "Slash",
			damage = 15,
			range = 8,
			cooldown = 0.8,
			hitShape = "Cone",
			coneAngle = 90,
		})

		StrikeCore.onHit:Connect(function(attacker, victim, damage) end)
		StrikeCore.onRejected:Connect(function(player, reason) end)

		StrikeCore.init()  -- starts listening for requests

	CLIENT
		local StrikeCore = require(path.to.StrikeCore)
		local client = StrikeCore.connectClient()
		client.onResult:Connect(function(abilityId, result) end)
		client:request("Slash", camera.CFrame.LookVector)

	More: README.md and docs/API.md.
]]

local Framework = require("@self/Framework")
local Types = require("@self/Types")
local Client = require("@self/Net/Client")
local Server = require("@self/Net/Server")

export type AbilityDef = Types.AbilityDef
export type HitShape = Types.HitShape
export type Modifier = Types.Modifier
export type DamageContext = Types.DamageContext
export type PartialConfig = Types.PartialConfig
export type Config = Types.Config
export type HitResult = Types.HitResult
export type HitInfo = Types.HitInfo
export type RejectReason = Types.RejectReason
export type HitRequest = Server.HitRequest

return Framework.new({
	createServer = Server.new,
	createClient = Client.new,
	isServer = function()
		return game:GetService("RunService"):IsServer()
	end,
	sink = function(level: string, message: string)
		if level == "warn" then
			warn("[StrikeCore] " .. message)
		else
			print("[StrikeCore] [" .. level .. "] " .. message)
		end
	end,
})
