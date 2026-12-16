#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Batch UBports' per-service D-Bus lookups without changing session lifetime."""
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
path = root / "usr/share/ubuntu-touch-session/run-systemd-session"
source = path.read_text()
start = source.index("systemctl --user list-unit-files --plain")
end = source.index("systemctl --user daemon-reload", start)
if 'PartOf --value $unit' not in source[start:end]:
    raise SystemExit("Review changed Ubuntu Touch session setup")
path.write_text(source[:start] + r"""# Query only candidate services. Avoid loading every autostart unit over D-Bus.
grep -lE '^PartOf=.*graphical-session[.]target' /usr/lib/systemd/user/*.service \
    /etc/systemd/user/*.service "$HOME"/.config/systemd/user/*.service \
    /usr/lib/systemd/user/*.service.d/*.conf /etc/systemd/user/*.service.d/*.conf 2>/dev/null |
    sed -E 's/[.]service[.]d\/[^/]+$/.service/; s|.*/||' | sort -u |
    xargs -r -d '\n' -n 64 systemctl --user show -p Id -p PartOf -- |
    awk -v RS='' -v FS='\n' '{
        id=""; graphical=0
        for (i=1; i<=NF; i++) {
            if ($i ~ /^Id=/) id=substr($i,4)
            if ($i == "PartOf=graphical-session.target") graphical=1
        }
        if (graphical && id ~ /^[^/]+[.]service$/) print id
    }' | while IFS= read -r unit; do
        mkdir -p "$XDG_RUNTIME_DIR/systemd/user/${unit}.d"
        printf '[Unit]\nAfter=graphical-session-pre.target\n' > "$XDG_RUNTIME_DIR/systemd/user/${unit}.d/graphical-session-pre.conf"
    done
""" + source[end:])

# Keep the encrypted target available for a separate encrypted home mount.
session = root / "usr/bin/ubuntu-touch-session"
source = session.read_text()
probe = "fscrypt status $HOME | grep -q 'is encrypted' && TARGET=ubuntu-touch-session-encrypted.target"
if probe not in source:
    raise SystemExit("Review changed fscrypt probe")
session.write_text(source.replace(probe, """if [ "$(stat -f -c %T "$HOME")" != overlayfs ]; then
        fscrypt status "$HOME" | grep -q 'is encrypted' && TARGET=ubuntu-touch-session-encrypted.target
    fi"""))

wrapper = root / "usr/share/ubuntu-touch-session/lsc-wrapper"
wrapper.write_text(wrapper.read_text().replace(
    "export LD_PRELOAD=libtls-padding.so",
    "if [ -r /usr/lib/aarch64-linux-gnu/libtls-padding.so ]; then export LD_PRELOAD=libtls-padding.so; fi"))

# LightDM starts its fallback greeter outside the phablet user manager.
greeter = root / "usr/bin/lomiri-greeter-wrapper"
source = greeter.read_text()
marker = "export MIR_SERVER_ENABLE_MIRCLIENT=1"
if marker not in source:
    raise SystemExit("Review changed LightDM greeter wrapper")
greeter.write_text(source.replace(marker, marker + """
export LD_LIBRARY_PATH=/run/lomirium-qtmir
if [ -r /run/toucharium-graphics.env ]; then
    set -a
    . /run/toucharium-graphics.env
    set +a
fi"""))

# Route only the two affected desktop launchers through the native client
# platform, including Morph's window actions and URL arguments.
for name in ("lomiri-system-settings", "morph-browser"):
    desktop = root / "usr/share/applications" / (name + ".desktop")
    original = desktop.read_text()
    old = "Exec=" + name
    launcher = "Exec=/usr/libexec/lomirium-launch-qt-app " + name
    if old not in original and launcher not in original:
        raise SystemExit(f"Review changed launcher: {desktop}")
    desktop.write_text(original.replace(old, launcher))
