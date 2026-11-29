--!strict
--[[
	Arena.luau
	Where the practice dummies stand. You spawn at the origin, facing -Z.
	The floor, the spawn pad and the wall are defined in demo.project.json.

	      Archer (-15, -34)        Hidden (15, -34)
	                                  ▓▓▓▓▓▓▓  <- wall (x 1..15, z -21..-19)

	                                  Dummy (6, -3)
	      Far (-60, 0)                YOU (0, 0)

	- Dummy : close, good for Slash and Slam
	- Archer: far, in the open, good for Bolt
	- Hidden: far, behind the wall, so Bolt gets "NoLineOfSight"
	- Far   : too far for Slash, so Slash gets "OutOfRange"
]]

export type BotSpec = {
	name: string,
	position: Vector3,
	color: Color3,
}

local bots: { BotSpec } = {
	{ name = "Dummy", position = Vector3.new(6, 3, -3), color = Color3.fromRGB(220, 90, 90) },
	{ name = "Archer", position = Vector3.new(-15, 3, -34), color = Color3.fromRGB(90, 140, 220) },
	{ name = "Hidden", position = Vector3.new(15, 3, -34), color = Color3.fromRGB(150, 90, 220) },
	{ name = "Far", position = Vector3.new(-60, 3, 0), color = Color3.fromRGB(230, 170, 60) },
}

local byName: { [string]: BotSpec } = {}
for _, bot in bots do
	byName[bot.name] = bot
end

return {
	bots = bots,
	byName = byName,
}
