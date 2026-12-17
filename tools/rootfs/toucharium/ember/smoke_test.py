#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Load the installed Ember drawer with the rootfs's native Lomiri plugins."""
import argparse
import os
from pathlib import Path
import signal
import stat
import subprocess
import tempfile
import uuid


def check(root):
    probe = Path(__file__).resolve().parents[4] / "tests/tooling/rootfs/ember/native-probe.qml"
    machine = root / "etc/machine-id"
    original = machine.read_bytes() if machine.exists() else None
    mode = stat.S_IMODE(machine.stat().st_mode) if machine.exists() else 0o444
    try:
        if machine.exists():
            machine.chmod(0o644)
        machine.write_text(uuid.uuid4().hex + "\n")
        with tempfile.TemporaryDirectory(prefix="ember-native-", dir=root / "tmp") as directory:
            scratch = Path(directory)
            (scratch / "probe.qml").write_bytes(probe.read_bytes())
            guest = "/" + scratch.relative_to(root).as_posix()
            environment = {
                "PATH": "/usr/sbin:/usr/bin:/sbin:/bin",
                "LC_ALL": "C.UTF-8",
                "QT_QPA_PLATFORM": "offscreen",
                "QT_QUICK_BACKEND": "software",
                "QML2_IMPORT_PATH": "/usr/lib/aarch64-linux-gnu/lomiri/qml",
                "XDG_RUNTIME_DIR": guest,
                "XDG_CONFIG_HOME": guest + "/config",
                "XDG_DATA_DIRS": "/usr/share",
                "GLIBC_TUNABLES": "glibc.rtld.optional_static_tls=16384",
            }
            command = ["chroot", str(root), "/usr/bin/dbus-run-session", "--",
                       "/usr/lib/qt5/bin/qmlscene", guest + "/probe.qml"]
            with subprocess.Popen(command, env=environment, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT, text=True, start_new_session=True) as process:
                try:
                    output, _ = process.communicate(timeout=40)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.communicate()
                    raise RuntimeError("Native Ember shell loading timed out")
                print(output, end="")
                if process.returncode or "EMBER_NATIVE_OK" not in output:
                    raise RuntimeError("Native Ember shell failed to load, enumerate or select applications")
    finally:
        if original is None:
            machine.unlink(missing_ok=True)
        else:
            machine.write_bytes(original)
            machine.chmod(mode)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    args = parser.parse_args()
    try:
        check(args.root.resolve())
    except (OSError, RuntimeError) as error:
        parser.exit(1, str(error) + "\n")
