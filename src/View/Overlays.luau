-- Expanimator Studio — Overlays
-- Onion skin, motion path, camera frustum, cinema letterbox/vignette/fade and
-- subtitle HUD. All viewport decoration is kept out of the user's model tree
-- (CoreGui or a dedicated overlay folder that is destroyed on cleanup).

local Constants = require(script.Parent.Parent.Core.Constants)
local RigController = require(script.Parent.Parent.Animation.RigController)

local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")

local Overlays = {}
Overlays.__index = Overlays

function Overlays.new(pluginRef: any, ctx: any, engine: any)
	local self = setmetatable({}, Overlays)
	self.Plugin = pluginRef
	self.Ctx = ctx
	self.Engine = engine
	self.OnionEnabled = false
	self.MotionPathEnabled = true
	self.FrustumEnabled = true
	self.CinemaEnabled = true
	self.SubtitlesEnabled = true
	self._connections = {}
	self._onionFolder = Instance.new("Folder")
	self._onionFolder.Name = "ExpanimatorOnionSkin"
	self._onionFolder.Archivable = false
	self._onionFolder.Parent = Workspace
	self._motionFolder = Instance.new("Folder")
	self._motionFolder.Name = "ExpanimatorMotionPath"
	self._motionFolder.Archivable = false
	self._motionFolder.Parent = Workspace
	self._frustumFolder = Instance.new("Folder")
	self._frustumFolder.Name = "ExpanimatorCameraFrustum"
	self._frustumFolder.Archivable = false
	self._frustumFolder.Parent = Workspace
	self._lastOnionFrame = -1
	self:BuildGui()
	self:Connect()
	self:RefreshAll()
	return self
end

function Overlays:BuildGui()
	local ok, gui = pcall(function()
		local screen = Instance.new("ScreenGui")
		screen.Name = "ExpanimatorOverlays"
		screen.IgnoreGuiInset = true
		screen.ResetOnSpawn = false
		screen.DisplayOrder = 8
		screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		screen.Parent = CoreGui
		return screen
	end)
	if not ok or not gui then
		return
	end
	self._gui = gui

	local function frame(name: string, color: Color3, transparency: number): Frame
		local f = Instance.new("Frame")
		f.Name = name
		f.BackgroundColor3 = color
		f.BackgroundTransparency = transparency
		f.BorderSizePixel = 0
		f.Parent = gui
		return f
	end

	self._letterboxTop = frame("LetterboxTop", Color3.new(0, 0, 0), 1)
	self._letterboxTop.AnchorPoint = Vector2.new(0, 0)
	self._letterboxTop.Position = UDim2.fromScale(0, 0)
	self._letterboxTop.Size = UDim2.new(1, 0, 0, 0)
	self._letterboxBottom = frame("LetterboxBottom", Color3.new(0, 0, 0), 1)
	self._letterboxBottom.AnchorPoint = Vector2.new(0, 1)
	self._letterboxBottom.Position = UDim2.fromScale(0, 1)
	self._letterboxBottom.Size = UDim2.new(1, 0, 0, 0)

	self._vignetteTop = frame("VignetteTop", Color3.new(0, 0, 0), 1)
	self._vignetteTop.Size = UDim2.new(1, 0, 0.18, 0)
	self._vignetteTop.Position = UDim2.fromScale(0, 0)
	local gTop = Instance.new("UIGradient")
	gTop.Rotation = 90
	gTop.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	gTop.Parent = self._vignetteTop
	self._vignetteBottom = frame("VignetteBottom", Color3.new(0, 0, 0), 1)
	self._vignetteBottom.Size = UDim2.new(1, 0, 0.18, 0)
	self._vignetteBottom.Position = UDim2.fromScale(0, 0.82)
	local gBottom = gTop:Clone()
	gBottom.Rotation = 270
	gBottom.Parent = self._vignetteBottom

	self._fade = frame("Fade", Color3.new(0, 0, 0), 1)
	self._fade.Size = UDim2.fromScale(1, 1)

	self._subtitle = Instance.new("TextLabel")
	self._subtitle.Name = "Subtitle"
	self._subtitle.BackgroundTransparency = 1
	self._subtitle.AnchorPoint = Vector2.new(0.5, 1)
	self._subtitle.Position = UDim2.fromScale(0.5, 0.9)
	self._subtitle.Size = UDim2.new(0.82, 0, 0.16, 0)
	self._subtitle.Font = Enum.Font.GothamBold
	self._subtitle.TextSize = 24
	self._subtitle.TextColor3 = Color3.new(1, 1, 1)
	self._subtitle.TextStrokeTransparency = 0.35
	self._subtitle.TextStrokeColor3 = Color3.new(0, 0, 0)
	self._subtitle.TextWrapped = true
	self._subtitle.Text = ""
	self._subtitle.Visible = false
	self._subtitle.Parent = gui
