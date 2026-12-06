-- Expanimator Studio — pure unit tests
-- Run with: luau tests/test_pure.luau
-- These tests cover modules that do not depend on Roblox instances.

-- The standalone Luau VM has no `warn` global; Signal uses it for listener errors.
if not warn then
	warn = print
end

local Interpolation = require("../src/Animation/Interpolation")
local Signal = require("../src/Core/Signal")
local Util = require("../src/Core/Util")
local TimelineMath = require("../src/Core/TimelineMath")

local passed = 0
local failed = 0

local function near(a: number, b: number, epsilon: number?): boolean
	return math.abs(a - b) <= (epsilon or 1e-6)
end

local function check(condition: boolean, message: string)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. message)
	end
end

-- Easing ---------------------------------------------------------------
check(near(Interpolation.Ease("Linear", "In", 0.5), 0.5), "linear midpoint")
check(near(Interpolation.Ease("Cubic", "In", 0.5), 0.125), "cubic in midpoint")
check(near(Interpolation.Ease("Cubic", "Out", 0.5), 0.875), "cubic out midpoint")
check(near(Interpolation.Ease("Cubic", "InOut", 0.5), 0.5), "cubic in-out midpoint")
check(near(Interpolation.Ease("Linear", "In", -5), 0), "ease clamps low")
check(near(Interpolation.Ease("Linear", "In", 5), 1), "ease clamps high")
check(Interpolation.Ease("UnknownStyle", "In", 0.25) == 0.25, "unknown style falls back to linear")
check(Interpolation.Ease("Constant", "In", 0.9) == 0, "constant style")

-- Cubic bezier ---------------------------------------------------------
local b0 = Interpolation.BezierTransform(0.25, 0.1, 0.25, 1, 0)
local b1 = Interpolation.BezierTransform(0.25, 0.1, 0.25, 1, 1)
check(near(b0, 0), "bezier starts at 0")
check(near(b1, 1), "bezier ends at 1")
local bm = Interpolation.BezierTransform(0.25, 0.1, 0.25, 1, 0.5)
check(bm > 0 and bm < 1, "bezier midpoint in range")
check(near(Interpolation.BezierTransform(0, 0, 1, 1, 0.5), 0.5), "linear bezier midpoint")

-- Value lerp -----------------------------------------------------------
check(near(Interpolation.LerpValue(0, 10, 0.25), 2.5), "number lerp")
check(Interpolation.LerpValue("a", "b", 0.25) == "a", "mismatched types snap low")
check(Interpolation.LerpValue("a", "b", 0.75) == "b", "mismatched types snap high")

-- Key sampling ---------------------------------------------------------
local keys = {
	{ Frame = 0, Value = 0, Easing = "Linear", Direction = "In" },
	{ Frame = 10, Value = 10, Easing = "Linear", Direction = "In" },
}
check(near(Interpolation.SampleKeys(keys, 5), 5), "sample midpoint")
check(near(Interpolation.SampleKeys(keys, -10), 0), "sample clamps low")
check(near(Interpolation.SampleKeys(keys, 99), 10), "sample clamps high")
check(Interpolation.SampleKeys({}, 0) == nil, "empty keys return nil")
local autoKeys = {
	{ Frame = 0, Value = 0, Easing = "Auto" },
	{ Frame = 10, Value = 10, Easing = "Auto" },
	{ Frame = 20, Value = 0, Easing = "Auto" },
}
local autoValue = Interpolation.SampleKeys(autoKeys, 10)
check(autoValue ~= nil, "auto spline returns a value")

-- Wiggle is deterministic ---------------------------------------------
local w1 = Interpolation.SampleWiggle(5, 1.25, 42, { Wave = "Sine", Frequency = 2, Amplitude = 1 })
local w2 = Interpolation.SampleWiggle(5, 1.25, 42, { Wave = "Sine", Frequency = 2, Amplitude = 1 })
check(near(w1, w2), "wiggle is deterministic")
local w3 = Interpolation.SampleWiggle(5, 1.25, 43, { Wave = "Sine", Frequency = 2, Amplitude = 1 })
check(not near(w1, w3), "wiggle seed changes result")
check(w1 >= 4 and w1 <= 6, "wiggle amplitude is bounded")

