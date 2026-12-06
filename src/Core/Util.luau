-- Expanimator Studio — Util
-- Small, side-effect-free helpers shared by every module.

local Util = {}

local _idCounter = 0

function Util.NewId(prefix: string?): string
	_idCounter += 1
	local clock = math.floor(os.clock() * 1000000)
	local rand = math.random(0, 999999)
	return string.format("%s_%d_%d_%d", prefix or "id", clock, rand, _idCounter)
end

function Util.Clamp(v: number, lo: number, hi: number): number
	if v < lo then
		return lo
	elseif v > hi then
		return hi
	end
	return v
end

function Util.Round(v: number, step: number?): number
	local s = step or 1
	if s <= 0 then
		return v
	end
	return math.floor(v / s + 0.5) * s
end

function Util.SnapFrame(frame: number, snap: number?): number
	local s = snap or 1
	if s <= 0 then
		return frame
	end
	return math.floor(frame / s + 0.5) * s
end

function Util.NearlyEqual(a: number, b: number, epsilon: number?): boolean
	return math.abs(a - b) <= (epsilon or 1e-6)
end

function Util.Lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

function Util.Smoothstep(t: number): number
	t = Util.Clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

function Util.Sign(v: number): number
	if v > 0 then
		return 1
	elseif v < 0 then
		return -1
	end
	return 0
end

function Util.Timecode(frame: number, fps: number): string
	local f = math.max(0, math.floor(frame + 0.5))
	local rate = math.max(1, math.floor(fps + 0.5))
	local totalSeconds = math.floor(f / rate)
	local hours = math.floor(totalSeconds / 3600)
	local minutes = math.floor((totalSeconds % 3600) / 60)
	local seconds = totalSeconds % 60
	local frames = f % rate
	if hours > 0 then
		return string.format("%d:%02d:%02d:%02d", hours, minutes, seconds, frames)
	end
	return string.format("%02d:%02d:%02d", minutes, seconds, frames)
end

-- Accepts "120", "120f", "4s", "1:30" (mm:ss), "01:02:03" (hh:mm:ss)
function Util.ParseTime(text: string, fps: number): number?
	local s = string.lower((string.gsub(text, "%s", "")))
	if s == "" then
		return nil
	end
	local h, m, sec = string.match(s, "^(%d+):(%d+):(%d+)$")
	if h then
		return (tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(sec)) * fps
	end
	local mm, ss = string.match(s, "^(%d+):(%d+)$")
	if mm then
		return (tonumber(mm) * 60 + tonumber(ss)) * fps
	end
	local seconds = string.match(s, "^(%d+%.?%d*)s$")
	if seconds then
		return tonumber(seconds) * fps
	end
	local frames = string.match(s, "^(%d+%.?%d*)f?$")
	if frames then
		return tonumber(frames)
	end
	return nil
end

function Util.FormatSeconds(frames: number, fps: number): string
	local seconds = frames / math.max(1, fps)
	if seconds >= 60 then
		return string.format("%dm %.1fs", math.floor(seconds / 60), seconds % 60)
	end
	return string.format("%.2fs", seconds)
end

function Util.DeepCopy(value: any, seen: { [any]: any }?)
	if type(value) ~= "table" then
		return value
	end
	seen = seen or {}
	if seen[value] then
		return seen[value]
	end
	local out = {}
	seen[value] = out
	for k, v in pairs(value) do
		out[Util.DeepCopy(k, seen)] = Util.DeepCopy(v, seen)
	end
	return out
end

function Util.ShallowCopy(tbl: { [any]: any }?): { [any]: any }
	local out = {}
	if tbl then
		for k, v in pairs(tbl) do
			out[k] = v
		end
	end
	return out
end

function Util.TableContains(list: { any }, value: any): boolean
	for _, v in ipairs(list) do
		if v == value then
			return true
		end
	end
	return false
end

function Util.TableIndexOf(list: { any }, value: any): number?
	for i, v in ipairs(list) do
		if v == value then
			return i
		end
	end
	return nil
