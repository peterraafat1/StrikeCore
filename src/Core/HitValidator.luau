--!strict
--[[
	HitValidator.luau
	Decides whether an ability can hit a target. Pure math: no Roblox APIs,
	so it is fully testable outside Roblox. Everything is measured from the
	attacker's origin, which the SERVER computes (never the client).

	Three tools:
	  normalizeAim(aim)           -> unit direction, or nil if the aim is garbage
	  isWithinTimeWindow(...)     -> is the client's timestamp close enough to server time?
	  evaluateTarget(...)         -> does this ability hit this target? (shape, then line of sight)

	Targets are treated as a sphere of `targetRadius` studs around their position
	(roughly the body size), so hitting the edge of a character counts.

	Every function FAILS CLOSED: NaN, infinity or nonsense input means "no hit".
]]

local Types = require("../Types")

type Vec3 = Types.Vec3
type AbilityDef = Types.AbilityDef
type LineOfSightFn = Types.LineOfSightFn

local HitValidator = {}

-- Aim vectors outside this length range are rejected as garbage.
-- (A real client sends a unit vector, length 1. Anything absurd is a cheat or a bug.)
local MIN_AIM_MAGNITUDE = 0.001
local MAX_AIM_MAGNITUDE = 1000

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

local function isFiniteVec(v: Vec3): boolean
	return isFinite(v.x) and isFinite(v.y) and isFinite(v.z)
end

-- Returns the aim as a unit vector, or nil if it is NaN, infinite, zero-length or huge.
function HitValidator.normalizeAim(aim: Vec3): Vec3?
	if not isFiniteVec(aim) then
		return nil
	end

	-- Squaring can overflow to infinity for huge values; that is rejected below.
	local magnitude = math.sqrt(aim.x * aim.x + aim.y * aim.y + aim.z * aim.z)
	if not isFinite(magnitude) or magnitude < MIN_AIM_MAGNITUDE or magnitude > MAX_AIM_MAGNITUDE then
		return nil
	end

	return { x = aim.x / magnitude, y = aim.y / magnitude, z = aim.z / magnitude }
end

-- The client timestamp (from workspace:GetServerTimeNow()) must be within
-- `tolerance` seconds of the server's time, in either direction.
function HitValidator.isWithinTimeWindow(clientTime: number, serverTime: number, tolerance: number): boolean
	if not isFinite(clientTime) or not isFinite(serverTime) or not isFinite(tolerance) or tolerance < 0 then
		return false
	end
	return math.abs(serverTime - clientTime) <= tolerance
end

-- Does the ability's shape reach the target? (No line-of-sight check here.)
local function shapeHits(def: AbilityDef, dir: Vec3, dx: number, dy: number, dz: number, radius: number): boolean
	local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
	if not isFinite(distance) then
		return false
	end

	local range = def.range

	if def.hitShape == "Sphere" then
		return distance <= range + radius
	elseif def.hitShape == "Ray" then
		-- Closest point on the ray segment (0..range studs along the aim) to the target.
		local along = dx * dir.x + dy * dir.y + dz * dir.z
		along = math.clamp(along, 0, range)
		local px = dx - dir.x * along
		local py = dy - dir.y * along
		local pz = dz - dir.z * along
		return math.sqrt(px * px + py * py + pz * pz) <= radius
	elseif def.hitShape == "Cone" then
		local coneAngle = def.coneAngle
		if coneAngle == nil then
			return false -- a Cone without an angle is invalid; fail closed
		end
		if distance > range + radius then
			return false
		end
		if distance <= radius then
			return true -- the attacker is inside the target's body
		end

		local cosAngle = math.clamp((dx * dir.x + dy * dir.y + dz * dir.z) / distance, -1, 1)
		local angleToTarget = math.deg(math.acos(cosAngle))
		-- A big target is also hit when only its edge is inside the cone.
		local edgeAllowance = math.deg(math.asin(math.min(1, radius / distance)))
		return angleToTarget <= coneAngle / 2 + edgeAllowance
	end

	return false
end

-- Full per-target check. Returns `true`, or `false` with a reason:
--   "OutOfRange"     : the shape does not reach the target (also bad numbers)
--   "NoLineOfSight"  : the shape reaches it but a wall is in the way
-- `aim` does not need to be normalized. `hasLineOfSight` is only called when the
-- ability requires line of sight AND the shape already reaches the target.
function HitValidator.evaluateTarget(
	def: AbilityDef,
	origin: Vec3,
	aim: Vec3,
	target: Vec3,
	targetRadius: number,
	hasLineOfSight: LineOfSightFn?
): (boolean, string?)
	if not isFiniteVec(origin) or not isFiniteVec(target) or not isFinite(targetRadius) or targetRadius < 0 then
		return false, "OutOfRange"
	end

	local dir = HitValidator.normalizeAim(aim)
	if dir == nil then
		return false, "OutOfRange"
	end

	if not shapeHits(def, dir, target.x - origin.x, target.y - origin.y, target.z - origin.z, targetRadius) then
		return false, "OutOfRange"
	end

	if def.requiresLineOfSight == true then
		if hasLineOfSight == nil or not hasLineOfSight(origin, target) then
			return false, "NoLineOfSight" -- no way to check = no hit
		end
	end

	return true, nil
end

return HitValidator
