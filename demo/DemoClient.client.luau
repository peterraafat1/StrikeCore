--!strict
--[[
	DemoClient
	What a game needs on the CLIENT to use StrikeCore:
	  - connect once:      local client = StrikeCore.connectClient()
	  - ask for an attack: client:request("Slash", aimDirection)
	  - react to answers:  client.onResult / client.onResolved

	The client never decides if a hit landed. It only asks, and shows what the
	server says. The panel below proves it: the "cheat" buttons send bad requests
	straight to the remote (just like a hacker would) and the server refuses them.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local StrikeCore = require(ReplicatedStorage:WaitForChild("StrikeCore"))
local shared = ReplicatedStorage:WaitForChild("DemoShared")
local Arena = require(shared:WaitForChild("Arena"))
local ExampleAbilities = require(shared:WaitForChild("ExampleAbilities"))

local client = StrikeCore.connectClient()

-- Only the cheat buttons use the raw remote. A real client never needs it.
local requestRemote =
	ReplicatedStorage:WaitForChild("StrikeCoreRemotes"):WaitForChild("Request") :: RemoteEvent

local player = Players.LocalPlayer

-- Counters and log ---------------------------------------------------------------------

local sent = 0
local answered = 0
local accepted = 0
local rejected = 0
local logCount = 0

local GREEN = Color3.fromRGB(110, 220, 130)
local RED = Color3.fromRGB(240, 100, 100)
local YELLOW = Color3.fromRGB(240, 200, 90)
local BLUE = Color3.fromRGB(120, 180, 250)
local GREY = Color3.fromRGB(170, 170, 180)

-- Which abilities have a windup (so a "nobody hit yet" answer means "still winding up").
local hasWindup: { [string]: boolean } = {}
for _, definition in ExampleAbilities do
	hasWindup[definition.id] = definition.windup ~= nil
end

-- Interface ---------------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "StrikeCoreDemo"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("ScrollingFrame")
panel.Size = UDim2.fromScale(0.34, 0.94)
panel.Position = UDim2.fromScale(0.015, 0.03)
panel.CanvasSize = UDim2.new(0, 0, 0, 0)
panel.AutomaticCanvasSize = Enum.AutomaticSize.Y
panel.ScrollBarThickness = 5
panel.BackgroundColor3 = Color3.fromRGB(18, 18, 24)
panel.BackgroundTransparency = 0.12
panel.BorderSizePixel = 0
panel.Parent = gui

local panelSizeConstraint = Instance.new("UISizeConstraint")
panelSizeConstraint.MinSize = Vector2.new(250, 200)
panelSizeConstraint.MaxSize = Vector2.new(420, 900)
panelSizeConstraint.Parent = panel

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 8)
panelCorner.Parent = panel

local panelPadding = Instance.new("UIPadding")
panelPadding.PaddingTop = UDim.new(0, 10)
panelPadding.PaddingBottom = UDim.new(0, 10)
panelPadding.PaddingLeft = UDim.new(0, 10)
panelPadding.PaddingRight = UDim.new(0, 10)
panelPadding.Parent = panel

local panelLayout = Instance.new("UIListLayout")
panelLayout.Padding = UDim.new(0, 6)
panelLayout.SortOrder = Enum.SortOrder.LayoutOrder
panelLayout.Parent = panel

local nextOrder = 0
local function order(): number
	nextOrder += 1
	return nextOrder
end

local function addLabel(_height: number, textSize: number, color: Color3, font: Enum.Font, text: string): TextLabel
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.BackgroundTransparency = 1
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.TextWrapped = true
	label.TextSize = textSize
	label.TextColor3 = color
	label.Font = font
	label.Text = text
	label.LayoutOrder = order()
	label.Parent = panel
	return label
end

addLabel(22, 20, Color3.new(1, 1, 1), Enum.Font.GothamBold, "StrikeCore demo")
addLabel(
	60,
	14,
	GREY,
	Enum.Font.Gotham,
	"1 = Slash (cone)    2 = Bolt (ray, needs a clear view)    3 = Slam (area, 0.6 s windup)\n"
		.. "Aim with the camera. Start near the spawn pad. Below, the cheat buttons send bad "
		.. "requests: watch the server refuse them."
)

local counters = addLabel(20, 14, Color3.new(1, 1, 1), Enum.Font.GothamMedium, "")

local function updateCounters()
	counters.Text = string.format(
		"Sent %d  |  Answered %d  |  Accepted %d  |  Rejected %d",
		sent,
		answered,
		accepted,
		rejected
	)
end
updateCounters()

addLabel(18, 13, GREY, Enum.Font.GothamBold, "What the server answered (newest on top)")

local logFrame = Instance.new("ScrollingFrame")
logFrame.Size = UDim2.new(1, 0, 0.28, 0)
logFrame.BackgroundColor3 = Color3.fromRGB(8, 8, 12)
logFrame.BorderSizePixel = 0
logFrame.ScrollBarThickness = 6
logFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
logFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
logFrame.LayoutOrder = order()
logFrame.Parent = panel

local logSizeConstraint = Instance.new("UISizeConstraint")
logSizeConstraint.MinSize = Vector2.new(0, 90)
logSizeConstraint.MaxSize = Vector2.new(1000, 220)
logSizeConstraint.Parent = logFrame

local logLayout = Instance.new("UIListLayout")
logLayout.SortOrder = Enum.SortOrder.LayoutOrder
logLayout.Parent = logFrame

local function addLog(text: string, color: Color3)
	logCount += 1

	local entry = Instance.new("TextLabel")
	entry.Size = UDim2.new(1, -8, 0, 0)
	entry.AutomaticSize = Enum.AutomaticSize.Y
	entry.BackgroundTransparency = 1
	entry.TextXAlignment = Enum.TextXAlignment.Left
	entry.TextWrapped = true
	entry.TextSize = 14
	entry.Font = Enum.Font.Code
	entry.TextColor3 = color
	entry.Text = text
	entry.LayoutOrder = -logCount -- newest first
	entry.Parent = logFrame

	-- Keep the list short.
	local oldest = logCount - 60
	if oldest > 0 then
		for _, child in logFrame:GetChildren() do
			if child:IsA("TextLabel") and child.LayoutOrder == -oldest then
				child:Destroy()
			end
		end
	end
end

local function addButtonGrid(title: string): Frame
	addLabel(18, 13, GREY, Enum.Font.GothamBold, title)

	local grid = Instance.new("Frame")
	grid.Size = UDim2.new(1, 0, 0, 0)
	grid.AutomaticSize = Enum.AutomaticSize.Y
	grid.BackgroundTransparency = 1
	grid.LayoutOrder = order()
	grid.Parent = panel

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0.48, 0, 0, 28)
	gridLayout.CellPadding = UDim2.new(0.03, 0, 0, 6)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = grid

	return grid
