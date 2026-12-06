-- Expanimator Studio — Constants
-- Theme tokens, track kinds, channel specifications, easing catalogs and defaults.
-- Every module reads visual/style data from here so the whole studio can be
-- re-themed in one place.

local Constants = {}

Constants.VERSION = "2.1.0"
Constants.VERSION_NAME = "Nova"
Constants.BUILD = "2026.12.1"

local function rgb(hex: string): Color3
	local n = tonumber(hex, 16) or 0
	return Color3.fromRGB(math.floor(n / 0x10000) % 0x100, math.floor(n / 0x100) % 0x100, n % 0x100)
end

Constants.rgb = rgb

-- =====================================================================
-- Theme
-- =====================================================================
Constants.Theme = {
	Base = rgb("0E1116"),
	Bg = rgb("12161D"),
	Panel = rgb("171C24"),
	PanelDark = rgb("12161D"),
	Card = rgb("1F2530"),
	CardHover = rgb("283040"),
	CardActive = rgb("303A4C"),
	Border = rgb("2B3342"),
	BorderLight = rgb("3A4558"),
	Accent = rgb("4CC2FF"),
	AccentDim = rgb("1E6FA8"),
	AccentSoft = rgb("17384D"),
	Text = rgb("E8EDF6"),
	TextDim = rgb("8E99AD"),
	TextFaint = rgb("5E6879"),
	Danger = rgb("FF4D6D"),
	DangerDim = rgb("4A1E28"),
	OK = rgb("35D49A"),
	Warn = rgb("FFB020"),
	WarnDim = rgb("4A3A15"),
	Purple = rgb("B78CFF"),
	Pink = rgb("FF7AB6"),
	Playhead = rgb("FF4D6D"),
	AutoKey = rgb("FF2D55"),
	Selection = rgb("4CC2FF"),
	OnionPast = rgb("FF6B6B"),
	OnionFuture = rgb("4CD964"),
	Grid = rgb("232A36"),
	GridStrong = rgb("2F394A"),

	FontMain = Enum.Font.GothamMedium,
	FontBold = Enum.Font.GothamBold,
	FontBlack = Enum.Font.GothamBlack,
	FontCode = Enum.Font.Code,

	RowHeight = 26,
	ChannelRowHeight = 22,
	HeaderHeight = 30,
	RibbonHeight = 58,
	TransportHeight = 38,
	TrackBarHeight = 30,
	StatusHeight = 26,
	OutlinerWidth = 268,
	DrawerWidth = 312,
	KeySize = 11,
	RulerHeight = 26,
	MinPxPerFrame = 0.35,
	MaxPxPerFrame = 48,
}

-- Alternate accents the user can pick in Settings.
Constants.ACCENTS = {
	{ Name = "Sky", Color = rgb("4CC2FF") },
	{ Name = "Violet", Color = rgb("B78CFF") },
	{ Name = "Mint", Color = rgb("35D49A") },
	{ Name = "Amber", Color = rgb("FFB020") },
	{ Name = "Rose", Color = rgb("FF4D6D") },
	{ Name = "Ice", Color = rgb("9BE7FF") },
}

-- =====================================================================
-- Track kinds
-- =====================================================================
-- Category drives the outliner filter and the color badge.
Constants.CATEGORY_ORDER = { "Rig", "Part", "Camera", "VFX", "Audio", "Event", "Group" }

Constants.CATEGORY_COLORS = {
	Rig = "Rig",
	Part = "Part",
	Camera = "Camera",
	VFX = "VFX",
	Audio = "Audio",
	Event = "Purple",
	Group = "TextDim",
}

Constants.CATEGORY_ICONS = {
	Rig = "R",
	Part = "P",
	Camera = "C",
	VFX = "V",
	Audio = "A",
	Event = "E",
	Group = "G",
}

