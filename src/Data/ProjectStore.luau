-- Expanimator Studio — ProjectStore
-- Persistent projects live in ServerStorage/ExpanimatorSaves. Each project is a
-- folder containing a StringValue with versioned JSON plus metadata attributes.
-- Also migrates old ExpAnimatorSaves (ModuleScript) projects on first use.

local ProjectSerializer = require(script.Parent.ProjectSerializer)
local Constants = require(script.Parent.Parent.Core.Constants)

local ProjectStore = {}
local Ctx = nil

local ServerStorage = game:GetService("ServerStorage")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local ROOT_NAME = "ExpanimatorSaves"
local LEGACY_ROOT = "ExpAnimatorSaves"
local AUTOSAVE_NAME = "_AutoSave"
local ATTR_PREFIX = "Expanimator"

local function notify(message: string, kind: string?)
	if Ctx and Ctx.Notify then
		Ctx.Notify(message, kind)
	end
end

local function beginRecording(name: string): string?
	local ok, id = pcall(function()
		return ChangeHistoryService:TryBeginRecording(name, "Expanimator: " .. name)
	end)
	if ok then
		return id
	end
	return nil
end

local function finishRecording(id: string?, commit: boolean)
	if id then
		pcall(function()
			ChangeHistoryService:FinishRecording(id, commit and Enum.FinishRecordingOperation.Commit or Enum.FinishRecordingOperation.Cancel)
		end)
	else
		pcall(function()
			ChangeHistoryService:SetWaypoint("Expanimator: save")
		end)
	end
end

local function sanitizeName(name: string): string
	local clean = string.gsub(name or "Project", "[^%w _%-%(%%)]", "")
	clean = string.gsub(clean, "%s+", " ")
	clean = string.trim(clean)
	if clean == "" then
		clean = "Project"
	end
	return string.sub(clean, 1, 50)
end

function ProjectStore:Init(_pluginRef, ctx)
	Ctx = ctx
end

function ProjectStore.GetRoot(create: boolean?): Folder?
	local root = ServerStorage:FindFirstChild(ROOT_NAME)
	if root and root:IsA("Folder") then
		return root
	end
	if not create then
		return nil
	end
	local id = beginRecording("Create project storage")
	local folder = Instance.new("Folder")
	folder.Name = ROOT_NAME
	folder.Parent = ServerStorage
	finishRecording(id, true)
	return folder
end

