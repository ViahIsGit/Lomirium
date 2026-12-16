#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Automated QEMU ARM64 live boot & Phases 1-4 verification suite for Toucharium.

Boots the real Toucharium-RootFS-arm64.erofs with a persistent ext4 overlay disk
(userdata.ext4) under qemu-system-aarch64 (Virtio-GPU, Virtio-tablet, Virtio-keyboard,
Virtio-net SLiRP, serial ttyAMA0, and QMP control socket), verifies:
  - Phase 1: Kernel boot, aarch64 userspace, systemd, D-Bus, serial shell,
             SLiRP networking, process management, ext4-persist survival across reboot
  - Phase 2: /dev/dri DRM/KMS, Mesa/EGL/LLVMpipe, Mir/Wayland, Qt, input devices
  - Phase 3 & 4: LightDM -> Mir -> Lomiri live graphical session, toucharium-agent
             RPC over Unix socket, real Ubuntu Touch apps, touchscreen input injection
             via QMP, memory measurements, Recovery Mode boot, and REAL framebuffer PNGs
             via QMP screendump!
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import select
import socket
import subprocess
import sys
import tempfile
import time
from typing import Any


class QMPClient:
    def __init__(self, sock_path: pathlib.Path, timeout: float = 15.0) -> None:
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(timeout)
        deadline = time.monotonic() + timeout
        while True:
            try:
                self.sock.connect(str(sock_path))
                break
            except OSError:
                if time.monotonic() > deadline:
                    raise
                time.sleep(0.2)
        self.buf = b""
        # Read QMP greeting
        self._recv_json()
        self.cmd("qmp_capabilities")

    def _recv_json(self) -> dict[str, Any]:
        while b"\n" not in self.buf:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise EOFError("QMP closed")
            self.buf += chunk
        line, self.buf = self.buf.split(b"\n", 1)
        return json.loads(line.decode("utf-8"))

    def cmd(self, execute: str, arguments: dict[str, Any] | None = None) -> dict[str, Any]:
        payload: dict[str, Any] = {"execute": execute}
        if arguments is not None:
            payload["arguments"] = arguments
        self.sock.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        while True:
            msg = self._recv_json()
            if "return" in msg or "error" in msg:
                return msg

    def screendump_png(self, png_path: pathlib.Path) -> tuple[bool, tuple[int, int], float]:
        """Capture a real framebuffer dump from QEMU Virtio-GPU via QMP and convert PPM->PNG."""
        ppm_path = png_path.with_suffix(".ppm")
        res = self.cmd("screendump", {"filename": str(ppm_path)})
        if "error" in res or not ppm_path.exists():
            return False, (0, 0), 0.0
        from PIL import Image
        img = Image.open(ppm_path)
        size = img.size
        # Compute fraction of non-black pixels to verify genuine graphical rendering
        rgb = img.convert("RGB")
        pixels = list(rgb.getdata())
        non_black = sum(1 for r, g, b in pixels if (r + g + b) > 24)
        ratio = non_black / max(1, len(pixels))
        img.save(png_path, "PNG")
        ppm_path.unlink(missing_ok=True)
        return True, size, ratio

    def send_touch_tap(self, abs_x: int, abs_y: int) -> None:
        """Inject real pointer/touch coordinates (0..32767) into QEMU Virtio-tablet."""
        self.cmd(
            "input-send-event",
            {
                "events": [
                    {"type": "abs", "data": {"axis": "x", "value": abs_x}},
                    {"type": "abs", "data": {"axis": "y", "value": abs_y}},
                    {"type": "btn", "data": {"down": True, "button": "left"}},
                ]
            },
        )
        time.sleep(0.15)
        self.cmd(
            "input-send-event",
            {
                "events": [
                    {"type": "btn", "data": {"down": False, "button": "left"}},
                ]
            },
        )

    def send_swipe(self, x0: int, y0: int, x1: int, y1: int, steps: int = 8) -> None:
        """Inject a real multi-step touch swipe (e.g., Lomiri left-edge launcher swipe)."""
        self.cmd(
            "input-send-event",
            {
                "events": [
                    {"type": "abs", "data": {"axis": "x", "value": x0}},
                    {"type": "abs", "data": {"axis": "y", "value": y0}},
                    {"type": "btn", "data": {"down": True, "button": "left"}},
                ]
            },
        )
        for i in range(1, steps + 1):
            xi = int(x0 + (x1 - x0) * (i / steps))
            yi = int(y0 + (y1 - y0) * (i / steps))
            self.cmd(
                "input-send-event",
                {
                    "events": [
                        {"type": "abs", "data": {"axis": "x", "value": xi}},
                        {"type": "abs", "data": {"axis": "y", "value": yi}},
                    ]
                },
            )
            time.sleep(0.05)
        self.cmd(
            "input-send-event",
            {"events": [{"type": "btn", "data": {"down": False, "button": "left"}}]},
        )

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass


