-- Expanimator Studio — TimelineUI
-- The main editor shell: ribbon, transport, outliner, dope sheet, right drawer
-- and status bar. All editing is delegated to TimelineEngine.

local Constants = require(script.Parent.Parent.Core.Constants)
local Util = require(script.Parent.Parent.Core.Util)
local RigController = require(script.Parent.Parent.Animation.RigController)
local UIBuilder = require(script.Parent.UIBuilder)
local ToolsDrawer = require(script.Parent.ToolsDrawerUI)

local Selection = game:GetService("Selection")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

local T = Constants.Theme
local TRACK_ROW = 24
local CHANNEL_ROW = 20
local RULER_H = 26

local TimelineUI = {}
TimelineUI.__index = TimelineUI

local function formatFrame(frame: number, fps: number): string
	return Util.Timecode(frame, fps)
end

local function trackHeight(track: any): number
	return math.max(20, tonumber(track.Height) or TRACK_ROW)
end

local function buildRowMap(project: any): ({ [string]: any }, number)
	local rows = {}
	local y = 0
	for _, track in ipairs(project and project.Tracks or {}) do
		local height = trackHeight(track)
		rows[track.Id] = { Y = y, H = height, Track = track }
		y += height
		if track.Expanded and track.Kind ~= "Group" then
			for _, channelName in ipairs(track.ChannelOrder or {}) do
				if track.Channels[channelName] then
					rows[track.Id .. "|" .. channelName] = { Y = y, H = CHANNEL_ROW, Track = track, Channel = channelName }
					y += CHANNEL_ROW
				end
			end
		end
	end
	return rows, y
end

function TimelineUI.new(pluginRef: any, ctx: any, engine: any, deps: any)
	local self = setmetatable({}, TimelineUI)
	self.Plugin = pluginRef
	self.Ctx = ctx
	self.Engine = engine
	self.Deps = deps or {}
	self.PxPerFrame = 6
	self.Tool = "Select"
	self._connections = {}
	self._draggingKey = nil
	self._marquee = nil
	self._scrubbing = false
	self._statusToken = 0
	self.ToolsDrawer = ToolsDrawer.new(pluginRef, ctx, engine, self.Deps)
	self:Build(ctx.Widget)
	self:Connect()
	self:RefreshAll()
	return self
end

function TimelineUI:Build(parent: Instance)
	local root = UIBuilder.Frame(parent, {
		Name = "ExpanimatorRoot",
		BackgroundColor3 = T.Base,
		Size = UDim2.fromScale(1, 1),
		ClipsDescendants = true,
	})
	self.Root = root
	self.UIScale = Instance.new("UIScale")
	self.UIScale.Scale = self.Engine:GetSetting("UIScale") or 1
	self.UIScale.Parent = root
	self:BuildHeader()
	self:BuildToolbar()
	self:BuildMain()
	self:BuildStatus()
end

