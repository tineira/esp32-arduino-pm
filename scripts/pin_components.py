#!/usr/bin/env python3
"""Pin every managed component of the lib-builder's main/idf_component.yml.

Each "namespace__name: version" line of the shipped versions.txt becomes an exact
"==version" dependency. A dependency that main already lists gets its version line
replaced in place; the others are added. esp32-camera (a git dependency with no
version in versions.txt) is pinned to a commit SHA.

Without the pins the component manager takes the newest match (mdns 1.16.1 instead
of 1.13.1 in the first spike build).

Usage: pin_components.py <idf_component.yml> <shipped versions.txt> <esp32-camera sha>
"""
import re
import sys

CAMERA = "espressif/esp32-camera"


def read_pins(path):
    pins = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"^([a-z0-9_.-]+)__([^:\s]+):\s*(\S*)\s*$", line.rstrip("\r\n"))
            if not m:
                continue
            key = f"{m.group(1)}/{m.group(2)}"
            if m.group(3):
                pins[key] = m.group(3)
            elif key != CAMERA:
                sys.exit(f"pin_components: {key} has no version in {path}")
    return pins


def blocks(lines):
    """Yield (key, start, end) for each dependency under 'dependencies:'."""
    try:
        top = lines.index("dependencies:")
    except ValueError:
        sys.exit("pin_components: no 'dependencies:' line")
    i = top + 1
    while i < len(lines):
        line = lines[i]
        if line and not line.startswith(" "):
            break  # next top-level key
        m = re.match(r"^  ([^\s#][^:]*):(.*)$", line)
        if m:
            j = i + 1
            while j < len(lines) and (lines[j].startswith("    ") or lines[j].strip() == ""):
                j += 1
            yield m.group(1), m.group(2).strip(), i, j
            i = j
        else:
            i += 1


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    manifest, versions, camera_sha = sys.argv[1:]
    if not re.fullmatch(r"[0-9a-f]{40}", camera_sha):
        sys.exit("pin_components: the esp32-camera pin must be a full commit SHA")
    pins = read_pins(versions)
    with open(manifest, encoding="utf-8") as f:
        lines = f.read().split("\n")

    present = {}
    # Replace in place, from the end so earlier indexes stay valid.
    for key, inline, start, end in reversed(list(blocks(lines))):
        present[key] = True
        if key == "idf":
            continue
        if key == CAMERA:
            want = camera_sha
        elif key in pins:
            want = "==" + pins[key]
        else:
            continue  # checked below
        if inline:
            sys.exit(f"pin_components: {key} has an inline version; expected a block")
        body = lines[start + 1:end]
        vidx = [n for n, l in enumerate(body) if re.match(r"^    version:", l)]
        if len(vidx) > 1:
            sys.exit(f"pin_components: {key} has two version lines")
        new = f'    version: "{want}"'
        if vidx:
            body[vidx[0]] = new
        else:
            body.insert(0, new)
        lines[start + 1:end] = body

    added = [f"  # esp32-arduino-pm: pinned to the shipped versions.txt ({versions.rsplit('/', 1)[-1]})"]
    for key in sorted(pins):
        if key not in present:
            added += [f"  {key}:", f'    version: "=={pins[key]}"']
    if len(added) > 1:
        top = lines.index("dependencies:")
        lines[top + 1:top + 1] = added

    # Check: every dependency but idf is now exact.
    bad = []
    seen = set()
    for key, inline, start, end in blocks(lines):
        seen.add(key)
        if key == "idf":
            continue
        ver = None
        for l in lines[start + 1:end]:
            m = re.match(r'^    version:\s*"?([^"\s]+)"?\s*$', l)
            if m:
                ver = m.group(1)
        is_git = any(re.match(r"^    git:", l) for l in lines[start + 1:end])
        if is_git:
            ok = ver is not None and re.fullmatch(r"[0-9a-f]{40}", ver) is not None
        else:
            ok = ver is not None and ver.startswith("==") and key in pins and ver == "==" + pins[key]
        if not ok:
            bad.append(f"{key}: {ver}")
    missing = [k for k in pins if k not in seen]
    if CAMERA not in seen:
        missing.append(CAMERA)
    if bad or missing:
        for b in bad:
            print(f"pin_components: not pinned: {b}", file=sys.stderr)
        for k in missing:
            print(f"pin_components: missing: {k}", file=sys.stderr)
        sys.exit(1)

    with open(manifest, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))
    print(f"pin_components: {len(pins)} registry components pinned, {CAMERA} at {camera_sha}")


if __name__ == "__main__":
    main()
