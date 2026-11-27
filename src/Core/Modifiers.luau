--!strict
--[[
	Modifiers.luau
	Keeps the damage modifiers (armor, buffs, crits, ...) in the order they run.

	Order: lower `priority` first. Equal priorities run in the order they were
	added, so the result never depends on luck.
]]

local Types = require("../Types")

type Modifier = Types.Modifier

type Entry = {
	modifier: Modifier,
	sequence: number, -- insertion order, breaks priority ties
}

local Modifiers = {}
Modifiers.__index = Modifiers

export type Modifiers = typeof(setmetatable(
	{} :: {
		_entries: { [string]: Entry },
		_nextSequence: number,
		_sorted: { Modifier }?, -- cache, cleared whenever the set changes
	},
	Modifiers
))

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

function Modifiers.new(): Modifiers
	return setmetatable({
		_entries = {},
		_nextSequence = 1,
		_sorted = nil,
	}, Modifiers)
end

-- Adds a modifier. Errors on a bad definition or a duplicate id.
function Modifiers.add(self: Modifiers, modifier: Modifier)
	local raw: any = modifier
	if type(raw) ~= "table" then
		error("StrikeCore: modifier must be a table", 2)
	end
	if type(raw.id) ~= "string" or raw.id == "" then
		error("StrikeCore: modifier id must be a non-empty string", 2)
	end
	if type(raw.priority) ~= "number" or not isFinite(raw.priority) then
		error(string.format("StrikeCore: modifier '%s' priority must be a finite number", raw.id), 2)
	end
	if type(raw.apply) ~= "function" then
		error(string.format("StrikeCore: modifier '%s' needs an apply function", raw.id), 2)
	end
	if self._entries[raw.id] ~= nil then
		error(string.format("StrikeCore: modifier '%s' is already added", raw.id), 2)
	end

	-- Store our own copy so editing the original table later changes nothing.
	local copy: Modifier = (table.freeze({
		id = raw.id,
		priority = raw.priority,
		apply = raw.apply,
	}) :: any) :: Modifier

	self._entries[raw.id] = { modifier = copy, sequence = self._nextSequence }
	self._nextSequence += 1
	self._sorted = nil
end

-- Returns true if a modifier with that id existed.
function Modifiers.remove(self: Modifiers, id: string): boolean
	if self._entries[id] == nil then
		return false
	end
	self._entries[id] = nil
	self._sorted = nil
	return true
end

function Modifiers.count(self: Modifiers): number
	local n = 0
	for _ in self._entries do
		n += 1
	end
	return n
end

-- All modifiers in the order they run. The returned list is read-only.
function Modifiers.list(self: Modifiers): { Modifier }
	local cached = self._sorted
	if cached ~= nil then
		return cached
	end

	local entries: { Entry } = {}
	for _, entry in self._entries do
		table.insert(entries, entry)
	end
	table.sort(entries, function(a: Entry, b: Entry)
		if a.modifier.priority ~= b.modifier.priority then
			return a.modifier.priority < b.modifier.priority
		end
		return a.sequence < b.sequence
	end)

	local result: { Modifier } = {}
	for _, entry in entries do
		table.insert(result, entry.modifier)
	end

	local frozen = (table.freeze(result) :: any) :: { Modifier }
	self._sorted = frozen
	return frozen
end

return Modifiers
