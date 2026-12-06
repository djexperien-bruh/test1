-- Expanimator Studio — RigController
-- Discovers R6/R15/custom/skinned rigs, applies poses through the edit-mode
-- C0 driver (Motor6D.C0 = Rest0 * Transform), supports mirroring and two-bone IK.
--
-- Important Roblox behaviour:
--   * In Studio Edit Mode Motor6D.Transform does NOT move parts; C0 does.
--   * At runtime/exported animations only Motor6D.Transform is used.
--   * Bone.Transform works in both contexts.

local RigController = {}
local Ctx = nil
local REST_ATTR = "ExpanimatorRestC0"

local function notify(message: string, kind: string?)
	if Ctx and Ctx.Notify then
		Ctx.Notify(message, kind)
	end
end

function RigController:Init(_pluginRef, ctx)
	Ctx = ctx
end

local function mirrorName(name: string): string?
	local swapped = name:gsub("Left", "Right")
	if swapped == name then
		swapped = name:gsub("Right", "Left")
	end
	if swapped == name then
		-- Common suffixes used by custom rigs: _L / _R, .L / .R, L_ / R_
		swapped = name:gsub("_L$", "_R")
		if swapped == name then
			swapped = name:gsub("_R$", "_L")
		end
		if swapped == name then
			swapped = name:gsub("%.L$", ".R")
		end
		if swapped == name then
			swapped = name:gsub("%.R$", ".L")
		end
	end
	return swapped ~= name and swapped or nil
end

local function uniqueName(map: { [string]: any }, base: string): string
	if not map[base] then
		return base
	end
	local i = 2
	while map[base .. "#" .. i] do
		i += 1
	end
	return base .. "#" .. i
end

-- =====================================================================
-- Discovery
-- =====================================================================
function RigController.DiscoverRig(model: Instance?): any
	if not model or not model:IsA("Model") then
		return nil
	end
	local rig = {
		Model = model,
		RigType = "Custom",
		Joints = {},
		Bones = {},
		FaceControls = nil,
		Order = {},
		Mirror = {},
		Humanoid = model:FindFirstChildOfClass("Humanoid"),
	}
	if rig.Humanoid then
		rig.RigType = rig.Humanoid.RigType == Enum.HumanoidRigType.R15 and "R15" or "R6"
	end

	local hasBones = false
	local motorCount = 0
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("Motor6D") then
			motorCount += 1
			local motor = descendant
			local rest0 = motor.C0
			local ok, stored = pcall(function()
				return motor:GetAttribute(REST_ATTR)
			end)
			if ok and typeof(stored) == "CFrame" then
				rest0 = stored
			else
				pcall(function()
					motor:SetAttribute(REST_ATTR, motor.C0)
				end)
			end
			local key = uniqueName(rig.Joints, motor.Name)
			rig.Joints[key] = {
				Name = key,
				Motor = motor,
				Part0 = motor.Part0,
				Part1 = motor.Part1,
				Rest0 = rest0,
				Rest1 = motor.C1,
				Kind = "Motor6D",
			}
		elseif descendant:IsA("Bone") then
			hasBones = true
			local key = uniqueName(rig.Bones, descendant.Name)
			rig.Bones[key] = { Name = key, Bone = descendant }
		end
	end
	if hasBones then
		rig.RigType = "Skinned"
	elseif motorCount > 0 and not rig.Humanoid then
		rig.RigType = "Custom"
	end

	-- FaceControls can be a child of the model or of the Head.
	local face = model:FindFirstChild("FaceControls")
	if not face then
		local head = model:FindFirstChild("Head")
		if head then
			face = head:FindFirstChild("FaceControls")
		end
	end
	rig.FaceControls = face

	for name in pairs(rig.Joints) do
		local counterpart = mirrorName(name)
		if counterpart and rig.Joints[counterpart] then
			rig.Mirror[name] = counterpart
			rig.Mirror[counterpart] = name
		end
	end
	for name in pairs(rig.Bones) do
		local counterpart = mirrorName(name)
		if counterpart and rig.Bones[counterpart] then
			rig.Mirror[name] = counterpart
			rig.Mirror[counterpart] = name
		end
	end

	-- Topological order: parents before children, based on Part0/Part1.
	local visited = {}
	local order = {}
	local function visit(name: string, depth: number)
		if visited[name] or depth > 64 then
			return
		end
		visited[name] = true
		local joint = rig.Joints[name]
		if joint and joint.Part0 then
			for parentName, parentJoint in pairs(rig.Joints) do
				if parentJoint.Part1 == joint.Part0 then
					visit(parentName, depth + 1)
				end
			end
		end
		table.insert(order, name)
	end
	for name in pairs(rig.Joints) do
		visit(name, 0)
	end
	for name in pairs(rig.Bones) do
		if not visited[name] then
			table.insert(order, name)
		end
	end
	rig.Order = order
	return rig
