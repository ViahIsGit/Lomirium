#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Apply the rootfs defaults and verify that Lomiri can show its touch keyboard."""

from __future__ import annotations

import configparser
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from xml.etree import ElementTree as ET


ROOT = Path(__file__).resolve().parents[3]
BRANDING = ROOT / "tools/rootfs/toucharium/apply-branding.sh"


class TouchariumKeyboardTests(unittest.TestCase):
    def test_existing_home_migrates_once_and_failed_write_retries(self):
        script = ROOT / "tools/rootfs/toucharium/overlay/usr/libexec/lomirium-enable-osk"
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            binary = base / "bin"
            binary.mkdir()
            log = base / "calls"
            stub = binary / "gsettings"
            stub.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$CALLS"\nexit "${FAIL:-0}"\n')
            stub.chmod(0o755)
            environment = dict(os.environ, PATH=str(binary) + os.pathsep + os.environ["PATH"],
                               XDG_CONFIG_HOME=str(base / "config"), CALLS=str(log))
            marker = base / "config/lomirium/osk-enabled-v1"
            failed = subprocess.run([str(script)], env=dict(environment, FAIL="1"), timeout=5)
            self.assertNotEqual(failed.returncode, 0)
            self.assertFalse(marker.exists())
            subprocess.run([str(script)], env=environment, timeout=5, check=True)
            self.assertTrue(marker.exists())
            subprocess.run([str(script)], env=environment, timeout=5, check=True)
            self.assertEqual(log.read_text().splitlines(),
                             ["set com.lomiri.Shell always-show-osk true"] * 2)

    def test_installed_keyboard_default_and_preserved_user_preferences(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            schemas = root / "usr/share/glib-2.0/schemas"
            schemas.mkdir(parents=True)
            (root / "etc").mkdir()
            preferences = root / "home/phablet/.config/dconf/user"
            preferences.parent.mkdir(parents=True)
            preferences.write_bytes(b"existing user preferences")

            # The package normally supplies these schemas. A typed fixture lets
            # GLib compile the real generated override, then answer the query.
            definitions = {
                "com.lomiri.Shell": {
                    "light-mode": ("b", "true"), "background-picture-uri": ("s", "''"),
                    "usage-mode": ("s", "'Staged'"), "always-show-osk": ("b", "false")},
                "com.lomiri.Shell.Greeter": {"background-picture-uri": ("s", "''")},
                "com.lomiri.Shell.Launcher": {
                    "logo-picture-uri": ("s", "''"), "home-button-background-color": ("s", "''")},
                "com.lomiri.keyboard.maliit": {"theme": ("s", "''")},
                "com.lomiri.touch.system": {"activity-timeout": ("u", "1"), "dim-timeout": ("u", "1")},
                "org.gnome.desktop.background": {
                    "picture-uri": ("s", "''"), "picture-uri-dark": ("s", "''")},
                "org.gnome.desktop.interface": {"color-scheme": ("s", "''"), "icon-theme": ("s", "''")},
            }
            tree = ET.Element("schemalist")
            for name, keys in definitions.items():
                schema = ET.SubElement(tree, "schema", id=name, path="/" + name.replace(".", "/") + "/")
                for key, (kind, default) in keys.items():
                    item = ET.SubElement(schema, "key", name=key, type=kind)
                    ET.SubElement(item, "default").text = default
            ET.ElementTree(tree).write(schemas / "keyboard.gschema.xml")
            for _ in range(2):
                result = subprocess.run(["bash", str(BRANDING), "--root", str(root)],
                                        capture_output=True, text=True, timeout=25)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                queried = subprocess.run(
                    ["gsettings", "get", "com.lomiri.Shell", "always-show-osk"],
                    env=dict(os.environ, GSETTINGS_SCHEMA_DIR=str(schemas), GSETTINGS_BACKEND="memory"),
                    capture_output=True, text=True, timeout=5, check=True)
                self.assertEqual(queried.stdout.strip(), "true")
                self.assertEqual(preferences.read_bytes(), b"existing user preferences")
                defaults = configparser.ConfigParser()
                defaults.read(root / "etc/dconf/db/local.d/10-lomirium-branding")
                self.assertTrue(defaults.getboolean("com/lomiri/shell", "always-show-osk"))


if __name__ == "__main__":
    unittest.main()
