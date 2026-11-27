--!strict
local Harness = require("./Harness")
local Logger = require("../src/Core/Logger")

local function capture(debugEnabled: boolean?)
	local lines: { string } = {}
	local logger = Logger.new(function(level: string, message: string)
		table.insert(lines, level .. ": " .. message)
	end, debugEnabled)
	return logger, lines
end

return function(t: Harness.Suite)
	t.test("warn always reaches the sink", function()
		local logger, lines = capture()
		logger:warn("something odd")
		Harness.expectEqual(#lines, 1)
		Harness.expectEqual(lines[1], "warn: something odd")
	end)

	t.test("debug is silent by default", function()
		local logger, lines = capture()
		logger:debug("details")
		Harness.expectEqual(#lines, 0)

		local explicitOff, offLines = capture(false)
		explicitOff:debug("details")
		Harness.expectEqual(#offLines, 0)
	end)

	t.test("debug is logged when enabled", function()
		local logger, lines = capture(true)
		logger:debug("details")
		Harness.expectEqual(#lines, 1)
		Harness.expectEqual(lines[1], "debug: details")
	end)

	t.test("messages arrive in order", function()
		local logger, lines = capture(true)
		logger:warn("one")
		logger:debug("two")
		logger:warn("three")
		Harness.expectEqual(table.concat(lines, " | "), "warn: one | debug: two | warn: three")
	end)
end
