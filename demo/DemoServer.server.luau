--!strict
--[[
	DemoServer
	Everything a game needs on the SERVER to use StrikeCore:
	  1. register abilities (data)
	  2. optionally add damage modifiers
	  3. connect to onHit / onRejected
	  4. call StrikeCore.init()
	The rest of this file just spawns practice dummies for the demo.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local StrikeCore = require(ReplicatedStorage:WaitForChild("StrikeCore"))
local shared = ReplicatedStorage:WaitForChild("DemoShared")
local Arena = require(shared:WaitForChild("Arena"))
local ExampleAbilities = require(shared:WaitForChild("ExampleAbilities"))

-- 1. Abilities -------------------------------------------------------------------
for _, definition in ExampleAbilities do
	StrikeCore.registerAbility(definition)
end

-- 2. A damage modifier ------------------------------------------------------------
-- Dummies wear armor: they take 20% less damage. Lower priority runs first.
-- (NPC ids are negative; players use their UserId.)
StrikeCore.addModifier({
	id = "DummyArmor",
	priority = 10,
	apply = function(damage, context)
		if context.victimId < 0 then
			return damage * 0.8
		end
		return damage
	end,
})

-- 3. Events -------------------------------------------------------------------------
StrikeCore.onHit:Connect(function(attacker, victim, damage)
	print(string.format("[Demo] %s hit %s for %.0f", attacker.Name, victim.Name, damage))
end)

StrikeCore.onRejected:Connect(function(player, reason)
	print(string.format("[Demo] request from %s rejected: %s", player.Name, reason))
end)

-- 4. Start ---------------------------------------------------------------------------
StrikeCore.init({
	debugLogging = false, -- set to true to see every rejection in the Output window
})

-- Practice dummies ---------------------------------------------------------------------
local function createDummy(spec: Arena.BotSpec): Model
	local model = Instance.new("Model")
	model.Name = spec.name

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 5, 2)
	root.Position = spec.position
	root.Anchored = true
	root.Color = spec.color
	root.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = 100
	humanoid.Health = 100
	humanoid.RequiresNeck = false -- this dummy has no head, so it must not die for lacking a neck
	humanoid.BreakJointsOnDeath = false
	humanoid.Parent = model

	model.PrimaryPart = root

	-- A floating health label.
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(140, 28)
	billboard.StudsOffset = Vector3.new(0, 4, 0)
	billboard.AlwaysOnTop = true
	billboard.Adornee = root
	billboard.Parent = root

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
	label.BackgroundTransparency = 0.35
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.Text = string.format("%s  100", spec.name)
	label.Parent = billboard

	humanoid.HealthChanged:Connect(function(health)
		label.Text = string.format("%s  %d", spec.name, math.ceil(health))
	end)

	model.Parent = Workspace
	return model
end

local function spawnDummy(spec: Arena.BotSpec)
	local model = createDummy(spec)
	local id = StrikeCore.registerNpc(model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid == nil then
		return
	end

	-- When a dummy dies, replace it with a fresh one after a few seconds.
	humanoid.Died:Connect(function()
		task.wait(3)
		StrikeCore.unregisterNpc(id)
		model:Destroy()
		spawnDummy(spec)
	end)
end

for _, spec in Arena.bots do
	spawnDummy(spec)
end
