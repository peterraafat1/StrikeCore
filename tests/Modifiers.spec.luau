--!strict
local Harness = require("./Harness")
local Modifiers = require("../src/Core/Modifiers")
local Types = require("../src/Types")

type Modifier = Types.Modifier

local function mod(id: string, priority: number): Modifier
	return {
		id = id,
		priority = priority,
		apply = function(damage: number, _ctx: Types.DamageContext): number
			return damage
		end,
	}
end

local function ids(modifiers: Modifiers.Modifiers): string
	local out = {}
	for _, m in modifiers:list() do
		table.insert(out, m.id)
	end
	return table.concat(out, ",")
end

return function(t: Harness.Suite)
	t.test("starts empty", function()
		local modifiers = Modifiers.new()
		Harness.expectEqual(modifiers:count(), 0)
		Harness.expectEqual(#modifiers:list(), 0)
	end)

	t.test("lists modifiers by priority, lowest first", function()
		local modifiers = Modifiers.new()
		modifiers:add(mod("crit", 30))
		modifiers:add(mod("armor", 10))
		modifiers:add(mod("buff", 20))
		Harness.expectEqual(ids(modifiers), "armor,buff,crit")
	end)

	t.test("equal priorities keep the order they were added", function()
		local modifiers = Modifiers.new()
		modifiers:add(mod("c", 5))
		modifiers:add(mod("a", 5))
		modifiers:add(mod("b", 5))
		Harness.expectEqual(ids(modifiers), "c,a,b")
	end)

	t.test("negative and fractional priorities work", function()
		local modifiers = Modifiers.new()
		modifiers:add(mod("late", 0))
		modifiers:add(mod("early", -5))
		modifiers:add(mod("middle", -0.5))
		Harness.expectEqual(ids(modifiers), "early,middle,late")
	end)

	t.test("a duplicate id is rejected and the first one is kept", function()
		local modifiers = Modifiers.new()
		modifiers:add(mod("armor", 10))
		Harness.expectThrows(function()
			modifiers:add(mod("armor", 99))
		end, "already added")
		Harness.expectEqual(modifiers:count(), 1)
		Harness.expectEqual(modifiers:list()[1].priority, 10)
	end)

	t.test("bad modifiers are rejected", function()
		local modifiers = Modifiers.new()
		Harness.expectThrows(function()
			modifiers:add(nil :: any)
		end, "must be a table")
		Harness.expectThrows(function()
			modifiers:add({ id = "", priority = 1, apply = function(d: number) return d end } :: any)
		end, "id must be")
		Harness.expectThrows(function()
			modifiers:add({ id = "x", priority = "high", apply = function(d: number) return d end } :: any)
		end, "priority")
		Harness.expectThrows(function()
			modifiers:add({ id = "x", priority = 0 / 0, apply = function(d: number) return d end } :: any)
		end, "priority")
		Harness.expectThrows(function()
			modifiers:add({ id = "x", priority = math.huge, apply = function(d: number) return d end } :: any)
		end, "priority")
		Harness.expectThrows(function()
			modifiers:add({ id = "x", priority = 1 } :: any)
		end, "apply function")
		Harness.expectEqual(modifiers:count(), 0)
	end)

	t.test("remove deletes a modifier and reports whether it existed", function()
		local modifiers = Modifiers.new()
		modifiers:add(mod("a", 1))
		modifiers:add(mod("b", 2))
		Harness.expectTrue(modifiers:remove("a"))
		Harness.expectFalse(modifiers:remove("a"))
		Harness.expectFalse(modifiers:remove("nope"))
		Harness.expectEqual(ids(modifiers), "b")
	end)

	t.test("the list updates after add and remove (cache is cleared)", function()
		local modifiers = Modifiers.new()
		modifiers:add(mod("a", 2))
		Harness.expectEqual(ids(modifiers), "a")
		modifiers:add(mod("b", 1))
		Harness.expectEqual(ids(modifiers), "b,a")
		modifiers:remove("b")
		Harness.expectEqual(ids(modifiers), "a")
	end)

	t.test("changing the original table later changes nothing", function()
		local modifiers = Modifiers.new()
		local original = mod("armor", 10)
		modifiers:add(original)
		original.priority = -1000
		original.id = "hacked"
		Harness.expectEqual(ids(modifiers), "armor")
		Harness.expectEqual(modifiers:list()[1].priority, 10)
	end)

	t.test("the returned list and its modifiers are read-only", function()
		local modifiers = Modifiers.new()
		modifiers:add(mod("a", 1))
		local list = modifiers:list()
		Harness.expectTrue(table.isfrozen(list :: any))
		Harness.expectTrue(table.isfrozen(list[1] :: any))
	end)
end
