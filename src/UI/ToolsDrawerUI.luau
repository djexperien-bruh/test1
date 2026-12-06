-- Expanimator Studio — ToolsDrawerUI
-- The right-side tabbed drawer: Inspector, Rig Map, Pose Library, Easy Weld,
-- Character Inserter, Export and quick Settings.

local Constants = require(script.Parent.Parent.Core.Constants)
local Util = require(script.Parent.Parent.Core.Util)
local TimelineMath = require(script.Parent.Parent.Core.TimelineMath)
local Interpolation = require(script.Parent.Parent.Animation.Interpolation)
local UIBuilder = require(script.Parent.UIBuilder)

local T = Constants.Theme
local Selection = game:GetService("Selection")

local ToolsDrawer = {}
ToolsDrawer.__index = ToolsDrawer

local TABS = {
	{ Key = "Inspector", Label = "Inspector" },
	{ Key = "Rig", Label = "Rig" },
	{ Key = "Poses", Label = "Poses" },
	{ Key = "Weld", Label = "Weld" },
	{ Key = "Characters", Label = "Cast" },
	{ Key = "Export", Label = "Export" },
	{ Key = "Settings", Label = "Setup" },
}

function ToolsDrawer.new(pluginRef: any, ctx: any, engine: any, deps: any)
	local self = setmetatable({}, ToolsDrawer)
	self.Plugin = pluginRef
	self.Ctx = ctx
	self.Engine = engine
	self.Deps = deps or {}
	self.ActiveTab = "Inspector"
	self._tabButtons = {}
	self._content = nil
	return self
end

function ToolsDrawer:Build(parent: Instance)
	local root = UIBuilder.Frame(parent, {
		Name = "ToolsDrawer",
		BackgroundColor3 = T.Panel,
		Size = UDim2.fromScale(1, 1),
	})
	local tabBar = UIBuilder.ScrollingFrame(root, {
		BackgroundColor3 = T.PanelDark,
		Size = UDim2.new(1, 0, 0, 34),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 0,
	})
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 2)
	tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tabLayout.Parent = tabBar
	for index, tab in ipairs(TABS) do
		local button = UIBuilder.Button(tabBar, tab.Label, {
			Size = UDim2.new(0, 0, 0, 28),
			AutomaticSize = Enum.AutomaticSize.X,
			LayoutOrder = index,
			BackgroundTransparency = 1,
			TextSize = 11,
			TextColor3 = T.TextDim,
		})
		UIBuilder.Padding(button, 0, 7, 7, 0, 0)
		button.MouseButton1Click:Connect(function()
			self:SetTab(tab.Key)
		end)
		self._tabButtons[tab.Key] = button
	end
	self._content = UIBuilder.ScrollingFrame(root, {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 0, 34),
		Size = UDim2.new(1, 0, 1, -34),
		ScrollBarThickness = 5,
	})
	UIBuilder.Padding(self._content, 8)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = self._content
	self:SetTab("Inspector")
end

function ToolsDrawer:ClearContent()
	for _, child in ipairs(self._content:GetChildren()) do
		if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
			child:Destroy()
		end
	end
end

function ToolsDrawer:SetTab(key: string)
	self.ActiveTab = key
	for tabKey, button in pairs(self._tabButtons) do
		button.TextColor3 = tabKey == key and T.Accent or T.TextDim
		button.BackgroundTransparency = tabKey == key and 0.75 or 1
	end
	self:Refresh()
end

function ToolsDrawer:Refresh()
	if not self._content then
		return
	end
	self:ClearContent()
	if self.ActiveTab == "Inspector" then
		self:BuildInspector()
	elseif self.ActiveTab == "Rig" then
		self:BuildRig()
	elseif self.ActiveTab == "Poses" then
		self:BuildPoses()
	elseif self.ActiveTab == "Weld" then
		self:BuildWeld()
	elseif self.ActiveTab == "Characters" then
		self:BuildCharacters()
	elseif self.ActiveTab == "Export" then
		self:BuildExport()
	elseif self.ActiveTab == "Settings" then
		self:BuildSettings()
	end
end

local function hint(parent: Instance, text: string)
	UIBuilder.Label(parent, text, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextSize = 11,
		TextColor3 = T.TextFaint,
	})
end

