--!strict
--[[
	Harness.luau
	A very small test harness, so StrikeCore has no test dependencies.

	A spec file returns a function that receives a Suite and registers tests:

		return function(t: Harness.Suite)
			t.test("does something", function()
				Harness.expectEqual(1 + 1, 2)
			end)
		end

	A test fails when it throws. The assertion helpers below throw with a
	readable message.
]]

local Harness = {}

export type Suite = {
	test: (name: string, fn: () -> ()) -> (),
}

export type Spec = {
	name: string,
	define: (Suite) -> (),
}

local function show(value: any): string
	if type(value) == "string" then
		return string.format("%q", value)
	end
	return tostring(value)
end

function Harness.expectEqual(actual: any, expected: any, message: string?)
	-- NaN is the only value not equal to itself; treat NaN == NaN as equal here.
	local bothNaN = actual ~= actual and expected ~= expected
	if actual ~= expected and not bothNaN then
		error(
			string.format("%sexpected %s, got %s", if message then message .. ": " else "", show(expected), show(actual)),
			2
		)
	end
end

function Harness.expectTrue(value: any, message: string?)
	if value ~= true then
		error(string.format("%sexpected true, got %s", if message then message .. ": " else "", show(value)), 2)
	end
end

function Harness.expectFalse(value: any, message: string?)
	if value ~= false then
		error(string.format("%sexpected false, got %s", if message then message .. ": " else "", show(value)), 2)
	end
end

function Harness.expectNil(value: any, message: string?)
	if value ~= nil then
		error(string.format("%sexpected nil, got %s", if message then message .. ": " else "", show(value)), 2)
	end
end

-- Passes only if `fn` throws AND the error message contains `substring` (plain text match).
function Harness.expectThrows(fn: () -> (), substring: string)
	local ok, err = pcall(fn :: any)
	if ok then
		error(string.format("expected an error containing %s, but nothing was thrown", show(substring)), 2)
	end
	if not string.find(tostring(err), substring, 1, true) then
		error(string.format("expected an error containing %s, got %s", show(substring), show(tostring(err))), 2)
	end
end

-- Runs every spec, prints a report, returns (passed, failed).
function Harness.runAll(specs: { Spec }): (number, number)
	local passed = 0
	local failed = 0

	for _, spec in specs do
		print(spec.name)

		local tests: { { name: string, fn: () -> () } } = {}
		local suite: Suite = {
			test = function(name, fn)
				table.insert(tests, { name = name, fn = fn })
			end,
		}
		spec.define(suite)

		for _, entry in tests do
			local ok, err = pcall(entry.fn :: any)
			if ok then
				passed += 1
				print("  PASS  " .. entry.name)
			else
				failed += 1
				print("  FAIL  " .. entry.name)
				print("        " .. tostring(err))
			end
		end
	end

	print(string.format("\n%d passed, %d failed", passed, failed))
	return passed, failed
end

return Harness
