--!strict
local Harness = require("./Harness")
local Signal = require("../src/Core/Signal")

return function(t: Harness.Suite)
	t.test("Fire calls a listener with the arguments", function()
		local signal = Signal.new() :: Signal.Signal<number, string>
		local got = ""
		signal:Connect(function(n, s)
			got = tostring(n) .. s
		end)
		signal:Fire(5, "x")
		Harness.expectEqual(got, "5x")
	end)

	t.test("firing with no listeners is fine", function()
		local signal = Signal.new() :: Signal.Signal<number>
		signal:Fire(1)
	end)

	t.test("listeners run in the order they connected", function()
		local signal = Signal.new() :: Signal.Signal<>
		local order: { string } = {}
		signal:Connect(function()
			table.insert(order, "a")
		end)
		signal:Connect(function()
			table.insert(order, "b")
		end)
		signal:Connect(function()
			table.insert(order, "c")
		end)
		signal:Fire()
		Harness.expectEqual(table.concat(order, ""), "abc")
	end)

	t.test("Disconnect stops a listener and flips Connected", function()
		local signal = Signal.new() :: Signal.Signal<>
		local calls = 0
		local connection = signal:Connect(function()
			calls += 1
		end)
		Harness.expectTrue(connection.Connected)
		signal:Fire()
		connection:Disconnect()
		Harness.expectFalse(connection.Connected)
		signal:Fire()
		Harness.expectEqual(calls, 1)
	end)

	t.test("disconnecting twice is harmless", function()
		local signal = Signal.new() :: Signal.Signal<>
		local connection = signal:Connect(function() end)
		connection:Disconnect()
		connection:Disconnect()
		signal:Fire()
	end)

	t.test("Once fires a single time", function()
		local signal = Signal.new() :: Signal.Signal<number>
		local total = 0
		signal:Once(function(n)
			total += n
		end)
		signal:Fire(5)
		signal:Fire(5)
		Harness.expectEqual(total, 5)
	end)

	t.test("a listener that errors does not stop the others, and is reported", function()
		local errors: { string } = {}
		local signal = Signal.new(function(message)
			table.insert(errors, message)
		end) :: Signal.Signal<>
		local ran: { string } = {}
		signal:Connect(function()
			table.insert(ran, "first")
		end)
		signal:Connect(function()
			error("boom")
		end)
		signal:Connect(function()
			table.insert(ran, "third")
		end)
		signal:Fire()
		Harness.expectEqual(table.concat(ran, ","), "first,third")
		Harness.expectEqual(#errors, 1)
		Harness.expectTrue(string.find(errors[1], "boom", 1, true) ~= nil)
	end)

	t.test("disconnecting another listener while firing takes effect right away", function()
		local signal = Signal.new() :: Signal.Signal<>
		local secondCalls = 0
		local second: Signal.Connection
		signal:Connect(function()
			second:Disconnect()
		end)
		second = signal:Connect(function()
			secondCalls += 1
		end)
		signal:Fire()
		Harness.expectEqual(secondCalls, 0)
	end)

	t.test("connecting while firing does not run the new listener in that same fire", function()
		local signal = Signal.new() :: Signal.Signal<>
		local lateCalls = 0
		local connectedLate = false
		signal:Connect(function()
			if not connectedLate then
				connectedLate = true
				signal:Connect(function()
					lateCalls += 1
				end)
			end
		end)
		signal:Fire()
		Harness.expectEqual(lateCalls, 0)
		signal:Fire()
		Harness.expectEqual(lateCalls, 1)
	end)

	t.test("DisconnectAll removes every listener", function()
		local signal = Signal.new() :: Signal.Signal<>
		local calls = 0
		signal:Connect(function()
			calls += 1
		end)
		signal:Connect(function()
			calls += 1
		end)
		signal:DisconnectAll()
		signal:Fire()
		Harness.expectEqual(calls, 0)
	end)

	t.test("two signals are independent", function()
		local a = Signal.new() :: Signal.Signal<>
		local b = Signal.new() :: Signal.Signal<>
		local aCalls = 0
		a:Connect(function()
			aCalls += 1
		end)
		b:Fire()
		Harness.expectEqual(aCalls, 0)
		a:Fire()
		Harness.expectEqual(aCalls, 1)
	end)
end
