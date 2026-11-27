--!strict
local Harness = require("./Harness")
local CombatState = require("../src/Core/CombatState")
local DamagePipeline = require("../src/Core/DamagePipeline")
local Logger = require("../src/Core/Logger")
local Modifiers = require("../src/Core/Modifiers")
local Types = require("../src/Types")

type DamageContext = Types.DamageContext

local ALICE = 1
local BOB = 2

local function context(overrides: { [string]: any }?): DamageContext
	local ctx: { [string]: any } = {
		attackerId = ALICE,
		victimId = BOB,
		abilityId = "Slash",
		tags = { "melee" },
		baseDamage = 10,
	}
	if overrides then
		for key, value in overrides do
			ctx[key] = value
		end
	end
	return ctx :: any
end

-- Builds a pipeline with a captured log. `setup` adds modifiers.
local function build(setup: ((Modifiers.Modifiers) -> ())?)
	local modifiers = Modifiers.new()
	local combat = CombatState.new()
	combat:register(BOB, 100)
	local log: { string } = {}
	local logger = Logger.new(function(level: string, message: string)
		table.insert(log, level .. ": " .. message)
	end)
	if setup then
		setup(modifiers)
	end
	local pipeline = DamagePipeline.new(modifiers, combat, logger)
	return pipeline, combat, modifiers, log
end

local function add(modifiers: Modifiers.Modifiers, id: string, priority: number, fn: (number, DamageContext) -> number)
	modifiers:add({ id = id, priority = priority, apply = fn })
end

