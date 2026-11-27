--!strict
local Harness = require("./Harness")
local HitValidator = require("../src/Core/HitValidator")
local Types = require("../src/Types")

type Vec3 = Types.Vec3
type AbilityDef = Types.AbilityDef

local ORIGIN: Vec3 = { x = 0, y = 0, z = 0 }
local FORWARD: Vec3 = { x = 1, y = 0, z = 0 } -- the attacker aims along +X

local function v(x: number, y: number, z: number): Vec3
	return { x = x, y = y, z = z }
end

local function ability(shape: Types.HitShape, overrides: { [string]: any }?): AbilityDef
	local def: { [string]: any } = {
		id = "Test",
		damage = 10,
		range = 10,
		cooldown = 1,
		hitShape = shape,
	}
	if shape == "Cone" then
		def.coneAngle = 90
	end
	if overrides then
		for key, value in overrides do
			def[key] = value
		end
	end
	return def :: any
end

-- A target `distance` studs away, `degrees` away from FORWARD, in the XZ plane.
local function atAngle(distance: number, degrees: number): Vec3
	local r = math.rad(degrees)
	return v(math.cos(r) * distance, 0, math.sin(r) * distance)
end

local function hit(def: AbilityDef, target: Vec3, radius: number?, los: Types.LineOfSightFn?, aim: Vec3?): boolean
	local ok = HitValidator.evaluateTarget(def, ORIGIN, aim or FORWARD, target, radius or 0, los)
	return ok
end

local function reason(def: AbilityDef, target: Vec3, radius: number?, los: Types.LineOfSightFn?): string?
	local _, why = HitValidator.evaluateTarget(def, ORIGIN, FORWARD, target, radius or 0, los)
	return why
end

