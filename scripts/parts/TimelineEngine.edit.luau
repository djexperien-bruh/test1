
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
function TimelineEngine:Breakdown(weight: number, onlyChannel: string?, onlyTrackId: string?): number
    if not self.Project then
        return 0
    end
    local frame = self:KeyFrameNow()
    self:PushUndo("Breakdown")
    self._suspendChanged = true
    local count = 0
    local tracks = if onlyTrackId then { self:GetTrack(onlyTrackId) } else self:ActiveTracks()
    for _, track in ipairs(tracks) do
        if track then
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
    local step = tonumber(delta) or 0
    if #self:SelectedKeys() == 0 or step == 0 then
        return 0
    end
    -- Reuse the regular move path so collisions cannot create ambiguous duplicate
    -- timestamps inside a channel.
    local count = self:MoveSelectedKeys(step)
    self:EvaluateAtFrame(self.Frame)
    self:Notify(("Nudged %d key(s) by %+d frame(s)"):format(count, step), "ok")
    return count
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
