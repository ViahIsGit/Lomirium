# SPDX-License-Identifier: GPL-2.0-or-later
"""Offline protocol and session tests for the Zyrium ztOS guest."""
import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import sys
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[3]
AGENT = ROOT / "tools/rootfs/toucharium/overlay/usr/local/bin/toucharium-agent"
SESSION = ROOT / "tools/rootfs/ztos/session.env"


class ZtOSGuestTest(unittest.TestCase):
    def setUp(self):
        with patch.dict(os.environ, LOMIRIUM_GUEST="ztos"):
            self.agent = runpy.run_path(str(AGENT))
        self.dispatch = self.agent["_dispatch"]

    def test_guest_paths_are_bounded(self):
        safe = self.agent["_safe_guest_path"]
        self.assertEqual(safe("Documents"), Path("/home/zerone/Documents"))
        self.assertEqual(safe("/home/zerone/Documents"), safe("Documents"))
        for path in ["/home/phablet", "../zerone2", "/etc/shadow", "Documents/../../"]:
            with self.assertRaises(ValueError):
                safe(path)

    def test_swift_transfer_fields(self):
        with tempfile.TemporaryDirectory() as tmp, patch.dict(
                self.dispatch.__globals__, ALLOWED_HOME_ROOT=Path(tmp)):
            req = dict(path="Documents/test", content_base64="enRPUw==")
            self.assertEqual(self.agent["_handle_write_file"](req)["bytes_written"], 4)
            entry, = self.agent["_handle_list_files"](dict(path="Documents"))["entries"]
            self.assertEqual(entry["path"], str(Path(tmp, req["path"])))
            self.assertEqual(self.agent["_handle_read_file"](entry)["content_base64"], req["content_base64"])
            Path(tmp, "link").symlink_to("/etc")
            with self.assertRaises(ValueError):
                self.agent["_safe_guest_path"]("link/shadow")

    def test_session_recovery_targets_greetd(self):
        with patch("subprocess.run") as run:
            self.assertTrue(self.dispatch(dict(cmd="recover", text="session"))["ok"])
            run.assert_called_once_with(["systemctl", "--no-block", "restart", "greetd.service"],
                                        check=True, timeout=10)

    def test_renderer_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            script = SESSION.read_text().replace("/run/", tmp + "/")
            for name, flags, expected in [
                ("llvmpipe (no VirtIO 3D capset)", "", "llvmpipe"),
                ("llvmpipe (VirGL probe failed, exit 1)", "LIBGL_ALWAYS_SOFTWARE=1", "llvmpipe"),
                ("virgl (Mesa)", "", "native"),
            ]:
                Path(tmp, "toucharium-renderer").write_text(name)
                Path(tmp, "toucharium-graphics.env").write_text(flags)
                output = subprocess.check_output(["sh", "-c", script + '\necho "$WLR_RENDERER:${GALLIUM_DRIVER:-native}"'],
                                                 env=dict(os.environ, GALLIUM_DRIVER="llvmpipe"), text=True)
                self.assertEqual(output.strip(), "gles2:" + expected)


