# SPDX-License-Identifier: GPL-2.0-or-later
"""Write a dedicated ztOS catalog so older Ubuntu clients cannot cross-install."""
import datetime
import json
import os
from pathlib import Path

tag = os.environ["RELEASE_TAG"]
base = f"https://github.com/{os.environ['GITHUB_REPOSITORY']}/releases/download/{tag}"
assets = {}
for line in Path("SHA256SUMS.rootfs").read_text().splitlines():
    digest, name = line.split()
    size = Path(name).stat().st_size
    if not 0 < size < 2**31:
        raise ValueError(f"{name} size outside GitHub release limits: {size}")
    assets[Path(name).suffix] = dict(filename=name, sha256=digest, sizeBytes=size, url=f"{base}/{name}")
image = assets[".erofs"]
image["erofsURL"] = image.pop("url")
version = tag.removeprefix("v")
release = dict(
    id=f"ztos-arm64-{version}", displayName="ztOS • ztMETRO",
    version="0.2.3-BETA-1.3", channel="Beta", base="Arch Linux ARM",
    lomiriumVersion=version, codename="Horizon", architecture="arm64", format="erofs",
    compression="zstd,12", classification="ztos-arm64", minimumStorageGB=8,
    packageCount=len(Path("packages.txt").read_text().splitlines()), tarZst=assets[".zst"],
    notes="ztOS by Zerone Laboratories. Wayland, ztMETRO, VirtIO graphics and DHCP.",
    upstream="https://github.com/Zerone-Laboratories/ztOS/tree/v0.2.3-BETA-1.3", **image)
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
Path("ztos-manifest.json").write_text(json.dumps(
    dict(schemaVersion=1, generatedAt=now, releases=[release]), indent=2) + "\n")
