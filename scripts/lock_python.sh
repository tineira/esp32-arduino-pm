#!/usr/bin/env bash
# Write the hash-locked requirements of the ESP-IDF Python environment.
#
#   scripts/lock_python.sh            (on Linux x86_64 with the CI image's Python, see README)
#
# Input: expected/python-packages.txt, the reviewed "pip freeze --all" of the venv.
# Output: configs/python/wheels.lock (packages with a wheel for this Python and platform) and
# configs/python/sdists.lock (the others), each line "name==version --hash=sha256:<file hash>".
# scripts/build.sh installs them with pip --require-hashes; nothing else reaches the venv.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 -m venv "$tmp/venv"
pip=("$tmp/venv/bin/python" -m pip download --isolated --no-deps --dest)
mkdir -p "$REPO/configs/python"
: > "$tmp/wheels.lock"; : > "$tmp/sdists.lock"
while read -r req; do
  req=${req%$'\r'}
  [ -n "$req" ] || continue
  d="$tmp/dl/$(echo "$req" | tr -c 'A-Za-z0-9.=_-' _)"
  mkdir -p "$d"
  if "${pip[@]}" "$d" --only-binary=:all: "$req" > /dev/null 2>&1; then out=wheels.lock
  elif "${pip[@]}" "$d" --no-binary=:all: "$req" > /dev/null 2>&1; then out=sdists.lock
  else echo "lock_python: FAIL, cannot download $req" >&2; exit 1; fi
  [ "$(ls "$d" | wc -l)" = 1 ] || { echo "lock_python: FAIL, $req gave $(ls "$d")" >&2; exit 1; }
  echo "$req --hash=sha256:$(sha256sum "$d"/* | cut -d' ' -f1)" >> "$tmp/$out"
  echo "lock_python: $req $out $(ls "$d")"
done < "$REPO/expected/python-packages.txt"
cp "$tmp/wheels.lock" "$tmp/sdists.lock" "$REPO/configs/python/"
echo "lock_python: $(wc -l < "$tmp/wheels.lock") wheels, $(wc -l < "$tmp/sdists.lock") source packages ($(python3 -c 'import sys,sysconfig;print(sys.version.split()[0], sysconfig.get_platform())'))"
