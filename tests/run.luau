--!strict
--[[
	run.luau
	Runs every spec. Use it with Lune from the project root:

		lune run tests/run

	Exits with code 1 when any test fails (so CI can catch it).
	When you add a new spec file, add it to the list below.
]]

local process = require("@lune/process")

local Harness = require("./Harness")

local specs: { Harness.Spec } = {
	{ name = "Config", define = require("./Config.spec") },
	{ name = "Validate", define = require("./Validate.spec") },
	{ name = "Registry", define = require("./Registry.spec") },
	{ name = "Cooldowns", define = require("./Cooldowns.spec") },
	{ name = "RateLimiter", define = require("./RateLimiter.spec") },
	{ name = "HitValidator", define = require("./HitValidator.spec") },
	{ name = "Logger", define = require("./Logger.spec") },
	{ name = "CombatState", define = require("./CombatState.spec") },
	{ name = "Modifiers", define = require("./Modifiers.spec") },
	{ name = "DamagePipeline", define = require("./DamagePipeline.spec") },
	{ name = "Signal", define = require("./Signal.spec") },
	{ name = "RequestHandler", define = require("./RequestHandler.spec") },
	{ name = "Framework", define = require("./Framework.spec") },
	{ name = "StrikeCore (entry point)", define = require("./StrikeCore.spec") },
}

local _, failed = Harness.runAll(specs)

if failed > 0 then
	process.exit(1)
end
