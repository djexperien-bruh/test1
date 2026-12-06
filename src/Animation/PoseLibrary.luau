-- Expanimator Studio — PoseLibrary
-- Starter poses for R6/R15 plus user-saved poses stored in
-- ServerStorage/ExpanimatorPoses. Applying a pose can blend and mirror it.

local Constants = require(script.Parent.Parent.Core.Constants)
local Util = require(script.Parent.Parent.Core.Util)
local ValueCodec = require(script.Parent.Parent.Data.ValueCodec)
local RigController = require(script.Parent.RigController)

local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")

local PoseLibrary = {}
local Ctx = nil
local ROOT_NAME = "ExpanimatorPoses"

local function notify(message: string, kind: string?)
	if Ctx and Ctx.Notify then
		Ctx.Notify(message, kind)
	end
end

function PoseLibrary:Init(_pluginRef, ctx)
	Ctx = ctx
end

local function angles(x: number, y: number, z: number): CFrame
	return CFrame.Angles(math.rad(x), math.rad(y), math.rad(z))
end

local R6_POSES = {
	{
		Name = "T-Pose",
		RigType = "R6",
		Pose = {},
	},
	{
		Name = "Wave",
		RigType = "R6",
		Pose = {
			["Right Shoulder"] = angles(0, 0, -140),
			["Left Shoulder"] = angles(0, 0, 8),
			Neck = angles(0, 12, 0),
		},
	},
	{
		Name = "Run",
		RigType = "R6",
		Pose = {
			["Right Shoulder"] = angles(-55, 0, 0),
			["Left Shoulder"] = angles(55, 0, 0),
			["Right Hip"] = angles(40, 0, 0),
			["Left Hip"] = angles(-40, 0, 0),
			RootJoint = CFrame.new(0, 0.15, 0) * angles(0, 0, 4),
		},
	},
	{
		Name = "Sit",
		RigType = "R6",
		Pose = {
			["Right Hip"] = angles(-90, 0, 0),
			["Left Hip"] = angles(-90, 0, 0),
			["Right Shoulder"] = angles(-20, 0, 0),
			["Left Shoulder"] = angles(-20, 0, 0),
			RootJoint = CFrame.new(0, -1.4, 0),
		},
	},
	{
		Name = "Point",
		RigType = "R6",
		Pose = {
			["Right Shoulder"] = angles(-90, 0, 0),
			["Left Shoulder"] = angles(10, 0, 0),
			Neck = angles(0, -10, 0),
		},
	},
	{
		Name = "Dance",
		RigType = "R6",
		Pose = {
			["Right Shoulder"] = angles(-35, 0, -75),
			["Left Shoulder"] = angles(35, 0, 75),
			["Right Hip"] = angles(18, 0, 10),
			["Left Hip"] = angles(-18, 0, -10),
			RootJoint = angles(0, 0, 8),
		},
	},
}

local R15_POSES = {
	{
		Name = "T-Pose",
		RigType = "R15",
		Pose = {},
	},
	{
		Name = "Wave",
		RigType = "R15",
		Pose = {
			RightUpperArm = angles(0, 0, -145),
			RightLowerArm = angles(0, 0, -15),
			RightHand = angles(0, 0, -10),
			Neck = angles(0, 10, 0),
		},
	},
	{
		Name = "Run",
		RigType = "R15",
		Pose = {
			RightUpperArm = angles(-60, 0, 0),
			LeftUpperArm = angles(60, 0, 0),
			RightLowerArm = angles(-55, 0, 0),
			LeftLowerArm = angles(-55, 0, 0),
			RightUpperLeg = angles(45, 0, 0),
			LeftUpperLeg = angles(-45, 0, 0),
			RightLowerLeg = angles(-35, 0, 0),
			LeftLowerLeg = angles(-55, 0, 0),
			Root = CFrame.new(0, 0.2, 0) * angles(0, 0, 4),
		},
	},
	{
		Name = "Sit",
		RigType = "R15",
		Pose = {
			RightUpperLeg = angles(-90, 0, 0),
			LeftUpperLeg = angles(-90, 0, 0),
			RightLowerLeg = angles(90, 0, 0),
			LeftLowerLeg = angles(90, 0, 0),
			RightUpperArm = angles(-20, 0, 0),
			LeftUpperArm = angles(-20, 0, 0),
			Root = CFrame.new(0, -1.5, 0),
		},
	},
	{
		Name = "Point",
		RigType = "R15",
		Pose = {
			RightUpperArm = angles(-95, 0, 0),
			RightLowerArm = angles(-5, 0, 0),
			LeftUpperArm = angles(8, 0, 0),
			Neck = angles(0, -12, 0),
		},
	},
	{
		Name = "Dance",
		RigType = "R15",
		Pose = {
			RightUpperArm = angles(-40, 0, -70),
			LeftUpperArm = angles(40, 0, 70),
			RightLowerArm = angles(0, 0, -35),
			LeftLowerArm = angles(0, 0, 35),
			RightUpperLeg = angles(20, 0, 10),
			LeftUpperLeg = angles(-20, 0, -10),
			Root = angles(0, 0, 8),
		},
	},
}

function PoseLibrary.GetStarterPoses(rigType: string?): { any }
	return Util.DeepCopy(rigType == "R15" and R15_POSES or R6_POSES)
end