return function(t: Harness.Suite)
	-- normalizeAim ---------------------------------------------------------

	t.test("normalizeAim returns a unit vector", function()
		local dir = HitValidator.normalizeAim(v(3, 0, 4))
		assert(dir)
		Harness.expectTrue(math.abs(dir.x - 0.6) < 1e-9)
		Harness.expectTrue(math.abs(dir.z - 0.8) < 1e-9)
	end)

	t.test("normalizeAim rejects NaN and infinity", function()
		Harness.expectNil(HitValidator.normalizeAim(v(0 / 0, 0, 1)))
		Harness.expectNil(HitValidator.normalizeAim(v(0, math.huge, 1)))
		Harness.expectNil(HitValidator.normalizeAim(v(0, 0, -math.huge)))
	end)

	t.test("normalizeAim rejects zero, tiny and huge vectors", function()
		Harness.expectNil(HitValidator.normalizeAim(v(0, 0, 0)))
		Harness.expectNil(HitValidator.normalizeAim(v(1e-9, 0, 0)))
		Harness.expectNil(HitValidator.normalizeAim(v(1e6, 0, 0)))
		Harness.expectNil(HitValidator.normalizeAim(v(1e200, 1e200, 0))) -- squaring overflows
	end)

	-- isWithinTimeWindow ---------------------------------------------------

	t.test("time window accepts close timestamps, including the exact edge", function()
		Harness.expectTrue(HitValidator.isWithinTimeWindow(100, 100, 0.25))
		Harness.expectTrue(HitValidator.isWithinTimeWindow(99.75, 100, 0.25))
		Harness.expectTrue(HitValidator.isWithinTimeWindow(100.25, 100, 0.25))
	end)

	t.test("time window rejects old and future timestamps", function()
		Harness.expectFalse(HitValidator.isWithinTimeWindow(99.5, 100, 0.25))
		Harness.expectFalse(HitValidator.isWithinTimeWindow(100.5, 100, 0.25))
	end)

	t.test("time window fails closed on NaN, infinity and bad tolerance", function()
		Harness.expectFalse(HitValidator.isWithinTimeWindow(0 / 0, 100, 0.25))
		Harness.expectFalse(HitValidator.isWithinTimeWindow(100, 0 / 0, 0.25))
		Harness.expectFalse(HitValidator.isWithinTimeWindow(math.huge, 100, 0.25))
		Harness.expectFalse(HitValidator.isWithinTimeWindow(100, 100, 0 / 0))
		Harness.expectFalse(HitValidator.isWithinTimeWindow(100, 100, -1))
	end)

	-- Sphere ---------------------------------------------------------------

	t.test("Sphere: in range is accepted, just beyond range is rejected", function()
		local def = ability("Sphere")
		Harness.expectTrue(hit(def, v(5, 0, 0)))
		Harness.expectTrue(hit(def, v(10, 0, 0)), "exactly at range")
		Harness.expectFalse(hit(def, v(10.001, 0, 0)))
		Harness.expectEqual(reason(def, v(10.001, 0, 0)), "OutOfRange")
	end)

	t.test("Sphere: direction does not matter", function()
		local def = ability("Sphere")
		Harness.expectTrue(hit(def, v(-5, 0, 0)), "behind")
		Harness.expectTrue(hit(def, v(0, 0, 5)), "to the side")
		Harness.expectTrue(hit(def, v(0, 5, 0)), "above")
	end)

	t.test("Sphere: target radius extends the reach", function()
		local def = ability("Sphere")
		Harness.expectFalse(hit(def, v(12, 0, 0), 0))
		Harness.expectTrue(hit(def, v(12, 0, 0), 2))
		Harness.expectFalse(hit(def, v(12.1, 0, 0), 2))
	end)

	-- Ray ------------------------------------------------------------------

	t.test("Ray: hits a target on the aim line, misses past the range", function()
		local def = ability("Ray")
		Harness.expectTrue(hit(def, v(6, 0, 0), 1))
		Harness.expectTrue(hit(def, v(10, 0, 0), 1))
		Harness.expectFalse(hit(def, v(11.5, 0, 0), 1), "beyond range + radius")
		Harness.expectEqual(reason(def, v(11.5, 0, 0), 1), "OutOfRange")
	end)

	t.test("Ray: misses a target off the line, hits within its radius", function()
		local def = ability("Ray")
		Harness.expectFalse(hit(def, v(6, 0, 3), 1))
		Harness.expectTrue(hit(def, v(6, 0, 0.9), 1))
		Harness.expectTrue(hit(def, v(6, 0.5, 0.5), 1))
	end)

	t.test("Ray: never hits a target behind the attacker", function()
		local def = ability("Ray")
		Harness.expectFalse(hit(def, v(-5, 0, 0), 1))
		Harness.expectTrue(hit(def, v(-0.5, 0, 0), 1), "overlapping the attacker")
	end)

	t.test("Ray: follows the aim direction", function()
		local def = ability("Ray")
		local up = v(0, 1, 0)
		Harness.expectTrue(hit(def, v(0, 6, 0), 1, nil, up))
		Harness.expectFalse(hit(def, v(6, 0, 0), 1, nil, up))
	end)

	-- Cone -----------------------------------------------------------------

	t.test("Cone: inside the angle and range is accepted", function()
		local def = ability("Cone") -- 90 degrees: 45 each side
		Harness.expectTrue(hit(def, atAngle(5, 0)))
		Harness.expectTrue(hit(def, atAngle(5, 44)))
		Harness.expectTrue(hit(def, atAngle(5, -44)))
	end)

	t.test("Cone: outside the angle is rejected", function()
		local def = ability("Cone")
		Harness.expectFalse(hit(def, atAngle(5, 46)))
		Harness.expectFalse(hit(def, atAngle(5, -46)))
		Harness.expectFalse(hit(def, atAngle(5, 90)))
		Harness.expectEqual(reason(def, atAngle(5, 90)), "OutOfRange")
	end)

	t.test("Cone: a target behind the attacker is rejected", function()
		local def = ability("Cone")
		Harness.expectFalse(hit(def, v(-5, 0, 0)))
		Harness.expectFalse(hit(def, atAngle(5, 180)))
		Harness.expectFalse(hit(def, v(-5, 0, 0), 1.5), "even with a body radius")
	end)

	t.test("Cone: beyond range is rejected even when centered", function()
		local def = ability("Cone")
		Harness.expectTrue(hit(def, v(10, 0, 0)))
		Harness.expectFalse(hit(def, v(10.5, 0, 0)))
	end)

	t.test("Cone: the edge of a big target counts", function()
		local def = ability("Cone")
		Harness.expectFalse(hit(def, atAngle(5, 50), 0))
		Harness.expectTrue(hit(def, atAngle(5, 50), 2), "radius 2 at 5 studs adds about 23 degrees")
	end)

	t.test("Cone: a 360 degree cone hits everything in range", function()
		local def = ability("Cone", { coneAngle = 360 })
		Harness.expectTrue(hit(def, v(-5, 0, 0)))
		Harness.expectTrue(hit(def, v(0, 0, 5)))
		Harness.expectFalse(hit(def, v(-11, 0, 0)))
	end)

	t.test("Cone: a target standing on the attacker is hit", function()
		local def = ability("Cone")
		Harness.expectTrue(hit(def, v(0, 0, 0)))
	end)

	t.test("Cone without an angle fails closed", function()
		local def = ability("Cone")
		local broken: any = table.clone(def :: any)
		broken.coneAngle = nil
		Harness.expectFalse(hit(broken, v(5, 0, 0)))
	end)

	-- Line of sight --------------------------------------------------------

	t.test("a wall in between is rejected when line of sight is required", function()
		local def = ability("Ray", { requiresLineOfSight = true })
		local wall: Types.LineOfSightFn = function()
			return false
		end
		Harness.expectFalse(hit(def, v(6, 0, 0), 1, wall))
		Harness.expectEqual(reason(def, v(6, 0, 0), 1, wall), "NoLineOfSight")
	end)

	t.test("a clear view is accepted when line of sight is required", function()
		local def = ability("Ray", { requiresLineOfSight = true })
		local clear: Types.LineOfSightFn = function()
			return true
		end
		Harness.expectTrue(hit(def, v(6, 0, 0), 1, clear))
	end)

	t.test("a wall is ignored when line of sight is not required", function()
		local def = ability("Ray", { requiresLineOfSight = false })
		local wall: Types.LineOfSightFn = function()
			return false
		end
		Harness.expectTrue(hit(def, v(6, 0, 0), 1, wall))
		local plain = ability("Ray")
		Harness.expectTrue(hit(plain, v(6, 0, 0), 1, wall))
	end)

	t.test("line of sight is required but cannot be checked: fail closed", function()
		local def = ability("Ray", { requiresLineOfSight = true })
		Harness.expectFalse(hit(def, v(6, 0, 0), 1, nil))
		Harness.expectEqual(reason(def, v(6, 0, 0), 1, nil), "NoLineOfSight")
	end)

	t.test("the raycast is skipped when the shape already misses", function()
		local def = ability("Sphere", { requiresLineOfSight = true })
		local calls = 0
		local spy: Types.LineOfSightFn = function()
			calls += 1
			return true
		end
		Harness.expectFalse(hit(def, v(50, 0, 0), 0, spy))
		Harness.expectEqual(calls, 0)
		Harness.expectTrue(hit(def, v(5, 0, 0), 0, spy))
		Harness.expectEqual(calls, 1)
	end)

	t.test("the raycast gets the attacker origin and the target position", function()
		local def = ability("Sphere", { requiresLineOfSight = true })
		local seenFrom: Vec3? = nil
		local seenTo: Vec3? = nil
		local spy: Types.LineOfSightFn = function(from, to)
			seenFrom = from
			seenTo = to
			return true
		end
		HitValidator.evaluateTarget(def, v(1, 2, 3), FORWARD, v(4, 2, 3), 0, spy)
		assert(seenFrom and seenTo)
		Harness.expectEqual(seenFrom.x, 1)
		Harness.expectEqual(seenTo.x, 4)
	end)

	-- Garbage input --------------------------------------------------------

	t.test("a NaN or huge aim vector is rejected", function()
		local def = ability("Sphere")
		Harness.expectFalse(hit(def, v(5, 0, 0), 0, nil, v(0 / 0, 0, 0)))
		Harness.expectFalse(hit(def, v(5, 0, 0), 0, nil, v(math.huge, 0, 0)))
		Harness.expectFalse(hit(def, v(5, 0, 0), 0, nil, v(1e9, 0, 0)))
		Harness.expectFalse(hit(def, v(5, 0, 0), 0, nil, v(0, 0, 0)))
		Harness.expectTrue(hit(def, v(5, 0, 0)), "sanity: the same target is hit with a normal aim")
	end)

	t.test("NaN or infinite positions and radius are rejected", function()
		local def = ability("Sphere")
		Harness.expectFalse(hit(def, v(0 / 0, 0, 0)))
		Harness.expectFalse(hit(def, v(math.huge, 0, 0)))
		Harness.expectFalse(hit(def, v(1e300, 1e300, 1e300)))
		Harness.expectFalse(hit(def, v(5, 0, 0), 0 / 0))
		Harness.expectFalse(hit(def, v(5, 0, 0), -1))
		local ok = HitValidator.evaluateTarget(def, v(0 / 0, 0, 0), FORWARD, v(5, 0, 0), 0, nil)
		Harness.expectFalse(ok)
	end)

	t.test("a non-unit aim still works (it is normalized)", function()
		local def = ability("Ray")
		Harness.expectTrue(hit(def, v(6, 0, 0), 1, nil, v(7, 0, 0)))
	end)
end
