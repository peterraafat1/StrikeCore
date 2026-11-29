--!strict
--[[
	ExampleAbilities.luau
	The three abilities used by the demo arena. They are plain data:
	StrikeCore checks every definition when it is registered, so a typo or a
	negative number is rejected at startup.

	It lives in a shared folder so the client can show the same names on screen.
	The client never uses these numbers to decide anything.

	Tip: annotate the list with StrikeCore.AbilityDef (as below). Then your editor
	checks every field, and values like hitShape = "Cone" are understood correctly.
]]

local StrikeCore = require(game:GetService("ReplicatedStorage"):WaitForChild("StrikeCore"))

local abilities: { StrikeCore.AbilityDef } = {
	-- Hits everything in a 90 degree cone in front of you. Short cooldown.
	{
		id = "Slash",
		damage = 15,
		range = 8,
		cooldown = 0.8,
		hitShape = "Cone",
		coneAngle = 90,
		tags = { "melee" },
	},

	-- A ray that hits the closest target in line. Long range, needs a clear view.
	{
		id = "Bolt",
		damage = 25,
		range = 60,
		cooldown = 2,
		hitShape = "Ray",
		requiresLineOfSight = true,
		tags = { "ranged" },
	},

	-- Hits everyone around you, but only after a short windup.
	{
		id = "Slam",
		damage = 40,
		range = 12,
		cooldown = 5,
		windup = 0.6,
		hitShape = "Sphere",
		tags = { "melee", "area" },
	},
}

return abilities
