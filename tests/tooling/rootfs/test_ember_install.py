#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Exercise Ember installation, restoration and preservation of local edits."""
import hashlib
import importlib.util
from pathlib import Path
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[3] / "tools/rootfs/toucharium/ember/install.py"
spec = importlib.util.spec_from_file_location("ember_install", SOURCE)
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class EmberInstallTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.root = Path(self.scratch.name)
        self.drawer = self.root / "usr/share/lomiri/Launcher/Drawer.qml"
        self.drawer.parent.mkdir(parents=True)
        self.stock = b"fixture stock drawer"
        self.drawer.write_bytes(self.stock)
        self.original_digest = installer.STOCK_SHA256
        self.addCleanup(setattr, installer, "STOCK_SHA256", self.original_digest)
        installer.STOCK_SHA256 = hashlib.sha256(self.stock).hexdigest()

    def test_install_repeat_restore(self):
        installer.install(self.root)
        adapted = self.drawer.read_bytes()
        self.assertNotEqual(adapted, self.stock)
        installer.install(self.root)
        self.assertEqual(self.drawer.read_bytes(), adapted)
        self.assertTrue((self.drawer.parent / "Ember/EmberDrawer.qml").exists())
        installer.install(self.root, restore=True)
        self.assertEqual(self.drawer.read_bytes(), self.stock)
        installer.install(self.root)
        self.assertEqual(self.drawer.read_bytes(), adapted)

    def test_unknown_stock_and_local_edits_are_preserved(self):
        self.drawer.write_bytes(b"local shell")
        with self.assertRaises(ValueError):
            installer.install(self.root)
        self.assertEqual(self.drawer.read_bytes(), b"local shell")
        self.drawer.write_bytes(self.stock)
        installer.install(self.root)
        self.drawer.write_bytes(b"local adapted shell")
        with self.assertRaises(ValueError):
            installer.install(self.root, restore=True)
        self.assertEqual(self.drawer.read_bytes(), b"local adapted shell")


if __name__ == "__main__":
    unittest.main()