return function(t: Harness.Suite)
	t.test("with no modifiers the base damage is applied", function()
		local pipeline, combat = build()
		local outcome = pipeline:apply(10, context())
		Harness.expectEqual(outcome.finalDamage, 10)
		Harness.expectEqual(outcome.result.applied, 10)
		Harness.expectEqual(combat:getHealth(BOB), 90)
	end)

	t.test("modifiers run in priority order", function()
		-- +5 first, then x2:  (10 + 5) * 2 = 30
		local pipeline = build(function(m)
			add(m, "double", 20, function(d)
				return d * 2
			end)
			add(m, "flat", 10, function(d)
				return d + 5
			end)
		end)
		Harness.expectEqual(pipeline:calculate(10, context()), 30)

		-- swap the priorities: x2 first, then +5:  10 * 2 + 5 = 25
		local swapped = build(function(m)
			add(m, "double", 10, function(d)
				return d * 2
			end)
			add(m, "flat", 20, function(d)
				return d + 5
			end)
		end)
		Harness.expectEqual(swapped:calculate(10, context()), 25)
	end)

	t.test("armor and crit example", function()
		local pipeline, combat = build(function(m)
			add(m, "armor", 10, function(d)
				return d - 20
			end)
			add(m, "crit", 20, function(d)
				return d * 1.5
			end)
		end)
		local outcome = pipeline:apply(100, context())
		Harness.expectEqual(outcome.finalDamage, 120) -- (100 - 20) * 1.5
		Harness.expectEqual(combat:getHealth(BOB), 0)
		Harness.expectTrue(outcome.result.killed)
	end)

	t.test("each modifier sees the damage so far and the context", function()
		local seen: { string } = {}
		local pipeline = build(function(m)
			add(m, "first", 1, function(d, ctx)
				table.insert(seen, string.format("first:%d:%s:%d:%d", d, ctx.abilityId, ctx.attackerId, ctx.victimId))
				return d + 1
			end)
			add(m, "second", 2, function(d, ctx)
				table.insert(seen, string.format("second:%d:%s:%d", d, ctx.tags[1] or "-", ctx.baseDamage))
				return d
			end)
		end)
		pipeline:calculate(10, context())
		Harness.expectEqual(seen[1], "first:10:Slash:1:2")
		Harness.expectEqual(seen[2], "second:11:melee:10")
	end)

	t.test("damage is never negative", function()
		local pipeline, combat = build(function(m)
			add(m, "armor", 1, function(d)
				return d - 1000
			end)
		end)
		Harness.expectEqual(pipeline:calculate(10, context()), 0)
		local outcome = pipeline:apply(10, context())
		Harness.expectEqual(outcome.finalDamage, 0)
		Harness.expectEqual(combat:getHealth(BOB), 100, "a negative result must never heal")
	end)

	t.test("a negative step is clamped before the next modifier", function()
		-- armor takes it to -90 -> clamped to 0, then +5 gives 5 (not -85 -> 0)
		local pipeline = build(function(m)
			add(m, "armor", 1, function(d)
				return d - 100
			end)
			add(m, "bonus", 2, function(d)
				return d + 5
			end)
		end)
		Harness.expectEqual(pipeline:calculate(10, context()), 5)
	end)

	t.test("zero damage is allowed", function()
		local pipeline, combat = build()
		local outcome = pipeline:apply(0, context())
		Harness.expectEqual(outcome.finalDamage, 0)
		Harness.expectNil(outcome.result.blocked)
		Harness.expectEqual(combat:getHealth(BOB), 100)
	end)

	t.test("a modifier that errors is logged and skipped, the hit still lands", function()
		local pipeline, combat, _, log = build(function(m)
			add(m, "before", 1, function(d)
				return d + 5
			end)
			add(m, "broken", 2, function(_d)
				error("boom")
			end)
			add(m, "after", 3, function(d)
				return d * 2
			end)
		end)
		local outcome = pipeline:apply(10, context())
		-- the broken one is skipped; the others still run: (10 + 5) * 2
		Harness.expectEqual(outcome.finalDamage, 30)
		Harness.expectEqual(combat:getHealth(BOB), 70)
		Harness.expectEqual(#log, 1)
		Harness.expectTrue(string.find(log[1], "warn", 1, true) ~= nil)
		Harness.expectTrue(string.find(log[1], "broken", 1, true) ~= nil)
		Harness.expectTrue(string.find(log[1], "boom", 1, true) ~= nil)
	end)

	t.test("when the only modifier errors, base damage still applies", function()
		local pipeline, combat, _, log = build(function(m)
			add(m, "broken", 1, function(_d)
				error("boom")
			end)
		end)
		local outcome = pipeline:apply(10, context())
		Harness.expectEqual(outcome.finalDamage, 10)
		Harness.expectEqual(combat:getHealth(BOB), 90)
		Harness.expectEqual(#log, 1)
	end)

	t.test("a modifier returning NaN, infinity or a non-number is skipped and logged", function()
		local pipeline, _, _, log = build(function(m)
			add(m, "nan", 1, function(_d)
				return 0 / 0
			end)
			add(m, "inf", 2, function(_d)
				return math.huge
			end)
			add(m, "text", 3, function(_d)
				return "lots" :: any
			end)
			add(m, "nothing", 4, function(_d)
				return nil :: any
			end)
		end)
		Harness.expectEqual(pipeline:calculate(10, context()), 10)
		Harness.expectEqual(#log, 4)
	end)

	t.test("modifiers cannot change the context", function()
		local pipeline, _, _, log = build(function(m)
			add(m, "tamper", 1, function(d, ctx)
				(ctx :: any).abilityId = "Hacked"
				return d
			end)
			add(m, "tamper-tags", 2, function(d, ctx)
				table.insert(ctx.tags, "cheat")
				return d
			end)
			add(m, "check", 3, function(d, ctx)
				if ctx.abilityId ~= "Slash" or #ctx.tags ~= 1 then
					return 9999
				end
				return d
			end)
		end)
		local ctx = context()
		Harness.expectEqual(pipeline:calculate(10, ctx), 10)
		Harness.expectEqual(#log, 2, "both tampering attempts fail and are logged")
		Harness.expectEqual(ctx.abilityId, "Slash")
		Harness.expectEqual(#ctx.tags, 1)
	end)

	t.test("calculate does not touch health", function()
		local pipeline, combat = build()
		pipeline:calculate(50, context())
		Harness.expectEqual(combat:getHealth(BOB), 100)
	end)

	t.test("an invalid base damage is a programming error", function()
		local pipeline, combat = build()
		Harness.expectThrows(function()
			pipeline:apply(-1, context())
		end, "base damage")
		Harness.expectThrows(function()
			pipeline:apply(0 / 0, context())
		end, "base damage")
		Harness.expectThrows(function()
			pipeline:calculate(math.huge, context())
		end, "base damage")
		Harness.expectEqual(combat:getHealth(BOB), 100)
	end)

	t.test("an invulnerable victim takes nothing and no modifier runs", function()
		local ran = 0
		local pipeline, combat = build(function(m)
			add(m, "counter", 1, function(d)
				ran += 1
				return d
			end)
		end)
		combat:setInvulnerable(BOB, true)
		local outcome = pipeline:apply(10, context())
		Harness.expectEqual(outcome.finalDamage, 0)
		Harness.expectEqual(outcome.result.blocked, "Invulnerable")
		Harness.expectEqual(combat:getHealth(BOB), 100)
		Harness.expectEqual(ran, 0)
	end)

	t.test("a dead or unknown victim is blocked and no modifier runs", function()
		local ran = 0
		local pipeline, combat = build(function(m)
			add(m, "counter", 1, function(d)
				ran += 1
				return d
			end)
		end)
		combat:applyDamage(BOB, 100)
		Harness.expectEqual(pipeline:apply(10, context()).result.blocked, "Dead")
		Harness.expectEqual(pipeline:apply(10, context({ victimId = 999 })).result.blocked, "Unknown")
		Harness.expectEqual(ran, 0)
	end)

	t.test("overkill damage kills once and reports the health that was removed", function()
		local pipeline, combat = build()
		combat:applyDamage(BOB, 95) -- 5 health left
		local outcome = pipeline:apply(10, context())
		Harness.expectEqual(outcome.finalDamage, 10)
		Harness.expectEqual(outcome.result.applied, 5)
		Harness.expectTrue(outcome.result.killed)
	end)

	t.test("adding a modifier later takes effect on the next hit", function()
		local pipeline, _, modifiers = build()
		Harness.expectEqual(pipeline:calculate(10, context()), 10)
		add(modifiers, "buff", 1, function(d)
			return d * 3
		end)
		Harness.expectEqual(pipeline:calculate(10, context()), 30)
		modifiers:remove("buff")
		Harness.expectEqual(pipeline:calculate(10, context()), 10)
	end)
end