-- =====================================================================
-- Header
-- =====================================================================
function TimelineUI:BuildHeader()
	local header = UIBuilder.Frame(self.Root, {
		Name = "Header",
		BackgroundColor3 = T.Bg,
		Size = UDim2.new(1, 0, 0, 52),
	})
	self._header = header
	UIBuilder.Divider(header, {
		Position = UDim2.new(0, 0, 1, -1),
	})
	local logo = UIBuilder.Frame(header, {
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 236, 1, 0),
		Position = UDim2.new(0, 12, 0, 0),
	})
	UIBuilder.Label(logo, "EXPANIMATOR", {
		Size = UDim2.new(0, 190, 0, 26),
		Position = UDim2.new(0, 0, 0, 6),
		Font = T.FontBlack,
		TextSize = 19,
		TextColor3 = T.Accent,
	})
	UIBuilder.Badge(logo, "NOVA " .. Constants.VERSION, T.AccentDim, {
		Position = UDim2.new(0, 0, 0, 32),
	})
	self._projectLabel = UIBuilder.Label(header, "No project", {
		Size = UDim2.new(1, -730, 0, 22),
		Position = UDim2.new(0, 250, 0, 8),
		Font = T.FontBold,
		TextSize = 14,
		TextColor3 = T.Text,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	self._projectMeta = UIBuilder.Label(header, "Create a project to begin", {
		Size = UDim2.new(1, -730, 0, 18),
		Position = UDim2.new(0, 250, 0, 29),
		TextSize = 10,
		TextColor3 = T.TextDim,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local actions = UIBuilder.Frame(header, {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 0),
		Size = UDim2.new(0, 510, 1, 0),
	})
	local function action(text: string, x: number, width: number, callback: () -> (), accent: boolean?)
		local button = UIBuilder.Button(actions, text, {
			Size = UDim2.new(0, width, 0, 28),
			Position = UDim2.new(0, x, 0, 12),
			BackgroundColor3 = accent and T.AccentDim or T.Card,
			TextColor3 = accent and Color3.new(1, 1, 1) or T.Text,
			TextSize = 11,
			Font = T.FontBold,
		})
		button.MouseButton1Click:Connect(callback)
		return button
	end
	action("New", 0, 52, function()
		self.Deps.Dialogs:OpenProjectHub()
	end, true)
	action("Open", 58, 52, function()
		self.Deps.Dialogs:OpenProjectHub()
	end)
	action("Save", 116, 52, function()
		self.Engine:SaveProject()
	end)
	action("Export", 174, 60, function()
		self.ToolsDrawer:SetTab("Export")
	end)
	self._undoButton = action("Undo", 244, 54, function()
		self.Engine:Undo()
	end)
	self._redoButton = action("Redo", 302, 54, function()
		self.Engine:Redo()
	end)
	action("⌘K", 374, 46, function()
		self:OpenCommandPalette()
	end)
	action("?", 424, 34, function()
		self.Deps.Dialogs:OpenHelp()
	end)
	action("⚙", 462, 34, function()
		self.Deps.Dialogs:OpenSettings()
	end)
	self._projectLabel.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			self.Deps.Dialogs:Prompt("Rename Project", "Project name", self.Engine.Project and self.Engine.Project.Name or "", function(name)
				if name and name ~= "" and self.Engine.Project then
					self.Engine:SetProjectName(name)
				end
			end)
		end
	end)
end

-- =====================================================================
-- Toolbar
-- =====================================================================
function TimelineUI:BuildToolbar()
	local bar = UIBuilder.Frame(self.Root, {
		Name = "Toolbar",
		BackgroundColor3 = T.Panel,
		Position = UDim2.new(0, 0, 0, 52),
		Size = UDim2.new(1, 0, 0, 36),
	})
	self._toolbar = bar
	UIBuilder.Divider(bar, {
		Position = UDim2.new(0, 0, 1, -1),
	})
	local toolScroll = UIBuilder.ScrollingFrame(bar, {
		Name = "ToolScroll",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -160, 1, 0),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.None,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 4,
	})
	self._toolScroll = toolScroll
	local x = 10
	local function toolButton(text: string, tool: string, width: number?)
		local button = UIBuilder.Button(toolScroll, text, {
			Size = UDim2.new(0, width or 58, 0, 26),
			Position = UDim2.new(0, x, 0, 5),
			TextSize = 11,
			Font = T.FontBold,
		})
		button.MouseButton1Click:Connect(function()
			self:SetTool(tool)
		end)
		x += (width or 58) + 4
		self._toolButtons = self._toolButtons or {}
		self._toolButtons[tool] = button
		return button
	end
	toolButton("Select", "Select")
	toolButton("Move", "Move")
	toolButton("Rotate", "Rotate")
	toolButton("IK", "IK")
	x += 8
	local addTrack = UIBuilder.Button(toolScroll, "+ Track", {
		Size = UDim2.new(0, 68, 0, 26),
		Position = UDim2.new(0, x, 0, 5),
		BackgroundColor3 = T.AccentDim,
		TextSize = 11,
		Font = T.FontBold,
	})
	addTrack.MouseButton1Click:Connect(function()
		self:AddTrackFromSelection()
	end)
	x += 72
	local special = UIBuilder.Dropdown(toolScroll, { "Camera", "Lighting", "Cinema", "Marker", "Subtitle", "Terrain" }, "Special", function(value)
		self.Engine:AddSpecialTrack(value)
	end)
	special.Size = UDim2.new(0, 92, 0, 26)
	special.Position = UDim2.new(0, x, 0, 5)
	special.Text = "+ Special"
	x += 96
	local function toggle(text: string, initial: boolean, callback: (boolean) -> (), width: number?)
		local row = UIBuilder.Toggle(toolScroll, "", initial, callback)
		row.Size = UDim2.new(0, width or 78, 0, 26)
		row.Position = UDim2.new(0, x, 0, 5)
		UIBuilder.Label(row, text, {
			Size = UDim2.new(1, -30, 1, 0),
			TextSize = 10,
			TextColor3 = T.TextDim,
		})
		x += (width or 78) + 4
	end
	toggle("Auto-Key", self.Engine:GetSetting("AutoKey") == true, function(value)
		self.Engine:SetSetting("AutoKey", value)
	end)
	toggle("Snap", self.Engine:GetSetting("SnapKeys") ~= false, function(value)
		self.Engine:SetSetting("SnapKeys", value)
	end)
	toggle("Onion", self.Deps.Overlays.OnionEnabled, function(value)
		self.Deps.Overlays:SetOnionEnabled(value)
	end)
	toggle("Path", self.Deps.Overlays.MotionPathEnabled, function(value)
		self.Deps.Overlays:SetMotionPathEnabled(value)
	end)
	toggle("Camera", self.Engine:GetSetting("CameraPreview") ~= false, function(value)
		self.Engine:SetSetting("CameraPreview", value)
		if not value then
			self.Engine:RestoreCamera()
		else
			self.Engine:EvaluateAtFrame(self.Engine.Frame)
		end
	end)
	toggle("Cinema", self.Engine:GetSetting("CinemaPreview") ~= false, function(value)
		self.Engine:SetSetting("CinemaPreview", value)
		self.Deps.Overlays:SetCinemaEnabled(value)
	end)
	local loop = UIBuilder.Button(bar, "Loop", {
		Size = UDim2.new(0, 52, 0, 26),
		Position = UDim2.new(0, x, 0, 5),
		TextSize = 10,
	})
	loop.MouseButton1Click:Connect(function()
		if self.Engine.Project then
			self.Engine:SetLoopEnabled(not self.Engine.Project.LoopEnabled)
		end
	end)
	x += 56
	local zoomOut = UIBuilder.IconButton(bar, "−", {
		Size = UDim2.new(0, 26, 0, 26),
		Position = UDim2.new(1, -150, 0, 5),
		TextSize = 14,
	})
	local zoomIn = UIBuilder.IconButton(bar, "+", {
		Size = UDim2.new(0, 26, 0, 26),
		Position = UDim2.new(1, -120, 0, 5),
		TextSize = 14,
	})
	local fit = UIBuilder.Button(bar, "Fit", {
		Size = UDim2.new(0, 42, 0, 26),
		Position = UDim2.new(1, -90, 0, 5),
		TextSize = 10,
	})
	local reset = UIBuilder.Button(bar, "Reset", {
		Size = UDim2.new(0, 48, 0, 26),
		Position = UDim2.new(1, -44, 0, 5),
		TextSize = 10,
	})
	zoomOut.MouseButton1Click:Connect(function()
		self.PxPerFrame = math.clamp(self.PxPerFrame / 1.25, Constants.Theme.MinPxPerFrame, Constants.Theme.MaxPxPerFrame)
		self:RefreshTimeline()
	end)
	zoomIn.MouseButton1Click:Connect(function()
		self.PxPerFrame = math.clamp(self.PxPerFrame * 1.25, Constants.Theme.MinPxPerFrame, Constants.Theme.MaxPxPerFrame)
		self:RefreshTimeline()
	end)
	fit.MouseButton1Click:Connect(function()
		self:FitTimeline()
	end)
	reset.MouseButton1Click:Connect(function()
		self.PxPerFrame = 6
		self:RefreshTimeline()
	end)
	toolScroll.CanvasSize = UDim2.new(0, x + 12, 0, 0)
	self:SetTool("Select")
end

function TimelineUI:SetTool(tool: string)
	self.Tool = tool
	for key, button in pairs(self._toolButtons or {}) do
		button.BackgroundColor3 = key == tool and T.AccentDim or T.Card
		button.TextColor3 = key == tool and Color3.new(1, 1, 1) or T.Text
	end
	if self.Deps.Gizmos then
		self.Deps.Gizmos:SetTool(tool == "IK" and "Select" or tool)
	end
	if self.Deps.Picker then
		local widget = self.Ctx.Widget
		self.Deps.Picker:SetEnabled(tool == "Select" and (not widget or widget.Enabled))
	end
end

function TimelineUI:AddTrackFromSelection()
	local selected = Selection:Get()
	local instance = selected[1]
	if not instance then
		self.Engine:Notify("Select a model, part, sound, camera or effect in the Explorer first", "warn")
		return
	end
	local kind = self.Engine.DetectKind(instance)
	self.Engine:AddTrack(instance, kind)
end

-- =====================================================================
-- Main layout
-- =====================================================================
function TimelineUI:BuildMain()
	local main = UIBuilder.Frame(self.Root, {
		Name = "Main",
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 88),
		Size = UDim2.new(1, 0, 1, -112),
	})
	self._main = main

	local outliner = UIBuilder.Frame(main, {
		Name = "Outliner",
		BackgroundColor3 = T.Panel,
		Size = UDim2.new(0, Constants.Theme.OutlinerWidth, 1, 0),
	})
	UIBuilder.Divider(outliner, {
		Position = UDim2.new(1, -1, 0, 0),
		Size = UDim2.new(0, 1, 1, 0),
	})
	self._outliner = outliner
	self:BuildOutliner(outliner)

	local center = UIBuilder.Frame(main, {
		Name = "Center",
		BackgroundColor3 = T.Bg,
		Position = UDim2.new(0, Constants.Theme.OutlinerWidth, 0, 0),
		Size = UDim2.new(1, -(Constants.Theme.OutlinerWidth + Constants.Theme.DrawerWidth), 1, 0),
	})
	self._center = center
	self:BuildTimeline(center)

	local drawer = UIBuilder.Frame(main, {
		Name = "Drawer",
		BackgroundColor3 = T.Panel,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0, Constants.Theme.DrawerWidth, 1, 0),
	})
	self._drawer = drawer
	UIBuilder.Divider(drawer, {
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(0, 1, 1, 0),
	})
	self.ToolsDrawer:Build(drawer)
end

function TimelineUI:BuildOutliner(parent: Instance)
	local header = UIBuilder.Frame(parent, {
		BackgroundColor3 = T.Panel,
		Size = UDim2.new(1, 0, 0, 28),
	})
	UIBuilder.Label(header, "TRACKS", {
		Size = UDim2.new(1, -40, 1, 0),
		Position = UDim2.new(0, 10, 0, 0),
		Font = T.FontBold,
		TextSize = 10,
		TextColor3 = T.TextDim,
	})
	self._trackCount = UIBuilder.Label(header, "0", {
		Size = UDim2.new(0, 30, 1, 0),
		Position = UDim2.new(1, -32, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 10,
		TextColor3 = T.TextFaint,
	})
	local add = UIBuilder.IconButton(parent, "+", {
		Size = UDim2.new(0, 26, 0, 24),
		Position = UDim2.new(1, -34, 0, 2),
		BackgroundTransparency = 1,
		TextColor3 = T.Accent,
		TextSize = 18,
	})
	add.MouseButton1Click:Connect(function()
		self:AddTrackFromSelection()
	end)
	self._outlinerSearch = UIBuilder.TextBox(parent, "Filter tracks…", {
		Size = UDim2.new(1, -20, 0, 26),
		Position = UDim2.new(0, 10, 0, 32),
		TextSize = 11,
	})
	self._outlinerSearch:GetPropertyChangedSignal("Text"):Connect(function()
		self:RefreshOutliner()
	end)
	local list = UIBuilder.ScrollingFrame(parent, {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 66),
		Size = UDim2.new(1, 0, 1, -66),
		ScrollBarThickness = 5,
	})
	self._outlinerList = list
end