-- icon: short glyph shown in the outliner; colorKey: Theme key used for badge
Constants.TRACK_KINDS = {
	Rig = { Label = "Rig / Bones", Category = "Rig", Icon = "RIG", ColorKey = "Rig" },
	Part = { Label = "Part / Model", Category = "Part", Icon = "PRT", ColorKey = "Part" },
	Camera = { Label = "Camera", Category = "Camera", Icon = "CAM", ColorKey = "Camera" },
	Cinema = { Label = "Cinema Overlay", Category = "Camera", Icon = "CIN", ColorKey = "Camera" },
	Lighting = { Label = "Lighting", Category = "VFX", Icon = "LGT", ColorKey = "VFX" },
	ColorCorrection = { Label = "Color Correction", Category = "VFX", Icon = "CC", ColorKey = "VFX" },
	Bloom = { Label = "Bloom", Category = "VFX", Icon = "BLM", ColorKey = "VFX" },
	Blur = { Label = "Blur", Category = "VFX", Icon = "BLR", ColorKey = "VFX" },
	DepthOfField = { Label = "Depth of Field", Category = "VFX", Icon = "DOF", ColorKey = "VFX" },
	Atmosphere = { Label = "Atmosphere", Category = "VFX", Icon = "ATM", ColorKey = "VFX" },
	Terrain = { Label = "Terrain Water", Category = "VFX", Icon = "TER", ColorKey = "VFX" },
	Light = { Label = "Light", Category = "VFX", Icon = "LIT", ColorKey = "VFX" },
	Particle = { Label = "Particle Emitter", Category = "VFX", Icon = "FX", ColorKey = "VFX" },
	Highlight = { Label = "Highlight", Category = "VFX", Icon = "HL", ColorKey = "VFX" },
	Beam = { Label = "Beam / Trail", Category = "VFX", Icon = "BM", ColorKey = "VFX" },
	GuiObject = { Label = "Gui Object", Category = "Audio", Icon = "GUI", ColorKey = "Audio" },
	Sound = { Label = "Sound", Category = "Audio", Icon = "SND", ColorKey = "Audio" },
	Subtitle = { Label = "Subtitle", Category = "Audio", Icon = "SUB", ColorKey = "Audio" },
	Marker = { Label = "Markers / Events", Category = "Event", Icon = "EVT", ColorKey = "Event" },
	Group = { Label = "Group", Category = "Group", Icon = "GRP", ColorKey = "Group" },
}

Constants.TRACK_COLORS = {
	rgb("4CC2FF"),
	rgb("FF8A5C"),
	rgb("58D982"),
	rgb("FFC42E"),
	rgb("C77DFF"),
	rgb("FF69B4"),
	rgb("00D6C3"),
	rgb("E55656"),
	rgb("8FA6FF"),
	rgb("B6E35A"),
}