end

function Util.TableRemoveValue(list: { any }, value: any): boolean
	local index = Util.TableIndexOf(list, value)
	if index then
		table.remove(list, index)
		return true
	end
	return false
end

function Util.CountKeys(tbl: { [any]: any }?): number
	local n = 0
	if tbl then
		for _ in pairs(tbl) do
			n += 1
		end
	end
	return n
end

function Util.SortKeys(keys: { any })
	table.sort(keys, function(a, b)
		return (a.Frame or 0) < (b.Frame or 0)
	end)
end

function Util.SafeCall(fn, ...): (boolean, any)
	return pcall(fn, ...)
end

function Util.GetService(name: string): any
	local ok, service = pcall(function()
		return game:GetService(name)
	end)
	if ok then
		return service
	end
	return nil
end

function Util.IsAlive(inst: Instance?): boolean
	return inst ~= nil and inst.Parent ~= nil
end

function Util.SafeGet(inst: Instance?, prop: string): any
	if not inst then
		return nil
	end
	local ok, value = pcall(function()
		return (inst :: any)[prop]
	end)
	if ok then
		return value
	end
	return nil
end

function Util.SafeSet(inst: Instance?, prop: string, value: any): boolean
	if not inst then
		return false
	end
	local ok = pcall(function()
		(inst :: any)[prop] = value
	end)
	return ok
end

function Util.GetPivot(inst: Instance?): CFrame?
	if not inst then
		return nil
	end
	if inst:IsA("Model") then
		local ok, cf = pcall(function()
			return inst:GetPivot()
		end)
		return ok and cf or nil
	elseif inst:IsA("BasePart") then
		local ok, cf = pcall(function()
			return inst.CFrame
		end)
		return ok and cf or nil
	end
	return nil
end

function Util.SetPivot(inst: Instance?, cf: CFrame): boolean
	if not inst then
		return false
	end
	if inst:IsA("Model") then
		return (pcall(function()
			inst:PivotTo(cf)
		end))
	elseif inst:IsA("BasePart") then
		return (pcall(function()
			inst.CFrame = cf
		end))
	end
	return false
end

-- Returns selected instances that are safe to edit.
function Util.FilterSelection(selection: Selection?): { Instance }
	local out = {}
	local sel = selection or Util.GetService("Selection")
	if not sel then
		return out
	end
	local ok, list = pcall(function()
		return sel:Get()
	end)
	if not ok or type(list) ~= "table" then
		return out
	end
	for _, inst in ipairs(list) do
		if inst and inst.Parent and not inst:IsA("Terrain") then
			-- Locked parts are still valid animation targets; do not filter them.
			table.insert(out, inst)
		end
	end
	return out
end

function Util.DescribeInstance(inst: Instance?): string
	if not inst then
		return "nothing"
	end
	local ok, full = pcall(function()
		return inst:GetFullName()
	end)
	return ok and full or inst.Name
end

function Util.FindFirstDescendantOfClass(inst: Instance?, className: string): Instance?
	if not inst then
		return nil
	end
	local ok, found = pcall(function()
		return inst:FindFirstChildOfClass(className)
	end)
	return ok and found or nil
end

function Util.FormatNumber(v: number, decimals: number?): string
	local d = decimals or 0
	if d <= 0 then
		return tostring(math.floor(v + 0.5))
	end
	return string.format("%." .. tostring(d) .. "f", v)
end

function Util.FormatCount(n: number): string
	if n >= 1000000 then
		return string.format("%.1fM", n / 1000000)
	elseif n >= 1000 then
		return string.format("%.1fk", n / 1000)
	end
	return tostring(n)
end

function Util.JoinNames(list: { string }, maxCount: number?): string
	local maxN = maxCount or 3
	local out = {}
	for i = 1, math.min(#list, maxN) do
		table.insert(out, list[i])
	end
	local text = table.concat(out, ", ")
	if #list > maxN then
		text ..= (" +%d more"):format(#list - maxN)
	end
	return text
end

return Util
