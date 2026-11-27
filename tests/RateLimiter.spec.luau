--!strict
local Harness = require("./Harness")
local RateLimiter = require("../src/Core/RateLimiter")

local ALICE = 1
local BOB = 2

return function(t: Harness.Suite)
	t.test("allows a burst up to the bucket size", function()
		local limiter = RateLimiter.new(3, 2)
		Harness.expectTrue(limiter:tryConsume(ALICE, 10))
		Harness.expectTrue(limiter:tryConsume(ALICE, 10))
		Harness.expectTrue(limiter:tryConsume(ALICE, 10))
	end)

	t.test("blocks the request after the burst", function()
		local limiter = RateLimiter.new(3, 2)
		for _ = 1, 3 do
			limiter:tryConsume(ALICE, 10)
		end
		Harness.expectFalse(limiter:tryConsume(ALICE, 10))
		Harness.expectFalse(limiter:tryConsume(ALICE, 10))
	end)

	t.test("refills over time", function()
		local limiter = RateLimiter.new(3, 2) -- 2 tokens per second
		for _ = 1, 3 do
			limiter:tryConsume(ALICE, 10)
		end
		Harness.expectFalse(limiter:tryConsume(ALICE, 10))
		Harness.expectTrue(limiter:tryConsume(ALICE, 10.5)) -- 0.5s -> 1 token
		Harness.expectFalse(limiter:tryConsume(ALICE, 10.5)) -- used it
	end)

	t.test("a partial refill is not enough", function()
		local limiter = RateLimiter.new(1, 2)
		Harness.expectTrue(limiter:tryConsume(ALICE, 10))
		Harness.expectFalse(limiter:tryConsume(ALICE, 10.25)) -- only 0.5 token
		Harness.expectTrue(limiter:tryConsume(ALICE, 10.5)) -- now a full token
	end)

	t.test("refill never goes above the bucket size", function()
		local limiter = RateLimiter.new(3, 2)
		limiter:tryConsume(ALICE, 10)
		-- an hour later the bucket is full again, but not more than full
		Harness.expectEqual(limiter:tokens(ALICE, 3610), 3)
		for _ = 1, 3 do
			Harness.expectTrue(limiter:tryConsume(ALICE, 3610))
		end
		Harness.expectFalse(limiter:tryConsume(ALICE, 3610))
	end)

	t.test("refused requests spend nothing", function()
		local limiter = RateLimiter.new(2, 1)
		limiter:tryConsume(ALICE, 10)
		limiter:tryConsume(ALICE, 10)
		for _ = 1, 20 do
			Harness.expectFalse(limiter:tryConsume(ALICE, 10))
		end
		-- spam did not push the player "into debt": 1 second later, 1 token is back
		Harness.expectTrue(limiter:tryConsume(ALICE, 11))
	end)

	t.test("players have separate buckets", function()
		local limiter = RateLimiter.new(2, 1)
		limiter:tryConsume(ALICE, 10)
		limiter:tryConsume(ALICE, 10)
		Harness.expectFalse(limiter:tryConsume(ALICE, 10))
		Harness.expectTrue(limiter:tryConsume(BOB, 10))
		Harness.expectTrue(limiter:tryConsume(BOB, 10))
	end)

	t.test("a new player starts with a full bucket", function()
		local limiter = RateLimiter.new(5, 1)
		Harness.expectEqual(limiter:tokens(ALICE, 10), 5)
	end)

	t.test("clearPlayer gives a fresh full bucket", function()
		local limiter = RateLimiter.new(2, 1)
		limiter:tryConsume(ALICE, 10)
		limiter:tryConsume(ALICE, 10)
		Harness.expectFalse(limiter:tryConsume(ALICE, 10))
		limiter:clearPlayer(ALICE)
		Harness.expectTrue(limiter:tryConsume(ALICE, 10))
		Harness.expectTrue(limiter:tryConsume(ALICE, 10))
	end)

	t.test("fails closed when the time is NaN and changes nothing", function()
		local limiter = RateLimiter.new(2, 1)
		local nan = 0 / 0
		Harness.expectFalse(limiter:tryConsume(ALICE, nan))
		-- the NaN attempt did not create a bucket or spend a token
		Harness.expectEqual(limiter:tokens(ALICE, 10), 2)
		Harness.expectTrue(limiter:tryConsume(ALICE, 10))
		Harness.expectFalse(limiter:tryConsume(ALICE, nan))
		Harness.expectEqual(limiter:tokens(ALICE, 10), 1)
	end)

	t.test("time going backwards does not give free tokens", function()
		local limiter = RateLimiter.new(2, 1)
		limiter:tryConsume(ALICE, 10)
		limiter:tryConsume(ALICE, 10)
		Harness.expectFalse(limiter:tryConsume(ALICE, 5)) -- earlier time
		Harness.expectFalse(limiter:tryConsume(ALICE, 10))
		Harness.expectTrue(limiter:tryConsume(ALICE, 11))
	end)

	t.test("sustained spam is held to the refill rate", function()
		local limiter = RateLimiter.new(3, 2)
		local allowed = 0
		-- a request every 0.25s for 10 seconds (41 requests)
		for i = 0, 40 do
			if limiter:tryConsume(ALICE, 100 + i * 0.25) then
				allowed += 1
			end
		end
		-- the most a player can ever get: burst + refill * duration = 3 + 2 * 10
		Harness.expectTrue(allowed <= 23, "allowed " .. allowed .. " requests, more than the limit")
		Harness.expectTrue(allowed >= 22, "allowed only " .. allowed .. " requests, limiter is too strict")
	end)

	t.test("invalid settings are a programming error", function()
		Harness.expectThrows(function()
			RateLimiter.new(0, 1)
		end, "burst")
		Harness.expectThrows(function()
			RateLimiter.new(0 / 0, 1)
		end, "burst")
		Harness.expectThrows(function()
			RateLimiter.new(5, 0)
		end, "refillPerSecond")
		Harness.expectThrows(function()
			RateLimiter.new(5, math.huge)
		end, "refillPerSecond")
	end)
end
