-- Expanimator Studio — ProjectSerializer
-- Converts live project tables to plain JSON-safe tables (and back), resolves
-- instance paths, migrates older ExpAnimator/Expanimator saves and validates
-- key data so a corrupt file can never crash the editor.

local ValueCodec = require(script.Parent.ValueCodec)
local Constants = require(script.Parent.Parent.Core.Constants)

local ProjectSerializer = {}

ProjectSerializer.FORMAT_VERSION = 2

local SERVICES = {
	Workspace = true,
	Lighting = true,
	ReplicatedStorage = true,
	ServerStorage = true,
	ServerScriptService = true,
	SoundService = true,
	StarterGui = true,
	StarterPack = true,
	StarterPlayer = true,
	Players = true,
	Chat = true,
	TextChatService = true,
	MaterialService = true,
	Teams = true,
}

local function serviceForName(name: string): Instance?
	local ok, service = pcall(function()
		return game:GetService(name)
	end)
	if ok and service then
		return service
	end
	local ok2, child = pcall(function()
		return game:FindFirstChild(name)
	end)
	return ok2 and child or nil
end

function ProjectSerializer.InstanceToPath(instance: Instance?): { string }?
	if not instance or instance == game then
		return nil
	end
	local path = {}
	local node = instance
	local guard = 0
	while node and node ~= game and guard < 128 do
		table.insert(path, 1, node.Name)
		node = node.Parent
		guard += 1
	end
	if #path == 0 then
		return nil
	end
	-- Replace the first segment with the canonical service name when possible.
	local first = path[1]
	local service = serviceForName(first)
	if service then
		local canonical = service.Name
		path[1] = canonical
		if #path >= 2 and path[2] == canonical then
			table.remove(path, 2)
		end
	end
	return path
end

function ProjectSerializer.PathToInstance(path: { string }?): Instance?
	if type(path) ~= "table" or #path == 0 then
		return nil
	end
	local root = nil
	local firstName = path[1]
	if SERVICES[firstName] or serviceForName(firstName) then
		root = serviceForName(firstName)
	end
	if not root then
		local ok, child = pcall(function()
			return game:FindFirstChild(firstName)
		end)
		root = ok and child or nil
	end
	if not root then
		return nil
	end
	local node = root
	for i = 2, #path do
		local ok, child = pcall(function()
			return node:FindFirstChild(path[i])
		end)
		if not ok or not child then
			return nil
		end
		node = child
	end
	return node
end

local function encodeKey(key: any): any
	local out = {
		Id = key.Id,
		Frame = tonumber(key.Frame) or 0,
		Value = ValueCodec.Encode(key.Value),
		Easing = key.Easing or "Auto",
		Direction = key.Direction or "InOut",
	}
	if key.Bezier then
		if type(key.Bezier) == "table" and key.Bezier[1] then
			out.Bezier = {
				tonumber(key.Bezier[1]) or 0,
				tonumber(key.Bezier[2]) or 0,
				tonumber(key.Bezier[3]) or 1,
				tonumber(key.Bezier[4]) or 1,
			}
		elseif type(key.Bezier) == "table" then
			-- v2.0 saved tangent objects; preserve them as opaque encoded data.
			out.BezierData = ValueCodec.Encode(key.Bezier)
		end
	end
	if key.Data and next(key.Data) ~= nil then
		out.Data = ValueCodec.Encode(key.Data)
	end
	return out
end

local function decodeKey(data: any): any
	if type(data) ~= "table" then
		return nil
	end
	local key = {
		Id = type(data.Id) == "string" and data.Id or nil,
		Frame = tonumber(data.Frame) or 0,
		Value = ValueCodec.Decode(data.Value),
		Easing = type(data.Easing) == "string" and data.Easing or "Auto",
		Direction = type(data.Direction) == "string" and data.Direction or "InOut",
	}
	if type(data.Bezier) == "table" and #data.Bezier >= 4 then
		key.Bezier = {
			tonumber(data.Bezier[1]) or 0,
			tonumber(data.Bezier[2]) or 0,
			tonumber(data.Bezier[3]) or 1,
			tonumber(data.Bezier[4]) or 1,
		}
	end
	if data.Data ~= nil then
		local decoded = ValueCodec.Decode(data.Data)
		if type(decoded) == "table" then
			key.Data = decoded
		end
	end
	return key