function TimelineUI:BuildTimeline(parent: Instance)
	local transport = UIBuilder.Frame(parent, {
		Name = "Transport",
		BackgroundColor3 = T.Panel,
		Size = UDim2.new(1, 0, 0, 40),
	})
	local play = UIBuilder.IconButton(transport, "▶", {
		Size = UDim2.new(0, 34, 0, 30),
		Position = UDim2.new(0, 8, 0, 5),
		BackgroundColor3 = T.AccentDim,
		TextSize = 15,
	})
	local stop = UIBuilder.IconButton(transport, "■", {
		Size = UDim2.new(0, 30, 0, 30),
		Position = UDim2.new(0, 46, 0, 5),
		TextSize = 12,
	})
	local prev = UIBuilder.IconButton(transport, "◀", {
		Size = UDim2.new(0, 26, 0, 30),
		Position = UDim2.new(0, 80, 0, 5),
		TextSize = 10,
	})
	local next = UIBuilder.IconButton(transport, "▶", {
		Size = UDim2.new(0, 26, 0, 30),
		Position = UDim2.new(0, 108, 0, 5),
		TextSize = 10,
	})
	self._frameBox = UIBuilder.TextBox(transport, "Frame", {
		Size = UDim2.new(0, 84, 0, 26),
		Position = UDim2.new(0, 142, 0, 7),
		Text = "0",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 12,
	})
	self._timeLabel = UIBuilder.Label(transport, "0:00.00", {
		Size = UDim2.new(0, 90, 0, 26),
		Position = UDim2.new(0, 232, 0, 7),
		TextSize = 11,
		TextColor3 = T.TextDim,
	})
	self._fpsLabel = UIBuilder.Label(transport, "30 fps", {
		Size = UDim2.new(0, 60, 0, 26),
		Position = UDim2.new(0, 322, 0, 7),
		TextSize = 10,
		TextColor3 = T.TextDim,
	})
	local speed = UIBuilder.Dropdown(transport, { 0.25, 0.5, 1, 2, 4 }, 1, function(value)
		self.Engine:SetSpeed(tonumber(value) or 1)
	end)
	speed.Size = UDim2.new(0, 64, 0, 26)
	speed.Position = UDim2.new(0, 386, 0, 7)
	self._loopButton = UIBuilder.Button(transport, "Loop off", {
		Size = UDim2.new(0, 76, 0, 26),
		Position = UDim2.new(0, 456, 0, 7),
		TextSize = 10,
	})
	self._loopButton.MouseButton1Click:Connect(function()
		if self.Engine.Project then
			self.Engine:SetLoopEnabled(not self.Engine.Project.LoopEnabled)
		end
	end)
	self._snapLabel = UIBuilder.Label(transport, "Snap 1f", {
		Size = UDim2.new(0, 90, 0, 26),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 7),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 10,
		TextColor3 = T.TextFaint,
	})
	play.MouseButton1Click:Connect(function()
		self.Engine:TogglePlay()
	end)
	stop.MouseButton1Click:Connect(function()
		self.Engine:Stop()
	end)
	prev.MouseButton1Click:Connect(function()
		self:GoToPrevKey()
	end)
	next.MouseButton1Click:Connect(function()
		self:GoToNextKey()
	end)
	self._frameBox.FocusLost:Connect(function()
		local frame = tonumber(self._frameBox.Text)
		if frame then
			self.Engine:SetFrame(frame)
		else
			self._frameBox.Text = tostring(math.floor(self.Engine.Frame))
		end
	end)
	self._playButton = play

	local rulerClip = UIBuilder.Frame(parent, {
		Name = "RulerClip",
		BackgroundColor3 = T.PanelDark,
		Position = UDim2.new(0, 0, 0, 40),
		Size = UDim2.new(1, 0, 0, RULER_H),
		ClipsDescendants = true,
	})
	self._rulerClip = rulerClip
	local rulerContent = UIBuilder.Frame(rulerClip, {
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 1000, 1, 0),
	})
	self._rulerContent = rulerContent
	self._rulerScrub = Instance.new("TextButton")
	self._rulerScrub.BackgroundTransparency = 1
	self._rulerScrub.Text = ""
	self._rulerScrub.Size = UDim2.fromScale(1, 1)
	self._rulerScrub.ZIndex = 4
	self._rulerScrub.Parent = rulerClip
	self._rulerScrub.MouseButton1Down:Connect(function(x)
		self._scrubbing = true
		self:ScrubToX(x)
	end)
	self._rulerScrub.MouseMoved:Connect(function(x)
		if self._scrubbing then
			self:ScrubToX(x)
		end
	end)
	self._rulerScrub.MouseButton1Up:Connect(function()
		self._scrubbing = false
	end)

	local sheet = UIBuilder.ScrollingFrame(parent, {
		Name = "DopeSheet",
		BackgroundColor3 = T.Base,
		Position = UDim2.new(0, 0, 0, 66),
		Size = UDim2.new(1, 0, 1, -66),
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.None,
		ScrollingDirection = Enum.ScrollingDirection.XY,
	})
	self._sheet = sheet
	local content = UIBuilder.Frame(sheet, {
		Name = "DopeContent",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 1000, 0, 400),
	})
	self._dopeContent = content
	local dragSurface = Instance.new("TextButton")
	dragSurface.Name = "DragSurface"
	dragSurface.BackgroundTransparency = 1
	dragSurface.Text = ""
	dragSurface.Size = UDim2.fromScale(1, 1)
	dragSurface.ZIndex = 2
	dragSurface.Parent = content
	self._dragSurface = dragSurface
	dragSurface.MouseButton1Down:Connect(function(x, y)
		self:BeginMarquee(x, y)
	end)
	dragSurface.MouseMoved:Connect(function(x, y)
		if self._marquee then
			self:UpdateMarquee(x, y)
		end
	end)
	dragSurface.MouseButton1Up:Connect(function()
		self:EndMarquee()
	end)
	sheet:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		self:UpdateRulerScroll()
	end)
end

function TimelineUI:BuildStatus()
	local bar = UIBuilder.Frame(self.Root, {
		Name = "Status",
		BackgroundColor3 = T.PanelDark,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 24),
	})
	self._statusBar = bar
	UIBuilder.Divider(bar, {
		Position = UDim2.new(0, 0, 0, 0),
	})
	self._status = UIBuilder.Label(bar, "Ready", {
		Size = UDim2.new(0.5, -12, 1, 0),
		Position = UDim2.new(0, 10, 0, 0),
		TextSize = 10,
		TextColor3 = T.TextDim,
	})
	self._stats = UIBuilder.Label(bar, "", {
		Size = UDim2.new(0, 320, 1, 0),
		Position = UDim2.new(0.5, -160, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 10,
		TextColor3 = T.TextFaint,
	})
	self._version = UIBuilder.Label(bar, "Expanimator " .. Constants.VERSION .. " • " .. Constants.BUILD, {
		Size = UDim2.new(0, 230, 1, 0),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 9,
		TextColor3 = T.TextFaint,
	})
end

-- =====================================================================
-- Signals
-- =====================================================================
function TimelineUI:Connect()
	local function add(signal: any, fn: (...any) -> ())
		local ok, connection = pcall(function()
			return signal:Connect(fn)
		end)
		if ok and connection then
			table.insert(self._connections, connection)
		end
	end
	add(self.Engine.Changed, function()
		if self._draggingKey or self._marquee then
			self._pendingRefresh = true
		else
			self:ScheduleRefresh()
		end
	end)
	add(self.Engine.ProjectLoaded, function()
		self:RefreshAll()
	end)
	add(self.Engine.SelectionChanged, function()
		if not self._marquee then
			self:RefreshSelection()
			self.ToolsDrawer:Refresh()
		end
	end)
	add(self.Engine.FrameChanged, function()
		self:UpdatePlayhead()
	end)
	add(self.Engine.PlayStateChanged, function(playing)
		self._playButton.Text = playing and "❚❚" or "▶"
		self._playButton.BackgroundColor3 = playing and T.Danger or T.AccentDim
		self:SetStatus(playing and "Playing" or "Paused", playing and "ok" or nil)
	end)
	add(self.Engine.Status, function(message, kind)
		self:SetStatus(message, kind)
	end)
	local okMouse, mouse = pcall(function()
		return self.Plugin:GetMouse()
	end)
	if okMouse and mouse then
		self._mouse = mouse
		local okMove, moveConnection = pcall(function()
			return mouse.Move:Connect(function()
				self:_UpdateKeyDrag(mouse.X)
			end)
		end)
		if okMove and moveConnection then
			table.insert(self._connections, moveConnection)
		end
		local okInput, inputConnection = pcall(function()
			return UserInputService.InputChanged:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseMovement then
					self:_UpdateKeyDrag(input.Position.X)
					if self._marquee then
						local origin = self._dopeContent.AbsolutePosition
						self:UpdateMarquee(input.Position.X - origin.X, input.Position.Y - origin.Y)
					end
					if self._scrubbing and self._rulerClip then
						self:ScrubToX(input.Position.X - self._rulerClip.AbsolutePosition.X)
					end
				end
			end)
		end)
		if okInput and inputConnection then
			table.insert(self._connections, inputConnection)
		end
		local okConnection, connection = pcall(function()
			return mouse.Button1Up:Connect(function()
				if self._draggingKey then
					self._draggingKey = nil
					self.Engine:FireChanged()
					self._pendingRefresh = false
					self:RefreshAll()
				end
				if self._marquee then
					self:EndMarquee()
				end
			end)
		end)
		if okConnection and connection then
			table.insert(self._connections, connection)
		end
	end
	self:BindShortcuts()
