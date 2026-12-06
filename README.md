# Expanimator

**A Moon Animator 2-style animation and cutscene studio for Roblox Studio — rebuilt from scratch as a dockable, dependency-free plugin.**

Expanimator is the successor to ExpAnimator Studio. It keeps the workflow that made the original useful — rig posing, a dope sheet, keying, IK, pose tools and one-click export — and rebuilds the implementation around a safer data model, a real undo history, transactional export, a standalone cutscene runtime and a substantially more polished editor shell.

- Version: **2.1.0 "Nova"**
- Build: **2026.12.1**
- Source: 26 Luau files, about 15,000 lines
- License: **GPL-3.0** (see [LICENSE](LICENSE))

---

## Highlights

| Area | What Expanimator provides |
| --- | --- |
| Timeline | Frame-accurate dope sheet, per-joint and per-property channels, multi-select, marquee selection, key dragging, snapping, keyframe inspector, interactive Bezier editor, ripple insert/remove, loop-range shading, copy/cut/paste, undo/redo |
| Rigging | R6, R15, custom Motor6D rigs, skinned Bone rigs, facial controls, rest-pose safety, mirroring, two-bone IK and FABRIK |
| Animation tools | Smart keying, auto-key, breakdown, retime, scale, reverse, offset, smooth, split, fill, seamless loops, wiggle, dynamic parenting, track groups |
| Scene animation | Camera, Lighting, Terrain, ColorCorrection, Bloom, Blur, DepthOfField, Atmosphere, lights, particles, beams/trails, highlights, sounds, GUI objects |
| Cutscenes | Camera tracks, cinema letterbox/vignette/fade, subtitles, markers/events, runtime player, exported playable package |
| Projects | Project hub, search/sort, rename/duplicate/delete, JSON import/export, legacy KeyframeSequence import, auto-save and recovery |
| Export | `KeyframeSequence`, `CurveAnimation`, and a self-contained cutscene package with `SceneData`, `RuntimePlayer` and a play script |
| Editor UX | Responsive toolbar and drawer tabs, horizontally navigable dope sheet, searchable outliner with empty state, bounded dropdowns, command palette, keyboard shortcuts, cinema mode, onion skin, themes/accents, UI scaling, toasts and preflight checks |

Everything is programmatic Luau. There are no image assets, no external modules, no HTTP dependencies, and no `loadstring`.

---

## Install

### Option A — direct `.rbxmx` plugin (recommended)

1. Download **[dist/Expanimator.rbxmx](dist/Expanimator.rbxmx)**.
2. Open Roblox Studio once so it creates the Plugins folder.
3. Copy the file into the Studio Plugins folder:
   - **Windows:** `%LOCALAPPDATA%\Roblox\Plugins`
   - **macOS:** `~/Library/Application Support/Roblox/Plugins`
   - Or use **Plugins tab → Plugins Folder** in Studio.
4. Restart Studio.
5. Click the **Expanimator** toolbar button.

`dist/Expanimator_Legacy.rbxmx` is provided for older Studio versions that do not support `RunContext = Plugin`. Use the modern file unless Studio refuses to run the plugin.

> Close Studio before replacing the file. Studio locks loaded plugin files on some platforms.

### Option B — build from source with Rojo

The repository includes [default.project.json](default.project.json). Build it with Rojo, then place the resulting model in the Studio Plugins folder (or use a local plugin workflow):

```bash
rojo build default.project.json -o Expanimator.rbxmx
```

The tree is a `Folder` named `Expanimator` containing `MainPlugin` and the `Core`, `Data`, `Animation`, `Export`, `View` and `UI` ModuleScript folders. Keep that folder structure intact: all requires are relative.

### Option C — build the `.rbxmx` directly

No external Python packages are required:

```bash
python3 scripts/build_rbxmx.py
```

Outputs:

- `dist/Expanimator.rbxmx` — modern plugin (`RunContext = Plugin`)
- `dist/Expanimator_Legacy.rbxmx` — legacy plugin (`RunContext = Legacy`)
- `default.project.json` — refreshed Rojo tree

---

## Quick start