end

function Overlays:Connect()
	local engine = self.Engine
	local function add(signal: any, fn: (...any) -> ())
		local ok, connection = pcall(function()
			return signal:Connect(fn)
		end)
		if ok and connection then
			table.insert(self._connections, connection)
		end
	end
	add(engine.FrameChanged, function()
		-- Frame-only changes do not alter keys or the camera frustum. Rebuilding
		-- those overlays every playback frame would allocate dozens of parts.
		self:RefreshCinema()
		self:RefreshSubtitle()
		self:RefreshOnion(false)
	end)
	add(engine.Changed, function()
		self:QueueSceneRefresh()
	end)
	add(engine.SelectionChanged, function()
		self:RefreshMotionPath()
		self:RefreshOnion(true)
	end)
	add(engine.CinemaChanged, function()
		self:RefreshCinema()
	end)
	add(engine.SubtitleChanged, function()
		self:RefreshSubtitle()
	end)
end

function Overlays:RefreshAll()
	self:RefreshCinema()
	self:RefreshSubtitle()
	self:RefreshOnion(false)
	self:RefreshMotionPath()
	self:RefreshFrustum()
end

function Overlays:IsActive(): boolean
	local widget = self.Ctx and self.Ctx.Widget
	return widget == nil or widget.Enabled
end

function Overlays:QueueSceneRefresh()
	if self._sceneRefreshQueued then
		return
	end
	self._sceneRefreshQueued = true
	-- Changed can fire several times per rendered frame while a gizmo is
	-- dragged; coalesce those bursts into one overlay rebuild.
	task.defer(function()
		self._sceneRefreshQueued = false
		self:RefreshOnion(true)
		self:RefreshMotionPath()
		self:RefreshFrustum()
	end)
end

function Overlays:RefreshCinema()
	if not self._gui then
		return
	end
	if not self:IsActive() then
		self._letterboxTop.Size = UDim2.new(1, 0, 0, 0)
		self._letterboxBottom.Size = UDim2.new(1, 0, 0, 0)
		self._vignetteTop.BackgroundTransparency = 1
		self._vignetteBottom.BackgroundTransparency = 1
		self._fade.BackgroundTransparency = 1
		return
	end
	local state = self.Engine.CinemaState or { Letterbox = 0, Vignette = 0, Fade = 0 }
	local letterbox = self.CinemaEnabled and math.clamp(tonumber(state.Letterbox) or 0, 0, 1) or 0
	local vignette = self.CinemaEnabled and math.clamp(tonumber(state.Vignette) or 0, 0, 1) or 0
	local fade = self.CinemaEnabled and math.clamp(tonumber(state.Fade) or 0, 0, 1) or 0
	local bar = math.floor(letterbox * 120)
	self._letterboxTop.Size = UDim2.new(1, 0, 0, bar)
	self._letterboxBottom.Size = UDim2.new(1, 0, 0, bar)
	self._letterboxTop.BackgroundTransparency = 0
	self._letterboxBottom.BackgroundTransparency = 0
	self._vignetteTop.BackgroundTransparency = 1 - vignette * 0.9
	self._vignetteBottom.BackgroundTransparency = 1 - vignette * 0.9
	self._fade.BackgroundTransparency = 1 - fade
end

function Overlays:RefreshSubtitle()
	if not self._subtitle then
		return
	end
	if not self:IsActive() then
		self._subtitle.Visible = false
		return
	end
	local subtitle = self.Engine.CurrentSubtitle
	if self.SubtitlesEnabled and subtitle and subtitle.Text and subtitle.Text ~= "" then
		self._subtitle.Text = subtitle.Text
		self._subtitle.Visible = true
		local align = subtitle.Data and subtitle.Data.Align
		if align == "Left" then
			self._subtitle.TextXAlignment = Enum.TextXAlignment.Left
		elseif align == "Right" then
			self._subtitle.TextXAlignment = Enum.TextXAlignment.Right
		else
			self._subtitle.TextXAlignment = Enum.TextXAlignment.Center
		end
	else
		self._subtitle.Visible = false
		self._subtitle.Text = ""
	end