end

-- =====================================================================
-- Keyboard shortcuts
-- =====================================================================
-- Keyboard events inside a DockWidget are delivered to the focused GuiObject
-- and do not bubble. Bind the major containers as well as UserInputService,
-- then de-duplicate the same physical press by key and timestamp.
function TimelineUI:BindShortcuts()
	local hosts = {
		self.Ctx.Widget,
		self.Root,
		self._header,
		self._toolbar,
		self._main,
		self._outliner,
		self._center,
		self._drawer,
		self._sheet,
		self._dopeContent,
		self._rulerClip,
		self._statusBar,
	}
	local seen = {}
	local function addHost(host: any)
		if not host or seen[host] then
			return
		end
		seen[host] = true
		local ok, connection = pcall(function()
			return host.InputBegan:Connect(function(input)
				self:HandleShortcut(input, false)
			end)
		end)
		if ok and connection then
			table.insert(self._connections, connection)
		end
	end
	for _, host in ipairs(hosts) do
		addHost(host)
	end
	local ok, connection = pcall(function()
		return UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if not gameProcessed then
				self:HandleShortcut(input, true)
			end
		end)
	end)
	if ok and connection then
		table.insert(self._connections, connection)
	end
end

local function keyDown(...: Enum.KeyCode): boolean
	for _, key in ipairs({ ... }) do
		local ok, down = pcall(function()
			return UserInputService:IsKeyDown(key)
		end)
		if ok and down then
			return true
		end
	end
	return false
end

local VIEWPORT_SAFE = {
	[Enum.KeyCode.Space] = true,
	[Enum.KeyCode.Return] = true,
	[Enum.KeyCode.KeypadEnter] = true,
	[Enum.KeyCode.J] = true,
	[Enum.KeyCode.K] = true,
}

function TimelineUI:HandleShortcut(input: InputObject, fromViewport: boolean?)
	if not input or input.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end
	local widget = self.Ctx.Widget
	if widget and not widget.Enabled then
		return
	end
	local key = input.KeyCode
	local ctrl = keyDown(Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl, Enum.KeyCode.LeftMeta, Enum.KeyCode.RightMeta)
	local shift = keyDown(Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift)
	pcall(function()
		ctrl = ctrl or input:IsModifierKeyDown(Enum.ModifierKey.Ctrl)
		shift = shift or input:IsModifierKeyDown(Enum.ModifierKey.Shift)
	end)

	-- Cinema mode deliberately hides the studio; Ctrl+H must still work.
	local cinemaToggle = ctrl and key == Enum.KeyCode.H
	if self._cinemaHidden and not cinemaToggle then
		return
	end
	if fromViewport and not (VIEWPORT_SAFE[key] or cinemaToggle) then
		return
	end
	if UserInputService:GetFocusedTextBox() then
		return
	end
	local dialogs = self.Deps.Dialogs
	if dialogs and dialogs.IsModalOpen and dialogs:IsModalOpen() then
		return
	end

	-- The same press can arrive from several GUI hosts and UserInputService.
	local now = os.clock()
	self._lastShortcutAt = self._lastShortcutAt or {}
	if self._lastShortcutAt[key] and now - self._lastShortcutAt[key] < 0.08 then
		return
	end
	self._lastShortcutAt[key] = now

	local engine = self.Engine
	local project = engine.Project
	local ok, err = pcall(function()
		if cinemaToggle then
			self:ToggleCinemaHide()
			return
		end
		if ctrl and key == Enum.KeyCode.S then
			engine:SaveProject()
		elseif ctrl and key == Enum.KeyCode.Z then
			if shift then
				engine:Redo()
			else
				engine:Undo()
			end
		elseif ctrl and key == Enum.KeyCode.Y then
			engine:Redo()
		elseif ctrl and key == Enum.KeyCode.C then
			engine:CopySelectedKeys()
		elseif ctrl and key == Enum.KeyCode.X then
			engine:CutSelectedKeys()
		elseif ctrl and key == Enum.KeyCode.V then
			engine:PasteKeys(engine.Frame)
		elseif ctrl and key == Enum.KeyCode.A then
			engine:SelectAllKeys()
		elseif ctrl and key == Enum.KeyCode.G then
			engine:Group()
		elseif ctrl and key == Enum.KeyCode.U then
			engine:Ungroup()
		elseif ctrl and key == Enum.KeyCode.R then
			engine:MirrorPose()
		elseif ctrl and (key == Enum.KeyCode.P or key == Enum.KeyCode.K) then
			self:OpenCommandPalette()
		elseif ctrl and key == Enum.KeyCode.N then
			self.Deps.Dialogs:OpenProjectHub()
		elseif shift and key == Enum.KeyCode.Slash then
			self.Deps.Dialogs:OpenHelp()
		elseif not project then
			return
		elseif key == Enum.KeyCode.Space then
			engine:TogglePlay()
		elseif key == Enum.KeyCode.Home then
			engine:SetFrame(0)
		elseif key == Enum.KeyCode.End then
			engine:SetFrame(math.max(engine:GetLastKeyFrame(), 0))
		elseif key == Enum.KeyCode.Left then
			engine:SetFrame(engine.Frame - (shift and 10 or 1))
		elseif key == Enum.KeyCode.Right then
			engine:SetFrame(engine.Frame + (shift and 10 or 1))
		elseif key == Enum.KeyCode.J then
			self:GoToPrevKey()
		elseif key == Enum.KeyCode.K then
			self:GoToNextKey()
		elseif key == Enum.KeyCode.Tab then
			engine:SetLoopEnabled(not project.LoopEnabled)
		elseif key == Enum.KeyCode.LeftBracket then
			engine:SetLoopIn(engine.Frame)
		elseif key == Enum.KeyCode.RightBracket then
			engine:SetLoopOut(engine.Frame)
		elseif key == Enum.KeyCode.Return or key == Enum.KeyCode.KeypadEnter then
			if shift then
				engine:KeyAllJoints()
			else
				local active = engine:GetActiveChannel()
				if active then
					engine:KeyChannel(active.TrackId, active.Channel)
				else
					local track = engine:GetSelectedTrack()
					if track then
						engine:KeyTrack(track.Id)
					else
						engine:KeyAllJoints()
					end
				end
			end
		elseif key == Enum.KeyCode.A then
			local value = not (engine:GetSetting("AutoKey") == true)
			engine:SetSetting("AutoKey", value)
			self:Toast("Auto-Key " .. (value and "on" or "off"), "ok")
		elseif key == Enum.KeyCode.G then
			self:ResetPose()
		elseif key == Enum.KeyCode.M then
			engine:Split(engine.Frame)
		elseif key == Enum.KeyCode.B then
			self.Deps.Overlays:SetOnionEnabled(not self.Deps.Overlays:IsOnionEnabled())
		elseif key == Enum.KeyCode.N then
			self.Deps.Overlays:RefreshOnion(true)
			self:Toast("Onion frame stamped", "ok")
		elseif key == Enum.KeyCode.C then
			local enabled = engine:GetSetting("CameraPreview") ~= false
			engine:SetSetting("CameraPreview", not enabled)
			if enabled then
				engine:RestoreCamera()
			else
				engine:EvaluateAtFrame(engine.Frame)
			end
			self:Toast("Camera preview " .. (enabled and "off" or "on"), "ok")
		elseif key == Enum.KeyCode.F then
			self:FitTimeline()
		elseif key == Enum.KeyCode.Q then
			self:SetTool("Select")
		elseif key == Enum.KeyCode.R then
			self:SetTool("Rotate")
		elseif key == Enum.KeyCode.T then
			self:SetTool("Move")
		elseif key == Enum.KeyCode.I then
			self:SetTool("IK")
		elseif key == Enum.KeyCode.L then
			local world = engine:GetSetting("AxisWorld") == true
			engine:SetSetting("AxisWorld", not world)
			self:Toast("Axes: " .. (world and "Local" or "World"), "ok")
		elseif key == Enum.KeyCode.Delete or key == Enum.KeyCode.Backspace then
			engine:DeleteSelectedKeys()
		elseif key == Enum.KeyCode.Escape then
			engine:ClearKeySelection()
		elseif key == Enum.KeyCode.Asterisk or key == Enum.KeyCode.KeypadMultiply then
			engine:AddMarker(("Marker %d"):format(math.floor(engine.Frame + 0.5)))
		end
	end)
	if not ok then
		warn("[Expanimator] shortcut error: " .. tostring(err))
	end
