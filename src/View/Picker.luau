-- Expanimator Studio — Picker
-- Click a part in the viewport to select its track and (for rigs) the nearest
-- joint. Uses the plugin mouse so it never fights the normal Studio tools
-- unless the Select tool is active.

local RigController = require(script.Parent.Parent.Animation.RigController)

local Selection = game:GetService("Selection")

local Picker = {}
Picker.__index = Picker

function Picker.new(pluginRef: any, ctx: any, engine: any)
	local self = setmetatable({}, Picker)
	self.Plugin = pluginRef
	self.Ctx = ctx
	self.Engine = engine
	self.Enabled = false
	self._connection = nil
	self._moveConnection = nil
	self._lastHover = nil
	self:SetEnabled(false)
	return self
end

function Picker:FindTrackFor(instance: Instance?): any?
	if not instance or not self.Engine.Project then
		return nil
	end
	local best = nil
	local bestDepth = math.huge
	for _, track in ipairs(self.Engine.Project.Tracks) do
		local target = track.Target
		if target and target.Parent then
			if target == instance then
				return track
			end
			if instance:IsDescendantOf(target) then
				local depth = 0
				local node = instance
				while node and node ~= target do
					depth += 1
					node = node.Parent
				end
				if depth < bestDepth then
					best = track
					bestDepth = depth
				end
			end
		end
	end
	return best
end

function Picker:PickAtCursor(): (any?, Instance?, string?)
	local ok, mouse = pcall(function()
		return self.Plugin:GetMouse()
	end)
	if not ok or not mouse then
		return nil, nil, nil
	end
	local target = mouse.Target
	if not target then
		return nil, nil, nil
	end
	local track = self:FindTrackFor(target)
	if not track then
		return nil, target, nil
	end
	local jointName = nil
	if track.Kind == "Rig" and track.Target then
		local rig = self.Engine:EnsureRig(track.Target)
		if rig then
			jointName = RigController.FindJointForInstance(rig, target, mouse.Hit and mouse.Hit.Position or nil)
		end
	end
	return track, target, jointName
end

function Picker:SelectAtCursor()
	local track, target, jointName = self:PickAtCursor()
	if not track then
		if target then
			self.Ctx.Notify("No Expanimator track for " .. target.Name, "warn")
		end
		return false
	end
	self.Engine:SelectTrack(track.Id)
	local channel = jointName or (track.Kind == "Part" and "CFrame") or nil
	if channel then
		self.Engine:SetActiveChannel(track.Id, channel)
	end
	pcall(function()
		Selection:Set({ target })
	end)
	if jointName then
		self.Ctx.Notify("Selected joint " .. jointName, "ok")
	else
		self.Ctx.Notify("Selected " .. track.Name, "ok")
	end
	return true
end

function Picker:SetEnabled(enabled: boolean)
	self.Enabled = enabled == true
	if self._connection then
		pcall(function()
			self._connection:Disconnect()
		end)
		self._connection = nil
	end
	if self._moveConnection then
		pcall(function()
			self._moveConnection:Disconnect()
		end)
		self._moveConnection = nil
	end
	if not self.Enabled then
		return
	end
	local ok, mouse = pcall(function()
		return self.Plugin:GetMouse()
	end)
	if ok and mouse then
		local okDown, connection = pcall(function()
			return mouse.Button1Down:Connect(function()
				local widget = self.Ctx and self.Ctx.Widget
				if self.Enabled and (not widget or widget.Enabled) then
					self:SelectAtCursor()
				end
			end)
		end)
		if okDown then
			self._connection = connection
		end
	end
end

function Picker:Cleanup()
	self:SetEnabled(false)
end

return Picker