1. Open the plugin and press **New**. Give the project a name, FPS and length. Select a character first if you want it added as a track immediately.
2. Select a rig, part, camera, light or effect in the Explorer and press **+ Track** (or **+** in the outliner).
3. Choose a tool: **Select**, **Move**, **Rotate** or **IK**. Click a limb to bind its joint.
4. Pose at the current frame, then press **Enter** to key the bound joint, or **Shift+Enter** to key the whole rig.
5. Move the playhead, pose again, key again. Turn on **Auto-Key** if you want every gizmo drag to create a key.
6. Use the right drawer to inspect easing, open the **Rig** map, save poses, weld accessories, insert characters or export.
7. Press **Ctrl+S** to save. Projects live in `ServerStorage/ExpanimatorSaves` inside the place.

The first launch opens the **Project Hub** instead of an empty timeline.

---

## Editor layout

```
┌──────────────────────────────────────────────────────────────────────────┐
│ Header: project name, New / Open / Save / Export, Undo / Redo, palette   │
├──────────────────────────────────────────────────────────────────────────┤
│ Toolbar: Select / Move / Rotate / IK · +Track · Special · Auto-Key · ...  │
├───────────────┬──────────────────────────────────────────┬───────────────┤
│ Outliner      │ Transport + ruler + dope sheet            │ Tools drawer  │
│ tracks        │ keys, channels, playhead, markers         │ Inspector     │
│ filter        │                                           │ Rig           │
│               │                                           │ Poses         │
│               │                                           │ Weld          │
│               │                                           │ Cast          │
│               │                                           │ Export        │
│               │                                           │ Setup         │
├───────────────┴──────────────────────────────────────────┴───────────────┤
│ Status bar: messages, key/track counts, version                           │
└──────────────────────────────────────────────────────────────────────────┘
```

The panel is a `DockWidgetPluginGui`: dock it, float it, or resize it. UI scale is adjustable in **Setup**.

---

## Keyboard shortcuts

Shortcuts work while the Expanimator widget is open. Typing in a text field is never intercepted. `Ctrl` means `Ctrl` on Windows/Linux and `Cmd` on macOS.

| Shortcut | Action |
| --- | --- |
| `Space` | Play / pause |
| `Home` | Go to frame 0 |
| `End` | Go to the last key |
| `Left` / `Right` | Previous / next frame (`Shift` = 10 frames) |
| `J` / `K` | Previous / next key |
| `Tab` | Toggle loop |
| `[` / `]` | Set loop in / out at the playhead |
| `Enter` | Key the bound joint or selected track |
| `Shift+Enter` | Key the whole rig / pose |
| `A` | Toggle Auto-Key |
| `G` | Apply the rest pose to the selected rig |
| `M` | Split at the playhead |
| `B` | Toggle onion skin |
| `N` | Stamp / refresh onion frames |
| `C` | Toggle camera preview |
| `Ctrl+H` | Enter / leave cinema mode (hide the editor UI) |
| `F` | Fit the timeline |
| `*` | Add a marker at the playhead |
| `Q` / `R` / `T` / `I` | Select / Rotate / Move / IK tool |
| `L` | Toggle local / world axes |
| `Ctrl+Z` / `Ctrl+Y` | Undo / redo |
| `Ctrl+Shift+Z` | Redo |
| `Ctrl+C` / `Ctrl+X` / `Ctrl+V` | Copy / cut / paste selected keys |
| `Delete` / `Backspace` | Delete selected keys |
| `Ctrl+A` | Select all keys |
| `Ctrl+G` / `Ctrl+U` | Group / ungroup tracks |
| `Ctrl+R` | Mirror pose |
| `Ctrl+S` | Save project |
| `Ctrl+P` or `Ctrl+K` | Command palette |
| `Ctrl+N` | Project Hub / new project |
| `Shift+/` (`?`) | Shortcut help |
| `Escape` | Clear key selection |

Cinema mode leaves a small **“Cinema mode — Ctrl+H to exit”** button in the corner, so the editor can always be restored even if the keyboard handler loses focus.

---

## Feature guide

### Timeline and keying

