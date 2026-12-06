-- Expanimator Studio — Trove
-- Collects connections, instances and callbacks and destroys them together.
-- Used by every UI panel and viewport controller to guarantee a clean teardown.

local Trove = {}
Trove.__index = Trove

function Trove.new()
	return setmetatable({ _items = {}, _cleaned = false }, Trove)
end

function Trove:_add(cleanup)
	if self._cleaned then
		cleanup()
		return nil
	end
	table.insert(self._items, cleanup)
	return cleanup
end

function Trove:Add(instance: Instance)
	if not instance then
		return
	end
	self:_add(function()
		if instance and instance.Parent then
			instance:Destroy()
		end
	end)
end

function Trove:Connect(connection)
	if not connection then
		return
	end
	self:_add(function()
		connection:Disconnect()
	end)
end

function Trove:Bind(event: RBXScriptSignal, fn: (...any) -> ())
	self:Connect(event:Connect(fn))
end

function Trove:AddFn(fn: () -> ())
	self:_add(fn)
end

function Trove:Clean()
	if self._cleaned then
		return
	end
	self._cleaned = true
	for i = #self._items, 1, -1 do
		local ok, err = pcall(self._items[i])
		if not ok then
			warn("[Expanimator] Trove cleanup error: " .. tostring(err))
		end
	end
	self._items = {}
end

Trove.Destroy = Trove.Clean

return Trove