function PoseLibrary.CapturePose(rig: any): { [string]: CFrame }
	local pose = {}
	if not rig then
		return pose
	end
	for name, joint in pairs(rig.Joints) do
		if joint.Motor and joint.Motor.Parent then
			local ok, transform = pcall(function()
				return joint.Rest0:Inverse() * joint.Motor.C0
			end)
			if ok then
				pose[name] = transform
			end
		end
	end
	for name, bone in pairs(rig.Bones) do
		if not pose[name] then
			local ok, transform = pcall(function()
				return bone.Bone.Transform
			end)
			if ok then
				pose[name] = transform
			end
		end
	end
	return pose
end

function PoseLibrary.GetRoot(create: boolean?): Folder?
	local root = ServerStorage:FindFirstChild(ROOT_NAME)
	if root and root:IsA("Folder") then
		return root
	end
	if not create then
		return nil
	end
	root = Instance.new("Folder")
	root.Name = ROOT_NAME
	root.Parent = ServerStorage
	return root
end

function PoseLibrary.SaveCustomPose(name: string, rig: any): boolean
	if not name or name == "" then
		notify("Pose name cannot be empty", "warn")
		return false
	end
	local pose = PoseLibrary.CapturePose(rig)
	local encoded = {}
	for jointName, transform in pairs(pose) do
		encoded[jointName] = ValueCodec.Encode(transform)
	end
	local json = HttpService:JSONEncode({
		Name = name,
		RigType = rig and rig.RigType or "Custom",
		Pose = encoded,
	})
	local root = PoseLibrary.GetRoot(true)
	local folder = root:FindFirstChild(name)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = string.sub(name, 1, 50)
		folder.Parent = root
	end
	local data = folder:FindFirstChild("Data")
	if not data or not data:IsA("StringValue") then
		if data then
			data:Destroy()
		end
		data = Instance.new("StringValue")
		data.Name = "Data"
		data.Parent = folder
	end
	(data :: StringValue).Value = json
	folder:SetAttribute("RigType", rig and rig.RigType or "Custom")
	folder:SetAttribute("Updated", os.time())
	notify("Saved pose '" .. name .. "'", "ok")
	return true
end

function PoseLibrary.ListPoses(rigType: string?): { any }
	local out = {}
	for _, pose in ipairs(PoseLibrary.GetStarterPoses(rigType)) do
		table.insert(out, { Name = pose.Name, RigType = pose.RigType, IsCustom = false, Pose = pose.Pose })
	end
	local root = PoseLibrary.GetRoot(false)
	if root then
		for _, folder in ipairs(root:GetChildren()) do
			if folder:IsA("Folder") then
				local data = folder:FindFirstChild("Data")
				if data and data:IsA("StringValue") then
					local ok, decoded = pcall(function()
						return HttpService:JSONDecode(data.Value)
					end)
					if ok and type(decoded) == "table" then
						local pose = {}
						for jointName, value in pairs(decoded.Pose or {}) do
							local cf = ValueCodec.Decode(value)
							if typeof(cf) == "CFrame" then
								pose[jointName] = cf
							end
						end
						table.insert(out, {
							Name = decoded.Name or folder.Name,
							RigType = decoded.RigType or folder:GetAttribute("RigType") or "Custom",
							IsCustom = true,
							Pose = pose,
						})
					end
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.IsCustom ~= b.IsCustom then
			return a.IsCustom
		end
		return a.Name < b.Name
	end)
	return out
end

function PoseLibrary.LoadPose(name: string): { [string]: CFrame }?
	for _, pose in ipairs(PoseLibrary.ListPoses()) do
		if pose.Name == name then
			return pose.Pose
		end
	end
	return nil
end

function PoseLibrary.DeletePose(name: string): boolean
	local root = PoseLibrary.GetRoot(false)
	if not root then
		return false
	end
	local folder = root:FindFirstChild(name)
	if folder then
		folder:Destroy()
		notify("Deleted pose '" .. name .. "'", "ok")
		return true
	end
	return false
end

function PoseLibrary.ApplyPose(rig: any, pose: { [string]: CFrame }, opts: any?)
	if not rig or not pose then
		return 0
	end
	local options = opts or {}
	local blend = math.clamp(tonumber(options.Blend) or 1, 0, 1)
	local mirror = options.Mirror == true
	local only = options.OnlyLimbs
	local onlySet = nil
	if only then
		onlySet = {}
		for _, name in ipairs(only) do
			onlySet[name] = true
		end
	end
	local count = 0
	local result = {}
	for sourceName, targetTransform in pairs(pose) do
		local name = sourceName
		local transform = targetTransform
		if mirror then
			name = rig.Mirror[sourceName] or sourceName
			transform = RigController.MirrorCFrame(targetTransform)
		end
		if (not onlySet or onlySet[name] or onlySet[sourceName]) and (rig.Joints[name] or rig.Bones[name]) then
			local current = CFrame.identity
			if rig.Joints[name] then
				current = RigController.GetJointTransform(rig.Joints[name])
			elseif rig.Bones[name] then
				current = RigController.GetBoneTransform(rig.Bones[name])
			end
			result[name] = current:Lerp(transform, blend)
			count += 1
		end
	end
	RigController.ApplyPose(rig, result, true)
	return count
end

function PoseLibrary.BlendPose(rig: any, pose: { [string]: CFrame }, blend: number): number
	return PoseLibrary.ApplyPose(rig, pose, { Blend = blend })
end

function PoseLibrary:Cleanup()
	Ctx = nil
end

return PoseLibrary
