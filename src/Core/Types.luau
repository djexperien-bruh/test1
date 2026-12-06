-- Expanimator Studio — Types
-- Type-only exports describing the runtime data model. Modules use these for
-- readability; the actual tables are plain Luau tables so they can be
-- serialized to JSON and cloned without metatables.

export type SerializedValue = {
	t: string, -- "CF" | "V3" | "C3" | "V2" | "N" | "B" | "S"
	p: { number }?,
	r: { number }?,
	v: { number }?,
}

export type KeyframeData = {
	Id: string,
	Frame: number,
	Value: any,
	Easing: string,
	Direction: string,
	Bezier: { number }?,
	Data: { [string]: any }?,
}

export type ChannelData = {
	Name: string,
	Keys: { KeyframeData },
}

export type ParentBinding = {
	TargetPath: { string }?,
	Target: Instance?,
	FrameA: number,
	FrameB: number,
}

export type TrackData = {
	Id: string,
	Name: string,
	Kind: string,
	Category: string,
	TargetPath: { string }?,
	Target: Instance?,
	Channels: { [string]: ChannelData },
	ChannelOrder: { string },
	ParentBindings: { ParentBinding }?,
	ParentId: string?,
	Expanded: boolean,
	Solo: boolean,
	Muted: boolean,
	Locked: boolean,
	Color: Color3,
	Height: number?,
}

export type ProjectData = {
	Version: number?,
	Name: string,
	FPS: number,
	TotalFrames: number,
	LoopEnabled: boolean,
	LoopIn: number,
	LoopOut: number,
	PlaybackFrame: number,
	Playing: boolean,
	Speed: number,
	Priority: Enum.AnimationPriority,
	Tracks: { TrackData },
}

export type RigJointEntry = {
	Name: string,
	Motor: Motor6D?,
	Part0: BasePart?,
	Part1: BasePart?,
	Rest0: CFrame,
	Rest1: CFrame,
	Kind: string?,
}

export type RigBoneEntry = {
	Name: string,
	Bone: Bone,
}

export type RigData = {
	Model: Model,
	RigType: string, -- "R6" | "R15" | "Custom" | "Skinned"
	Joints: { [string]: RigJointEntry },
	Bones: { [string]: RigBoneEntry },
	FaceControls: Instance?,
	Order: { string },
	Mirror: { [string]: string },
	Humanoid: Humanoid?,
}

export type PoseMap = { [string]: CFrame }

export type Settings = { [string]: any }

export type WiggleConfig = {
	Wave: string?,
	Frequency: number?,
	Amplitude: number?,
	Angular: boolean?,
	Axis: { X: boolean?, Y: boolean?, Z: boolean? }?,
	FalloffIn: number?,
	FalloffOut: number?,
	FalloffRange: { number }?,
	Seed: number?,
}

return nil