- Frame-accurate ruler with major/minor ticks, scrubbing and automatic horizontal scroll compensation.
- Track rows with expand/collapse, per-channel rows, mute, solo, lock, rename, colour and height controls.
- Key diamonds with multi-select, shift-click additive selection, drag-to-retime, marquee selection and per-key easing.
- Copy, cut, paste, duplicate, delete, select-all and move selected keys.
- Snap-to-frame and configurable step size; auto-key on gizmo drags.
- Rest-pose hold: the first key after frame 0 also keys the rest pose at frame 0, preventing a pop at playback start.
- Auto-easing by default, with a full easing library: Linear, Sine, Cubic, Quart, Quint, Exponential, Circular, Back, Elastic, Bounce, Constant and custom cubic Bezier.
- Undo/redo with labelled history entries and a configurable history depth.
- Large projects are capped at 2,500 rendered key diamonds to keep Studio responsive; selected keys are always drawn.

### Rigs and posing

- **R6, R15, custom and skinned** rigs are discovered automatically.
- Motor6D edit-mode posing uses `C0 = Rest0 * Transform`; runtime and export use `Transform`.
- Rest C0 is cached on each joint (`ExpanimatorRestC0` attribute), so a rig saved mid-pose still resets correctly.
- Bone posing uses `Bone.Transform`; bone world pivots are handled separately from Motor6D joints.
- Facial controls are exposed as `Face/<control>` channels when a `FaceControls` instance exists.
- Mirror pose swaps left/right joints and reflects CFrames across the root X axis.
- Two-bone IK (cosine law) and FABRIK chain solving.
- Joint picking by part, accessory or nearest bone; selecting a Motor6D or Bone in the Explorer also binds it.
- Rest pose reset, pose capture, pose library, copy/paste/paste-mirrored poses.

### Animation operations

| Operation | Purpose |
| --- | --- |
| Breakdown | Blend between the previous and next key at 0–100% |
| Retime / Time stretch | Change timing around an anchor frame |
| Scale selected | Scale key spacing |
| Reverse | Reverse a key range |
| Offset | Shift keys by a number of frames |
| Smooth all | Rebuild easing across selected channels |
| Split | Split or subdivide keys at the playhead |
| Fill | Bake a channel every frame between two frames |
| Seamless loop | Close a loop range and duplicate boundary keys |
| Wiggle | Deterministic procedural noise baked onto numeric/CFrame channels |
| Dynamic parenting | Re-parent a track's target for a frame range |
| Group / ungroup | Organise tracks without changing animation data |
| Duplicate track | Copy a track and its keys |

### Scene, camera and cutscene tracks

Expanimator can animate more than rigs:

- **Part / Model:** CFrame, Size, Color, Transparency, Reflectance, Material, CastShadow, Anchored.
- **Camera:** CFrame and FieldOfView.
- **Lighting:** ClockTime, Brightness, FogStart, FogEnd, Ambient, OutdoorAmbient, FogColor.
- **Post-processing:** ColorCorrection, Bloom, Blur, DepthOfField.
- **Atmosphere:** Density, Offset, Haze, Glare, Color, Decay.
- **Terrain water:** colour, reflectance, transparency, wave size/speed.
- **Lights, particles, beams/trails, highlights, sounds and GUI objects.**
- **Cinema overlay:** letterbox, vignette and fade values.
- **Subtitles:** text, duration and alignment.
- **Markers/events:** named events with optional string payload.

The viewport shows a live camera frustum, motion path and onion-skin ghosts while editing. Overlays are hidden automatically while the plugin widget is closed and during playback (onion skin), so they never clutter the scene or tank performance.

### Projects and persistence

- Project Hub with search, sort, metadata, rename, duplicate and delete.
- Saves stored in `ServerStorage/ExpanimatorSaves` as readable JSON.
- Format version 2 with tagged value encoding for CFrame, Vector3, Color3, UDim2, numbers, booleans, strings and enums.
- Automatic target relinking by instance path; missing targets are preserved and reported.
- Auto-save every 60 seconds by default, plus recovery of the auto-save.
- Import legacy projects and `KeyframeSequence` animations.
- Export/import a project as JSON for version control or sharing.
- Silent auto-saves do not spam the undo history.

