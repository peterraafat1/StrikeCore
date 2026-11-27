--!strict
--[[
	RateLimiter.luau
	A "token bucket" per player, so request spam is dropped early.

	How it works:
	- Each player has a bucket that holds up to `burst` tokens and starts full.
	- Every request costs 1 token. No token left = request refused.
	- Tokens come back over time at `refillPerSecond`, never above `burst`.

	Example: burst = 10, refillPerSecond = 5 means a player may send 10
	requests at once, then about 5 per second after that.

	Like Cooldowns, the time is PASSED IN (`now`), so it is pure and testable.
	Players are identified by a number (UserId). Fails closed on NaN time.
	Call `clearPlayer` when a player leaves.
]]

local RateLimiter = {}
RateLimiter.__index = RateLimiter

type Bucket = {
	tokens: number,
	lastTime: number,
}

export type RateLimiter = typeof(setmetatable(
	{} :: {
		_burst: number,
		_refillPerSecond: number,
		_buckets: { [number]: Bucket },
	},
	RateLimiter
))

local function isFinite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

function RateLimiter.new(burst: number, refillPerSecond: number): RateLimiter
	if not isFinite(burst) or burst < 1 then
		error("StrikeCore: RateLimiter burst must be a finite number >= 1", 2)
	end
	if not isFinite(refillPerSecond) or refillPerSecond <= 0 then
		error("StrikeCore: RateLimiter refillPerSecond must be a finite number > 0", 2)
	end

	return setmetatable({
		_burst = burst,
		_refillPerSecond = refillPerSecond,
		_buckets = {},
	}, RateLimiter)
end

-- How many tokens the bucket would hold at time `now`, without changing anything.
local function tokensAt(self: RateLimiter, bucket: Bucket, now: number): number
	local elapsed = now - bucket.lastTime
	if elapsed <= 0 then
		return bucket.tokens -- time did not move forward: no refill
	end
	return math.min(self._burst, bucket.tokens + elapsed * self._refillPerSecond)
end

-- Tries to spend one token. Returns true if the request is allowed.
function RateLimiter.tryConsume(self: RateLimiter, playerId: number, now: number): boolean
	if now ~= now then
		return false -- NaN time: refuse and change nothing
	end

	local bucket = self._buckets[playerId]
	if bucket == nil then
		-- First request from this player: they start with a full bucket.
		self._buckets[playerId] = { tokens = self._burst - 1, lastTime = now }
		return true
	end

	local tokens = tokensAt(self, bucket, now)
	if now > bucket.lastTime then
		bucket.lastTime = now
	end

	if tokens >= 1 then
		bucket.tokens = tokens - 1
		return true
	end

	bucket.tokens = tokens -- refused: keep the refill we computed, spend nothing
	return false
end

-- Current token count (for debugging and tests). Does not change anything.
function RateLimiter.tokens(self: RateLimiter, playerId: number, now: number): number
	local bucket = self._buckets[playerId]
	if bucket == nil then
		return self._burst
	end
	return tokensAt(self, bucket, now)
end

-- Forgets a player. Call this when they leave the game.
function RateLimiter.clearPlayer(self: RateLimiter, playerId: number)
	self._buckets[playerId] = nil
end

return RateLimiter
