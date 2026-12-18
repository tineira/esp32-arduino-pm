#!/usr/bin/env bash
# Tie the committed reference files to Espressif's real release.
#
#   check_upstream.sh <work dir>
#
# 1. upstream/esp32-<core>.json equals what extract_upstream.py takes from Espressif's live index.
# 2. Espressif's esp32s3-libs-<core>.zip has the checksum and size of that entry, and its
#    versions.txt, sdkconfig, <variant>/include/sdkconfig.h files and file list equal shipped/<core>/.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
. "$REPO/pins.env"
work=$1
mkdir -p "$work/upstream"
cd "$work/upstream"

curl -fsSL --retry 3 -o index.json "$UPSTREAM_INDEX_URL"
python3 "$REPO/scripts/extract_upstream.py" index.json "$CORE_VERSION" extract.json
if ! diff -u "$REPO/upstream/esp32-$CORE_VERSION.json" extract.json; then
  echo "check_upstream: FAIL, Espressif's index no longer matches upstream/esp32-$CORE_VERSION.json" >&2
  exit 1
fi
echo "check_upstream: OK, upstream/esp32-$CORE_VERSION.json equals Espressif's live index"

read -r url sum size < <(python3 - "$REPO/upstream/esp32-$CORE_VERSION.json" "$TARGET-libs" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
t = [t for t in d["tools"] if t["name"] == sys.argv[2]][0]
s = [s for s in t["systems"] if s["host"] == "x86_64-pc-linux-gnu"][0]
print(s["url"], s["checksum"].split(":", 1)[1], s["size"])
EOF
)
curl -fsSL --retry 3 -o libs.zip "$url"
echo "$sum  libs.zip" | sha256sum -c -
[ "$(stat -c %s libs.zip)" = "$size" ] || { echo "check_upstream: FAIL, size of $url" >&2; exit 1; }

rm -rf x && mkdir x && (cd x && unzip -q ../libs.zip)
root=$(ls x)
[ "$(ls x | wc -l)" = 1 ] || { echo "check_upstream: FAIL, $url has more than one root folder" >&2; exit 1; }
s="$REPO/shipped/$CORE_VERSION"
cmp "$s/versions.txt" "x/$root/versions.txt"
cmp "$s/sdkconfig" "x/$root/sdkconfig"
for h in "$s"/sdkconfig.h/*.h; do cmp "$h" "x/$root/$(basename "$h" .h)/include/sdkconfig.h"; done
(cd "x/$root" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) > files.txt
cmp "$s/files.txt" files.txt
echo "check_upstream: OK, shipped/$CORE_VERSION equals Espressif's $(basename "$url") (SHA-256 $sum)"
