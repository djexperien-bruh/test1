-- Expanimator Studio — Exporter
-- Produces real Roblox animation objects (KeyframeSequence / CurveAnimation)
-- and standalone cutscene packages that include a self-contained runtime.

local ProjectSerializer = require(script.Parent.Parent.Data.ProjectSerializer)
local RuntimeSource = require(script.Parent.RuntimeSource)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local Exporter = {}
Exporter.__index = Exporter

local EXPORT_FOLDER = "ExpanimatorExports"
local CUTSCENE_FOLDER = "ExpanimatorCutscenes"
local EXPORT_ATTR = "ExpanimatorExport"

function Exporter.new(pluginRef: any, ctx: any, engine: any)
	local self = setmetatable({}, Exporter)
	self.Plugin = pluginRef
	self.Ctx = ctx
	self.Engine = engine
	return self
end

local function beginRecording(name: string): string?
	local ok, id = pcall(function()
		return ChangeHistoryService:TryBeginRecording(name, "Expanimator: " .. name)
	end)
	return ok and id or nil
end

local function finishRecording(id: string?, commit: boolean)
	if id then
		pcall(function()
			ChangeHistoryService:FinishRecording(id, commit and Enum.FinishRecordingOperation.Commit or Enum.FinishRecordingOperation.Cancel)
		end)
	else
		pcall(function()
			ChangeHistoryService:SetWaypoint("Expanimator: export")
		end)
	end
end

local function sanitizeName(name: string): string
	local clean = string.gsub(name or "Cutscene", "[^%w _%-%(%%)]", "")
	clean = string.trim(string.gsub(clean, "%s+", " "))
	if clean == "" then
		clean = "Cutscene"
	end
	return string.sub(clean, 1, 50)
end

function Exporter:Notify(message: string, kind: string?)
	if self.Ctx and self.Ctx.Notify then
		pcall(self.Ctx.Notify, message, kind)
	end
end

function Exporter:GetExportFolder(): Folder?
	local existing = ReplicatedStorage:FindFirstChild(EXPORT_FOLDER)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local id = beginRecording("Create export folder")
	local folder = Instance.new("Folder")
	folder.Name = EXPORT_FOLDER
	folder:SetAttribute(EXPORT_ATTR, true)
	folder.Parent = ReplicatedStorage
	finishRecording(id, true)
	return folder
end

function Exporter:GetCutsceneRoot(): Folder?
	local existing = ReplicatedStorage:FindFirstChild(CUTSCENE_FOLDER)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local id = beginRecording("Create cutscene folder")
	local folder = Instance.new("Folder")
	folder.Name = CUTSCENE_FOLDER
	folder.Parent = ReplicatedStorage
	finishRecording(id, true)
	return folder
end

-- =====================================================================
-- KeyframeSequence export
-- =====================================================================
local POSE_STYLE = {
	Linear = "Linear",
	Constant = "Constant",
	Cubic = "Cubic",
	Elastic = "Elastic",
	Bounce = "Bounce",
	Sine = "Cubic",
	Quad = "Cubic",
	Quart = "Cubic",
	Quint = "Cubic",
	Circular = "Cubic",
	Back = "Cubic",
	Auto = "Cubic",
	Bezier = "Cubic",
}

local function poseStyle(easing: string?): Enum.PoseEasingStyle
	return Enum.PoseEasingStyle[POSE_STYLE[easing or "Cubic"] or "Cubic"]
end

local function poseDirection(direction: string?): Enum.PoseEasingDirection
	-- Roblox Pose directions are inverted compared to TweenService.
	if direction == "In" then
		return Enum.PoseEasingDirection.Out
	elseif direction == "Out" then
		return Enum.PoseEasingDirection.In
	end
	return Enum.PoseEasingDirection.InOut
end

function Exporter:BuildPoseTree(rig: any): ({ [string]: string }, { [string]: any })
	local parentOf = {}
	local entries = {}
	for name, joint in pairs(rig.Joints) do
		entries[name] = { Kind = "Joint", Entry = joint }
		if joint.Part1 and joint.Part0 then
			parentOf[joint.Part1.Name] = joint.Part0.Name
		end
	end
	for name, bone in pairs(rig.Bones) do
		entries[name] = { Kind = "Bone", Entry = bone }
		if bone.Bone and bone.Bone.Parent then
			parentOf[bone.Bone.Name] = bone.Bone.Parent.Name
		end
	end
	return parentOf, entries