### Export

1. **KeyframeSequence** for rig tracks. Poses are written as a real part hierarchy (`HumanoidRootPart › LowerTorso › …`), not a flat list. Easing style/direction, loop flag, priority and markers are included.
2. **CurveAnimation** for Part tracks. Writes FloatCurve X/Y/Z plus an EulerRotationCurve in radians.
3. **Cutscene package** under `ReplicatedStorage/ExpanimatorCutscenes/<name>`:
   - `SceneData` — ModuleScript containing the baked scene table.
   - `RuntimePlayer` — standalone ModuleScript runtime.
   - `PlayCutscene` — Script that requires the runtime and plays it.
   - `README` — StringValue with usage notes.
4. **Preflight** checks for missing targets, empty tracks, unsupported values and export problems before writing.

Cutscene export is transactional: a failed export does not destroy the previous successful cutscene, and partially built containers are cleaned up.

The runtime supports rigs, parts, cameras, lighting, terrain, sounds, particles, GUI objects, cinema, subtitles and markers. Connect `runtime.MarkerFired` to react to events:

```lua
local RuntimePlayer = require(ReplicatedStorage.ExpanimatorCutscenes.MyScene.RuntimePlayer)
local runtime = RuntimePlayer.new()
runtime.MarkerFired:Connect(function(name, value)
    print("Marker:", name, value)
end)
runtime:Play()
```

---

## Compatibility notes

- Requires a modern Roblox Studio with plugin support.
- Rigs need `Motor6D`s or `Bone`s; Humanoids are optional.
- Edit-mode audio previews are cloned inside the DockWidget because Studio silences Sounds parented in Workspace during edit mode.
- DataModel mutations are wrapped in `ChangeHistoryService` recordings where available, with a `SetWaypoint` fallback.
- No deprecated BodyMovers, no HTTP requests, no `loadstring`, and no legacy `wait`/`spawn`/`delay`.
- The plugin only touches the global `plugin` object from `MainPlugin`; all other modules receive it through `ctx`.

---

## Repository layout

```
src/
  MainPlugin.server.luau        Plugin entry point: toolbar, DockWidget, module graph
  Core/
    Constants.luau              Theme, track kinds, channels, settings, hotkeys
    Types.luau                  Shared type aliases
    Signal.luau                 Lightweight signal implementation
    Trove.luau                  Cleanup helper
    Util.luau                   IDs, timecode, math, tables, instance paths
    History.luau                Undo/redo snapshot stack
  Data/
    ValueCodec.luau             Tagged value encoding/decoding
    ProjectSerializer.luau      Project -> table/JSON and back
    ProjectStore.luau           ServerStorage saves, auto-save, legacy import
  Animation/
    Interpolation.luau          Easing, Bezier, sampling, wiggle
    RigController.luau          Rig discovery, posing, IK, mirroring
    PoseLibrary.luau            Named pose presets
    CharacterInserter.luau      R6/R15/custom character insertion
    EasyWeld.luau               Accessory/prop welding
    TimelineEngine.luau         Project state, tracks, keys, playback, operations
  Export/
    Exporter.luau               KeyframeSequence, CurveAnimation, cutscene packages
    RuntimePlayer.luau          Standalone cutscene runtime
    RuntimeSource.luau          Generated embedded runtime string
  View/
    Gizmos.luau                 Move/rotate handles, IK gizmos
    Overlays.luau               Onion skin, motion path, frustum, cinema/subtitles
    Picker.luau                 Viewport picking for tracks and joints
  UI/
    UIBuilder.luau              Programmatic widget kit
    TimelineUI.luau             Editor shell and keyboard shortcuts
    ToolsDrawerUI.luau          Inspector, Rig, Poses, Weld, Cast, Export, Setup
    DialogsUI.luau              Project Hub, settings, help, palette, confirmations
scripts/
  build_rbxmx.py                Build .rbxmx packages and Rojo project
  parts/TimelineEngine.*.luau   Engine source fragments concatenated into src
tests/
  test_build.py                 Package, XML, source and compile checks
  test_pure.luau                Pure-Luau unit tests
dist/
  Expanimator.rbxmx             Modern plugin build
  Expanimator_Legacy.rbxmx      Legacy plugin build
```

