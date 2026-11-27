--!strict
--[[
	Registry.luau
	Holds the abilities a game has registered.

	- Every definition is validated first (see Validate.luau) and bad ones are
	  rejected with a clear error, so mistakes show up at startup.
	- The Registry stores a frozen COPY. Changing the original table later
	  cannot change how an ability behaves on the server.
	- It is a class (`Registry.new()`), so each test gets a fresh registry.
]]

local Types = require("../Types")
local Validate = require("./Validate")

type AbilityDef = Types.AbilityDef

local Registry = {}
Registry.__index = Registry

export type Registry = typeof(setmetatable(
	{} :: {
		_abilities: { [string]: AbilityDef },
	},
	Registry
))

local function snapshot(def: AbilityDef): AbilityDef
	local tags: { string }? = nil
	if def.tags ~= nil then
		tags = table.freeze(table.clone(def.tags))
	end

	-- table.freeze returns a read-only type; we treat the frozen copy as a normal AbilityDef.
	return (
		table.freeze({
			id = def.id,
			damage = def.damage,
			range = def.range,
			cooldown = def.cooldown,
			windup = def.windup,
			hitShape = def.hitShape,
			coneAngle = def.coneAngle,
			requiresLineOfSight = def.requiresLineOfSight,
			tags = tags,
		}) :: any
	) :: AbilityDef
end

function Registry.new(): Registry
	return setmetatable({
		_abilities = {},
	}, Registry)
end

-- Validates and stores an ability. Errors if the definition is invalid or the id is taken.
function Registry.register(self: Registry, def: AbilityDef): ()
	local ok, reason = Validate.check(def)
	if not ok then
		local label = ""
		local rawId = if type(def :: any) == "table" then (def :: any).id else nil
		if type(rawId) == "string" then
			label = " '" .. rawId .. "'"
		end
		error(string.format("StrikeCore: invalid ability%s: %s", label, reason or "unknown error"), 2)
	end

	if self._abilities[def.id] ~= nil then
		error(string.format("StrikeCore: ability '%s' is already registered", def.id), 2)
	end

	self._abilities[def.id] = snapshot(def)
end

function Registry.get(self: Registry, id: string): AbilityDef?
	if type(id) ~= "string" then
		return nil
	end
	return self._abilities[id]
end

function Registry.has(self: Registry, id: string): boolean
	return self:get(id) ~= nil
end

function Registry.count(self: Registry): number
	local n = 0
	for _ in self._abilities do
		n += 1
	end
	return n
end

-- All abilities, sorted by id so the order is always the same.
function Registry.list(self: Registry): { AbilityDef }
	local result: { AbilityDef } = {}
	for _, def in self._abilities do
		table.insert(result, def)
	end
	table.sort(result, function(a: AbilityDef, b: AbilityDef)
		return a.id < b.id
	end)
	return result
end

return Registry
