--!strict
local Harness = require("./Harness")
local Validate = require("../src/Abilities/Validate")

local function base(overrides: { [string]: any }?): any
	local def: { [string]: any } = {
		id = "Slash",
		damage = 10,
		range = 8,
		cooldown = 1,
		hitShape = "Ray",
	}
	if overrides then
		for key, value in overrides do
			def[key] = value
		end
	end
	return def
end

-- Builds a valid definition, then sets `field` to `value` (nil removes it).
local function expectRejected(field: string, value: any, expectedPart: string)
	local def = base()
	def[field] = value
	local ok, reason = Validate.check(def)
	Harness.expectFalse(ok, field .. " = " .. tostring(value) .. " should be rejected")
	Harness.expectTrue(
		string.find(tostring(reason), expectedPart, 1, true) ~= nil,
		"reason '" .. tostring(reason) .. "' should mention '" .. expectedPart .. "'"
	)
end

return function(t: Harness.Suite)
	t.test("accepts a minimal valid ability", function()
		local ok, reason = Validate.check(base())
		Harness.expectTrue(ok)
		Harness.expectNil(reason)
	end)

	t.test("accepts each hit shape", function()
		Harness.expectTrue((Validate.check(base({ hitShape = "Ray" }))))
		Harness.expectTrue((Validate.check(base({ hitShape = "Sphere" }))))
		Harness.expectTrue((Validate.check(base({ hitShape = "Cone", coneAngle = 90 }))))
	end)

	t.test("accepts optional fields", function()
		local def = base({ windup = 0.5, requiresLineOfSight = true, tags = { "melee", "physical" } })
		Harness.expectTrue((Validate.check(def)))
	end)

	t.test("rejects a non-table definition", function()
		Harness.expectFalse((Validate.check(nil)))
		Harness.expectFalse((Validate.check("Slash")))
		Harness.expectFalse((Validate.check(5)))
	end)

	t.test("rejects missing required fields", function()
		for _, field in { "id", "damage", "range", "cooldown", "hitShape" } do
			local def = base()
			def[field] = nil
			local ok = Validate.check(def)
			Harness.expectFalse(ok, "missing " .. field .. " should be rejected")
		end
	end)

	t.test("rejects bad ids", function()
		expectRejected("id", "", "id")
		expectRejected("id", 42, "id")
		expectRejected("id", string.rep("a", 65), "at most")
	end)

	t.test("damage: negative rejected, zero allowed", function()
		expectRejected("damage", -1, "damage")
		Harness.expectTrue((Validate.check(base({ damage = 0 }))))
	end)

	t.test("damage: NaN, infinity and wrong type rejected", function()
		expectRejected("damage", 0 / 0, "damage")
		expectRejected("damage", math.huge, "damage")
		expectRejected("damage", "10", "damage")
	end)

	t.test("range must be a positive finite number", function()
		expectRejected("range", 0, "range")
		expectRejected("range", -5, "range")
		expectRejected("range", 0 / 0, "range")
		expectRejected("range", math.huge, "range")
	end)

	t.test("cooldown: negative rejected, zero allowed", function()
		expectRejected("cooldown", -0.1, "cooldown")
		Harness.expectTrue((Validate.check(base({ cooldown = 0 }))))
	end)

	t.test("windup: negative and NaN rejected, zero allowed", function()
		expectRejected("windup", -1, "windup")
		expectRejected("windup", 0 / 0, "windup")
		Harness.expectTrue((Validate.check(base({ windup = 0 }))))
	end)

	t.test("rejects an unknown hitShape", function()
		expectRejected("hitShape", "Beam", "hitShape")
		expectRejected("hitShape", 1, "hitShape")
	end)

	t.test("Cone requires a valid coneAngle", function()
		local ok, reason = Validate.check(base({ hitShape = "Cone" }))
		Harness.expectFalse(ok)
		Harness.expectTrue(string.find(tostring(reason), "coneAngle", 1, true) ~= nil)

		Harness.expectFalse((Validate.check(base({ hitShape = "Cone", coneAngle = 0 }))))
		Harness.expectFalse((Validate.check(base({ hitShape = "Cone", coneAngle = -10 }))))
		Harness.expectFalse((Validate.check(base({ hitShape = "Cone", coneAngle = 361 }))))
		Harness.expectFalse((Validate.check(base({ hitShape = "Cone", coneAngle = 0 / 0 }))))
		Harness.expectTrue((Validate.check(base({ hitShape = "Cone", coneAngle = 360 }))))
	end)

	t.test("a bad coneAngle is rejected even when the shape is not Cone", function()
		Harness.expectFalse((Validate.check(base({ hitShape = "Ray", coneAngle = -5 }))))
	end)

	t.test("requiresLineOfSight must be a boolean", function()
		expectRejected("requiresLineOfSight", "yes", "requiresLineOfSight")
	end)

	t.test("tags must be an array of non-empty strings", function()
		expectRejected("tags", "melee", "tags")
		expectRejected("tags", { 1, 2 }, "tags")
		expectRejected("tags", { "a", "" }, "tags")
		expectRejected("tags", { a = "melee" }, "tags")
		expectRejected("tags", { [1] = "a", [3] = "c" }, "tags")
	end)

	t.test("rejects unknown fields (typo protection)", function()
		local ok, reason = Validate.check(base({ cooldwn = 2 }))
		Harness.expectFalse(ok)
		Harness.expectTrue(string.find(tostring(reason), "cooldwn", 1, true) ~= nil)
	end)
end