`src/Animation/TimelineEngine.luau` is generated by concatenating `scripts/parts/TimelineEngine.core.luau` and `scripts/parts/TimelineEngine.edit.luau`. Edit the fragments, then rebuild:

```bash
cat scripts/parts/TimelineEngine.core.luau scripts/parts/TimelineEngine.edit.luau \
  > src/Animation/TimelineEngine.luau
```

---

## Build and test

### Requirements

- Python 3.10+
- A Luau CLI toolchain: `luau` and `luau-compile` on your PATH, or point `LUAU_COMPILE` at the compiler binary and `LUAU` at the interpreter.
- Optional: Rojo for `default.project.json`.

### Commands

```bash
# Rebuild the plugin packages
python3 scripts/build_rbxmx.py

# Package, XML, module-set and compile checks
python3 tests/test_build.py

# Pure-Luau unit tests
luau tests/test_pure.luau

# Compile every source file
for f in $(find src -name '*.luau'); do luau-compile "$f" >/dev/null || echo "FAIL $f"; done
```

The test suite currently reports **PASS 482/482** for the package build (which also runs the pure suite) and **PASS 81/81** for the pure-Luau unit tests. It validates:

- both `.rbxmx` files are valid version-4 XML with real CDATA source;
- a second build is byte-for-byte deterministic;
- every module is present exactly once, in the correct folder, and compiles;
- `MainPlugin` has the correct `RunContext`, is enabled and publishes `ctx.Widget`;
- the Rojo tree is well-formed;
- no `loadstring`, global `wait`, `spawn` or `delay` slipped in;
- keyboard shortcuts, cinema mode, overlay visibility and serializer hardening are wired;
- the keyframe inspector, interactive Bezier editor, ripple insert/remove and loop-range overlays are present in the packaged plugin;
- UI navigation, filtered outliner state, dropdown dismissal, numeric inspector ranges, active-channel selection and track-scoped breakdown are wired into both packages;
- timeline engine packaging is regenerated from its canonical source fragments, preventing stale combined code from shipping;
- ripple loop remapping and duplicate-key collision behavior are covered by deterministic helper tests;
- easing, interpolation, utility helpers and signal lifecycles pass 81 focused pure-Luau assertions;
- the removed third-party notice file is absent and no document references it;
- documentation, changelog and licensing files are present and consistent.

These automated checks do not emulate Roblox Studio's live GUI/input/runtime environment. Run the manual smoke-test checklist in Studio before relying on a production animation or export.

---

## Design principles

1. **One owner for `plugin`.** Only `MainPlugin` touches the global; everything else receives dependencies through `ctx`.
2. **Rest pose is sacred.** C0 snapshots are never overwritten, and Stop/Unload restore the exact rest pose.
3. **Preview safely.** Overlays live in dedicated folders or CoreGui, are non-archivable, and are removed on close/unload.
4. **Make destructive work recoverable.** Undo snapshots, transactional export, guarded pcall boundaries and ChangeHistory recordings.
5. **Keep Studio responsive.** Overlay rebuilds are coalesced, UI refreshes are debounced, onion skin is skipped during playback, and the dope sheet has a render cap.
6. **Fail visibly, not silently.** Every user-facing operation reports through status/toast notifications, and errors include the failing operation.

---

## Known limitations

- Exporting a `KeyframeSequence` is intentionally a rig feature; Part tracks use `CurveAnimation` or the cutscene runtime.
- The cutscene package is designed for `ReplicatedStorage`; it does not automatically publish a place or create a RemoteEvent.
- The runtime is a player-side runtime, not a full video encoder.
- Studio's plugin API differs slightly between versions. The legacy build is provided as a fallback, not as a guarantee for very old Studio releases.

---

## License

Expanimator is distributed under the **GNU General Public License v3.0**. See [LICENSE](LICENSE).


Thanks to the Roblox Studio plugin community and to everyone who tested, reported bugs and suggested features.
