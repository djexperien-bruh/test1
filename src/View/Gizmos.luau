-- Expanimator Studio — Gizmos
-- Move/rotate handles for the active channel plus two-bone IK solving.
-- Handles live in CoreGui so they never pollute the user's workspace.

local Constants = require(script.Parent.Parent.Core.Constants)
local Util = require(script.Parent.Parent.Core.Util)
local RigController = require(script.Parent.Parent.Animation.RigController)

local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local Gizmos = {}
Gizmos.__index = Gizmos

function Gizmos.new(pluginRef: any, ctx: any, engine: any)
	local self = setmetatable({}, Gizmos)
	self.Plugin = pluginRef
	self.Ctx = ctx
	self.Engine = engine
	self.Tool = "Select"
	self.Visible = true
	self._basePivot = nil
	self._baseTransform = nil
	self._restPivot = nil
	self._joint = nil
	self._track = nil
	self._channel = nil
	self._dragging = false
	self._connections = {}
	self._proxy = nil
	self._handles = nil
	self._arc = nil
	self._sphere = nil
	self:Build()
	return self
end

local function safeConnect(signal: any, callback: (...any) -> ())
	if not signal then
		return nil
	end
	local ok, connection = pcall(function()
		return signal:Connect(callback)
	end)
	return ok and connection or nil
end

function Gizmos:Build()
	local proxy = Instance.new("Part")
	proxy.Name = "ExpanimatorGizmoProxy"
	proxy.Size = Vector3.new(0.2, 0.2, 0.2)
	proxy.Transparency = 1
	proxy.Anchored = true
	proxy.CanCollide = false
	proxy.CanQuery = false
	proxy.CanTouch = false
	proxy.Archivable = false
	-- A camera child is invisible to the user's model tree and never saved,
	-- while still giving Handles/ArcHandles a valid world-space adornee.
	proxy.Parent = Workspace.CurrentCamera or Workspace
	self._proxy = proxy

	local okHandles, handles = pcall(function()
		local h = Instance.new("Handles")
		h.Name = "ExpanimatorMoveHandles"
		h.Adornee = proxy
		h.Color = Constants.Theme.Accent or Color3.fromRGB(76, 194, 255)
		h.Transparency = 0.15
		h.Parent = CoreGui
		return h
	end)
	if okHandles and handles then
		self._handles = handles
		local drag = safeConnect(handles.MouseDrag, function(face, distance)
			self:_DragMove(face, distance)
		end)
		if drag then
			table.insert(self._connections, drag)
		end
		local down = safeConnect(handles.MouseButton1Down, function()
			self._dragging = true
		end)
		if down then
			table.insert(self._connections, down)
		end
	end

	local okArc, arc = pcall(function()
		local a = Instance.new("ArcHandles")
		a.Name = "ExpanimatorRotateHandles"
		a.Adornee = proxy
		a.Color = Constants.Theme.Accent or Color3.fromRGB(76, 194, 255)
		a.Transparency = 0.15
		a.Parent = CoreGui
		return a
	end)
	if okArc and arc then
		self._arc = arc
		local drag = safeConnect(arc.MouseDrag, function(axis, angle)
			self:_DragRotate(axis, angle)
		end)
		if drag then
			table.insert(self._connections, drag)
		end
		local down = safeConnect(arc.MouseButton1Down, function()
			self._dragging = true
		end)
		if down then
			table.insert(self._connections, down)
		end
	end

	local okSphere, sphere = pcall(function()
		local s = Instance.new("SphereHandleAdornment")
		s.Name = "ExpanimatorPivot"
		s.Adornee = proxy
		s.Radius = 0.22
		s.Color3 = Constants.Theme.Accent or Color3.fromRGB(76, 194, 255)
		s.Transparency = 0.25
		s.AlwaysOnTop = true
		s.ZIndex = 10
		s.Parent = CoreGui
		return s
	end)
	if okSphere and sphere then
		self._sphere = sphere
	end

	if self.Plugin then
		local okMouse, mouse = pcall(function()
			return self.Plugin:GetMouse()
		end)
			if okMouse and mouse then
				local up = safeConnect(mouse.Button1Up, function()
					self._dragging = false
					self:Refresh()
				end)
			if up then
				table.insert(self._connections, up)
			end
		end
	end

	table.insert(self._connections, self.Engine.SelectionChanged:Connect(function()
		self:Refresh()
	end))
	table.insert(self._connections, self.Engine.FrameChanged:Connect(function()
		self:Refresh()
	end))
	table.insert(self._connections, self.Engine.Changed:Connect(function()
		self:Refresh()
	end))
	self:SetTool("Select")
	self:Refresh()