-- =====================================================================
-- Inspector
-- =====================================================================
function ToolsDrawer:BuildInspector()
	local track = self.Engine:GetSelectedTrack()
	if not track then
		hint(self._content, "Select a track in the outliner or click a part in the viewport with the Select tool.")
		return
	end
	local headerSection, headerContent = UIBuilder.Section(self._content, "TRACK")
	local colorDot = UIBuilder.Frame(headerContent, {
		BackgroundColor3 = track.Color,
		Size = UDim2.new(0, 8, 0, 8),
		Position = UDim2.new(0, 0, 0, 4),
	})
	UIBuilder.Corner(colorDot, 4)
	local nameBox = UIBuilder.TextBox(headerContent, "Track name", {
		Size = UDim2.new(1, 0, 0, 26),
		Text = track.Name,
	})
	nameBox.FocusLost:Connect(function()
		self.Engine:SetTrackName(track.Id, nameBox.Text)
	end)
	UIBuilder.Label(headerContent, track.Kind .. " • " .. tostring(track.Target and track.Target.Name or "no target"), {
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 10,
		TextColor3 = T.TextDim,
	})
	UIBuilder.Toggle(headerContent, "Muted", track.Muted, function(value)
		self.Engine:SetTrackMuted(track.Id, value)
	end)
	UIBuilder.Toggle(headerContent, "Solo", track.Solo, function(value)
		self.Engine:SetTrackSolo(track.Id, value)
	end)
	UIBuilder.Toggle(headerContent, "Locked", track.Locked, function(value)
		self.Engine:SetTrackLocked(track.Id, value)
	end)
	UIBuilder.Toggle(headerContent, "Expanded", track.Expanded, function(value)
		self.Engine:SetTrackExpanded(track.Id, value)
	end)

	local channelSection, channelContent = UIBuilder.Section(self._content, "CHANNELS")
	local channelList = UIBuilder.ScrollingFrame(channelContent, {
		BackgroundColor3 = T.PanelDark,
		Size = UDim2.new(1, 0, 0, 170),
		ScrollBarThickness = 4,
	})
	UIBuilder.Padding(channelList, 4)
	local channelLayout = Instance.new("UIListLayout")
	channelLayout.Padding = UDim.new(0, 1)
	channelLayout.SortOrder = Enum.SortOrder.LayoutOrder
	channelLayout.Parent = channelList
	local active = self.Engine:GetActiveChannel()
	for index, channelName in ipairs(track.ChannelOrder or {}) do
		local channel = track.Channels[channelName]
		if channel then
			local selected = active and active.TrackId == track.Id and active.Channel == channelName
			local row = UIBuilder.Button(channelList, channelName, {
				Size = UDim2.new(1, -4, 0, 22),
				LayoutOrder = index,
				BackgroundColor3 = selected and T.CardActive or T.Card,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextSize = 11,
			})
			UIBuilder.Padding(row, 0, 7, 7, 0, 0)
			UIBuilder.Label(row, tostring(#channel.Keys), {
				Size = UDim2.new(0, 30, 1, 0),
				Position = UDim2.new(1, -34, 0, 0),
				TextXAlignment = Enum.TextXAlignment.Right,
				TextSize = 10,
				TextColor3 = selected and T.Accent or T.TextFaint,
			})
			row.MouseButton1Click:Connect(function()
				self.Engine:SetActiveChannel(track.Id, channelName)
			end)
		end
	end

	if active and active.TrackId == track.Id then
		self:BuildKeyInspector(track, active)
	end
	self:BuildTimeRange()

	if active and active.TrackId == track.Id then
		local valueSection, valueContent = UIBuilder.Section(self._content, "VALUE — " .. active.Channel)
		local current = self.Engine:ReadCurrentValue(track, active.Channel)
		local typeName = typeof(current)
		UIBuilder.Label(valueContent, "Type: " .. tostring(typeName), {
			Size = UDim2.new(1, 0, 0, 18),
			TextSize = 10,
			TextColor3 = T.TextDim,
		})
		if current == nil then
			hint(valueContent, "This channel has no readable scene value. Add keys with the animation tools instead.")
			return
		end
		local function keyValue(value: any)
			self.Engine:PushUndo("Inspector Key")
			self.Engine:AddKeyframe(track.Id, active.Channel, self.Engine.Frame, value)
			self.Engine:EvaluateAtFrame(self.Engine.Frame)
			self.Engine:Notify("Keyed " .. active.Channel, "ok")
		end
		if typeName == "CFrame" then
			local x, y, z = current.Position.X, current.Position.Y, current.Position.Z
			local rx, ry, rz = current:ToEulerAnglesXYZ()
			local fields = {}
			for _, def in ipairs({
				{ "X", x, 1 }, { "Y", y, 2 }, { "Z", z, 3 },
				{ "RX", math.deg(rx), 4 }, { "RY", math.deg(ry), 5 }, { "RZ", math.deg(rz), 6 },
			}) do
				local _, box = UIBuilder.NumberField(valueContent, def[1], def[2], nil)
				box.LayoutOrder = def[3]
				fields[def[1]] = box
			end
			local keyButton = UIBuilder.Button(valueContent, "Key CFrame", {
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundColor3 = T.AccentDim,
			})
			keyButton.MouseButton1Click:Connect(function()
				local px = tonumber(fields.X.Text) or 0
				local py = tonumber(fields.Y.Text) or 0
				local pz = tonumber(fields.Z.Text) or 0
				local ax = math.rad(tonumber(fields.RX.Text) or 0)
				local ay = math.rad(tonumber(fields.RY.Text) or 0)
				local az = math.rad(tonumber(fields.RZ.Text) or 0)
				keyValue(CFrame.new(px, py, pz) * CFrame.Angles(ax, ay, az))
			end)
		elseif typeName == "number" then
			local numericValue = current
			local minimum, maximum = TimelineMath.NumericRange(active.Channel, current)
			local _, numberBox = UIBuilder.NumberField(valueContent, "Value", current, function(value)
				numericValue = value
			end)
			UIBuilder.Slider(valueContent, active.Channel, minimum, maximum, math.clamp(current, minimum, maximum), function(value)
				numericValue = value
				numberBox.Text = string.format("%.4g", value)
			end)
			hint(valueContent, ("Slider %.4g–%.4g; enter values outside this range directly."):format(minimum, maximum))
			local keyButton = UIBuilder.Button(valueContent, "Key value", {
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundColor3 = T.AccentDim,
			})
			keyButton.MouseButton1Click:Connect(function()
				keyValue(numericValue)
			end)
		elseif typeName == "Color3" then
			local r, g, b = current.R * 255, current.G * 255, current.B * 255
			local boxes = {}
			for index, def in ipairs({ { "R", r }, { "G", g }, { "B", b } }) do
				local _, box = UIBuilder.NumberField(valueContent, def[1], def[2], nil)
				box.LayoutOrder = index
				boxes[def[1]] = box
			end
			local keyButton = UIBuilder.Button(valueContent, "Key color", {
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundColor3 = T.AccentDim,
			})
			keyButton.MouseButton1Click:Connect(function()
				keyValue(Color3.fromRGB(tonumber(boxes.R.Text) or 255, tonumber(boxes.G.Text) or 255, tonumber(boxes.B.Text) or 255))
			end)
		elseif typeName == "boolean" then
			UIBuilder.Toggle(valueContent, "Value", current, function(value)
				keyValue(value)
			end)
		elseif typeName == "string" then
			local box = UIBuilder.TextBox(valueContent, "Value", {
				Size = UDim2.new(1, 0, 0, 26),
				Text = tostring(current),
			})
			local keyButton = UIBuilder.Button(valueContent, "Key text", {
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundColor3 = T.AccentDim,
			})
			keyButton.MouseButton1Click:Connect(function()
				keyValue(box.Text)
			end)
		else
			hint(valueContent, "Current value: " .. tostring(current))
			local keyButton = UIBuilder.Button(valueContent, "Key current value", {
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundColor3 = T.AccentDim,
			})
			keyButton.MouseButton1Click:Connect(function()
				keyValue(current)
			end)
		end
		local clearButton = UIBuilder.Button(valueContent, "Clear channel", {
			Size = UDim2.new(1, 0, 0, 26),
			BackgroundColor3 = T.DangerDim,
			TextColor3 = T.Danger,
		})
		clearButton.MouseButton1Click:Connect(function()
			self.Engine:ClearChannel(track.Id, active.Channel)
		end)
	end

	local actionsSection, actionsContent = UIBuilder.Section(self._content, "ACTIONS")
	local keyChannel = UIBuilder.Button(actionsContent, "Key active channel", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = T.AccentDim,
	})
	keyChannel.MouseButton1Click:Connect(function()
		local currentActive = self.Engine:GetActiveChannel()
		if currentActive then
			self.Engine:KeyChannel(currentActive.TrackId, currentActive.Channel)
		end
	end)
	local keyTrack = UIBuilder.Button(actionsContent, "Key whole track", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	keyTrack.MouseButton1Click:Connect(function()
		self.Engine:KeyTrack(track.Id)
	end)
	local keyPose = UIBuilder.Button(actionsContent, "Key all rigs (pose)", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	keyPose.MouseButton1Click:Connect(function()
		self.Engine:KeyAllJoints()
	end)
	local deleteKeys = UIBuilder.Button(actionsContent, ("Delete selected keys (%d)"):format(self.Engine:GetKeySelectionCount()), {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = T.DangerDim,
		TextColor3 = T.Danger,
	})
	deleteKeys.MouseButton1Click:Connect(function()
		self.Engine:DeleteSelectedKeys()
	end)
end

-- A small interactive cubic-bezier canvas. The two round handles can be
-- dragged; the curve is redrawn with 32 segments and committed on mouse-up so
-- a drag is one undo step instead of one step per mouse-move.
function ToolsDrawer:BuildBezierCanvas(parent: Instance, initial: { number }, onChange: (any) -> ())
	local holder = UIBuilder.Frame(parent, {
		BackgroundColor3 = T.PanelDark,
		Size = UDim2.new(1, 0, 0, 164),
		ClipsDescendants = true,
	})
	UIBuilder.Corner(holder, 6)
	UIBuilder.Stroke(holder, T.Border, 1)
	local canvas = UIBuilder.Frame(holder, {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 8, 0, 8),
		Size = UDim2.new(1, -16, 1, -16),
		ClipsDescendants = true,
	})
	for i = 0, 4 do
		UIBuilder.Frame(canvas, {
			BackgroundColor3 = T.Grid,
			Size = UDim2.new(0, 1, 1, 0),
			Position = UDim2.new(i / 4, 0, 0, 0),
			ZIndex = 1,
		})
		UIBuilder.Frame(canvas, {
			BackgroundColor3 = T.Grid,
			Size = UDim2.new(1, 0, 0, 1),
			Position = UDim2.new(0, 0, i / 4, 0),
			ZIndex = 1,
		})
	end
	local guide = UIBuilder.Frame(canvas, {
		BackgroundColor3 = T.Border,
		Size = UDim2.new(0, 1, 0, 1),
		AnchorPoint = Vector2.new(0, 0.5),
		ZIndex = 1,
	})
	local line1 = UIBuilder.Frame(canvas, {
		BackgroundColor3 = T.TextFaint,
		Size = UDim2.new(0, 1, 0, 1),
		AnchorPoint = Vector2.new(0, 0.5),
		ZIndex = 2,
	})
	local line2 = UIBuilder.Frame(canvas, {
		BackgroundColor3 = T.TextFaint,
		Size = UDim2.new(0, 1, 0, 1),
		AnchorPoint = Vector2.new(0, 0.5),
		ZIndex = 2,
	})
	local segments = {}
	for i = 1, 32 do
		segments[i] = UIBuilder.Frame(canvas, {
			BackgroundColor3 = T.Accent,
			Size = UDim2.new(0, 1, 0, 2),
			AnchorPoint = Vector2.new(0, 0.5),
			ZIndex = 3,
		})
	end
	local handle1 = UIBuilder.Frame(canvas, {
		BackgroundColor3 = T.Accent,
		Size = UDim2.new(0, 12, 0, 12),
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 5,
	})
	local handle2 = UIBuilder.Frame(canvas, {
		BackgroundColor3 = T.Accent,
		Size = UDim2.new(0, 12, 0, 12),
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 5,
	})
	UIBuilder.Corner(handle1, 6)
	UIBuilder.Corner(handle2, 6)
	local overlay = Instance.new("TextButton")
	overlay.BackgroundTransparency = 1
	overlay.Text = ""
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.ZIndex = 10
	overlay.Parent = canvas
	local bez = { initial[1] or 0.42, initial[2] or 0, initial[3] or 0.58, initial[4] or 1 }

	local function place(segment: Frame, x1: number, y1: number, x2: number, y2: number)
		local dx, dy = x2 - x1, y2 - y1
		segment.Position = UDim2.new(0, (x1 + x2) * 0.5, 0, (y1 + y2) * 0.5)
		segment.Size = UDim2.new(0, math.max(1, math.sqrt(dx * dx + dy * dy)), 0, 2)
		segment.Rotation = math.deg(math.atan2(dy, dx))
	end
	local function cubic(a: number, b: number, c: number, d: number, t: number): number
		local u = 1 - t
		return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t * d
	end
	local function draw()
		local w, h = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
		if w < 2 or h < 2 then
			return
		end
		local p1x, p1y = bez[1] * w, (1 - bez[2]) * h
		local p2x, p2y = bez[3] * w, (1 - bez[4]) * h
		handle1.Position = UDim2.new(0, p1x, 0, p1y)
		handle2.Position = UDim2.new(0, p2x, 0, p2y)
		place(guide, 0, h, w, 0)
		place(line1, 0, h, p1x, p1y)
		place(line2, w, 0, p2x, p2y)
		for i = 1, 32 do
			local t0, t1 = (i - 1) / 32, i / 32
			local x0 = cubic(0, bez[1], bez[3], 1, t0) * w
			local y0 = (1 - cubic(0, bez[2], bez[4], 1, t0)) * h
			local x1 = cubic(0, bez[1], bez[3], 1, t1) * w
			local y1 = (1 - cubic(0, bez[2], bez[4], 1, t1)) * h
			place(segments[i], x0, y0, x1, y1)
		end
	end

	local dragging = nil
	local function updateFromMouse(x: number, y: number)
		local w, h = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
		local px = math.clamp(x / math.max(1, w), 0, 1)
		local py = math.clamp(1 - y / math.max(1, h), -0.5, 1.5)
		if dragging == 1 then
			bez[1], bez[2] = px, py
		elseif dragging == 2 then
			bez[3], bez[4] = px, py
		end
		draw()
	end
	overlay.MouseButton1Down:Connect(function(x, y)
		local w, h = canvas.AbsoluteSize.X, canvas.AbsoluteSize.Y
		local px, py = x / math.max(1, w), 1 - y / math.max(1, h)
		local d1 = (px - bez[1]) ^ 2 + (py - bez[2]) ^ 2
		local d2 = (px - bez[3]) ^ 2 + (py - bez[4]) ^ 2
		dragging = d1 <= d2 and 1 or 2
		updateFromMouse(x, y)
	end)
	overlay.MouseMoved:Connect(function(x, y)
		if dragging then
			updateFromMouse(x, y)
		end
	end)
	overlay.MouseButton1Up:Connect(function()
		if dragging then
			dragging = nil
			onChange({ bez[1], bez[2], bez[3], bez[4] })
		end
	end)
	canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(draw)
	draw()
	return holder
end

function ToolsDrawer:BuildKeyInspector(track: any, active: any)
	local selected = self.Engine:SelectedKeys()
	local section, content = UIBuilder.Section(self._content, "KEYFRAMES")
	if #selected == 0 then
		hint(content, "Click key diamonds in the dope sheet. Shift-click adds to the selection; drag a diamond to retime it.")
		return
	end
	local first = selected[1]
	local mixed = false
	for _, entry in ipairs(selected) do
		if entry.Key.Easing ~= first.Key.Easing then
			mixed = true
			break
		end
	end
	UIBuilder.Label(content, ("%d selected • %s / %s%s"):format(
		#selected,
		first.Track.Name,
		first.Channel,
		mixed and " • mixed easing" or ""
	), {
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 10,
		TextColor3 = T.TextDim,
	})
	local nudgeRow = UIBuilder.Frame(content, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 26),
	})
	local function nudgeButton(text: string, x: number, width: number, callback: () -> ())
		local button = UIBuilder.Button(nudgeRow, text, {
			Size = UDim2.new(0, width, 0, 26),
			Position = UDim2.new(0, x, 0, 0),
			TextSize = 10,
		})
		button.MouseButton1Click:Connect(callback)
	end
	nudgeButton("-1 frame", 0, 76, function()
		self.Engine:NudgeSelectedKeys(-1)
		self:Refresh()
	end)
	nudgeButton("Go to", 80, 64, function()
		self.Engine:SetFrame(first.Key.Frame)
	end)
	nudgeButton("+1 frame", 148, 76, function()
		self.Engine:NudgeSelectedKeys(1)
		self:Refresh()
	end)
	UIBuilder.Label(content, "EASING", {
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 10,
		TextColor3 = T.TextFaint,
	})
	local styles = {
		"Auto", "Linear", "Sine", "Cubic", "Quart", "Quint", "Exponential",
		"Circular", "Back", "Elastic", "Bounce", "Constant", "Bezier",
	}
	UIBuilder.Dropdown(content, styles, first.Key.Easing or "Auto", function(style)
		self.Engine:SetKeyEasing(selected, style, first.Key.Direction or "InOut")
		self:Refresh()
	end)
	UIBuilder.Dropdown(content, { "In", "Out", "InOut", "OutIn" }, first.Key.Direction or "InOut", function(direction)
		self.Engine:SetKeyEasing(selected, first.Key.Easing or "Auto", direction)
		self:Refresh()
	end)
	local weight = 50
	UIBuilder.Slider(content, "Breakdown weight (%)", 0, 100, 50, function(value)
		weight = value
	end)
	local breakdown = UIBuilder.Button(content, "Break down active channel on this track", {
		Size = UDim2.new(1, 0, 0, 26),
	})
	breakdown.MouseButton1Click:Connect(function()
		self.Engine:Breakdown(weight / 100, active.Channel, active.TrackId)
		self:Refresh()
	end)
	local bez = Interpolation.BezierFromKey(first.Key)
	UIBuilder.Label(content, ("BEZIER  %.2f, %.2f, %.2f, %.2f — drag the handles"):format(bez[1], bez[2], bez[3], bez[4]), {
		Size = UDim2.new(1, 0, 0, 16),
		TextSize = 10,
		TextColor3 = T.TextFaint,
	})
	UIBuilder.Dropdown(content, {
		{ Label = "Smooth in-out", Value = { 0.42, 0, 0.58, 1 } },
		{ Label = "Ease in", Value = { 0.42, 0, 1, 1 } },
		{ Label = "Ease out", Value = { 0, 0, 0.58, 1 } },
		{ Label = "Snap", Value = { 0.8, 0, 0.2, 1 } },
		{ Label = "Overshoot", Value = { 0.34, 1.56, 0.64, 1 } },
	}, "Bezier preset", function(preset)
		self.Engine:SetKeyBezier(selected, preset.Value)
		self:Refresh()
	end)
	self:BuildBezierCanvas(content, bez, function(newBez)
		self.Engine:SetKeyBezier(selected, newBez)
		self:Refresh()
	end)
	hint(content, "Bezier handles are clamped on X so the timing curve stays a function of time; Y may overshoot.")
