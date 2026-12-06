-- Expanimator Studio — MainPlugin
-- The only file that talks to the global `plugin` object. Builds the toolbar,
-- DockWidget, shared context and module graph, then hands control to the UI.

local Constants = require(script.Parent.Core.Constants)
local ProjectStore = require(script.Parent.Data.ProjectStore)
local TimelineEngine = require(script.Parent.Animation.TimelineEngine)
local RigController = require(script.Parent.Animation.RigController)
local PoseLibrary = require(script.Parent.Animation.PoseLibrary)
local CharacterInserter = require(script.Parent.Animation.CharacterInserter)
local EasyWeld = require(script.Parent.Animation.EasyWeld)
local Exporter = require(script.Parent.Export.Exporter)
local Gizmos = require(script.Parent.View.Gizmos)
local Overlays = require(script.Parent.View.Overlays)
local Picker = require(script.Parent.View.Picker)
local DialogsUI = require(script.Parent.UI.DialogsUI)
local TimelineUI = require(script.Parent.UI.TimelineUI)

local Selection = game:GetService("Selection")

local PLUGIN_NAME = "Expanimator"
local WIDGET_ID = "ExpanimatorStudio"
local SETTING_KEY = "ExpanimatorSettings"

local toolbar = nil
local button = nil
local widget = nil
local ui = nil
local dialogs = nil
local engine = nil
local overlays = nil
local gizmos = nil
local picker = nil
local exporter = nil
local unloaded = false
local pendingToasts = {}

local function loadSettings()
	local settings = {}
	for key, value in pairs(Constants.DEFAULT_SETTINGS) do
		settings[key] = value
	end
	local ok, saved = pcall(function()
		return plugin:GetSetting(SETTING_KEY)
	end)
	if ok and type(saved) == "table" then
		for key, value in pairs(saved) do
			settings[key] = value
		end
	end
	return settings
end

local function saveSettings(settings)
	pcall(function()
		plugin:SetSetting(SETTING_KEY, settings)
	end)
end

local ctx = {
	Plugin = plugin,
	Settings = loadSettings(),
	PendingToasts = pendingToasts,
}

function ctx.Notify(message: string, kind: string?)
	if kind == "error" then
		warn("[Expanimator] " .. tostring(message))
	end
	if ui then
		ui:Toast(message, kind)
	else
		table.insert(pendingToasts, { Message = message, Kind = kind })
	end
end

function ctx.SetSetting(key: string, value: any)
	ctx.Settings[key] = value
	saveSettings(ctx.Settings)
end

function ctx.OnMarker(name: string, value: any)
	if ui then
		ui:SetStatus("Marker: " .. tostring(name), "ok")
	end
end

local function createDockWidget()
	local info = DockWidgetPluginGuiInfo.new(
		Enum.InitialDockState.Float,
		false,
		false,
		1320,
		780,
		960,
		620
	)
	local ok, result = pcall(function()
		return plugin:CreateDockWidgetPluginGuiAsync(WIDGET_ID, info)
	end)
	if ok and result then
		result.Title = "Expanimator — Animation & Cutscene Studio"
		result.Name = WIDGET_ID
		return result
	end
	-- Older Studio versions: fall back to the synchronous constructor.
	local ok2, fallback = pcall(function()
		return plugin:CreateDockWidgetPluginGui(WIDGET_ID, info)
	end)
	if ok2 and fallback then
		fallback.Title = "Expanimator"
		return fallback
	end
	return nil
end

local function toggleWidget()
	if not widget then
		return
	end
	widget.Enabled = not widget.Enabled
	if ui then
		if widget.Enabled then
			ui:SetTool(ui.Tool)
		else
			ui:SetTool("Select")
		end
	end
	if gizmos then
		gizmos:SetVisible(widget.Enabled)
	end
	if picker and not widget.Enabled then
		picker:SetEnabled(false)
	end
	if overlays then
		overlays:RefreshAll()
	end
	if widget.Enabled then
		pcall(function()
			plugin:Activate(widget, true)
		end)
		if engine and not engine.Project and ui then
			-- First run: show the project hub instead of an empty timeline.
			task.defer(function()
				if dialogs then
					dialogs:OpenProjectHub()
				end
			end)
		end
	end
end

