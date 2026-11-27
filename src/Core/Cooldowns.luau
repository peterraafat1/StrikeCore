--!strict
--[[
	Cooldowns.luau
	Tracks when each player may use each ability again.

	- Pure logic: the current time is PASSED IN (`now`), never read from the
	  clock here. In the game you pass `os.clock()`; in tests you pass any
	  number you like, so tests are fast and exact.
	- Players are identified by a number (their UserId), not a Player object.
	- A blocked attempt never extends the cooldown (otherwise a spammer could
	  keep themselves locked out, and a griefer could not be told apart).
	- Fails closed: if `now` is NaN, the answer is "not ready".
	- Call `clearPlayer` when a player leaves, so memory does not grow.
]]

local Cooldowns = {}
Cooldowns.__index = Cooldowns

export type Cooldowns = typeof(setmetatable(
	{} :: {
		-- playerId -> abilityId -> the time when the ability is ready again
		_readyAt: { [number]: { [string]: number } },
	},
	Cooldowns
))

function Cooldowns.new(): Cooldowns
	return setmetatable({
		_readyAt = {},
	}, Cooldowns)
end

-- true if the player may use the ability at time `now`.
-- Exactly at the end of the cooldown counts as ready.
function Cooldowns.isReady(self: Cooldowns, playerId: number, abilityId: string, now: number): boolean
	local perPlayer = self._readyAt[playerId]
	if perPlayer == nil then
		return now == now -- no record yet: ready (unless `now` is NaN)
	end
	local readyAt = perPlayer[abilityId]
	if readyAt == nil then
		return now == now
	end
	return now >= readyAt
end

-- Seconds left until the ability is ready (0 when ready).
function Cooldowns.remaining(self: Cooldowns, playerId: number, abilityId: string, now: number): number
	local perPlayer = self._readyAt[playerId]
	local readyAt = if perPlayer then perPlayer[abilityId] else nil
	if readyAt == nil or now >= readyAt then
		return 0
	end
	return readyAt - now
end

-- Uses the ability if it is ready: returns true and starts the cooldown.
-- If it is not ready, returns false and changes NOTHING.
function Cooldowns.tryUse(self: Cooldowns, playerId: number, abilityId: string, cooldown: number, now: number): boolean
	if cooldown ~= cooldown or cooldown < 0 or cooldown == math.huge then
		error("StrikeCore: cooldown must be a finite number >= 0", 2)
	end

	if not self:isReady(playerId, abilityId, now) then
		return false
	end

	local perPlayer = self._readyAt[playerId]
	if perPlayer == nil then
		perPlayer = {}
		self._readyAt[playerId] = perPlayer
	end
	perPlayer[abilityId] = now + cooldown
	return true
end

-- Makes one ability ready again right away (for example a "reset cooldowns" buff).
function Cooldowns.reset(self: Cooldowns, playerId: number, abilityId: string)
	local perPlayer = self._readyAt[playerId]
	if perPlayer ~= nil then
		perPlayer[abilityId] = nil
	end
end

-- Forgets everything about a player. Call this when they leave the game.
function Cooldowns.clearPlayer(self: Cooldowns, playerId: number)
	self._readyAt[playerId] = nil
end

return Cooldowns
