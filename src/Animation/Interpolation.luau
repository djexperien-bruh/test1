-- Expanimator Studio — Interpolation
-- Easing curves, cubic-bezier timing, time-aware Auto Smooth splines,
-- type-aware value lerping and deterministic wiggle noise.

local Interpolation = {}

local clamp = math.clamp
local PI = math.pi

-- =====================================================================
-- Easing styles
-- =====================================================================
local STYLES = {
	Linear = function(t)
		return t
	end,
	Sine = function(t)
		return 1 - math.cos(t * PI / 2)
	end,
	Cubic = function(t)
		return t * t * t
	end,
	Quart = function(t)
		return t * t * t * t
	end,
	Quint = function(t)
		return t * t * t * t * t
	end,
	Exponential = function(t)
		if t <= 0 then
			return 0
		end
		return 2 ^ (10 * (t - 1))
	end,
	Circular = function(t)
		return 1 - math.sqrt(math.max(0, 1 - t * t))
	end,
	Back = function(t)
		local c1 = 1.70158
		local c3 = c1 + 1
		return c3 * t * t * t - c1 * t * t
	end,
	Elastic = function(t)
		if t == 0 or t == 1 then
			return t
		end
		local c4 = (2 * PI) / 3
		return 2 ^ (-10 * t) * math.sin((t * 10 - 0.75) * c4) + 1
	end,
	Bounce = function(t)
		local n1 = 7.5625
		local d1 = 2.75
		if t < 1 / d1 then
			return n1 * t * t
		elseif t < 2 / d1 then
			t -= 1.5 / d1
			return n1 * t * t + 0.75
		elseif t < 2.5 / d1 then
			t -= 2.25 / d1
			return n1 * t * t + 0.9375
		end
		t -= 2.625 / d1
		return n1 * t * t + 0.984375
	end,
	Constant = function()
		return 0
	end,
}

local function applyDirection(direction: string?, fn: (number) -> number, t: number): number
	local d = direction or "InOut"
	if d == "In" then
		return fn(t)
	elseif d == "Out" then
		return 1 - fn(1 - t)
	elseif d == "OutIn" then
		if t < 0.5 then
			return 0.5 * (1 - fn(1 - 2 * t))
		end
		return 0.5 + 0.5 * fn(2 * t - 1)
	end
	-- InOut
	if t < 0.5 then
		return 0.5 * fn(2 * t)
	end
	return 1 - 0.5 * fn(2 - 2 * t)
end

function Interpolation.Ease(style: string?, direction: string?, t: number): number
	t = clamp(t or 0, 0, 1)
	if style == "Bezier" then
		return t
	end
	if style == "Constant" then
		return 0
	end
	local fn = STYLES[style or "Linear"] or STYLES.Linear
	return applyDirection(direction, fn, t)
end

-- Cubic-bezier timing function. x1/x2 are clamped to 0..1 so the curve is a
-- function of time; y is free, enabling overshoot presets.
function Interpolation.BezierTransform(x1: number, y1: number, x2: number, y2: number, t: number): number
	t = clamp(t or 0, 0, 1)
	if t <= 0 then
		return 0
	elseif t >= 1 then
		return 1
	end
	x1 = clamp(x1, 0, 1)
	x2 = clamp(x2, 0, 1)

	local function bez(a: number, b: number, u: number): number
		local omu = 1 - u
		return 3 * omu * omu * u * a + 3 * omu * u * u * b + u * u * u
	end

	local function slope(a: number, b: number, u: number): number
		local omu = 1 - u
		return 3 * omu * omu * a + 6 * omu * u * (b - a) + 3 * u * u * (1 - b)
	end

	-- Newton-Raphson first (fast), bisection fallback for flat regions.
	local u = t
	for _ = 1, 6 do
		local x = bez(x1, x2, u) - t
		if math.abs(x) < 1e-7 then
			return bez(y1, y2, u)
		end
		local d = slope(x1, x2, u)
		if math.abs(d) < 1e-7 then
			break
		end
		u -= x / d
		if u < 0 or u > 1 then
			break
		end
	end
	local lo, hi = 0, 1
	u = t
	for _ = 1, 32 do
		u = (lo + hi) * 0.5
		local x = bez(x1, x2, u)
		if math.abs(x - t) < 1e-7 then
			break
		elseif x < t then
			lo = u
		else
			hi = u
		end
	end
	return bez(y1, y2, u)
end

