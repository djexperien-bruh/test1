-- Expanimator Studio — TimelineEngine
-- The single source of truth for project data, tracks, keys, sampling,
-- playback, audio preview, scene evaluation and undo. The UI only talks to
-- this module; it never mutates the project directly.

local Constants = require(script.Parent.Parent.Core.Constants)
local Util = require(script.Parent.Parent.Core.Util)
local Signal = require(script.Parent.Parent.Core.Signal)
local History = require(script.Parent.Parent.Core.History)
local ValueCodec = require(script.Parent.Parent.Data.ValueCodec)
local ProjectSerializer = require(script.Parent.Parent.Data.ProjectSerializer)
local ProjectStore = require(script.Parent.Parent.Data.ProjectStore)
local Interpolation = require(script.Parent.Interpolation)
local RigController = require(script.Parent.RigController)

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TimelineEngine = {}
TimelineEngine.__index = TimelineEngine

local EPS = 1e-6

-- =====================================================================
-- Construction
-- =====================================================================
function TimelineEngine.new(pluginRef: any, ctx: any, deps: any?)
	local self = setmetatable({}, TimelineEngine)
	self.Plugin = pluginRef
	self.Ctx = ctx or {}
	self.Deps = deps or {}
	self.ProjectStore = self.Deps.ProjectStore or ProjectStore
	self.Settings = {}
	local defaults = Constants.DEFAULT_SETTINGS
	for key, value in pairs(defaults) do
		self.Settings[key] = value
	end
	if type(self.Ctx.Settings) == "table" then
		for key, value in pairs(self.Ctx.Settings) do
			self.Settings[key] = value
		end
	end

	self.Project = nil
	self.Frame = 0
	self.Selection = {}
	self.KeySelection = {}
	self.ActiveChannel = nil
	self.Clipboard = nil
	self.History = History.new()
	self.Playing = false
	self._playToken = 0
	self._suspendChanged = false
	self._watchers = {}
	self._rigCache = {}
	self._scene = nil
	self._audioClones = {}
	self._lastSoundAction = {}
	self._lastMarkerFrame = 0
	self.CurrentSubtitle = nil
	self.CinemaState = { Letterbox = 0, Vignette = 0, Fade = 0 }
	self.CameraState = nil

	self.Changed = Signal.new("TimelineChanged")
	self.FrameChanged = Signal.new("FrameChanged")
	self.SelectionChanged = Signal.new("SelectionChanged")
	self.PlayStateChanged = Signal.new("PlayStateChanged")
	self.ProjectLoaded = Signal.new("ProjectLoaded")
	self.Status = Signal.new("Status")
	self.MarkerFired = Signal.new("MarkerFired")
	self.SubtitleChanged = Signal.new("SubtitleChanged")
	self.CinemaChanged = Signal.new("CinemaChanged")

	return self
end

function TimelineEngine:Init(pluginRef: any, ctx: any, deps: any?)
	if pluginRef then
		self.Plugin = pluginRef
	end
	if ctx then
		self.Ctx = ctx
		if type(ctx.Settings) == "table" then
			for key, value in pairs(ctx.Settings) do
				self.Settings[key] = value
			end
		end
	end
	if deps and deps.ProjectStore then
		self.ProjectStore = deps.ProjectStore
	end
end

function TimelineEngine:Notify(message: string, kind: string?)
	if self.Ctx and self.Ctx.Notify then
		pcall(self.Ctx.Notify, message, kind)
	end
	self.Status:Fire(message, kind)
end

function TimelineEngine:FireChanged()
	if not self._suspendChanged then
		self.Changed:Fire()
	end
end

function TimelineEngine:GetSetting(key: string): any
	local value = self.Settings[key]
	if value == nil then
		return Constants.DEFAULT_SETTINGS[key]
	end
	return value
end

function TimelineEngine:SetSetting(key: string, value: any)
	self.Settings[key] = value
	if self.Ctx and self.Ctx.SetSetting then
		pcall(self.Ctx.SetSetting, key, value)
	end
	self:FireChanged()
end

function TimelineEngine:GetFrame(): number
	return self.Frame
end

function TimelineEngine:GetProject(): any
	return self.Project
end

function TimelineEngine:GetTracks(): { any }
	if not self.Project then
		return {}
	end
	return self.Project.Tracks
end

function TimelineEngine:GetTrack(trackId: string): any?
	if not self.Project or not trackId then
		return nil
	end
	for _, track in ipairs(self.Project.Tracks) do
		if track.Id == trackId then
			return track
		end
	end
	return nil
end

function TimelineEngine:GetTrackIndex(trackId: string): number?
	if not self.Project then
		return nil
	end
	for index, track in ipairs(self.Project.Tracks) do
		if track.Id == trackId then
			return index
		end
	end
	return nil
end

function TimelineEngine:ActiveTracks(): { any }
	local out = {}
	if not self.Project then
		return out
	end
	local anySolo = false
	for _, track in ipairs(self.Project.Tracks) do
		if track.Solo and not track.Muted then
			anySolo = true
			break
		end
	end
	local mutedGroups = {}
	for _, track in ipairs(self.Project.Tracks) do
		if track.Kind == "Group" and track.Muted then
			mutedGroups[track.Id] = true
		end
	end
	for _, track in ipairs(self.Project.Tracks) do
		local active = not track.Muted
		if anySolo then
			active = active and track.Solo
		end
		if active and track.ParentId and mutedGroups[track.ParentId] then
			active = false
		end
		if active then
			table.insert(out, track)
		end
	end
	return out
end

function TimelineEngine:GetSelectedTracks(): { any }
	local out = {}
	if not self.Project then
		return out
	end
	for _, track in ipairs(self.Project.Tracks) do
		if self.Selection[track.Id] then
			table.insert(out, track)
		end
	end
	return out
end

function TimelineEngine:GetSelectedTrack(): any?
	local list = self:GetSelectedTracks()
	return list[1]
end

-- =====================================================================
-- Project lifecycle
-- =====================================================================
function TimelineEngine:CreateProjectTable(name: string?, options: any?): any
	local opts = options or {}
	local fps = math.clamp(tonumber(opts.FPS) or Constants.DEFAULT_FPS, 1, 240)
	local total = math.max(1, math.floor(tonumber(opts.TotalFrames) or Constants.DEFAULT_TOTAL_FRAMES))
	return {
		Version = ProjectSerializer.FORMAT_VERSION,
		Name = type(name) == "string" and name ~= "" and name or "Untitled Cutscene",
		FPS = fps,
		TotalFrames = total,
		LoopEnabled = opts.LoopEnabled == true,
		LoopIn = 0,
		LoopOut = total,
		PlaybackFrame = 0,
		Playing = false,
		Speed = 1,
		Priority = Constants.PriorityEnum("Action"),
		CreatedAt = os.time(),
		UpdatedAt = os.time(),
		Description = "",
		Tracks = {},
	}
end

function TimelineEngine:LoadProjectTable(project: any, restoring: boolean?)
	if type(project) ~= "table" then
		self:Notify("Invalid project data", "error")
		return false
	end
	if not restoring then
		self:RestoreScene()
	end
	local saveId = project.SaveId
	local ok, normalized = pcall(function()
		return ProjectSerializer.DeserializeProject(ProjectSerializer.SerializeProject(project))
	end)
	if not ok or not normalized then
		self:Notify("Project data could not be loaded", "error")
		return false
	end
	normalized.SaveId = saveId
	self.Project = normalized
	self.Frame = math.clamp(tonumber(normalized.PlaybackFrame) or 0, 0, normalized.TotalFrames)
	self.Selection = {}
	self.KeySelection = {}
	self.ActiveChannel = nil
	self._rigCache = {}
	self._lastSoundAction = {}
	self._lastMarkerFrame = self.Frame
	self.CurrentSubtitle = nil
	self.CinemaState = { Letterbox = 0, Vignette = 0, Fade = 0 }
	if not restoring then
		self.History:Clear()
	end
	self:RebuildWatchers()
	if not restoring then
		self:CaptureScene()
	end
	self:EvaluateAtFrame(self.Frame)
	self.ProjectLoaded:Fire(self.Project)
	self:FireChanged()
	return true
end

function TimelineEngine:NewProject(name: string?, options: any?): any?
	local project = self:CreateProjectTable(name, options)
	local loaded = self:LoadProjectTable(project, false)
	if loaded then
		self:SetFrame(0)
		self:Notify("New project: " .. project.Name, "ok")
		return self.Project
	end
	return nil
end

function TimelineEngine:CloseProject()
	self:Pause()
	self:StopAudio()
	self:RestoreScene()
	self.Project = nil
	self.Frame = 0
	self.Selection = {}
	self.KeySelection = {}
	self.ActiveChannel = nil
	self.Clipboard = nil
	self._rigCache = {}
	self._lastSoundAction = {}
	self.CurrentSubtitle = nil
	self.CinemaState = { Letterbox = 0, Vignette = 0, Fade = 0 }
	self.History:Clear()
	self:FireChanged()
end

function TimelineEngine:SaveProject(options: any?): boolean
	if not self.Project then
		self:Notify("There is no project to save", "warn")
		return false
	end
	local opts = options or {}
	self.Project.UpdatedAt = os.time()
	local ok, folder, err = self.ProjectStore.Save(self.Project, { FolderName = self.Project.SaveId, Silent = opts.Silent })
	if ok then
		self.Project.SaveId = folder
		if not opts.Silent then
			self:Notify("Saved " .. self.Project.Name, "ok")
		end
		self:FireChanged()
		return true
	end
	self:Notify("Save failed: " .. tostring(err), "error")
	return false
end

function TimelineEngine:SaveProjectAs(name: string): boolean
	if not self.Project then
		return false
	end
	local clean = string.trim(name or "")
	if clean == "" then
		self:Notify("Project name cannot be empty", "warn")
		return false
	end
	self.Project.Name = clean
	self.Project.SaveId = nil
	return self:SaveProject()
end

function TimelineEngine:OpenProject(nameOrFolder: string): boolean
	local project, err = self.ProjectStore.Load(nameOrFolder)
	if not project then
		self:Notify("Open failed: " .. tostring(err), "error")
		return false
	end
	local loaded = self:LoadProjectTable(project, false)
	if loaded then
		self:Notify("Opened " .. project.Name, "ok")
	end
	return loaded
end

function TimelineEngine:ListProjects(): { any }
	return self.ProjectStore.List()
end

function TimelineEngine:DeleteProject(nameOrFolder: string): boolean
	if self.Project and (self.Project.SaveId == nameOrFolder or self.Project.Name == nameOrFolder) then
		self:CloseProject()
	end
	local ok = self.ProjectStore.Delete(nameOrFolder)
	if ok then
		self:Notify("Project deleted", "ok")
	else
		self:Notify("Could not delete project", "error")
	end
	return ok
end

function TimelineEngine:DuplicateProject(nameOrFolder: string): boolean
	local project, err = self.ProjectStore.Duplicate(nameOrFolder)
	if project then
		self:Notify("Duplicated project", "ok")
		return true
	end
	self:Notify("Duplicate failed: " .. tostring(err), "error")
	return false
end

function TimelineEngine:RenameProject(nameOrFolder: string, newName: string): boolean
	local ok, err = self.ProjectStore.Rename(nameOrFolder, newName)
	if ok then
		if self.Project and self.Project.SaveId == nameOrFolder then
			self.Project.Name = newName
		end
		self:Notify("Project renamed", "ok")
		return true
	end
	self:Notify("Rename failed: " .. tostring(err), "error")
	return false
end

function TimelineEngine:AutoSave(): boolean
	if not self.Project then
		return false
	end
	return self.ProjectStore.AutoSave(self.Project)
end

function TimelineEngine:RecoverAutoSave(): boolean
	local project, err = self.ProjectStore.RecoverAutoSave()
	if not project then
		self:Notify("No autosave: " .. tostring(err), "warn")
		return false
	end
	local loaded = self:LoadProjectTable(project, false)
	if loaded then
		self:Notify("Recovered autosave", "ok")
	end
	return loaded
end

function TimelineEngine:ImportLegacyProjects(): number
	local count = self.ProjectStore.ImportLegacy()
	if count > 0 then
		self:Notify(("Imported %d legacy project(s)"):format(count), "ok")
	else
		self:Notify("No legacy ExpAnimator projects found", "warn")
	end
	return count
end

function TimelineEngine:ExportJSON(): string?
	if not self.Project then
		return nil
	end
	return self.ProjectStore.ExportJSON(self.Project)
end

function TimelineEngine:ImportJSON(json: string): boolean
	local project, err = self.ProjectStore.ImportJSON(json)
	if not project then
		self:Notify("Import failed: " .. tostring(err), "error")
		return false
	end
	local loaded = self:LoadProjectTable(project, false)
	if loaded then
		self:Notify("Project imported", "ok")
	end
	return loaded
end

function TimelineEngine:SetProjectName(name: string)
	if self.Project then
		self.Project.Name = name
		self:FireChanged()
	end