-- =====================================================================
-- Channel specifications
-- =====================================================================
-- Type names: CFrame | Vector3 | Color3 | number | boolean | string |
-- material | vector2 | subtitle | marker | action | soundAction
-- Rig tracks are special: one CFrame channel per joint + "Face/<control>".
Constants.CHANNEL_SPECS = {
	Part = {
		{ Name = "CFrame", Type = "CFrame" },
		{ Name = "Size", Type = "Vector3" },
		{ Name = "Color", Type = "Color3" },
		{ Name = "Transparency", Type = "number" },
		{ Name = "Reflectance", Type = "number" },
		{ Name = "Material", Type = "material" },
		{ Name = "CastShadow", Type = "boolean" },
		{ Name = "Anchored", Type = "boolean" },
	},
	Camera = {
		{ Name = "CFrame", Type = "CFrame" },
		{ Name = "FieldOfView", Type = "number" },
	},
	Cinema = {
		{ Name = "Letterbox", Type = "number" },
		{ Name = "Vignette", Type = "number" },
		{ Name = "Fade", Type = "number" },
	},
	Lighting = {
		{ Name = "ClockTime", Type = "number" },
		{ Name = "Brightness", Type = "number" },
		{ Name = "FogStart", Type = "number" },
		{ Name = "FogEnd", Type = "number" },
		{ Name = "Ambient", Type = "Color3" },
		{ Name = "OutdoorAmbient", Type = "Color3" },
		{ Name = "FogColor", Type = "Color3" },
	},
	ColorCorrection = {
		{ Name = "Brightness", Type = "number" },
		{ Name = "Contrast", Type = "number" },
		{ Name = "Saturation", Type = "number" },
		{ Name = "TintColor", Type = "Color3" },
	},
	Bloom = {
		{ Name = "Intensity", Type = "number" },
		{ Name = "Size", Type = "number" },
		{ Name = "Threshold", Type = "number" },
	},
	Blur = {
		{ Name = "Size", Type = "number" },
	},
	DepthOfField = {
		{ Name = "FarIntensity", Type = "number" },
		{ Name = "NearIntensity", Type = "number" },
		{ Name = "FocusDistance", Type = "number" },
	},
	Atmosphere = {
		{ Name = "Density", Type = "number" },
		{ Name = "Offset", Type = "number" },
		{ Name = "Haze", Type = "number" },
		{ Name = "Glare", Type = "number" },
		{ Name = "Color", Type = "Color3" },
		{ Name = "Decay", Type = "Color3" },
	},
	Terrain = {
		{ Name = "WaterColor", Type = "Color3" },
		{ Name = "WaterReflectance", Type = "number" },
		{ Name = "WaterTransparency", Type = "number" },
		{ Name = "WaterWaveSize", Type = "number" },
		{ Name = "WaterWaveSpeed", Type = "number" },
	},
	Light = {
		{ Name = "Brightness", Type = "number" },
		{ Name = "Range", Type = "number" },
		{ Name = "Angle", Type = "number" },
		{ Name = "Color", Type = "Color3" },
		{ Name = "Enabled", Type = "boolean" },
	},
	Particle = {
		{ Name = "Enabled", Type = "boolean" },
		{ Name = "Rate", Type = "number" },
		{ Name = "Action", Type = "action" },
	},
	Highlight = {
		{ Name = "FillTransparency", Type = "number" },
		{ Name = "OutlineTransparency", Type = "number" },
		{ Name = "FillColor", Type = "Color3" },
		{ Name = "OutlineColor", Type = "Color3" },
	},
	Beam = {
		{ Name = "Brightness", Type = "number" },
		{ Name = "Width0", Type = "number" },
		{ Name = "Width1", Type = "number" },
		{ Name = "Transparency0", Type = "number" },
		{ Name = "Transparency1", Type = "number" },
		{ Name = "Color0", Type = "Color3" },
		{ Name = "Color1", Type = "Color3" },
	},
	Trail = {
		{ Name = "Lifetime", Type = "number" },
		{ Name = "Transparency", Type = "number" },
		{ Name = "Color", Type = "Color3" },
	},
	GuiObject = {
		{ Name = "Position", Type = "Vector3" },
		{ Name = "Size", Type = "Vector3" },
		{ Name = "Rotation", Type = "number" },
		{ Name = "BackgroundTransparency", Type = "number" },
		{ Name = "BackgroundColor3", Type = "Color3" },
	},
	Sound = {
		{ Name = "Volume", Type = "number" },
		{ Name = "PlaybackSpeed", Type = "number" },
		{ Name = "Action", Type = "soundAction" },
	},
	Subtitle = {
		{ Name = "Text", Type = "subtitle" },
	},
	Marker = {
		{ Name = "Events", Type = "marker" },
	},
}

Constants.SOUND_ACTIONS = { "Play", "Stop", "Pause", "Resume" }
Constants.PARTICLE_ACTIONS = { "Emit", "Clear" }
Constants.SUBTITLE_ALIGNS = { "Center", "Left", "Right" }