end

function Exporter:ExportKeyframeSequence(trackId: string): KeyframeSequence?
	if not self.Engine.Project then
		return nil
	end
	local track = self.Engine:GetTrack(trackId)
	if not track or track.Kind ~= "Rig" or not track.Target then
		self:Notify("Select a rig track to export an animation", "warn")
		return nil
	end
	local rig = self.Engine:EnsureRig(track.Target)
	if not rig then
		self:Notify("Could not discover that rig", "error")
		return nil
	end
	local parentOf, entries = self:BuildPoseTree(rig)
	local times = {}
	for _, channel in pairs(track.Channels) do
		for _, key in ipairs(channel.Keys) do
			times[math.floor(key.Frame * 1000 + 0.5)] = key.Frame
		end
	end
	local sorted = {}
	for _, frame in pairs(times) do
		table.insert(sorted, frame)
	end
	table.sort(sorted)
	if #sorted == 0 then
		self:Notify("That track has no keys", "warn")
		return nil
	end
	local folder = self:GetExportFolder()
	local recording = beginRecording("Export KeyframeSequence")
	local ok, sequence = pcall(function()
		local seq = Instance.new("KeyframeSequence")
		seq.Name = track.Name .. " Animation"
		pcall(function()
			seq.Loop = self.Engine.Project.LoopEnabled == true
			seq.Priority = self.Engine.Project.Priority
		end)
		local fps = math.max(1, self.Engine.Project.FPS)
		for _, frame in ipairs(sorted) do
			local keyframe = Instance.new("Keyframe")
			keyframe.Name = "Keyframe"
			keyframe.Time = frame / fps
			local poses = {}
			local function ensurePose(partName: string): Pose
				if poses[partName] then
					return poses[partName]
				end
				local pose = Instance.new("Pose")
				pose.Name = partName
				local parentName = parentOf[partName]
				if parentName and parentName ~= partName then
					pose.Parent = ensurePose(parentName)
				else
					pose.Parent = keyframe
				end
				poses[partName] = pose
				return pose
			end
			-- Always create a root pose so the hierarchy is valid.
			ensurePose("HumanoidRootPart")
			for channelName, channel in pairs(track.Channels) do
				local key = nil
				for _, candidate in ipairs(channel.Keys) do
					if math.abs(candidate.Frame - frame) <= 0.01 then
						key = candidate
						break
					end
				end
				if key and typeof(key.Value) == "CFrame" then
					local entry = entries[channelName]
					local partName = nil
					if entry and entry.Kind == "Joint" and entry.Entry.Part1 then
						partName = entry.Entry.Part1.Name
					elseif entry and entry.Kind == "Bone" and entry.Entry.Bone then
						partName = entry.Entry.Bone.Name
					end
					if partName then
						local pose = ensurePose(partName)
						pose.CFrame = key.Value
						pose.Weight = 1
						pcall(function()
							pose.EasingStyle = poseStyle(key.Easing)
							pose.EasingDirection = poseDirection(key.Direction)
						end)
					end
				end
			end
			for _, markerTrack in ipairs(self.Engine.Project.Tracks) do
				if markerTrack.Kind == "Marker" then
					for _, key in ipairs(markerTrack.Channels.Events and markerTrack.Channels.Events.Keys or {}) do
						if math.abs(key.Frame - frame) <= 0.01 then
							local marker = Instance.new("KeyframeMarker")
							marker.Name = tostring(key.Data and key.Data.Name or key.Value or "Marker")
							marker.Value = tostring(key.Data and key.Data.Value or "")
							marker.Parent = keyframe
						end
					end
				end
			end
			keyframe.Parent = seq
		end
		seq:SetAttribute(EXPORT_ATTR, true)
		seq.Parent = folder
		return seq
	end)
	finishRecording(recording, ok and sequence ~= nil)
	if ok and sequence then
		self:Notify("Exported " .. sequence.Name, "ok")
		return sequence
	end
	self:Notify("Animation export failed: " .. tostring(sequence), "error")
	return nil