end

function TimelineEngine:SetFPS(fps: number)
	if self.Project then
		self.Project.FPS = math.clamp(math.floor(tonumber(fps) or Constants.DEFAULT_FPS), 1, 240)
		self:FireChanged()
	end
end

function TimelineEngine:SetTotalFrames(total: number)
	if self.Project then
		local frames = math.max(1, math.floor(tonumber(total) or self.Project.TotalFrames))
		self.Project.TotalFrames = frames
		self.Project.LoopOut = math.clamp(self.Project.LoopOut or frames, self.Project.LoopIn or 0, frames)
		if self.Frame > frames then
			self:SetFrame(frames)
		end
		self:FireChanged()
	end
end

function TimelineEngine:SetPriority(name: string)
	if self.Project then
		self.Project.Priority = Constants.PriorityEnum(name)
		self:FireChanged()
	end
end

function TimelineEngine:SetDescription(text: string)
	if self.Project then
		self.Project.Description = text
		self:FireChanged()
	end
end

-- =====================================================================
-- Kind detection and track creation
-- =====================================================================
local VFX_KINDS = {
	ColorCorrectionEffect = "ColorCorrection",
	BloomEffect = "Bloom",
	BlurEffect = "Blur",
	DepthOfFieldEffect = "DepthOfField",
	SunRaysEffect = "Light",
	Atmosphere = "Atmosphere",
	Highlight = "Highlight",
	Beam = "Beam",
	Trail = "Trail",
}

function TimelineEngine.DetectKind(instance: Instance?): string
	if not instance then
		return "Part"
	end
	if instance:IsA("Camera") then
		return "Camera"
	end
	if instance:IsA("Lighting") then
		return "Lighting"
	end
	if instance:IsA("Terrain") then
		return "Terrain"
	end
	if instance:IsA("Sound") then
		return "Sound"
	end
	if instance:IsA("ParticleEmitter") then
		return "Particle"
	end
	if instance:IsA("Light") then
		return "Light"
	end
	if instance:IsA("GuiObject") then
		return "GuiObject"
	end
	local className = instance.ClassName
	if VFX_KINDS[className] then
		return VFX_KINDS[className]
	end
	if instance:IsA("Model") then
		local humanoid = instance:FindFirstChildOfClass("Humanoid")
		local motor = instance:FindFirstChildWhichIsA("Motor6D", true)
		if humanoid or motor then
			local rig = RigController.DiscoverRig(instance)
			if rig and (next(rig.Joints) ~= nil or next(rig.Bones) ~= nil) then
				return "Rig"
			end
		end
	end
	return "Part"
end

local function makeChannel(name: string): any
	return { Name = name, Keys = {} }
end

function TimelineEngine:EnsureRig(target: Instance?): any?
	if not target or not target:IsA("Model") then
		return nil
	end
	local cached = self._rigCache[target]
	if cached and cached.Model == target and target.Parent then
		return cached
	end
	local ok, rig = pcall(function()
		return RigController.DiscoverRig(target)
	end)
	if ok and rig then
		self._rigCache[target] = rig
		return rig
	end
	return nil
end

function TimelineEngine:SyncRigChannels(track: any)
	if not track or track.Kind ~= "Rig" or not track.Target then
		return
	end
	local rig = self:EnsureRig(track.Target)
	if not rig then
		return
	end
	local function addChannel(name: string)
		if not track.Channels[name] then
			track.Channels[name] = makeChannel(name)
			table.insert(track.ChannelOrder, name)
		end
	end
	for _, jointName in ipairs(rig.Order) do
		addChannel(jointName)
	end
	for boneName in pairs(rig.Bones) do
		addChannel(boneName)
	end
	if rig.FaceControls then
		for _, control in ipairs(Constants.FACE_CONTROLS) do
			addChannel("Face/" .. control)
		end
	end
end

function TimelineEngine:CreateChannels(track: any)
	track.Channels = {}
	track.ChannelOrder = {}
	if track.Kind == "Rig" then
		self:SyncRigChannels(track)
		return
	end
	local specs = Constants.CHANNEL_SPECS[track.Kind]
	if not specs then
		specs = { { Name = "CFrame", Type = "CFrame" } }
	end
	for _, spec in ipairs(specs) do
		track.Channels[spec.Name] = makeChannel(spec.Name)
		table.insert(track.ChannelOrder, spec.Name)
	end
end