-- Signals --------------------------------------------------------------
local signal = Signal.new("Test")
local calls = {}
local first = signal:Connect(function(value)
	table.insert(calls, "a:" .. tostring(value))
end)
local second = signal:Connect(function(value)
	table.insert(calls, "b:" .. tostring(value))
end)
signal:Fire(1)
check(#calls == 2, "signal fires all listeners")
check(calls[1] == "a:1" and calls[2] == "b:1", "signal fires in subscription order")
first:Disconnect()
signal:Fire(2)
check(#calls == 3 and calls[3] == "b:2", "disconnect removes listener")

local onceCalls = 0
signal:Once(function()
	onceCalls += 1
end)
signal:Fire(3)
signal:Fire(4)
check(onceCalls == 1, "once listener fires once")

local survived = false
signal:Connect(function()
	error("listener failure")
end)
signal:Connect(function()
	survived = true
end)
local ok = pcall(function()
	signal:Fire(5)
end)
check(ok and survived, "listener errors are isolated")

local disconnectDuringFire = 0
local temporary
temporary = signal:Connect(function()
	disconnectDuringFire += 1
	if temporary then
		temporary:Disconnect()
	end
end)
signal:Fire(6)
signal:Fire(7)
check(disconnectDuringFire == 1, "disconnect during fire is safe")
signal:DisconnectAll()
signal:Fire(8)
check(disconnectDuringFire == 1, "disconnect all clears listeners")

-- More easing / interpolation edge cases ------------------------------
check(near(Interpolation.Ease("Linear", "OutIn", 0.25), 0.25), "linear out-in midpoint")
check(near(Interpolation.Ease("Cubic", "OutIn", 0.25), 0.4375), "cubic out-in quarter")
check(near(Interpolation.BezierTransform(2, -1, -3, 2, 0.5), Interpolation.BezierTransform(1, -1, 0, 2, 0.5)), "bezier x control points clamp")
local defaultBez = Interpolation.BezierFromKey({})
check(defaultBez[1] == 0.25 and defaultBez[4] == 1, "default bezier preset")
local customBez = Interpolation.BezierFromKey({ Bezier = { 0.1, 0.2, 0.3, 0.4 } })
check(near(customBez[2], 0.2) and near(customBez[3], 0.3), "custom bezier is copied")
local evaluated = Interpolation.Evaluate(
	{ Frame = 0, Value = 0, Easing = "Linear" },
	{ Frame = 10, Value = 20, Easing = "Linear" },
	5
)
check(near(evaluated, 10), "evaluate interpolates between keys")
check(Interpolation.IsCycle({}) == false, "short key lists are not cycles")
check(Interpolation.IsCycle({ { Value = 1 }, { Value = 2 }, { Value = 1 } }) == true, "matching endpoints form a cycle")
check(Interpolation.IsCycle({ { Value = 1 }, { Value = 2 }, { Value = 3 } }) == false, "different endpoints are not a cycle")
local slopeKeys = { { Frame = 0, Value = 0 }, { Frame = 10, Value = 20 }, { Frame = 20, Value = 0 } }
check(near(Interpolation.KeySlope(slopeKeys, 3), -2), "key slope at the last key")
check(near(Interpolation.KeySlope(slopeKeys, 3) + Interpolation.KeySlope(slopeKeys, 1), 0), "key slopes are symmetric")
check(near(Interpolation.KeySlope({}, 1), 0), "missing key has zero slope")
local noiseA = Interpolation.Perlin1D(1.5, 42)
local noiseB = Interpolation.Perlin1D(1.5, 42)
check(near(noiseA, noiseB) and noiseA >= -1 and noiseA <= 1, "perlin is deterministic and bounded")

-- Timeline behavior helpers ---------------------------------------------
local fovMin, fovMax = TimelineMath.NumericRange("FieldOfView", 70)
check(fovMin == 1 and fovMax == 120, "camera FOV uses a camera-safe slider range")
local clockMin, clockMax = TimelineMath.NumericRange("ClockTime", 12)
check(clockMin == 0 and clockMax == 24, "clock time uses a 24-hour slider range")
local arbitraryMin, arbitraryMax = TimelineMath.NumericRange("CustomProperty", 5)
check(arbitraryMin == 0 and arbitraryMax == 10, "unknown numeric channels get a usable dynamic slider range")
check(TimelineMath.RemapLoopPointAfterRemoval(5, 10, 10) == 5, "ripple removal preserves loop points before the span")
check(TimelineMath.RemapLoopPointAfterRemoval(10, 10, 10) == 10, "ripple removal preserves loop points at span start")
check(TimelineMath.RemapLoopPointAfterRemoval(15, 10, 10) == 10, "ripple removal collapses loop points inside span")
check(TimelineMath.RemapLoopPointAfterRemoval(20, 10, 10) == 10, "ripple removal maps span end onto its start")
check(TimelineMath.RemapLoopPointAfterRemoval(25, 10, 10) == 15, "ripple removal shifts later loop points left")
local stationary = { Id = "a", Frame = 10, Value = "stationary" }
local moving = { Id = "b", Frame = 10, Value = "moved" }
local collisionKeys = TimelineMath.ResolveKeyCollisions({ stationary, moving }, { [moving] = true })
check(#collisionKeys == 1 and collisionKeys[1] == moving, "key collision preserves the intentionally moved key")
local duplicateKeys = TimelineMath.ResolveKeyCollisions({ { Id = "c", Frame = 3 }, { Id = "d", Frame = 3 } }, {})
check(#duplicateKeys == 1 and duplicateKeys[1].Id == "d", "legacy duplicate frame collisions resolve deterministically")

-- Utility helpers ------------------------------------------------------
check(Util.Clamp(5, 0, 3) == 3 and Util.Clamp(-1, 0, 3) == 0, "clamp bounds")
check(Util.Round(2.6, 1) == 3 and Util.Round(2.4, 1) == 2, "round to step")
check(Util.Round(2.6, 0) == 2.6, "non-positive round step is a no-op")
check(Util.SnapFrame(7, 5) == 5 and Util.SnapFrame(8, 5) == 10, "snap frame")
check(Util.NearlyEqual(1, 1.0000001) and not Util.NearlyEqual(1, 1.1), "nearly equal")
check(near(Util.Lerp(10, 20, 0.25), 12.5), "lerp")
check(near(Util.Smoothstep(-1), 0) and near(Util.Smoothstep(2), 1), "smoothstep clamps")
check(Util.Sign(10) == 1 and Util.Sign(-10) == -1 and Util.Sign(0) == 0, "sign")
check(Util.Timecode(90, 30) == "00:03:00", "timecode mm:ss:ff")
check(Util.Timecode(3661 * 30, 30) == "1:01:01:00", "timecode includes hours")
check(Util.ParseTime("120", 30) == 120, "parse raw frames")
check(Util.ParseTime("4s", 30) == 120, "parse seconds")
check(Util.ParseTime("1:30", 30) == 2700, "parse mm:ss")
check(Util.ParseTime("01:02:03", 30) == 111690, "parse hh:mm:ss")
check(Util.ParseTime("nonsense", 30) == nil, "reject invalid time")
check(Util.FormatSeconds(45, 30) == "1.50s", "format seconds")
check(Util.FormatSeconds(1800, 30) == "1m 0.0s", "format minutes")
local source = { A = 1, B = { C = 2 } }
local copied = Util.DeepCopy(source)
copied.B.C = 99
check(source.B.C == 2, "deep copy is independent")
source.Self = source
local cyclic = Util.DeepCopy(source)
check(cyclic.Self == cyclic, "deep copy preserves cycles")
check(Util.ShallowCopy(nil).A == nil, "shallow copy handles nil")
check(Util.TableContains({ 1, 2, 3 }, 2) and not Util.TableContains({ 1 }, 4), "table contains")
check(Util.TableIndexOf({ "a", "b" }, "b") == 2, "table index")
local removable = { "a", "b", "c" }
check(Util.TableRemoveValue(removable, "b") and #removable == 2, "table remove value")
check(Util.CountKeys({ A = 1, B = 2 }) == 2, "count keys")
check(Util.FormatNumber(2.6) == "3" and Util.FormatNumber(2.345, 2) == "2.35", "format number")
check(Util.FormatCount(999) == "999" and Util.FormatCount(1500) == "1.5k" and Util.FormatCount(2000000) == "2.0M", "format count")
check(Util.JoinNames({ "a", "b", "c", "d" }, 2) == "a, b +2 more", "join names truncates")
local idA, idB = Util.NewId("test"), Util.NewId("test")
check(idA ~= idB and string.sub(idA, 1, 5) == "test_", "new id is unique and prefixed")

print(("PASS %d / %d"):format(passed, passed + failed))
if failed > 0 then
	error(("%d test(s) failed"):format(failed))
end