end

function Overlays:SetCinemaEnabled(enabled: boolean)
	self.CinemaEnabled = enabled == true
	self:RefreshCinema()
end

function Overlays:SetSubtitlesEnabled(enabled: boolean)
	self.SubtitlesEnabled = enabled == true
	self:RefreshSubtitle()
end

-- =====================================================================
-- Onion skin
-- =====================================================================
function Overlays:ClearOnion()
	if not self._onionFolder then
		return
	end
	for _, child in ipairs(self._onionFolder:GetChildren()) do
		child:Destroy()
	end
end

function Overlays:RefreshOnion(force: boolean)
	if not self.OnionEnabled or not self:IsActive() then
		self:ClearOnion()
		return
	end
	-- Onion clones are a scrubbing aid. Cloning a rig several times per
	-- rendered frame during playback would tank Studio and hide the motion.
	if self.Engine.Playing then
		self:ClearOnion()
		return
	end
	local frame = self.Engine.Frame
	if not force and math.abs(frame - self._lastOnionFrame) < 1 then
		return
	end
	self._lastOnionFrame = frame
	self:ClearOnion()
	local track = self.Engine:GetSelectedTrack()
	if not track or track.Kind ~= "Rig" or not track.Target then
		return
	end
	local rig = self.Engine:EnsureRig(track.Target)
	if not rig then
		return
	end
	local count = math.clamp(tonumber(self.Engine:GetSetting("OnionCount")) or 3, 1, 5)
	local opacity = math.clamp(tonumber(self.Engine:GetSetting("OnionOpacity")) or 0.35, 0.05, 1)
	local function cloneAt(atFrame: number, color: Color3)
		if atFrame < 0 or atFrame > self.Engine.Project.TotalFrames then
			return
		end
		local ok, clone = pcall(function()
			return track.Target:Clone()
		end)
		if not ok or not clone then
			return
		end
			clone.Name = "ExpanimatorOnion"
			clone.Archivable = false
			for _, descendant in ipairs(clone:GetDescendants()) do
			if descendant:IsA("Script") or descendant:IsA("LocalScript") or descendant:IsA("ModuleScript") then
				descendant:Destroy()
			elseif descendant:IsA("Humanoid") then
				descendant:Destroy()
			elseif descendant:IsA("BasePart") then
				descendant.Anchored = true
				descendant.CanCollide = false
				descendant.CanQuery = false
				descendant.CanTouch = false
				descendant.Color = color
				descendant.Material = Enum.Material.SmoothPlastic
				descendant.Transparency = 1 - opacity
			end
		end
		local cloneRig = RigController.DiscoverRig(clone)
		if cloneRig then
			local pose = {}
			for name, joint in pairs(cloneRig.Joints) do
				local value = self.Engine:SampleChannel(track, name, atFrame)
				if typeof(value) == "CFrame" then
					pose[name] = value
				end
			end
			for name, entry in pairs(cloneRig.Bones) do
				local value = self.Engine:SampleChannel(track, name, atFrame)
				if typeof(value) == "CFrame" then
					pose[name] = value
				end
			end
			RigController.ApplyPose(cloneRig, pose, true)
		end
		clone.Parent = self._onionFolder
	end
	for i = 1, count do
		cloneAt(frame - i * 5, Constants.Theme.OnionPast)
		cloneAt(frame + i * 5, Constants.Theme.OnionFuture)
	end
end

function Overlays:SetOnionEnabled(enabled: boolean)
	self.OnionEnabled = enabled == true
	self:RefreshOnion(true)
end

function Overlays:IsOnionEnabled(): boolean
	return self.OnionEnabled
end

-- =====================================================================
-- Motion path
-- =====================================================================
function Overlays:ClearMotionPath()
	if not self._motionFolder then
		return
	end
	for _, child in ipairs(self._motionFolder:GetChildren()) do
		child:Destroy()
	end
end