end

local function encodeChannel(channel: any): any
	local keys = {}
	for _, key in ipairs(channel.Keys or {}) do
		table.insert(keys, encodeKey(key))
	end
	return { Name = channel.Name, Keys = keys }
end

local function decodeChannel(data: any): any
	local channel = { Name = type(data.Name) == "string" and data.Name or "Channel", Keys = {} }
	local keyList = type(data.Keys) == "table" and data.Keys or {}
	for _, keyData in ipairs(keyList) do
		local key = decodeKey(keyData)
		if key and key.Value ~= nil then
			table.insert(channel.Keys, key)
		end
	end
	table.sort(channel.Keys, function(a, b)
		return a.Frame < b.Frame
	end)
	return channel
end

local function encodeColor(color: Color3?): { number }?
	if not color then
		return nil
	end
	return { color.R, color.G, color.B }
end

local function decodeColor(data: any): Color3?
	if type(data) ~= "table" or #data < 3 then
		return nil
	end
	return Color3.new(tonumber(data[1]) or 0, tonumber(data[2]) or 0, tonumber(data[3]) or 0)
end

function ProjectSerializer.SerializeProject(project: any): any
	local out = {
		Format = ProjectSerializer.FORMAT_VERSION,
		Version = project.Version or ProjectSerializer.FORMAT_VERSION,
		Name = project.Name or "Untitled",
		FPS = tonumber(project.FPS) or Constants.DEFAULT_FPS,
		TotalFrames = tonumber(project.TotalFrames) or Constants.DEFAULT_TOTAL_FRAMES,
		LoopEnabled = project.LoopEnabled == true,
		LoopIn = tonumber(project.LoopIn) or 0,
		LoopOut = tonumber(project.LoopOut) or (tonumber(project.TotalFrames) or Constants.DEFAULT_TOTAL_FRAMES),
		PlaybackFrame = tonumber(project.PlaybackFrame) or 0,
		Speed = tonumber(project.Speed) or 1,
		Priority = project.Priority and tostring(project.Priority) or "Action",
		CreatedAt = project.CreatedAt,
		UpdatedAt = project.UpdatedAt,
		Description = project.Description,
		Tracks = {},
	}
	for _, track in ipairs(project.Tracks or {}) do
		local channels = {}
		for name, channel in pairs(track.Channels or {}) do
			channels[name] = encodeChannel(channel)
		end
		local bindings = nil
		if track.ParentBindings then
			bindings = {}
			for _, binding in ipairs(track.ParentBindings) do
				table.insert(bindings, {
					TargetPath = binding.TargetPath,
					FrameA = binding.FrameA,
					FrameB = binding.FrameB,
				})
			end
		end
		table.insert(out.Tracks, {
			Id = track.Id,
			Name = track.Name,
			Kind = track.Kind,
			Category = track.Category,
			TargetPath = track.TargetPath or ProjectSerializer.InstanceToPath(track.Target),
			Color = encodeColor(track.Color),
			Height = track.Height,
			ParentId = track.ParentId,
			Expanded = track.Expanded == true,
			Solo = track.Solo == true,
			Muted = track.Muted == true,
			Locked = track.Locked == true,
			ChannelOrder = track.ChannelOrder,
			Channels = channels,
			ParentBindings = bindings,
			Meta = track.Meta and ValueCodec.Encode(track.Meta) or nil,
		})
	end
	return out
end

