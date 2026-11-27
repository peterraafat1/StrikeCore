--!strict
--[[
	Validate.luau
	Checks an ability definition BEFORE it is stored. Pure logic: no Roblox
	APIs, so it is fully testable outside Roblox.

	`Validate.check(def)` returns `true` when the definition is fine, or
	`false, reason` with a human-readable explanation of the first problem.
]]

local Validate = {}

local MAX_ID_LENGTH = 64

local ALLOWED_FIELDS: { [string]: boolean } = {
	id = true,
	damage = true,
	range = true,
	cooldown = true,
	windup = true,
	hitShape = true,
	coneAngle = true,
	requiresLineOfSight = true,
	tags = true,
}

local VALID_SHAPES: { [string]: boolean } = {
	Ray = true,
	Sphere = true,
	Cone = true,
}

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function describe(value: any): string
	local kind = type(value)
	if kind == "number" or kind == "string" or kind == "boolean" then
		return tostring(value)
	end
	return kind
end

function Validate.check(def: any): (boolean, string?)
	if type(def) ~= "table" then
		return false, "definition must be a table (got " .. type(def) .. ")"
	end

	-- Unknown fields are almost always typos ("cooldwn"), so reject them.
	for key in def do
		if type(key) ~= "string" or not ALLOWED_FIELDS[key] then
			return false, string.format("unknown field '%s'", tostring(key))
		end
	end

	-- id
	local id = def.id
	if type(id) ~= "string" or id == "" then
		return false, "id must be a non-empty string"
	end
	if #id > MAX_ID_LENGTH then
		return false, string.format("id must be at most %d characters", MAX_ID_LENGTH)
	end

	-- damage (zero is allowed on purpose, e.g. a pure-utility ability)
	local damage = def.damage
	if not isFiniteNumber(damage) or damage < 0 then
		return false, "damage must be a finite number >= 0 (got " .. describe(damage) .. ")"
	end

	-- range
	local range = def.range
	if not isFiniteNumber(range) or range <= 0 then
		return false, "range must be a finite number > 0 (got " .. describe(range) .. ")"
	end

	-- cooldown
	local cooldown = def.cooldown
	if not isFiniteNumber(cooldown) or cooldown < 0 then
		return false, "cooldown must be a finite number >= 0 (got " .. describe(cooldown) .. ")"
	end

	-- windup (optional)
	local windup = def.windup
	if windup ~= nil and (not isFiniteNumber(windup) or windup < 0) then
		return false, "windup must be a finite number >= 0 (got " .. describe(windup) .. ")"
	end

	-- hitShape
	local hitShape = def.hitShape
	if type(hitShape) ~= "string" or not VALID_SHAPES[hitShape] then
		return false, "hitShape must be \"Ray\", \"Sphere\" or \"Cone\" (got " .. describe(hitShape) .. ")"
	end

	-- coneAngle: required for Cone, validated whenever present
	local coneAngle = def.coneAngle
	if hitShape == "Cone" and coneAngle == nil then
		return false, "coneAngle is required when hitShape is \"Cone\""
	end
	if coneAngle ~= nil and (not isFiniteNumber(coneAngle) or coneAngle <= 0 or coneAngle > 360) then
		return false, "coneAngle must be a number in (0, 360] degrees (got " .. describe(coneAngle) .. ")"
	end

	-- requiresLineOfSight (optional)
	local los = def.requiresLineOfSight
	if los ~= nil and type(los) ~= "boolean" then
		return false, "requiresLineOfSight must be a boolean (got " .. describe(los) .. ")"
	end

	-- tags (optional): an array of non-empty strings, no gaps
	local tags = def.tags
	if tags ~= nil then
		if type(tags) ~= "table" then
			return false, "tags must be an array of strings (got " .. describe(tags) .. ")"
		end
		local count = 0
		for key, tag in tags do
			if type(key) ~= "number" or type(tag) ~= "string" or tag == "" then
				return false, "tags must be an array of non-empty strings"
			end
			count += 1
		end
		if count ~= #tags then
			return false, "tags must be an array with no gaps"
		end
	end

	return true, nil
end

return Validate
