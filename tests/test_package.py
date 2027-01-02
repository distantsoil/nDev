#!/usr/bin/env python3
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks the nDev package before it is zipped or installed."""
from __future__ import annotations

import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main() -> None:
    meta = (ROOT / "NEMESIS.data").read_text(encoding="utf-8-sig")
    required = ["version=1.2", "id=ndev", "name=nDev", "type=application,service",
                "package-version=", "depends=usb-handler@>=1.18.0",
                "os=any", "models=any",
                "path=app/nDev.apk", "package=com.nemesis.ndev",
                "component=com.nemesis.ndev/.MainActivity",
                "path=svc/ndevd.sh", "postinstall=scripts/post.sh",
                "preuninstall=scripts/preun.sh"]
    for item in required:
        assert item in meta, f"NEMESIS.data missing {item!r}"

    assert (ROOT / "files/icon.png").is_file(), "missing files/icon.png"
    for rel in ["scripts/post.sh", "scripts/preun.sh", "scripts/bundle.sh",
                "svc/ndevd.sh", "bin/ndev-status.sh", "bin/ndev-tools.sh"]:
        p = ROOT / rel
        assert p.is_file(), f"missing {rel}"
        text = p.read_text(encoding="utf-8")
        for banned in ["awk", "sed", "head", "tail", "find", "wc", "busybox", "printf"]:
            assert not re.search(
                r"(?m)(?:^[ \t]*|(?:\b(?:then|do|else|if|elif|while|until)\s+)|[|;&(]\s*)"
                + banned + r"\b", text), \
                f"{rel} uses {banned}, which the unit does not ship"

    with zipfile.ZipFile(ROOT / "bin/wifi-boot.jar") as helper:
        boot = helper.read("classes.dex")
    assert b"LWifiBoot;" in boot, "missing boot controller"
    assert b"nDev by distantsoil" in boot, "wifi-boot.jar is not built from this source"
    assert "GNU AFFERO GENERAL PUBLIC LICENSE" in (ROOT / "LICENSE").read_text(encoding="utf-8")
    assert (ROOT / "licenses/Roboto-Apache-2.0.txt").is_file(), "missing the Roboto font license"
    apk = ROOT / "app/nDev.apk"
    assert apk.is_file() and apk.stat().st_size > 1000, "build app/nDev.apk first (make app)"
    with zipfile.ZipFile(apk) as z:
        names = set(z.namelist())
        for need in ["AndroidManifest.xml", "classes.dex", "resources.arsc"]:
            assert need in names, f"APK missing {need}"
        assert any(n.startswith("res/") for n in names), "APK has no resources"
        assert any(re.search(r"res/drawable[^/]*/ic_launcher\.png$", n) for n in names), \
            "APK missing launcher icon"
        assert not any(n.endswith("ic_launcher.xml") for n in names), \
            "launcher icon must not be a placeholder shape"
    print("nDev package checks passed")


if __name__ == "__main__":
    main()
