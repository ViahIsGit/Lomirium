#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Package a built Ubuntu Touch ARM64 rootfs tree into a tar stream with
accurate Unix UIDs, GIDs, and SUID/SGID/sticky permissions.

When run as real root (e.g. on GitHub Actions), preserves exact filesystem
ownership and permissions directly. When run unprivileged (e.g. after a proot
build), reconstructs canonical root/system/phablet ownership and SUID/SGID
modes from the rootfs's own /etc/passwd, /var/lib/extrausers/passwd,
/etc/group, and /var/lib/dpkg/statoverride so the resulting tarball and EROFS
image boot cleanly under a real Linux kernel.
"""

from __future__ import annotations

import argparse
import os
import pathlib
import stat
import sys
import tarfile


def parse_passwd(root: pathlib.Path) -> dict[str, tuple[int, int]]:
    users: dict[str, tuple[int, int]] = {}
    for rel in ("etc/passwd", "var/lib/extrausers/passwd"):
        p = root / rel
        if not p.is_file():
            continue
        for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
            parts = line.split(":")
            if len(parts) >= 4:
                try:
                    users[parts[0]] = (int(parts[2]), int(parts[3]))
                except ValueError:
                    pass
    return users


def parse_group(root: pathlib.Path) -> dict[str, int]:
    groups: dict[str, int] = {}
    for rel in ("etc/group", "var/lib/extrausers/group"):
        p = root / rel
        if not p.is_file():
            continue
        for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
            parts = line.split(":")
            if len(parts) >= 3:
                try:
                    groups[parts[0]] = int(parts[2])
                except ValueError:
                    pass
    return groups


def parse_statoverride(
    root: pathlib.Path,
    users: dict[str, tuple[int, int]],
    groups: dict[str, int],
) -> dict[str, tuple[int, int, int]]:
    overrides: dict[str, tuple[int, int, int]] = {}
    p = root / "var/lib/dpkg/statoverride"
    if not p.is_file():
        return overrides
    for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
        parts = line.split()
        if len(parts) != 4:
            continue
        user_s, group_s, mode_s, path_s = parts
        uid = users.get(user_s, (0, 0))[0] if not user_s.isdigit() else int(user_s)
        gid = groups.get(group_s, 0) if not group_s.isdigit() else int(group_s)
        try:
            mode = int(mode_s, 8)
        except ValueError:
            continue
        overrides[path_s.lstrip("/")] = (uid, gid, mode)
    return overrides


SUID_ROOT_FILES = {
    "usr/bin/sudo": 0o4755,
    "usr/bin/su": 0o4755,
    "usr/bin/passwd": 0o4755,
    "usr/bin/chfn": 0o4755,
    "usr/bin/chsh": 0o4755,
    "usr/bin/gpasswd": 0o4755,
    "usr/bin/newgrp": 0o4755,
    "usr/bin/mount": 0o4755,
    "usr/bin/umount": 0o4755,
    "usr/bin/fusermount3": 0o4755,
    "usr/bin/fusermount": 0o4755,
    "usr/lib/polkit-1/polkit-agent-helper-1": 0o4755,
    "usr/libexec/polkit-agent-helper-1": 0o4755,
    "usr/bin/pkexec": 0o4755,
}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", required=True, type=pathlib.Path)
    parser.add_argument("--output", required=True, type=pathlib.Path)
    parser.add_argument("--unprivileged", action="store_true",
                        help="Reconstruct UID/GID/SUID ownership for unprivileged proot builds")
    args = parser.parse_args()

    root = args.root.resolve()
    users = parse_passwd(root)
    groups = parse_group(root)
    overrides = parse_statoverride(root, users, groups)

    phablet_uid, phablet_gid = users.get("phablet", (32011, 32011))
    lightdm_uid, lightdm_gid = users.get("lightdm", (0, 0))
    messagebus_uid, messagebus_gid = users.get("messagebus", (0, 0))
    clickpkg_uid, clickpkg_gid = users.get("clickpkg", (0, 0))
    usermetrics_uid, usermetrics_gid = users.get("usermetrics", (0, 0))
    apt_uid = users.get("_apt", (0, 0))[0]
    shadow_gid = groups.get("shadow", 42)
    utmp_gid = groups.get("utmp", 43)
    tty_gid = groups.get("tty", 5)

    def normalize(ti: tarfile.TarInfo) -> tarfile.TarInfo | None:
        rel = ti.name.lstrip("./")
        if rel in ("", "."):
            ti.uid = 0
            ti.gid = 0
            ti.uname = "root"
            ti.gname = "root"
            ti.mode = 0o755
            return ti

        if not args.unprivileged:
            return ti

        # Default: root:root
        ti.uid = 0
        ti.gid = 0
        ti.uname = "root"
        ti.gname = "root"

        # Specific directory ownership
        if rel == "home/phablet" or rel.startswith("home/phablet/"):
            ti.uid, ti.gid, ti.uname, ti.gname = phablet_uid, phablet_gid, "phablet", "phablet"
        elif rel == "var/lib/lightdm" or rel.startswith("var/lib/lightdm/"):
            ti.uid, ti.gid, ti.uname, ti.gname = lightdm_uid, lightdm_gid, "lightdm", "lightdm"
        elif rel == "var/lib/usermetrics" or rel.startswith("var/lib/usermetrics/"):
            ti.uid, ti.gid, ti.uname, ti.gname = usermetrics_uid, usermetrics_gid, "usermetrics", "usermetrics"
        elif rel == "usr/share/click/preinstalled" or rel.startswith("usr/share/click/preinstalled/"):
            ti.uid, ti.gid, ti.uname, ti.gname = clickpkg_uid, clickpkg_gid, "clickpkg", "clickpkg"
        elif rel == "var/cache/apt/archives/partial":
            ti.uid, ti.gid, ti.uname, ti.gname = apt_uid, 0, "_apt", "root"
        elif rel in ("etc/shadow", "etc/gshadow", "var/lib/extrausers/shadow", "var/lib/extrausers/gshadow"):
            ti.uid, ti.gid, ti.uname, ti.gname = 0, shadow_gid, "root", "shadow"
            ti.mode = 0o640
        elif rel == "etc/sudoers" or rel.startswith("etc/sudoers.d/"):
            if ti.isfile():
                ti.mode = 0o440
        elif rel in ("tmp", "var/tmp", "var/crash", "var/metrics"):
            if ti.isdir():
                ti.mode = 0o1777
        elif rel == "usr/lib/dbus-1.0/dbus-daemon-launch-helper":
            ti.uid, ti.gid, ti.uname, ti.gname = 0, messagebus_gid, "root", "messagebus"
            ti.mode = 0o4754
        elif rel == "usr/sbin/unix_chkpwd":
            ti.uid, ti.gid, ti.uname, ti.gname = 0, shadow_gid, "root", "shadow"
            ti.mode = 0o2755
        elif rel in ("usr/bin/wall", "usr/bin/bsd-write"):
            ti.uid, ti.gid, ti.uname, ti.gname = 0, tty_gid, "root", "tty"
            ti.mode = 0o2755
        elif rel in SUID_ROOT_FILES and ti.isfile():
            ti.mode = SUID_ROOT_FILES[rel]

        if rel in overrides:
            ouid, ogid, omode = overrides[rel]
            ti.uid = ouid
            ti.gid = ogid
            ti.uname = ""
            ti.gname = ""
            if ti.isfile() or ti.isdir():
                ti.mode = omode

        return ti

    out_path = args.output.resolve()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with tarfile.open(out_path, "w", format=tarfile.GNU_FORMAT) as tf:
        tf.add(root, arcname=".", filter=normalize)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