local function findUniqueByName(name: string, kind: string): Instance?
	if name == "" then
		return nil
	end
	local matches = {}
	local ok = pcall(function()
		for _, descendant in ipairs(workspace:GetDescendants()) do
			if descendant.Name == name then
				if kind ~= "Rig" or descendant:IsA("Model") then
					table.insert(matches, descendant)
					if #matches > 1 then
						return
					end
				end
			end
		end
	end)
	if ok and #matches == 1 then
		return matches[1]
	end
	return nil
end

function ProjectSerializer.DeserializeProject(data: any): any?
	if type(data) ~= "table" then
		return nil
	end
	local project = {
		Version = ProjectSerializer.FORMAT_VERSION,
		Name = type(data.Name) == "string" and data.Name or "Untitled",
		FPS = math.clamp(tonumber(data.FPS) or Constants.DEFAULT_FPS, 1, 240),
		TotalFrames = math.max(1, math.floor(tonumber(data.TotalFrames) or Constants.DEFAULT_TOTAL_FRAMES)),
		LoopEnabled = data.LoopEnabled == true,
		LoopIn = math.max(0, tonumber(data.LoopIn) or 0),
		LoopOut = math.max(0, tonumber(data.LoopOut) or tonumber(data.TotalFrames) or Constants.DEFAULT_TOTAL_FRAMES),
		PlaybackFrame = math.max(0, tonumber(data.PlaybackFrame) or 0),
		Playing = false,
		Speed = tonumber(data.Speed) or 1,
		Priority = Constants.PriorityEnum(type(data.Priority) == "string" and data.Priority or nil),
		CreatedAt = data.CreatedAt,
		UpdatedAt = data.UpdatedAt,
		Description = data.Description,
		Tracks = {},
	}
	if project.LoopOut < project.LoopIn then
		project.LoopOut = project.TotalFrames
	end

	local trackIndex = 0
	for _, trackData in ipairs(data.Tracks or {}) do
		if type(trackData) == "table" then
			trackIndex += 1
			local kind = type(trackData.Kind) == "string" and trackData.Kind or "Part"
			local target = nil
			if type(trackData.TargetPath) == "table" then
				target = ProjectSerializer.PathToInstance(trackData.TargetPath)
			end
			local name = type(trackData.Name) == "string" and trackData.Name or ("Track " .. tostring(trackIndex))
			if not target and kind ~= "Group" and kind ~= "Marker" and kind ~= "Subtitle" and kind ~= "Cinema" and kind ~= "Lighting" and kind ~= "Terrain" then
				target = findUniqueByName(name, kind)
			end
			local channels = {}
			for channelName, channelData in pairs(trackData.Channels or {}) do
				if type(channelData) == "table" then
					local channel = decodeChannel(channelData)
					channel.Name = channelName
					channels[channelName] = channel
				end
			end
			local bindings = nil
			if type(trackData.ParentBindings) == "table" then
				bindings = {}
				for _, bindingData in ipairs(trackData.ParentBindings) do
					if type(bindingData) == "table" then
						local bindingTarget = ProjectSerializer.PathToInstance(bindingData.TargetPath)
						table.insert(bindings, {
							TargetPath = bindingData.TargetPath,
							Target = bindingTarget,
							FrameA = tonumber(bindingData.FrameA) or 0,
							FrameB = tonumber(bindingData.FrameB) or project.TotalFrames,
						})
					end
				end
			end
			local channelOrder = trackData.ChannelOrder
			if type(channelOrder) ~= "table" then
				channelOrder = {}
				for channelName in pairs(channels) do
					table.insert(channelOrder, channelName)
				end
				table.sort(channelOrder)
			end
			local meta = nil
			if trackData.Meta ~= nil then
				local decoded = ValueCodec.Decode(trackData.Meta)
				if type(decoded) == "table" then
					meta = decoded
				end
			end
			table.insert(project.Tracks, {
				Id = type(trackData.Id) == "string" and trackData.Id or ("track_" .. tostring(trackIndex) .. "_" .. tostring(math.random(1000, 9999))),
				Name = name,
				Kind = kind,
				Category = type(trackData.Category) == "string" and trackData.Category or Constants.KindInfo(kind).Category,
				Target = target,
				TargetPath = trackData.TargetPath or ProjectSerializer.InstanceToPath(target),
				Channels = channels,
				ChannelOrder = channelOrder,
				ParentBindings = bindings,
				ParentId = trackData.ParentId,
				Expanded = trackData.Expanded == true,
				Solo = trackData.Solo == true,
				Muted = (trackData.Muted or trackData.Mute) == true,
				Locked = trackData.Locked == true,
				Color = decodeColor(trackData.Color) or Constants.TrackColor(trackIndex),
				Height = trackData.Height,
				Meta = meta,
			})
		end
	end
	return project
