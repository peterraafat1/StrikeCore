--!strict
-- Loads the REAL entry point (src/init.luau), the way a game would require it.
-- This proves the @self requires resolve and that nothing touches Roblox at load time.
-- (Starting the server needs Roblox, so that part is tested with fakes in Framework.spec.)
local Harness = require("./Harness")
local StrikeCore = require("../src")

return function(t: Harness.Suite)
	t.test("the module loads and exposes the public API", function()
		local functions = {
			"registerAbility",
			"addModifier",
			"removeModifier",
			"init",
			"isInitialized",
			"request",
			"registerNpc",
			"unregisterNpc",
			"setInvulnerable",
			"connectClient",
			"shutdown",
		}
		local api: any = StrikeCore
		for _, name in functions do
			Harness.expectEqual(typeof(api[name]), "function", name .. " should be a function")
		end
		Harness.expectEqual(typeof(api.onHit), "table")
		Harness.expectEqual(typeof(api.onRejected), "table")
	end)

	t.test("it starts not initialized", function()
		Harness.expectFalse(StrikeCore.isInitialized())
	end)

	t.test("abilities can be registered before init, bad ones are rejected", function()
		StrikeCore.registerAbility({ id = "SmokeSlash", damage = 5, range = 6, cooldown = 1, hitShape = "Sphere" })
		Harness.expectThrows(function()
			StrikeCore.registerAbility({ id = "SmokeSlash", damage = 5, range = 6, cooldown = 1, hitShape = "Sphere" })
		end, "already registered")
		Harness.expectThrows(function()
			StrikeCore.registerAbility({ id = "SmokeBad", damage = -5, range = 6, cooldown = 1, hitShape = "Sphere" })
		end, "invalid ability")
	end)

	t.test("signals work before init", function()
		local got = 0
		local connection = StrikeCore.onRejected:Connect(function(_player, _reason)
			got += 1
		end)
		StrikeCore.onRejected:Fire("alice" :: any, "Cooldown")
		connection:Disconnect()
		Harness.expectEqual(got, 1)
	end)

	t.test("request before init gives a clear error", function()
		Harness.expectThrows(function()
			StrikeCore.request("alice" :: any, { abilityId = "SmokeSlash", aimDirection = {} :: any, clientTime = 0 })
		end, "StrikeCore.init()")
	end)
end
