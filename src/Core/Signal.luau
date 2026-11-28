--!strict
--[[
	Signal.luau
	A small event, shaped like Roblox's own signals so it feels familiar:

		local connection = signal:Connect(function(a, b) ... end)
		signal:Fire(1, 2)
		connection:Disconnect()

	- Listeners run in the order they were connected.
	- A listener that errors does NOT stop the others. The error is passed to
	  `onError` (set it when you create the signal; StrikeCore wires it to the Logger).
	- It is safe to connect or disconnect while the signal is firing.
]]

local Signal = {}

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, callback: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, callback: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
}

local function defaultOnError(message: string)
	print("[StrikeCore] signal listener error: " .. message)
end

function Signal.new<T...>(onError: ((message: string) -> ())?): Signal<T...>
	local report = onError or defaultOnError

	-- Each listener is a small record so it can be switched off while firing.
	local listeners: { { callback: (T...) -> (), connection: Connection } } = {}

	local self = {} :: Signal<T...>

	function self.Connect(_self: Signal<T...>, callback: (T...) -> ()): Connection
		local connection: Connection
		connection = {
			Connected = true,
			Disconnect = function(c: Connection)
				c.Connected = false
				for index, entry in listeners do
					if entry.connection == c then
						table.remove(listeners, index)
						break
					end
				end
			end,
		}
		table.insert(listeners, { callback = callback, connection = connection })
		return connection
	end

	function self.Once(_self: Signal<T...>, callback: (T...) -> ()): Connection
		local connection: Connection
		connection = self:Connect(function(...: T...)
			connection:Disconnect()
			callback(...)
		end)
		return connection
	end

	function self.Fire(_self: Signal<T...>, ...: T...)
		-- Work on a copy, so listeners may connect/disconnect while we loop.
		local snapshot = table.clone(listeners)
		for _, entry in snapshot do
			if entry.connection.Connected then
				local ok, err = pcall(entry.callback :: any, ...)
				if not ok then
					report(tostring(err))
				end
			end
		end
	end

	function self.DisconnectAll(_self: Signal<T...>)
		for _, entry in table.clone(listeners) do
			entry.connection:Disconnect()
		end
	end

	return self
end

return Signal