end

function Gizmos:SetTool(tool: string)
	self.Tool = tool or "Select"
	local showMove = self.Visible and self.Tool == "Move"
	local showRotate = self.Visible and self.Tool == "Rotate"
	if self._handles then
		pcall(function()
			self._handles.Visible = showMove
		end)
	end
	if self._arc then
		pcall(function()
			self._arc.Visible = showRotate
		end)
	end
	if self._sphere then
		pcall(function()
			self._sphere.Visible = self.Visible and self.Tool ~= "Select"
		end)
	end
end

function Gizmos:GetTool(): string
	return self.Tool
end

function Gizmos:SetVisible(visible: boolean)
	self.Visible = visible == true
	if self._proxy then
		self._proxy.Parent = self.Visible and (Workspace.CurrentCamera or Workspace) or nil
	end
	self:SetTool(self.Tool)
end

function Gizmos:ClearTarget()
	self._track = nil
	self._channel = nil
	self._joint = nil
	self._basePivot = nil
	self._baseTransform = nil
	self._restPivot = nil
	if self._proxy then
		self._proxy.CFrame = CFrame.new(0, -500, 0)
	end
end

function Gizmos:Refresh()
	if self._dragging then
		return
	end
	local active = self.Engine:GetActiveChannel()
	if not active then
		self:ClearTarget()
		return
	end
	local track = active.Track
	local channel = active.Channel
	self._track = track
	self._channel = channel
	local pivot = nil
	if track.Kind == "Rig" then
		local rig = track.Target and self.Engine:EnsureRig(track.Target)
		local joint = rig and rig.Joints[channel]
		if joint then
			self._joint = joint
			self._restPivot = RigController.GetRestPivot(joint)
			self._baseTransform = RigController.GetJointTransform(joint)
			pivot = self._restPivot * self._baseTransform
		else
			self:ClearTarget()
			return
		end
	elseif track.Kind == "Part" or track.Kind == "Camera" then
		local target = track.Kind == "Camera" and Workspace.CurrentCamera or track.Target
		if target then
			if target:IsA("Model") then
				pivot = target:GetPivot()
			elseif target:IsA("BasePart") or target:IsA("Camera") then
				pivot = target.CFrame
			end
		end
		self._joint = nil
		self._baseTransform = nil
		self._restPivot = nil
	end
	if not pivot then
		self:ClearTarget()
		return
	end
	self._basePivot = pivot
	if self._proxy then
		self._proxy.CFrame = pivot
	end
	self:SetTool(self.Tool)
end

function Gizmos:_BeginDrag()
	if self._dragging then
		return
	end
	self._dragging = true
	if self.Engine:GetSetting("AutoKey") == true then
		self.Engine:PushUndo("Gizmo Transform")
	end
	-- Re-capture the pivot at the start of the gesture so cumulative drag
	-- distances are always relative to one stable base.
	local active = self.Engine:GetActiveChannel()
	if active and active.Track.Kind == "Rig" then
		local rig = active.Track.Target and self.Engine:EnsureRig(active.Track.Target)
		local joint = rig and rig.Joints[active.Channel]
		if joint then
			self._joint = joint
			self._restPivot = RigController.GetRestPivot(joint)
			self._baseTransform = RigController.GetJointTransform(joint)
			self._basePivot = self._restPivot * self._baseTransform
		end
	else
		local track = active and active.Track
		local target = track and (track.Kind == "Camera" and Workspace.CurrentCamera or track.Target)
		if target then
			self._basePivot = target:IsA("Model") and target:GetPivot() or target.CFrame
		end
	end
end

function Gizmos:_CommitValue(value: any)
	local track = self._track
	local channel = self._channel
	if not track or not channel then
		return
	end
	if self.Engine:GetSetting("AutoKey") == true then
		self.Engine:AddKeyframe(track.Id, channel, self.Engine.Frame, value, { NoSnap = true })
	elseif track.Kind == "Rig" and track.Target then
		-- Live preview: pose the rig without writing a key. Enter / Key Pose
		-- reads the previewed C0 and creates the actual key.
		local rig = self.Engine:EnsureRig(track.Target)
		if rig then
			RigController.ApplyPose(rig, { [channel] = value }, true)
		end
	else
		local target = track.Kind == "Camera" and Workspace.CurrentCamera or track.Target
		if target then
			self.Engine:ApplyProperty(target, channel, value)
		end
	end
	self.Engine:SetActiveChannel(track.Id, channel)
	self.Engine:FireChanged()
end

