-- Expanimator Studio — UIBuilder
-- Small, dependency-free component kit used by every panel. All controls use
-- GuiObject input events (never UserInputService) so they work inside a plugin
-- DockWidget.

local Constants = require(script.Parent.Parent.Core.Constants)

local T = Constants.Theme
local UIBuilder = {}

function UIBuilder.SetProps(instance: Instance, props: { [string]: any })
	for key, value in pairs(props or {}) do
		if key == "Parent" then
			instance.Parent = value
		else
			pcall(function()
				(instance :: any)[key] = value
			end)
		end
	end
end

function UIBuilder.Create(className: string, props: { [string]: any }?): Instance
	local instance = Instance.new(className)
	UIBuilder.SetProps(instance, props)
	return instance
end

function UIBuilder.Corner(instance: Instance, radius: number?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius or 6)
	corner.Parent = instance
	return corner
end

function UIBuilder.Stroke(instance: Instance, color: Color3?, thickness: number?, transparency: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or T.Border
	stroke.Thickness = thickness or 1
	stroke.Transparency = transparency or 0
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = instance
	return stroke
end

function UIBuilder.Padding(instance: Instance, all: number?, left: number?, right: number?, top: number?, bottom: number?): UIPadding
	local padding = Instance.new("UIPadding")
	local a = all or 0
	padding.PaddingLeft = UDim.new(0, left or a)
	padding.PaddingRight = UDim.new(0, right or a)
	padding.PaddingTop = UDim.new(0, top or a)
	padding.PaddingBottom = UDim.new(0, bottom or a)
	padding.Parent = instance
	return padding
end

function UIBuilder.Gradient(instance: Instance, colorSequence: ColorSequence?, rotation: number?): UIGradient
	local gradient = Instance.new("UIGradient")
	gradient.Color = colorSequence or ColorSequence.new({
		ColorSequenceKeypoint.new(0, T.Card),
		ColorSequenceKeypoint.new(1, T.Panel),
	})
	gradient.Rotation = rotation or 90
	gradient.Parent = instance
	return gradient
end

function UIBuilder.Frame(parent: Instance, props: { [string]: any }?): Frame
	local frame = Instance.new("Frame")
	frame.BackgroundColor3 = T.Panel
	frame.BorderSizePixel = 0
	frame.BackgroundTransparency = 0
	UIBuilder.SetProps(frame, props)
	frame.Parent = parent
	return frame
end

function UIBuilder.Label(parent: Instance, text: string, props: { [string]: any }?): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Font = T.FontMain
	label.TextSize = 12
	label.TextColor3 = T.Text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.Text = text
	label.RichText = false
	UIBuilder.SetProps(label, props)
	label.Parent = parent
	return label
end

function UIBuilder.Hover(button: GuiButton, normal: Color3?, hover: Color3?)
	local base = normal or button.BackgroundColor3
	local hoverColor = hover or T.CardHover
	button.AutoButtonColor = false
	button.MouseEnter:Connect(function()
		-- Capture the live state, not the creation-time color: selected tools and
		-- active tabs can change their background after Hover is connected.
		base = normal or button.BackgroundColor3
		button.BackgroundColor3 = hoverColor
	end)
	button.MouseLeave:Connect(function()
		button.BackgroundColor3 = base
	end)
end

function UIBuilder.Button(parent: Instance, text: string, props: { [string]: any }?): TextButton
	local button = Instance.new("TextButton")
	button.BackgroundColor3 = T.Card
	button.BorderSizePixel = 0
	button.AutoButtonColor = false
	button.Font = T.FontMain
	button.TextSize = 12
	button.TextColor3 = T.Text
	button.Text = text
	button.ClipsDescendants = false
	UIBuilder.SetProps(button, props)
	UIBuilder.Corner(button, props and props.Radius or 6)
	button.Parent = parent
	UIBuilder.Hover(button)
	return button
end

function UIBuilder.IconButton(parent: Instance, glyph: string, props: { [string]: any }?): TextButton
	local button = UIBuilder.Button(parent, glyph, props)
	button.Font = T.FontBold
	button.TextSize = props and props.TextSize or 14
	return button
end

function UIBuilder.TextBox(parent: Instance, placeholder: string, props: { [string]: any }?): TextBox
	local box = Instance.new("TextBox")
	box.BackgroundColor3 = T.PanelDark
	box.BorderSizePixel = 0
	box.Font = T.FontMain
	box.TextSize = 12
	box.TextColor3 = T.Text
	box.PlaceholderText = placeholder
	box.PlaceholderColor3 = T.TextFaint
	box.Text = ""
	box.ClearTextOnFocus = false
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.ClipsDescendants = true
	UIBuilder.SetProps(box, props)
	UIBuilder.Corner(box, 5)
	UIBuilder.Stroke(box, T.Border, 1)
	UIBuilder.Padding(box, 0, 8, 8, 0, 0)
	box.Parent = parent
	return box
end

function UIBuilder.ScrollingFrame(parent: Instance, props: { [string]: any }?): ScrollingFrame
	local frame = Instance.new("ScrollingFrame")
	frame.BackgroundColor3 = T.PanelDark
	frame.BorderSizePixel = 0
	frame.ScrollBarThickness = 6
	frame.ScrollBarImageColor3 = T.BorderLight
	frame.ScrollBarImageTransparency = 0.2
	frame.CanvasSize = UDim2.new(0, 0, 0, 0)
	frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	frame.ScrollingDirection = Enum.ScrollingDirection.Y
	frame.ClipsDescendants = true
	UIBuilder.SetProps(frame, props)
	frame.Parent = parent
	return frame
end

function UIBuilder.Divider(parent: Instance, props: { [string]: any }?): Frame
	local divider = UIBuilder.Frame(parent, {
		BackgroundColor3 = T.Border,
		Size = UDim2.new(1, 0, 0, 1),
		BorderSizePixel = 0,
	})
	UIBuilder.SetProps(divider, props)
	return divider
end

function UIBuilder.Badge(parent: Instance, text: string, color: Color3?, props: { [string]: any }?): TextLabel
	local label = UIBuilder.Label(parent, text, {
		BackgroundColor3 = color or T.AccentSoft,
		BackgroundTransparency = 0,
		TextColor3 = color and Color3.new(1, 1, 1) or T.Accent,
		TextSize = 10,
		Font = T.FontBold,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(0, 0, 0, 18),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	UIBuilder.Corner(label, 4)
	UIBuilder.Padding(label, 0, 5, 5, 0, 0)
	UIBuilder.SetProps(label, props)
	return label
end

function UIBuilder.Tooltip(button: GuiObject, text: string)
	if not text or text == "" then
		return
	end
	local tooltip = UIBuilder.Frame(button, {
		Name = "Tooltip",
		BackgroundColor3 = T.Base,
		BackgroundTransparency = 0.05,
		Size = UDim2.new(0, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		Position = UDim2.new(0, 0, 1, 5),
		ZIndex = 50,
		Visible = false,
	})
	UIBuilder.Corner(tooltip, 5)
	UIBuilder.Stroke(tooltip, T.BorderLight, 1)
	UIBuilder.Padding(tooltip, 0, 7, 7, 4, 4)
	local label = UIBuilder.Label(tooltip, text, {
		TextSize = 11,
		TextColor3 = T.TextDim,
		Size = UDim2.new(0, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
	})
	label.ZIndex = 51
	button.MouseEnter:Connect(function()
		tooltip.Visible = true
	end)
	button.MouseLeave:Connect(function()
		tooltip.Visible = false
	end)
end

function UIBuilder.Toggle(parent: Instance, label: string, initial: boolean, callback: (boolean) -> ()): (Frame, (boolean) -> ())
	local row = UIBuilder.Frame(parent, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 24),
	})
	local text = UIBuilder.Label(row, label, {
		Size = UDim2.new(1, -42, 1, 0),
		TextColor3 = T.TextDim,
	})
	local track = UIBuilder.Frame(row, {
		BackgroundColor3 = initial and T.AccentDim or T.Border,
		Size = UDim2.new(0, 32, 0, 18),
		Position = UDim2.new(1, -32, 0.5, -9),
	})
	UIBuilder.Corner(track, 9)
	local knob = UIBuilder.Frame(track, {
		BackgroundColor3 = initial and T.Accent or T.TextFaint,
		Size = UDim2.new(0, 14, 0, 14),
		Position = UDim2.new(0, initial and 16 or 2, 0.5, -7),
	})
	UIBuilder.Corner(knob, 7)
	local value = initial == true
	local function set(newValue: boolean)
		value = newValue == true
		track.BackgroundColor3 = value and T.AccentDim or T.Border
		knob.BackgroundColor3 = value and T.Accent or T.TextFaint
		knob.Position = UDim2.new(0, value and 16 or 2, 0.5, -7)
		if callback then
			callback(value)
		end
	end
	local button = Instance.new("TextButton")
	button.BackgroundTransparency = 1
	button.Text = ""
	button.Size = UDim2.fromScale(1, 1)
	button.Parent = row
	button.MouseButton1Click:Connect(function()
		set(not value)
	end)
	return row, set
end

function UIBuilder.Slider(parent: Instance, label: string, minimum: number, maximum: number, initial: number, callback: (number) -> ()): (Frame, (number) -> ())
	local row = UIBuilder.Frame(parent, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 34),
	})
	local caption = UIBuilder.Label(row, label, {
		Size = UDim2.new(1, -50, 0, 16),
		TextSize = 11,
		TextColor3 = T.TextDim,
	})
	local readout = UIBuilder.Label(row, tostring(initial), {
		Size = UDim2.new(0, 46, 0, 16),
		Position = UDim2.new(1, -46, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 11,
		TextColor3 = T.Accent,
		Font = T.FontBold,
	})
	local track = UIBuilder.Frame(row, {
		BackgroundColor3 = T.Border,
		Size = UDim2.new(1, 0, 0, 4),
		Position = UDim2.new(0, 0, 0, 24),
	})
	UIBuilder.Corner(track, 2)
	local fill = UIBuilder.Frame(track, {
		BackgroundColor3 = T.Accent,
		Size = UDim2.new((initial - minimum) / math.max(1e-6, maximum - minimum), 0, 1, 0),
	})
	UIBuilder.Corner(fill, 2)
	local value = initial
	local function set(newValue: number, fire: boolean?)
		value = math.clamp(newValue, minimum, maximum)
		fill.Size = UDim2.new((value - minimum) / math.max(1e-6, maximum - minimum), 0, 1, 0)
		readout.Text = string.format("%.2f", value)
		if fire ~= false and callback then
			callback(value)
		end
	end
	local button = Instance.new("TextButton")
	button.BackgroundTransparency = 1
	button.Text = ""
	button.Size = UDim2.fromScale(1, 1)
	button.Parent = row
	local dragging = false
	local function updateFromX(x: number)
		-- Mouse events on the row button report coordinates relative to the row;
		-- the track starts at the row's left edge.
		local relative = math.clamp(x / math.max(1, track.AbsoluteSize.X), 0, 1)
		set(minimum + relative * (maximum - minimum))
	end
	button.MouseButton1Down:Connect(function(x)
		dragging = true
		updateFromX(x)
	end)
	button.MouseMoved:Connect(function(x)
		if dragging then
			updateFromX(x)
		end
	end)
	button.MouseButton1Up:Connect(function()
		dragging = false
	end)
	return row, set
end

function UIBuilder.Dropdown(parent: Instance, options: { any }, selected: any, callback: (any) -> ()): (TextButton, (any) -> ())
	local button = UIBuilder.Button(parent, tostring(selected or (options[1] and (type(options[1]) == "table" and options[1].Label or options[1])) or "Select"), {
		Size = UDim2.new(1, 0, 0, 26),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 12,
	})
	UIBuilder.Padding(button, 0, 9, 24, 0, 0)
	local arrow = UIBuilder.Label(button, "▾", {
		Size = UDim2.new(0, 20, 1, 0),
		Position = UDim2.new(1, -20, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = T.TextDim,
	})
	local value = selected
	local menu: Frame? = nil
	local catcher: TextButton? = nil
	local function closeMenu()
		if menu then
			menu:Destroy()
			menu = nil
		end
		if catcher then
			catcher:Destroy()
			catcher = nil
		end
	end
	local function display(option: any): string
		if type(option) == "table" then
			return tostring(option.Label or option.Name or option.Value)
		end
		return tostring(option)
	end
	local function choose(option: any)
		value = option
		button.Text = display(option)
		closeMenu()
		if callback then
			callback(option)
		end
	end
	button.MouseButton1Click:Connect(function()
		if menu then
			closeMenu()
			return
		end
		local root: Instance = button
		local node: Instance? = button
		while node do
			if node:IsA("LayerCollector") then
				root = node
				break
			end
			root = node
			node = node.Parent
		end
		local rootGui = root :: any
		local width = math.max(button.AbsoluteSize.X, 132)
		local height = math.min(#options * 24 + 6, 220)
		local origin = rootGui.AbsolutePosition
		local rootSize = rootGui.AbsoluteSize
		local x = math.clamp(button.AbsolutePosition.X - origin.X, 0, math.max(0, rootSize.X - width))
		local y = button.AbsolutePosition.Y - origin.Y + button.AbsoluteSize.Y + 4
		if y + height > rootSize.Y then
			y = button.AbsolutePosition.Y - origin.Y - height - 4
		end
		y = math.clamp(y, 0, math.max(0, rootSize.Y - height))
		catcher = Instance.new("TextButton")
		catcher.Name = "DropdownDismissLayer"
		catcher.BackgroundTransparency = 1
		catcher.BorderSizePixel = 0
		catcher.Text = ""
		catcher.Size = UDim2.fromScale(1, 1)
		catcher.ZIndex = 9998
		catcher.Parent = root
		catcher.MouseButton1Click:Connect(closeMenu)
		menu = UIBuilder.Frame(root, {
			Name = "DropdownMenu",
			BackgroundColor3 = T.Card,
			Size = UDim2.new(0, width, 0, height),
			Position = UDim2.new(0, x, 0, y),
			ZIndex = 9999,
			ClipsDescendants = true,
		})
		UIBuilder.Corner(menu, 6)
		UIBuilder.Stroke(menu, T.BorderLight, 1)
		local scroll = UIBuilder.ScrollingFrame(menu, {
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			ScrollBarThickness = 4,
			ZIndex = 10000,
		})
		UIBuilder.Padding(scroll, 3)
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 1)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = scroll
		for index, option in ipairs(options) do
			local item = UIBuilder.Button(scroll, display(option), {
				Size = UDim2.new(1, -4, 0, 22),
				LayoutOrder = index,
				BackgroundTransparency = option == value and 0.75 or 1,
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 10001,
			})
			item.MouseButton1Click:Connect(function()
				choose(option)
			end)
		end
	end)
	return button, function(newValue: any)
		value = newValue
		button.Text = display(newValue)
	end
end

function UIBuilder.NumberField(parent: Instance, label: string, initial: number, callback: (number) -> (), props: { [string]: any }?): (Frame, TextBox)
	local row = UIBuilder.Frame(parent, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 26),
	})
	UIBuilder.Label(row, label, {
		Size = UDim2.new(1, -78, 1, 0),
		TextColor3 = T.TextDim,
		TextSize = 11,
	})
	local box = UIBuilder.TextBox(row, "", {
		Size = UDim2.new(0, 72, 0, 22),
		Position = UDim2.new(1, -72, 0.5, -11),
		Text = tostring(initial),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 11,
	})
	UIBuilder.SetProps(row, props)
	box.FocusLost:Connect(function()
		local number = tonumber(box.Text)
		if number then
			box.Text = tostring(number)
			if callback then
				callback(number)
			end
		else
			box.Text = tostring(initial)
		end
	end)
	return row, box
end

function UIBuilder.Section(parent: Instance, title: string): (Frame, Frame)
	local section = UIBuilder.Frame(parent, {
		BackgroundColor3 = T.Panel,
		BackgroundTransparency = 0,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	})
	UIBuilder.Corner(section, 7)
	UIBuilder.Stroke(section, T.Border, 1)
	UIBuilder.Padding(section, 8)
	local header = UIBuilder.Label(section, title, {
		Size = UDim2.new(1, 0, 0, 18),
		Font = T.FontBold,
		TextSize = 11,
		TextColor3 = T.TextDim,
	})
	local content = UIBuilder.Frame(section, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		Position = UDim2.new(0, 0, 0, 22),
		AutomaticSize = Enum.AutomaticSize.Y,
	})
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = content
	return section, content
end

function UIBuilder.StatRow(parent: Instance, label: string, value: string): Frame
	local row = UIBuilder.Frame(parent, {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 20),
	})
	UIBuilder.Label(row, label, {
		Size = UDim2.new(1, -90, 1, 0),
		TextColor3 = T.TextDim,
		TextSize = 11,
	})
	UIBuilder.Label(row, value, {
		Size = UDim2.new(0, 90, 1, 0),
		Position = UDim2.new(1, -90, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = T.Text,
		TextSize = 11,
		Font = T.FontBold,
	})
	return row
end

return UIBuilder