end

function ToolsDrawer:BuildTimeRange()
	local section, content = UIBuilder.Section(self._content, "TIME RANGE")
	hint(content, "Ripple edits move every later key, marker and subtitle. The loop range follows automatically.")
	local _, framesBox = UIBuilder.NumberField(content, "Frames", 10, nil)
	local actionRow = UIBuilder.Frame(content, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 28),
	})
	local insert = UIBuilder.Button(actionRow, "Insert at playhead", {
		Size = UDim2.new(0.48, 0, 1, 0),
		Position = UDim2.new(0, 0, 0, 0),
		BackgroundColor3 = T.AccentDim,
		TextSize = 10,
	})
	local remove = UIBuilder.Button(actionRow, "Remove at playhead", {
		Size = UDim2.new(0.48, 0, 1, 0),
		Position = UDim2.new(0.52, 0, 0, 0),
		BackgroundColor3 = T.DangerDim,
		TextColor3 = T.Danger,
		TextSize = 10,
	})
	insert.MouseButton1Click:Connect(function()
		self.Engine:InsertTime(tonumber(framesBox.Text) or 10, self.Engine.Frame)
		self:Refresh()
	end)
	remove.MouseButton1Click:Connect(function()
		self.Engine:RemoveTime(tonumber(framesBox.Text) or 10, self.Engine.Frame)
		self:Refresh()
	end)
	local loopRow = UIBuilder.Frame(content, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 26),
	})
	local loopIn = UIBuilder.Button(loopRow, "Loop in here", {
		Size = UDim2.new(0.48, 0, 1, 0),
		Position = UDim2.new(0, 0, 0, 0),
		TextSize = 10,
	})
	local loopOut = UIBuilder.Button(loopRow, "Loop out here", {
		Size = UDim2.new(0.48, 0, 1, 0),
		Position = UDim2.new(0.52, 0, 0, 0),
		TextSize = 10,
	})
	loopIn.MouseButton1Click:Connect(function()
		self.Engine:SetLoopIn(self.Engine.Frame)
	end)
	loopOut.MouseButton1Click:Connect(function()
		self.Engine:SetLoopOut(self.Engine.Frame)
	end)
