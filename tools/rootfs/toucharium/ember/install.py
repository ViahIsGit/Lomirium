#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Install the Ember drawer against the supported UBports Lomiri shell."""
import argparse
import hashlib
from pathlib import Path
import shutil

STOCK_SHA256 = "6ca7702c3e018c65ec63678e60224ecf5213f0cdf8b57c489bc01b29b2fec43a"


def install(root, restore=False):
    source = Path(__file__).resolve().parent
    launcher = root / "usr/share/lomiri/Launcher"
    target = launcher / "Drawer.qml"
    backup = launcher / "Drawer.qml.lomirium-stock"
    wrapper = (source / "Drawer.qml").read_bytes()
    state = launcher / "Drawer.qml.ember-sha256"
    original = backup if backup.exists() else target
    if hashlib.sha256(original.read_bytes()).hexdigest() != STOCK_SHA256:
        raise ValueError("Unsupported Lomiri Drawer.qml. Review the shell integration before installing Ember.")
    prior_digest = state.read_text().strip() if state.exists() else ""
    if (backup.exists() and target.read_bytes() not in (wrapper, backup.read_bytes())
            and hashlib.sha256(target.read_bytes()).hexdigest() != prior_digest):
        raise ValueError("Drawer.qml contains local changes. Preserve them before installing Ember.")
    if restore:
        if backup.exists():
            shutil.copy2(backup, target)
        return
    # Stage the adapter's dependencies before switching the shell entry point.
    shutil.copytree(source / "ui", launcher / "Ember", dirs_exist_ok=True)
    if not backup.exists():
        shutil.copy2(target, backup)
    temporary = target.with_suffix(".qml.new")
    temporary.write_bytes(wrapper)
    temporary.chmod(0o644)
    temporary.replace(target)
    state.write_text(hashlib.sha256(wrapper).hexdigest() + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", required=True, type=Path)
    parser.add_argument("--restore", action="store_true")
    args = parser.parse_args()
    try:
        install(args.root, args.restore)
    except (OSError, ValueError) as error:
        parser.exit(1, str(error) + "\n")
