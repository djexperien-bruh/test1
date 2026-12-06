#!/usr/bin/env python3
"""Build and validate the Expanimator .rbxmx plugin package.

Run from the repository root:
    python3 tests/test_build.py
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
DIST = ROOT / "dist"
_configured_compiler = os.environ.get("LUAU_COMPILE") or shutil.which("luau-compile")
LUAU_COMPILE = Path(_configured_compiler or "/home/ubuntu/work/luau-src/luau-compile")
_configured_runtime = os.environ.get("LUAU") or shutil.which("luau") or str(LUAU_COMPILE.parent / "luau")
LUAU = Path(_configured_runtime)
MODULE_DIRS = ["Core", "Data", "Animation", "Export", "View", "UI"]

passed = 0
failed = 0


def check(condition: bool, message: str) -> None:
    global passed, failed
    if condition:
        passed += 1
        print(f"ok   {message}")
    else:
        failed += 1
        print(f"FAIL {message}")


def compile_source(source: str, name: str) -> tuple[bool, str]:
    with tempfile.NamedTemporaryFile("w", suffix=".luau", encoding="utf-8", delete=False) as handle:
        handle.write(source)
        path = handle.name
    try:
        result = subprocess.run(
            [str(LUAU_COMPILE), path],
            capture_output=True,
            timeout=60,
        )
        return result.returncode == 0, result.stderr.decode("utf-8", errors="replace").strip()
    finally:
        Path(path).unlink(missing_ok=True)


def child_name(item: ET.Element) -> str:
    props = item.find("Properties")
    if props is None:
        return ""
    name = props.find("string[@name='Name']")
    return name.text or "" if name is not None else ""


def prop(item: ET.Element, tag: str, name: str) -> str | None:
    props = item.find("Properties")
    if props is None:
        return None
    node = props.find(f"{tag}[@name='{name}']")
    return node.text if node is not None else None


def walk(items: list[ET.Element], path: str = "") -> dict[str, ET.Element]:
    found: dict[str, ET.Element] = {}
    seen: set[str] = set()
    for item in items:
        name = child_name(item)
        assert name, f"item under {path!r} has no Name"
        check(name not in seen, f"no duplicate sibling name {path}/{name}")
        seen.add(name)
        full = f"{path}/{name}" if path else name
        found[full] = item
        found.update(walk(item.findall("Item"), full))
    return found


def test_package(path: Path, expected_context: int) -> None:
    check(path.exists(), f"{path.name} exists")
    root = ET.parse(path).getroot()
    check(root.tag == "roblox" and root.get("version") == "4", f"{path.name} is a version 4 rbxmx")

    items = walk(root.findall("Item"))
    check("Expanimator" in items, f"{path.name} has an Expanimator folder")
    check(items["Expanimator"].get("class") == "Folder", f"{path.name} root is a Folder")

    main = items.get("Expanimator/MainPlugin")
    check(main is not None, f"{path.name} contains MainPlugin")
    if main is not None:
        check(main.get("class") == "Script", f"{path.name} MainPlugin is a Script")
        check(prop(main, "token", "RunContext") == str(expected_context),
              f"{path.name} RunContext is {expected_context}")
        check(prop(main, "bool", "Disabled") == "false", f"{path.name} MainPlugin is enabled")
        source = prop(main, "ProtectedString", "Source") or ""
        check("plugin:CreateToolbar" in source, f"{path.name} MainPlugin creates the toolbar")
        check("CreateDockWidgetPluginGuiAsync" in source, f"{path.name} MainPlugin creates the dock widget")
        check("ctx.Widget = widget" in source, f"{path.name} MainPlugin publishes the widget in ctx")

    timeline = items.get("Expanimator/UI/TimelineUI")
    if timeline is not None:
        timeline_source = prop(timeline, "ProtectedString", "Source") or ""
        check("BindShortcuts" in timeline_source, f"{path.name} TimelineUI binds keyboard shortcuts")
        check("HandleShortcut" in timeline_source, f"{path.name} TimelineUI handles keyboard shortcuts")
        check("ToggleCinemaHide" in timeline_source, f"{path.name} TimelineUI supports cinema mode")

    overlays = items.get("Expanimator/View/Overlays")
    if overlays is not None:
        overlays_source = prop(overlays, "ProtectedString", "Source") or ""
        check("IsActive" in overlays_source, f"{path.name} overlays follow widget visibility")

    serializer = items.get("Expanimator/Data/ProjectSerializer")
    if serializer is not None:
        serializer_source = prop(serializer, "ProtectedString", "Source") or ""
        check('type(data.Keys) == "table"' in serializer_source,
              f"{path.name} serializer guards malformed channel keys")

    engine = items.get("Expanimator/Animation/TimelineEngine")
    if engine is not None:
        engine_source = prop(engine, "ProtectedString", "Source") or ""
        check("function TimelineEngine:InsertTime" in engine_source,
              f"{path.name} engine supports ripple insert")
        check("function TimelineEngine:RemoveTime" in engine_source,
              f"{path.name} engine supports ripple remove")
        check("function TimelineEngine:NudgeSelectedKeys" in engine_source,
              f"{path.name} engine supports selected-key nudging")
        check(engine_source.count("function TimelineEngine:InsertTime(") == 1,
              f"{path.name} InsertTime is defined exactly once")

    drawer = items.get("Expanimator/UI/ToolsDrawerUI")
    if drawer is not None:
        drawer_source = prop(drawer, "ProtectedString", "Source") or ""
        check("function ToolsDrawer:BuildKeyInspector" in drawer_source,
              f"{path.name} inspector edits selected keys")
        check("function ToolsDrawer:BuildBezierCanvas" in drawer_source,
              f"{path.name} inspector has an interactive bezier editor")
        check("function ToolsDrawer:BuildTimeRange" in drawer_source,
              f"{path.name} inspector exposes ripple time controls")
        check("SetKeyBezier" in drawer_source and "NudgeSelectedKeys" in drawer_source,
              f"{path.name} key inspector calls the new engine APIs")
        check("TimelineMath.NumericRange" in drawer_source,
              f"{path.name} numeric inspector uses channel-aware ranges")
        check("Breakdown(weight / 100, active.Channel, active.TrackId)" in drawer_source,
              f"{path.name} breakdown is scoped to the active track and channel")

    if timeline is not None:
        check("ScrollingDirection = Enum.ScrollingDirection.XY" in timeline_source,
              f"{path.name} dope sheet supports horizontal and vertical navigation")
        check('Name = "ToolScroll"' in timeline_source and "ScrollingDirection = Enum.ScrollingDirection.X" in timeline_source,
              f"{path.name} toolbar remains usable at narrow dock widths")
        check('"No tracks match this filter"' in timeline_source,
              f"{path.name} outliner displays an empty-filter state")

    ui_builder = items.get("Expanimator/UI/UIBuilder")
    if ui_builder is not None:
        ui_builder_source = prop(ui_builder, "ProtectedString", "Source") or ""
        check("DropdownDismissLayer" in ui_builder_source and "math.clamp" in ui_builder_source,
              f"{path.name} dropdown menus dismiss and stay inside the plugin window")

    if engine is not None:
        check("TimelineMath.ResolveKeyCollisions" in engine_source,
              f"{path.name} key movement resolves duplicate timestamps")
        check("TimelineMath.RemapLoopPointAfterRemoval" in engine_source,
              f"{path.name} ripple removal collapses loop points inside the deleted span")
        check("onlyTrackId" in engine_source and "self.ActiveChannel = { TrackId = trackId, Channel = channelName }" in engine_source,
              f"{path.name} key selection activates the relevant inspector target")

    if timeline is not None:
        check('"IN"' in timeline_source and '"OUT"' in timeline_source,
              f"{path.name} timeline renders loop range labels")

    # Every source module must be present exactly once, under its folder.
    expected_modules: set[str] = set()
    for directory in MODULE_DIRS:
        folder_path = f"Expanimator/{directory}"
        check(folder_path in items, f"{path.name} contains {directory} folder")
        if folder_path in items:
            check(items[folder_path].get("class") == "Folder", f"{directory} is a Folder")
        for file in sorted((SRC / directory).glob("*.luau")):
            key = f"{folder_path}/{file.stem}"
            expected_modules.add(key)
            item = items.get(key)
            check(item is not None, f"{path.name} contains {directory}/{file.stem}")
            if item is not None:
                check(item.get("class") == "ModuleScript", f"{file.stem} is a ModuleScript")
                source = prop(item, "ProtectedString", "Source") or ""
                check(source.strip() != "", f"{file.stem} has source")
                check("require(script.Parent" in source or "return " in source,
                      f"{file.stem} looks like a module")
                ok, error = compile_source(source, file.stem)
                check(ok, f"{file.stem} compiles" + (f": {error}" if error else ""))

    actual_modules = {
        name for name, item in items.items()
        if item.get("class") == "ModuleScript" and name.count("/") >= 2
    }
    check(actual_modules == expected_modules,
          f"{path.name} module set matches src/ ({len(actual_modules)} modules)")

    # Generated runtime source embeds the standalone runtime player.
    runtime = items.get("Expanimator/Export/RuntimeSource")
    if runtime is not None:
        source = prop(runtime, "ProtectedString", "Source") or ""
        check("RuntimeSource = [==[" in source, "RuntimeSource embeds the runtime")
        check("local RuntimePlayer" in source, "RuntimeSource contains RuntimePlayer code")

    # Safety: no dynamic code execution or legacy scheduler APIs.
    all_sources = "\n".join(prop(item, "ProtectedString", "Source") or "" for item in items.values())
    check("loadstring" not in all_sources, f"{path.name} has no loadstring")
    check(not re.search(r"(?<![.\w])wait\s*\(", all_sources), f"{path.name} has no global wait()")
    check(not re.search(r"(?<![.\w])spawn\s*\(", all_sources), f"{path.name} has no global spawn()")
    check(not re.search(r"(?<![.\w])delay\s*\(", all_sources), f"{path.name} has no global delay()")


def main() -> int:
    check(LUAU_COMPILE.exists(), "Luau compiler is available")

    result = subprocess.run(
        [sys.executable, "scripts/build_rbxmx.py"],
        cwd=ROOT,
        capture_output=True,
        text=True,
        timeout=300,
    )
    print(result.stdout.strip())
    if result.returncode != 0:
        print(result.stderr.strip())
    check(result.returncode == 0, "build script succeeds")

    if result.returncode == 0:
        engine_core = (ROOT / "scripts" / "parts" / "TimelineEngine.core.luau").read_text(encoding="utf-8").rstrip()
        engine_edits = (ROOT / "scripts" / "parts" / "TimelineEngine.edit.luau").read_text(encoding="utf-8").strip()
        combined_engine = (SRC / "Animation" / "TimelineEngine.luau").read_text(encoding="utf-8")
        check(combined_engine == engine_core + "\n\n" + engine_edits + "\n",
              "build regenerates TimelineEngine from canonical core/edit fragments")
        test_package(DIST / "Expanimator.rbxmx", 3)
        test_package(DIST / "Expanimator_Legacy.rbxmx", 0)

        project_path = ROOT / "default.project.json"
        check(project_path.exists(), "default.project.json exists")
        if project_path.exists():
            project = json.loads(project_path.read_text(encoding="utf-8"))
            tree = project.get("tree", {})
            check("$className" in tree and tree["$className"] == "Folder",
                  "Rojo project root is a Folder")
            check("Expanimator" in tree,
                  "Rojo project contains Expanimator")

        # A second build must be byte-for-byte identical; deterministic output
        # makes release artifacts reproducible and easy to verify.
        def digest(path: Path) -> str:
            return hashlib.sha256(path.read_bytes()).hexdigest()

        artifacts = [DIST / "Expanimator.rbxmx", DIST / "Expanimator_Legacy.rbxmx"]
        before = {path.name: digest(path) for path in artifacts if path.exists()}
        rebuild = subprocess.run(
            [sys.executable, "scripts/build_rbxmx.py"],
            cwd=ROOT,
            capture_output=True,
            timeout=300,
        )
        check(rebuild.returncode == 0, "rebuild for reproducibility succeeds")
        if rebuild.returncode == 0:
            after = {path.name: digest(path) for path in artifacts if path.exists()}
            check(before == after, "rebuild is byte-for-byte deterministic")

    # Every source file must also pass the compiler independently.
    sources = sorted(SRC.rglob("*.luau"))
    check(len(sources) >= 25, f"at least 25 source files ({len(sources)})")
    for source_path in sources:
        ok, error = compile_source(source_path.read_text(encoding="utf-8"), source_path.name)
        check(ok, f"{source_path.relative_to(SRC)} compiles" + (f": {error}" if error else ""))

    # Documentation and licensing: the original project's notice file was
    # removed at the author's request; the repository must not reference it.
    readme_path = ROOT / "README.md"
    check(readme_path.exists(), "README.md exists")
    if readme_path.exists():
        readme = readme_path.read_text(encoding="utf-8")
        check("THIRD_PARTY_NOTICES" not in readme, "README does not reference removed third-party notices")
        check("Keyframe Inspector" in readme or "Bezier" in readme,
              "README documents the keyframe/bezier inspector")
        check("ripple" in readme.lower(), "README documents ripple time editing")
    changelog_path = ROOT / "CHANGELOG.md"
    check(changelog_path.exists(), "CHANGELOG.md exists")
    if changelog_path.exists():
        changelog = changelog_path.read_text(encoding="utf-8")
        check("2.0.0" in changelog, "CHANGELOG contains the 2.0.0 release")
        check("THIRD_PARTY_NOTICES" not in changelog, "CHANGELOG does not reference removed notices")
    check(not (ROOT / "THIRD_PARTY_NOTICES.md").exists(), "THIRD_PARTY_NOTICES.md is deleted")
    check((ROOT / "LICENSE").exists(), "LICENSE exists")

    # The pure Luau suite is part of the package test run.
    check(LUAU.exists(), "Luau runtime is available for pure tests")
    if LUAU.exists():
        pure = subprocess.run(
            [str(LUAU), str(ROOT / "tests" / "test_pure.luau")],
            cwd=ROOT,
            capture_output=True,
            text=True,
            timeout=120,
        )
        pure_output = (pure.stdout + pure.stderr).strip()
        if pure.returncode != 0:
            print(pure_output)
        check(pure.returncode == 0, "pure Luau tests pass")
        check("PASS " in pure_output, "pure Luau tests report a PASS total")

    print()
    print(f"PASS {passed} / {passed + failed}")
    if failed:
        print(f"{failed} test(s) failed")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
