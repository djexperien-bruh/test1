-- Expanimator Studio — Signal
-- Minimal, dependency-free signal implementation used by the editor state.
-- Handlers are called in subscription order and pcall-protected so one broken
-- listener can never take down the whole editor.

local Signal = {}
Signal.__index = Signal

local function reportError(message: string)
	if typeof(warn) == "function" then
		warn(message)
	else
		print(message)
	end
end

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

function Signal.new(name: string?)
	local self = setmetatable({
		Name = name or "Signal",
		_handlers = {},
		_nextId = 1,
	}, Signal)
	return self
end

function Signal:Connect(fn: (...any) -> ())
	local handler = { Id = self._nextId, Fn = fn, Connected = true }
	self._nextId += 1
	self._handlers[handler] = true

	local connection = {}
	connection.Connected = true
	function connection:Disconnect()
		if not self or not self.Connected then
			return
		end
		self.Connected = false
		handler.Connected = false
		self._signal._handlers[handler] = nil
	end
	connection._signal = self

	return connection
end

function Signal:Once(fn: (...any) -> ())
	local connection
	connection = self:Connect(function(...)
		if connection then
			connection:Disconnect()
		end
		fn(...)
	end)
	return connection
end

function Signal:Fire(...)
	-- Snapshot to make Disconnect-during-fire safe.
	local list = {}
	for handler in pairs(self._handlers) do
		if handler.Connected then
			table.insert(list, handler)
		end
	end
	table.sort(list, function(a, b)
		return a.Id < b.Id
	end)
	for _, handler in ipairs(list) do
		if handler.Connected then
			local ok, err = pcall(handler.Fn, ...)
			if not ok then
				reportError(("[Expanimator] %s handler error: %s"):format(self.Name, tostring(err)))
			end
		end
	end
end

function Signal:DisconnectAll()
	for handler in pairs(self._handlers) do
		handler.Connected = false
	end
	self._handlers = {}
end

function Signal:Destroy()
	self:DisconnectAll()
end

return Signal
