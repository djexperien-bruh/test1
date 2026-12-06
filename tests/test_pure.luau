-- Expanimator Studio — pure unit tests
-- Run with: luau tests/test_pure.luau
-- These tests cover modules that do not depend on Roblox instances.

-- The standalone Luau VM has no `warn` global; Signal uses it for listener errors.
if not warn then
	warn = print
end

local Interpolation = require("../src/Animation/Interpolation")
local Signal = require("../src/Core/Signal")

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

print(("PASS %d / %d"):format(passed, passed + failed))
if failed > 0 then
	error(("%d test(s) failed"):format(failed))
end