-- =====================================================================
-- Easing
-- =====================================================================
Constants.EASING_STYLES = {
	"Auto", "Linear", "Sine", "Cubic", "Quart", "Quint", "Exponential",
	"Circular", "Back", "Elastic", "Bounce", "Constant", "Bezier",
}
Constants.CLASSIC_EASING_STYLES = {
	"Linear", "Sine", "Cubic", "Quart", "Quint", "Exponential",
	"Circular", "Back", "Elastic", "Bounce", "Constant", "Bezier",
}
Constants.EASING_DIRECTIONS = { "In", "Out", "InOut", "OutIn" }
Constants.BEZIER_PRESETS = {
	{ Name = "Ease", Values = { 0.25, 0.1, 0.25, 1 } },
	{ Name = "Ease In", Values = { 0.42, 0, 1, 1 } },
	{ Name = "Ease Out", Values = { 0, 0, 0.58, 1 } },
	{ Name = "Snappy", Values = { 0.2, 0.9, 0.3, 1 } },
	{ Name = "Overshoot", Values = { 0.34, 1.56, 0.64, 1 } },
}

-- =====================================================================
-- Playback / editing defaults
-- =====================================================================
Constants.DEFAULT_FPS = 30
Constants.DEFAULT_TOTAL_FRAMES = 150
Constants.DEFAULT_LENGTH_SECONDS = 5
Constants.FPS_PRESETS = { 24, 30, 60, 120 }
Constants.SPEED_PRESETS = { 0.25, 0.5, 1, 2, 4 }
Constants.SNAP_FRAMES = { 1, 5, 10 }
Constants.SNAP_ANGLES = { 1, 5, 15, 45 }
Constants.SNAP_STUDS = { 0.1, 0.25, 0.5, 1 }
Constants.UNDO_LIMIT = 250
Constants.AUTOSAVE_INTERVAL = 60
Constants.MAX_KEYS_RENDERED = 2500
Constants.MAX_TRACKS = 250
Constants.MAX_PROJECTS = 200

Constants.DEFAULT_SETTINGS = {
	Theme = "Dark",
	Accent = "Sky",
	UIScale = 1,
	SnapKeys = true,
	SnapFrames = 1,
	SnapRotate = 15,
	SnapMove = 0.5,
	AxisWorld = false,
	AutoKey = false,
	DefaultEasing = "Auto",
	DefaultDirection = "InOut",
	StepFrames = 1,
	StepOnAutoKey = false,
	RestPoseHold = true,
	AutoSaveInterval = 60,
	AutoSaveEnabled = true,
	ShowTooltips = true,
	ConfirmDelete = true,
	OnionCount = 3,
	OnionOpacity = 0.35,
	ShowMotionPath = true,
	CameraFrustum = true,
	CinemaPreview = true,
	NewKeyAtPlayhead = true,
	FrameSnapPlayback = true,
}