end

-- =====================================================================
-- Rig Map
-- =====================================================================
function ToolsDrawer:BuildRig()
	local track = self.Engine:GetSelectedTrack()
	if not track or track.Kind ~= "Rig" or not track.Target then
		hint(self._content, "Select a rig track first. Use the + Track button and pick a rig model with Motor6D joints.")
		return
	end
	local rig = self.Engine:EnsureRig(track.Target)
	if not rig then
		hint(self._content, "No joints or bones were found on that model.")
		return
	end
	local infoSection, infoContent = UIBuilder.Section(self._content, "RIG")
	UIBuilder.StatRow(infoContent, "Rig type", rig.RigType)
	UIBuilder.StatRow(infoContent, "Joints", tostring(Util.CountKeys(rig.Joints)))
	UIBuilder.StatRow(infoContent, "Bones", tostring(Util.CountKeys(rig.Bones)))
	UIBuilder.StatRow(infoContent, "Face controls", rig.FaceControls and "Yes" or "No")
	local listSection, listContent = UIBuilder.Section(self._content, "JOINTS")
	local list = UIBuilder.ScrollingFrame(listContent, {
		BackgroundColor3 = T.PanelDark,
		Size = UDim2.new(1, 0, 0, 240),
		ScrollBarThickness = 4,
	})
	UIBuilder.Padding(list, 4)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 1)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	local active = self.Engine:GetActiveChannel()
	local index = 0
	for _, name in ipairs(rig.Order) do
		index += 1
		local selected = active and active.Channel == name
		local row = UIBuilder.Button(list, name, {
			Size = UDim2.new(1, -4, 0, 22),
			LayoutOrder = index,
			BackgroundColor3 = selected and T.CardActive or T.Card,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 11,
		})
		row.MouseButton1Click:Connect(function()
			self.Engine:SetActiveChannel(track.Id, name)
		end)
	end
	for name in pairs(rig.Bones) do
		index += 1
		local row = UIBuilder.Button(list, name .. "  (bone)", {
			Size = UDim2.new(1, -4, 0, 22),
			LayoutOrder = index,
			BackgroundColor3 = T.Card,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 11,
			TextColor3 = T.Purple,
		})
		row.MouseButton1Click:Connect(function()
			self.Engine:SetActiveChannel(track.Id, name)
		end)
	end

	local ikSection, ikContent = UIBuilder.Section(self._content, "IK / FABRIK")
	local selectedPart = nil
	for _, instance in ipairs(Selection:Get()) do
		if instance:IsA("BasePart") then
			selectedPart = instance
			break
		end
	end
	UIBuilder.Label(ikContent, selectedPart and ("Target: " .. selectedPart.Name) or "Select a target part in the Explorer to use IK.", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextSize = 10,
		TextColor3 = selectedPart and T.TextDim or T.TextFaint,
	})
	local activeName = active and active.Channel or (rig.Order[1] or "")
	local jointDropdown = UIBuilder.Dropdown(ikContent, rig.Order, activeName, function() end)
	local solve = UIBuilder.Button(ikContent, "Solve 2-bone IK to target", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = T.AccentDim,
	})
	solve.MouseButton1Click:Connect(function()
		if not selectedPart then
			self.Engine:Notify("Select a target part first", "warn")
			return
		end
		local jointName = jointDropdown.Text
		self.Deps.Gizmos:SolveIK(track.Id, jointName, selectedPart.Position)
	end)
	local fabrik = UIBuilder.Button(ikContent, "Solve FABRIK chain", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	fabrik.MouseButton1Click:Connect(function()
		if not selectedPart then
			self.Engine:Notify("Select a target part first", "warn")
			return
		end
		local chain = {}
		for _, name in ipairs(rig.Order) do
			table.insert(chain, name)
			if #chain >= 3 then
				break
			end
		end
		self.Deps.Gizmos:SolveChainIK(track.Id, chain, selectedPart.Position)
	end)

	local actionSection, actionContent = UIBuilder.Section(self._content, "POSE")
	local mirror = UIBuilder.Button(actionContent, "Mirror pose", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	mirror.MouseButton1Click:Connect(function()
		self.Engine:MirrorPose()
	end)
	local reset = UIBuilder.Button(actionContent, "Reset rig pose", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = T.DangerDim,
		TextColor3 = T.Danger,
	})
	reset.MouseButton1Click:Connect(function()
		self.Engine:PushUndo("Reset Pose")
		local ok, err = pcall(function()
			self.Deps.RigController.ResetPose(rig)
		end)
		self.Engine:Notify(ok and "Rig pose reset" or ("Reset failed: " .. tostring(err)), ok and "ok" or "error")
	end)
end

-- =====================================================================
-- Poses
-- =====================================================================
function ToolsDrawer:BuildPoses()
	local track = self.Engine:GetSelectedTrack()
	local rig = track and track.Kind == "Rig" and self.Engine:EnsureRig(track.Target) or nil
	if not rig then
		hint(self._content, "Select a rig track to use the pose library.")
		return
	end
	local section, content = UIBuilder.Section(self._content, "STARTER POSES")
	local blend = 1
	local mirror = false
	UIBuilder.Slider(content, "Blend", 0, 1, 1, function(value)
		blend = value
	end)
	UIBuilder.Toggle(content, "Mirror pose", false, function(value)
		mirror = value
	end)
	for _, pose in ipairs(self.Deps.PoseLibrary.GetStarterPoses(rig.RigType)) do
		local button = UIBuilder.Button(content, pose.Name, {
			Size = UDim2.new(1, 0, 0, 26),
		})
		button.MouseButton1Click:Connect(function()
			self.Engine:PushUndo("Apply Pose")
			self.Deps.PoseLibrary.ApplyPose(rig, pose.Pose, { Blend = blend, Mirror = mirror })
			self.Engine:Notify("Applied " .. pose.Name, "ok")
		end)
	end
	local customSection, customContent = UIBuilder.Section(self._content, "CUSTOM POSES")
	local save = UIBuilder.Button(customContent, "Save current pose…", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = T.AccentDim,
	})
	save.MouseButton1Click:Connect(function()
		self.Deps.Dialogs:Prompt("Save Pose", "Pose name", "My Pose", function(name)
			if name and name ~= "" then
				self.Deps.PoseLibrary.SaveCustomPose(name, rig)
				self:Refresh()
			end
		end)
	end)
	for _, pose in ipairs(self.Deps.PoseLibrary.ListPoses(rig.RigType)) do
		local row = UIBuilder.Frame(customContent, {
			BackgroundColor3 = T.PanelDark,
			Size = UDim2.new(1, 0, 0, 28),
		})
		UIBuilder.Corner(row, 5)
		local apply = UIBuilder.Button(row, pose.Name, {
			Size = UDim2.new(1, -30, 1, 0),
			BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		UIBuilder.Padding(apply, 0, 7, 7, 0, 0)
		apply.MouseButton1Click:Connect(function()
			local loaded = self.Deps.PoseLibrary.LoadPose(pose.Name)
			if loaded then
				self.Engine:PushUndo("Apply Custom Pose")
				self.Deps.PoseLibrary.ApplyPose(rig, loaded, { Blend = blend, Mirror = mirror })
				self.Engine:Notify("Applied " .. pose.Name, "ok")
			end
		end)
		local delete = UIBuilder.IconButton(row, "×", {
			Size = UDim2.new(0, 26, 1, 0),
			Position = UDim2.new(1, -26, 0, 0),
			BackgroundTransparency = 1,
			TextColor3 = T.Danger,
		})
		delete.MouseButton1Click:Connect(function()
			self.Deps.PoseLibrary.DeletePose(pose.Name)
			self:Refresh()
		end)
	end
end

-- =====================================================================
-- Easy Weld
-- =====================================================================
function ToolsDrawer:BuildWeld()
	local section, content = UIBuilder.Section(self._content, "EASY WELD")
	local selected = Selection:Get()
	UIBuilder.Label(content, ("%d object(s) selected"):format(#selected), {
		Size = UDim2.new(1, 0, 0, 18),
		TextSize = 10,
		TextColor3 = T.TextDim,
	})
	local function selectedParts(): { BasePart }
		local parts = {}
		for _, instance in ipairs(selected) do
			if instance:IsA("BasePart") then
				table.insert(parts, instance)
			elseif instance:IsA("Model") then
				local part = instance:FindFirstChildWhichIsA("BasePart", true)
				if part then
					table.insert(parts, part)
				end
			end
		end
		return parts
	end
	local clean = UIBuilder.Button(content, "Clean selected model", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = T.AccentDim,
	})
	clean.MouseButton1Click:Connect(function()
		local target = selected[1]
		self.Deps.EasyWeld.Clean(target)
	end)
	local weld = UIBuilder.Button(content, "Weld two selected parts", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	weld.MouseButton1Click:Connect(function()
		local parts = selectedParts()
		if #parts < 2 then
			self.Engine:Notify("Select two parts first", "warn")
			return
		end
		self.Deps.EasyWeld.Weld(parts[1], parts[2])
	end)
	local join = UIBuilder.Button(content, "Join (snap) two parts", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	join.MouseButton1Click:Connect(function()
		local parts = selectedParts()
		if #parts < 2 then
			self.Engine:Notify("Select two parts first", "warn")
			return
		end
		self.Deps.EasyWeld.Join(parts[1], parts[2])
	end)
	local joinInPlace = UIBuilder.Button(content, "Join in place (keep offset)", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	joinInPlace.MouseButton1Click:Connect(function()
		local parts = selectedParts()
		if #parts < 2 then
			self.Engine:Notify("Select two parts first", "warn")
			return
		end
		self.Deps.EasyWeld.JoinInPlace(parts[1], parts[2])
	end)
	local attachSection, attachContent = UIBuilder.Section(self._content, "ATTACH PROP")
	local limb = "RightHand"
	UIBuilder.Dropdown(attachContent, { "RightHand", "LeftHand", "RightArm", "LeftArm", "Head", "Torso", "Root", "RightFoot", "LeftFoot" }, "RightHand", function(value)
		limb = value
	end)
	local attach = UIBuilder.Button(attachContent, "Attach prop to selected rig", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = T.AccentDim,
	})
	attach.MouseButton1Click:Connect(function()
		local prop = nil
		local character = nil
		for _, instance in ipairs(selected) do
			if instance:IsA("Model") and instance:FindFirstChildOfClass("Humanoid") then
				character = instance
			elseif instance:IsA("BasePart") then
				prop = instance
			end
		end
		if not prop or not character then
			self.Engine:Notify("Select a prop and a rig", "warn")
			return
		end
		self.Deps.EasyWeld.AttachProp(prop, character, limb)
	end)
end

-- =====================================================================
-- Characters
-- =====================================================================
function ToolsDrawer:BuildCharacters()
	local section, content = UIBuilder.Section(self._content, "SPAWN BLOCK RIG")
	local r6 = UIBuilder.Button(content, "Spawn R6 rig", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundColor3 = T.AccentDim,
	})
	r6.MouseButton1Click:Connect(function()
		self.Deps.CharacterInserter.SpawnRig("R6")
	end)
	local r15 = UIBuilder.Button(content, "Spawn R15 rig", {
		Size = UDim2.new(1, 0, 0, 30),
	})
	r15.MouseButton1Click:Connect(function()
		self.Deps.CharacterInserter.SpawnRig("R15")
	end)
	local avatarSection, avatarContent = UIBuilder.Section(self._content, "IMPORT AVATAR")
	local username = UIBuilder.TextBox(avatarContent, "Username or user ID", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	local avatarR15 = UIBuilder.Button(avatarContent, "Import as R15", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = T.AccentDim,
	})
	avatarR15.MouseButton1Click:Connect(function()
		self.Deps.CharacterInserter.SpawnAvatar(username.Text, "R15")
	end)
	local avatarR6 = UIBuilder.Button(avatarContent, "Import as R6", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	avatarR6.MouseButton1Click:Connect(function()
		self.Deps.CharacterInserter.SpawnAvatar(username.Text, "R6")
	end)
	local noteSection, noteContent = UIBuilder.Section(self._content, "TIPS")
	hint(noteContent, "Spawned rigs are ready to animate. Add a Rig track, then select joints in the Rig Map or click them with the Select tool. Avatar imports use Roblox's HumanoidDescription API.")
end

-- =====================================================================
-- Export
-- =====================================================================
local function projectKeyCount(project: any): number
	local count = 0
	for _, track in ipairs(project.Tracks or {}) do
		for _, channel in pairs(track.Channels or {}) do
			count += #(channel.Keys or {})
		end
	end
	return count
end

function ToolsDrawer:BuildExport()
	local section, content = UIBuilder.Section(self._content, "PREFLIGHT")
	local issues = self.Deps.Exporter:Preflight()
	if #issues == 0 then
		UIBuilder.Label(content, "✓ Ready to export", {
			Size = UDim2.new(1, 0, 0, 20),
			TextColor3 = T.OK,
			TextSize = 12,
			Font = T.FontBold,
		})
	else
		for _, issue in ipairs(issues) do
			UIBuilder.Label(content, "• " .. issue, {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				TextWrapped = true,
				TextSize = 10,
				TextColor3 = T.Warn,
			})
		end
	end
	local animSection, animContent = UIBuilder.Section(self._content, "ANIMATIONS")
	local seq = UIBuilder.Button(animContent, "Export selected rig → KeyframeSequence", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundColor3 = T.AccentDim,
	})
	seq.MouseButton1Click:Connect(function()
		local track = self.Engine:GetSelectedTrack()
		if track then
			self.Deps.Exporter:ExportKeyframeSequence(track.Id)
		end
	end)
	local curve = UIBuilder.Button(animContent, "Export selected part → CurveAnimation", {
		Size = UDim2.new(1, 0, 0, 30),
	})
	curve.MouseButton1Click:Connect(function()
		local track = self.Engine:GetSelectedTrack()
		if track then
			self.Deps.Exporter:ExportCurveAnimation(track.Id)
		end
	end)
	local all = UIBuilder.Button(animContent, "Export all animations", {
		Size = UDim2.new(1, 0, 0, 30),
	})
	all.MouseButton1Click:Connect(function()
		self.Deps.Exporter:ExportAllAnimations()
	end)

	local cutsceneSection, cutsceneContent = UIBuilder.Section(self._content, "CUTSCENE PACKAGE")
	local cutsceneName = UIBuilder.TextBox(cutsceneContent, "Cutscene name", {
		Size = UDim2.new(1, 0, 0, 28),
		Text = self.Engine.Project and self.Engine.Project.Name or "Cutscene",
	})
	local cutscene = UIBuilder.Button(cutsceneContent, "Export to ReplicatedStorage", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundColor3 = T.OK,
		TextColor3 = T.Base,
		Font = T.FontBold,
	})
	cutscene.MouseButton1Click:Connect(function()
		self.Deps.Exporter:ExportCutscene(cutsceneName.Text)
	end)
	local copy = UIBuilder.Button(cutsceneContent, "Copy project JSON", {
		Size = UDim2.new(1, 0, 0, 28),
	})
	copy.MouseButton1Click:Connect(function()
		self.Deps.Exporter:ExportToClipboard()
	end)
	local stats = self.Deps.Exporter:GetExportStats()
	local statsSection, statsContent = UIBuilder.Section(self._content, "LIBRARY")
	UIBuilder.StatRow(statsContent, "Exported animations", tostring(stats.Animations))
	UIBuilder.StatRow(statsContent, "Cutscene packages", tostring(stats.Cutscenes))
	UIBuilder.StatRow(statsContent, "Project keys", tostring(self.Engine.Project and self.Engine.Project.Tracks and projectKeyCount(self.Engine.Project) or 0))
end

-- =====================================================================
-- Quick settings
-- =====================================================================
function ToolsDrawer:BuildSettings()
	local section, content = UIBuilder.Section(self._content, "QUICK SETTINGS")
	UIBuilder.Toggle(content, "Auto-key", self.Engine:GetSetting("AutoKey") == true, function(value)
		self.Engine:SetSetting("AutoKey", value)
	end)
	UIBuilder.Toggle(content, "Snap keys", self.Engine:GetSetting("SnapKeys") ~= false, function(value)
		self.Engine:SetSetting("SnapKeys", value)
	end)
	UIBuilder.Toggle(content, "Camera preview", self.Engine:GetSetting("CameraPreview") ~= false, function(value)
		self.Engine:SetSetting("CameraPreview", value)
		if self.Deps.RefreshView then
			self.Deps.RefreshView()
		end
	end)
	UIBuilder.Toggle(content, "Cinema preview", self.Engine:GetSetting("CinemaPreview") ~= false, function(value)
		self.Engine:SetSetting("CinemaPreview", value)
		if self.Deps.RefreshView then
			self.Deps.RefreshView()
		end
	end)
	UIBuilder.Slider(content, "UI scale", 0.75, 1.4, self.Engine:GetSetting("UIScale"), function(value)
		self.Engine:SetSetting("UIScale", value)
		if self.Deps.SetUIScale then
			self.Deps.SetUIScale(value)
		end
	end)
	local open = UIBuilder.Button(content, "Open full settings…", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundColor3 = T.AccentDim,
	})
	open.MouseButton1Click:Connect(function()
		self.Deps.Dialogs:OpenSettings()
	end)
	local projectSection, projectContent = UIBuilder.Section(self._content, "PROJECT INFO")
	if self.Engine.Project then
		UIBuilder.StatRow(projectContent, "Name", self.Engine.Project.Name)
		UIBuilder.StatRow(projectContent, "FPS", tostring(self.Engine.Project.FPS))
		UIBuilder.StatRow(projectContent, "Frames", tostring(self.Engine.Project.TotalFrames))
		UIBuilder.StatRow(projectContent, "Tracks", tostring(#self.Engine.Project.Tracks))
		UIBuilder.StatRow(projectContent, "Keys", tostring(projectKeyCount(self.Engine.Project)))
	end
end

return ToolsDrawer