end

function ProjectSerializer.ToJSON(project: any): string?
	local HttpService = game:GetService("HttpService")
	local ok, json = pcall(function()
		return HttpService:JSONEncode(ProjectSerializer.SerializeProject(project))
	end)
	return ok and json or nil
end

function ProjectSerializer.FromJSON(json: string): any?
	local HttpService = game:GetService("HttpService")
	local ok, data = pcall(function()
		return HttpService:JSONDecode(json)
	end)
	if not ok then
		return nil
	end
	return ProjectSerializer.DeserializeProject(data)
end

function ProjectSerializer.Clone(project: any): any?
	local ok, data = pcall(function()
		return ProjectSerializer.SerializeProject(project)
	end)
	if not ok then
		return nil
	end
	local ok2, clone = pcall(function()
		return ProjectSerializer.DeserializeProject(data)
	end)
	if not ok2 then
		return nil
	end
	return clone
end

function ProjectSerializer.CountKeys(project: any): number
	local n = 0
	for _, track in ipairs(project and project.Tracks or {}) do
		for _, channel in pairs(track.Channels or {}) do
			n += #(channel.Keys or {})
		end
	end
	return n
end

function ProjectSerializer.TrackKeyCount(track: any): number
	local n = 0
	for _, channel in pairs(track.Channels or {}) do
		n += #(channel.Keys or {})
	end
	return n
end

function ProjectSerializer.GetLastKeyFrame(project: any): number
	local last = 0
	for _, track in ipairs(project and project.Tracks or {}) do
		for _, channel in pairs(track.Channels or {}) do
			local keys = channel.Keys
			if keys and #keys > 0 then
				last = math.max(last, keys[#keys].Frame)
			end
		end
	end
	return last
end

function ProjectSerializer.Sanitize(project: any): any
	if not project then
		return project
	end
	project.FPS = math.clamp(tonumber(project.FPS) or Constants.DEFAULT_FPS, 1, 240)
	project.TotalFrames = math.max(1, math.floor(tonumber(project.TotalFrames) or Constants.DEFAULT_TOTAL_FRAMES))
	project.LoopIn = math.clamp(tonumber(project.LoopIn) or 0, 0, project.TotalFrames)
	project.LoopOut = math.clamp(tonumber(project.LoopOut) or project.TotalFrames, project.LoopIn, project.TotalFrames)
	project.Speed = math.clamp(tonumber(project.Speed) or 1, -4, 4)
	if project.Speed == 0 then
		project.Speed = 1
	end
	for _, track in ipairs(project.Tracks or {}) do
		track.ChannelOrder = track.ChannelOrder or {}
		local known = {}
		for _, name in ipairs(track.ChannelOrder) do
			known[name] = true
		end
		for name, channel in pairs(track.Channels or {}) do
			channel.Name = name
			channel.Keys = channel.Keys or {}
			for _, key in ipairs(channel.Keys) do
				key.Frame = math.max(0, tonumber(key.Frame) or 0)
				if not key.Id then
					key.Id = "key_" .. tostring(math.random(100000, 999999))
				end
			end
			table.sort(channel.Keys, function(a, b)
				return a.Frame < b.Frame
			end)
			if not known[name] then
				table.insert(track.ChannelOrder, name)
				known[name] = true
			end
		end
	end
	return project
end

return ProjectSerializer