-- =====================================================================
-- Keyboard shortcuts (documentation + handler table)
-- =====================================================================
Constants.HOTKEYS = {
	{ Key = "Space", Action = "Play / Pause", Group = "Playback" },
	{ Key = "Home", Action = "First frame", Group = "Playback" },
	{ Key = "End", Action = "Last key", Group = "Playback" },
	{ Key = "Left / Right", Action = "Previous / next frame (Shift = 10)", Group = "Playback" },
	{ Key = "J / K", Action = "Previous / next key", Group = "Playback" },
	{ Key = "Tab", Action = "Toggle loop", Group = "Playback" },
	{ Key = "[ / ]", Action = "Set loop in / out at playhead", Group = "Playback" },
	{ Key = "Enter", Action = "Key bound joint / object", Group = "Keying" },
	{ Key = "Shift+Enter", Action = "Key whole pose", Group = "Keying" },
	{ Key = "A", Action = "Toggle Auto-Key", Group = "Keying" },
	{ Key = "G", Action = "Reset pose", Group = "Keying" },
	{ Key = "M", Action = "Split at playhead", Group = "Keying" },
	{ Key = "B", Action = "Toggle onion skin", Group = "View" },
	{ Key = "N", Action = "Stamp onion frame", Group = "View" },
	{ Key = "C", Action = "Toggle camera preview", Group = "View" },
	{ Key = "Ctrl+H", Action = "Cinema hide UI", Group = "View" },
	{ Key = "F", Action = "Fit timeline", Group = "View" },
	{ Key = "*", Action = "Add marker", Group = "View" },
	{ Key = "Q / R / T / I", Action = "Select / Rotate / Move / IK tool", Group = "Tools" },
	{ Key = "L", Action = "Local / World axes", Group = "Tools" },
	{ Key = "Ctrl+Z / Ctrl+Y", Action = "Undo / redo", Group = "Edit" },
	{ Key = "Ctrl+C / X / V", Action = "Copy / cut / paste keys", Group = "Edit" },
	{ Key = "Delete", Action = "Delete selected keys", Group = "Edit" },
	{ Key = "Ctrl+A", Action = "Select all keys", Group = "Edit" },
	{ Key = "Ctrl+G / Ctrl+U", Action = "Group / ungroup tracks", Group = "Edit" },
	{ Key = "Ctrl+R", Action = "Mirror pose", Group = "Edit" },
	{ Key = "Ctrl+S", Action = "Save project", Group = "Project" },
	{ Key = "Ctrl+P", Action = "Command palette", Group = "Project" },
	{ Key = "Ctrl+N", Action = "New project", Group = "Project" },
	{ Key = "?", Action = "Shortcut help", Group = "Project" },
}

Constants.PRIORITIES = { "Idle", "Movement", "Action", "Action2", "Action3", "Action4" }

Constants.FACE_CONTROLS = {
	"JawOpen", "JawLeft", "JawRight",
	"MouthSmileLeft", "MouthSmileRight", "MouthFrownLeft", "MouthFrownRight",
	"MouthDimpleLeft", "MouthDimpleRight", "MouthPressLeft", "MouthPressRight",
	"MouthPucker", "MouthLowerDownLeft", "MouthLowerDownRight",
	"MouthUpperUpLeft", "MouthUpperUpRight", "MouthLeft", "MouthRight",
	"MouthShrugUpper", "MouthShrugLower",
	"BrowDownLeft", "BrowDownRight", "BrowInnerUp", "BrowOuterUpLeft", "BrowOuterUpRight",
	"EyeBlinkLeft", "EyeBlinkRight", "EyeLookDownLeft", "EyeLookDownRight",
	"EyeLookInLeft", "EyeLookInRight", "EyeLookOutLeft", "EyeLookOutRight",
	"EyeLookUpLeft", "EyeLookUpRight", "EyeSquintLeft", "EyeSquintRight",
	"EyeWideLeft", "EyeWideRight", "CheekPuff", "CheekSquintLeft", "CheekSquintRight",
	"NoseSneerLeft", "NoseSneerRight", "TongueOut", "ChinRaiseLeft", "ChinRaiseRight",
	"NeckTwistLeft", "NeckTwistRight", "CornersMouthLeft", "CornersMouthRight",
	"UpperLipRaiseLeft", "UpperLipRaiseRight",
}

-- =====================================================================
-- Tiny helpers
-- =====================================================================
function Constants.KindInfo(kind: string)
	return Constants.TRACK_KINDS[kind] or { Label = kind, Category = "VFX", Icon = "?", ColorKey = "VFX" }
end

function Constants.TrackColor(index: number): Color3
	return Constants.TRACK_COLORS[((index - 1) % #Constants.TRACK_COLORS) + 1]
end

function Constants.PriorityEnum(name: string?): Enum.AnimationPriority
	local ok, value = pcall(function()
		return Enum.AnimationPriority[name or "Action"]
	end)
	return ok and value or Enum.AnimationPriority.Action
end

return Constants