end

-- =====================================================================
-- CurveAnimation export
-- =====================================================================
function Exporter:ExportCurveAnimation(trackId: string): CurveAnimation?
	if not self.Engine.Project then
		return nil
	end
	local track = self.Engine:GetTrack(trackId)
	if not track or track.Kind ~= "Part" then
		self:Notify("Curve export needs a Part track", "warn")
		return nil
	end
	local channel = track.Channels.CFrame
	if not channel or #channel.Keys == 0 then
		self:Notify("That track has no CFrame keys", "warn")
		return nil
	end
	local folder = self:GetExportFolder()
	local recording = beginRecording("Export CurveAnimation")
	local ok, curve = pcall(function()
		local animation = Instance.new("CurveAnimation")
		animation.Name = track.Name .. " Curve"
		local fps = math.max(1, self.Engine.Project.FPS)
		local axes = { "X", "Y", "Z" }
		local curves = {}
		for _, axis in ipairs(axes) do
			local floatCurve = Instance.new("FloatCurve")
			floatCurve.Name = axis
			floatCurve.Parent = animation
			curves[axis] = floatCurve
		end
		local rotationCurve = Instance.new("EulerRotationCurve")
		rotationCurve.Name = "Rotation"
		rotationCurve.Parent = animation
		for _, key in ipairs(channel.Keys) do
			if typeof(key.Value) == "CFrame" then
				local position = key.Value.Position
				local rx, ry, rz = key.Value:ToEulerAnglesXYZ()
				for axis, value in pairs({ X = position.X, Y = position.Y, Z = position.Z }) do
					local floatKey = Instance.new("Keyframe")
					floatKey.Name = "Keyframe"
					pcall(function()
						floatKey.Time = key.Frame / fps
						floatKey.Value = value
					end)
					floatKey.Parent = curves[axis]
				end
				local rotationKey = Instance.new("Keyframe")
				rotationKey.Name = "Keyframe"
				pcall(function()
					rotationKey.Time = key.Frame / fps
					rotationKey.Rotation = Vector3.new(rx, ry, rz)
				end)
				rotationKey.Parent = rotationCurve
			end
		end
		animation:SetAttribute(EXPORT_ATTR, true)
		animation.Parent = folder
		return animation
	end)
	finishRecording(recording, ok and curve ~= nil)
	if ok and curve then
		self:Notify("Exported " .. curve.Name, "ok")
		return curve
	end
	self:Notify("Curve export failed: " .. tostring(curve), "error")
	return nil
end

function Exporter:ExportAllAnimations(): number
	if not self.Engine.Project then
		return 0
	end
	local count = 0
	for _, track in ipairs(self.Engine.Project.Tracks) do
		if track.Kind == "Rig" then
			if self:ExportKeyframeSequence(track.Id) then
				count += 1
			end
		elseif track.Kind == "Part" then
			if self:ExportCurveAnimation(track.Id) then
				count += 1
			end
		end
	end
	self:Notify(("Exported %d animation(s)"):format(count), count > 0 and "ok" or "warn")
	return count
end

-- =====================================================================
-- Lua literal serializer for SceneData
-- =====================================================================
local function luaNumber(value: number): string
	if value ~= value or value == math.huge or value == -math.huge then
		return "0"
	end
	if value == math.floor(value) and math.abs(value) < 1e15 then
		return string.format("%d", value)
	end
	return string.format("%.17g", value)
end

local function luaString(value: string): string
	return string.format("%q", value)
end

