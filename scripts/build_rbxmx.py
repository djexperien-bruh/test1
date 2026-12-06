#!/usr/bin/env python3
"""Build Expanimator Studio into importable Roblox .rbxmx plugin files.

Usage:
    python3 scripts/build_rbxmx.py

Outputs:
    dist/Expanimator.rbxmx          RunContext = Plugin (modern Studio)
    dist/Expanimator_Legacy.rbxmx   RunContext = Legacy (older Studio)
    default.project.json            Rojo project tree
"""

from __future__ import annotations

import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
DIST = ROOT / "dist"
MODULE_DIRS = ["Core", "Data", "Animation", "Export", "View", "UI"]


_CDATA_SOURCES: dict[str, str] = {}


def cdata(text: str) -> str:
    """Register source text and return a marker that is replaced by real CDATA.

    ElementTree escapes literal '<![CDATA[' text, so the XML is serialized with
    collision-proof markers and the markers are substituted with raw CDATA
    sections afterwards. This keeps arbitrary Luau source (including '<' and
    '&') byte-for-byte intact.
    """
    marker = f"__EXPANIMATOR_CDATA_{len(_CDATA_SOURCES):06d}__"
    while marker in text:
        marker += "_"
    _CDATA_SOURCES[marker] = text
    return marker


def make_item(parent: ET.Element, class_name: str, name: str, source: str | None = None,
              run_context: int | None = None) -> ET.Element:
    item = ET.SubElement(parent, "Item", {"class": class_name})
    props = ET.SubElement(item, "Properties")
    name_el = ET.SubElement(props, "string", {"name": "Name"})
    name_el.text = name
    if source is not None:
        source_el = ET.SubElement(props, "ProtectedString", {"name": "Source"})
        source_el.text = cdata(source)
    if run_context is not None:
        token = ET.SubElement(props, "token", {"name": "RunContext"})
        token.text = str(run_context)
        disabled = ET.SubElement(props, "bool", {"name": "Disabled"})
        disabled.text = "false"
    return item


def read_module(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def regenerate_timeline_engine() -> None:
    """Build the shipped engine module from its two canonical source fragments."""
    core = read_module(ROOT / "scripts" / "parts" / "TimelineEngine.core.luau").rstrip()
    edits = read_module(ROOT / "scripts" / "parts" / "TimelineEngine.edit.luau").strip()
    if not core.startswith("-- Expanimator Studio — TimelineEngine") or not edits.endswith("return TimelineEngine"):
        raise SystemExit("TimelineEngine source fragments are missing their expected boundaries")
    (SRC / "Animation" / "TimelineEngine.luau").write_text(core + "\n\n" + edits + "\n", encoding="utf-8")


def regenerate_runtime_source() -> None:
    runtime = read_module(SRC / "Export" / "RuntimePlayer.luau")
    if "]==]" in runtime:
        raise SystemExit("RuntimePlayer.luau contains the long-string delimiter ]==]")
    output = (
        "-- Expanimator Studio — RuntimeSource (generated from RuntimePlayer.luau)\n"
        "-- Do not edit by hand; scripts/build_rbxmx.py regenerates this file.\n\n"
        "local RuntimeSource = [==[\n" + runtime + "]==]\n\nreturn RuntimeSource\n"
    )
    (SRC / "Export" / "RuntimeSource.luau").write_text(output, encoding="utf-8")


def build_tree(run_context: int) -> ET.Element:
    root = ET.Element("roblox", {"version": "4"})
    folder = make_item(root, "Folder", "Expanimator")
    main_path = SRC / "MainPlugin.server.luau"
    make_item(folder, "Script", "MainPlugin", read_module(main_path), run_context)
    for directory in MODULE_DIRS:
        dir_path = SRC / directory
        if not dir_path.exists():
            continue
        dir_item = make_item(folder, "Folder", directory)
        for path in sorted(dir_path.glob("*.luau")):
            make_item(dir_item, "ModuleScript", path.stem, read_module(path))
    return root


def write_rbxmx(path: Path, root: ET.Element) -> None:
    ET.indent(root, space="  ")
    xml = ET.tostring(root, encoding="utf-8", xml_declaration=True)
    for marker, source in _CDATA_SOURCES.items():
        raw = "<![CDATA[" + source.replace("]]>", "]]]]><![CDATA[>") + "]]>"
        xml = xml.replace(marker.encode("utf-8"), raw.encode("utf-8"))
    path.write_bytes(xml)
    # Validate the produced file immediately. A parse failure means the CDATA
    # substitution produced malformed XML.
    ET.parse(path)


def write_rojo_project() -> None:
    plugin_tree = {
        "$className": "Folder",
        "MainPlugin": {"$path": "src/MainPlugin.server.luau"},
    }
    for directory in MODULE_DIRS:
        plugin_tree[directory] = {"$path": f"src/{directory}"}
    tree = {
        "$className": "Folder",
        "Expanimator": plugin_tree,
    }
    project = {
        "name": "Expanimator",
        "tree": tree,
    }
    (ROOT / "default.project.json").write_text(
        json.dumps(project, indent=2) + "\n", encoding="utf-8"
    )


def main() -> int:
    regenerate_timeline_engine()
    regenerate_runtime_source()
    DIST.mkdir(exist_ok=True)
    modern = build_tree(3)
    legacy = build_tree(0)
    write_rbxmx(DIST / "Expanimator.rbxmx", modern)
    write_rbxmx(DIST / "Expanimator_Legacy.rbxmx", legacy)
    write_rojo_project()
    for path in (DIST / "Expanimator.rbxmx", DIST / "Expanimator_Legacy.rbxmx"):
        root = ET.parse(path).getroot()
        items = root.findall(".//Item")
        scripts = root.findall(".//Item[@class='Script']")
        modules = root.findall(".//Item[@class='ModuleScript']")
        print(f"{path.name}: {len(items)} items, {len(scripts)} Script(s), {len(modules)} ModuleScript(s), {path.stat().st_size} bytes")
    print("Wrote default.project.json")
    return 0


if __name__ == "__main__":
    sys.exit(main())
