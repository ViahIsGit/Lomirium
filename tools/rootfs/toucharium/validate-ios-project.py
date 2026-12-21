#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Static integrity and C-ABI symbol cross-reference validator for the Toucharium iOS project.

Runs on Linux CI and development machines where Xcode is unavailable to catch:
- Any invented or misspelled KernariumRuntime / KernariumRuntimeLoader C symbols or boot fields
- Invalid Info.plist / Lomirium.entitlements / PrivacyInfo.xcprivacy / .xcscheme / .icon JSON
- Missing asset files referenced by Assets.xcassets or Horizon.icon
- Unbalanced braces in Swift sources or project.pbxproj
- Accidentally hardcoded Apple signing credentials or host filesystem paths
"""

from __future__ import annotations

import json
import pathlib
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
TOUCHARIUM_DIR = REPO_ROOT / "Lomirium"
RUNTIME_H = REPO_ROOT / "Kernarium" / "Runtime" / "KernariumRuntime.h"
LOADER_H = REPO_ROOT / "GuestHost" / "Sources" / "KernariumRuntimeLoader.h"


def collect_declared_c_symbols() -> set[str]:
    text = RUNTIME_H.read_text(encoding="utf-8") + "\n" + LOADER_H.read_text(encoding="utf-8")
    symbols: set[str] = set()
    for pat in (
        r"\b(kernarium_runtime_loader_[a-zA-Z0-9_]+)\b",
        r"\b(kernarium_runtime_[a-zA-Z0-9_]+)\b",
        r"\b(KERNARIUM_[A-Z0-9_]+)\b",
    ):
        symbols.update(re.findall(pat, text))
    return symbols


def collect_boot_struct_fields() -> set[str]:
    text = RUNTIME_H.read_text(encoding="utf-8")
    m = re.search(r"typedef struct kernarium_runtime_boot \{(.*?)\} kernarium_runtime_boot;", text, re.S)
    assert m, "kernarium_runtime_boot definition not found"
    fields = set()
    for line in m.group(1).splitlines():
        line = line.strip().rstrip(";")
        if not line or line.startswith("/*") or line.startswith("*"):
            continue
        parts = line.replace("*", " ").split()
        if parts:
            fields.add(parts[-1])
    return fields


def check_swift_sources(declared_c: set[str], boot_fields: set[str]) -> list[str]:
    errors: list[str] = []
    swift_files = sorted(TOUCHARIUM_DIR.rglob("*.swift"))
    if not swift_files:
        return ["No Swift files found under Lomirium/"]

    for sf in swift_files:
        content = sf.read_text(encoding="utf-8")
        # Check C symbol references
        for pat in (
            r"\b(kernarium_runtime_loader_[a-zA-Z0-9_]+)\b",
            r"\b(KERNARIUM_[A-Z0-9_]+)\b",
        ):
            for sym in sorted(set(re.findall(pat, content))):
                if sym not in declared_c:
                    errors.append(f"{sf.relative_to(REPO_ROOT)}: undeclared C symbol '{sym}'")

        # Check kernarium_runtime_boot field accesses (boot.<field> =)
        for field in sorted(set(re.findall(r"\bboot\.([a-zA-Z0-9_]+)\s*=", content))):
            if field not in boot_fields:
                errors.append(f"{sf.relative_to(REPO_ROOT)}: unknown kernarium_runtime_boot field '{field}'")

        # Basic brace balance check (stripping line comments and simple string literals)
        stripped = re.sub(r"//.*", "", content)
        if stripped.count("{") != stripped.count("}"):
            errors.append(
                f"{sf.relative_to(REPO_ROOT)}: brace mismatch ({stripped.count('{')} '{{' vs {stripped.count('}')} '}}')"
            )

        # Ensure no host paths leaked
        if "/home/antigravity" in content or "/Users/" in content:
            errors.append(f"{sf.relative_to(REPO_ROOT)}: hardcoded host path found")

    return errors


def check_plists_and_json() -> list[str]:
    errors: list[str] = []
    for plist_path in (
        TOUCHARIUM_DIR / "Config" / "Info.plist",
        TOUCHARIUM_DIR / "Config" / "Lomirium.entitlements",
        TOUCHARIUM_DIR / "Config" / "PrivacyInfo.xcprivacy",
    ):
        try:
            with plist_path.open("rb") as f:
                plistlib.load(f)
        except Exception as exc:
            errors.append(f"{plist_path.relative_to(REPO_ROOT)}: invalid plist: {exc}")

    scheme = TOUCHARIUM_DIR / "Zyrium.xcodeproj" / "xcshareddata" / "xcschemes" / "Zyrium.xcscheme"
    try:
        ET.parse(scheme)
    except Exception as exc:
        errors.append(f"{scheme.relative_to(REPO_ROOT)}: invalid XML scheme: {exc}")

    pbxproj = TOUCHARIUM_DIR / "Zyrium.xcodeproj" / "project.pbxproj"
    pbx_text = pbxproj.read_text(encoding="utf-8")
    if pbx_text.count("{") != pbx_text.count("}") or pbx_text.count("(") != pbx_text.count(")"):
        errors.append("project.pbxproj: unbalanced braces or parentheses")
    if "DEVELOPMENT_TEAM" in pbx_text:
        errors.append("project.pbxproj: hardcoded DEVELOPMENT_TEAM forbidden")

    # Validate Horizon.icon bundle
    icon_dir = TOUCHARIUM_DIR / "Lomirium" / "Assets" / "Horizon.icon"
    icon_json = json.loads((icon_dir / "icon.json").read_text(encoding="utf-8"))
    for group in icon_json.get("groups", []):
        for layer in group.get("layers", []):
            name = layer.get("image-name")
            if name and not (icon_dir / "Assets" / name).is_file():
                errors.append(f"Horizon.icon missing layer: {name}")
            for spec in layer.get("image-name-specializations", []):
                svg = icon_dir / "Assets" / spec["value"]
                if not svg.is_file():
                    errors.append(f"Horizon.icon missing layer SVG: {spec['value']}")

    # Keep the guest, SwiftUI mark and Xcode icon on the same vector master.
    svg = (REPO_ROOT / "Branding/Zyrium-Mark.svg").read_bytes()
    tree = ET.fromstring(svg)
    if tree.findall(".//{*}image") or b"data:image" in svg or not tree.findall(".//{*}path"):
        errors.append("Zyrium logo must contain vector paths and no embedded bitmaps")
    for copy in (icon_dir / "Assets/Zyrium-Mark.svg",
                 icon_dir.parent / "Assets.xcassets/ZyriumMark.imageset/Zyrium-Mark.svg",
                 REPO_ROOT / "tools/rootfs/toucharium/branding/launcher-logo.svg"):
        if not copy.is_file() or copy.read_bytes() != svg:
            errors.append(f"Outdated or missing SVG: {copy}")

    # Validate Assets.xcassets image references
    xcassets = TOUCHARIUM_DIR / "Lomirium" / "Assets" / "Assets.xcassets"
    for cj in xcassets.rglob("Contents.json"):
        data = json.loads(cj.read_text(encoding="utf-8"))
        for img in data.get("images", []):
            fname = img.get("filename")
            if fname and not (cj.parent / fname).is_file():
                errors.append(f"{cj.relative_to(REPO_ROOT)} references missing file {fname}")

    return errors


def main() -> int:
    declared_c = collect_declared_c_symbols()
    boot_fields = collect_boot_struct_fields()
    errors = check_swift_sources(declared_c, boot_fields) + check_plists_and_json()
    swift_count = len(list(TOUCHARIUM_DIR.rglob("*.swift")))
    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1
    print(
        f"OK: validated {swift_count} Swift files against {len(declared_c)} Kernarium C symbols, "
        f"{len(boot_fields)} boot struct fields, plists, scheme, project.pbxproj, Horizon.icon, and Assets.xcassets."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