end

-- =====================================================================
-- Pose application
-- =====================================================================
function RigController.ApplyPose(rig: any, poseMap: { [string]: CFrame }, editMode: boolean?)
	if not rig or not poseMap then
		return
	end
	for name, transform in pairs(poseMap) do
		local joint = rig.Joints[name]
		if joint and joint.Motor and joint.Motor.Parent then
			if editMode ~= false then
				pcall(function()
					joint.Motor.C0 = joint.Rest0 * transform
				end)
			else
				pcall(function()
					joint.Motor.Transform = transform
				end)
			end
		end
		local boneEntry = rig.Bones[name]
		if boneEntry and boneEntry.Bone then
			pcall(function()
				boneEntry.Bone.Transform = transform
			end)
		end
	end
end

function RigController.ResetPose(rig: any)
	if not rig then
		return
	end
	for _, joint in pairs(rig.Joints) do
		if joint.Motor and joint.Motor.Parent then
			pcall(function()
				joint.Motor.C0 = joint.Rest0
				joint.Motor.Transform = CFrame.identity
			end)
		end
	end
	for _, entry in pairs(rig.Bones) do
		if entry.Bone then
			pcall(function()
				entry.Bone.Transform = CFrame.identity
			end)
		end
	end
end

function RigController.GetJointWorldPivot(jointEntry: any): CFrame
	if not jointEntry or not jointEntry.Motor or not jointEntry.Motor.Part0 then
		return CFrame.identity
	end
	local motor = jointEntry.Motor
	local ok, pivot = pcall(function()
		return motor.Part0.CFrame * motor.C0
	end)
	return ok and pivot or CFrame.identity
end

function RigController.GetRestPivot(jointEntry: any): CFrame
	if not jointEntry or not jointEntry.Motor or not jointEntry.Motor.Part0 then
		return CFrame.identity
	end
	local ok, pivot = pcall(function()
		return jointEntry.Motor.Part0.CFrame * jointEntry.Rest0
	end)
	return ok and pivot or CFrame.identity
end

function RigController.ComputeJointTransformFromWorld(jointEntry: any, desiredPart1World: CFrame): CFrame
	if not jointEntry or not jointEntry.Motor or not jointEntry.Motor.Part0 then
		return CFrame.identity
	end
	local ok, transform = pcall(function()
		return (jointEntry.Motor.Part0.CFrame * jointEntry.Rest0):Inverse() * desiredPart1World * jointEntry.Motor.C1
	end)
	return ok and transform or CFrame.identity
end

function RigController.ComputeJointTransformFromPivot(jointEntry: any, desiredPivot: CFrame): CFrame
	if not jointEntry or not jointEntry.Motor or not jointEntry.Motor.Part0 then
		return CFrame.identity
	end
	local ok, transform = pcall(function()
		return (jointEntry.Motor.Part0.CFrame * jointEntry.Rest0):Inverse() * desiredPivot
	end)
	return ok and transform or CFrame.identity
end

function RigController.GetJointTransform(jointEntry: any): CFrame
	if not jointEntry or not jointEntry.Motor then
		return CFrame.identity
	end
	local ok, transform = pcall(function()
		return jointEntry.Rest0:Inverse() * jointEntry.Motor.C0
	end)
	return ok and transform or CFrame.identity
end

function RigController.GetBoneTransform(boneEntry: any): CFrame
	if not boneEntry or not boneEntry.Bone then
		return CFrame.identity
	end
	local ok, transform = pcall(function()
		return boneEntry.Bone.Transform
	end)
	return ok and transform or CFrame.identity
end

function RigController.GetBoneWorldCF(boneEntry: any): CFrame
	if not boneEntry or not boneEntry.Bone then
		return CFrame.identity
	end
	local ok, cf = pcall(function()
		return boneEntry.Bone.TransformedWorldCFrame
	end)
	if ok then
		return cf
	end
	pcall(function()
		cf = boneEntry.Bone.WorldCFrame
	end)
	return cf or CFrame.identity
