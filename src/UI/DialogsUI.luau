-- Expanimator Studio — DialogsUI
-- Project hub, settings, shortcut help, command palette, confirmations and
-- toast notifications. Every dialog is built inside the DockWidget so it
-- follows the Studio theme and cannot escape the plugin window.

local Constants = require(script.Parent.Parent.Core.Constants)
local UIBuilder = require(script.Parent.UIBuilder)

local T = Constants.Theme

local Dialogs = {}
Dialogs.__index = Dialogs

function Dialogs.new(pluginRef: any, ctx: any, engine: any, deps: any?)
	local self = setmetatable({}, Dialogs)
	self.Plugin = pluginRef
	self.Ctx = ctx
	self.Engine = engine
	self.Deps = deps or {}
	self.Root = ctx.Widget
	self._toastHolder = nil
	self._openModal = nil
	self:BuildToastHolder()
	return self
end

function Dialogs:BuildToastHolder()
	local holder = UIBuilder.Frame(self.Root, {
		Name = "ToastHolder",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 72),
		Size = UDim2.new(0, 330, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		ZIndex = 300,
	})
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = holder
	self._toastHolder = holder
end

function Dialogs:Toast(message: string, kind: string?)
	if not self._toastHolder then
		return
	end
	local color = T.Card
	if kind == "ok" then
		color = T.OK
	elseif kind == "warn" then
		color = T.Warn
	elseif kind == "error" then
		color = T.Danger
	end
	local toast = UIBuilder.Frame(self._toastHolder, {
		BackgroundColor3 = T.Card,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		ZIndex = 301,
	})
	UIBuilder.Corner(toast, 7)
	UIBuilder.Stroke(toast, color, 1)
	UIBuilder.Padding(toast, 0, 10, 10, 7, 7)
	local bar = UIBuilder.Frame(toast, {
		BackgroundColor3 = color,
		Size = UDim2.new(0, 3, 1, 0),
		Position = UDim2.new(0, -10, 0, 0),
		ZIndex = 302,
	})
	UIBuilder.Corner(bar, 2)
	local label = UIBuilder.Label(toast, message, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 12,
		TextWrapped = true,
		TextColor3 = T.Text,
		ZIndex = 302,
	})
	UIBuilder.Padding(label, 0, 4, 0, 0, 0)
	task.delay(kind == "error" and 6 or 3.2, function()
		if toast and toast.Parent then
			toast:Destroy()
		end
	end)
end

function Dialogs:CloseModal()
	if self._openModal then
		self._openModal:Destroy()
		self._openModal = nil
	end
end

function Dialogs:IsModalOpen(): boolean
	return self._openModal ~= nil
end

function Dialogs:Modal(title: string, width: number, height: number): any
	self:CloseModal()
	local backdrop = UIBuilder.Frame(self.Root, {
		Name = "ModalBackdrop",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 200,
	})
	local panel = UIBuilder.Frame(backdrop, {
		Name = "ModalPanel",
		BackgroundColor3 = T.Bg,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, width, 0, height),
		ZIndex = 201,
	})
	UIBuilder.Corner(panel, 10)
	UIBuilder.Stroke(panel, T.BorderLight, 1)
	local header = UIBuilder.Frame(panel, {
		BackgroundColor3 = T.Panel,
		Size = UDim2.new(1, 0, 0, 42),
		ZIndex = 202,
	})
	UIBuilder.Corner(header, 10)
	UIBuilder.Frame(header, {
		BackgroundColor3 = T.Panel,
		Size = UDim2.new(1, 0, 0, 14),
		Position = UDim2.new(0, 0, 1, -14),
		ZIndex = 202,
	})
	UIBuilder.Label(header, title, {
		Size = UDim2.new(1, -70, 1, 0),
		Position = UDim2.new(0, 16, 0, 0),
		Font = T.FontBold,
		TextSize = 15,
		TextColor3 = T.Text,
		ZIndex = 203,
	})
	local close = UIBuilder.IconButton(header, "×", {
		Size = UDim2.new(0, 28, 0, 28),
		Position = UDim2.new(1, -36, 0, 7),
		BackgroundTransparency = 1,
		TextColor3 = T.TextDim,
		TextSize = 20,
		ZIndex = 203,
	})
	close.MouseButton1Click:Connect(function()
		self:CloseModal()
	end)
	UIBuilder.Divider(panel, {
		Position = UDim2.new(0, 0, 0, 42),
		ZIndex = 203,
	})
	local content = UIBuilder.Frame(panel, {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 12, 0, 52),
		Size = UDim2.new(1, -24, 1, -64),
		ZIndex = 202,
	})
	self._openModal = backdrop
	return { Backdrop = backdrop, Panel = panel, Content = content, Close = close }
