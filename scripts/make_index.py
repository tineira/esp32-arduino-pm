#!/usr/bin/env python3
"""Write package_esp32_pm_index.json for this package.

The platform entry is Espressif's (upstream/esp32-<core>.json) unchanged, except:
- its version is <pm version>;
- its esp32s3-libs dependency is esp32s3-libs <pm version>, our archive.
Every other tool is Espressif's entry, unchanged (same URL, checksum and size).

Usage: make_index.py <upstream json> <pm version> <archive> <archive url> <out json>
"""
import hashlib
import json
import os
import sys

LIBS = "esp32s3-libs"


def main():
    if len(sys.argv) != 6:
        sys.exit(__doc__)
    upstream, pm_version, archive, url, out = sys.argv[1:]
    with open(upstream, encoding="utf-8") as f:
        up = json.load(f)
    plat = dict(up["platform"])
    core_version = plat["version"]
    if not pm_version.startswith(core_version + "-"):
        sys.exit(f"make_index: {pm_version} is not a build of {core_version}")

    h = hashlib.sha256()
    with open(archive, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    checksum = "SHA-256:" + h.hexdigest()
    size = os.path.getsize(archive)

    deps = []
    swapped = 0
    for dep in plat["toolsDependencies"]:
        dep = dict(dep)
        if dep["packager"] == "esp32" and dep["name"] == LIBS:
            if dep["version"] != core_version:
                sys.exit(f"make_index: upstream {LIBS} is {dep['version']}, expected {core_version}")
            dep["version"] = pm_version
            swapped += 1
        deps.append(dep)
    if swapped != 1:
        sys.exit(f"make_index: expected one {LIBS} dependency, found {swapped}")
    plat["version"] = pm_version
    plat["toolsDependencies"] = deps

    tools = []
    libs_hosts = None
    for tool in up["tools"]:
        if tool["name"] == LIBS:
            libs_hosts = [s["host"] for s in tool["systems"]]
            continue  # replaced below
        tools.append(tool)
    if not libs_hosts:
        sys.exit(f"make_index: upstream has no {LIBS} tool")
    tools.append({
        "name": LIBS,
        "version": pm_version,
        "systems": [
            {
                "host": host,
                "url": url,
                "archiveFileName": os.path.basename(archive),
                "checksum": checksum,
                "size": size,  # a number, as in Espressif's tool entries
            }
            for host in libs_hosts
        ],
    })

    package = dict(up["package"])
    package["platforms"] = [plat]
    package["tools"] = tools
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"packages": [package]}, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"make_index: esp32:esp32 {pm_version}, {LIBS} {checksum} {size} bytes -> {out}")


if __name__ == "__main__":
    main()