end

-- =====================================================================
-- Picking helpers
-- =====================================================================
function RigController.FindJointForPart(rig: any, part: Instance?): string?
	if not rig or not part then
		return nil
	end
	for name, joint in pairs(rig.Joints) do
		if joint.Motor and joint.Motor.Part1 == part then
			return name
		end
	end
	return nil
end

function RigController.FindRigModel(inst: Instance?): Model?
	if not inst then
		return nil
	end
	local node = inst
	while node and node ~= game and node ~= workspace do
		if node:IsA("Model") and (node:FindFirstChildOfClass("Humanoid") or node:FindFirstChildOfClass("AnimationController")) then
			return node
		end
		node = node.Parent
	end
	local found = nil
	node = inst
	while node and node ~= game and node ~= workspace do
		if node:IsA("Model") then
			local ok, has = pcall(function()
				for _, descendant in ipairs(node:GetDescendants()) do
					if descendant:IsA("Motor6D") or descendant:IsA("Bone") then
						return true
					end
				end
				return false
			end)
			if ok and has then
				found = node
			end
		end
		node = node.Parent
	end
	return found
end

function RigController.FindJointForInstance(rig: any, inst: Instance?, hitPos: Vector3?): string?
	if not rig or not inst then
		return nil
	end
	if inst:IsA("Motor6D") and rig.Joints[inst.Name] then
		return inst.Name
	end
	if inst:IsA("Bone") and rig.Bones[inst.Name] then
		return inst.Name
	end
	if not inst:IsA("BasePart") then
		return nil
	end

	-- Skinned mesh: nearest bone to the click.
	if hitPos and next(rig.Bones) ~= nil then
		local best, bestDistance = nil, math.huge
		for name, entry in pairs(rig.Bones) do
			local cf = RigController.GetBoneWorldCF(entry)
			local distance = (cf.Position - hitPos).Magnitude
			if distance < bestDistance then
				best, bestDistance = name, distance
			end
		end
		if best and not RigController.FindJointForPart(rig, inst) then
			return best
		end
	end

	local direct = RigController.FindJointForPart(rig, inst)
	if direct then
		return direct
	end

	-- Follow welds (accessories, props) up to four hops.
	local seen = { [inst] = true }
	local frontier = { inst }
	for _ = 1, 4 do
		local nextFrontier = {}
		for _, part in ipairs(frontier) do
			local ok, joints = pcall(function()
				return part:GetJoints()
			end)
			if ok and joints then
				for _, joint in ipairs(joints) do
					local other = nil
					pcall(function()
						other = (joint.Part0 == part) and joint.Part1 or joint.Part0
					end)
					if other and not seen[other] and other:IsA("BasePart") then
						seen[other] = true
						local name = RigController.FindJointForPart(rig, other)
						if name then
							return name
						end
						table.insert(nextFrontier, other)
					end
				end
			end
		end
		frontier = nextFrontier
	end
	return nil
end

-- =====================================================================
-- Mirroring
-- =====================================================================
function RigController.MirrorCFrame(cf: CFrame): CFrame
	local p = cf.Position
	local rx, ry, rz
	local ok = pcall(function()
		rx, ry, rz = cf:ToEulerAnglesXYZ()
	end)
	if not ok then
		rx, ry, rz = 0, 0, 0
	end
	return CFrame.new(-p.X, p.Y, p.Z) * CFrame.fromEulerAnglesXYZ(rx, -ry, -rz)
end

