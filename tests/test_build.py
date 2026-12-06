#!/usr/bin/env python3
"""Build and validate the Expanimator .rbxmx plugin package.

Run from the repository root:
    python3 tests/test_build.py
"""

from __future__ import annotations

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
            text=True,
            timeout=60,
        )
        return result.returncode == 0, result.stderr.strip()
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

    # Every source file must also pass the compiler independently.
    sources = sorted(SRC.rglob("*.luau"))
    check(len(sources) >= 25, f"at least 25 source files ({len(sources)})")
    for source_path in sources:
        ok, error = compile_source(source_path.read_text(encoding="utf-8"), source_path.name)
        check(ok, f"{source_path.relative_to(SRC)} compiles" + (f": {error}" if error else ""))

    print()
    print(f"PASS {passed} / {passed + failed}")
    if failed:
        print(f"{failed} test(s) failed")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