function Interpolation.BezierFromKey(key: any): { number }
	local b = key and key.Bezier
	if type(b) == "table" and #b >= 4 then
		return { tonumber(b[1]) or 0, tonumber(b[2]) or 0, tonumber(b[3]) or 1, tonumber(b[4]) or 1 }
	end
	return { 0.25, 0.1, 0.25, 1 }
end

-- =====================================================================
-- Value lerp
-- =====================================================================
function Interpolation.LerpValue(a: any, b: any, alpha: number): any
	local ta, tb = typeof(a), typeof(b)
	if ta ~= tb then
		return alpha >= 0.5 and b or a
	end
	if ta == "number" then
		return a + (b - a) * alpha
	elseif ta == "Vector3" then
		return a:Lerp(b, alpha)
	elseif ta == "Vector2" then
		return a:Lerp(b, alpha)
	elseif ta == "CFrame" then
		return a:Lerp(b, alpha)
	elseif ta == "Color3" then
		return a:Lerp(b, alpha)
	elseif ta == "UDim2" then
		return a:Lerp(b, alpha)
	end
	return alpha >= 0.5 and b or a
end

local function alphaFor(key: any, t: number): number
	local easing = key.Easing or "Linear"
	if easing == "Constant" then
		return 0
	elseif easing == "Bezier" then
		local b = Interpolation.BezierFromKey(key)
		return Interpolation.BezierTransform(b[1], b[2], b[3], b[4], t)
	elseif easing == "Auto" then
		return t * t * (3 - 2 * t)
	end
	return Interpolation.Ease(easing, key.Direction, t)
end

function Interpolation.Evaluate(keyA: any, keyB: any, frame: number): any
	local span = (keyB.Frame or 0) - (keyA.Frame or 0)
	local t = span <= 0 and 1 or clamp((frame - keyA.Frame) / span, 0, 1)
	return Interpolation.LerpValue(keyA.Value, keyB.Value, alphaFor(keyA, t))
end

-- =====================================================================
-- Auto Smooth spline
-- =====================================================================
local function asVector(value: any): any
	local ty = typeof(value)
	if ty == "number" then
		return value
	elseif ty == "Vector3" then
		return value
	elseif ty == "Color3" then
		return Vector3.new(value.R, value.G, value.B)
	end
	return nil
end

local function fromVector(template: any, value: any): any
	local ty = typeof(template)
	if ty == "number" then
		return value
	elseif ty == "Vector3" then
		return value
	elseif ty == "Color3" then
		return Color3.new(clamp(value.X, 0, 1), clamp(value.Y, 0, 1), clamp(value.Z, 0, 1))
	end
	return value
end

local function magnitude(v: any): number
	if typeof(v) == "number" then
		return math.abs(v)
	end
	return v.Magnitude
end

local function dot(a: any, b: any): number
	if typeof(a) == "number" then
		return a * b
	end
	return a:Dot(b)
end

local function tangent(p0: any, t0: number?, p1: any, t1: number, p2: any, t2: number?): any
	local zero = typeof(p1) == "number" and 0 or Vector3.zero
	if p0 == nil or p2 == nil or t0 == nil or t2 == nil then
		return zero
	end
	local d01 = p1 - p0
	local d12 = p2 - p1
	if dot(d01, d12) <= 1e-12 then
		return zero
	end
	local m = (p2 - p0) / math.max(t2 - t0, 1e-6)
	local s01 = magnitude(d01) / math.max(t1 - t0, 1e-6)
	local s12 = magnitude(d12) / math.max(t2 - t1, 1e-6)
	local limit = 3 * math.min(s01, s12)
	local mm = magnitude(m)
	if mm > limit and mm > 0 then
		m *= limit / mm
	end
	return m
end

local function hermite(p1: any, m1: any, p2: any, m2: any, dt: number, s: number): any
	local s2 = s * s
	local s3 = s2 * s
	local h00 = 2 * s3 - 3 * s2 + 1
	local h10 = s3 - 2 * s2 + s
	local h01 = -2 * s3 + 3 * s2
	local h11 = s3 - s2
	return p1 * h00 + m1 * (h10 * dt) + p2 * h01 + m2 * (h11 * dt)
end

local function rotationVector(cf: CFrame): Vector3
	local axis, angle = cf:ToAxisAngle()
	if angle ~= angle or math.abs(angle) < 1e-9 then
		return Vector3.zero
	end
	return axis * angle
end

