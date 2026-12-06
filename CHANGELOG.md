# Changelog

All notable changes to Expanimator are documented here. The project follows semantic versioning for the plugin package.

## [2.1.0] — 2026-12-06

Usability and reliability update following a focused UI and behavior audit.

### Changed

- Made the timeline sheet scroll both horizontally and vertically, and placed overflow toolbar controls in a horizontal scroller for narrow dock widths.
- Made the tools drawer tabs horizontally scrollable and improved header sizing/truncation for constrained layouts.
- Tightened outliner filtering to compact visible tracks and show a clear empty state when no rows match.
- Moved dropdowns into a bounded top-level popup with outside-click dismissal; hover restoration now respects active/selected button colors.
- Numeric inspector sliders now use channel-aware ranges while retaining direct numeric entry beyond slider limits.
- Selecting a key activates its owning track/channel, and breakdown operations are scoped to that selected target.

### Fixed

- Ripple removal now remaps loop boundaries through deleted spans consistently.
- Key nudges use collision-safe movement so they cannot create ambiguous duplicate timestamps.
- The package build now regenerates the combined TimelineEngine from canonical source fragments, preventing stale code from shipping.

### Testing

- Expanded package integration checks to **482/482** and pure-Luau assertions to **81/81**; all source modules compile and both modern and legacy `.rbxmx` builds are deterministic.
- These checks do not replace a manual Roblox Studio GUI, input, playback and export smoke test.

## [2.0.0] — 2026-12-06

First public release, codename **Nova**.

### Added

- Dockable Moon Animator-style studio with header, toolbar, transport, outliner, dope sheet, right-hand tools drawer and status bar.
- Frame-accurate timeline engine with tracks, channels, keys, selection sets, markers, subtitles, cinema state and undo/redo history.
- R6, R15, custom Motor6D and skinned Bone rig support, including rest-pose caching, mirroring, facial controls, two-bone IK and FABRIK.
- Pose library, character inserter, EasyWeld accessory welding and rig-map tools.
- Scene tracks for parts/models, cameras, lighting, terrain, post-processing, atmosphere, lights, particles, beams/trails, highlights, sounds and GUI objects.
- KeyframeSequence export with a real part hierarchy, Pose easing, loop/priority and markers.
- CurveAnimation export for part tracks with FloatCurve X/Y/Z and EulerRotationCurve in radians.
- Transactional cutscene export to `ReplicatedStorage/ExpanimatorCutscenes` with SceneData, standalone RuntimePlayer, play script and README.
- Standalone runtime with playback, looping, speed, markers, camera, audio, particles, GUI, cinema and subtitles.
- Project Hub with search, sort, metadata, rename, duplicate, delete, JSON import/export, legacy project import and auto-save recovery.
- Project saves in `ServerStorage/ExpanimatorSaves`, format version 2, tagged value codec and target relinking.
- Command palette, full keyboard shortcut set, shortcut help, settings, themes/accents, UI scaling and toasts.
- Onion skin, motion path, camera frustum, cinema letterbox/vignette/fade and subtitle HUD overlays.
- Preflight export checks and export statistics.
- Automated package tests and pure-Luau unit tests (71 pure-Luau assertions plus package/XML/compile validation).
- Keyframe Inspector: selected-key list, frame nudging, easing style/direction, breakdown weight and an interactive cubic-Bezier editor with presets and draggable handles.
- Ripple time editing: insert/remove a span at the playhead and move every later key, marker and subtitle; loop points follow the edit.
- Loop-range shading with IN/OUT labels on the ruler and accent bands across the dope sheet.

### Changed

- Rebuilt the original feature set from scratch around a single engine state hub instead of scattered modules.
- Edit-mode posing uses `Motor6D.C0 = Rest0 * Transform`; runtime/export uses `Motor6D.Transform`.
- All module dependencies are injected through `ctx`; only `MainPlugin` touches the global `plugin` object.
- Export is transactional: a failed cutscene export leaves the previous successful package intact.

### Fixed

- `.rbxmx` packaging now emits real CDATA source instead of escaped text.
- Corrected `string.gsub` multi-return usage in time parsing and limb lookup.
- Silent auto-saves no longer create undo-history entries.
- Character insertion cleans up a partially created model on spawn failure.
- Playback speed is normalized and clamped safely.
- Timeline key dragging uses global mouse movement plus a UserInputService fallback; undo is pushed only when a key actually moves.
- Shift-click now adds to the key selection instead of replacing it.
- Ruler scrubbing and marquee selection use local content coordinates and compensate for horizontal scrolling.
- Slider dragging maps local X coordinates correctly.
- Malformed channel key lists and parent-binding entries are ignored safely during deserialization.
- Cutscene export no longer deletes the previous package before the new package is built.
- Gizmo proxy is parented under the camera, is non-archivable and never pollutes the user's workspace.
- Viewport picking, gizmos and overlays are disabled while the studio widget is closed.
- Onion skin is skipped during playback, overlay rebuilds are coalesced, UI refreshes are debounced and the dope sheet has a render cap.
- Keyboard shortcuts are bound to the widget containers and UserInputService with duplicate-press de-duplication and viewport-safe filtering.
- Cinema mode provides an on-screen restore button in case keyboard focus is lost.
- Added missing `ctx.Widget` publication so the UI, dialogs and shortcuts can initialize correctly.

### Security

- No `loadstring`, HTTP requests, global `wait`/`spawn`/`delay`, or deprecated BodyMovers.
- DataModel mutations are pcall-guarded and recorded through ChangeHistoryService where available.