local function initialize()
	toolbar = plugin:CreateToolbar(PLUGIN_NAME)
	local okButton, created = pcall(function()
		return toolbar:CreateButton(PLUGIN_NAME, "Animation & cutscene studio", "Open Expanimator", "rbxassetid://0")
	end)
	if okButton then
		button = created
		button.Click:Connect(toggleWidget)
	end

	widget = createDockWidget()
	if not widget then
		ctx.Notify("Could not create the Expanimator DockWidget", "error")
		return
	end
	widget.Enabled = false
	ctx.Widget = widget

	-- Sound previews must live inside the PluginGui to be audible in Studio.
	local audioHost = Instance.new("Frame")
	audioHost.Name = "ExpanimatorAudioHost"
	audioHost.BackgroundTransparency = 1
	audioHost.Size = UDim2.new(0, 1, 0, 1)
	audioHost.Position = UDim2.new(0, 0, 1, -1)
	audioHost.Parent = widget
	ctx.AudioHost = audioHost

	ProjectStore:Init(plugin, ctx)
	RigController:Init(plugin, ctx)
	PoseLibrary:Init(plugin, ctx)
	CharacterInserter:Init(plugin, ctx)

	engine = TimelineEngine.new(plugin, ctx, { ProjectStore = ProjectStore })
	ctx.Engine = engine
	EasyWeld:Init(plugin, ctx, { TimelineEngine = engine })
	exporter = Exporter.new(plugin, ctx, engine)
	ctx.Exporter = exporter
	gizmos = Gizmos.new(plugin, ctx, engine)
	ctx.Gizmos = gizmos
	overlays = Overlays.new(plugin, ctx, engine)
	ctx.Overlays = overlays
	picker = Picker.new(plugin, ctx, engine)
	ctx.Picker = picker

	local deps = {
		Engine = engine,
		Gizmos = gizmos,
		Overlays = overlays,
		Picker = picker,
		Exporter = exporter,
		PoseLibrary = PoseLibrary,
		CharacterInserter = CharacterInserter,
		EasyWeld = EasyWeld,
		RigController = RigController,
		RefreshView = function()
			if overlays then
				overlays:SetMotionPathEnabled(engine:GetSetting("ShowMotionPath") ~= false)
				overlays:SetFrustumEnabled(engine:GetSetting("CameraFrustum") ~= false)
				overlays:SetCinemaEnabled(engine:GetSetting("CinemaPreview") ~= false)
				overlays:SetOnionEnabled(overlays:IsOnionEnabled())
			end
		end,
		SetUIScale = function(value)
			if ui then
				ui:SetUIScale(value)
			end
		end,
		SetAccent = function(value)
			if ui then
				ui:SetAccent(value)
			end
		end,
	}
	dialogs = DialogsUI.new(plugin, ctx, engine, deps)
	deps.Dialogs = dialogs
	ctx.Dialogs = dialogs

	ui = TimelineUI.new(plugin, ctx, engine, deps)
	ctx.UI = ui
	if #pendingToasts > 0 then
		for _, toast in ipairs(pendingToasts) do
			ui:Toast(toast.Message, toast.Kind)
		end
		pendingToasts = {}
		ctx.PendingToasts = pendingToasts
	end

	-- Apply view settings that are persisted separately from the project.
	overlays:SetMotionPathEnabled(engine:GetSetting("ShowMotionPath") ~= false)
	overlays:SetFrustumEnabled(engine:GetSetting("CameraFrustum") ~= false)
	overlays:SetCinemaEnabled(engine:GetSetting("CinemaPreview") ~= false)

	-- Plugin actions are useful even when the widget is closed.
	local actions = {
		{ Id = "Expanimator_Toggle", Text = "Toggle Expanimator", Tip = "Show or hide the Expanimator studio", Run = toggleWidget },
		{ Id = "Expanimator_AddTrack", Text = "Add selection to Expanimator", Tip = "Create a track from the current Explorer selection", Run = function()
			local selected = Selection:Get()
			if selected[1] then
				engine:AddTrack(selected[1], engine.DetectKind(selected[1]))
			else
				ctx.Notify("Select an instance first", "warn")
			end
		end },
		{ Id = "Expanimator_KeyPose", Text = "Key all rig joints", Tip = "Key every active rig joint at the playhead", Run = function()
			engine:KeyAllJoints()
		end },
		{ Id = "Expanimator_Export", Text = "Export Expanimator cutscene", Tip = "Export the current project as a cutscene package", Run = function()
			exporter:ExportCutscene()
		end },
	}
	for _, def in ipairs(actions) do
		local okAction, action = pcall(function()
			return plugin:CreatePluginAction(def.Id, def.Text, def.Tip, "", true)
		end)
		if okAction and action then
			action.Triggered:Connect(def.Run)
		end
	end

	-- Autosave loop. It stops on plugin unload and never runs during playback.
	task.spawn(function()
		while not unloaded do
			local interval = math.max(15, tonumber(engine:GetSetting("AutoSaveInterval")) or Constants.AUTOSAVE_INTERVAL)
			task.wait(interval)
			if not unloaded and engine.Project and engine:GetSetting("AutoSaveEnabled") ~= false and not engine.Playing then
				local ok, saved = pcall(function()
					return engine:AutoSave()
				end)
				if ok and saved then
					engine:Notify("Autosaved", "ok")
				end
			end
		end
	end)

	ctx.Notify("Expanimator Studio ready. Press the toolbar button to open it.", "ok")
end

plugin.Unloading:Connect(function()
	unloaded = true
	if ui then
		pcall(function()
			ui:Cleanup()
		end)
	end
	if overlays then
		pcall(function()
			overlays:Cleanup()
		end)
	end
	if gizmos then
		pcall(function()
			gizmos:Cleanup()
		end)
	end
	if picker then
		pcall(function()
			picker:Cleanup()
		end)
	end
	if engine then
		pcall(function()
			engine:Cleanup()
		end)
	end
	if widget then
		pcall(function()
			widget:Destroy()
		end)
	end
	if toolbar then
		pcall(function()
			toolbar:Destroy()
		end)
	end
end)

local ok, err = pcall(initialize)
if not ok then
	warn("[Expanimator] Initialization failed: " .. tostring(err))
	pcall(function()
		plugin:SetSetting("ExpanimatorLastError", tostring(err))
	end)
end
