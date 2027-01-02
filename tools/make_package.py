#!/usr/bin/env python3
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
"""Build a NEMESIS install zip from this nDev package folder."""
from __future__ import annotations

import argparse
import re
import sys
import zipfile
from pathlib import Path

VER_RE = re.compile(r"^\d+(\.\d+)*$")
ID_RE = re.compile(r"^[A-Za-z0-9_][A-Za-z0-9._-]{0,63}$")


def parse_ini(text: str) -> dict[tuple[str, str], str]:
    out: dict[tuple[str, str], str] = {}
    sec = ""
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or line.startswith(";"):
            continue
        if line.startswith("[") and "]" in line:
            sec = line[1:line.index("]")].strip()
            continue
        if "=" not in line:
            continue
        key, val = line.split("=", 1)
        key, val = key.strip(), val.strip()
        if val.startswith('"') and val.endswith('"'):
            val = val[1:-1]
        out.setdefault((sec, key), val)
    return out


def check(root: Path) -> None:
    meta = root / "NEMESIS.data"
    if not meta.is_file():
        raise SystemExit("missing NEMESIS.data")
    kv = parse_ini(meta.read_text(encoding="utf-8-sig"))
    get = lambda k: kv.get(("nemesis", k), "")
    if not ID_RE.match(get("id") or ""):
        raise SystemExit(f"bad id={get('id')!r}")
    if not get("type"):
        raise SystemExit("type= is missing")
    if not VER_RE.match(get("package-version") or ""):
        raise SystemExit("package-version must be dotted numbers")
    if len(get("short-desc")) > 64:
        raise SystemExit("short-desc over 64 characters")
    if len(get("detailed-desc")) > 256:
        raise SystemExit("detailed-desc over 256 characters")
    app = kv.get(("app.0", "path"), "")
    if not app or not (root / app).is_file():
        raise SystemExit(f"app.0 path is missing: {app!r}")
    if not (root / "bin/wifi-boot.jar").is_file():
        raise SystemExit("missing bin/wifi-boot.jar; build the app first")
    svc = kv.get(("service.0", "path"), "")
    if not svc or not (root / svc).is_file():
        raise SystemExit(f"service.0 path is missing: {svc!r}")
    for hook in ("postinstall", "preuninstall"):
        rel = get(hook)
        if rel and not (root / rel).is_file():
            raise SystemExit(f"{hook}={rel} is missing")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("pkg_dir", nargs="?", type=Path, default=Path("."))
    ap.add_argument("-o", "--output", type=Path, default=Path("dist/ndev.zip"))
    args = ap.parse_args()
    root = args.pkg_dir.resolve()
    check(root)
    out = args.output if args.output.is_absolute() else root / args.output
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", compression=zipfile.ZIP_DEFLATED) as z:
        for p in sorted(root.rglob("*")):
            if not p.is_file():
                continue
            parts = p.relative_to(root).parts
            if parts[0] in ("native", "dist", "tests", "tools", "assets") or parts[0] == "social-preview.png" or any(x.startswith(".") for x in parts):
                continue
            z.write(p, p.relative_to(root).as_posix())
    print(f"Wrote {out} ({out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
