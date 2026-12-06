-- Expanimator — TimelineMath
-- Small deterministic helpers shared by the editor and engine. Kept free of
-- Roblox instance dependencies so edge cases can be exercised in plain Luau.

local TimelineMath = {}

local CHANNEL_RANGES: { [string]: { number } } = {
	Transparency = { 0, 1 },
	LocalTransparencyModifier = { 0, 1 },
	Reflectance = { 0, 1 },
	ClockTime = { 0, 24 },
	TimeOfDay = { 0, 24 },
	FieldOfView = { 1, 120 },
	Brightness = { 0, 10 },
	ExposureCompensation = { -5, 5 },
	Volume = { 0, 10 },
	PlaybackSpeed = { 0, 2 },
	Range = { 0, 60 },
	Size = { 0, 56 },
	Intensity = { 0, 1 },
	Opacity = { 0, 1 },
	Alpha = { 0, 1 },
}

function TimelineMath.NumericRange(channel: string, current: number?): (number, number)
	local known = CHANNEL_RANGES[channel]
	if known then
		return known[1], known[2]
	end
	local value = tonumber(current) or 0
	local radius = math.max(1, math.abs(value))
	return value - radius, value + radius
end

function TimelineMath.RemapLoopPointAfterRemoval(value: number, at: number, count: number): number
	if value <= at then
		return value
	elseif value < at + count then
		return at
	end
	return value - count
end

function TimelineMath.ResolveKeyCollisions(keys: { any }, moving: { [any]: boolean }): { any }
	table.sort(keys, function(a, b)
		if a.Frame == b.Frame then
			return tostring(a.Id) < tostring(b.Id)
		end
		return a.Frame < b.Frame
	end)
	local resolved = {}
	for _, key in ipairs(keys) do
		local previous = resolved[#resolved]
		local bucket = math.floor(key.Frame * 1000 + 0.5)
		if previous and math.floor(previous.Frame * 1000 + 0.5) == bucket then
			-- Prefer a key that was intentionally moved over a stationary key;
			-- ties are deterministic because the input is sorted by frame and id.
			if moving[key] or not moving[previous] then
				resolved[#resolved] = key
			end
		else
			table.insert(resolved, key)
		end
	end
	return resolved
end

return TimelineMath