local function fromRotationVector(v: Vector3): CFrame
	local a = v.Magnitude
	if a < 1e-9 then
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(v / a, a)
end

-- k0/k3 may be nil. Segment is k1 -> k2.
function Interpolation.EvaluateSpline(k0: any, k1: any, k2: any, k3: any, frame: number): any
	local f1, f2 = k1.Frame, k2.Frame
	local dt = f2 - f1
	if dt <= 1e-9 then
		return k2.Value
	end
	local s = clamp((frame - f1) / dt, 0, 1)
	if k0 and k0.Easing ~= "Auto" then
		k0 = nil
	end
	if k3 and k2.Easing ~= "Auto" then
		k3 = nil
	end
	local v1, v2 = k1.Value, k2.Value
	local f0 = k0 and k0.Frame or nil
	local f3 = k3 and k3.Frame or nil

	if typeof(v1) == "CFrame" and typeof(v2) == "CFrame" then
		local p0 = k0 and typeof(k0.Value) == "CFrame" and k0.Value.Position or nil
		local p3 = k3 and typeof(k3.Value) == "CFrame" and k3.Value.Position or nil
		local m1 = tangent(p0, f0, v1.Position, f1, v2.Position, f2)
		local m2 = tangent(v1.Position, f1, v2.Position, f2, p3, f3)
		local pos = hermite(v1.Position, m1, v2.Position, m2, dt, s)
		local base = v1.Rotation
		local inv = base:Inverse()
		local r1 = Vector3.zero
		local r2 = rotationVector(inv * v2.Rotation)
		local r0 = (k0 and typeof(k0.Value) == "CFrame") and rotationVector(inv * k0.Value.Rotation) or nil
		local r3 = (k3 and typeof(k3.Value) == "CFrame") and rotationVector(inv * k3.Value.Rotation) or nil
		local rm1 = tangent(r0, f0, r1, f1, r2, f2)
		local rm2 = tangent(r1, f1, r2, f2, r3, f3)
		local r = hermite(r1, rm1, r2, rm2, dt, s)
		return CFrame.new(pos) * base * fromRotationVector(r)
	end

	local a, b = asVector(v1), asVector(v2)
	if a == nil or b == nil or typeof(a) ~= typeof(b) then
		return Interpolation.LerpValue(v1, v2, Interpolation.Ease("Sine", "InOut", s))
	end
	local p0 = k0 and asVector(k0.Value) or nil
	local p3 = k3 and asVector(k3.Value) or nil
	if p0 ~= nil and typeof(p0) ~= typeof(a) then
		p0 = nil
	end
	if p3 ~= nil and typeof(p3) ~= typeof(a) then
		p3 = nil
	end
	local m1 = tangent(p0, f0, a, f1, b, f2)
	local m2 = tangent(a, f1, b, f2, p3, f3)
	return fromVector(v1, hermite(a, m1, b, m2, dt, s))
end

-- Sample a sorted key list. cyclic=true wraps spline neighbours for seamless
-- loops. Keys are not mutated.
function Interpolation.SampleKeys(keys: { any }, frame: number, cyclic: boolean?): any
	local n = #keys
	if n == 0 then
		return nil
	end
	if frame <= keys[1].Frame then
		return keys[1].Value
	elseif frame >= keys[n].Frame then
		return keys[n].Value
	end
	for i = 1, n - 1 do
		local a, b = keys[i], keys[i + 1]
		if frame >= a.Frame and frame <= b.Frame then
			if b.Frame - a.Frame < 1e-9 then
				return b.Value
			end
			if a.Easing == "Auto" then
				local k0, k3 = keys[i - 1], keys[i + 2]
				if cyclic and n >= 3 then
					local period = keys[n].Frame - keys[1].Frame
					if not k0 then
						local src = keys[n - 1]
						k0 = { Frame = src.Frame - period, Value = src.Value, Easing = src.Easing }
					end
					if not k3 then
						local src = keys[2]
						k3 = { Frame = src.Frame + period, Value = src.Value, Easing = src.Easing }
					end
				end
				return Interpolation.EvaluateSpline(k0, a, b, k3, frame)
			end
			return Interpolation.Evaluate(a, b, frame)
		end
	end
	return keys[n].Value
end