end

function Dialogs:Confirm(title: string, message: string, callback: (boolean) -> ())
	local modal = self:Modal(title, 420, 210)
	UIBuilder.Label(modal.Content, message, {
		Size = UDim2.new(1, 0, 1, -54),
		TextWrapped = true,
		TextSize = 13,
		TextColor3 = T.TextDim,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	local cancel = UIBuilder.Button(modal.Content, "Cancel", {
		Size = UDim2.new(0, 100, 0, 30),
		Position = UDim2.new(1, -220, 1, -30),
	})
	local confirm = UIBuilder.Button(modal.Content, "Confirm", {
		Size = UDim2.new(0, 100, 0, 30),
		Position = UDim2.new(1, -110, 1, -30),
		BackgroundColor3 = T.Danger,
	})
	cancel.MouseButton1Click:Connect(function()
		self:CloseModal()
		callback(false)
	end)
	confirm.MouseButton1Click:Connect(function()
		self:CloseModal()
		callback(true)
	end)
end

function Dialogs:Prompt(title: string, labelText: string, initial: string, callback: (string?) -> ())
	local modal = self:Modal(title, 440, 190)
	UIBuilder.Label(modal.Content, labelText, {
		Size = UDim2.new(1, 0, 0, 20),
		TextColor3 = T.TextDim,
		TextSize = 12,
	})
	local box = UIBuilder.TextBox(modal.Content, "Type here…", {
		Size = UDim2.new(1, 0, 0, 30),
		Position = UDim2.new(0, 0, 0, 28),
		Text = initial or "",
	})
	box:CaptureFocus()
	local cancel = UIBuilder.Button(modal.Content, "Cancel", {
		Size = UDim2.new(0, 100, 0, 30),
		Position = UDim2.new(1, -220, 1, -30),
	})
	local confirm = UIBuilder.Button(modal.Content, "OK", {
		Size = UDim2.new(0, 100, 0, 30),
		Position = UDim2.new(1, -110, 1, -30),
		BackgroundColor3 = T.AccentDim,
	})
	cancel.MouseButton1Click:Connect(function()
		self:CloseModal()
		callback(nil)
	end)
	local function submit()
		local text = box.Text
		self:CloseModal()
		callback(text)
	end
	confirm.MouseButton1Click:Connect(submit)
	box.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			submit()
		end
	end)
end

-- =====================================================================
-- Project Hub
-- =====================================================================
function Dialogs:OpenProjectHub()
	local modal = self:Modal("Project Hub", 780, 560)
	local left = UIBuilder.Frame(modal.Content, {
		BackgroundColor3 = T.PanelDark,
		Size = UDim2.new(0, 430, 1, 0),
	})
	UIBuilder.Corner(left, 8)
	local right = UIBuilder.Frame(modal.Content, {
		BackgroundColor3 = T.Panel,
		Size = UDim2.new(1, -444, 1, 0),
		Position = UDim2.new(0, 444, 0, 0),
	})
	UIBuilder.Corner(right, 8)

	UIBuilder.Label(left, "SAVED PROJECTS", {
		Size = UDim2.new(1, -16, 0, 24),
		Position = UDim2.new(0, 10, 0, 8),
		Font = T.FontBold,
		TextSize = 11,
		TextColor3 = T.TextDim,
	})
	local search = UIBuilder.TextBox(left, "Search projects…", {
		Size = UDim2.new(1, -20, 0, 28),
		Position = UDim2.new(0, 10, 0, 34),
	})
	local list = UIBuilder.ScrollingFrame(left, {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 8, 0, 70),
		Size = UDim2.new(1, -16, 1, -128),
	})
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	local footer = UIBuilder.Frame(left, {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 10, 1, -50),
		Size = UDim2.new(1, -20, 0, 40),
	})
	local legacy = UIBuilder.Button(footer, "Import legacy saves", {
		Size = UDim2.new(0, 150, 0, 30),
	})
	local recover = UIBuilder.Button(footer, "Recover autosave", {
		Size = UDim2.new(0, 140, 0, 30),
		Position = UDim2.new(1, -140, 0, 0),
	})

	local selectedFolder = nil
	local projects = {}
	local function refreshList()
		for _, child in ipairs(list:GetChildren()) do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		projects = self.Engine:ListProjects()
		local filter = string.lower(search.Text)
		local shown = 0
		for _, project in ipairs(projects) do
			local name = tostring(project.Name or "Untitled")
			if filter == "" or string.find(string.lower(name), filter, 1, true) then
				shown += 1
				local row = UIBuilder.Button(list, "", {
					Size = UDim2.new(1, -4, 0, 54),
					BackgroundColor3 = project.FolderName == selectedFolder and T.CardActive or T.Card,
					Text = "",
				})
				UIBuilder.Label(row, name, {
					Size = UDim2.new(1, -90, 0, 22),
					Position = UDim2.new(0, 9, 0, 5),
					Font = T.FontBold,
					TextSize = 13,
					TextColor3 = T.Text,
				})
				local updated = os.date("%Y-%m-%d %H:%M", tonumber(project.UpdatedAt) or 0)
				UIBuilder.Label(row, ("%d keys • %d fps • %d frames • %s"):format(project.Keys or 0, project.FPS or 30, project.Frames or 0, updated), {
					Size = UDim2.new(1, -10, 0, 16),
					Position = UDim2.new(0, 9, 0, 30),
					TextSize = 10,
					TextColor3 = T.TextDim,
				})
				row.MouseButton1Click:Connect(function()
					selectedFolder = project.FolderName
					refreshList()
					self:_ShowProjectDetails(right, project, function()
						local opened = self.Engine:OpenProject(project.FolderName)
						if opened then
							self:CloseModal()
						end
					end, function()
						self:Confirm("Delete project", "Delete '" .. name .. "' permanently?", function(ok)
							if ok then
								self.Engine:DeleteProject(project.FolderName)
								selectedFolder = nil
								refreshList()
							end
						end)
					end, function()
						self.Engine:DuplicateProject(project.FolderName)
						refreshList()
					end)
				end)
			end
		end
		if shown == 0 then
			UIBuilder.Label(list, "No saved projects yet.", {
				Size = UDim2.new(1, 0, 0, 40),
				TextColor3 = T.TextFaint,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		end
	end
	search:GetPropertyChangedSignal("Text"):Connect(refreshList)
	legacy.MouseButton1Click:Connect(function()
		self.Engine:ImportLegacyProjects()
		refreshList()
	end)
	recover.MouseButton1Click:Connect(function()
		if self.Engine:RecoverAutoSave() then
			self:CloseModal()
		end
	end)

	-- New project panel
	UIBuilder.Label(right, "NEW PROJECT", {
		Size = UDim2.new(1, -20, 0, 24),
		Position = UDim2.new(0, 12, 0, 10),
		Font = T.FontBold,
		TextSize = 11,
		TextColor3 = T.TextDim,
	})
	local nameBox = UIBuilder.TextBox(right, "Cutscene name", {
		Size = UDim2.new(1, -24, 0, 30),
		Position = UDim2.new(0, 12, 0, 38),
		Text = "My Cutscene",
	})
	local fpsDropdown = UIBuilder.Dropdown(right, { 24, 30, 60, 120 }, 30, function() end)
	fpsDropdown.Position = UDim2.new(0, 12, 0, 78)
	fpsDropdown.Size = UDim2.new(0, 130, 0, 28)
	local frameBox = UIBuilder.TextBox(right, "Total frames", {
		Size = UDim2.new(0, 130, 0, 28),
		Position = UDim2.new(0, 152, 0, 78),
		Text = "150",
	})
	local create = UIBuilder.Button(right, "Create project", {
		Size = UDim2.new(1, -24, 0, 34),
		Position = UDim2.new(0, 12, 0, 118),
		BackgroundColor3 = T.AccentDim,
		Font = T.FontBold,
	})
	create.MouseButton1Click:Connect(function()
		local name = string.trim(nameBox.Text)
		if name == "" then
			self:Toast("Project name cannot be empty", "warn")
			return
		end
		local fps = tonumber(fpsDropdown.Text) or 30
		local frames = tonumber(frameBox.Text) or 150
		self.Engine:NewProject(name, { FPS = fps, TotalFrames = frames })
		self:CloseModal()
	end)
	UIBuilder.Label(right, "OPEN A PROJECT", {
		Size = UDim2.new(1, -20, 0, 24),
		Position = UDim2.new(0, 12, 0, 176),
		Font = T.FontBold,
		TextSize = 11,
		TextColor3 = T.TextDim,
	})
	local details = UIBuilder.Label(right, "Select a project on the left to see details and actions.", {
		Size = UDim2.new(1, -24, 0, 80),
		Position = UDim2.new(0, 12, 0, 204),
		TextWrapped = true,
		TextSize = 12,
		TextColor3 = T.TextFaint,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	self._projectDetails = details
	refreshList()
end

function Dialogs:_ShowProjectDetails(parent: Instance, project: any, onOpen: () -> (), onDelete: () -> (), onDuplicate: () -> ())
	if self._projectDetails then
		self._projectDetails:Destroy()
		self._projectDetails = nil
	end
	for _, child in ipairs(parent:GetChildren()) do
		if child.Name == "ProjectDetail" then
			child:Destroy()
		end
	end
	local panel = UIBuilder.Frame(parent, {
		Name = "ProjectDetail",
		BackgroundColor3 = T.PanelDark,
		Size = UDim2.new(1, -24, 0, 190),
		Position = UDim2.new(0, 12, 0, 204),
	})
	UIBuilder.Corner(panel, 7)
	UIBuilder.Padding(panel, 10)
	UIBuilder.Label(panel, tostring(project.Name), {
		Size = UDim2.new(1, 0, 0, 22),
		Font = T.FontBold,
		TextSize = 14,
	})
	UIBuilder.Label(panel, ("%d keys • %d fps • %d frames"):format(project.Keys or 0, project.FPS or 30, project.Frames or 0), {
		Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.new(0, 0, 0, 24),
		TextSize = 11,
		TextColor3 = T.TextDim,
	})
	UIBuilder.Label(panel, "Folder: " .. tostring(project.FolderName), {
		Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.new(0, 0, 0, 42),
		TextSize = 10,
		TextColor3 = T.TextFaint,
	})
	local open = UIBuilder.Button(panel, "Open", {
		Size = UDim2.new(0, 100, 0, 30),
		Position = UDim2.new(0, 0, 0, 72),
		BackgroundColor3 = T.AccentDim,
	})
	local duplicate = UIBuilder.Button(panel, "Duplicate", {
		Size = UDim2.new(0, 100, 0, 30),
		Position = UDim2.new(0, 108, 0, 72),
	})
	local delete = UIBuilder.Button(panel, "Delete", {
		Size = UDim2.new(0, 100, 0, 30),
		Position = UDim2.new(0, 216, 0, 72),
		BackgroundColor3 = T.DangerDim,
		TextColor3 = T.Danger,
	})
	open.MouseButton1Click:Connect(onOpen)
	duplicate.MouseButton1Click:Connect(onDuplicate)
	delete.MouseButton1Click:Connect(onDelete)
end

-- =====================================================================
-- Settings
-- =====================================================================
function Dialogs:OpenSettings()
	local modal = self:Modal("Settings", 660, 560)
	local scroll = UIBuilder.ScrollingFrame(modal.Content, {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ScrollBarThickness = 5,
	})
	UIBuilder.Padding(scroll, 0, 0, 8, 0, 0)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local project = self.Engine.Project
	local _, projectContent = UIBuilder.Section(scroll, "PROJECT")
	local nameField = UIBuilder.TextBox(projectContent, "Project name", {
		Size = UDim2.new(1, 0, 0, 28),
		Text = project and project.Name or "",
	})
	nameField.FocusLost:Connect(function()
		if self.Engine.Project then
			self.Engine:SetProjectName(nameField.Text)
		end
	end)
	if project then
		UIBuilder.Dropdown(projectContent, Constants.FPS_PRESETS, project.FPS, function(value)
			self.Engine:SetFPS(tonumber(value) or 30)
		end)
		UIBuilder.NumberField(projectContent, "Total frames", project.TotalFrames, function(value)
			self.Engine:SetTotalFrames(value)
		end)
		UIBuilder.Dropdown(projectContent, Constants.PRIORITIES, tostring(project.Priority), function(value)
			self.Engine:SetPriority(tostring(value))
		end)
	end

	local _, keyContent = UIBuilder.Section(scroll, "KEYING")
	UIBuilder.Toggle(keyContent, "Auto-key on transform", self.Engine:GetSetting("AutoKey") == true, function(value)
		self.Engine:SetSetting("AutoKey", value)
	end)
	UIBuilder.Toggle(keyContent, "Hold rest pose before first joint key", self.Engine:GetSetting("RestPoseHold") ~= false, function(value)
		self.Engine:SetSetting("RestPoseHold", value)
	end)
	UIBuilder.Toggle(keyContent, "Snap keys to frame grid", self.Engine:GetSetting("SnapKeys") ~= false, function(value)
		self.Engine:SetSetting("SnapKeys", value)
	end)
	UIBuilder.Dropdown(keyContent, Constants.SNAP_FRAMES, self.Engine:GetSetting("SnapFrames"), function(value)
		self.Engine:SetSetting("SnapFrames", tonumber(value) or 1)
	end)
	UIBuilder.Dropdown(keyContent, Constants.EASING_STYLES, self.Engine:GetSetting("DefaultEasing"), function(value)
		self.Engine:SetSetting("DefaultEasing", value)
	end)
	UIBuilder.Dropdown(keyContent, Constants.EASING_DIRECTIONS, self.Engine:GetSetting("DefaultDirection"), function(value)
		self.Engine:SetSetting("DefaultDirection", value)
	end)

	local _, playbackContent = UIBuilder.Section(scroll, "PLAYBACK & SAVING")
	UIBuilder.Toggle(playbackContent, "Autosave", self.Engine:GetSetting("AutoSaveEnabled") ~= false, function(value)
		self.Engine:SetSetting("AutoSaveEnabled", value)
	end)
	UIBuilder.NumberField(playbackContent, "Autosave interval (seconds)", self.Engine:GetSetting("AutoSaveInterval"), function(value)
		self.Engine:SetSetting("AutoSaveInterval", math.max(15, value))
	end)
	UIBuilder.Toggle(playbackContent, "Loop playback", project and project.LoopEnabled or false, function(value)
		self.Engine:SetLoopEnabled(value)
	end)

	local _, viewContent = UIBuilder.Section(scroll, "VIEWPORT")
	UIBuilder.Slider(viewContent, "Onion skin frames", 1, 5, self.Engine:GetSetting("OnionCount"), function(value)
		self.Engine:SetSetting("OnionCount", math.floor(value + 0.5))
		if self.Deps.RefreshView then
			self.Deps.RefreshView()
		end
	end)
	UIBuilder.Slider(viewContent, "Onion skin opacity", 0.05, 1, self.Engine:GetSetting("OnionOpacity"), function(value)
		self.Engine:SetSetting("OnionOpacity", value)
		if self.Deps.RefreshView then
			self.Deps.RefreshView()
		end
	end)
	UIBuilder.Toggle(viewContent, "Motion path", self.Engine:GetSetting("ShowMotionPath") ~= false, function(value)
		self.Engine:SetSetting("ShowMotionPath", value)
		if self.Deps.RefreshView then
			self.Deps.RefreshView()
		end
	end)
	UIBuilder.Toggle(viewContent, "Camera frustum", self.Engine:GetSetting("CameraFrustum") ~= false, function(value)
		self.Engine:SetSetting("CameraFrustum", value)
		if self.Deps.RefreshView then
			self.Deps.RefreshView()
		end
	end)
	UIBuilder.Toggle(viewContent, "Cinema preview", self.Engine:GetSetting("CinemaPreview") ~= false, function(value)
		self.Engine:SetSetting("CinemaPreview", value)
		if self.Deps.RefreshView then
			self.Deps.RefreshView()
		end
	end)

	local _, interfaceContent = UIBuilder.Section(scroll, "INTERFACE")
	UIBuilder.Slider(interfaceContent, "UI scale", 0.75, 1.4, self.Engine:GetSetting("UIScale"), function(value)
		self.Engine:SetSetting("UIScale", value)
		if self.Deps.SetUIScale then
			self.Deps.SetUIScale(value)
		end
	end)
	UIBuilder.Dropdown(interfaceContent, { "Sky", "Mint", "Amber", "Violet", "Rose" }, self.Engine:GetSetting("Accent"), function(value)
		self.Engine:SetSetting("Accent", value)
		if self.Deps.SetAccent then
			self.Deps.SetAccent(value)
		end
	end)
end

-- =====================================================================
-- Help
-- =====================================================================
function Dialogs:OpenHelp()
	local modal = self:Modal("Keyboard Shortcuts", 620, 520)
	local scroll = UIBuilder.ScrollingFrame(modal.Content, {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ScrollBarThickness = 5,
	})
	UIBuilder.Padding(scroll, 0, 0, 8, 0, 0)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll
	local groups = {}
	for _, hotkey in ipairs(Constants.HOTKEYS) do
		if not groups[hotkey.Group] then
			groups[hotkey.Group] = {}
		end
		table.insert(groups[hotkey.Group], hotkey)
	end
	local order = { "Playback", "Keying", "View", "Tools", "Edit", "Project" }
	for _, groupName in ipairs(order) do
		local entries = groups[groupName]
		if entries then
			UIBuilder.Label(scroll, string.upper(groupName), {
				Size = UDim2.new(1, 0, 0, 24),
				Font = T.FontBold,
				TextSize = 11,
				TextColor3 = T.Accent,
			})
			for _, entry in ipairs(entries) do
				local row = UIBuilder.Frame(scroll, {
					BackgroundColor3 = T.Panel,
					Size = UDim2.new(1, 0, 0, 24),
				})
				UIBuilder.Corner(row, 4)
				UIBuilder.Label(row, entry.Action, {
					Size = UDim2.new(1, -150, 1, 0),
					Position = UDim2.new(0, 8, 0, 0),
					TextSize = 11,
					TextColor3 = T.TextDim,
				})
				UIBuilder.Label(row, entry.Key, {
					Size = UDim2.new(0, 140, 1, 0),
					Position = UDim2.new(1, -148, 0, 0),
					TextXAlignment = Enum.TextXAlignment.Right,
					TextSize = 11,
					Font = T.FontBold,
					TextColor3 = T.Text,
				})
			end
		end
	end
end

-- =====================================================================
-- Command palette
-- =====================================================================
function Dialogs:OpenCommandPalette(commands: { any })
	self:CloseModal()
	local backdrop = UIBuilder.Frame(self.Root, {
		Name = "CommandPaletteBackdrop",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 220,
	})
	local panel = UIBuilder.Frame(backdrop, {
		BackgroundColor3 = T.Bg,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 90),
		Size = UDim2.new(0, 560, 0, 400),
		ZIndex = 221,
	})
	UIBuilder.Corner(panel, 9)
	UIBuilder.Stroke(panel, T.BorderLight, 1)
	local search = UIBuilder.TextBox(panel, "Type a command…", {
		Size = UDim2.new(1, -20, 0, 36),
		Position = UDim2.new(0, 10, 0, 10),
		TextSize = 14,
		ZIndex = 222,
	})
	search:CaptureFocus()
	local list = UIBuilder.ScrollingFrame(panel, {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 8, 0, 54),
		Size = UDim2.new(1, -16, 1, -64),
		ZIndex = 222,
	})
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 2)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	self._openModal = backdrop
	local function close()
		if self._openModal == backdrop then
			self._openModal = nil
		end
		backdrop:Destroy()
	end
	local visible = {}
	local function render()
		table.clear(visible)
		for _, child in ipairs(list:GetChildren()) do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local query = string.lower(string.trim(search.Text))
		local shown = 0
		for _, command in ipairs(commands) do
			local label = tostring(command.Name)
			if query == "" or string.find(string.lower(label), query, 1, true) then
				shown += 1
				if shown <= 14 then
					table.insert(visible, command)
					local row = UIBuilder.Button(list, label, {
						Size = UDim2.new(1, -4, 0, 30),
						TextXAlignment = Enum.TextXAlignment.Left,
						BackgroundColor3 = T.Card,
					})
					UIBuilder.Padding(row, 0, 10, 10, 0, 0)
					if command.Category then
						UIBuilder.Label(row, command.Category, {
							Size = UDim2.new(0, 100, 1, 0),
							Position = UDim2.new(1, -108, 0, 0),
							TextXAlignment = Enum.TextXAlignment.Right,
							TextSize = 10,
							TextColor3 = T.TextFaint,
						})
					end
					row.MouseButton1Click:Connect(function()
						close()
						pcall(command.Run)
					end)
				end
			end
		end
		if shown == 0 then
			UIBuilder.Label(list, "No matching commands", {
				Size = UDim2.new(1, 0, 0, 40),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextColor3 = T.TextFaint,
			})
		end
	end
	search:GetPropertyChangedSignal("Text"):Connect(render)
	search.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Escape then
			close()
		elseif input.KeyCode == Enum.KeyCode.Return and visible[1] then
			local command = visible[1]
			close()
			pcall(command.Run)
		end
	end)
	render()
	local closeButton = Instance.new("TextButton")
	closeButton.BackgroundTransparency = 1
	closeButton.Text = ""
	closeButton.Size = UDim2.fromScale(1, 1)
	closeButton.ZIndex = 1
	closeButton.Parent = backdrop
	closeButton.MouseButton1Click:Connect(function()
		close()
	end)
end

return Dialogs
