#!/usr/bin/env python3
"""Extract one Arduino-ESP32 release from Espressif's package index.

Writes the package header, the esp32 platform entry and every tool it depends on
(packager "esp32") unchanged. Tools of other packagers (dfu-util, packager
"arduino") stay in Arduino's own index, which arduino-cli always loads.

Usage: extract_upstream.py <package_esp32_index.json> <version> <out.json>
"""
import json
import sys


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    src, version, out = sys.argv[1:]
    with open(src, encoding="utf-8") as f:
        index = json.load(f)
    pkgs = [p for p in index["packages"] if p["name"] == "esp32"]
    if len(pkgs) != 1:
        sys.exit("extract_upstream: expected one package named esp32")
    pkg = pkgs[0]
    plats = [p for p in pkg["platforms"] if p["architecture"] == "esp32" and p["version"] == version]
    if len(plats) != 1:
        sys.exit(f"extract_upstream: expected one esp32 platform {version}, found {len(plats)}")
    plat = plats[0]
    tools = []
    for dep in plat["toolsDependencies"]:
        if dep["packager"] != "esp32":
            continue
        found = [t for t in pkg["tools"] if t["name"] == dep["name"] and t["version"] == dep["version"]]
        if len(found) != 1:
            sys.exit(f"extract_upstream: tool {dep['name']} {dep['version']} found {len(found)} times")
        tools.append(found[0])
    header = {k: pkg[k] for k in ("name", "maintainer", "websiteURL", "email", "help") if k in pkg}
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"package": header, "platform": plat, "tools": tools}, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"extract_upstream: esp32 {version}, {len(tools)} tools -> {out}")


if __name__ == "__main__":
    main()