-- =====================================================================
-- Two-bone IK
-- =====================================================================
function RigController.SolveTwoBoneIK(upperOrigin: Vector3, upperLength: number, lowerLength: number, target: Vector3, pole: Vector3): (CFrame?, CFrame?, Vector3?)
	if upperLength <= 1e-5 or lowerLength <= 1e-5 then
		return nil, nil, nil
	end
	local delta = target - upperOrigin
	local rawDistance = delta.Magnitude
	if rawDistance < 1e-6 then
		return nil, nil, nil
	end
	local minLength = math.abs(upperLength - lowerLength) + 1e-4
	local maxLength = upperLength + lowerLength - 1e-4
	local distance = math.clamp(rawDistance, minLength, math.max(maxLength, 1e-5))
	local dir = delta.Unit

	local poleDelta = pole - upperOrigin
	local perpendicular = poleDelta - dir * poleDelta:Dot(dir)
	if perpendicular.Magnitude < 1e-6 then
		perpendicular = dir:Cross(Vector3.yAxis)
		if perpendicular.Magnitude < 1e-6 then
			perpendicular = dir:Cross(Vector3.xAxis)
		end
	end
	perpendicular = perpendicular.Unit

	local cosAngle = math.clamp((upperLength * upperLength + distance * distance - lowerLength * lowerLength) / (2 * upperLength * distance), -1, 1)
	local angle = math.acos(cosAngle)
	local elbow = upperOrigin + dir * (upperLength * cosAngle) + perpendicular * (upperLength * math.sin(angle))

	local up = perpendicular
	if math.abs((elbow - upperOrigin).Unit:Dot(up)) > 0.999 then
		up = dir:Cross(perpendicular)
	end
	local upperCF = CFrame.lookAt(upperOrigin, elbow, up)
	local lowerCF = CFrame.lookAt(elbow, target, up)
	return upperCF, lowerCF, elbow
end

local function aimRotation(pivot: Vector3, fromPoint: Vector3, toPoint: Vector3): CFrame
	local a = fromPoint - pivot
	local b = toPoint - pivot
	if a.Magnitude < 1e-5 or b.Magnitude < 1e-5 then
		return CFrame.identity
	end
	a = a.Unit
	b = b.Unit
	local axis = a:Cross(b)
	local dot = math.clamp(a:Dot(b), -1, 1)
	if axis.Magnitude < 1e-6 then
		if dot < 0 then
			-- 180 degrees: rotate around an arbitrary perpendicular axis.
			local arbitrary = math.abs(a.Y) < 0.9 and Vector3.yAxis or Vector3.xAxis
			axis = a:Cross(arbitrary)
			if axis.Magnitude < 1e-6 then
				return CFrame.identity
			end
			return CFrame.fromAxisAngle(axis.Unit, math.pi)
		end
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(axis.Unit, math.acos(dot))
end

local function worldRotateJoint(rig: any, jointName: string, worldRotation: CFrame): CFrame
	local entry = rig.Joints[jointName]
	if not entry then
		return CFrame.identity
	end
	local pivot = RigController.GetJointWorldPivot(entry)
	local newPivot = CFrame.new(pivot.Position) * worldRotation * pivot.Rotation
	local transform = RigController.ComputeJointTransformFromPivot(entry, newPivot)
	RigController.ApplyPose(rig, { [jointName] = transform }, true)
	return transform
end

local function limbTip(rig: any, jointName: string): Vector3
	local joint = rig.Joints[jointName]
	if not joint or not joint.Motor or not joint.Motor.Part1 then
		return RigController.GetJointWorldPivot(joint).Position
	end
	local part = joint.Motor.Part1
	local elbow = RigController.GetJointWorldPivot(joint).Position
	local cf = part.CFrame
	local half = part.Size * 0.5
	local best = cf.Position
	local bestDistance = -1
	for _, offset in ipairs({
		Vector3.new(0, -half.Y, 0), Vector3.new(0, half.Y, 0),
		Vector3.new(half.X, 0, 0), Vector3.new(-half.X, 0, 0),
		Vector3.new(0, 0, half.Z), Vector3.new(0, 0, -half.Z),
	}) do
		local point = cf * offset
		local distance = (point - elbow).Magnitude
		if distance > bestDistance then
			best, bestDistance = point, distance
		end
	end
	return best
end

