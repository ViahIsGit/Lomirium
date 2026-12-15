#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Unit tests for Toucharium's persistent ext4 overlay support in boot-ramdisk/init."""

from __future__ import annotations

import pathlib
import subprocess
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[3]
INIT_SCRIPT = REPO_ROOT / "tools" / "rootfs" / "boot-ramdisk" / "init"


def extract_read_parameters_harness(boot_env_content: str) -> subprocess.CompletedProcess[str]:
    """Run read_parameters() from tools/rootfs/boot-ramdisk/init against a temp /boot.env."""
    script_text = INIT_SCRIPT.read_text(encoding="utf-8")
    # Slice up to the end of read_parameters() so we can exercise it without mounting /dev
    marker = "\nwait_for_device()"
    idx = script_text.index(marker)
    head = script_text[:idx]

    with tempfile.TemporaryDirectory() as tmp:
        env_file = pathlib.Path(tmp) / "boot.env"
        env_file.write_text(boot_env_content, encoding="utf-8")
        patched = head.replace("/boot.env", str(env_file))
        runner = (
            patched
            + "\nread_parameters\n"
            + 'printf "root=%s root_type=%s upper=%s upper_device=%s grow=%s entry=%s\\n" '
            + '"$root" "$root_type" "$upper" "$upper_device" "$grow" "$entry"\n'
        )
        return subprocess.run(
            ["/bin/sh", "-c", runner],
            capture_output=True,
            text=True,
            check=False,
        )


class BootRamdiskPersistTests(unittest.TestCase):
    def test_posix_sh_syntax(self) -> None:
        result = subprocess.run(
            ["/bin/sh", "-n", str(INIT_SCRIPT)],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_ext4_persist_with_grow_accepted(self) -> None:
        result = extract_read_parameters_harness(
            "UML_BOOT_ROOT=/dev/ubda\n"
            "UML_BOOT_ROOT_TYPE=erofs\n"
            "UML_BOOT_UPPER=ext4-persist\n"
            "UML_BOOT_UPPER_DEVICE=/dev/ubdb\n"
            "UML_BOOT_GROW=1\n"
            "UML_BOOT_ENTRY=/sbin/init\n"
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("upper=ext4-persist", result.stdout)
        self.assertIn("upper_device=/dev/ubdb", result.stdout)
        self.assertIn("grow=1", result.stdout)

    def test_ext4_persist_requires_device(self) -> None:
        result = extract_read_parameters_harness(
            "UML_BOOT_UPPER=ext4-persist\n"
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("UML_BOOT_ERROR:", result.stdout)

    def test_upstream_ephemeral_ext4_still_rejects_grow(self) -> None:
        result = extract_read_parameters_harness(
            "UML_BOOT_UPPER=ext4\n"
            "UML_BOOT_UPPER_DEVICE=/dev/ubdb\n"
            "UML_BOOT_GROW=1\n"
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("UML_BOOT_ERROR:", result.stdout)

    def test_upstream_tmpfs_default_unchanged(self) -> None:
        result = extract_read_parameters_harness("")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("root=/dev/ubda root_type=erofs upper=tmpfs upper_device= grow=0 entry=/sbin/init", result.stdout)


if __name__ == "__main__":
    unittest.main()