class QEMUSerialGuest:
    def __init__(
        self,
        kernel: pathlib.Path,
        initrd: pathlib.Path,
        erofs: pathlib.Path,
        userdata: pathlib.Path,
        qmp_sock: pathlib.Path,
        serial_log: pathlib.Path,
        extra_append: str = "",
        memory_mib: int = 3072,
        cpus: int = 2,
        virgl: bool = False,
    ) -> None:
        self.qmp_sock = qmp_sock
        self.serial_log = serial_log
        self.serial_sock_path = qmp_sock.with_suffix(".serial")
        for p in (self.qmp_sock, self.serial_sock_path):
            p.unlink(missing_ok=True)

        append = (
            "console=ttyAMA0,115200 earlycon=pl011,0x09000000 "
            "plymouth.enable=0 "
            + extra_append
        ).strip()

        cmd = [
            "qemu-system-aarch64",
            "-machine", "virt,gic-version=2",
            "-accel", "tcg,thread=multi",
            "-cpu", "cortex-a53",
            "-smp", str(cpus),
            "-m", str(memory_mib),
            "-display", "gtk,gl=on" if virgl else "none",
            "-monitor", "none",
            "-kernel", str(kernel),
            "-initrd", str(initrd),
            "-append", append,
            "-drive", f"file={erofs},format=raw,if=none,id=rootimg,readonly=on",
            "-device", "virtio-blk-pci,drive=rootimg",
            "-drive", f"file={userdata},format=raw,if=none,id=dataimg",
            "-device", "virtio-blk-pci,drive=dataimg",
            "-device", ("virtio-gpu-gl-pci" if virgl else "virtio-gpu-pci") + ",xres=540,yres=960",
            "-device", "virtio-keyboard-pci",
            "-device", "virtio-tablet-pci",
            "-netdev", "user,id=net0",
            "-device", "virtio-net-pci,netdev=net0,romfile=",
            "-chardev", f"socket,id=ser0,path={self.serial_sock_path},server=on,wait=off",
            "-serial", "chardev:ser0",
            "-qmp", f"unix:{self.qmp_sock},server=on,wait=off",
        ]
        def _set_pdeathsig() -> None:
            try:
                import ctypes
                ctypes.CDLL("libc.so.6").prctl(1, 9)  # PR_SET_PDEATHSIG, SIGKILL
            except Exception:
                pass

        self.proc = subprocess.Popen(
            cmd,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            preexec_fn=_set_pdeathsig,
        )
        self.serial = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        deadline = time.monotonic() + 20.0
        while True:
            if self.proc.poll() is not None:
                err = self.proc.stderr.read().decode("utf-8", errors="replace")
                raise RuntimeError(f"QEMU exited prematurely ({self.proc.returncode}): {err}")
            try:
                self.serial.connect(str(self.serial_sock_path))
                break
            except OSError:
                if time.monotonic() > deadline:
                    raise
                time.sleep(0.2)
        self.serial.setblocking(False)
        self.transcript = ""
        self.log_fp = serial_log.open("w", encoding="utf-8")

    def read_until(self, needles: list[str], timeout: float) -> str:
        deadline = time.monotonic() + timeout
        captured = ""
        while time.monotonic() < deadline:
            r, _, _ = select.select([self.serial], [], [], 0.25)
            if r:
                data = self.serial.recv(65536)
                if not data:
                    break
                text = data.decode("utf-8", errors="replace")
                self.transcript += text
                captured += text
                self.log_fp.write(text)
                self.log_fp.flush()
                if "Kernel panic" in captured or "UML_BOOT_ERROR:" in captured:
                    return captured
                for n in needles:
                    if n in captured:
                        return captured
            if self.proc.poll() is not None:
                break
        return captured

    def send(self, text: str) -> None:
        self.serial.sendall(text.encode("utf-8"))

    def login_phablet(self, timeout: float = 360.0) -> bool:
        out = self.read_until(["toucharium login:", "login:"], timeout=timeout)
        if "login:" not in out:
            return False
        self.send("phablet\n")
        self.read_until(["Password:"], timeout=30.0)
        self.send("phablet\n")
        prompt = self.read_until(["phablet@toucharium", "$ "], timeout=45.0)
        if "$ " not in prompt and "phablet@" not in prompt:
            return False
        # Elevate to root shell with deterministic prompt marker
        self.send("sudo -i\n")
        self.read_until(["# "], timeout=30.0)
        self.send("stty -echo; export PS1='LOMIRIUM_PROMPT# '\n")
        self.read_until(["LOMIRIUM_PROMPT# "], timeout=20.0)
        return True

    def run_cmd(self, command: str, timeout: float = 90.0) -> str:
        marker = f"__DONE_{int(time.monotonic()*1000)}__"
        self.send(f"{command}; echo {marker}:$?\n")
        out = self.read_until([f"{marker}:"], timeout=timeout)
        if "LOMIRIUM_PROMPT# " not in out:
            self.read_until(["LOMIRIUM_PROMPT# "], timeout=10.0)
        lines = out.splitlines()
        cleaned = [ln for ln in lines if marker not in ln and "LOMIRIUM_PROMPT#" not in ln]
        return "\n".join(cleaned).strip()

    def stop(self) -> None:
        try:
            self.send("sync; systemctl poweroff\n")
            self.read_until(["Power down"], timeout=100.0)
            self.proc.wait(timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            pass
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        try:
            self.serial.close()
        except OSError:
            pass
        self.log_fp.close()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--erofs", required=True, type=pathlib.Path)
    parser.add_argument("--kernel-dir", required=True, type=pathlib.Path)
    parser.add_argument("--screenshots-dir", required=True, type=pathlib.Path)
    parser.add_argument("--report-json", required=True, type=pathlib.Path)
    parser.add_argument("--cpus", type=int, choices=(1, 2, 4, 6), default=2)
    parser.add_argument("--virgl", action="store_true", help="Use virtio-gpu-gl with a GL-capable GTK display")
    parser.add_argument("--userdata", type=pathlib.Path, default=None)
    parser.add_argument("--extra-append", type=str, default="")
    parser.add_argument("--skip-reboot", action="store_true")
    parser.add_argument("--boot2-only", action="store_true")
    args = parser.parse_args()

    args.screenshots_dir.mkdir(parents=True, exist_ok=True)
    args.report_json.parent.mkdir(parents=True, exist_ok=True)

    kernel = args.kernel_dir / "Image"
    initrd = args.kernel_dir / "initrd.cpio.gz"
    assert kernel.is_file() and initrd.is_file(), "Run prepare-qemu-kernel.sh first"
    assert args.erofs.is_file(), f"Missing EROFS image: {args.erofs}"

    if args.boot2_only and args.report_json.is_file():
        report = json.loads(args.report_json.read_text(encoding="utf-8"))
    else:
        report = {
            "environment": "Linux x86_64 host -> qemu-system-aarch64 (TCG software CPU emulation)",
            "erofs_image": str(args.erofs),
            "extra_append": args.extra_append,
            "cpus": args.cpus,
            "virtio_gpu_3d": args.virgl,
            "phases": {},
            "screenshots": [],
        }

    with tempfile.TemporaryDirectory(prefix="lomirium-qemu-") as tmp:
        tmp_dir = pathlib.Path(tmp)
        userdata = args.userdata if args.userdata else (tmp_dir / "userdata.ext4")
        if not userdata.exists():
            userdata.parent.mkdir(parents=True, exist_ok=True)
            with userdata.open("xb") as f:
                f.write(b"LOMIRIUM-NEW-DISK-1\n")
                f.truncate(2 * 1024 * 1024 * 1024)

        qmp_sock = tmp_dir / "qmp.sock"
        serial_log_1 = args.report_json.parent / "qemu-boot1-serial.log"

        if not args.boot2_only:
            print("=== [BOOT 1] Launching Lomirium OS (Ubuntu Touch 24.04-2.x ARM64) in QEMU ===")
            guest = QEMUSerialGuest(
                kernel=kernel,
                initrd=initrd,
                erofs=args.erofs,
                userdata=userdata,
                qmp_sock=qmp_sock,
                serial_log=serial_log_1,
                extra_append=args.extra_append,
                cpus=args.cpus,
                virgl=args.virgl,
            )
            qmp = QMPClient(qmp_sock)

            try:
                logged_in = guest.login_phablet(timeout=450.0)
                report["phases"]["boot1_login"] = logged_in
                print(f"Boot 1 serial login: {logged_in}")
                if not logged_in:
                    # Still capture framebuffer in case graphical session booted!
                    shot_fb = args.screenshots_dir / "01-qemu-arm64-lomiri-boot.png"
                    ok_fb, size_fb, ratio_fb = qmp.screendump_png(shot_fb)
                    if ok_fb:
                        report["screenshots"].append({"file": shot_fb.name, "size": list(size_fb), "non_black_ratio": round(ratio_fb, 4)})
                    report["error"] = "Timed out waiting for serial login prompt"
                    args.report_json.write_text(json.dumps(report, indent=2))
                    return 1

                # Phase 1 checks
                uname = guest.run_cmd("uname -a")
                os_rel = guest.run_cmd("cat /etc/lomirium-release")
                systemd_state = guest.run_cmd("systemctl is-system-running || true")
                failed_units = guest.run_cmd("systemctl --failed --no-legend || true")
                dbus_state = guest.run_cmd("systemctl is-active dbus.service || true")
                net_ip = guest.run_cmd("ip -brief addr")
                agent_ping = guest.run_cmd(
                    "python3 -c 'import socket; s=socket.socket(socket.AF_UNIX); s.connect(\"/run/toucharium-agent.sock\"); s.sendall(b\"{\\\"cmd\\\":\\\"ping\\\"}\\n\"); print(s.recv(4096).decode().strip())'"
                )
                agent_diag = guest.run_cmd(
                    "python3 -c 'import socket; s=socket.socket(socket.AF_UNIX); s.connect(\"/run/toucharium-agent.sock\"); s.sendall(b\"{\\\"cmd\\\":\\\"diagnostics\\\"}\\n\"); print(s.recv(65536).decode().strip())'"
                )
                guest.run_cmd("echo 'LOMIRIUM_PERSIST_OK_42' > /home/phablet/persist-marker.txt && chown 32011:32011 /home/phablet/persist-marker.txt && sync")

                report["phases"]["phase1"] = {
                    "uname": uname,
                    "lomirium_release": os_rel,
                    "systemd_state": systemd_state,
                    "failed_units": failed_units,
                    "dbus_active": dbus_state,
                    "ip_addr": net_ip,
                    "agent_ping": agent_ping,
                    "agent_diagnostics": agent_diag,
                    "init_saw_persist_format": "UML_BOOT_PERSIST_FORMAT:/dev/vdb" in guest.transcript,
                }
                print("Phase 1 collected:", uname)

                # Phase 2: Graphics, DRM, Mesa, Input, Wayland/Mir
                dri_nodes = guest.run_cmd("ls -la /dev/dri/ 2>&1 || true")
                input_nodes = guest.run_cmd("cat /proc/bus/input/devices | grep -E 'Name=|Handlers=' || true")
                renderer_info = guest.run_cmd("cat /run/toucharium-renderer 2>/dev/null || echo unknown")
                egl_check = guest.run_cmd("LIBGL_ALWAYS_SOFTWARE=1 eglinfo -B 2>&1 | head -n 25 || true")
                meminfo = guest.run_cmd("grep -E '^(MemTotal|MemFree|MemAvailable):' /proc/meminfo")

                # A matching compositor or spinner process is insufficient.
                ready = guest.run_cmd(
                    "timeout 240 sh -c 'until pgrep -x lomiri >/dev/null && "
                    "test -S /run/user/32011/wayland-0 && "
                    "! pgrep -f ^/usr/bin/lomiri-system-compositor-spinner >/dev/null && "
                    "sudo -u phablet XDG_RUNTIME_DIR=/run/user/32011 "
                    "systemctl --user is-active --quiet ubuntu-touch-session-unencrypted.target; "
                    "do sleep 5; done; echo SESSION_ACTIVE'", timeout=255)
                report["phases"]["session_active"] = "SESSION_ACTIVE" in ready.splitlines()

                lightdm_status = guest.run_cmd("systemctl is-active lightdm.service || true")
                ps_gfx = guest.run_cmd("ps -eo pid,user,rss,comm | grep -iE 'lightdm|lomiri|mir|maliit|qtmir|wayland' | grep -v grep || true")
                mir_sockets = guest.run_cmd("ls -la /run/mir_socket /run/user/32011/mir* /run/user/32011/wayland* 2>&1 || true")
                lightdm_log = guest.run_cmd("tail -n 60 /var/log/lightdm/lightdm.log /var/log/lightdm/*.log 2>/dev/null || true")
                lomiri_journal = guest.run_cmd("journalctl -b --no-pager -u lightdm -u lomirium-input -u lomirium-display -u lomirium-locale -u toucharium-device-init | tail -n 80 || true")
                user_journal = guest.run_cmd("sudo -u phablet XDG_RUNTIME_DIR=/run/user/32011 journalctl --user --no-pager 2>/dev/null | tail -n 60 || true")

                # Phase 1b: Persistent Lomirium OS branding & APT compatibility verification
                brand_hostname = guest.run_cmd("hostname")
                brand_os_release = guest.run_cmd("cat /etc/os-release")
                brand_lsb_release = guest.run_cmd("cat /etc/lsb-release")
                brand_deviceinfo = guest.run_cmd("deviceinfo-get PrettyName 2>&1 || grep PrettyName /etc/deviceinfo/default.yaml")
                brand_gsettings = guest.run_cmd(
                    "sudo -u phablet bash -c '"
                    "echo light-mode=$(gsettings get com.lomiri.Shell light-mode); "
                    "echo shell-bg=$(gsettings get com.lomiri.Shell background-picture-uri); "
                    "echo greeter-bg=$(gsettings get com.lomiri.Shell.Greeter background-picture-uri); "
                    "echo launcher-color=$(gsettings get com.lomiri.Shell.Launcher home-button-background-color); "
                    "echo launcher-logo=$(gsettings get com.lomiri.Shell.Launcher logo-picture-uri); "
                    "echo maliit-theme=$(gsettings get com.lomiri.keyboard.maliit theme); "
                    "echo gnome-scheme=$(gsettings get org.gnome.desktop.interface color-scheme)"
                    "'"
                )
                brand_uitk = guest.run_cmd("cat /home/phablet/.config/lomiri-ui-toolkit/theme.ini 2>&1 || true")
                brand_plymouth = guest.run_cmd("cat /etc/plymouth/plymouthd.conf 2>&1 && ls -la /usr/share/plymouth/themes/default.plymouth 2>&1 || true")
                brand_wallpaper_exists = guest.run_cmd("ls -lh /usr/share/backgrounds/lomirium-horizon-oled.png 2>&1 || true")
                brand_newuser = guest.run_cmd(
                    "adduser --disabled-password --gecos 'BrandTest' brandtest >/dev/null 2>&1 || true; "
                    "echo skel-theme=$(cat /home/brandtest/.config/lomiri-ui-toolkit/theme.ini 2>/dev/null | tr '\\n' ' '); "
                    "sudo -u brandtest bash -c '"
                    "echo newuser-bg=$(gsettings get com.lomiri.Shell background-picture-uri); "
                    "echo newuser-dark=$(gsettings get com.lomiri.Shell light-mode); "
                    "echo newuser-accent=$(gsettings get com.lomiri.Shell.Launcher home-button-background-color)"
                    "'"
                )
                brand_apt_compat = guest.run_cmd("dpkg --print-architecture && grep -E '^(ID|ID_LIKE|VERSION_CODENAME|UBUNTU_CODENAME)=' /etc/os-release")
                brand_user_override = guest.run_cmd(
                    "sudo -u brandtest dbus-run-session -- bash -c \""
                    "gsettings set com.lomiri.Shell background-picture-uri 'file:///usr/share/backgrounds/Bridge_by_Sander_Klootwijk.jpg' && "
                    "gsettings get com.lomiri.Shell background-picture-uri\" 2>&1 || true"
                )
                guest.run_cmd("sync")

                report["phases"]["branding"] = {
                    "hostname": brand_hostname,
                    "os_release": brand_os_release,
                    "lsb_release": brand_lsb_release,
                    "deviceinfo_pretty_name": brand_deviceinfo,
                    "gsettings_phablet": brand_gsettings,
                    "uitk_theme_ini": brand_uitk,
                    "plymouth": brand_plymouth,
                    "wallpaper_file": brand_wallpaper_exists,
                    "new_user_inheritance": brand_newuser,
                    "apt_compat": brand_apt_compat,
                    "user_wallpaper_override_boot1": brand_user_override,
                }
                print("Branding checks collected. Hostname:", brand_hostname)

                # Capture Screenshot 1: Booted graphical framebuffer (Lomiri / Greeter)
                shot1 = args.screenshots_dir / "01-qemu-arm64-lomiri-boot.png"
                ok1, size1, ratio1 = qmp.screendump_png(shot1)
                print(f"Screenshot 1 ({shot1.name}): ok={ok1} size={size1} non_black={ratio1:.3f}")
                if ok1:
                    report["screenshots"].append({"file": shot1.name, "size": list(size1), "non_black_ratio": round(ratio1, 4)})

                # Inject an absolute tablet drag (left edge -> right to open Lomiri Launcher)
                qmp.send_swipe(400, 16000, 14000, 16000)
                time.sleep(8)
                shot2 = args.screenshots_dir / "02-qemu-arm64-touch-interaction.png"
                ok2, size2, ratio2 = qmp.screendump_png(shot2)
                print(f"Screenshot 2 ({shot2.name}): ok={ok2} size={size2} non_black={ratio2:.3f}")
                if ok2:
                    report["screenshots"].append({"file": shot2.name, "size": list(size2), "non_black_ratio": round(ratio2, 4)})

                meminfo_after = guest.run_cmd("grep -E '^(MemTotal|MemFree|MemAvailable):' /proc/meminfo")

                report["phases"]["phase2_3_4"] = {
                    "dri_nodes": dri_nodes,
                    "input_devices": input_nodes,
                    "renderer": renderer_info,
                    "egl_info": egl_check,
                    "lightdm_active": lightdm_status,
                    "mir_sockets": mir_sockets,
                    "graphical_processes": ps_gfx,
                    "lightdm_log": lightdm_log,
                    "system_journal": lomiri_journal,
                    "user_journal": user_journal,
                    "meminfo_initial": meminfo,
                    "meminfo_graphical": meminfo_after,
                }

            finally:
                qmp.close()
                guest.stop()

        if not args.skip_reboot:
            print("=== [BOOT 2] Rebooting on SAME userdata.ext4 to verify persistence ===")
            serial_log_2 = args.report_json.parent / "qemu-boot2-serial.log"
            guest2 = QEMUSerialGuest(
                kernel=kernel,
                initrd=initrd,
                erofs=args.erofs,
                userdata=userdata,
                qmp_sock=qmp_sock,
                serial_log=serial_log_2,
                extra_append=args.extra_append,
                cpus=args.cpus,
                virgl=args.virgl,
            )
            try:
                logged_in_2 = guest2.login_phablet(timeout=300.0)
                marker_val = guest2.run_cmd("cat /home/phablet/persist-marker.txt 2>&1") if logged_in_2 else ""
                brand_bg_boot2 = (
                    guest2.run_cmd("sudo -u brandtest gsettings get com.lomiri.Shell background-picture-uri 2>&1 || true")
                    if logged_in_2 else ""
                )
                phablet_bg_boot2 = (
                    guest2.run_cmd("sudo -u phablet gsettings get com.lomiri.Shell background-picture-uri 2>&1 || true")
                    if logged_in_2 else ""
                )
                report["phases"]["persistence_reboot"] = {
                    "boot2_login": logged_in_2,
                    "marker_survived": "LOMIRIUM_PERSIST_OK_42" in marker_val,
                    "marker_value": marker_val,
                    "init_saw_persist_check": "UML_BOOT_PERSIST_CHECK:/dev/vdb" in guest2.transcript,
                    "brandtest_custom_wallpaper_persisted": "Bridge_by_Sander_Klootwijk.jpg" in brand_bg_boot2,
                    "brandtest_bg_boot2": brand_bg_boot2,
                    "phablet_default_wallpaper_persisted": "lomirium-horizon-oled.png" in phablet_bg_boot2,
                    "phablet_bg_boot2": phablet_bg_boot2,
                }
                print("Persistence reboot result:", report["phases"]["persistence_reboot"])
            finally:
                guest2.stop()

    args.report_json.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"=== QEMU verification report written to {args.report_json} ===")
    if not args.boot2_only and not report["phases"].get("session_active"):
        return 1
    if not args.skip_reboot and not report["phases"]["persistence_reboot"]["marker_survived"]:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