function Overlays:RefreshMotionPath()
	self:ClearMotionPath()
	if not self.MotionPathEnabled or not self:IsActive() or not self.Engine.Project then
		return
	end
	local track = self.Engine:GetSelectedTrack()
	if not track then
		return
	end
	local channelName = nil
	if track.Kind == "Part" or track.Kind == "Camera" then
		channelName = "CFrame"
	else
		return
	end
	local channel = track.Channels[channelName]
	if not channel or #channel.Keys < 2 then
		return
	end
	local total = self.Engine.Project.TotalFrames
	local steps = math.clamp(math.floor(total / 4), 2, 80)
	local step = math.max(1, math.floor(total / steps))
	local points = {}
	for frame = 0, total, step do
		local value = self.Engine:SampleChannel(track, channelName, frame)
		if typeof(value) == "CFrame" then
			table.insert(points, value.Position)
		end
	end
	if #points < 2 then
		return
	end
	local color = Constants.Theme.Accent
	for index = 1, #points - 1 do
		local a, b = points[index], points[index + 1]
		local delta = b - a
		if delta.Magnitude > 0.01 then
			local part = Instance.new("Part")
			part.Name = "MotionSegment"
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
				part.Material = Enum.Material.Neon
				part.Color = color
				part.Transparency = 0.45
				part.Archivable = false
				part.Size = Vector3.new(0.06, 0.06, delta.Magnitude)
			part.CFrame = CFrame.lookAt((a + b) * 0.5, b)
			part.Parent = self._motionFolder
		end
	end
end

function Overlays:SetMotionPathEnabled(enabled: boolean)
	self.MotionPathEnabled = enabled == true
	self:RefreshMotionPath()
end

-- =====================================================================
-- Camera frustum
-- =====================================================================
function Overlays:ClearFrustum()
	if not self._frustumFolder then
		return
	end
	for _, child in ipairs(self._frustumFolder:GetChildren()) do
		child:Destroy()
	end
end

function Overlays:RefreshFrustum()
	self:ClearFrustum()
	if not self.FrustumEnabled or not self:IsActive() then
		return
	end
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local viewport = camera.ViewportSize
	local aspect = viewport.Y > 0 and viewport.X / viewport.Y or 16 / 9
	local nearDistance = 2
	local distance = 18
	local height = 2 * distance * math.tan(math.rad(camera.FieldOfView) * 0.5)
	local width = height * aspect
	local nearScale = nearDistance / distance
	local cf = camera.CFrame
	local near = cf * CFrame.new(0, 0, -nearDistance)
	local far = cf * CFrame.new(0, 0, -distance)
	local function corner(base: CFrame, x: number, y: number): Vector3
		return (base * CFrame.new(x, y, 0)).Position
	end
	local n = {
		corner(near, -width * 0.5 * nearScale, -height * 0.5 * nearScale),
		corner(near, width * 0.5 * nearScale, -height * 0.5 * nearScale),
		corner(near, width * 0.5 * nearScale, height * 0.5 * nearScale),
		corner(near, -width * 0.5 * nearScale, height * 0.5 * nearScale),
	}
	local f = {
		corner(far, -width * 0.5, -height * 0.5),
		corner(far, width * 0.5, -height * 0.5),
		corner(far, width * 0.5, height * 0.5),
		corner(far, -width * 0.5, height * 0.5),
	}
	local function line(a: Vector3, b: Vector3)
		local delta = b - a
		if delta.Magnitude < 0.01 then
			return
		end
		local part = Instance.new("Part")
		part.Name = "FrustumLine"
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
			part.Material = Enum.Material.Neon
			part.Color = Constants.TRACK_COLORS[3] or Constants.Theme.Accent
			part.Transparency = 0.55
			part.Archivable = false
			part.Size = Vector3.new(0.04, 0.04, delta.Magnitude)
		part.CFrame = CFrame.lookAt((a + b) * 0.5, b)
		part.Parent = self._frustumFolder
	end
	for i = 1, 4 do
		local j = i % 4 + 1
		line(n[i], n[j])
		line(f[i], f[j])
		line(n[i], f[i])
	end
	for i = 1, 4 do
		line(cf.Position, f[i])
	end
end

function Overlays:SetFrustumEnabled(enabled: boolean)
	self.FrustumEnabled = enabled == true
	self:RefreshFrustum()
end

function Overlays:Cleanup()
	for _, connection in ipairs(self._connections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	self._connections = {}
	self:ClearOnion()
	self:ClearMotionPath()
	self:ClearFrustum()
	if self._onionFolder then
		self._onionFolder:Destroy()
	end
	if self._motionFolder then
		self._motionFolder:Destroy()
	end
	if self._frustumFolder then
		self._frustumFolder:Destroy()
	end
	if self._gui then
		self._gui:Destroy()
	end
end

return Overlays
