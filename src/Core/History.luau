-- Expanimator Studio — History
-- Snapshot-based undo/redo. Every mutation calls Push(label) BEFORE changing
-- the project; Undo/Redo receive the current snapshot so the other direction
-- can be reconstructed.

local Signal = require(script.Parent.Signal)
local Constants = require(script.Parent.Constants)

local History = {}
History.__index = History

function History.new()
	return setmetatable({
		UndoStack = {},
		RedoStack = {},
		Limit = Constants.UNDO_LIMIT,
		Changed = Signal.new("HistoryChanged"),
		_restoring = false,
	}, History)
end

function History:Push(label: string, snapshot: any)
	if self._restoring or not snapshot then
		return
	end
	table.insert(self.UndoStack, { Label = label or "Edit", Snapshot = snapshot })
	if #self.UndoStack > self.Limit then
		table.remove(self.UndoStack, 1)
	end
	self.RedoStack = {}
	self.Changed:Fire()
end

function History:CanUndo(): boolean
	return #self.UndoStack > 0
end

function History:CanRedo(): boolean
	return #self.RedoStack > 0
end

function History:PeekUndoLabel(): string?
	local entry = self.UndoStack[#self.UndoStack]
	return entry and entry.Label or nil
end

function History:PeekRedoLabel(): string?
	local entry = self.RedoStack[#self.RedoStack]
	return entry and entry.Label or nil
end

function History:Undo(currentSnapshot: any): (any?, string?)
	local entry = table.remove(self.UndoStack)
	if not entry then
		return nil, nil
	end
	if currentSnapshot then
		table.insert(self.RedoStack, { Label = entry.Label, Snapshot = currentSnapshot })
		if #self.RedoStack > self.Limit then
			table.remove(self.RedoStack, 1)
		end
	end
	self.Changed:Fire()
	return entry.Snapshot, entry.Label
end

function History:Redo(currentSnapshot: any): (any?, string?)
	local entry = table.remove(self.RedoStack)
	if not entry then
		return nil, nil
	end
	if currentSnapshot then
		table.insert(self.UndoStack, { Label = entry.Label, Snapshot = currentSnapshot })
		if #self.UndoStack > self.Limit then
			table.remove(self.UndoStack, 1)
		end
	end
	self.Changed:Fire()
	return entry.Snapshot, entry.Label
end

function History:Clear()
	self.UndoStack = {}
	self.RedoStack = {}
	self.Changed:Fire()
end

function History:SetRestoring(value: boolean)
	self._restoring = value
end

function History:Count(): number
	return #self.UndoStack
end

function History:Destroy()
	self:Clear()
	self.Changed:Destroy()
end

return History