local function luaValue(value: any, indent: number, depth: number): string
	if depth > 32 then
		return "nil"
	end
	local ty = typeof(value)
	if value == nil then
		return "nil"
	elseif ty == "number" then
		return luaNumber(value)
	elseif ty == "string" then
		return luaString(value)
	elseif ty == "boolean" then
		return value and "true" or "false"
	elseif ty == "Vector3" then
		return ("Vector3.new(%s, %s, %s)"):format(luaNumber(value.X), luaNumber(value.Y), luaNumber(value.Z))
	elseif ty == "Vector2" then
		return ("Vector2.new(%s, %s)"):format(luaNumber(value.X), luaNumber(value.Y))
	elseif ty == "Color3" then
		return ("Color3.new(%s, %s, %s)"):format(luaNumber(value.R), luaNumber(value.G), luaNumber(value.B))
	elseif ty == "CFrame" then
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = value:GetComponents()
		return ("CFrame.new(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)"):format(
			luaNumber(x), luaNumber(y), luaNumber(z),
			luaNumber(r00), luaNumber(r01), luaNumber(r02),
			luaNumber(r10), luaNumber(r11), luaNumber(r12),
			luaNumber(r20), luaNumber(r21), luaNumber(r22)
		)
	elseif ty == "UDim2" then
		return ("UDim2.new(%s, %s, %s, %s)"):format(
			luaNumber(value.X.Scale), luaNumber(value.X.Offset),
			luaNumber(value.Y.Scale), luaNumber(value.Y.Offset)
		)
	elseif ty == "EnumItem" then
		return tostring(value)
	elseif ty == "table" then
		local pad = string.rep("  ", indent)
		local childPad = string.rep("  ", indent + 1)
		local isArray = true
		local count = 0
		for key in pairs(value) do
			count += 1
			if type(key) ~= "number" or key ~= math.floor(key) or key < 1 then
				isArray = false
			end
		end
		if count == 0 then
			return "{}"
		end
		if isArray then
			local parts = {}
			for index = 1, count do
				table.insert(parts, childPad .. luaValue(value[index], indent + 1, depth + 1))
			end
			return "{\n" .. table.concat(parts, ",\n") .. ",\n" .. pad .. "}"
		end
		local keys = {}
		for key in pairs(value) do
			table.insert(keys, key)
		end
		table.sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)
		local parts = {}
		for _, key in ipairs(keys) do
			local keyText = type(key) == "string" and ("[" .. luaString(key) .. "]") or ("[" .. tostring(key) .. "]")
			table.insert(parts, childPad .. keyText .. " = " .. luaValue(value[key], indent + 1, depth + 1))
		end
		return "{\n" .. table.concat(parts, ",\n") .. ",\n" .. pad .. "}"
	end
	return "nil"
end

function Exporter:ProjectToRuntimeTable(project: any): any
	local out = {
		Name = project.Name,
		FPS = project.FPS,
		TotalFrames = project.TotalFrames,
		LoopEnabled = project.LoopEnabled == true,
		LoopIn = project.LoopIn,
		LoopOut = project.LoopOut,
		Priority = project.Priority and tostring(project.Priority) or "Action",
		Tracks = {},
	}
	for _, track in ipairs(project.Tracks) do
		local channels = {}
		for name, channel in pairs(track.Channels or {}) do
			local keys = {}
			for _, key in ipairs(channel.Keys or {}) do
				table.insert(keys, {
					Id = key.Id,
					Frame = key.Frame,
					Value = key.Value,
					Easing = key.Easing,
					Direction = key.Direction,
					Bezier = key.Bezier,
					Data = key.Data,
				})
			end
			channels[name] = { Keys = keys }
		end
		local bindings = nil
		if track.ParentBindings then
			bindings = {}
			for _, binding in ipairs(track.ParentBindings) do
				table.insert(bindings, {
					TargetPath = binding.TargetPath or ProjectSerializer.InstanceToPath(binding.Target),
					FrameA = binding.FrameA,
					FrameB = binding.FrameB,
				})
			end
		end
		table.insert(out.Tracks, {
			Id = track.Id,
			Name = track.Name,
			Kind = track.Kind,
			TargetPath = track.TargetPath or ProjectSerializer.InstanceToPath(track.Target),
			Muted = track.Muted == true,
			Solo = track.Solo == true,
			Channels = channels,
			ParentBindings = bindings,
		})
	end
	return out
end

