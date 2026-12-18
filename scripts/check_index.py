#!/usr/bin/env python3
"""Check package_esp32_pm_index.json against the archive and Espressif's entry.

- One package, one platform. The package header equals upstream's.
- The platform equals upstream's except its version (<pm version>) and the version of its
  <target>-libs dependency (<pm version>).
- The tools other than <target>-libs equal upstream's, in the same order.
- <target>-libs <pm version> lists upstream's hosts (at least one), each with URL <url base>/<archive
  name>, the archive's SHA-256 and its size.

Usage: check_index.py <index> <upstream json> <archive> <pm version> <target> <url base>
Run by scripts/build.sh after it writes the index, and by the release job before it publishes.
"""
import hashlib
import json
import os
import sys


def fail(msg):
    sys.exit(f"check_index: FAIL, {msg}")


def main():
    if len(sys.argv) != 7:
        sys.exit(__doc__)
    index_path, upstream_path, archive, version, target, base = sys.argv[1:]
    libs = f"{target}-libs"
    with open(index_path, encoding="utf-8") as f:
        index = json.load(f)
    with open(upstream_path, encoding="utf-8") as f:
        up = json.load(f)

    if len(index.get("packages", [])) != 1:
        fail("expected one package")
    pkg = index["packages"][0]
    header = {k: v for k, v in pkg.items() if k not in ("platforms", "tools")}
    if header != up["package"]:
        fail("package header differs from upstream")

    if len(pkg.get("platforms", [])) != 1:
        fail("expected one platform")
    plat, up_plat = dict(pkg["platforms"][0]), dict(up["platform"])
    if plat.get("version") != version:
        fail(f"platform version {plat.get('version')!r}, expected {version!r}")
    want_deps = []
    for dep in up_plat["toolsDependencies"]:
        dep = dict(dep)
        if dep["packager"] == "esp32" and dep["name"] == libs:
            dep["version"] = version
        want_deps.append(dep)
    if plat["toolsDependencies"] != want_deps:
        fail(f"platform toolsDependencies differ from upstream (beyond {libs} {version})")
    for k in ("version", "toolsDependencies"):
        plat.pop(k)
        up_plat.pop(k)
    if plat != up_plat:
        fail("platform entry differs from upstream (URL, checksum, size, boards or other fields)")

    ours = [t for t in pkg["tools"] if t["name"] == libs]
    others = [t for t in pkg["tools"] if t["name"] != libs]
    up_others = [t for t in up["tools"] if t["name"] != libs]
    up_libs = [t for t in up["tools"] if t["name"] == libs]
    if others != up_others:
        fail(f"the {len(others)} other tools differ from upstream's {len(up_others)}")
    if len(ours) != 1 or ours[0]["version"] != version:
        fail(f"expected one {libs} {version}")
    systems = ours[0].get("systems", [])
    if not systems:
        fail(f"{libs} has no systems")
    if sorted(s["host"] for s in systems) != sorted(s["host"] for s in up_libs[0]["systems"]):
        fail(f"{libs} hosts differ from upstream's")

    h = hashlib.sha256()
    with open(archive, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    digest = "SHA-256:" + h.hexdigest()
    size = os.path.getsize(archive)
    url = base.rstrip("/") + "/" + os.path.basename(archive)
    for s in systems:
        if s.get("url") != url:
            fail(f"{s.get('host')}: URL {s.get('url')!r}, expected {url!r}")
        if s.get("checksum") != digest:
            fail(f"{s.get('host')}: checksum {s.get('checksum')!r}, expected {digest!r}")
        if int(s.get("size", -1)) != size:
            fail(f"{s.get('host')}: size {s.get('size')!r}, expected {size}")
        if s.get("archiveFileName") != os.path.basename(archive):
            fail(f"{s.get('host')}: archiveFileName {s.get('archiveFileName')!r}")
    print(f"check_index: OK, platform and {len(others)} tools equal upstream; {libs} {version} on "
          f"{len(systems)} hosts at {url}, {digest}, {size} bytes")


if __name__ == "__main__":
    main()
