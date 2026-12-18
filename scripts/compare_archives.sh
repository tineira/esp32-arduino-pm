#!/usr/bin/env bash
# Compare a released archive with the reviewed one (README, "Release", step 4).
#
#   compare_archives.sh <reviewed.tar.gz> <released.tar.gz>
#
# Two builds of one commit are not byte-identical: esp_matter compiles in its build time, and a
# build on another folder compiles in that path. So:
# - both have the same files, and no symlinks;
# - a file that differs in bytes must be one of:
#   - BUILD-INFO.txt (commit and build notes; shown) or esp_matter's FirmwareBuildTime.h;
#   - a .a or .elf whose disassembly (objdump -d) is identical, or libespressif__esp_matter.a;
#   - a text file that is identical once the lib-builder folder path is replaced.
# Needs xtensa-esp32s3-elf-objdump: $OBJDUMP, or found under $IDF_TOOLS_PATH (default ./work/espressif).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
a=$1 b=$2
OBJDUMP=${OBJDUMP:-$(find "${IDF_TOOLS_PATH:-$REPO/work/espressif}" -name xtensa-esp32s3-elf-objdump -type f 2>/dev/null | head -1)}
[ -x "$OBJDUMP" ] || { echo "compare_archives: set OBJDUMP to xtensa-esp32s3-elf-objdump" >&2; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/a" "$tmp/b"
tar xzf "$a" -C "$tmp/a"
tar xzf "$b" -C "$tmp/b"
export LC_ALL=C
for d in a b; do
  [ -z "$(find "$tmp/$d" -type l)" ] || { echo "compare_archives: FAIL, $d has symlinks" >&2; exit 1; }
  (cd "$tmp/$d" && find . ! -type d | sort) > "$tmp/$d.list"
done
if ! diff "$tmp/a.list" "$tmp/b.list" > "$tmp/list.diff"; then
  echo "compare_archives: FAIL, the file lists differ:" >&2; cat "$tmp/list.diff" >&2; exit 1
fi

code() { "$OBJDUMP" -d "$1" 2>/dev/null | grep -vE 'file format|^In archive|^$'; }
norm() { sed -E 's#/[^ "*]*/esp32-arduino-lib-builder#<lib-builder>#g' "$1"; }
same=0 code_same=0 path_only=0 allowed=0 bad=0
while read -r f; do
  x="$tmp/a/$f" y="$tmp/b/$f"
  if cmp -s "$x" "$y"; then same=$((same + 1)); continue; fi
  case "$f" in
    */BUILD-INFO.txt)
      echo "compare_archives: BUILD-INFO.txt differs (expected):"; diff "$x" "$y" | sed 's/^/  /' || true
      allowed=$((allowed + 1)) ;;
    */include/esp-idf/espressif__esp_matter/FirmwareBuildTime.h)
      allowed=$((allowed + 1)) ;;
    *.a|*.elf)
      if cmp -s <(code "$x") <(code "$y"); then code_same=$((code_same + 1))
      elif [ "$(basename "$f")" = libespressif__esp_matter.a ]; then
        echo "compare_archives: $f differs in code (expected: esp_matter compiles in its build time)"
        allowed=$((allowed + 1))
      else echo "compare_archives: FAIL, $f differs in code" >&2; bad=$((bad + 1)); fi ;;
    *)
      if cmp -s <(norm "$x") <(norm "$y"); then path_only=$((path_only + 1))
      else echo "compare_archives: FAIL, $f differs" >&2; diff <(norm "$x") <(norm "$y") | head -5 >&2 || true; bad=$((bad + 1)); fi ;;
  esac
done < "$tmp/a.list"
echo "compare_archives: $(wc -l < "$tmp/a.list") files: $same identical, $code_same with identical code," \
  "$path_only differing only in the build path, $allowed expected differences, $bad unexpected"
[ $bad = 0 ] || { echo "compare_archives: FAIL" >&2; exit 1; }
echo "compare_archives: OK"