class ZyriumDistributionTest(unittest.TestCase):
    def test_vector_mark_matches_icon_and_app(self):
        source = (ROOT / "Branding/Zyrium-Mark.svg").read_bytes()
        svg = ET.fromstring(source)
        self.assertTrue(svg.findall(".//{*}path"))
        self.assertFalse(svg.findall(".//{*}image"))
        self.assertNotIn(b"data:image", source)
        assets = ROOT / "Lomirium/Lomirium/Assets"
        icon = assets / "Horizon.icon"
        layer = json.loads((icon / "icon.json").read_text())["groups"][0]["layers"][0]
        for path in (icon / "Assets" / layer["image-name"],
                     assets / "Assets.xcassets/ZyriumMark.imageset/Zyrium-Mark.svg",
                     ROOT / "tools/rootfs/toucharium/branding/launcher-logo.svg"):
            self.assertEqual(path.read_bytes(), source, str(path))

    def test_wallpaper_integrity(self):
        source = (ROOT / "Branding/Zyrium-Horizon.png").read_bytes()
        self.assertEqual(hashlib.sha256(source).hexdigest(),
                         "12efa9f13fb746e5d0c558b3e21a0baf57fda7ebbcd515c289baf5411a07cb35")
        self.assertEqual(source, (ROOT / "Lomirium/Lomirium/Assets/Assets.xcassets/"
                                 "ZyriumHorizon.imageset/Zyrium-Horizon.png").read_bytes())

    @unittest.skipUnless(sys.platform == "linux" and shutil.which("cc"), "Linux Ethernet probe")
    def test_ethernet_requires_default_route_and_live_address(self):
        # Feed synthetic Linux routing data to the exact header used by both guest binaries.
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            header = (ROOT / "tools/rootfs/ztos/zyrium-link.h").read_text()
            (work / "zyrium-link.h").write_text(header.replace("/proc/net/route", "routes"))
            (work / "probe.c").write_text(r"""
#define _GNU_SOURCE
#include <ifaddrs.h>
#include <stdlib.h>
#include <arpa/inet.h>
#include <net/if.h>
static struct sockaddr_in ipv4 = { .sin_family = AF_INET };
static struct ifaddrs adapter = { .ifa_addr = (struct sockaddr *)&ipv4 };
static int fixture(struct ifaddrs **list) {
    *list = &adapter;
    return 0;
}
#define getifaddrs fixture
#define freeifaddrs(list) ((void)(list))
#include "zyrium-link.h"
int main(int argc, char **argv) {
    if (argc != 3) return 1;
    adapter.ifa_name = argv[1];
    adapter.ifa_flags = IFF_UP | (atoi(argv[2]) ? IFF_RUNNING : 0);
    inet_pton(AF_INET, "192.0.2.47", &ipv4.sin_addr);
    struct zyrium_link link = zyrium_ethernet();
    printf("%s %s %s", link.device, link.address, link.gateway);
    return 0;
}
""")
            subprocess.run(["cc", "-std=c11", "-Wall", "-Werror", "probe.c", "-o", "probe"],
                           check=True, cwd=work)
            for name, running, dest, flags, active in [
                    ("eth0", True, "00000000", "0003", True),
                    ("enp0s4", True, "00000000", "0003", True),
                    ("eth0", False, "00000000", "0003", False),
                    ("waydroid0", True, "00000000", "0003", False),
                    ("eth0", True, "00000000", "0000", False),
                    ("eth0", True, "000200C0", "0001", False)]:
                with self.subTest(name=name, running=running, dest=dest, flags=flags):
                    (work / "routes").write_text(f"{name} {dest} 010200C0 {flags} 0 0 50 00000000\n")
                    actual = subprocess.check_output(["./probe", name, str(int(running))],
                                                     text=True, cwd=work).strip()
                    self.assertEqual(actual, f"{name} 192.0.2.47 192.0.2.1" if active else "")

    def test_release_feeds_agree(self):
        for filename, directory in (("ztos-manifest.json", "manifests"),
                                    ("lomirium-source.json", "sideload")):
            self.assertEqual((ROOT / directory / filename).read_bytes(),
                             (ROOT / "Distribution" / filename).read_bytes())
        guest = json.loads((ROOT / "manifests/ztos-manifest.json").read_text())["releases"][0]
        app = json.loads((ROOT / "sideload/lomirium-source.json").read_text())["apps"][0]
        self.assertEqual(app["bundleIdentifier"], "space.dksocial.lomirium")
        self.assertEqual(guest["architecture"], "arm64")
        self.assertEqual(guest["format"], "erofs")
        # The IPA feed follows the image catalog once the macOS build supplies the size.
        current = app["versions"][0]
        self.assertIn(f"/releases/download/v{current['version']}-alpha/", current["downloadURL"])
        for url in (guest["erofsURL"], guest["tarZst"]["url"]):
            self.assertIn(f"/releases/download/v{guest['lomiriumVersion']}/", url)
        self.assertTrue(guest["erofsURL"].endswith("/" + guest["filename"]))
        self.assertRegex(guest["sha256"], "^[0-9a-f]{64}$")


if __name__ == "__main__":
    unittest.main()