function Exporter:ExportCutscene(name: string?): Folder?
	if not self.Engine.Project then
		self:Notify("There is no project to export", "warn")
		return nil
	end
	local root = self:GetCutsceneRoot()
	if not root then
		self:Notify("Could not create the cutscene folder", "error")
		return nil
	end
	local folderName = sanitizeName(name or self.Engine.Project.Name)
	local recording = beginRecording("Export Cutscene")
	local container
	local ok, folder = pcall(function()
		container = Instance.new("Folder")
		container.Name = folderName

		local sceneData = Instance.new("ModuleScript")
		sceneData.Name = "SceneData"
		sceneData.Source = "return " .. luaValue(self:ProjectToRuntimeTable(self.Engine.Project), 0, 0)
		sceneData.Parent = container

		local runtime = Instance.new("ModuleScript")
		runtime.Name = "RuntimePlayer"
		runtime.Source = RuntimeSource
		runtime.Parent = container

		local readme = Instance.new("StringValue")
		readme.Name = "README"
		readme.Value = "Expanimator cutscene. Require RuntimePlayer, create it with .new(), connect MarkerFired, then call :Play()."
		readme.Parent = container

		local playScript = Instance.new("Script")
		playScript.Name = "PlayCutscene"
		playScript.Source = "local RuntimePlayer = require(script.Parent.RuntimePlayer)\nlocal runtime = RuntimePlayer.new()\nruntime:Play()\n"
		playScript.Parent = container
		pcall(function()
			playScript.RunContext = Enum.RunContext.Server
		end)

		container:SetAttribute(EXPORT_ATTR, true)
		return container
	end)
	if ok and container then
		local existing = root:FindFirstChild(folderName)
		if existing then
			existing:Destroy()
		end
		container.Parent = root
	end
	finishRecording(recording, ok and folder ~= nil)
	if ok and folder then
		self:Notify("Cutscene exported to ReplicatedStorage." .. CUTSCENE_FOLDER .. "." .. folderName, "ok")
		return folder
	end
	if container then
		container:Destroy()
	end
	self:Notify("Cutscene export failed: " .. tostring(folder), "error")
	return nil
end

function Exporter:Preflight(): { string }
	local issues = {}
	local project = self.Engine.Project
	if not project then
		table.insert(issues, "No project is open.")
		return issues
	end
	if #project.Tracks == 0 then
		table.insert(issues, "The project has no tracks.")
	end
	local keyCount = ProjectSerializer.CountKeys(project)
	if keyCount == 0 then
		table.insert(issues, "The project has no keyframes.")
	end
	for _, track in ipairs(project.Tracks) do
		if track.Kind ~= "Marker" and track.Kind ~= "Cinema" and track.Kind ~= "Subtitle" and track.Kind ~= "Lighting" and track.Kind ~= "Terrain" and not track.Target then
			table.insert(issues, "Track '" .. track.Name .. "' has no target instance.")
		end
		if track.Kind == "Rig" and track.Target then
			local rig = self.Engine:EnsureRig(track.Target)
			if not rig or (next(rig.Joints) == nil and next(rig.Bones) == nil) then
				table.insert(issues, "Rig track '" .. track.Name .. "' has no joints or bones.")
			end
		end
	end
	if project.LoopEnabled and (project.LoopOut or 0) <= (project.LoopIn or 0) then
		table.insert(issues, "Loop range is empty.")
	end
	return issues
end

function Exporter:ExportToClipboard(): boolean
	local json = self.Engine:ExportJSON()
	if not json then
		self:Notify("Nothing to copy", "warn")
		return false
	end
	local ok = pcall(function()
		setclipboard(json)
	end)
	if ok then
		self:Notify("Project JSON copied to clipboard", "ok")
	else
		self:Notify("Clipboard is unavailable", "error")
	end
	return ok
end

function Exporter:GetExportStats(): any
	local folder = ReplicatedStorage:FindFirstChild(EXPORT_FOLDER)
	local cutscenes = ReplicatedStorage:FindFirstChild(CUTSCENE_FOLDER)
	return {
		Animations = folder and #folder:GetChildren() or 0,
		Cutscenes = cutscenes and #cutscenes:GetChildren() or 0,
		Issues = self:Preflight(),
	}
end

return Exporter
