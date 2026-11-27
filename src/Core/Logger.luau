--!strict
--[[
	Logger.luau
	A tiny logger. Messages go to a "sink" function, so tests can capture them
	and the game can send them anywhere.

	The default sink uses `print`. In Roblox, StrikeCore.init passes `warn`
	instead, so warnings show up in yellow in the Output window.

	- warn  : something went wrong but the server kept working. Always logged.
	- debug : extra detail. Only logged when debug logging is enabled in Config.
]]

local Logger = {}
Logger.__index = Logger

export type Sink = (level: string, message: string) -> ()

export type Logger = typeof(setmetatable(
	{} :: {
		_sink: Sink,
		_debugEnabled: boolean,
	},
	Logger
))

local function defaultSink(level: string, message: string)
	print(string.format("[StrikeCore] [%s] %s", level, message))
end

function Logger.new(sink: Sink?, debugEnabled: boolean?): Logger
	return setmetatable({
		_sink = sink or defaultSink,
		_debugEnabled = debugEnabled == true,
	}, Logger)
end

function Logger.warn(self: Logger, message: string)
	self._sink("warn", message)
end

function Logger.debug(self: Logger, message: string)
	if self._debugEnabled then
		self._sink("debug", message)
	end
end

return Logger