end

function TimelineUI:ResetPose()
	local track = self.Engine:GetSelectedTrack()
	if track and track.Kind == "Rig" and track.Target then
		local rig = self.Engine:EnsureRig(track.Target)
		if rig then
			RigController.ResetPose(rig)
			self.Engine:Notify("Rest pose applied — key it to keep it", "ok")
			return
		end
	end
	self.Engine:Notify("Select a rig track to reset its pose", "warn")
end

function TimelineUI:ToggleCinemaHide()
	self._cinemaHidden = not self._cinemaHidden
	self.Root.Visible = not self._cinemaHidden
	if self._cinemaHidden then
		if self._cinemaGui then
			self._cinemaGui:Destroy()
		end
		local ok, gui = pcall(function()
			local screen = Instance.new("ScreenGui")
			screen.Name = "ExpanimatorCinemaMode"
			screen.DisplayOrder = 50
			screen.ResetOnSpawn = false
			screen.Parent = CoreGui
			local button = Instance.new("TextButton")
			button.Name = "ExitCinemaMode"
			button.AnchorPoint = Vector2.new(1, 0)
			button.Position = UDim2.new(1, -18, 0, 18)
			button.Size = UDim2.new(0, 260, 0, 34)
			button.BackgroundColor3 = Color3.fromRGB(20, 24, 31)
			button.BackgroundTransparency = 0.15
			button.TextColor3 = Color3.fromRGB(232, 237, 246)
			button.Font = Enum.Font.GothamMedium
			button.TextSize = 12
			button.Text = "Cinema mode — Ctrl+H to exit"
			button.AutoButtonColor = false
			button.Parent = screen
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 8)
			corner.Parent = button
			button.MouseButton1Click:Connect(function()
				self:ToggleCinemaHide()
			end)
			return screen
		end)
		self._cinemaGui = ok and gui or nil
	else
		if self._cinemaGui then
			self._cinemaGui:Destroy()
			self._cinemaGui = nil
		end
	end
end

function TimelineUI:_UpdateKeyDrag(x: number)
	local drag = self._draggingKey
	if not drag then
		return
	end
	local delta = math.floor((x - drag.StartX) / math.max(0.01, self.PxPerFrame) + 0.5)
	if delta ~= 0 and not drag.Pushed then
		drag.Pushed = true
		self.Engine:PushUndo("Move Key")
	end
	self.Engine:SetKeyFrame(drag.Entry, drag.StartFrame + delta, true)
end

function TimelineUI:SetStatus(message: string, kind: string?)
	self._statusToken += 1
	local token = self._statusToken
	self._status.Text = message
	if kind == "error" then
		self._status.TextColor3 = T.Danger
	elseif kind == "warn" then
		self._status.TextColor3 = T.Warn
	elseif kind == "ok" then
		self._status.TextColor3 = T.OK
	else
		self._status.TextColor3 = T.TextDim
	end
	task.delay(6, function()
		if self._statusToken == token and self._status and self._status.Parent then
			self._status.Text = "Ready"
			self._status.TextColor3 = T.TextDim
		end
	end)
end

function TimelineUI:Toast(message: string, kind: string?)
	self.Deps.Dialogs:Toast(message, kind)
end

function TimelineUI:SetUIScale(scale: number)
	self.UIScale.Scale = math.clamp(tonumber(scale) or 1, 0.7, 1.5)
end

function TimelineUI:SetAccent(name: string)
	local accent = nil
	for _, entry in ipairs(Constants.ACCENTS or {}) do
		if entry.Name == name then
			accent = entry.Color
			break
		end
	end
	if accent then
		Constants.Theme.Accent = accent
		self:Toast("Accent set to " .. name .. " (new elements use it immediately)", "ok")
	end
end

function TimelineUI:UpdateRulerScroll()
	if self._sheet and self._rulerContent then
		self._rulerContent.Position = UDim2.new(0, -self._sheet.CanvasPosition.X, 0, 0)
	end
end

function TimelineUI:ScrubToX(x: number)
	-- GuiObject mouse events report coordinates relative to the object. Add the
	-- dope-sheet scroll offset so scrubbing stays aligned after horizontal scrolling.
	local localX = x + (self._sheet and self._sheet.CanvasPosition.X or 0)
	local frame = math.floor(localX / math.max(0.01, self.PxPerFrame) + 0.5)
	self.Engine:SetFrame(frame)
end

function TimelineUI:FitTimeline()
	if not self.Engine.Project then
		return
	end
	local width = self._sheet and self._sheet.AbsoluteSize.X or 600
	self.PxPerFrame = math.clamp((width - 30) / math.max(1, self.Engine.Project.TotalFrames), Constants.Theme.MinPxPerFrame, Constants.Theme.MaxPxPerFrame)
	self:RefreshTimeline()
end

function TimelineUI:GoToPrevKey()
	local keys = self:AllKeyFrames()
	local current = self.Engine.Frame
	local target = 0
	for _, frame in ipairs(keys) do
		if frame < current - 0.01 then
			target = frame
		end
	end
	self.Engine:SetFrame(target)
end

function TimelineUI:GoToNextKey()
	local keys = self:AllKeyFrames()
	local current = self.Engine.Frame
	for _, frame in ipairs(keys) do
		if frame > current + 0.01 then
			self.Engine:SetFrame(frame)
			return
		end
	end
end

function TimelineUI:AllKeyFrames(): { number }
	local out = {}
	local seen = {}
	for _, track in ipairs(self.Engine.Project and self.Engine.Project.Tracks or {}) do
		for _, channel in pairs(track.Channels) do
			for _, key in ipairs(channel.Keys) do
				local bucket = math.floor(key.Frame * 1000 + 0.5)
				if not seen[bucket] then
					seen[bucket] = true
					table.insert(out, key.Frame)
				end
			end
		end
	end
	table.sort(out)
	return out
end

-- =====================================================================
-- Refresh
-- =====================================================================
function TimelineUI:RefreshAll()
	if not self.Root then
		return
	end
	self:RefreshHeader()
	self:RefreshOutliner()
	self:RefreshTimeline()
	self.ToolsDrawer:Refresh()
end

function TimelineUI:ScheduleRefresh(delay: number?)
	if self._refreshScheduled then
		return
	end
	self._refreshScheduled = true
	-- A single gizmo drag or slider move can fire dozens of Changed events.
	-- Coalesce them into one rebuild so the UI stays responsive.
	task.delay(delay or 0.05, function()
		self._refreshScheduled = false
		if not self.Root then
			return
		end
		if self._draggingKey or self._marquee then
			self._pendingRefresh = true
			return
		end
		self:RefreshAll()
	end)
end

function TimelineUI:RefreshHeader()
	local project = self.Engine.Project
	if project then
		self._projectLabel.Text = project.Name
		local tracks = #project.Tracks
		local keys = 0
		for _, track in ipairs(project.Tracks) do
			for _, channel in pairs(track.Channels) do
				keys += #channel.Keys
			end
		end
		self._projectMeta.Text = ("%d tracks • %d keys • %d fps • %d frames"):format(tracks, keys, project.FPS, project.TotalFrames)
		self._projectLabel.TextColor3 = T.Text
		self._loopButton.Text = project.LoopEnabled and "Loop on" or "Loop off"
		self._loopButton.BackgroundColor3 = project.LoopEnabled and T.AccentDim or T.Card
		self._fpsLabel.Text = tostring(project.FPS) .. " fps"
		self._snapLabel.Text = "Snap " .. tostring(self.Engine:GetSetting("SnapFrames")) .. "f"
	else
		self._projectLabel.Text = "No project"
		self._projectMeta.Text = "Create or open a project to begin"
		self._projectLabel.TextColor3 = T.TextFaint
		self._loopButton.Text = "Loop off"
	end
	self._undoButton.Text = self.Engine.History:CanUndo() and "Undo" or "Undo"
	self._redoButton.Text = self.Engine.History:CanRedo() and "Redo" or "Redo"
end

function TimelineUI:RefreshSelection()
	if not self._outlinerList then
		return
	end
	-- Selection changes are cheap; rebuild the two row lists so highlight and
	-- inspector stay in sync.
	self:RefreshOutliner()
	self:RefreshTimeline()
end

