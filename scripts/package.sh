#!/usr/bin/env bash
# Package the built libraries the way Espressif packages esp32s3-libs, plus licences.
#
#   package.sh <lib-builder dir> <dist dir>
#
# Archive: <dist>/esp32s3-libs-<pm version>.tar.gz with one root folder, esp32s3-libs/
# (arduino-cli strips it), holding the built esp32s3/ tree, versions.txt, LICENSES/ and
# BUILD-INFO.txt. Left out of the payload, against the built tree:
# - esp_sr/ (srmodels.bin, the ESP-SR speech models, and its partitions.csv). The Arduino
#   build copies it only for sketches that use the ESP_SR library; nothing links it.
# - pioarduino-build.py and dependencies.lock, which Espressif's archive does not carry
#   either (the lock is checked against expected/dependencies.lock instead).
# The payload's file list must then equal Espressif's (shipped/<core>/files.txt) except
# for the lines in expected/files.diff.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
. "$REPO/pins.env"
lb=$1 dist=$2
built="$lb/out/tools/esp32-arduino-libs/$TARGET"
name="$TARGET-libs-$PM_VERSION"
stage="$dist/stage/$TARGET-libs"
export LC_ALL=C

rm -rf "$dist/stage" && mkdir -p "$stage"
cp -a "$built/." "$stage/"
rm -rf "$stage/esp_sr" "$stage/pioarduino-build.py" "$stage/dependencies.lock"
cp "$lb/out/tools/esp32-arduino-libs/versions.txt" "$stage/versions.txt"

# File list guard (payload only, before licences and build info are added).
if [ -n "$(find "$stage" -type l)" ]; then
  echo "package: FAIL, the built tree contains symlinks:" >&2; find "$stage" -type l >&2; exit 1
fi
(cd "$stage" && find . ! -type d | sed 's|^\./||' | sort) > "$dist/files.txt"
diff "$REPO/shipped/$CORE_VERSION/files.txt" "$dist/files.txt" | grep -E '^[<>]' > "$dist/files.diff" || true
if ! diff -u "$REPO/expected/files.diff" "$dist/files.diff"; then
  echo "package: FAIL, the file list differs from Espressif's beyond expected/files.diff" >&2
  exit 1
fi
echo "package: OK, $(wc -l < "$dist/files.txt") files; differences from Espressif's list as reviewed ($(wc -l < "$dist/files.diff") lines)"

"$REPO/scripts/collect_licenses.sh" "$lb" "$stage/LICENSES"
commit=$(git -C "$REPO" rev-parse HEAD 2>/dev/null || echo unknown)
{
  echo "esp32s3-libs $PM_VERSION: Arduino-ESP32 $CORE_VERSION's $TARGET libraries rebuilt with power management."
  echo "Built by https://github.com/tineira/esp32-arduino-pm at commit $commit."
  # A release requires "Shortcuts: none" (.github/workflows/build.yml).
  shortcuts=""
  [ "${SKIP_BUILD:-0}" = 1 ] && shortcuts="$shortcuts SKIP_BUILD=1 (guards and packaging rerun on an existing build tree)"
  [ "${SKIP_UPSTREAM_CHECK:-0}" = 1 ] && shortcuts="$shortcuts SKIP_UPSTREAM_CHECK=1 (reference not checked against Espressif's release)"
  [ "${UPDATE_LOCK:-0}" = 1 ] && shortcuts="$shortcuts UPDATE_LOCK=1 (components solved without the reviewed lock)"
  echo "Shortcuts:${shortcuts:- none}"
  echo
  echo "Inputs (pins.env):"
  grep -E '^[A-Z_]+=' "$REPO/pins.env" | sed 's/^/  /'
  echo
  echo "Options added to configs/defconfig.$TARGET (configs/defconfig.pm):"
  grep -E '^CONFIG_' "$REPO/configs/defconfig.pm" | sed 's/^/  /'
  echo
  echo "Resulting sdkconfig difference from stock (expected/sdkconfig.diff):"
  sed 's/^/  /' "$REPO/expected/sdkconfig.diff"
} > "$stage/BUILD-INFO.txt"

# Reproducible archive: sorted names, fixed owner and time (the repo commit time), no gzip timestamp.
epoch=${SOURCE_DATE_EPOCH:-$(git -C "$REPO" log -1 --format=%ct 2>/dev/null || echo 0)}
tar --sort=name --format=gnu --owner=0 --group=0 --numeric-owner --mtime="@$epoch" \
    --mode='u+rwX,go+rX,go-w' -C "$dist/stage" -cf - "$TARGET-libs" | gzip -9 -n > "$dist/$name.tar.gz"
(cd "$dist" && sha256sum "$name.tar.gz" > "$name.tar.gz.sha256")
echo "package: $dist/$name.tar.gz $(stat -c %s "$dist/$name.tar.gz") bytes, SHA-256 $(cut -d' ' -f1 "$dist/$name.tar.gz.sha256")"
rm -rf "$dist/stage"