function Interpolation.IsCycle(keys: { any }): boolean
	local n = #keys
	if n < 3 then
		return false
	end
	local a, b = keys[1].Value, keys[n].Value
	if typeof(a) ~= typeof(b) then
		return false
	end
	if typeof(a) == "CFrame" then
		local d = a:Inverse() * b
		local _, angle = d:ToAxisAngle()
		return d.Position.Magnitude < 1e-3 and math.abs(angle) < 1e-3
	elseif typeof(a) == "number" then
		return math.abs(a - b) < 1e-4
	elseif typeof(a) == "Vector3" then
		return (a - b).Magnitude < 1e-4
	elseif typeof(a) == "Color3" then
		return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 1e-4
	end
	return a == b
end

-- =====================================================================
-- Noise / wiggle
-- =====================================================================
local function hash(x: number, seed: number): number
	local v = math.sin(x * 127.1 + seed * 311.7) * 43758.5453
	return v - math.floor(v)
end

function Interpolation.Perlin1D(x: number, seed: number): number
	local i0 = math.floor(x)
	local f = x - i0
	local a = hash(i0, seed) * 2 - 1
	local b = hash(i0 + 1, seed) * 2 - 1
	local u = f * f * (3 - 2 * f)
	return a + (b - a) * u
end

local function wave01(wave: string, phase: number, seed: number): number
	if wave == "Triangle" then
		local p = phase % 1
		return 1 - math.abs(p * 2 - 1)
	elseif wave == "Perlin" then
		return (Interpolation.Perlin1D(phase, seed) + 1) * 0.5
	end
	return (math.sin(phase * 2 * PI) + 1) * 0.5
end

function Interpolation.SampleWiggle(baseValue: any, timeSec: number, seed: number, config: any): any
	local cfg = config or {}
	local wave = cfg.Wave or "Sine"
	local freq = cfg.Frequency or 1
	local amp = cfg.Amplitude or 1
	local axis = cfg.Axis or { X = true, Y = true, Z = true }
	local sd = seed or 0
	local env = 1
	local range = cfg.FalloffRange
	if range and #range >= 2 then
		local fin = cfg.FalloffIn or 0
		local fout = cfg.FalloffOut or 0
		if timeSec < range[1] + fin then
			local a = (timeSec - range[1]) / math.max(fin, 1e-6)
			env = a * a * (3 - 2 * a)
		elseif timeSec > range[2] - fout then
			local a = (range[2] - timeSec) / math.max(fout, 1e-6)
			env = a * a * (3 - 2 * a)
		end
		env = clamp(env, 0, 1)
	end
	local phase = timeSec * freq + sd * 0.173
	local function offset(i: number): number
		return (wave01(wave, phase + i * 0.37, sd + i * 17) * 2 - 1) * amp * env
	end
	if typeof(baseValue) == "number" then
		return baseValue + offset(0)
	elseif typeof(baseValue) == "Vector3" then
		return Vector3.new(
			axis.X and baseValue.X + offset(0) or baseValue.X,
			axis.Y and baseValue.Y + offset(1) or baseValue.Y,
			axis.Z and baseValue.Z + offset(2) or baseValue.Z
		)
	elseif typeof(baseValue) == "CFrame" then
		if cfg.Angular then
			local rx = axis.X and offset(0) or 0
			local ry = axis.Y and offset(1) or 0
			local rz = axis.Z and offset(2) or 0
			return baseValue * CFrame.Angles(rx, ry, rz)
		end
		local p = baseValue.Position
		local np = Vector3.new(
			axis.X and p.X + offset(0) or p.X,
			axis.Y and p.Y + offset(1) or p.Y,
			axis.Z and p.Z + offset(2) or p.Z
		)
		return CFrame.new(np) * baseValue.Rotation
	end
	return baseValue
end

function Interpolation.CatmullRom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local t2 = t * t
	local t3 = t2 * t
	return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
end

-- Numeric tangent (value units per frame) used by the curve editor and exporter.
function Interpolation.KeySlope(keys: { any }, index: number): number
	local key = keys[index]
	if not key or typeof(key.Value) ~= "number" then
		return 0
	end
	local prev = keys[index - 1]
	local nextKey = keys[index + 1]
	if prev and nextKey then
		return (nextKey.Value - prev.Value) / math.max(nextKey.Frame - prev.Frame, 1e-6)
	elseif nextKey then
		return (nextKey.Value - key.Value) / math.max(nextKey.Frame - key.Frame, 1e-6)
	elseif prev then
		return (key.Value - prev.Value) / math.max(key.Frame - prev.Frame, 1e-6)
	end
	return 0
end

return Interpolation