end

local function addButton(grid: Frame, text: string, color: Color3, callback: () -> ())
	local button = Instance.new("TextButton")
	button.Text = text
	button.TextSize = 14
	button.Font = Enum.Font.GothamMedium
	button.TextColor3 = Color3.new(1, 1, 1)
	button.BackgroundColor3 = color
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.Parent = grid

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 5)
	corner.Parent = button

	button.Activated:Connect(callback)
end

-- Aiming helpers --------------------------------------------------------------------------------

local function characterRoot(): BasePart?
	local character = player.Character
	if character == nil then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root ~= nil and root:IsA("BasePart") then
		return root
	end
	return nil
end

-- The way the camera looks, kept flat so it points along the floor.
local function cameraAim(): Vector3
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return Vector3.new(0, 0, -1)
	end
	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then
		return Vector3.new(0, 0, -1)
	end
	return flat.Unit
end

local function aimAtDummy(name: string): Vector3
	local root = characterRoot()
	local spec = Arena.byName[name]
	if root == nil or spec == nil then
		return cameraAim()
	end
	local flat = Vector3.new(spec.position.X - root.Position.X, 0, spec.position.Z - root.Position.Z)
	if flat.Magnitude < 0.01 then
		return cameraAim()
	end
	return flat.Unit
end

local function serverTime(): number
	return Workspace:GetServerTimeNow()
end

-- Sending ------------------------------------------------------------------------------------------

-- A normal request, through the StrikeCore client.
local function ask(abilityId: string, aim: Vector3)
	sent += 1
	updateCounters()
	client:request(abilityId, aim)
end

-- A raw request straight to the remote. Only cheaters do this.
local function sendRaw(...: any)
	sent += 1
	updateCounters()
	requestRemote:FireServer(...)
end

-- What the server answers ------------------------------------------------------------------------------

