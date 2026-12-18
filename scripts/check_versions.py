#!/usr/bin/env python3
"""Fail unless the built versions.txt equals the shipped one, branch labels aside.

A git line reads "name: <branch or tag> <short sha>"; a detached checkout has no
branch, so only the SHA is compared. Every other line must match exactly.

Usage: check_versions.py <shipped versions.txt> <built versions.txt>
"""
import re
import sys


def load(path):
    out = {}
    with open(path, encoding="utf-8") as f:
        for n, raw in enumerate(f, 1):
            line = raw.rstrip("\r\n")
            if not line.strip():
                continue
            m = re.match(r"^([^:\s]+):\s*(.*)$", line)
            if not m:
                sys.exit(f"check_versions: {path}:{n}: cannot read {line!r}")
            name, rest = m.group(1), m.group(2).split()
            # "<label> <sha>": keep the SHA only.
            if len(rest) == 2 and re.fullmatch(r"[0-9a-f]{7,40}", rest[1]):
                value = rest[1]
            else:
                value = " ".join(rest)
            if name in out:
                sys.exit(f"check_versions: {path}: {name} twice")
            out[name] = value
    return out


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    shipped, built = load(sys.argv[1]), load(sys.argv[2])
    diffs = []
    for name in sorted(set(shipped) | set(built)):
        a, b = shipped.get(name), built.get(name)
        if a != b:
            diffs.append(f"  {name}: shipped {a!r}, built {b!r}")
    if diffs:
        print("check_versions: FAIL, versions.txt differs from the shipped one:", file=sys.stderr)
        print("\n".join(diffs), file=sys.stderr)
        sys.exit(1)
    print(f"check_versions: OK, {len(built)} entries equal the shipped versions.txt (branch labels ignored)")


if __name__ == "__main__":
    main()