function RigController.ApplyTwoBoneIK(rig: any, upperName: string, lowerName: string, targetWorld: Vector3, poleWorld: Vector3?): { [string]: CFrame }?
	local upper = rig and rig.Joints[upperName]
	local lower = rig and rig.Joints[lowerName]
	if not (upper and lower and upper.Motor and lower.Motor and lower.Motor.Part1) then
		return nil
	end
	local shoulder = RigController.GetJointWorldPivot(upper).Position
	local elbow = RigController.GetJointWorldPivot(lower).Position
	local tip = limbTip(rig, lowerName)
	local upperLength = (elbow - shoulder).Magnitude
	local lowerLength = (tip - elbow).Magnitude
	if upperLength < 1e-4 or lowerLength < 1e-4 then
		return nil
	end
	local toTarget = targetWorld - shoulder
	local distance = math.clamp(toTarget.Magnitude, math.abs(upperLength - lowerLength) + 1e-3, upperLength + lowerLength - 1e-3)
	local dir = toTarget.Magnitude > 1e-5 and toTarget.Unit or Vector3.yAxis
	local pole = poleWorld or (elbow + (elbow - (shoulder + tip) * 0.5))
	local poleDelta = pole - shoulder
	local perpendicular = poleDelta - dir * poleDelta:Dot(dir)
	if perpendicular.Magnitude < 1e-5 then
		perpendicular = dir:Cross(Vector3.xAxis)
		if perpendicular.Magnitude < 1e-5 then
			perpendicular = dir:Cross(Vector3.zAxis)
		end
	end
	perpendicular = perpendicular.Unit
	local cosAngle = math.clamp((upperLength * upperLength + distance * distance - lowerLength * lowerLength) / (2 * upperLength * distance), -1, 1)
	local angle = math.acos(cosAngle)
	local desiredElbow = shoulder + (dir * math.cos(angle) + perpendicular * math.sin(angle)) * upperLength

	local poseUpper = worldRotateJoint(rig, upperName, aimRotation(RigController.GetJointWorldPivot(upper).Position, elbow, desiredElbow))
	local lowerPivot = RigController.GetJointWorldPivot(lower)
	local poseLower = worldRotateJoint(rig, lowerName, aimRotation(lowerPivot.Position, limbTip(rig, lowerName), shoulder + dir * distance))
	return { [upperName] = poseUpper, [lowerName] = poseLower }
end