function TimelineEngine:AddTrack(instance: Instance?, kind: string?): any?
	if not self.Project then
		self:Notify("Create or open a project first", "warn")
		return nil
	end
	if not instance then
		self:Notify("Select something in the Explorer first", "warn")
		return nil
	end
	if #self.Project.Tracks >= Constants.MAX_TRACKS then
		self:Notify("Track limit reached", "warn")
		return nil
	end
	local resolvedKind = kind or TimelineEngine.DetectKind(instance)
	if resolvedKind == "Rig" then
		local rig = self:EnsureRig(instance)
		if not rig or (next(rig.Joints) == nil and next(rig.Bones) == nil) then
			self:Notify("That model has no joints or bones", "warn")
			return nil
		end
	end
	for _, existing in ipairs(self.Project.Tracks) do
		if existing.Target == instance and existing.Kind == resolvedKind then
			self:SelectTrack(existing.Id)
			self:Notify("Track already exists", "warn")
			return existing
		end
	end
	self:PushUndo("Add Track")
	local info = Constants.KindInfo(resolvedKind)
	local track = {
		Id = Util.NewId("track"),
		Name = instance.Name,
		Kind = resolvedKind,
		Category = info.Category,
		Target = instance,
		TargetPath = ProjectSerializer.InstanceToPath(instance),
		Channels = {},
		ChannelOrder = {},
		ParentBindings = nil,
		ParentId = nil,
		Expanded = true,
		Solo = false,
		Muted = false,
		Locked = false,
		Color = Constants.TrackColor(#self.Project.Tracks + 1),
		Height = 24,
		Meta = nil,
	}
	self:CreateChannels(track)
	table.insert(self.Project.Tracks, track)
	self:SelectTrack(track.Id)
	self:FireChanged()
	self:Notify("Added " .. resolvedKind .. " track: " .. track.Name, "ok")
	return track
end

local SPECIAL_KINDS = {
	Camera = true,
	Lighting = true,
	Terrain = true,
	Cinema = true,
	Marker = true,
	Subtitle = true,
}

function TimelineEngine:AddSpecialTrack(kind: string): any?
	if not self.Project then
		self:Notify("Create or open a project first", "warn")
		return nil
	end
	if SPECIAL_KINDS[kind] then
		for _, track in ipairs(self.Project.Tracks) do
			if track.Kind == kind then
				self:SelectTrack(track.Id)
				return track
			end
		end
	end
	local target = nil
	if kind == "Camera" then
		target = Workspace.CurrentCamera
	elseif kind == "Lighting" then
		target = Lighting
	elseif kind == "Terrain" then
		target = Workspace.Terrain
	end
	if kind ~= "Cinema" and kind ~= "Marker" and kind ~= "Subtitle" and kind ~= "Lighting" and kind ~= "Terrain" and not target then
		self:Notify("Nothing available for " .. kind, "warn")
		return nil
	end
	self:PushUndo("Add " .. kind .. " Track")
	local info = Constants.KindInfo(kind)
	local track = {
		Id = Util.NewId("track"),
		Name = kind,
		Kind = kind,
		Category = info.Category,
		Target = target,
		TargetPath = target and ProjectSerializer.InstanceToPath(target) or nil,
		Channels = {},
		ChannelOrder = {},
		ParentBindings = nil,
		ParentId = nil,
		Expanded = true,
		Solo = false,
		Muted = false,
		Locked = false,
		Color = Constants.TrackColor(#self.Project.Tracks + 1),
		Height = 24,
		Meta = nil,
	}
	self:CreateChannels(track)
	table.insert(self.Project.Tracks, track)
	self:SelectTrack(track.Id)
	self:FireChanged()
	self:Notify("Added " .. info.Label .. " track", "ok")
	return track
end

function TimelineEngine:RemoveTrack(trackId: string)
	local track = self:GetTrack(trackId)
	if not track then
		return
	end
	self:PushUndo("Remove Track")
	for index, candidate in ipairs(self.Project.Tracks) do
		if candidate.Id == trackId then
			table.remove(self.Project.Tracks, index)
			break
		end
	end
	for _, candidate in ipairs(self.Project.Tracks) do
		if candidate.ParentId == trackId then
			candidate.ParentId = nil
		end
	end
	self.Selection[trackId] = nil
	self:_PruneSelection()
	self:FireChanged()
	self:Notify("Removed " .. track.Name, "ok")
end

function TimelineEngine:ClearTracks()
	if not self.Project or #self.Project.Tracks == 0 then
		return
	end
	self:PushUndo("Clear Tracks")
	self.Project.Tracks = {}
	self.Selection = {}
	self.KeySelection = {}
	self:FireChanged()
	self:Notify("All tracks cleared", "ok")
end

function TimelineEngine:SelectTrack(trackId: string?, additive: boolean?)
	if not trackId then
		self.Selection = {}
		self.SelectionChanged:Fire()
		return
	end
	if not additive then
		self.Selection = {}
	end
	if self.Selection[trackId] and additive then
		self.Selection[trackId] = nil
	else
		self.Selection[trackId] = true
	end
	self:_PruneSelection()
	self.SelectionChanged:Fire()
end

function TimelineEngine:ClearSelection()
	self.Selection = {}
	self.SelectionChanged:Fire()
end

function TimelineEngine:SetActiveChannel(trackId: string?, channelName: string?)
	if trackId and channelName then
		local track = self:GetTrack(trackId)
		if track and track.Channels[channelName] then
			self.ActiveChannel = { TrackId = trackId, Channel = channelName }
			self.Selection[trackId] = true
		end
	else
		self.ActiveChannel = nil
	end
	self.SelectionChanged:Fire()
end

function TimelineEngine:GetActiveChannel(): any?
	if not self.ActiveChannel then
		return nil
	end
	local track = self:GetTrack(self.ActiveChannel.TrackId)
	if not track then
		self.ActiveChannel = nil
		return nil
	end
	return { Track = track, TrackId = track.Id, Channel = self.ActiveChannel.Channel }
end

function TimelineEngine:SelectAllTracks()
	if not self.Project then
		return
	end
	self.Selection = {}
	for _, track in ipairs(self.Project.Tracks) do
		self.Selection[track.Id] = true
	end
	self.SelectionChanged:Fire()
end

function TimelineEngine:_PruneSelection()
	if not self.Project then
		self.Selection = {}
		self.KeySelection = {}
		return
	end
	local validTracks = {}
	local validKeys = {}
	for _, track in ipairs(self.Project.Tracks) do
		validTracks[track.Id] = true
		for _, channel in pairs(track.Channels) do
			for _, key in ipairs(channel.Keys) do
				validKeys[key.Id] = true
			end
		end
	end
	for id in pairs(self.Selection) do
		if not validTracks[id] then
			self.Selection[id] = nil
		end
	end
	for id in pairs(self.KeySelection) do
		if not validKeys[id] then
			self.KeySelection[id] = nil
		end
	end
end

function TimelineEngine:ToggleTrackFlag(trackId: string, flag: string)
	local track = self:GetTrack(trackId)
	if not track then
		return
	end
	track[flag] = not track[flag]
	self:FireChanged()
end

function TimelineEngine:SetTrackName(trackId: string, name: string)
	local track = self:GetTrack(trackId)
	if track then
		track.Name = name
		self:FireChanged()
	end
end

function TimelineEngine:SetTrackColor(trackId: string, color: Color3)
	local track = self:GetTrack(trackId)
	if track then
		track.Color = color
		self:FireChanged()
	end
end

function TimelineEngine:SetTrackHeight(trackId: string, height: number)
	local track = self:GetTrack(trackId)
	if track then
		track.Height = math.clamp(tonumber(height) or 24, 18, 64)
		self:FireChanged()
	end
end

function TimelineEngine:SetTrackExpanded(trackId: string, expanded: boolean)
	local track = self:GetTrack(trackId)
	if track then
		track.Expanded = expanded
		self:FireChanged()
	end
end

function TimelineEngine:SetTrackMuted(trackId: string, muted: boolean)
	local track = self:GetTrack(trackId)
	if track then
		track.Muted = muted
		self:FireChanged()
	end
end

function TimelineEngine:SetTrackSolo(trackId: string, solo: boolean)
	local track = self:GetTrack(trackId)
	if track then
		track.Solo = solo
		self:FireChanged()
	end
end

function TimelineEngine:SetTrackLocked(trackId: string, locked: boolean)
	local track = self:GetTrack(trackId)
	if track then
		track.Locked = locked
		self:FireChanged()
	end
end
-- =====================================================================
-- Keyframes
-- =====================================================================
function TimelineEngine:KeyFrameNow(): number
	return self.Frame
end

function TimelineEngine:AddKeyframe(trackId: string, channelName: string, frame: number, value: any, options: any?): any?
	local track = self:GetTrack(trackId)
	if not track then
		return nil
	end
	if track.Locked then
		self:Notify("Track is locked", "warn")
		return nil
	end
	local channel = track.Channels[channelName]
	if not channel then
		if track.Kind == "Rig" then
			self:SyncRigChannels(track)
			channel = track.Channels[channelName]
		end
		if not channel then
			return nil
		end
	end
	local opts = options or {}
	local f = tonumber(frame) or self.Frame
	if not opts.NoSnap and self:GetSetting("SnapKeys") then
		f = Util.SnapFrame(f, tonumber(self:GetSetting("SnapFrames")) or 1)
	end
	f = math.max(0, f)
	for _, key in ipairs(channel.Keys) do
		if math.abs(key.Frame - f) <= EPS then
			key.Value = value
			if opts.Easing then
				key.Easing = opts.Easing
			end
			if opts.Direction then
				key.Direction = opts.Direction
			end
			if opts.Bezier ~= nil then
				key.Bezier = opts.Bezier
			end
			if opts.Data ~= nil then
				key.Data = opts.Data
			end
			self:FireChanged()
			return key
		end
	end
	local key = {
		Id = Util.NewId("key"),
		Frame = f,
		Value = value,
		Easing = opts.Easing or self:GetSetting("DefaultEasing") or "Auto",
		Direction = opts.Direction or self:GetSetting("DefaultDirection") or "InOut",
		Bezier = opts.Bezier,
		Data = opts.Data,
	}
	table.insert(channel.Keys, key)
	table.sort(channel.Keys, function(a, b)
		return a.Frame < b.Frame
	end)
	self:FireChanged()
	return key
end

function TimelineEngine:RemoveKeyframe(trackId: string, channelName: string, keyId: string, noUndo: boolean?): boolean
	local track = self:GetTrack(trackId)
	local channel = track and track.Channels[channelName]
	if not channel then
		return false
	end
	for index, key in ipairs(channel.Keys) do
		if key.Id == keyId then
			if not noUndo then
				self:PushUndo("Delete Key")
			end
			table.remove(channel.Keys, index)
			self.KeySelection[keyId] = nil
			self:FireChanged()
			return true
		end
	end
	return false
end

function TimelineEngine:ClearChannel(trackId: string, channelName: string)
	local track = self:GetTrack(trackId)
	local channel = track and track.Channels[channelName]
	if not channel or #channel.Keys == 0 then
		return
	end
	self:PushUndo("Clear Channel")
	channel.Keys = {}
	self:_PruneSelection()
	self:FireChanged()
end

function TimelineEngine:SelectKey(trackId: string, channelName: string, keyId: string, additive: boolean?)
	if not additive then
		self.KeySelection = {}
	end
	if self.KeySelection[keyId] and additive then
		self.KeySelection[keyId] = nil
	else
		self.KeySelection[keyId] = true
	end
	self.SelectionChanged:Fire()
end

function TimelineEngine:ClearKeySelection()
	self.KeySelection = {}
	self.SelectionChanged:Fire()
end

function TimelineEngine:SelectAllKeys()
	if not self.Project then
		return
	end
	self.KeySelection = {}
	for _, track in ipairs(self.Project.Tracks) do
		for _, channel in pairs(track.Channels) do
			for _, key in ipairs(channel.Keys) do
				self.KeySelection[key.Id] = true
			end
		end
	end
	self.SelectionChanged:Fire()
end

function TimelineEngine:SelectedKeys(): { any }
	local out = {}
	if not self.Project then
		return out
	end
	for _, track in ipairs(self.Project.Tracks) do
		for channelName, channel in pairs(track.Channels) do
			for _, key in ipairs(channel.Keys) do
				if self.KeySelection[key.Id] then
					table.insert(out, {
						Track = track,
						TrackId = track.Id,
						Channel = channelName,
						Key = key,
						KeyId = key.Id,
					})
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.Key.Frame == b.Key.Frame then
			return a.KeyId < b.KeyId
		end
		return a.Key.Frame < b.Key.Frame
	end)
	return out
end

function TimelineEngine:GetKeySelectionCount(): number
	local count = 0
	for _ in pairs(self.KeySelection) do
		count += 1
	end
	return count
end

function TimelineEngine:SelectKeysInRange(fromFrame: number, toFrame: number, trackId: string?, additive: boolean?)
	if not additive then
		self.KeySelection = {}
	end
	local a, b = math.min(fromFrame, toFrame), math.max(fromFrame, toFrame)
	if self.Project then
		for _, track in ipairs(self.Project.Tracks) do
			if not trackId or track.Id == trackId then
				for _, channel in pairs(track.Channels) do
					for _, key in ipairs(channel.Keys) do
						if key.Frame >= a and key.Frame <= b then
							self.KeySelection[key.Id] = true
						end
					end
				end
			end
		end
	end
	self.SelectionChanged:Fire()
end

function TimelineEngine:DeleteSelectedKeys()
	local selected = self:SelectedKeys()
	if #selected == 0 then
		self:Notify("No keys selected", "warn")
		return
	end
	self:PushUndo("Delete Keys")
	for _, entry in ipairs(selected) do
		local channel = entry.Track.Channels[entry.Channel]
		for index = #channel.Keys, 1, -1 do
			if channel.Keys[index].Id == entry.KeyId then
				table.remove(channel.Keys, index)
				break
			end
		end
	end
	self.KeySelection = {}
	self:FireChanged()
	self:Notify(("Deleted %d key(s)"):format(#selected), "ok")
end

function TimelineEngine:MoveSelectedKeys(deltaFrames: number, noUndo: boolean?): number
	local selected = self:SelectedKeys()
	if #selected == 0 then
		return 0
	end
	if not noUndo then
		self:PushUndo("Move Keys")
	end
	local moving = {}
	for _, entry in ipairs(selected) do
		moving[entry.Key] = true
		entry.Key.Frame = math.max(0, entry.Key.Frame + deltaFrames)
	end
	for _, track in ipairs(self.Project.Tracks) do
		for _, channel in pairs(track.Channels) do
			table.sort(channel.Keys, function(a, b)
				return a.Frame < b.Frame
			end)
			local seen = {}
			for index = #channel.Keys, 1, -1 do
				local key = channel.Keys[index]
				local bucket = math.floor(key.Frame * 1000 + 0.5)
				if seen[bucket] then
					local otherIndex = seen[bucket]
					local other = channel.Keys[otherIndex]
					if moving[key] and not moving[other] then
						table.remove(channel.Keys, otherIndex)
						seen[bucket] = index > otherIndex and index - 1 or index
					else
						table.remove(channel.Keys, index)
					end
				else
					seen[bucket] = index
				end
			end
		end
	end
	self:FireChanged()
	return #selected
end

function TimelineEngine:SetKeyFrame(entry: any, frame: number, noUndo: boolean?): boolean
	if not entry or not entry.Key then
		return false
	end
	if not noUndo then
		self:PushUndo("Move Key")
	end
	entry.Key.Frame = math.max(0, tonumber(frame) or entry.Key.Frame)
	local channel = entry.Track.Channels[entry.Channel]
	table.sort(channel.Keys, function(a, b)
		return a.Frame < b.Frame
	end)
	self:FireChanged()
	return true
end

function TimelineEngine:SetKeyEasing(entries: { any }, easing: string, direction: string?)
	if #entries == 0 then
		return
	end
	self:PushUndo("Set Easing")
	for _, entry in ipairs(entries) do
		entry.Key.Easing = easing
		if direction then
			entry.Key.Direction = direction
		end
		if easing ~= "Bezier" then
			entry.Key.Bezier = nil
		end
	end
	self:FireChanged()
	self:EvaluateAtFrame(self.Frame)
end

function TimelineEngine:SetKeyBezier(entries: { any }, bezier: { number })
	if #entries == 0 then
		return
	end
	self:PushUndo("Set Bezier")
	for _, entry in ipairs(entries) do
		entry.Key.Easing = "Bezier"
		entry.Key.Bezier = { bezier[1], bezier[2], bezier[3], bezier[4] }
	end
	self:FireChanged()
	self:EvaluateAtFrame(self.Frame)
end

function TimelineEngine:SetKeyValue(entry: any, value: any, noUndo: boolean?): boolean
	if not entry or not entry.Key then
		return false
	end
	if not noUndo then
		self:PushUndo("Set Key Value")
	end
	entry.Key.Value = value
	self:FireChanged()
	return true
end

function TimelineEngine:CopySelectedKeys()
	local selected = self:SelectedKeys()
	if #selected == 0 then
		self:Notify("No keys selected", "warn")
		return
	end
	local anchor = math.huge
	for _, entry in ipairs(selected) do
		anchor = math.min(anchor, entry.Key.Frame)
	end
	local payload = { Anchor = anchor, Entries = {} }
	for _, entry in ipairs(selected) do
		table.insert(payload.Entries, {
			TrackId = entry.TrackId,
			Channel = entry.Channel,
			Frame = entry.Key.Frame,
			Value = ValueCodec.Decode(ValueCodec.Encode(entry.Key.Value)),
			Easing = entry.Key.Easing,
			Direction = entry.Key.Direction,
			Bezier = entry.Key.Bezier and { table.unpack(entry.Key.Bezier) } or nil,
			Data = entry.Key.Data and ValueCodec.Decode(ValueCodec.Encode(entry.Key.Data)) or nil,
		})
	end
	self.Clipboard = payload
	self:Notify(("Copied %d key(s)"):format(#selected), "ok")
end

function TimelineEngine:PasteKeys(frame: number?)
	local payload = self.Clipboard
	if not payload or #payload.Entries == 0 then
		self:Notify("Clipboard is empty", "warn")
		return
	end
	local targetFrame = frame or self.Frame
	local offset = targetFrame - (payload.Anchor or targetFrame)
	self:PushUndo("Paste Keys")
	self._suspendChanged = true
	self.KeySelection = {}
	local pasted = 0
	for _, item in ipairs(payload.Entries) do
		local track = self:GetTrack(item.TrackId)
		if track and track.Channels[item.Channel] then
			local key = self:AddKeyframe(track.Id, item.Channel, item.Frame + offset, item.Value, {
				Easing = item.Easing,
				Direction = item.Direction,
				Bezier = item.Bezier,
				Data = item.Data,
				NoSnap = true,
			})
			if key then
				self.KeySelection[key.Id] = true
				pasted += 1
			end
		end
	end
	self._suspendChanged = false
	self:FireChanged()
	self.SelectionChanged:Fire()
	self:Notify(("Pasted %d key(s)"):format(pasted), "ok")
end

function TimelineEngine:CutSelectedKeys()
	self:CopySelectedKeys()
	self:DeleteSelectedKeys()
end

-- =====================================================================
-- Markers, subtitles and helpers
-- =====================================================================
function TimelineEngine:AddMarker(name: string, frame: number?, value: string?): any?
	local track = self:AddSpecialTrack("Marker")
	if not track then
		return nil
	end
	local key = self:AddKeyframe(track.Id, "Events", frame or self.Frame, tostring(name or "Marker"), {
		Data = { Name = tostring(name or "Marker"), Value = value or "" },
	})
	self:FireChanged()
	return key
end

function TimelineEngine:RemoveMarker(keyId: string)
	for _, track in ipairs(self.Project and self.Project.Tracks or {}) do
		if track.Kind == "Marker" then
			self:RemoveKeyframe(track.Id, "Events", keyId)
		end
	end
end

function TimelineEngine:GetMarkers(): { any }
	local out = {}
	for _, track in ipairs(self.Project and self.Project.Tracks or {}) do
		if track.Kind == "Marker" then
			for _, key in ipairs(track.Channels.Events and track.Channels.Events.Keys or {}) do
				table.insert(out, { Key = key, Frame = key.Frame, Name = tostring(key.Value), Data = key.Data, TrackId = track.Id })
			end
		end
	end
	table.sort(out, function(a, b)
		return a.Frame < b.Frame
	end)
	return out
end

function TimelineEngine:AddSubtitle(text: string, frame: number?, durationFrames: number?): any?
	local track = self:AddSpecialTrack("Subtitle")
	if not track then
		return nil
	end
	local start = frame or self.Frame
	local key = self:AddKeyframe(track.Id, "Text", start, tostring(text or ""), {
		Data = { Align = "Center", Duration = durationFrames or 60 },
	})
	if durationFrames and durationFrames > 0 then
		self:AddKeyframe(track.Id, "Text", start + durationFrames, "", {
			Data = { Align = "Center" },
		})
	end
	self:FireChanged()
	return key
end

function TimelineEngine:GetSubtitleAtFrame(frame: number?): any?
	local at = frame or self.Frame
	local best = nil
	for _, track in ipairs(self.Project and self.Project.Tracks or {}) do
		if track.Kind == "Subtitle" and not track.Muted then
			local channel = track.Channels.Text
			if channel then
				for _, key in ipairs(channel.Keys) do
					if key.Frame <= at and (not best or key.Frame > best.Frame) then
						best = { Text = tostring(key.Value or ""), Frame = key.Frame, Key = key, Track = track, Data = key.Data }
					end
				end
			end
		end
	end
	if best and best.Text ~= "" then
		return best
	end
	return nil
end

function TimelineEngine:GetLastKeyFrame(): number
	return self.Project and ProjectSerializer.GetLastKeyFrame(self.Project) or 0
end

function TimelineEngine:GetDurationSeconds(): number
	if not self.Project then
		return 0
	end
	return self.Project.TotalFrames / math.max(1, self.Project.FPS)
end

function TimelineEngine:SetProjectPriority(name: string)
	self:SetPriority(name)
end
-- =====================================================================
-- Sampling
-- =====================================================================
local function isDiscreteValue(value: any): boolean
	local ty = typeof(value)
	return ty == "boolean" or ty == "string" or ty == "EnumItem"
end

function TimelineEngine:SampleChannel(track: any, channelName: string, frame: number): any
	local channel = track and track.Channels[channelName]
	if not channel or #channel.Keys == 0 then
		return nil
	end
	local keys = channel.Keys
	if isDiscreteValue(keys[1].Value) then
		local value = keys[1].Value
		for _, key in ipairs(keys) do
			if key.Frame <= frame + EPS then
				value = key.Value
			else
				break
			end
		end
		return value
	end
	local cyclic = self.Project and self.Project.LoopEnabled == true
	return Interpolation.SampleKeys(keys, frame, cyclic)
end

function TimelineEngine:SampleTrackPose(track: any, frame: number): { [string]: any }
	local pose = {}
	if not track then
		return pose
	end
	for _, channelName in ipairs(track.ChannelOrder or {}) do
		local value = self:SampleChannel(track, channelName, frame)
		if value ~= nil then
			pose[channelName] = value
		end
	end
	return pose
end

-- =====================================================================
-- Raw scene snapshots
-- =====================================================================
local function rawValue(instance: Instance, prop: string): any
	local ok, value = pcall(function()
		if prop == "CFrame" then
			if instance:IsA("Model") then
				return instance:GetPivot()
			elseif instance:IsA("BasePart") then
				return instance.CFrame
			end
		elseif prop == "Position" and instance:IsA("GuiObject") then
			local p = instance.Position
			return Vector3.new(p.X.Offset, p.Y.Offset, 0)
		elseif prop == "Size" and instance:IsA("GuiObject") then
			local s = instance.Size
			return Vector3.new(s.X.Offset, s.Y.Offset, 0)
		end
		return (instance :: any)[prop]
	end)
	if ok then
		return value
	end
	return nil
end

local function applyRawValue(instance: Instance, prop: string, value: any)
	if value == nil then
		return
	end
	pcall(function()
		if prop == "CFrame" then
			if instance:IsA("Model") then
				instance:PivotTo(value)
			elseif instance:IsA("BasePart") then
				instance.CFrame = value
			end
		elseif prop == "Position" and instance:IsA("GuiObject") then
			if typeof(value) == "Vector3" then
				instance.Position = UDim2.fromOffset(value.X, value.Y)
			else
				instance.Position = value
			end
		elseif prop == "Size" and instance:IsA("GuiObject") then
			if typeof(value) == "Vector3" then
				instance.Size = UDim2.fromOffset(value.X, value.Y)
			else
				instance.Size = value
			end
		elseif (prop == "Transparency" or prop == "Color") and instance:IsA("Trail") then
			if prop == "Transparency" then
				instance.Transparency = NumberSequence.new(value)
			else
				instance.Color = ColorSequence.new(value)
			end
		elseif prop == "Material" and type(value) == "string" then
			instance.Material = Enum.Material[value]
		else
			(instance :: any)[prop] = value
		end
	end)
end

function TimelineEngine:CaptureScene()
	self._scene = {
		Objects = {},
		Rigs = {},
		Camera = nil,
		Lighting = {},
	}
	if not self.Project then
		return
	end
	local camera = Workspace.CurrentCamera
	if camera then
		self._scene.Camera = {
			CFrame = camera.CFrame,
			FieldOfView = camera.FieldOfView,
		}
	end
	for _, track in ipairs(self.Project.Tracks) do
		local target = track.Target
		if track.Kind == "Lighting" then
			for _, channelName in ipairs(track.ChannelOrder or {}) do
				self._scene.Lighting[channelName] = rawValue(Lighting, channelName)
			end
		elseif target and target.Parent then
			if track.Kind == "Rig" then
				local rig = self:EnsureRig(target)
				if rig then
					local rigData = { Motors = {}, Bones = {}, Faces = {} }
					for name, joint in pairs(rig.Joints) do
						if joint.Motor then
							rigData.Motors[name] = { C0 = joint.Motor.C0, Transform = joint.Motor.Transform }
						end
					end
					for name, entry in pairs(rig.Bones) do
						if entry.Bone then
							rigData.Bones[name] = entry.Bone.Transform
						end
					end
					if rig.FaceControls then
						for _, control in ipairs(Constants.FACE_CONTROLS) do
							local ok, value = pcall(function()
								return (rig.FaceControls :: any)[control]
							end)
							if ok then
								rigData.Faces[control] = value
							end
						end
					end
					self._scene.Rigs[target] = rigData
				end
			else
				local props = {}
				for _, channelName in ipairs(track.ChannelOrder or {}) do
					props[channelName] = rawValue(target, channelName)
				end
				self._scene.Objects[target] = props
			end
		end
	end
end

function TimelineEngine:RestoreScene()
	local scene = self._scene
	if not scene then
		return
	end
	self._scene = nil
	for target, props in pairs(scene.Objects or {}) do
		if target and target.Parent then
			for prop, value in pairs(props) do
				applyRawValue(target, prop, value)
			end
		end
	end
	for target, rigData in pairs(scene.Rigs or {}) do
		if target and target.Parent then
			for name, data in pairs(rigData.Motors or {}) do
				local rig = self._rigCache[target]
				local joint = rig and rig.Joints[name]
				if joint and joint.Motor and joint.Motor.Parent then
					pcall(function()
						joint.Motor.C0 = data.C0
						joint.Motor.Transform = data.Transform
					end)
				end
			end
			for name, transform in pairs(rigData.Bones or {}) do
				local rig = self._rigCache[target]
				local entry = rig and rig.Bones[name]
				if entry and entry.Bone then
					pcall(function()
						entry.Bone.Transform = transform
					end)
				end
			end
			local rig = self._rigCache[target]
			if rig and rig.FaceControls then
				for control, value in pairs(rigData.Faces or {}) do
					pcall(function()
						(rig.FaceControls :: any)[control] = value
					end)
				end
			end
		end
	end
	if scene.Camera then
		local camera = Workspace.CurrentCamera
		if camera then
			pcall(function()
				camera.CFrame = scene.Camera.CFrame
				camera.FieldOfView = scene.Camera.FieldOfView
			end)
		end
	end
	for prop, value in pairs(scene.Lighting or {}) do
		applyRawValue(Lighting, prop, value)
	end
	self.CurrentSubtitle = nil
	self.CinemaState = { Letterbox = 0, Vignette = 0, Fade = 0 }
	self.SubtitleChanged:Fire(nil)
	self.CinemaChanged:Fire(self.CinemaState)
	self._lastSoundAction = {}
	self:StopAudio()
end

function TimelineEngine:RestoreCamera()
	if self._scene and self._scene.Camera then
		local camera = Workspace.CurrentCamera
		if camera then
			pcall(function()
				camera.CFrame = self._scene.Camera.CFrame
				camera.FieldOfView = self._scene.Camera.FieldOfView
			end)
		end
	end
end

-- =====================================================================
-- Property application
-- =====================================================================
function TimelineEngine:ApplyProperty(instance: Instance?, prop: string, value: any)
	if not instance or value == nil then
		return
	end
	if prop == "Action" or prop == "Events" or prop == "Text" then
		return
	end
	applyRawValue(instance, prop, value)
end

function TimelineEngine:_ApplyRig(track: any, frame: number)
	local rig = track.Target and self:EnsureRig(track.Target)
	if not rig then
		return
	end
	local pose = {}
	local faces = {}
	for _, channelName in ipairs(track.ChannelOrder or {}) do
		local value = self:SampleChannel(track, channelName, frame)
		if value ~= nil then
			if string.sub(channelName, 1, 5) == "Face/" then
				faces[string.sub(channelName, 6)] = value
			elseif typeof(value) == "CFrame" then
				pose[channelName] = value
			end
		end
	end
	if next(pose) ~= nil then
		RigController.ApplyPose(rig, pose, true)
	end
	if rig.FaceControls then
		for control, value in pairs(faces) do
			pcall(function()
				(rig.FaceControls :: any)[control] = value
			end)
		end
	end
end

function TimelineEngine:_ApplyPart(track: any, frame: number)
	local target = track.Target
	if not target or not target.Parent then
		return
	end
	for _, channelName in ipairs(track.ChannelOrder or {}) do
		local value = self:SampleChannel(track, channelName, frame)
		if value ~= nil then
			self:ApplyProperty(target, channelName, value)
		end
	end
end

function TimelineEngine:_ApplyCamera(track: any, frame: number)
	local cframe = self:SampleChannel(track, "CFrame", frame)
	local fov = self:SampleChannel(track, "FieldOfView", frame)
	self.CameraState = { CFrame = cframe, FieldOfView = fov }
	local camera = Workspace.CurrentCamera
	if camera and self:GetSetting("CameraPreview") ~= false then
		if typeof(cframe) == "CFrame" then
			pcall(function()
				camera.CFrame = cframe
			end)
		end
		if typeof(fov) == "number" then
			pcall(function()
				camera.FieldOfView = fov
			end)
		end
	end
end

function TimelineEngine:_ApplyLighting(track: any, frame: number)
	for _, channelName in ipairs(track.ChannelOrder or {}) do
		local value = self:SampleChannel(track, channelName, frame)
		if value ~= nil then
			applyRawValue(Lighting, channelName, value)
		end
	end
end

function TimelineEngine:_ApplyTerrain(track: any, frame: number)
	for _, channelName in ipairs(track.ChannelOrder or {}) do
		local value = self:SampleChannel(track, channelName, frame)
		if value ~= nil then
			applyRawValue(Workspace.Terrain, channelName, value)
		end
	end
end

function TimelineEngine:_ApplySound(track: any, frame: number)
	local target = track.Target
	if not target or not target:IsA("Sound") then
		return
	end
	local volume = self:SampleChannel(track, "Volume", frame)
	local speed = self:SampleChannel(track, "PlaybackSpeed", frame)
	if typeof(volume) == "number" then
		pcall(function()
			target.Volume = volume
		end)
	end
	if typeof(speed) == "number" then
		pcall(function()
			target.PlaybackSpeed = math.max(0.01, tonumber(speed) or 1)
		end)
	end
	local action = self:SampleChannel(track, "Action", frame)
	if action ~= nil then
		local actionKey = nil
		local channel = track.Channels.Action
		for _, key in ipairs(channel and channel.Keys or {}) do
			if key.Frame <= frame + EPS then
				actionKey = key
			end
		end
		local last = self._lastSoundAction[track.Id]
		if actionKey and last ~= actionKey.Id then
			self._lastSoundAction[track.Id] = actionKey.Id
			self:_RunSoundAction(track, tostring(action))
		end
	end
end

function TimelineEngine:_RunSoundAction(track: any, action: string)
	local target = track.Target
	if not target or not target:IsA("Sound") then
		return
	end
	if action == "Play" then
		self:PlaySoundPreview(track)
	elseif action == "Stop" then
		self:StopAudio()
	elseif action == "Pause" then
		for _, clone in ipairs(self._audioClones) do
			pcall(function()
				clone:Pause()
			end)
		end
	elseif action == "Resume" then
		for _, clone in ipairs(self._audioClones) do
			pcall(function()
				clone:Resume()
			end)
		end
	end
end

function TimelineEngine:_ApplyParticle(track: any, frame: number)
	local target = track.Target
	if not target or not target:IsA("ParticleEmitter") then
		return
	end
	local enabled = self:SampleChannel(track, "Enabled", frame)
	local rate = self:SampleChannel(track, "Rate", frame)
	if typeof(enabled) == "boolean" then
		pcall(function()
			target.Enabled = enabled
		end)
	end
	if typeof(rate) == "number" then
		pcall(function()
			target.Rate = rate
		end)
	end
	local action = self:SampleChannel(track, "Action", frame)
	if action ~= nil then
		local actionKey = nil
		for _, key in ipairs(track.Channels.Action and track.Channels.Action.Keys or {}) do
			if key.Frame <= frame + EPS then
				actionKey = key
			end
		end
		local lastKey = self._lastSoundAction[track.Id]
		if actionKey and lastKey ~= actionKey.Id then
			self._lastSoundAction[track.Id] = actionKey.Id
			if action == "Emit" then
				pcall(function()
					target:Emit(tonumber(actionKey.Data and actionKey.Data.Count) or 16)
				end)
			elseif action == "Clear" then
				pcall(function()
					target:Clear()
				end)
			end
		end
	end
end

function TimelineEngine:_ApplyGui(track: any, frame: number)
	local target = track.Target
	if not target or not target.Parent then
		return
	end
	for _, channelName in ipairs(track.ChannelOrder or {}) do
		local value = self:SampleChannel(track, channelName, frame)
		if value ~= nil then
			applyRawValue(target, channelName, value)
		end
	end
end

function TimelineEngine:_ApplyCinema(track: any, frame: number)
	local letterbox = self:SampleChannel(track, "Letterbox", frame) or 0
	local vignette = self:SampleChannel(track, "Vignette", frame) or 0
	local fade = self:SampleChannel(track, "Fade", frame) or 0
	local state = {
		Letterbox = math.clamp(tonumber(letterbox) or 0, 0, 1),
		Vignette = math.clamp(tonumber(vignette) or 0, 0, 1),
		Fade = math.clamp(tonumber(fade) or 0, 0, 1),
	}
	local previous = self.CinemaState or {}
	if math.abs((previous.Letterbox or 0) - state.Letterbox) > 0.001
		or math.abs((previous.Vignette or 0) - state.Vignette) > 0.001
		or math.abs((previous.Fade or 0) - state.Fade) > 0.001 then
		self.CinemaState = state
		self.CinemaChanged:Fire(state)
	end
end

function TimelineEngine:_ApplySubtitle(frame: number)
	local subtitle = self:GetSubtitleAtFrame(frame)
	local previousText = self.CurrentSubtitle and self.CurrentSubtitle.Text or nil
	local newText = subtitle and subtitle.Text or nil
	if previousText ~= newText then
		self.CurrentSubtitle = subtitle
		self.SubtitleChanged:Fire(subtitle)
	end
end

function TimelineEngine:EvaluateAtFrame(frame: number)
	if not self.Project then
		return
	end
	local at = math.clamp(tonumber(frame) or 0, 0, self.Project.TotalFrames)
	self.Frame = at
	for _, track in ipairs(self:ActiveTracks()) do
		if track.Kind == "Rig" then
			self:_ApplyRig(track, at)
		elseif track.Kind == "Part" then
			self:_ApplyPart(track, at)
		elseif track.Kind == "Camera" then
			self:_ApplyCamera(track, at)
		elseif track.Kind == "Lighting" then
			self:_ApplyLighting(track, at)
		elseif track.Kind == "Terrain" then
			self:_ApplyTerrain(track, at)
		elseif track.Kind == "Sound" then
			self:_ApplySound(track, at)
		elseif track.Kind == "Particle" then
			self:_ApplyParticle(track, at)
		elseif track.Kind == "GuiObject" then
			self:_ApplyGui(track, at)
		elseif track.Kind == "Cinema" then
			self:_ApplyCinema(track, at)
		elseif track.Kind == "Subtitle" then
			-- evaluated once below
		elseif track.Kind == "Marker" then
			-- markers fire during playback
		elseif track.Kind == "Group" then
			-- containers only
		else
			self:_ApplyPart(track, at)
		end
	end
	self:_ApplySubtitle(at)
end

-- =====================================================================
-- Audio preview
-- =====================================================================
function TimelineEngine:PlaySoundPreview(track: any)
	local sound = track and track.Target
	if not sound or not sound:IsA("Sound") then
		return
	end
	local previousActions = self._lastSoundAction
	self:StopAudio()
	self._lastSoundAction = previousActions
	local ok, clone = pcall(function()
		return sound:Clone()
	end)
	if not ok or not clone then
		return
	end
	clone.Name = "ExpanimatorPreview"
	clone.Looped = false
	local volume = self:SampleChannel(track, "Volume", self.Frame)
	local speed = self:SampleChannel(track, "PlaybackSpeed", self.Frame)
	if typeof(volume) == "number" then
		clone.Volume = volume
	end
	if typeof(speed) == "number" then
		clone.PlaybackSpeed = math.max(0.01, tonumber(speed) or 1)
	end
	local host = self.Ctx and self.Ctx.AudioHost
	if host and host:IsA("GuiObject") then
		clone.Parent = host
	else
		clone.Parent = sound.Parent
	end
	table.insert(self._audioClones, clone)
	pcall(function()
		clone:Play()
	end)
	task.delay(30, function()
		if clone and clone.Parent then
			pcall(function()
				clone:Destroy()
			end)
		end
	end)
end

function TimelineEngine:StopAudio(resetActions: boolean?)
	for _, clone in ipairs(self._audioClones) do
		if clone and clone.Parent then
			pcall(function()
				clone:Stop()
				clone:Destroy()
			end)
		end
	end
	self._audioClones = {}
	if resetActions ~= false then
		self._lastSoundAction = {}
	end
end

-- =====================================================================
-- Markers during playback
-- =====================================================================
function TimelineEngine:FireMarker(key: any, track: any)
	local name = tostring(key.Value or "Marker")
	local value = nil
	if type(key.Data) == "table" then
		name = tostring(key.Data.Name or name)
		value = key.Data.Value
	end
	self.MarkerFired:Fire(name, value, key, track)
	if self.Ctx and self.Ctx.OnMarker then
		pcall(self.Ctx.OnMarker, name, value, key)
	end
end

function TimelineEngine:_ProcessMarkers(fromFrame: number, toFrame: number)
	if toFrame <= fromFrame then
		return
	end
	for _, track in ipairs(self:ActiveTracks()) do
		if track.Kind == "Marker" then
			local channel = track.Channels.Events
			for _, key in ipairs(channel and channel.Keys or {}) do
				if key.Frame > fromFrame + EPS and key.Frame <= toFrame + EPS then
					self:FireMarker(key, track)
				end
			end
		end
	end
	self._lastMarkerFrame = toFrame
end

-- =====================================================================
-- Transport
-- =====================================================================
function TimelineEngine:SetFrame(frame: number)
	if not self.Project then
		self.Frame = math.max(0, tonumber(frame) or 0)
		self.FrameChanged:Fire(self.Frame)
		return
	end
	local at = math.clamp(tonumber(frame) or 0, 0, self.Project.TotalFrames)
	self.Frame = at
	self.Project.PlaybackFrame = at
	self:EvaluateAtFrame(at)
	self.FrameChanged:Fire(at)
end

function TimelineEngine:StepFrame(delta: number)
	local step = tonumber(delta) or 1
	if self:GetSetting("SnapKeys") then
		step = math.max(1, math.floor(step + 0.5))
	end
	self:SetFrame(self.Frame + step)
end

function TimelineEngine:SetSpeed(speed: number)
	if not self.Project then
		return
	end
	local value = tonumber(speed) or 1
	if math.abs(value) < 1e-4 then
		value = 1
	end
	self.Project.Speed = math.clamp(value, -4, 4)
	self:FireChanged()
end

function TimelineEngine:SetLoopEnabled(enabled: boolean)
	if self.Project then
		self.Project.LoopEnabled = enabled == true
		self:FireChanged()
	end
end

function TimelineEngine:SetLoopRange(loopIn: number, loopOut: number)
	if not self.Project then
		return
	end
	local a = math.clamp(tonumber(loopIn) or 0, 0, self.Project.TotalFrames)
	local b = math.clamp(tonumber(loopOut) or self.Project.TotalFrames, 0, self.Project.TotalFrames)
	if b < a then
		a, b = b, a
	end
	self.Project.LoopIn = a
	self.Project.LoopOut = b
	self:FireChanged()
end

function TimelineEngine:SetLoopIn(frame: number?)
	if self.Project then
		self:SetLoopRange(frame or self.Frame, self.Project.LoopOut)
	end
end

function TimelineEngine:SetLoopOut(frame: number?)
	if self.Project then
		self:SetLoopRange(self.Project.LoopIn, frame or self.Frame)
	end
end

-- Ripple editing: insert empty time at the playhead (or a given frame) and
-- move every later key, marker and subtitle. This is the timeline equivalent
-- of "insert frames" in a video editor and makes room for new action without
-- retiming the rest of a cutscene by hand.
function TimelineEngine:InsertTime(frames: number?, atFrame: number?): number
	if not self.Project then
		return 0
	end
	local count = math.max(1, math.floor(tonumber(frames) or 10))
	local at = math.clamp(math.floor((tonumber(atFrame) or self.Frame) + 0.5), 0, self.Project.TotalFrames)
	self:PushUndo("Insert Time")
	local project = self.Project
	project.TotalFrames += count
	if project.LoopIn >= at then
		project.LoopIn += count
	end
	if project.LoopOut >= at then
		project.LoopOut += count
	end
	project.LoopIn = math.clamp(project.LoopIn, 0, project.TotalFrames)
	project.LoopOut = math.clamp(project.LoopOut, project.LoopIn, project.TotalFrames)
	for _, track in ipairs(project.Tracks) do
		for _, channel in pairs(track.Channels) do
			for _, key in ipairs(channel.Keys) do
				if key.Frame >= at then
					key.Frame += count
				end
			end
		end
	end
	if self.Frame >= at then
		self.Frame = math.min(project.TotalFrames, self.Frame + count)
	end
	self.KeySelection = {}
	self:FireChanged()
	self:EvaluateAtFrame(self.Frame)
	self:Notify(("Inserted %d frame(s) at %d"):format(count, at), "ok")
	return count
end

-- Delete a span of time and close the gap. Keys inside the span are removed;
-- keys after it ripple left. Loop points follow the edit so previews stay
-- inside the new duration.
function TimelineEngine:RemoveTime(frames: number?, atFrame: number?): number
	if not self.Project then
		return 0
	end
	local project = self.Project
	local at = math.clamp(math.floor((tonumber(atFrame) or self.Frame) + 0.5), 0, project.TotalFrames)
	local count = math.min(project.TotalFrames - at, math.max(1, math.floor(tonumber(frames) or 10)))
	if count <= 0 then
		return 0
	end
	self:PushUndo("Remove Time")
	project.TotalFrames = math.max(1, project.TotalFrames - count)
	local function adjustLoop(value: number): number
		if value > at then
			return value - count
		end
		return value
	end
	project.LoopIn = math.clamp(adjustLoop(project.LoopIn), 0, project.TotalFrames)
	project.LoopOut = math.clamp(adjustLoop(project.LoopOut), project.LoopIn, project.TotalFrames)
	local removed = 0
	for _, track in ipairs(project.Tracks) do
		for _, channel in pairs(track.Channels) do
			for i = #channel.Keys, 1, -1 do
				local key = channel.Keys[i]
				if key.Frame >= at and key.Frame < at + count then
					table.remove(channel.Keys, i)
					removed += 1
				elseif key.Frame >= at + count then
					key.Frame -= count
				end
			end
			-- Ripple edits can collapse two keys onto the same frame. Keep the
			-- later one (it represents the most recent pose) and re-sort.
			local seen = {}
			for i = #channel.Keys, 1, -1 do
				local frameKey = math.floor(channel.Keys[i].Frame * 100 + 0.5)
				if seen[frameKey] then
					table.remove(channel.Keys, i)
				else
					seen[frameKey] = true
				end
			end
			table.sort(channel.Keys, function(a, b)
				return a.Frame < b.Frame
			end)
		end
	end
	if self.Frame >= at + count then
		self.Frame -= count
	elseif self.Frame >= at then
		self.Frame = at
	end
	self.Frame = math.clamp(self.Frame, 0, project.TotalFrames)
	self.KeySelection = {}
	self:FireChanged()
	self:EvaluateAtFrame(self.Frame)
	self:Notify(("Removed %d frame(s) and %d key(s)"):format(count, removed), "ok")
	return count
end

function TimelineEngine:IsPlaying(): boolean
	return self.Playing
end

function TimelineEngine:Play()
	if not self.Project then
		return
	end
	if self.Playing then
		return
	end
	local speed = self.Project.Speed or 1
	if speed > 0 and self.Frame >= self.Project.TotalFrames - EPS then
		self:SetFrame(self.Project.LoopEnabled and self.Project.LoopIn or 0)
	elseif speed < 0 and self.Frame <= EPS then
		self:SetFrame(self.Project.LoopEnabled and self.Project.LoopOut or self.Project.TotalFrames)
	end
	self.Playing = true
	self._lastSoundAction = {}
	self._lastMarkerFrame = self.Frame
	self._playToken += 1
	local token = self._playToken
	self.PlayStateChanged:Fire(true)
	task.spawn(function()
		while self.Playing and self._playToken == token do
			local dt = RunService.Heartbeat:Wait()
			if not self.Playing or self._playToken ~= token then
				break
			end
			-- Guard against long Studio hitches producing huge jumps.
			dt = math.clamp(dt, 0, 0.25)
			local project = self.Project
			if not project then
				break
			end
			local fps = math.max(1, project.FPS or Constants.DEFAULT_FPS)
			local currentSpeed = project.Speed or 1
			local from = self.Frame
			local to = from + dt * fps * currentSpeed
			local loopEnabled = project.LoopEnabled == true
			local loopIn = project.LoopIn or 0
			local loopOut = project.LoopOut or project.TotalFrames
			if loopOut <= loopIn then
				loopOut = project.TotalFrames
			end
			if loopEnabled then
				if currentSpeed > 0 and to > loopOut then
					local overflow = to - loopOut
					self:SetFrame(loopIn + overflow)
					self:_ProcessMarkers(from, loopOut)
					self:_ProcessMarkers(loopIn, self.Frame)
					continue
				elseif currentSpeed < 0 and to < loopIn then
					local overflow = loopIn - to
					self:SetFrame(loopOut - overflow)
					self:_ProcessMarkers(loopOut, from)
					self:_ProcessMarkers(self.Frame, loopIn)
					continue
				end
			else
				if currentSpeed > 0 and to >= project.TotalFrames then
					self:SetFrame(project.TotalFrames)
					self:_ProcessMarkers(from, project.TotalFrames)
					self:Pause()
					break
				elseif currentSpeed < 0 and to <= 0 then
					self:SetFrame(0)
					self:Pause()
					break
				end
			end
			self:SetFrame(to)
			self:_ProcessMarkers(from, to)
		end
	end)
end

function TimelineEngine:Pause()
	if not self.Playing then
		self.PlayStateChanged:Fire(false)
		return
	end
	self.Playing = false
	self._playToken += 1
	self:StopAudio()
	self.PlayStateChanged:Fire(false)
end

function TimelineEngine:Stop()
	self:Pause()
	self:SetFrame(0)
end

function TimelineEngine:TogglePlay()
	if self.Playing then
		self:Pause()
	else
		self:Play()
	end
end
-- =====================================================================
-- Watchers
-- =====================================================================
function TimelineEngine:RebuildWatchers()
	for _, connection in ipairs(self._watchers or {}) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	self._watchers = {}
	if not self.Project then
		return
	end
	for _, track in ipairs(self.Project.Tracks) do
		local target = track.Target
		if target and target.Parent then
			local ancestry = target.AncestryChanged:Connect(function()
				self:FireChanged()
			end)
			table.insert(self._watchers, ancestry)
			local ok, destroying = pcall(function()
				return target.Destroying
			end)
			if ok and destroying then
				local connection = destroying:Connect(function()
					self:Notify("A track target was destroyed: " .. target.Name, "warn")
					self:FireChanged()
				end)
				table.insert(self._watchers, connection)
			end
		end
	end
end

function TimelineEngine:Refresh()
	self:EvaluateAtFrame(self.Frame)
	self:FireChanged()
end

-- =====================================================================
-- Undo / redo
-- =====================================================================
function TimelineEngine:Snapshot(): any
	if not self.Project then
		return nil
	end
	local snapshot = ProjectSerializer.SerializeProject(self.Project)
	snapshot.Selection = {}
	for id in pairs(self.Selection) do
		table.insert(snapshot.Selection, id)
	end
	snapshot.Frame = self.Frame
	return snapshot
end

function TimelineEngine:Restore(snapshot: any)
	if not snapshot then
		return
	end
	local currentTargets = {}
	for _, track in ipairs(self.Project and self.Project.Tracks or {}) do
		if track.Target then
			currentTargets[track.Id] = track.Target
		end
	end
	local ok, project = pcall(function()
		return ProjectSerializer.DeserializeProject(snapshot)
	end)
	if not ok or not project then
		self:Notify("Could not restore snapshot", "error")
		return
	end
	for _, track in ipairs(project.Tracks or {}) do
		local known = currentTargets[track.Id]
		if known and known.Parent then
			track.Target = known
			track.TargetPath = ProjectSerializer.InstanceToPath(known)
		end
	end
	self:LoadProjectTable(project, true)
	if type(snapshot.Selection) == "table" then
		self.Selection = {}
		for _, id in ipairs(snapshot.Selection) do
			self.Selection[id] = true
		end
		self:_PruneSelection()
	end
	if tonumber(snapshot.Frame) then
		self:SetFrame(tonumber(snapshot.Frame) or 0)
	end
	self.SelectionChanged:Fire()
	self:FireChanged()
end

function TimelineEngine:PushUndo(label: string)
	if not self.Project then
		return
	end
	local snapshot = self:Snapshot()
	if snapshot then
		self.History:Push(label, snapshot)
	end
end

function TimelineEngine:Undo()
	local current = self:Snapshot()
	local previous, label = self.History:Undo(current)
	if previous then
		self:Restore(previous)
		self:Notify("Undo: " .. tostring(label), "ok")
	else
		self:Notify("Nothing to undo", "warn")
	end
end

function TimelineEngine:Redo()
	local current = self:Snapshot()
	local nextSnapshot, label = self.History:Redo(current)
	if nextSnapshot then
		self:Restore(nextSnapshot)
		self:Notify("Redo: " .. tostring(label), "ok")
	else
		self:Notify("Nothing to redo", "warn")
	end
end

-- =====================================================================
-- Current-value readers
-- =====================================================================
function TimelineEngine:ReadCurrentValue(track: any, channelName: string): any
	if not track then
		return nil
	end
	local target = track.Target
	local kind = track.Kind
	if kind == "Rig" and target then
		local rig = self:EnsureRig(target)
		if not rig then
			return nil
		end
		if rig.Joints[channelName] then
			return RigController.GetJointTransform(rig.Joints[channelName])
		elseif rig.Bones[channelName] then
			return RigController.GetBoneTransform(rig.Bones[channelName])
		elseif string.sub(channelName, 1, 5) == "Face/" and rig.FaceControls then
			local control = string.sub(channelName, 6)
			local ok, value = pcall(function()
				return (rig.FaceControls :: any)[control]
			end)
			if ok then
				if typeof(value) == "boolean" then
					return value and 1 or 0
				end
				return value
			end
		end
		return nil
	end
	if kind == "Marker" or kind == "Subtitle" or channelName == "Action" or channelName == "Events" or channelName == "Text" then
		return nil
	end
	if kind == "Lighting" then
		local ok, value = pcall(function()
			return (Lighting :: any)[channelName]
		end)
		return ok and value or nil
	end
	if kind == "Terrain" then
		local ok, value = pcall(function()
			return (workspace.Terrain :: any)[channelName]
		end)
		return ok and value or nil
	end
	if kind == "Camera" then
		local camera = workspace.CurrentCamera
		if not camera then
			return nil
		end
		if channelName == "CFrame" then
			return camera.CFrame
		elseif channelName == "FieldOfView" then
			return camera.FieldOfView
		end
		return nil
	end
	if not target or not target.Parent then
		return nil
	end
	local ok, value = pcall(function()
		if channelName == "CFrame" then
			if target:IsA("Model") then
				return target:GetPivot()
			end
			return target.CFrame
		end
		local raw = (target :: any)[channelName]
		if typeof(raw) == "EnumItem" then
			return raw.Name
		elseif typeof(raw) == "UDim2" then
			return Vector3.new(raw.X.Offset, raw.Y.Offset, 0)
		elseif typeof(raw) == "ColorSequence" then
			return raw.Keypoints[1].Value
		elseif typeof(raw) == "NumberSequence" then
			return raw.Keypoints[1].Value
		end
		return raw
	end)
	return ok and value or nil
end

-- =====================================================================
-- Keying
-- =====================================================================
function TimelineEngine:_UserKey(trackId: string, channelName: string, value: any): any?
	local track = self:GetTrack(trackId)
	local channel = track and track.Channels[channelName]
	if not channel then
		return nil
	end
	local frame = self:KeyFrameNow()
	-- A rig joint's first key after frame 0 also keys its rest pose at 0 so the
	-- move animates in instead of popping on playback.
	if track.Kind == "Rig" and frame > 0 and #channel.Keys == 0 and self.Settings.RestPoseHold ~= false then
		local isJoint = track.Target and self:EnsureRig(track.Target) and (self:EnsureRig(track.Target).Joints[channelName] or self:EnsureRig(track.Target).Bones[channelName])
		if isJoint and typeof(value) == "CFrame" then
			self:AddKeyframe(trackId, channelName, 0, CFrame.identity, {
				Easing = self.Settings.DefaultEasing or "Auto",
				Direction = self.Settings.DefaultDirection or "InOut",
				NoSnap = true,
			})
		end
	end
	return self:AddKeyframe(trackId, channelName, frame, value, {
		Easing = self.Settings.DefaultEasing or "Auto",
		Direction = self.Settings.DefaultDirection or "InOut",
	})
end

function TimelineEngine:KeyChannel(trackId: string, channelName: string, frame: number?): any?
	local track = self:GetTrack(trackId)
	if not track then
		return nil
	end
	local value = self:ReadCurrentValue(track, channelName)
	if value == nil then
		self:Notify("Cannot read a value for " .. tostring(channelName), "warn")
		return nil
	end
	self:PushUndo("Key Channel")
	return self:_UserKey(trackId, channelName, value)
end

function TimelineEngine:_KeyTrackInternal(track: any, frame: number, smartRig: boolean): number
	local count = 0
	for _, channelName in ipairs(track.ChannelOrder or {}) do
		if channelName ~= "Action" and channelName ~= "Events" and channelName ~= "Text" then
			local channel = track.Channels[channelName]
			local value = channel and self:ReadCurrentValue(track, channelName)
			local worth = value ~= nil
			if worth and smartRig and track.Kind == "Rig" and typeof(value) == "CFrame" then
				if #channel.Keys == 0 then
					local ax, ay, az = value:ToEulerAnglesXYZ()
					worth = value.Position.Magnitude > 1e-4 or math.abs(ax) + math.abs(ay) + math.abs(az) > 1e-4
				end
			end
			if worth then
				self:AddKeyframe(track.Id, channelName, frame, value, {
					Easing = self.Settings.DefaultEasing or "Auto",
					Direction = self.Settings.DefaultDirection or "InOut",
				})
				count += 1
			end
		end
	end
	return count
end

function TimelineEngine:KeyTrack(trackId: string, frame: number?): number
	local track = self:GetTrack(trackId)
	if not track then
		return 0
	end
	local f = frame or self:KeyFrameNow()
	self:PushUndo("Key Track")
	self._suspendChanged = true
	local count = self:_KeyTrackInternal(track, f, true)
	self._suspendChanged = false
	self:FireChanged()
	self:Notify(("Keyed %d channel(s) of %s at frame %d"):format(count, track.Name, math.floor(f + 0.5)), count > 0 and "ok" or "warn")
	return count
end

function TimelineEngine:KeyAllJoints(frame: number?): number
	if not self.Project then
		return 0
	end
	local f = frame or self:KeyFrameNow()
	self:PushUndo("Key All Joints")
	self._suspendChanged = true
	local count = 0
	for _, track in ipairs(self:ActiveTracks()) do
		if track.Kind == "Rig" and track.Target then
			local rig = self:EnsureRig(track.Target)
			if rig then
				for _, jointName in ipairs(rig.Order) do
					local value = self:ReadCurrentValue(track, jointName)
					if value ~= nil and track.Channels[jointName] then
						self:AddKeyframe(track.Id, jointName, f, value)
						count += 1
					end
				end
				for boneName in pairs(rig.Bones) do
					if not rig.Joints[boneName] and track.Channels[boneName] then
						local value = self:ReadCurrentValue(track, boneName)
						if value ~= nil then
							self:AddKeyframe(track.Id, boneName, f, value)
							count += 1
						end
					end
				end
			end
		end
	end
	self._suspendChanged = false
	self:FireChanged()
	self:Notify(("Keyed %d joint(s) at frame %d"):format(count, math.floor(f + 0.5)), "ok")
	return count
end

function TimelineEngine:CapturePose(frame: number?): number
	if not self.Project then
		return 0
	end
	local f = frame or self:KeyFrameNow()
	self:PushUndo("Capture Pose")
	self._suspendChanged = true
	local count = 0
	for _, track in ipairs(self:ActiveTracks()) do
		if track.Kind == "Rig" then
			count += self:_KeyTrackInternal(track, f, true)
		elseif track.Kind == "Marker" or track.Kind == "Subtitle" or track.Kind == "Cinema" then
			-- no readable scene values
		elseif track.Kind == "Sound" then
			for _, channelName in ipairs({ "Volume", "PlaybackSpeed" }) do
				local value = self:ReadCurrentValue(track, channelName)
				if value ~= nil then
					self:AddKeyframe(track.Id, channelName, f, value)
					count += 1
				end
			end
		else
			count += self:_KeyTrackInternal(track, f, false)
		end
	end
	self._suspendChanged = false
	self:FireChanged()
	self:Notify(("Captured %d channel(s) at frame %d"):format(count, math.floor(f + 0.5)), count > 0 and "ok" or "warn")
	return count
end

function TimelineEngine:KeyPose(frame: number?): number
	return self:KeyAllJoints(frame)
end

-- =====================================================================
-- KeyframeSequence import
-- =====================================================================
local POSE_STYLE_IMPORT = {
	Linear = "Linear",
	Constant = "Constant",
	Cubic = "Cubic",
	CubicV2 = "Cubic",
	Elastic = "Elastic",
	Bounce = "Bounce",
}

local function poseDirectionImport(name: string): string
	-- Roblox pose directions are inverted relative to TweenService.
	if name == "In" then
		return "Out"
	elseif name == "Out" then
		return "In"
	end
	return "InOut"
end

function TimelineEngine:ImportKeyframeSequence(sequence: KeyframeSequence, trackId: string): number
	local track = self:GetTrack(trackId)
	if not track or track.Kind ~= "Rig" or not track.Target then
		self:Notify("Pick a rig track first", "warn")
		return 0
	end
	local rig = self:EnsureRig(track.Target)
	if not rig then
		return 0
	end
	if not sequence or not sequence:IsA("KeyframeSequence") then
		self:Notify("Select a KeyframeSequence first", "warn")
		return 0
	end
	local jointByPart = {}
	for name, joint in pairs(rig.Joints) do
		if joint.Motor and joint.Motor.Part1 then
			jointByPart[joint.Motor.Part1.Name] = name
		end
		if joint.Motor and joint.Motor.Part0 and joint.Motor.Part0.Name == name then
			jointByPart[name] = name
		end
	end
	local fps = self.Project.FPS
	self:PushUndo("Import Animation")
	self._suspendChanged = true
	local count = 0
	local lastFrame = 0
	local unknown = {}

	for _, keyframe in ipairs(sequence:GetChildren()) do
		if keyframe:IsA("Keyframe") then
			local frame = math.floor(keyframe.Time * fps * 1000 + 0.5) / 1000
			lastFrame = math.max(lastFrame, frame)
			for _, pose in ipairs(keyframe:GetDescendants()) do
				if pose:IsA("Pose") and pose.Weight > 0 then
					local chain = {}
					local node = pose
					local guard = 0
					while node and not node:IsA("Keyframe") and guard < 64 do
						table.insert(chain, 1, node.Name)
						node = node.Parent
						guard += 1
					end
					local partName = chain[#chain]
					local jointName = jointByPart[partName]
					if not jointName then
						-- Some custom rigs name the pose after the joint.
						if rig.Joints[partName] then
							jointName = partName
						end
					end
					if jointName and track.Channels[jointName] then
						local style = POSE_STYLE_IMPORT[pose.EasingStyle.Name] or "Cubic"
						local direction = poseDirectionImport(pose.EasingDirection.Name)
						self:AddKeyframe(track.Id, jointName, frame, pose.CFrame, {
							Easing = style,
							Direction = direction,
						})
						count += 1
					elseif pose.Name ~= "HumanoidRootPart" then
						unknown[pose.Name] = true
					end
				elseif pose:IsA("NumberPose") then
					local parentName = pose.Parent and pose.Parent.Name or ""
					local channelName = "Face/" .. pose.Name
					if parentName == "FaceControls" or string.find(parentName, "Face", 1, true) then
						if track.Channels[channelName] then
							self:AddKeyframe(track.Id, channelName, frame, math.clamp(pose.Value, 0, 1), {
								Easing = "Linear",
								Direction = "Out",
							})
							count += 1
						end
					end
				end
			end
			for _, child in ipairs(keyframe:GetChildren()) do
				if child:IsA("KeyframeMarker") then
					local markerTrack = nil
					for _, candidate in ipairs(self.Project.Tracks) do
						if candidate.Kind == "Marker" then
							markerTrack = candidate
							break
						end
					end
					if not markerTrack then
						markerTrack = self:AddSpecialTrack("Marker")
					end
					if markerTrack then
						self:AddKeyframe(markerTrack.Id, "Events", frame, markerTrack.Name, {
							Data = { Name = child.Name, Value = tostring(child.Value) },
						})
					end
				end
			end
		end
	end
	self._suspendChanged = false
	if lastFrame > self.Project.TotalFrames then
		self.Project.TotalFrames = math.ceil(lastFrame)
		self.Project.LoopOut = self.Project.TotalFrames
	end
	pcall(function()
		self.Project.LoopEnabled = sequence.Loop
		self.Project.Priority = sequence.Priority
	end)
	self:FireChanged()
	self:EvaluateAtFrame(self.Frame)
	local skipped = Util.CountKeys(unknown)
	self:Notify(("Imported %d key(s) from %s%s"):format(count, sequence.Name, skipped > 0 and (" (" .. skipped .. " unknown pose(s) skipped)") or ""), count > 0 and "ok" or "warn")
	return count
end

-- =====================================================================
-- Editing operations
-- =====================================================================
function TimelineEngine:Breakdown(weight: number, onlyChannel: string?): number
	if not self.Project then
		return 0
	end
	local frame = self:KeyFrameNow()
	self:PushUndo("Breakdown")
	self._suspendChanged = true
	local count = 0
	for _, track in ipairs(self:ActiveTracks()) do
		for channelName, channel in pairs(track.Channels) do
			if (onlyChannel == nil or channelName == onlyChannel) and #channel.Keys > 0 and channelName ~= "Action" and channelName ~= "Events" then
				local prevKey, nextKey = nil, nil
				for _, key in ipairs(channel.Keys) do
					if key.Frame < frame - 0.01 then
						prevKey = key
					elseif key.Frame > frame + 0.01 and not nextKey then
						nextKey = key
					end
				end
				if prevKey and nextKey then
					local value = Interpolation.LerpValue(prevKey.Value, nextKey.Value, weight)
					self:AddKeyframe(track.Id, channelName, frame, value)
					count += 1
				end
			end
		end
	end
	self._suspendChanged = false
	self:EvaluateAtFrame(frame)
	self:FireChanged()
	if count == 0 then
		self:Notify("Breakdown needs a key before and after the playhead", "warn")
	else
		self:Notify(("Breakdown %d%% on %d channel(s)"):format(math.floor(weight * 100 + 0.5), count), "ok")
	end
	return count
end

function TimelineEngine:NudgeSelectedKeys(delta: number): number
	local selected = self:SelectedKeys()
	local step = tonumber(delta) or 0
	if #selected == 0 or step == 0 then
		return 0
	end
	self:PushUndo("Nudge Keys")
	local touched = {}
	for _, entry in ipairs(selected) do
		entry.Key.Frame = math.max(0, entry.Key.Frame + step)
		touched[entry.Track.Channels[entry.Channel]] = true
	end
	for channel in pairs(touched) do
		table.sort(channel.Keys, function(a, b)
			return a.Frame < b.Frame
		end)
	end
	self:FireChanged()
	self:EvaluateAtFrame(self.Frame)
	self:Notify(("Nudged %d key(s) by %+d frame(s)"):format(#selected, step), "ok")
	return #selected
end

function TimelineEngine:ScaleSelected(factor: number)
	local selected = self:SelectedKeys()
	if #selected < 2 then
		self:Notify("Select at least 2 keys to retime", "warn")
		return
	end
	self:PushUndo("Retime Keys")
	local anchor = math.huge
	for _, entry in ipairs(selected) do
		anchor = math.min(anchor, entry.Key.Frame)
	end
	local moving = {}
	for _, entry in ipairs(selected) do
		moving[entry.Key] = true
		entry.Key.Frame = math.max(0, math.floor(anchor + (entry.Key.Frame - anchor) * factor + 0.5))
	end
	for _, track in ipairs(self.Project.Tracks) do
		for _, channel in pairs(track.Channels) do
			local seen = {}
			for i = #channel.Keys, 1, -1 do
				local key = channel.Keys[i]
				local f = math.floor(key.Frame * 100 + 0.5)
				if seen[f] then
					if moving[key] then
						table.remove(channel.Keys, seen[f])
						seen[f] = i
					else
						table.remove(channel.Keys, i)
					end
				else
					seen[f] = i
				end
			end
			table.sort(channel.Keys, function(a, b)
				return a.Frame < b.Frame
			end)
		end
	end
	self:FireChanged()
	self:Notify(factor < 1 and "Keys sped up" or "Keys slowed down", "ok")
end

function TimelineEngine:MakeSeamlessLoop()
	local endFrame = self.Project.LoopEnabled and self.Project.LoopOut or ProjectSerializer.GetLastKeyFrame(self.Project)
	if endFrame <= 0 then
		self:Notify("Add keys first", "warn")
		return
	end
	self:PushUndo("Seamless Loop")
	self._suspendChanged = true
	local startFrame = math.huge
	local count = 0
	for _, track in ipairs(self.Project.Tracks) do
		for channelName, channel in pairs(track.Channels) do
			if #channel.Keys > 0 and channelName ~= "Events" and channelName ~= "Action" and channelName ~= "Text" then
				local first = channel.Keys[1]
				startFrame = math.min(startFrame, first.Frame)
				if first.Frame < endFrame - 0.5 then
					self:AddKeyframe(track.Id, channelName, endFrame, first.Value, {
						Easing = first.Easing,
						Direction = first.Direction,
						Bezier = first.Bezier,
					})
					count += 1
				end
			end
		end
	end
	self._suspendChanged = false
	if startFrame == math.huge then
		startFrame = 0
	end
	self.Project.LoopIn = math.floor(startFrame)
	self.Project.LoopOut = math.floor(endFrame)
	self.Project.LoopEnabled = true
	self:FireChanged()
	self:Notify(("Seamless loop %d to %d (%d channel(s) closed)"):format(self.Project.LoopIn, self.Project.LoopOut, count), "ok")
end

function TimelineEngine:SmoothAll()
	local selected = self:SelectedKeys()
	local list = {}
	if #selected > 0 then
		for _, entry in ipairs(selected) do
			table.insert(list, entry.Key)
		end
	else
		for _, track in ipairs(self.Project.Tracks) do
			for channelName, channel in pairs(track.Channels) do
				if channelName ~= "Events" and channelName ~= "Action" and channelName ~= "Text" then
					for _, key in ipairs(channel.Keys) do
						table.insert(list, key)
					end
				end
			end
		end
	end
	if #list == 0 then
		self:Notify("No keys", "warn")
		return
	end
	self:PushUndo("Smooth Keys")
	for _, key in ipairs(list) do
		key.Easing = "Auto"
		key.Bezier = nil
	end
	self:FireChanged()
	self:EvaluateAtFrame(self.Frame)
	self:Notify(("%d key(s) set to Auto Smooth"):format(#list), "ok")
end

function TimelineEngine:Split(atFrame: number)
	self:PushUndo("Split")
	self._suspendChanged = true
	local count = 0
	for _, entry in ipairs(self:SelectedKeys()) do
		if entry.Key.Frame < atFrame then
			local channel = entry.Track.Channels[entry.Channel]
			local nextKey = nil
			for _, key in ipairs(channel.Keys) do
				if key.Frame > entry.Key.Frame + 1e-6 and (not nextKey or key.Frame < nextKey.Frame) then
					nextKey = key
				end
			end
			if nextKey and atFrame < nextKey.Frame then
				local value = Interpolation.Evaluate(entry.Key, nextKey, atFrame)
				self:AddKeyframe(entry.TrackId, entry.Channel, atFrame, value, {
					Easing = entry.Key.Easing,
					Direction = entry.Key.Direction,
					Bezier = entry.Key.Bezier,
				})
				count += 1
			end
		end
	end
	self._suspendChanged = false
	self:FireChanged()
	self:Notify(("Split added %d key(s) at frame %d"):format(count, math.floor(atFrame + 0.5)), "ok")
end

function TimelineEngine:Fill(startFrame: number, endFrame: number)
	local selected = self:SelectedKeys()
	if #selected == 0 then
		self:Notify("Select keys first", "warn")
		return
	end
	self:PushUndo("Fill")
	self._suspendChanged = true
	local count = 0
	local channels = {}
	for _, entry in ipairs(selected) do
		local id = entry.TrackId .. "|" .. entry.Channel
		if not channels[id] then
			channels[id] = entry
		end
	end
	for _, entry in pairs(channels) do
		for f = math.floor(startFrame), math.floor(endFrame) do
			local value = self:SampleChannel(entry.Track, entry.Channel, f)
			if value ~= nil then
				self:AddKeyframe(entry.TrackId, entry.Channel, f, value, {
					Easing = "Linear",
					Direction = "InOut",
				})
				count += 1
			end
		end
	end
	self._suspendChanged = false
	self:FireChanged()
	self:Notify(("Filled %d key(s)"):format(count), "ok")
end

function TimelineEngine:Looper()
	local a, b = self.Project.LoopIn, self.Project.LoopOut
	local span = b - a
	if span <= 0 then
		self:Notify("Set a loop range first", "warn")
		return
	end
	self:PushUndo("Looper")
	self._suspendChanged = true
	local count = 0
	for _, track in ipairs(self:ActiveTracks()) do
		for channelName, channel in pairs(track.Channels) do
			local inRange = {}
			for _, key in ipairs(channel.Keys) do
				if key.Frame >= a and key.Frame <= b then
					table.insert(inRange, key)
				end
			end
			for _, key in ipairs(inRange) do
				if key.Frame + span <= self.Project.TotalFrames then
					local data = nil
					if key.Data then
						data = ValueCodec.Decode(ValueCodec.Encode(key.Data))
					end
					self:AddKeyframe(track.Id, channelName, key.Frame + span, key.Value, {
						Easing = key.Easing,
						Direction = key.Direction,
						Bezier = key.Bezier,
						Data = data,
					})
					count += 1
				end
			end
		end
	end
	self._suspendChanged = false
	self:FireChanged()
	self:Notify(("Looper appended %d key(s)"):format(count), "ok")
end

function TimelineEngine:MirrorPose()
	local selected = self:SelectedKeys()
	if #selected > 0 then
		self:PushUndo("Mirror Keys")
		self._suspendChanged = true
		local count = 0
		for _, entry in ipairs(selected) do
			if entry.Track.Kind == "Rig" and typeof(entry.Key.Value) == "CFrame" then
				local rig = self:EnsureRig(entry.Track.Target)
				local mirrorName = rig and rig.Mirror[entry.Channel]
				if mirrorName and entry.Track.Channels[mirrorName] then
					local source = entry.Track.Channels[entry.Channel]
					for i, key in ipairs(source.Keys) do
						if key.Id == entry.Key.Id then
							table.remove(source.Keys, i)
							break
						end
					end
					self:AddKeyframe(entry.TrackId, mirrorName, entry.Key.Frame, RigController.MirrorCFrame(entry.Key.Value), {
						Easing = entry.Key.Easing,
						Direction = entry.Key.Direction,
						Bezier = entry.Key.Bezier,
					})
					count += 1
				end
			end
		end
		self._suspendChanged = false
		self:FireChanged()
		self:Notify(("Mirrored %d key(s)"):format(count), "ok")
		return
	end
	-- No key selection: mirror the current pose of every rig track at the playhead.
	self:PushUndo("Mirror Pose")
	self._suspendChanged = true
	local frame = self:KeyFrameNow()
	local count = 0
	for _, track in ipairs(self:ActiveTracks()) do
		if track.Kind == "Rig" and track.Target then
			local rig = self:EnsureRig(track.Target)
			if rig then
				local pose = {}
				for name in pairs(rig.Mirror) do
					local value = self:ReadCurrentValue(track, name)
					if typeof(value) == "CFrame" then
						pose[name] = value
					end
				end
				for name, value in pairs(pose) do
					local mirrorName = rig.Mirror[name]
					if mirrorName then
						self:AddKeyframe(track.Id, mirrorName, frame, RigController.MirrorCFrame(value))
						count += 1
					end
				end
			end
		end
	end
	self._suspendChanged = false
	self:FireChanged()
	self:Notify(("Mirrored pose (%d joint(s))"):format(count), "ok")
end

function TimelineEngine:TimeStretch(factor: number, anchorFrame: number?)
	local anchor = anchorFrame or self.Project.LoopIn or 0
	self:PushUndo("Time Stretch")
	local selected = self:SelectedKeys()
	local targets = {}
	if #selected > 0 then
		for _, entry in ipairs(selected) do
			table.insert(targets, entry.Key)
		end
	else
		for _, track in ipairs(self.Project.Tracks) do
			for _, channel in pairs(track.Channels) do
				for _, key in ipairs(channel.Keys) do
					table.insert(targets, key)
				end
			end
		end
	end
	for _, key in ipairs(targets) do
		key.Frame = math.max(0, math.floor((anchor + (key.Frame - anchor) * factor) * 1000 + 0.5) / 1000)
	end
	for _, track in ipairs(self.Project.Tracks) do
		for _, channel in pairs(track.Channels) do
			table.sort(channel.Keys, function(a, b)
				return a.Frame < b.Frame
			end)
		end
	end
	self:FireChanged()
	self:Notify("Time stretched x" .. tostring(factor), "ok")
end

function TimelineEngine:Offset(deltaFrames: number)
	local selected = self:SelectedKeys()
	if #selected == 0 then
		return
	end
	self:PushUndo("Offset Keys")
	for _, entry in ipairs(selected) do
		entry.Key.Frame = math.max(0, entry.Key.Frame + deltaFrames)
	end
	for _, track in ipairs(self.Project.Tracks) do
		for _, channel in pairs(track.Channels) do
			table.sort(channel.Keys, function(a, b)
				return a.Frame < b.Frame
			end)
		end
	end
	self:FireChanged()
end

function TimelineEngine:Reverse(rangeA: number, rangeB: number)
	local selected = self:SelectedKeys()
	self:PushUndo("Reverse Keys")
	if #selected > 0 then
		for _, entry in ipairs(selected) do
			entry.Key.Frame = rangeA + (rangeB - entry.Key.Frame)
		end
	else
		for _, track in ipairs(self.Project.Tracks) do
			for _, channel in pairs(track.Channels) do
				for _, key in ipairs(channel.Keys) do
					if key.Frame >= rangeA and key.Frame <= rangeB then
						key.Frame = rangeA + (rangeB - key.Frame)
					end
				end
			end
		end
	end
	for _, track in ipairs(self.Project.Tracks) do
		for _, channel in pairs(track.Channels) do
			table.sort(channel.Keys, function(a, b)
				return a.Frame < b.Frame
			end)
		end
	end
	self:FireChanged()
end

function TimelineEngine:ApplyWiggle(config: any, frameA: number, frameB: number)
	local selected = self:SelectedKeys()
	if #selected == 0 then
		self:Notify("Select keys on the channels to wiggle", "warn")
		return
	end
	local seed = tonumber(config and config.Seed) or math.random(1, 100000)
	self:PushUndo("Apply Wiggle")
	self._suspendChanged = true
	local channels = {}
	for _, entry in ipairs(selected) do
		channels[entry.TrackId .. "|" .. entry.Channel] = entry
	end
	local count = 0
	for _, entry in pairs(channels) do
		for f = math.floor(frameA), math.floor(frameB) do
			local base = self:SampleChannel(entry.Track, entry.Channel, f)
			if base ~= nil then
				local timeSec = (f - frameA) / math.max(self.Project.FPS, 1)
				local ok, wiggled = pcall(function()
					return Interpolation.SampleWiggle(base, timeSec, seed, config)
				end)
				if ok and wiggled ~= nil then
					self:AddKeyframe(entry.TrackId, entry.Channel, f, wiggled, {
						Easing = "Linear",
						Direction = "InOut",
					})
					count += 1
				end
			end
		end
	end
	self._suspendChanged = false
	self:FireChanged()
	self:Notify(("Wiggle baked onto %d key(s)"):format(count), "ok")
end

function TimelineEngine:SetDynamicParent(trackId: string, targetInstance: Instance?, frameA: number, frameB: number)
	local track = self:GetTrack(trackId)
	if not track or not targetInstance or not track.Channels.CFrame then
		self:Notify("Pick a track with a CFrame channel and a parent object", "warn")
		return
	end
	local targetCF = Util.GetPivot(targetInstance)
	if not targetCF then
		self:Notify("Parent object has no CFrame", "warn")
		return
	end
	self:PushUndo("Set Dynamic Parent")
	local a, b = math.min(frameA, frameB), math.max(frameA, frameB)
	for _, key in ipairs(track.Channels.CFrame.Keys) do
		if key.Frame >= a and key.Frame <= b and typeof(key.Value) == "CFrame" then
			key.Data = key.Data or {}
			key.Data.ParentRel = ValueCodec.Encode(targetCF:Inverse() * key.Value)
		end
	end
	track.ParentBindings = track.ParentBindings or {}
	for i = #track.ParentBindings, 1, -1 do
		local binding = track.ParentBindings[i]
		if not (binding.FrameB < a or binding.FrameA > b) then
			table.remove(track.ParentBindings, i)
		end
	end
	table.insert(track.ParentBindings, {
		TargetPath = ProjectSerializer.InstanceToPath(targetInstance),
		Target = targetInstance,
		FrameA = a,
		FrameB = b,
	})
	self:FireChanged()
	self:Notify("Dynamic parent set on " .. track.Name, "ok")
end

function TimelineEngine:GroupTracks(trackIds: { string }): any?
	if #trackIds < 2 then
		self:Notify("Select keys on at least 2 tracks to group", "warn")
		return nil
	end
	self:PushUndo("Group Tracks")
	local group = {
		Id = Util.NewId("track"),
		Name = "Group",
		Kind = "Group",
		Category = "Group",
		Target = nil,
		Channels = {},
		ChannelOrder = {},
		ParentId = nil,
		Expanded = true,
		Solo = false,
		Muted = false,
		Locked = false,
		Color = Constants.TrackColor(#self.Project.Tracks + 1),
		Height = Constants.Theme.RowHeight,
	}
	local set = {}
	for _, id in ipairs(trackIds) do
		set[id] = true
	end
	local count = 0
	for _, track in ipairs(self.Project.Tracks) do
		if set[track.Id] and track.Kind ~= "Group" then
			track.ParentId = group.Id
			count += 1
		end
	end
	if count < 2 then
		self:Notify("Need at least 2 different tracks", "warn")
		return nil
	end
	table.insert(self.Project.Tracks, group)
	self:FireChanged()
	self:Notify(("Grouped %d tracks"):format(count), "ok")
	return group
end

function TimelineEngine:Group()
	local trackIds = {}
	local seen = {}
	for _, entry in ipairs(self:SelectedKeys()) do
		if not seen[entry.TrackId] then
			seen[entry.TrackId] = true
			table.insert(trackIds, entry.TrackId)
		end
	end
	return self:GroupTracks(trackIds)
end

function TimelineEngine:Ungroup()
	self:PushUndo("Ungroup")
	local groups = {}
	for _, track in ipairs(self.Project.Tracks) do
		if track.Kind == "Group" then
			table.insert(groups, track)
		end
	end
	if #groups == 0 then
		self:Notify("No groups to ungroup", "warn")
		return
	end
	for _, group in ipairs(groups) do
		for _, track in ipairs(self.Project.Tracks) do
			if track.ParentId == group.Id then
				track.ParentId = nil
			end
		end
	end
	for i = #self.Project.Tracks, 1, -1 do
		if self.Project.Tracks[i].Kind == "Group" then
			table.remove(self.Project.Tracks, i)
		end
	end
	self:FireChanged()
	self:Notify(("Ungrouped %d group(s)"):format(#groups), "ok")
end

function TimelineEngine:MoveTrack(trackId: string, delta: number): boolean
	local index = nil
	for i, track in ipairs(self.Project.Tracks) do
		if track.Id == trackId then
			index = i
			break
		end
	end
	if not index then
		return false
	end
	local target = math.clamp(index + delta, 1, #self.Project.Tracks)
	if target == index then
		return false
	end
	local track = table.remove(self.Project.Tracks, index)
	table.insert(self.Project.Tracks, target, track)
	self:FireChanged()
	return true
end

function TimelineEngine:DuplicateTrack(trackId: string): any?
	local track = self:GetTrack(trackId)
	if not track then
		return nil
	end
	local copy = ProjectSerializer.Clone({
		Name = track.Name .. " Copy",
		FPS = self.Project.FPS,
		TotalFrames = self.Project.TotalFrames,
		LoopEnabled = self.Project.LoopEnabled,
		LoopIn = self.Project.LoopIn,
		LoopOut = self.Project.LoopOut,
		Priority = self.Project.Priority,
		Tracks = { track },
	})
	if not copy or not copy.Tracks[1] then
		return nil
	end
	local newTrack = copy.Tracks[1]
	self:PushUndo("Duplicate Track")
	newTrack.Id = Util.NewId("track")
	newTrack.Name = track.Name .. " Copy"
	newTrack.Target = track.Target
	newTrack.TargetPath = track.TargetPath
	newTrack.Color = Constants.TrackColor(#self.Project.Tracks + 1)
	for _, channel in pairs(newTrack.Channels) do
		for _, key in ipairs(channel.Keys) do
			key.Id = Util.NewId("key")
		end
	end
	table.insert(self.Project.Tracks, newTrack)
	self:FireChanged()
	self:Notify("Duplicated " .. track.Name, "ok")
	return newTrack
end

-- =====================================================================
-- Stats / cleanup
-- =====================================================================
function TimelineEngine:GetStats(): any
	local tracks = 0
	local keys = 0
	if self.Project then
		tracks = #self.Project.Tracks
		keys = ProjectSerializer.CountKeys(self.Project)
	end
	return { Tracks = tracks, Keys = keys, Duration = self.Project and self.Project.TotalFrames or 0 }
end

function TimelineEngine:Cleanup()
	self:Pause()
	self:StopAudio()
	self:RestoreScene()
	for _, connection in pairs(self._watchers) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	self._watchers = {}
	if self._connection then
		pcall(function()
			self._connection:Disconnect()
		end)
		self._connection = nil
	end
	self._rigCache = {}
end

return TimelineEngine
