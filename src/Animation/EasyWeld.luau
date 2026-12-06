-- Expanimator Studio — EasyWeld
-- Clean / weld / join / attach props to a rig. All mutations are undoable.

local Util = require(script.Parent.Parent.Core.Util)

local ChangeHistoryService = game:GetService("ChangeHistoryService")

local EasyWeld = {}
local Ctx = nil
local Deps = nil

local function notify(message: string, kind: string?)
	if Ctx and Ctx.Notify then
		Ctx.Notify(message, kind)
	end
end

function EasyWeld:Init(_pluginRef, ctx, deps)
	Ctx = ctx
	Deps = deps or {}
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
			ChangeHistoryService:SetWaypoint("Expanimator: weld")
		end)
	end
end

function EasyWeld.Clean(model: Instance?): boolean
	if not model or not (model:IsA("Model") or model:IsA("BasePart")) then
		notify("Select a model or part to clean", "warn")
		return false
	end
	local recording = beginRecording("Clean Model")
	local ok = pcall(function()
		local parts = {}
		if model:IsA("BasePart") then
			table.insert(parts, model)
		else
			for _, descendant in ipairs(model:GetDescendants()) do
				if descendant:IsA("BasePart") then
					table.insert(parts, descendant)
				end
			end
		end
		-- Remove scripts and old joints/welds that would fight the rig.
		for _, descendant in ipairs(model:GetDescendants()) do
			if descendant:IsA("Script") or descendant:IsA("LocalScript") then
				descendant:Destroy()
			elseif descendant:IsA("Weld") or descendant:IsA("WeldConstraint") then
				descendant:Destroy()
			end
		end
		local root = model:IsA("Model") and model.PrimaryPart or nil
		for _, part in ipairs(parts) do
			if part ~= root then
				part.Massless = true
				part.CanCollide = false
			end
		end
	end)
	finishRecording(recording, ok)
	notify(ok and "Cleaned " .. model.Name or "Clean failed", ok and "ok" or "error")
	return ok
end

function EasyWeld.Weld(partA: BasePart?, partB: BasePart?): WeldConstraint?
	if not partA or not partB then
		notify("Select two parts to weld", "warn")
		return nil
	end
	local recording = beginRecording("Weld Parts")
	local ok, weld = pcall(function()
		local constraint = Instance.new("WeldConstraint")
		constraint.Name = "ExpanimatorWeld"
		constraint.Part0 = partA
		constraint.Part1 = partB
		constraint.Parent = partA
		return constraint
	end)
	finishRecording(recording, ok)
	if ok then
		notify("Welded " .. partA.Name .. " to " .. partB.Name, "ok")
		return weld
	end
	notify("Weld failed", "error")
	return nil
end

function EasyWeld.Join(partA: BasePart?, partB: BasePart?): Motor6D?
	if not partA or not partB then
		notify("Select two parts to join", "warn")
		return nil
	end
	local recording = beginRecording("Join Parts")
	local ok, motor = pcall(function()
		local joint = Instance.new("Motor6D")
		joint.Name = "ExpanimatorJoint"
		joint.Part0 = partA
		joint.Part1 = partB
		joint.C0 = CFrame.identity
		joint.C1 = CFrame.identity
		joint.Parent = partA
		return joint
	end)
	finishRecording(recording, ok)
	if ok then
		notify("Joined " .. partB.Name .. " to " .. partA.Name, "ok")
		return motor
	end
	notify("Join failed", "error")
	return nil
end

function EasyWeld.JoinInPlace(partA: BasePart?, partB: BasePart?): Motor6D?
	if not partA or not partB then
		notify("Select two parts to join", "warn")
		return nil
	end
	local recording = beginRecording("Join Parts In Place")
	local ok, motor = pcall(function()
		local joint = Instance.new("Motor6D")
		joint.Name = "ExpanimatorJoint"
		joint.Part0 = partA
		joint.Part1 = partB
		joint.C0 = partA.CFrame:ToObjectSpace(partB.CFrame)
		joint.C1 = CFrame.identity
		joint.Parent = partA
		return joint
	end)
	finishRecording(recording, ok)
	if ok then
		notify("Joined " .. partB.Name .. " in place", "ok")
		return motor
	end
	notify("Join failed", "error")
	return nil
end

local function findLimb(character: Model, limbName: string): BasePart?
	local normalized = string.lower((string.gsub(limbName or "", "%s", "")))
	local candidates = {
		RightHand = { "RightHand", "Right Arm" },
		LeftHand = { "LeftHand", "Left Arm" },
		RightArm = { "Right Arm", "RightUpperArm", "RightLowerArm" },
		LeftArm = { "Left Arm", "LeftUpperArm", "LeftLowerArm" },
		RightFoot = { "RightFoot", "Right Leg" },
		LeftFoot = { "LeftFoot", "Left Leg" },
		Head = { "Head" },
		Torso = { "Torso", "UpperTorso", "LowerTorso" },
		Root = { "HumanoidRootPart", "LowerTorso" },
	}
	local names = candidates[limbName] or { limbName }
	for _, name in ipairs(names) do
		local part = character:FindFirstChild(name, true)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("BasePart") and string.lower((string.gsub(descendant.Name, "%s", ""))) == normalized then
			return descendant
		end
	end
	return nil
end

function EasyWeld.AttachProp(prop: Instance?, character: Model?, limbName: string?): Motor6D?
	if not prop or not character then
		notify("Select a prop and a character", "warn")
		return nil
	end
	local part = prop:IsA("BasePart") and prop or prop:FindFirstChildWhichIsA("BasePart", true)
	if not part then
		notify("Prop has no BasePart", "warn")
		return nil
	end
	local limb = findLimb(character, limbName or "RightHand")
	if not limb then
		notify("Limb not found: " .. tostring(limbName), "warn")
		return nil
	end
	local motor = EasyWeld.JoinInPlace(limb, part)
	if motor and Deps and Deps.TimelineEngine then
		pcall(function()
			Deps.TimelineEngine:AddTrack(part, "Part")
		end)
	end
	return motor
end

function EasyWeld:Cleanup()
	Ctx = nil
	Deps = nil
end

return EasyWeld
