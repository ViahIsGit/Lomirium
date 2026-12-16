# SPDX-License-Identifier: GPL-2.0-or-later
"""Exercise the resolver migration used on existing Lomirium data disks."""

from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = (Path(__file__).resolve().parents[3] / "tools/rootfs/toucharium/overlay"
          / "usr/libexec/lomirium-migrate-resolver")
TARGET = Path("/run/NetworkManager/resolv.conf")
SYSTEMD_STUB = "# Managed by systemd-resolved.service\nnameserver 127.0.0.53\n"


class LomiriumResolverTests(unittest.TestCase):
    def setUp(self) -> None:
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.resolver = Path(directory.name) / "resolv.conf"

    def migrate(self) -> None:
        subprocess.run(["/bin/sh", str(SCRIPT), str(self.resolver)], check=True)

    def test_old_build_resolver_is_migrated(self) -> None:
        self.resolver.write_text(SYSTEMD_STUB)
        self.migrate()
        self.assertEqual(self.resolver.readlink(), TARGET)

    def test_dangling_systemd_resolved_link_is_migrated(self) -> None:
        self.resolver.symlink_to("../run/systemd/resolve/stub-resolv.conf")
        self.migrate()
        self.assertEqual(self.resolver.readlink(), TARGET)

    def test_missing_resolver_is_created_and_migration_is_repeatable(self) -> None:
        self.migrate()
        self.migrate()
        self.assertEqual(self.resolver.readlink(), TARGET)

    def test_custom_nameserver_is_preserved(self) -> None:
        custom = SYSTEMD_STUB + "nameserver 192.0.2.53\n"
        self.resolver.write_text(custom)
        self.migrate()
        self.assertFalse(self.resolver.is_symlink())
        self.assertEqual(self.resolver.read_text(), custom)

    def test_custom_symlink_is_preserved(self) -> None:
        self.resolver.symlink_to("local-resolver.conf")
        self.migrate()
        self.assertEqual(self.resolver.readlink(), Path("local-resolver.conf"))