-- FABRIK chain solver for 3+ joints. Returns a pose map or nil. The chain is
-- ordered root -> tip and each joint's pivot is used as a segment point.
function RigController.ApplyChainIK(rig: any, jointNames: { string }, targetWorld: Vector3, poleWorld: Vector3?): { [string]: CFrame }?
	if not rig or #jointNames < 2 then
		return nil
	end
	local points = {}
	local lengths = {}
	for i, name in ipairs(jointNames) do
		local joint = rig.Joints[name]
		if not joint then
			return nil
		end
		points[i] = RigController.GetJointWorldPivot(joint).Position
		if i > 1 then
			lengths[i - 1] = (points[i] - points[i - 1]).Magnitude
		end
	end
	-- Tip extends past the last pivot by the last limb's reach.
	local lastTip = limbTip(rig, jointNames[#jointNames])
	lengths[#jointNames] = (lastTip - points[#jointNames]).Magnitude
	local root = points[1]
	local total = 0
	for _, length in ipairs(lengths) do
		total += length
	end
	local targetDistance = (targetWorld - root).Magnitude
	if total < 1e-4 then
		return nil
	end
	local reachable = targetDistance <= total
	local result = {}
	for i, p in ipairs(points) do
		result[i] = p
	end
	if not reachable then
		local dir = (targetWorld - root).Unit
		for i = 2, #result do
			result[i] = result[i - 1] + dir * lengths[i - 1]
		end
	else
		result[#result] = targetWorld
		for _ = 1, 12 do
			for i = #result - 1, 1, -1 do
				local dir = (result[i] - result[i + 1])
				if dir.Magnitude > 1e-6 then
					result[i] = result[i + 1] + dir.Unit * lengths[i]
				end
			end
			result[1] = root
			for i = 2, #result do
				local dir = result[i] - result[i - 1]
				if dir.Magnitude > 1e-6 then
					result[i] = result[i - 1] + dir.Unit * lengths[i - 1]
				end
			end
			if (result[#result] - targetWorld).Magnitude < 1e-3 then
				break
			end
		end
	end

	local pose = {}
	local pole = poleWorld or (points[1] + Vector3.yAxis * 4)
	for i = 1, #jointNames - 1 do
		local entry = rig.Joints[jointNames[i]]
		local currentPivot = RigController.GetJointWorldPivot(entry).Position
		local currentChild = RigController.GetJointWorldPivot(rig.Joints[jointNames[i + 1]]).Position
		local desiredChild = result[i + 1]
		local rotation = aimRotation(currentPivot, currentChild, desiredChild)
		local transform = worldRotateJoint(rig, jointNames[i], rotation)
		pose[jointNames[i]] = transform
	end
	-- Aim the last joint at the target too (keeps the hand/foot pointing).
	local lastEntry = rig.Joints[jointNames[#jointNames]]
	if lastEntry then
		local pivot = RigController.GetJointWorldPivot(lastEntry).Position
		local tip = limbTip(rig, jointNames[#jointNames])
		local rotation = aimRotation(pivot, tip, targetWorld)
		pose[jointNames[#jointNames]] = worldRotateJoint(rig, jointNames[#jointNames], rotation)
	end
	return pose
end

-- =====================================================================
-- 2D Rig Map layouts (normalized boxes)
-- =====================================================================
local R6_LAYOUT = {
	{ Name = "Head", Pos = Vector2.new(0.38, 0.02), Size = Vector2.new(0.24, 0.14) },
	{ Name = "Torso", Pos = Vector2.new(0.35, 0.18), Size = Vector2.new(0.30, 0.34) },
	{ Name = "Left Arm", Pos = Vector2.new(0.04, 0.18), Size = Vector2.new(0.22, 0.34) },
	{ Name = "Right Arm", Pos = Vector2.new(0.74, 0.18), Size = Vector2.new(0.22, 0.34) },
	{ Name = "Left Leg", Pos = Vector2.new(0.35, 0.54), Size = Vector2.new(0.14, 0.42) },
	{ Name = "Right Leg", Pos = Vector2.new(0.51, 0.54), Size = Vector2.new(0.14, 0.42) },
}

local R15_LAYOUT = {
	{ Name = "Head", Pos = Vector2.new(0.38, 0.01), Size = Vector2.new(0.24, 0.13) },
	{ Name = "UpperTorso", Pos = Vector2.new(0.35, 0.16), Size = Vector2.new(0.30, 0.20) },
	{ Name = "LowerTorso", Pos = Vector2.new(0.37, 0.38), Size = Vector2.new(0.26, 0.14) },
	{ Name = "LeftUpperArm", Pos = Vector2.new(0.06, 0.17), Size = Vector2.new(0.16, 0.14) },
	{ Name = "LeftLowerArm", Pos = Vector2.new(0.06, 0.33), Size = Vector2.new(0.16, 0.14) },
	{ Name = "LeftHand", Pos = Vector2.new(0.06, 0.49), Size = Vector2.new(0.16, 0.12) },
	{ Name = "RightUpperArm", Pos = Vector2.new(0.78, 0.17), Size = Vector2.new(0.16, 0.14) },
	{ Name = "RightLowerArm", Pos = Vector2.new(0.78, 0.33), Size = Vector2.new(0.16, 0.14) },
	{ Name = "RightHand", Pos = Vector2.new(0.78, 0.49), Size = Vector2.new(0.16, 0.12) },
	{ Name = "LeftUpperLeg", Pos = Vector2.new(0.34, 0.54), Size = Vector2.new(0.15, 0.14) },
	{ Name = "LeftLowerLeg", Pos = Vector2.new(0.34, 0.70), Size = Vector2.new(0.15, 0.14) },
	{ Name = "LeftFoot", Pos = Vector2.new(0.34, 0.86), Size = Vector2.new(0.15, 0.10) },
	{ Name = "RightUpperLeg", Pos = Vector2.new(0.51, 0.54), Size = Vector2.new(0.15, 0.14) },
	{ Name = "RightLowerLeg", Pos = Vector2.new(0.51, 0.70), Size = Vector2.new(0.15, 0.14) },
	{ Name = "RightFoot", Pos = Vector2.new(0.51, 0.86), Size = Vector2.new(0.15, 0.10) },
}

function RigController.GetRigLayout(rigType: string): { any }
	return rigType == "R15" and R15_LAYOUT or R6_LAYOUT
end

-- Auto-detect the two-bone IK chain that ends at `jointName` (e.g. RightHand
-- -> RightLowerArm + RightUpperArm). Returns upper, lower.
function RigController.FindIKChain(rig: any, jointName: string?): (string?, string?)
	if not rig or not jointName then
		return nil, nil
	end
	local lower = jointName
	local lowerEntry = rig.Joints[lower]
	if not lowerEntry then
		return nil, nil
	end
	local upper = nil
	local part0 = lowerEntry.Motor and lowerEntry.Motor.Part0
	if part0 then
		for name, joint in pairs(rig.Joints) do
			if joint.Motor and joint.Motor.Part1 == part0 then
				upper = name
				break
			end
		end
	end
	if not upper and rig.Mirror[lower] then
		-- R6 has one-part limbs; IK degrades to a simple aim.
		upper = lower
		lower = rig.Mirror[lower] or lower
	end
	return upper, lower
end

function RigController:Cleanup()
	Ctx = nil
end

return RigController
