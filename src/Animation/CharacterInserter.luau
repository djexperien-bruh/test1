-- Expanimator Studio — CharacterInserter
-- Spawns ready-to-animate block R6/R15 rigs and imports avatars by username or
-- user ID. Every DataModel change is wrapped in a ChangeHistory recording.

local Players = game:GetService("Players")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local CharacterInserter = {}
local Ctx = nil

local function notify(message: string, kind: string?)
	if Ctx and Ctx.Notify then
		Ctx.Notify(message, kind)
	end
end

function CharacterInserter:Init(_pluginRef, ctx)
	Ctx = ctx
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
			ChangeHistoryService:SetWaypoint("Expanimator: character")
		end)
	end
end

local function spawnPosition(): Vector3
	local camera = workspace.CurrentCamera
	local base = camera and camera.CFrame.Position or Vector3.new(0, 10, 0)
	local look = camera and camera.CFrame.LookVector or Vector3.new(0, 0, -1)
	local point = base + look * 10
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {}
	local result = workspace:Raycast(point + Vector3.new(0, 40, 0), Vector3.new(0, -100, 0), params)
	if result then
		return Vector3.new(point.X, result.Position.Y + 3.2, point.Z)
	end
	return Vector3.new(point.X, math.max(point.Y, 3.2), point.Z)
end