client.onResult:Connect(function(abilityId, result)
	answered += 1
	local name = if abilityId == "" then "?" else abilityId

	if not result.accepted then
		rejected += 1
		addLog(string.format("X  %s  rejected: %s", name, result.reason or "?"), RED)
	else
		accepted += 1
		local count = #result.hits
		if count > 0 then
			local total = 0
			for _, hit in result.hits do
				total += hit.finalDamage
			end
			addLog(string.format("OK %s  hit %d target(s), %.0f damage", name, count, total), GREEN)
		elseif hasWindup[abilityId] == true and result.reason == nil then
			addLog(string.format("..  %s  winding up", name), BLUE)
		else
			addLog(string.format("o  %s  accepted, nobody hit (%s)", name, result.reason or "?"), YELLOW)
		end
	end

	updateCounters()
end)

client.onResolved:Connect(function(abilityId, result)
	local count = #result.hits
	if count > 0 then
		addLog(string.format("OK %s  landed on %d target(s)", abilityId, count), GREEN)
	else
		addLog(string.format("o  %s  landed, nobody hit (%s)", abilityId, result.reason or "?"), YELLOW)
	end
end)

-- Legit buttons and keys ------------------------------------------------------------------------------------

local legit = addButtonGrid("Real attacks")
addButton(legit, "1  Slash", Color3.fromRGB(60, 120, 80), function()
	ask("Slash", cameraAim())
end)
addButton(legit, "2  Bolt", Color3.fromRGB(60, 100, 150), function()
	ask("Bolt", cameraAim())
end)
addButton(legit, "3  Slam", Color3.fromRGB(130, 90, 60), function()
	ask("Slam", cameraAim())
end)

local keyToAbility: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.One] = "Slash",
	[Enum.KeyCode.Two] = "Bolt",
	[Enum.KeyCode.Three] = "Slam",
}

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local abilityId = keyToAbility[input.KeyCode]
	if abilityId ~= nil then
		ask(abilityId, cameraAim())
	end
end)

-- Cheat buttons ---------------------------------------------------------------------------------------------

local cheats = addButtonGrid("Try to cheat (the server should refuse)")
local CHEAT_COLOR = Color3.fromRGB(140, 50, 50)

addButton(cheats, "Spam x30", CHEAT_COLOR, function()
	local before = answered
	addLog("Cheat: 30 Slash requests in one frame", GREY)
	for _ = 1, 30 do
		sendRaw("Slash", cameraAim(), serverTime())
	end
	task.delay(1.5, function()
		addLog(
			string.format("Spam: the server answered %d of 30, it silently dropped the rest", answered - before),
			GREY
		)
	end)
end)

addButton(cheats, "Fake target + 9999 dmg", CHEAT_COLOR, function()
	addLog("Cheat: aiming away, but claiming a target and 9999 damage", GREY)
	-- The 4th and 5th arguments are what a hacker would add. The server never reads them.
	sendRaw("Slash", -cameraAim(), serverTime(), { 12345 }, 9999)
end)

addButton(cheats, "Slash at far dummy", CHEAT_COLOR, function()
	addLog("Cheat: Slash (8 studs) at a dummy 60 studs away", GREY)
	sendRaw("Slash", aimAtDummy("Far"), serverTime())
end)

addButton(cheats, "Bolt through wall", CHEAT_COLOR, function()
	addLog("Cheat: Bolt at the dummy hidden behind the wall", GREY)
	sendRaw("Bolt", aimAtDummy("Hidden"), serverTime())
end)

addButton(cheats, "Wrong argument types", CHEAT_COLOR, function()
	addLog("Cheat: a string instead of a direction", GREY)
	sendRaw("Slash", "not a vector", "yesterday")
end)

addButton(cheats, "NaN aim direction", CHEAT_COLOR, function()
	addLog("Cheat: an aim direction made of NaN", GREY)
	sendRaw("Slash", Vector3.new(0 / 0, 0, 0), serverTime())
end)

addButton(cheats, "Unknown ability", CHEAT_COLOR, function()
	addLog("Cheat: an ability that does not exist", GREY)
	sendRaw("Fireball", cameraAim(), serverTime())
end)

addButton(cheats, "Old timestamp", CHEAT_COLOR, function()
	addLog("Cheat: a request stamped 10 seconds ago", GREY)
	sendRaw("Slash", cameraAim(), serverTime() - 10)
end)