local function setMeta(folder: Instance, project: any, json: string)
	local keys = ProjectSerializer.CountKeys(project)
	pcall(function()
		folder:SetAttribute(ATTR_PREFIX .. "Name", project.Name or "Untitled")
		folder:SetAttribute(ATTR_PREFIX .. "Updated", os.time())
		folder:SetAttribute(ATTR_PREFIX .. "Keys", keys)
		folder:SetAttribute(ATTR_PREFIX .. "FPS", project.FPS or Constants.DEFAULT_FPS)
		folder:SetAttribute(ATTR_PREFIX .. "Frames", project.TotalFrames or Constants.DEFAULT_TOTAL_FRAMES)
		folder:SetAttribute(ATTR_PREFIX .. "Format", ProjectSerializer.FORMAT_VERSION)
		folder:SetAttribute(ATTR_PREFIX .. "Version", Constants.VERSION)
		folder:SetAttribute(ATTR_PREFIX .. "Size", #json)
	end)
end

local function uniqueFolderName(root: Folder, base: string, ignore: Instance?): string
	local name = sanitizeName(base)
	local candidate = name
	local i = 2
	while true do
		local existing = root:FindFirstChild(candidate)
		if not existing or existing == ignore then
			return candidate
		end
		candidate = name .. " " .. tostring(i)
		i += 1
	end
end

function ProjectStore.Save(project: any, options: any?): (boolean, string?, string?)
	local opts = options or {}
	local okJson, json = pcall(function()
		return ProjectSerializer.ToJSON(project)
	end)
	if not okJson or not json then
		return false, nil, "Could not encode project"
	end
	local root = ProjectStore.GetRoot(true)
	if not root then
		return false, nil, "Could not create save folder"
	end
	local id = nil
	if not opts.Silent then
		id = beginRecording("Save project")
	end
	local ok, result = pcall(function()
		local folder = nil
		if opts.FolderName then
			folder = root:FindFirstChild(opts.FolderName)
		end
		if not folder and project.SaveId then
			folder = root:FindFirstChild(project.SaveId)
		end
		if not folder then
			folder = root:FindFirstChild(sanitizeName(project.Name or "Untitled"))
			if folder and folder:GetAttribute(ATTR_PREFIX .. "Name") ~= project.Name then
				folder = nil
			end
		end
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = uniqueFolderName(root, project.Name or "Untitled")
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
		project.SaveId = folder.Name
		project.UpdatedAt = os.time()
		setMeta(folder, project, json)
		return folder.Name
	end)
	if not opts.Silent then
		finishRecording(id, ok)
	end
	if ok then
		return true, result, nil
	end
	return false, nil, tostring(result)
end

local function readFolder(folder: Instance): any?
	local data = folder:FindFirstChild("Data")
	if not data or not data:IsA("StringValue") then
		return nil
	end
	local ok, project = pcall(function()
		return ProjectSerializer.FromJSON(data.Value)
	end)
	if not ok or not project then
		return nil
	end
	project.SaveId = folder.Name
	return project
end

function ProjectStore.List(): { any }
	local root = ProjectStore.GetRoot(false)
	local out = {}
	if not root then
		return out
	end
	for _, child in ipairs(root:GetChildren()) do
		if child:IsA("Folder") and child.Name ~= AUTOSAVE_NAME then
			local name = child:GetAttribute(ATTR_PREFIX .. "Name")
			local updated = child:GetAttribute(ATTR_PREFIX .. "Updated")
			local keys = child:GetAttribute(ATTR_PREFIX .. "Keys")
			local fps = child:GetAttribute(ATTR_PREFIX .. "FPS")
			local frames = child:GetAttribute(ATTR_PREFIX .. "Frames")
			local version = child:GetAttribute(ATTR_PREFIX .. "Version")
			local size = child:GetAttribute(ATTR_PREFIX .. "Size")
			if type(name) ~= "string" then
				local project = readFolder(child)
				if project then
					name = project.Name
					keys = ProjectSerializer.CountKeys(project)
					fps = project.FPS
					frames = project.TotalFrames
					updated = updated or os.time()
				end
			end
			if type(name) == "string" then
				table.insert(out, {
					Name = name,
					FolderName = child.Name,
					UpdatedAt = tonumber(updated) or 0,
					Keys = tonumber(keys) or 0,
					FPS = tonumber(fps) or Constants.DEFAULT_FPS,
					Frames = tonumber(frames) or Constants.DEFAULT_TOTAL_FRAMES,
					Version = type(version) == "string" and version or "?",
					Size = tonumber(size) or 0,
				})
			end
		end
	end
	table.sort(out, function(a, b)
		return a.UpdatedAt > b.UpdatedAt
	end)
	return out
end

function ProjectStore.Load(nameOrFolder: string): (any?, string?)
	local root = ProjectStore.GetRoot(false)
	if not root then
		return nil, "No saved projects"
	end
	local folder = root:FindFirstChild(nameOrFolder)
	if not folder then
		for _, child in ipairs(root:GetChildren()) do
			if child:GetAttribute(ATTR_PREFIX .. "Name") == nameOrFolder then
				folder = child
				break
			end
		end
	end
	if not folder then
		return nil, "Project not found"
	end
	local project = readFolder(folder)
	if not project then
		return nil, "Project data is missing or corrupt"
	end
	project.SaveId = folder.Name
	return project, nil
end

function ProjectStore.Delete(nameOrFolder: string): boolean
	local root = ProjectStore.GetRoot(false)
	if not root then
		return false
	end
	local folder = root:FindFirstChild(nameOrFolder)
	if not folder then
		for _, child in ipairs(root:GetChildren()) do
			if child:GetAttribute(ATTR_PREFIX .. "Name") == nameOrFolder then
				folder = child
				break
			end
		end
	end
	if not folder then
		return false
	end
	local id = beginRecording("Delete project")
	folder:Destroy()
	finishRecording(id, true)
	return true
end

function ProjectStore.Rename(nameOrFolder: string, newName: string): (boolean, string?)
	local project, err = ProjectStore.Load(nameOrFolder)
	if not project then
		return false, err
	end
	local oldFolder = project.SaveId
	project.Name = newName
	local ok, folderName, saveErr = ProjectStore.Save(project, { FolderName = oldFolder, Silent = true })
	if not ok then
		return false, saveErr
	end
	local root = ProjectStore.GetRoot(false)
	if root and oldFolder and folderName ~= oldFolder then
		local old = root:FindFirstChild(oldFolder)
		if old then
			old:Destroy()
		end
	end
	return true, nil
end

function ProjectStore.Duplicate(nameOrFolder: string): (any?, string?)
	local project, err = ProjectStore.Load(nameOrFolder)
	if not project then
		return nil, err
	end
	local copyName = project.Name .. " Copy"
	local root = ProjectStore.GetRoot(true)
	local i = 2
	while true do
		local exists = false
		if root then
			for _, child in ipairs(root:GetChildren()) do
				if child:GetAttribute(ATTR_PREFIX .. "Name") == copyName then
					exists = true
					break
				end
			end
		end
		if not exists then
			break
		end
		copyName = project.Name .. " Copy " .. tostring(i)
		i += 1
	end
	project.Name = copyName
	project.SaveId = nil
	local ok, folderName, saveErr = ProjectStore.Save(project)
	if ok then
		return project, nil
	end
	return nil, saveErr
end

function ProjectStore.AutoSave(project: any): boolean
	if not project then
		return false
	end
	local root = ProjectStore.GetRoot(true)
	if not root then
		return false
	end
	local okJson, json = pcall(function()
		return ProjectSerializer.ToJSON(project)
	end)
	if not okJson or not json then
		return false
	end
	local ok = pcall(function()
		local folder = root:FindFirstChild(AUTOSAVE_NAME)
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = AUTOSAVE_NAME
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
		folder:SetAttribute(ATTR_PREFIX .. "Name", project.Name or "Untitled")
		folder:SetAttribute(ATTR_PREFIX .. "Updated", os.time())
		folder:SetAttribute(ATTR_PREFIX .. "Keys", ProjectSerializer.CountKeys(project))
		folder:SetAttribute(ATTR_PREFIX .. "FPS", project.FPS or Constants.DEFAULT_FPS)
		folder:SetAttribute(ATTR_PREFIX .. "Frames", project.TotalFrames or Constants.DEFAULT_TOTAL_FRAMES)
	end)
	return ok
end

function ProjectStore.AutoSaveInfo(): any?
	local root = ProjectStore.GetRoot(false)
	if not root then
		return nil
	end
	local folder = root:FindFirstChild(AUTOSAVE_NAME)
	if not folder then
		return nil
	end
	return {
		Name = folder:GetAttribute(ATTR_PREFIX .. "Name") or "Untitled",
		UpdatedAt = tonumber(folder:GetAttribute(ATTR_PREFIX .. "Updated")) or 0,
		Keys = tonumber(folder:GetAttribute(ATTR_PREFIX .. "Keys")) or 0,
	}
end

function ProjectStore.RecoverAutoSave(): (any?, string?)
	local root = ProjectStore.GetRoot(false)
	if not root then
		return nil, "No auto-save found"
	end
	local folder = root:FindFirstChild(AUTOSAVE_NAME)
	if not folder then
		return nil, "No auto-save found"
	end
	local project = readFolder(folder)
	if not project then
		return nil, "Auto-save data is corrupt"
	end
	project.SaveId = nil
	return project, nil
end

function ProjectStore.ClearAutoSave()
	local root = ProjectStore.GetRoot(false)
	if not root then
		return
	end
	local folder = root:FindFirstChild(AUTOSAVE_NAME)
	if folder then
		folder:Destroy()
	end
end

-- =====================================================================
-- Legacy migration (old ExpAnimatorSaves ModuleScripts)
-- =====================================================================
local function extractSource(source: string): string?
	local text = string.trim(source or "")
	if string.sub(text, 1, 6) ~= "return" then
		return nil
	end
	text = string.trim(string.sub(text, 7))
	if string.sub(text, 1, 1) == "'" or string.sub(text, 1, 1) == '"' then
		-- Simple quoted string: unescape the common sequences.
		local quote = string.sub(text, 1, 1)
		if string.sub(text, -1) ~= quote then
			return nil
		end
		local body = string.sub(text, 2, -2)
		body = string.gsub(body, "\\n", "\n")
		body = string.gsub(body, "\\r", "\r")
		body = string.gsub(body, "\\t", "\t")
		body = string.gsub(body, "\\'", "'")
		body = string.gsub(body, '\\"', '"')
		body = string.gsub(body, "\\\\", "\\")
		return body
	end
	local eq = string.match(text, "^%[(=*)%[")
	if eq then
		local close = "]" .. eq .. "]"
		if string.sub(text, -#close) == close then
			return string.sub(text, #eq + 3, -#close - 1)
		end
	end
	return nil
end

function ProjectStore.ImportLegacy(): number
	local legacy = ServerStorage:FindFirstChild(LEGACY_ROOT)
	if not legacy then
		return 0
	end
	local count = 0
	for _, child in ipairs(legacy:GetChildren()) do
		if child:IsA("ModuleScript") and child.Name ~= AUTOSAVE_NAME then
			local ok, source = pcall(function()
				return child.Source
			end)
			if ok then
				local json = extractSource(source)
				if json then
					local ok2, project = pcall(function()
						return ProjectSerializer.FromJSON(json)
					end)
					if ok2 and project then
						project.Name = child.Name
						local saved = ProjectStore.Save(project, { Silent = true })
						if saved then
							count += 1
						end
					end
				end
			end
		end
	end
	if count > 0 then
		notify(("Imported %d project(s) from ExpAnimator Studio"):format(count), "ok")
	end
	return count
end

function ProjectStore.ExportJSON(project: any): string?
	local ok, json = pcall(function()
		return ProjectSerializer.ToJSON(project)
	end)
	return ok and json or nil
end

function ProjectStore.ImportJSON(json: string): (any?, string?)
	local project, err = ProjectSerializer.FromJSON(json)
	if not project then
		return nil, err or "Invalid JSON"
	end
	return project, nil
end

return ProjectStore
