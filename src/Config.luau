--!strict
--[[
	Config.luau
	Default settings plus `resolve`, which merges a game's overrides on top
	of the defaults and rejects anything that does not make sense
	(unknown keys, wrong types, NaN, out-of-range numbers).
]]

local Types = require("./Types")

type Config = Types.Config
type PartialConfig = Types.PartialConfig

type Rule = {
	kind: string, -- "number" or "boolean"
	min: number?,
	max: number?,
	integer: boolean?,
}

local RULES: { [string]: Rule } = {
	rateLimitBurst = { kind = "number", min = 1, max = 1000, integer = true },
	rateLimitRefillPerSecond = { kind = "number", min = 0.01, max = 1000 },
	timeToleranceSeconds = { kind = "number", min = 0, max = 5 },
	targetRadius = { kind = "number", min = 0, max = 20 },
	debugLogging = { kind = "boolean" },
}

local Config = {}

-- table.freeze returns a read-only type; we treat the frozen table as a normal Config.
Config.defaults = (
	table.freeze({
		rateLimitBurst = 10,
		rateLimitRefillPerSecond = 5,
		timeToleranceSeconds = 0.25,
		targetRadius = 3,
		debugLogging = false,
	}) :: any
) :: Config

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function checkValue(key: string, value: any, rule: Rule)
	if type(value) ~= rule.kind then
		error(
			string.format("StrikeCore: config '%s' must be a %s (got %s)", key, rule.kind, typeof(value)),
			3
		)
	end

	if rule.kind ~= "number" then
		return
	end

	if not isFiniteNumber(value) then
		error(string.format("StrikeCore: config '%s' must be a finite number (got %s)", key, tostring(value)), 3)
	end

	local min = rule.min
	local max = rule.max
	if (min ~= nil and value < min) or (max ~= nil and value > max) then
		error(
			string.format(
				"StrikeCore: config '%s' must be between %s and %s (got %s)",
				key,
				tostring(min),
				tostring(max),
				tostring(value)
			),
			3
		)
	end

	if rule.integer == true and value ~= math.floor(value) then
		error(string.format("StrikeCore: config '%s' must be a whole number (got %s)", key, tostring(value)), 3)
	end
end

-- Returns a frozen Config. Errors on invalid input so mistakes show up at startup.
function Config.resolve(partial: PartialConfig?): Config
	if partial == nil then
		return Config.defaults
	end

	local raw: any = partial
	if type(raw) ~= "table" then
		error("StrikeCore: config must be a table or nil", 2)
	end

	local result: any = table.clone(Config.defaults)

	for key, value in raw do
		local rule = if type(key) == "string" then RULES[key] else nil
		if rule == nil then
			error(string.format("StrikeCore: unknown config key '%s'", tostring(key)), 2)
		end
		checkValue(key, value, rule)
		result[key] = value
	end

	return (table.freeze(result) :: any) :: Config
end

return Config
