--!strict
local Harness = require("./Harness")
local Registry = require("../src/Abilities/Registry")
local Types = require("../src/Types")

type AbilityDef = Types.AbilityDef

local function slash(): AbilityDef
	return {
		id = "Slash",
		damage = 10,
		range = 8,
		cooldown = 1,
		hitShape = "Cone",
		coneAngle = 90,
		tags = { "melee" },
	}
end

return function(t: Harness.Suite)
	t.test("starts empty", function()
		local registry = Registry.new()
		Harness.expectEqual(registry:count(), 0)
		Harness.expectFalse(registry:has("Slash"))
		Harness.expectNil(registry:get("Slash"))
	end)

	t.test("registers and returns an ability", function()
		local registry = Registry.new()
		registry:register(slash())

		Harness.expectTrue(registry:has("Slash"))
		Harness.expectEqual(registry:count(), 1)

		local def = registry:get("Slash")
		assert(def, "ability should exist")
		Harness.expectEqual(def.id, "Slash")
		Harness.expectEqual(def.damage, 10)
		Harness.expectEqual(def.hitShape, "Cone")
		Harness.expectEqual(def.coneAngle, 90)
	end)

	t.test("unknown ability id returns nil", function()
		local registry = Registry.new()
		registry:register(slash())
		Harness.expectNil(registry:get("Fireball"))
		Harness.expectFalse(registry:has("Fireball"))
	end)

	t.test("get with a non-string id returns nil instead of erroring", function()
		local registry = Registry.new()
		registry:register(slash())
		Harness.expectNil(registry:get(nil :: any))
		Harness.expectNil(registry:get(42 :: any))
		Harness.expectNil(registry:get({} :: any))
	end)

	t.test("duplicate id is rejected and the first definition is kept", function()
		local registry = Registry.new()
		registry:register(slash())

		local second = slash()
		second.damage = 999
		Harness.expectThrows(function()
			registry:register(second)
		end, "already registered")

		local def = registry:get("Slash")
		assert(def)
		Harness.expectEqual(def.damage, 10)
		Harness.expectEqual(registry:count(), 1)
	end)

	t.test("invalid definitions are rejected with the id in the message", function()
		local registry = Registry.new()
		local bad = slash()
		bad.damage = -5
		Harness.expectThrows(function()
			registry:register(bad)
		end, "invalid ability 'Slash'")
		Harness.expectFalse(registry:has("Slash"))
	end)

	t.test("a definition with missing fields is rejected", function()
		local registry = Registry.new()
		Harness.expectThrows(function()
			registry:register({ id = "Broken" } :: any)
		end, "invalid ability 'Broken'")
		Harness.expectThrows(function()
			registry:register(nil :: any)
		end, "invalid ability")
	end)

	t.test("changing the original table later does not change the stored ability", function()
		local registry = Registry.new()
		local original = slash()
		registry:register(original)

		original.damage = 9999
		local tags = original.tags
		assert(tags)
		table.insert(tags, "cheat")

		local def = registry:get("Slash")
		assert(def)
		Harness.expectEqual(def.damage, 10)
		local storedTags = def.tags
		assert(storedTags)
		Harness.expectEqual(#storedTags, 1)
	end)

	t.test("stored abilities are frozen", function()
		local registry = Registry.new()
		registry:register(slash())
		local def = registry:get("Slash")
		assert(def)

		Harness.expectTrue(table.isfrozen(def :: any))
		local ok = pcall(function()
			(def :: any).damage = 9999
		end)
		Harness.expectFalse(ok, "writing to a stored ability should fail")

		local tags = def.tags
		assert(tags)
		Harness.expectTrue(table.isfrozen(tags :: any))
	end)

	t.test("list returns abilities sorted by id", function()
		local registry = Registry.new()
		for _, id in { "Slam", "Bolt", "Slash" } do
			local def = slash()
			def.id = id
			registry:register(def)
		end

		local ids = {}
		for _, def in registry:list() do
			table.insert(ids, def.id)
		end
		Harness.expectEqual(table.concat(ids, ","), "Bolt,Slam,Slash")
	end)

	t.test("registries are independent of each other", function()
		local a = Registry.new()
		local b = Registry.new()
		a:register(slash())
		Harness.expectTrue(a:has("Slash"))
		Harness.expectFalse(b:has("Slash"))
	end)
end