local function makePart(name: string, size: Vector3, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = Enum.Material.SmoothPlastic
	part.Parent = parent
	return part
end

local function joint(name: string, part0: BasePart, part1: BasePart, parent: Instance): Motor6D
	local motor = Instance.new("Motor6D")
	motor.Name = name
	motor.Part0 = part0
	motor.Part1 = part1
	motor.C0 = part0.CFrame:ToObjectSpace(part1.CFrame)
	motor.C1 = CFrame.identity
	motor.Parent = parent
	return motor
end

function CharacterInserter.SpawnRig(rigType: string, position: Vector3?): Model?
	local rigKind = rigType or "R6"
	local pos = position or spawnPosition()
	local recording = beginRecording("Spawn " .. rigKind .. " Rig")
	local createdModel: Model? = nil
	local ok, result = pcall(function()
		local model = Instance.new("Model")
		createdModel = model
		model.Name = rigKind .. " Rig"
		model.Parent = workspace

		local humanoid = Instance.new("Humanoid")
		humanoid.RigType = rigKind == "R15" and Enum.HumanoidRigType.R15 or Enum.HumanoidRigType.R6
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.PlatformStand = true
		humanoid.AutoRotate = false
		humanoid.Parent = model

		local skin = Color3.fromRGB(242, 205, 80)
		local shirt = Color3.fromRGB(76, 194, 255)
		local pants = Color3.fromRGB(48, 58, 78)
		local root = makePart("HumanoidRootPart", Vector3.new(2, 2, 1), skin, model)
		root.Anchored = true
		root.Transparency = 1
		model.PrimaryPart = root

		if rigKind == "R6" or rigKind == "Block" then
			local torso = makePart("Torso", Vector3.new(2, 2, 1), shirt, model)
			local head = makePart("Head", Vector3.new(2, 1, 1), skin, model)
			local leftArm = makePart("Left Arm", Vector3.new(1, 2, 1), skin, model)
			local rightArm = makePart("Right Arm", Vector3.new(1, 2, 1), skin, model)
			local leftLeg = makePart("Left Leg", Vector3.new(1, 2, 1), pants, model)
			local rightLeg = makePart("Right Leg", Vector3.new(1, 2, 1), pants, model)
			root.CFrame = CFrame.new(pos)
			torso.CFrame = root.CFrame * CFrame.new(0, 0, 0)
			head.CFrame = torso.CFrame * CFrame.new(0, 1.5, 0)
			leftArm.CFrame = torso.CFrame * CFrame.new(-1.5, 0, 0)
			rightArm.CFrame = torso.CFrame * CFrame.new(1.5, 0, 0)
			leftLeg.CFrame = torso.CFrame * CFrame.new(-0.5, -2, 0)
			rightLeg.CFrame = torso.CFrame * CFrame.new(0.5, -2, 0)
			joint("RootJoint", root, torso, root)
			joint("Neck", torso, head, torso)
			joint("Left Shoulder", torso, leftArm, torso)
			joint("Right Shoulder", torso, rightArm, torso)
			joint("Left Hip", torso, leftLeg, torso)
			joint("Right Hip", torso, rightLeg, torso)
			humanoid.RigType = Enum.HumanoidRigType.R6
		else
			-- R15 block rig
			local lowerTorso = makePart("LowerTorso", Vector3.new(2, 0.8, 1), shirt, model)
			local upperTorso = makePart("UpperTorso", Vector3.new(2, 1.2, 1), shirt, model)
			local head = makePart("Head", Vector3.new(2, 1, 1), skin, model)
			local leftUpperArm = makePart("LeftUpperArm", Vector3.new(0.9, 1, 0.9), skin, model)
			local leftLowerArm = makePart("LeftLowerArm", Vector3.new(0.85, 1, 0.85), skin, model)
			local leftHand = makePart("LeftHand", Vector3.new(0.8, 0.6, 0.8), skin, model)
			local rightUpperArm = makePart("RightUpperArm", Vector3.new(0.9, 1, 0.9), skin, model)
			local rightLowerArm = makePart("RightLowerArm", Vector3.new(0.85, 1, 0.85), skin, model)
			local rightHand = makePart("RightHand", Vector3.new(0.8, 0.6, 0.8), skin, model)
			local leftUpperLeg = makePart("LeftUpperLeg", Vector3.new(0.9, 1.2, 0.9), pants, model)
			local leftLowerLeg = makePart("LeftLowerLeg", Vector3.new(0.85, 1.2, 0.85), pants, model)
			local leftFoot = makePart("LeftFoot", Vector3.new(0.8, 0.4, 1.1), pants, model)
			local rightUpperLeg = makePart("RightUpperLeg", Vector3.new(0.9, 1.2, 0.9), pants, model)
			local rightLowerLeg = makePart("RightLowerLeg", Vector3.new(0.85, 1.2, 0.85), pants, model)
			local rightFoot = makePart("RightFoot", Vector3.new(0.8, 0.4, 1.1), pants, model)

			root.CFrame = CFrame.new(pos)
			lowerTorso.CFrame = root.CFrame
			upperTorso.CFrame = lowerTorso.CFrame * CFrame.new(0, 1, 0)
			head.CFrame = upperTorso.CFrame * CFrame.new(0, 1.1, 0)
			leftUpperArm.CFrame = upperTorso.CFrame * CFrame.new(-1.45, 0.1, 0)
			leftLowerArm.CFrame = leftUpperArm.CFrame * CFrame.new(0, -1, 0)
			leftHand.CFrame = leftLowerArm.CFrame * CFrame.new(0, -0.8, 0)
			rightUpperArm.CFrame = upperTorso.CFrame * CFrame.new(1.45, 0.1, 0)
			rightLowerArm.CFrame = rightUpperArm.CFrame * CFrame.new(0, -1, 0)
			rightHand.CFrame = rightLowerArm.CFrame * CFrame.new(0, -0.8, 0)
			leftUpperLeg.CFrame = lowerTorso.CFrame * CFrame.new(-0.55, -0.4, 0)
			leftLowerLeg.CFrame = leftUpperLeg.CFrame * CFrame.new(0, -1.2, 0)
			leftFoot.CFrame = leftLowerLeg.CFrame * CFrame.new(0, -0.8, 0.1)
			rightUpperLeg.CFrame = lowerTorso.CFrame * CFrame.new(0.55, -0.4, 0)
			rightLowerLeg.CFrame = rightUpperLeg.CFrame * CFrame.new(0, -1.2, 0)
			rightFoot.CFrame = rightLowerLeg.CFrame * CFrame.new(0, -0.8, 0.1)

			joint("Root", root, lowerTorso, root)
			joint("Waist", lowerTorso, upperTorso, lowerTorso)
			joint("Neck", upperTorso, head, upperTorso)
			joint("LeftShoulder", upperTorso, leftUpperArm, upperTorso)
			joint("LeftElbow", leftUpperArm, leftLowerArm, leftUpperArm)
			joint("LeftWrist", leftLowerArm, leftHand, leftLowerArm)
			joint("RightShoulder", upperTorso, rightUpperArm, upperTorso)
			joint("RightElbow", rightUpperArm, rightLowerArm, rightUpperArm)
			joint("RightWrist", rightLowerArm, rightHand, rightLowerArm)
			joint("LeftHip", lowerTorso, leftUpperLeg, lowerTorso)
			joint("LeftKnee", leftUpperLeg, leftLowerLeg, leftUpperLeg)
			joint("LeftAnkle", leftLowerLeg, leftFoot, leftLowerLeg)
			joint("RightHip", lowerTorso, rightUpperLeg, lowerTorso)
			joint("RightKnee", rightUpperLeg, rightLowerLeg, rightUpperLeg)
			joint("RightAnkle", rightLowerLeg, rightFoot, rightLowerLeg)
			humanoid.RigType = Enum.HumanoidRigType.R15
		end
		model:PivotTo(CFrame.new(pos))
		return model
	end)
	finishRecording(recording, ok and result ~= nil)
	if ok and result then
		notify("Spawned " .. rigKind .. " rig", "ok")
		return result
	end
	if createdModel then
		createdModel:Destroy()
	end
	notify("Could not spawn rig: " .. tostring(result), "error")
	return nil
end

function CharacterInserter.SpawnAvatar(query: string, rigType: string?): Model?
	local text = string.trim(query or "")
	if text == "" then
		notify("Enter a username or user ID", "warn")
		return nil
	end
	local userId = tonumber(text)
	local recording = beginRecording("Import Avatar")
	local ok, result = pcall(function()
		if not userId then
			userId = Players:GetUserIdFromNameAsync(text)
		end
		local description = Players:GetHumanoidDescriptionFromUserIdAsync(userId)
		local kind = rigType == "R6" and Enum.HumanoidRigType.R6 or Enum.HumanoidRigType.R15
		local model = Players:CreateHumanoidModelFromDescriptionAsync(description, kind)
		model.Name = "Avatar " .. tostring(userId)
		local pos = spawnPosition()
		model:PivotTo(CFrame.new(pos))
		model.Parent = workspace
		return model
	end)
	finishRecording(recording, ok and result ~= nil)
	if ok and result then
		notify("Imported avatar " .. tostring(result.Name), "ok")
		return result
	end
	notify("Avatar import failed: " .. tostring(result), "error")
	return nil
end

function CharacterInserter:Cleanup()
	Ctx = nil
end

return CharacterInserter