function TimelineUI:RefreshOutliner()
	if not self._outlinerList then
		return
	end
	for _, child in ipairs(self._outlinerList:GetChildren()) do
		child:Destroy()
	end
	local project = self.Engine.Project
	if not project then
		self._trackCount.Text = "0"
		UIBuilder.Label(self._outlinerList, "No project open.\nUse New or Open in the ribbon.", {
			Size = UDim2.new(1, -20, 0, 70),
			Position = UDim2.new(0, 10, 0, 14),
			TextWrapped = true,
			TextSize = 11,
			TextColor3 = T.TextFaint,
		})
		return
	end
	self._trackCount.Text = tostring(#project.Tracks)
	local filter = string.lower(string.trim(self._outlinerSearch.Text))
	local visibleTracks = {}
	for _, track in ipairs(project.Tracks) do
		local targetName = track.Target and track.Target.Name or ""
		local searchable = string.lower(track.Name .. " " .. track.Kind .. " " .. targetName)
		if filter == "" or string.find(searchable, filter, 1, true) then
			table.insert(visibleTracks, track)
		end
	end
	local rows, total = buildRowMap({ Tracks = visibleTracks })
	self._outlinerList.CanvasSize = UDim2.new(0, 0, 0, total + 8)
	if #visibleTracks == 0 then
		UIBuilder.Label(self._outlinerList, filter == "" and "No tracks yet" or "No tracks match this filter", {
			Size = UDim2.new(1, -16, 0, 38),
			Position = UDim2.new(0, 8, 0, 12),
			TextWrapped = true,
			TextSize = 11,
			TextColor3 = T.TextFaint,
		})
	end
	for _, track in ipairs(visibleTracks) do
		local rowInfo = rows[track.Id]
		if rowInfo then
			self:BuildOutlinerTrack(track, rowInfo)
			if track.Expanded then
				for _, channelName in ipairs(track.ChannelOrder or {}) do
					local channelInfo = rows[track.Id .. "|" .. channelName]
					if channelInfo then
						self:BuildOutlinerChannel(track, channelName, channelInfo)
					end
				end
			end
		end
	end
end

function TimelineUI:BuildOutlinerTrack(track: any, info: any)
	local selected = self.Engine.Selection[track.Id]
	local row = UIBuilder.Frame(self._outlinerList, {
		Name = "TrackRow_" .. track.Id,
		BackgroundColor3 = selected and T.CardActive or T.Panel,
		Size = UDim2.new(1, -4, 0, info.H),
		Position = UDim2.new(0, 2, 0, info.Y),
	})
	local accent = UIBuilder.Frame(row, {
		BackgroundColor3 = track.Color,
		Size = UDim2.new(0, 3, 1, 0),
	})
	UIBuilder.Corner(accent, 2)
	local indent = track.ParentId and 10 or 0
	local click = Instance.new("TextButton")
	click.BackgroundTransparency = 1
	click.Text = ""
	click.Size = UDim2.fromScale(1, 1)
	click.ZIndex = 1
	click.Parent = row
	click.MouseButton1Click:Connect(function()
		self.Engine:SelectTrack(track.Id, false)
	end)
	local expand = UIBuilder.IconButton(row, track.Expanded and "▾" or "▸", {
		Size = UDim2.new(0, 18, 1, 0),
		Position = UDim2.new(0, 6 + indent, 0, 0),
		BackgroundTransparency = 1,
		TextColor3 = T.TextDim,
		TextSize = 10,
		ZIndex = 3,
	})
	expand.MouseButton1Click:Connect(function()
		self.Engine:SetTrackExpanded(track.Id, not track.Expanded)
	end)
	UIBuilder.Badge(row, Constants.KindInfo(track.Kind).Icon, track.Color, {
		Size = UDim2.new(0, 28, 0, 14),
		Position = UDim2.new(0, 26 + indent, 0.5, -7),
		TextSize = 8,
		ZIndex = 3,
	})
	UIBuilder.Label(row, track.Name, {
		Size = UDim2.new(1, -160 - indent, 1, 0),
		Position = UDim2.new(0, 58 + indent, 0, 0),
		TextSize = 11,
		TextColor3 = track.Muted and T.TextFaint or T.Text,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	local keyCount = 0
	for _, channel in pairs(track.Channels) do
		keyCount += #channel.Keys
	end
	UIBuilder.Label(row, tostring(keyCount), {
		Size = UDim2.new(0, 28, 1, 0),
		Position = UDim2.new(1, -118, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 9,
		TextColor3 = T.TextFaint,
		ZIndex = 3,
	})
	local function flag(glyph: string, x: number, active: boolean, color: Color3, callback: () -> ())
		local button = UIBuilder.IconButton(row, glyph, {
			Size = UDim2.new(0, 18, 0, 18),
			Position = UDim2.new(1, x, 0.5, -9),
			BackgroundTransparency = active and 0.2 or 1,
			BackgroundColor3 = active and color or T.Card,
			TextColor3 = active and color or T.TextFaint,
			TextSize = 9,
			ZIndex = 3,
		})
		button.MouseButton1Click:Connect(callback)
	end
	flag("M", -88, track.Muted, T.Warn, function()
		self.Engine:SetTrackMuted(track.Id, not track.Muted)
	end)
	flag("S", -68, track.Solo, T.Accent, function()
		self.Engine:SetTrackSolo(track.Id, not track.Solo)
	end)
	flag("L", -48, track.Locked, T.Danger, function()
		self.Engine:SetTrackLocked(track.Id, not track.Locked)
	end)
	local more = UIBuilder.IconButton(row, "⋯", {
		Size = UDim2.new(0, 20, 0, 18),
		Position = UDim2.new(1, -26, 0.5, -9),
		BackgroundTransparency = 1,
		TextColor3 = T.TextDim,
		TextSize = 12,
		ZIndex = 3,
	})
	more.MouseButton1Click:Connect(function()
		self:ShowTrackMenu(track, more)
	end)
end

function TimelineUI:BuildOutlinerChannel(track: any, channelName: string, info: any)
	local active = self.Engine.ActiveChannel
	local selected = active and active.TrackId == track.Id and active.Channel == channelName
	local row = UIBuilder.Frame(self._outlinerList, {
		Name = "ChannelRow_" .. track.Id .. "_" .. channelName,
		BackgroundColor3 = selected and T.AccentSoft or T.PanelDark,
		Size = UDim2.new(1, -4, 0, info.H),
		Position = UDim2.new(0, 2, 0, info.Y),
	})
	local button = Instance.new("TextButton")
	button.BackgroundTransparency = 1
	button.Text = ""
	button.Size = UDim2.fromScale(1, 1)
	button.Parent = row
	button.MouseButton1Click:Connect(function()
		self.Engine:SetActiveChannel(track.Id, channelName)
	end)
	UIBuilder.Label(row, channelName, {
		Size = UDim2.new(1, -50, 1, 0),
		Position = UDim2.new(0, 66, 0, 0),
		TextSize = 10,
		TextColor3 = selected and T.Accent or T.TextDim,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local channel = track.Channels[channelName]
	UIBuilder.Label(row, tostring(channel and #channel.Keys or 0), {
		Size = UDim2.new(0, 32, 1, 0),
		Position = UDim2.new(1, -34, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 9,
		TextColor3 = selected and T.Accent or T.TextFaint,
	})
end

function TimelineUI:ShowTrackMenu(track: any, anchor: Instance)
	local menu = UIBuilder.Frame(anchor, {
		Name = "TrackMenu",
		BackgroundColor3 = T.Card,
		Size = UDim2.new(0, 150, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.new(1, -150, 1, 4),
		ZIndex = 80,
	})
	UIBuilder.Corner(menu, 6)
	UIBuilder.Stroke(menu, T.BorderLight, 1)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 1)
	layout.Parent = menu
	local function item(text: string, callback: () -> (), danger: boolean?)
		local button = UIBuilder.Button(menu, text, {
			Size = UDim2.new(1, 0, 0, 24),
			BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = danger and T.Danger or T.Text,
			TextSize = 11,
		})
		UIBuilder.Padding(button, 0, 8, 8, 0, 0)
		button.MouseButton1Click:Connect(function()
			menu:Destroy()
			callback()
		end)
	end
	item("Duplicate", function()
		self.Engine:DuplicateTrack(track.Id)
	end)
	item("Move up", function()
		self.Engine:MoveTrack(track.Id, -1)
	end)
	item("Move down", function()
		self.Engine:MoveTrack(track.Id, 1)
	end)
	item("Group selected", function()
		self.Engine:Group()
	end)
	item("Delete", function()
		self.Deps.Dialogs:Confirm("Delete track", "Delete '" .. track.Name .. "'?", function(ok)
			if ok then
				self.Engine:RemoveTrack(track.Id)
			end
		end)
	end, true)
end

function TimelineUI:RefreshTimeline()
	if not self._dopeContent then
		return
	end
	local project = self.Engine.Project
	local scroll = self._sheet.CanvasPosition
	for _, child in ipairs(self._dopeContent:GetChildren()) do
		if child ~= self._dragSurface then
			child:Destroy()
		end
	end
	self._dragSurface.Size = UDim2.fromScale(1, 1)
	if not project then
		self._sheet.CanvasSize = UDim2.new(0, 0, 0, 0)
		self._rulerContent.Size = UDim2.new(0, 1000, 1, 0)
		return
	end
	local rows, total = buildRowMap(project)
	local width = math.max(200, project.TotalFrames * self.PxPerFrame + 40)
	self._dopeContent.Size = UDim2.new(0, width, 0, total + 20)
	self._sheet.CanvasSize = UDim2.new(0, width, 0, total + 20)
	self._rulerContent.Size = UDim2.new(0, width, 1, 0)
	self:BuildRuler(project, width)
	self:BuildGrid(project, total, width)
	local keyCount = 0
	self._renderedKeys = 0
	for _, track in ipairs(project.Tracks) do
		local info = rows[track.Id]
		if info then
			self:BuildDopeTrack(track, info, project)
			if track.Expanded and track.Kind ~= "Group" then
				for _, channelName in ipairs(track.ChannelOrder or {}) do
					local channelInfo = rows[track.Id .. "|" .. channelName]
					if channelInfo then
						self:BuildDopeChannel(track, channelName, channelInfo, project)
					end
				end
			end
			for _, channel in pairs(track.Channels) do
				keyCount += #channel.Keys
			end
		end
	end
	if keyCount > Constants.MAX_KEYS_RENDERED then
		UIBuilder.Label(self._dopeContent, ("%d keys — showing the first %d"):format(keyCount, Constants.MAX_KEYS_RENDERED), {
			Size = UDim2.new(0, 260, 0, 24),
			Position = UDim2.new(0, 12, 0, 4),
			TextColor3 = T.Warn,
			TextSize = 11,
			ZIndex = 10,
		})
	end
	self:BuildPlayhead(total, project)
	self._sheet.CanvasPosition = Vector2.new(scroll.X, math.min(scroll.Y, math.max(0, total - self._sheet.AbsoluteSize.Y)))
	self:UpdatePlayhead()
	self:UpdateRulerScroll()
end

function TimelineUI:BuildRuler(project: any, width: number)
	for _, child in ipairs(self._rulerContent:GetChildren()) do
		child:Destroy()
	end
	local loopIn = math.clamp(project.LoopIn or 0, 0, project.TotalFrames)
	local loopOut = math.clamp(project.LoopOut or project.TotalFrames, loopIn, project.TotalFrames)
	if loopOut > loopIn then
		UIBuilder.Frame(self._rulerContent, {
			BackgroundColor3 = T.Accent,
			BackgroundTransparency = 0.55,
			Size = UDim2.new(0, (loopOut - loopIn) * self.PxPerFrame, 0, 3),
			Position = UDim2.new(0, loopIn * self.PxPerFrame, 0, 0),
			ZIndex = 3,
		})
		UIBuilder.Label(self._rulerContent, "IN", {
			Size = UDim2.new(0, 24, 0, 12),
			Position = UDim2.new(0, loopIn * self.PxPerFrame + 2, 0, 2),
			TextSize = 8,
			TextColor3 = T.Accent,
			ZIndex = 4,
		})
		UIBuilder.Label(self._rulerContent, "OUT", {
			Size = UDim2.new(0, 30, 0, 12),
			Position = UDim2.new(0, loopOut * self.PxPerFrame - 30, 0, 2),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextSize = 8,
			TextColor3 = T.Accent,
			ZIndex = 4,
		})
	end
	local candidates = { 1, 2, 5, 10, 15, 30, 60, 120, 300, 600 }
	local step = 1
	for _, candidate in ipairs(candidates) do
		step = candidate
		if candidate * self.PxPerFrame >= 70 then
			break
		end
	end
	local minor = math.max(1, math.floor(step / 5))
	local frame = 0
	while frame <= project.TotalFrames do
		local x = frame * self.PxPerFrame
		UIBuilder.Frame(self._rulerContent, {
			BackgroundColor3 = T.Border,
			Size = UDim2.new(0, 1, 1, 0),
			Position = UDim2.new(0, x, 0, 12),
		})
		UIBuilder.Label(self._rulerContent, tostring(math.floor(frame)), {
			Size = UDim2.new(0, 50, 0, 12),
			Position = UDim2.new(0, x + 3, 0, 0),
			TextSize = 9,
			TextColor3 = T.TextFaint,
		})
		frame += step
	end
	local minorFrame = 0
	while minorFrame <= project.TotalFrames do
		local x = minorFrame * self.PxPerFrame
		UIBuilder.Frame(self._rulerContent, {
			BackgroundColor3 = T.Grid,
			Size = UDim2.new(0, 1, 0, 6),
			Position = UDim2.new(0, x, 1, -6),
		})
		minorFrame += minor
	end
end

function TimelineUI:BuildGrid(project: any, total: number, width: number)
	local step = 10
	while step * self.PxPerFrame < 40 do
		step *= 2
	end
	local loopIn = math.clamp(project.LoopIn or 0, 0, project.TotalFrames)
	local loopOut = math.clamp(project.LoopOut or project.TotalFrames, loopIn, project.TotalFrames)
	if loopOut > loopIn then
		UIBuilder.Frame(self._dopeContent, {
			BackgroundColor3 = T.Accent,
			BackgroundTransparency = 0.93,
			Size = UDim2.new(0, (loopOut - loopIn) * self.PxPerFrame, 0, total),
			Position = UDim2.new(0, loopIn * self.PxPerFrame, 0, 0),
			ZIndex = 0,
		})
		for _, frame in ipairs({ loopIn, loopOut }) do
			UIBuilder.Frame(self._dopeContent, {
				BackgroundColor3 = T.Accent,
				BackgroundTransparency = 0.45,
				Size = UDim2.new(0, 1, 0, total),
				Position = UDim2.new(0, frame * self.PxPerFrame, 0, 0),
				ZIndex = 2,
			})
		end
	end
	for frame = 0, project.TotalFrames, step do
		UIBuilder.Frame(self._dopeContent, {
			BackgroundColor3 = T.Grid,
			Size = UDim2.new(0, 1, 0, total),
			Position = UDim2.new(0, frame * self.PxPerFrame, 0, 0),
			ZIndex = 1,
		})
	end
	local rows = buildRowMap(project)
	for _, track in ipairs(project.Tracks) do
		local row = rows[track.Id]
		if row then
			UIBuilder.Frame(self._dopeContent, {
				BackgroundColor3 = T.Border,
				Size = UDim2.new(1, 0, 0, 1),
				Position = UDim2.new(0, 0, 0, row.Y + row.H - 1),
				ZIndex = 1,
			})
		end
	end
end

function TimelineUI:BuildDopeTrack(track: any, info: any, project: any)
	local selected = self.Engine.Selection[track.Id]
	local row = UIBuilder.Frame(self._dopeContent, {
		Name = "DopeTrack_" .. track.Id,
		BackgroundColor3 = selected and T.CardActive or (track.Muted and T.PanelDark or T.Panel),
		BackgroundTransparency = selected and 0.55 or 0.35,
		Size = UDim2.new(1, 0, 0, info.H),
		Position = UDim2.new(0, 0, 0, info.Y),
		ZIndex = 1,
	})
	if track.Kind == "Group" then
		row.BackgroundTransparency = 0.75
	end
end

function TimelineUI:BuildDopeChannel(track: any, channelName: string, info: any, project: any)
	local active = self.Engine.ActiveChannel
	local selectedChannel = active and active.TrackId == track.Id and active.Channel == channelName
	UIBuilder.Frame(self._dopeContent, {
		Name = "DopeChannel_" .. track.Id .. "_" .. channelName,
		BackgroundColor3 = selectedChannel and T.AccentSoft or T.PanelDark,
		BackgroundTransparency = selectedChannel and 0.45 or 0.6,
		Size = UDim2.new(1, 0, 0, info.H),
		Position = UDim2.new(0, 0, 0, info.Y),
		ZIndex = 1,
	})
	local channel = track.Channels[channelName]
	for _, key in ipairs(channel and channel.Keys or {}) do
		local selected = self.Engine.KeySelection[key.Id]
		if (self._renderedKeys or 0) >= Constants.MAX_KEYS_RENDERED and not selected then
			continue
		end
		self._renderedKeys = (self._renderedKeys or 0) + 1
		self:BuildKey(track, channelName, key, info.Y, info.H, project)
	end
end

function TimelineUI:BuildKey(track: any, channelName: string, key: any, rowY: number, rowH: number, project: any)
	local selected = self.Engine.KeySelection[key.Id]
	local button = Instance.new("TextButton")
	button.Name = "Key_" .. key.Id
	button.Text = "◆"
	button.Font = T.FontBold
	button.TextSize = 10
	button.TextColor3 = selected and T.Accent or track.Color
	button.BackgroundTransparency = 1
	button.AutoButtonColor = false
	button.Size = UDim2.new(0, 14, 0, 14)
	button.Position = UDim2.new(0, key.Frame * self.PxPerFrame - 7, 0, rowY + rowH * 0.5 - 7)
	button.ZIndex = 6
	button.Parent = self._dopeContent
	button.MouseButton1Down:Connect(function()
		local additive = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)
		self.Engine:SelectKey(track.Id, channelName, key.Id, additive)
		local mouse = self._mouse
		self._draggingKey = {
			Key = key,
			StartX = mouse and mouse.X or 0,
			StartFrame = key.Frame,
			Entry = { Track = track, TrackId = track.Id, Channel = channelName, Key = key, KeyId = key.Id },
		}
	end)
	button.MouseButton1Up:Connect(function()
		if self._draggingKey and self._draggingKey.Key == key then
			self._draggingKey = nil
			self.Engine:FireChanged()
			if self._pendingRefresh then
				self._pendingRefresh = false
				self:RefreshAll()
			end
		end
	end)
end

function TimelineUI:BuildPlayhead(total: number, project: any)
	local playhead = UIBuilder.Frame(self._dopeContent, {
		Name = "Playhead",
		BackgroundColor3 = T.Playhead,
		Size = UDim2.new(0, 1, 0, total),
		Position = UDim2.new(0, self.Engine.Frame * self.PxPerFrame, 0, 0),
		ZIndex = 7,
	})
	self._playhead = playhead
	local handle = UIBuilder.Frame(playhead, {
		BackgroundColor3 = T.Playhead,
		Size = UDim2.new(0, 9, 0, 9),
		Position = UDim2.new(0, -4, 0, -4),
		ZIndex = 8,
	})
	UIBuilder.Corner(handle, 4)
end

function TimelineUI:UpdatePlayhead()
	if not self._playhead or not self.Engine.Project then
		return
	end
	self._playhead.Position = UDim2.new(0, self.Engine.Frame * self.PxPerFrame, 0, 0)
	self._frameBox.Text = tostring(math.floor(self.Engine.Frame + 0.5))
	self._timeLabel.Text = formatFrame(self.Engine.Frame, self.Engine.Project.FPS)
	if self.Engine.Playing then
		self._playButton.Text = "❚❚"
	else
		self._playButton.Text = "▶"
	end
end

function TimelineUI:BeginMarquee(x: number, y: number)
	if not self.Engine.Project then
		return
	end
	-- Mouse events on the drag surface are relative to the surface, which is the
	-- same coordinate space as the dope content (both scroll together).
	local localX = x
	local localY = y
	self._marquee = { StartX = localX, StartY = localY, X = localX, Y = localY }
	local frame = UIBuilder.Frame(self._dopeContent, {
		Name = "Marquee",
		BackgroundColor3 = T.Accent,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
		Size = UDim2.new(0, 0, 0, 0),
		Position = UDim2.new(0, localX, 0, localY),
		ZIndex = 9,
	})
	UIBuilder.Stroke(frame, T.Accent, 1)
	self._marquee.Frame = frame
end

function TimelineUI:UpdateMarquee(x: number, y: number)
	if not self._marquee then
		return
	end
	local localX = x
	local localY = y
	local x0 = math.min(self._marquee.StartX, localX)
	local y0 = math.min(self._marquee.StartY, localY)
	local x1 = math.max(self._marquee.StartX, localX)
	local y1 = math.max(self._marquee.StartY, localY)
	self._marquee.X = localX
	self._marquee.Y = localY
	self._marquee.Frame.Position = UDim2.new(0, x0, 0, y0)
	self._marquee.Frame.Size = UDim2.new(0, x1 - x0, 0, y1 - y0)
end

function TimelineUI:EndMarquee()
	if not self._marquee then
		return
	end
	local frame = self._marquee.Frame
	local fromX = math.min(self._marquee.StartX, self._marquee.X)
	local toX = math.max(self._marquee.StartX, self._marquee.X)
	local fromY = math.min(self._marquee.StartY, self._marquee.Y)
	local toY = math.max(self._marquee.StartY, self._marquee.Y)
	local fromFrame = fromX / math.max(0.01, self.PxPerFrame)
	local toFrame = toX / math.max(0.01, self.PxPerFrame)
	local rows = buildRowMap(self.Engine.Project)
	self.Engine.KeySelection = {}
	for trackId, info in pairs(rows) do
		if not info.Channel and info.Y + info.H >= fromY and info.Y <= toY then
			local track = info.Track
			for _, channel in pairs(track.Channels) do
				for _, key in ipairs(channel.Keys) do
					if key.Frame >= fromFrame and key.Frame <= toFrame then
						self.Engine.KeySelection[key.Id] = true
					end
				end
			end
		end
	end
	self.Engine.SelectionChanged:Fire()
	frame:Destroy()
	self._marquee = nil
	self:RefreshAll()
end

function TimelineUI:OpenCommandPalette()
	local commands = self:GetCommands()
	self.Deps.Dialogs:OpenCommandPalette(commands)
end

function TimelineUI:GetCommands(): { any }
	local engine = self.Engine
	return {
		{ Name = "Play / Pause", Category = "Playback", Run = function()
			engine:TogglePlay()
		end },
		{ Name = "Stop and return to frame 0", Category = "Playback", Run = function()
			engine:Stop()
		end },
		{ Name = "Go to next key", Category = "Playback", Run = function()
			self:GoToNextKey()
		end },
		{ Name = "Go to previous key", Category = "Playback", Run = function()
			self:GoToPrevKey()
		end },
		{ Name = "New project / Project Hub", Category = "Project", Run = function()
			self.Deps.Dialogs:OpenProjectHub()
		end },
		{ Name = "Save project", Category = "Project", Run = function()
			engine:SaveProject()
		end },
		{ Name = "Export cutscene package", Category = "Export", Run = function()
			self.Deps.Exporter:ExportCutscene()
		end },
		{ Name = "Export all animations", Category = "Export", Run = function()
			self.Deps.Exporter:ExportAllAnimations()
		end },
		{ Name = "Key active channel", Category = "Keying", Run = function()
			local active = engine:GetActiveChannel()
			if active then
				engine:KeyChannel(active.TrackId, active.Channel)
			end
		end },
		{ Name = "Key whole pose (all rigs)", Category = "Keying", Run = function()
			engine:KeyAllJoints()
		end },
		{ Name = "Capture pose to all tracks", Category = "Keying", Run = function()
			engine:CapturePose()
		end },
		{ Name = "Mirror pose", Category = "Keying", Run = function()
			engine:MirrorPose()
		end },
		{ Name = "Add marker at playhead", Category = "Events", Run = function()
			engine:AddMarker("Marker", engine.Frame)
		end },
		{ Name = "Toggle onion skin", Category = "View", Run = function()
			self.Deps.Overlays:SetOnionEnabled(not self.Deps.Overlays:IsOnionEnabled())
		end },
		{ Name = "Fit timeline", Category = "View", Run = function()
			self:FitTimeline()
		end },
		{ Name = "Open settings", Category = "Project", Run = function()
			self.Deps.Dialogs:OpenSettings()
		end },
		{ Name = "Keyboard shortcuts", Category = "Help", Run = function()
			self.Deps.Dialogs:OpenHelp()
		end },
		{ Name = "Undo", Category = "Edit", Run = function()
			engine:Undo()
		end },
		{ Name = "Redo", Category = "Edit", Run = function()
			engine:Redo()
		end },
		{ Name = "Delete selected keys", Category = "Edit", Run = function()
			engine:DeleteSelectedKeys()
		end },
		{ Name = "Copy selected keys", Category = "Edit", Run = function()
			engine:CopySelectedKeys()
		end },
		{ Name = "Paste keys at playhead", Category = "Edit", Run = function()
			engine:PasteKeys()
		end },
		{ Name = "Split selected segments", Category = "Edit", Run = function()
			engine:Split(engine.Frame)
		end },
	}
end

function TimelineUI:Cleanup()
	for _, connection in ipairs(self._connections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	self._connections = {}
	if self._cinemaGui then
		pcall(function()
			self._cinemaGui:Destroy()
		end)
		self._cinemaGui = nil
	end
end

return TimelineUI