function Gizmos:_DragMove(face: Enum.NormalId, distance: number)
	if not self.Visible or self.Tool ~= "Move" or not self._track or not self._basePivot then
		return
	end
	self:_BeginDrag()
	local axis = Vector3.FromNormalId(face)
	if self.Engine:GetSetting("AxisWorld") ~= true then
		axis = self._basePivot:VectorToWorldSpace(axis)
	end
	local step = tonumber(self.Engine:GetSetting("SnapMove")) or 0
	local moved = distance
	if step > 0 then
		moved = Util.Round(moved, step)
	end
	local delta = axis * moved
	local desired = self._basePivot + delta
	local value = nil
	if self._track.Kind == "Rig" and self._joint and self._restPivot then
		value = self._restPivot:Inverse() * desired
	else
		value = desired
	end
	if value then
		self:_CommitValue(value)
	end
end

function Gizmos:_DragRotate(axis: Enum.Axis, angle: number)
	if not self.Visible or self.Tool ~= "Rotate" or not self._track or not self._basePivot then
		return
	end
	self:_BeginDrag()
	local axisVector = Vector3.new(
		axis == Enum.Axis.X and 1 or 0,
		axis == Enum.Axis.Y and 1 or 0,
		axis == Enum.Axis.Z and 1 or 0
	)
	if self.Engine:GetSetting("AxisWorld") ~= true then
		axisVector = self._basePivot:VectorToWorldSpace(axisVector)
	end
	local snap = tonumber(self.Engine:GetSetting("SnapRotate")) or 0
	local degrees = math.deg(angle)
	if snap > 0 then
		degrees = Util.Round(degrees, snap)
	end
	local rotation = CFrame.fromAxisAngle(axisVector, math.rad(degrees))
	local desired = self._basePivot * rotation
	local value = nil
	if self._track.Kind == "Rig" and self._joint and self._restPivot then
		value = self._restPivot:Inverse() * desired
	else
		value = desired
	end
	if value then
		self:_CommitValue(value)
	end
end

function Gizmos:SolveIK(trackId: string, jointName: string, targetPosition: Vector3, polePosition: Vector3?): boolean
	local track = self.Engine:GetTrack(trackId)
	if not track or track.Kind ~= "Rig" or not track.Target then
		return false
	end
	local rig = self.Engine:EnsureRig(track.Target)
	if not rig then
		return false
	end
	local upper, lower = RigController.FindIKChain(rig, jointName)
	if not upper or not lower then
		self.Engine:Notify("No two-bone IK chain found for " .. tostring(jointName), "warn")
		return false
	end
	local pose = RigController.ApplyTwoBoneIK(rig, upper, lower, targetPosition, polePosition)
	if not pose then
		self.Engine:Notify("IK target is out of reach", "warn")
		return false
	end
	self.Engine:PushUndo("IK Pose")
	local frame = self.Engine.Frame
	for name, transform in pairs(pose) do
		self.Engine:AddKeyframe(track.Id, name, frame, transform, { NoSnap = true })
	end
	self.Engine:SetActiveChannel(track.Id, lower)
	self.Engine:EvaluateAtFrame(frame)
	self.Engine:Notify("IK solved on " .. upper .. " / " .. lower, "ok")
	return true
end

function Gizmos:SolveChainIK(trackId: string, jointNames: { string }, targetPosition: Vector3, polePosition: Vector3?): boolean
	local track = self.Engine:GetTrack(trackId)
	if not track or track.Kind ~= "Rig" or not track.Target then
		return false
	end
	local rig = self.Engine:EnsureRig(track.Target)
	if not rig then
		return false
	end
	local pose = RigController.ApplyChainIK(rig, jointNames, targetPosition, polePosition)
	if not pose then
		self.Engine:Notify("IK chain could not reach the target", "warn")
		return false
	end
	self.Engine:PushUndo("FABRIK Pose")
	for name, transform in pairs(pose) do
		self.Engine:AddKeyframe(track.Id, name, self.Engine.Frame, transform, { NoSnap = true })
	end
	self.Engine:EvaluateAtFrame(self.Engine.Frame)
	self.Engine:Notify("FABRIK chain solved", "ok")
	return true
end

function Gizmos:Cleanup()
	for _, connection in ipairs(self._connections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	self._connections = {}
	if self._handles then
		pcall(function()
			self._handles:Destroy()
		end)
	end
	if self._arc then
		pcall(function()
			self._arc:Destroy()
		end)
	end
	if self._sphere then
		pcall(function()
			self._sphere:Destroy()
		end)
	end
	if self._proxy then
		pcall(function()
			self._proxy:Destroy()
		end)
	end
end

return Gizmos
