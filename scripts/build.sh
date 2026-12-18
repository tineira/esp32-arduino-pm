#!/usr/bin/env bash
# Build Arduino-ESP32's esp32s3 libraries with power management, check them, package them.
#
#   scripts/build.sh            all steps (as CI runs it)
#
# Environment:
#   WORK      scratch folder (default ./work): sources, ESP-IDF tools, build tree
#   DIST      output folder (default ./dist): archive, checksum, index, actual diffs
#   INDEX_URL_BASE  where the archive will be downloaded from (default: this repo's
#             GitHub release for $PM_VERSION)
#   SKIP_UPSTREAM_CHECK=1  skip scripts/check_upstream.sh (offline rebuilds)
#   SKIP_BUILD=1  reuse the build tree in $WORK: run only the guards, packaging and index
#   UPDATE_LOCK=1  do not seed expected/dependencies.lock (a core bump writes a new one)
#
# Needs: git, curl, unzip, jq, python3 (+ venv), cmake, ninja, ccache, flex, bison, gperf.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
. "$REPO/pins.env"
WORK=$(mkdir -p "${WORK:-$REPO/work}" && cd "${WORK:-$REPO/work}" && pwd)
DIST=$(mkdir -p "${DIST:-$REPO/dist}" && cd "${DIST:-$REPO/dist}" && pwd)
export IDF_TOOLS_PATH=${IDF_TOOLS_PATH:-$WORK/espressif}
LB=$WORK/esp32-arduino-lib-builder
SLUG=${GITHUB_REPOSITORY:-tineira/esp32-arduino-pm}
INDEX_URL_BASE=${INDEX_URL_BASE:-https://github.com/$SLUG/releases/download/v$PM_VERSION}
ARCHIVE=$TARGET-libs-$PM_VERSION.tar.gz

step() { echo; echo "=== $* ($(date -u '+%H:%M:%S'))"; }

# The ESP-IDF Python environment (idf-component-manager, kconfig, esptool...) runs inside this
# build. IDF_MM is the IDF major.minor, which names the constraints file and the venv.
IDF_MM=$(echo "$IDF_TAG" | sed -E 's/^v([0-9]+\.[0-9]+).*/\1/')
CONSTRAINTS=espidf.constraints.v$IDF_MM.txt

# check_python: the constraints file in IDF_TOOLS_PATH is the reviewed copy, and the venv's
# packages are exactly expected/python-packages.txt.
check_python() {
  local ok=0 venv
  mkdir -p "$DIST/actual"
  if cmp -s "$REPO/configs/$CONSTRAINTS" "$IDF_TOOLS_PATH/$CONSTRAINTS"; then
    echo "check_python: OK, $CONSTRAINTS is the reviewed copy (SHA-256 $(sha256sum "$REPO/configs/$CONSTRAINTS" | cut -c1-64))"
  else
    echo "check_python: FAIL, $IDF_TOOLS_PATH/$CONSTRAINTS is not configs/$CONSTRAINTS" >&2; ok=1
  fi
  venv=$(ls -d "$IDF_TOOLS_PATH"/python_env/idf"$IDF_MM"_py*_env 2>/dev/null || true)
  if [ "$(echo "$venv" | grep -c .)" != 1 ]; then
    echo "check_python: FAIL, expected one ESP-IDF venv in $IDF_TOOLS_PATH/python_env, found: $venv" >&2; return 1
  fi
  "$venv/bin/python" -m pip freeze --all > "$DIST/actual/python-packages.txt"
  if diff -u "$REPO/expected/python-packages.txt" "$DIST/actual/python-packages.txt"; then
    echo "check_python: OK, $(wc -l < "$DIST/actual/python-packages.txt") packages in $(basename "$venv") equal expected/python-packages.txt"
  else
    echo "check_python: FAIL, the ESP-IDF venv differs from expected/python-packages.txt" >&2; ok=1
  fi
  return $ok
}

# retry <command...>: up to 3 tries, for network steps.
retry() {
  local n
  for n in 1 2 3; do
    "$@" && return 0
    echo "retry: try $n of 3 failed: $*" >&2
    sleep $((n * 15))
  done
  return 1
}

# fetch <dir> <url> <sha>: shallow checkout of exactly <sha>, detached.
fetch() {
  local dir=$1 url=$2 sha=$3
  rm -rf "$dir"
  git init -q "$dir"
  git -C "$dir" remote add origin "$url"
  retry git -C "$dir" fetch -q --depth 1 origin "$sha"
  git -C "$dir" checkout -q --detach FETCH_HEAD
  [ "$(git -C "$dir" rev-parse HEAD)" = "$sha" ] || { echo "fetch: $dir is not at $sha" >&2; exit 1; }
  echo "fetch: $(basename "$dir") at $sha"
}

# abbrev <dir> <versions.txt name>: in a shallow clone "git rev-parse --short" gives 7-8
# characters; Espressif's full clones gave the lengths in versions.txt. The lib-builder writes
# these short SHAs into versions.txt and into each sdkconfig.h (CONFIG_ARDUINO_IDF_COMMIT, a
# string in the libraries), so use the shipped length.
abbrev() {
  local n
  n=$(awk -v k="$2:" '$1 == k { print length($NF) }' "$REPO/shipped/$CORE_VERSION/versions.txt")
  [ -n "$n" ] || { echo "abbrev: no $2 in versions.txt" >&2; exit 1; }
  git -C "$1" config core.abbrev "$n"
}

if [ "${SKIP_UPSTREAM_CHECK:-0}" != 1 ]; then
  step "Check the shipped reference against Espressif's release"
  "$REPO/scripts/check_upstream.sh" "$WORK"
fi

if [ "${SKIP_BUILD:-0}" != 1 ]; then
step "Fetch sources at the pins"
fetch "$LB" "$LIB_BUILDER_REPO" "$LIB_BUILDER_SHA"
abbrev "$LB" lib-builder
fetch "$LB/components/arduino_tinyusb/tinyusb" "$TINYUSB_REPO" "$TINYUSB_SHA"
abbrev "$LB/components/arduino_tinyusb/tinyusb" tinyusb
# The lib-builder's own TinyUSB patches, as tools/update-components.sh applies them,
# except that a patch that does not apply is an error here.
for p in "$LB"/patches/tinyusb/*.diff; do
  [ -e "$p" ] || continue
  git -C "$LB/components/arduino_tinyusb/tinyusb" apply "$p"
  echo "patch: TinyUSB + $(basename "$p")"
done
fetch "$LB/components/arduino" "$ARDUINO_REPO" "$ARDUINO_SHA"
abbrev "$LB/components/arduino" arduino
fetch "$LB/esp-idf" "$IDF_REPO" "$IDF_SHA"
abbrev "$LB/esp-idf" esp-idf
# IDF_VER (compiled into the libraries) comes from "git describe": fetch the tag too.
retry git -C "$LB/esp-idf" fetch -q --depth 1 origin "refs/tags/$IDF_TAG:refs/tags/$IDF_TAG"
[ "$(git -C "$LB/esp-idf" rev-parse "$IDF_TAG^{commit}")" = "$IDF_SHA" ] || { echo "$IDF_TAG is not $IDF_SHA" >&2; exit 1; }
retry git -C "$LB/esp-idf" submodule update -q --init --recursive --depth 1 --jobs 4
echo "esp-idf: $(git -C "$LB/esp-idf" describe --tags --match 'v*.*')"

step "Pin managed components, add the PM options"
python3 "$REPO/scripts/pin_components.py" "$LB/main/idf_component.yml" \
  "$REPO/shipped/$CORE_VERSION/versions.txt" "$ESP32_CAMERA_SHA"
cat "$REPO/configs/defconfig.pm" >> "$LB/configs/defconfig.$TARGET"
# The reviewed lock goes in before any idf.py run. With it, idf-component-manager downloads
# exactly the locked versions and rejects a registry hash or downloaded files that differ from
# the lock's component_hash (InvalidComponentHashError) before CMake runs any component's code.
# Without it, the manager would accept what the registry serves and write a new lock.
if [ "${UPDATE_LOCK:-0}" = 1 ]; then
  echo "UPDATE_LOCK=1: no seeded lock; the component manager solves and writes a new one (core bumps only)"
else
  cp "$REPO/expected/dependencies.lock" "$LB/dependencies.lock"
  echo "lock: seeded $LB/dependencies.lock from expected/dependencies.lock"
fi
git -C "$LB" diff --stat

step "Install the ESP-IDF tools for $TARGET"
# Toolchains and tools: idf_tools.py checks each download against IDF's tools/tools.json SHA-256.
python3 "$LB/esp-idf/tools/idf_tools.py" install --targets="$TARGET"

step "Create the ESP-IDF Python environment from the hash-locked requirements"
# Instead of idf_tools.py install-python-env, which installs the newest allowed packages from
# PyPI without hashes and fetches its constraints file from dl.espressif.com. The venv is at the
# path and has the idf_version.txt that idf_tools.py and export.sh expect. --isolated ignores pip
# configuration and PIP_* variables. Wheels first (pip and setuptools included), then the source
# packages, built with the venv's own hash-pinned setuptools (--no-build-isolation: no unhashed
# build dependencies are fetched).
# The constraints file is still read (offline) by export.sh's dependency check: the reviewed copy.
mkdir -p "$IDF_TOOLS_PATH"
cp "$REPO/configs/$CONSTRAINTS" "$IDF_TOOLS_PATH/$CONSTRAINTS"
pyver=$(python3 -c 'import sys; print(f"{sys.version_info[0]}.{sys.version_info[1]}")')
venv="$IDF_TOOLS_PATH/python_env/idf${IDF_MM}_py${pyver}_env"
rm -rf "$IDF_TOOLS_PATH/python_env"
python3 -m venv "$venv"
printf '%s' "$IDF_MM" > "$venv/idf_version.txt"
"$venv/bin/python" -m pip install --isolated --no-input --no-cache-dir --no-deps --require-hashes \
  --only-binary=:all: -r "$REPO/configs/python/wheels.lock"
"$venv/bin/python" -m pip install --isolated --no-input --no-cache-dir --no-deps --require-hashes \
  --no-binary=:all: --no-build-isolation -r "$REPO/configs/python/sdists.lock"
check_python

if [ "${UPDATE_LOCK:-0}" != 1 ]; then
  # A lock the component manager cannot parse makes it re-solve silently and write a new one
  # ("recreating lock file"). So load the seeded lock with the manager's own code first.
  "$venv/bin/python" - "$LB/dependencies.lock" <<'PY'
import sys
from idf_component_tools.lock import LockManager
s = LockManager(sys.argv[1]).load()
if not s.manifest_hash or not s.dependencies:
    sys.exit("lock: FAIL, the seeded lock has no manifest_hash or no dependencies")
print(f"lock: OK, the component manager reads the seeded lock ({len(s.dependencies)} dependencies)")
PY
fi

step "Build (lib-builder: ./build.sh -s -t $TARGET)"
(
  cd "$LB"
  # tools/config.sh builds clone and push URLs from these; this build clones and pushes nothing.
  unset GITHUB_TOKEN GITHUB_REPOSITORY_OWNER
  export IDF_PATH=$LB/esp-idf
  # shellcheck disable=SC1091
  . "$IDF_PATH/export.sh" > /dev/null
  ./build.sh -s -t "$TARGET"
)
fi
built=$LB/out/tools/esp32-arduino-libs

step "Guards"
mkdir -p "$DIST/actual"
cp "$built/versions.txt" "$DIST/actual/versions.txt"
cp "$built/$TARGET/dependencies.lock" "$DIST/actual/dependencies.lock"
fail=0
check_python || fail=1
python3 "$REPO/scripts/check_versions.py" "$REPO/shipped/$CORE_VERSION/versions.txt" "$built/versions.txt" || fail=1
"$REPO/scripts/check_config.sh" "$REPO/shipped/$CORE_VERSION" "$built/$TARGET" "$REPO/expected" "$DIST/actual" || fail=1
if diff -u "$REPO/expected/dependencies.lock" "$built/$TARGET/dependencies.lock"; then
  echo "check_lock: OK, every managed component has the reviewed version and component hash"
else
  echo "check_lock: FAIL, dependencies.lock differs from expected/dependencies.lock" >&2; fail=1
fi
[ $fail = 0 ] || { echo "guards: FAIL (actual files in $DIST/actual)" >&2; exit 1; }

step "Package"
"$REPO/scripts/package.sh" "$LB" "$DIST"

step "Index"
python3 "$REPO/scripts/make_index.py" "$REPO/upstream/esp32-$CORE_VERSION.json" "$PM_VERSION" \
  "$DIST/$ARCHIVE" "${INDEX_URL_BASE%/}/$ARCHIVE" "$DIST/package_esp32_pm_index.json"
python3 "$REPO/scripts/check_index.py" "$DIST/package_esp32_pm_index.json" "$REPO/upstream/esp32-$CORE_VERSION.json" \
  "$DIST/$ARCHIVE" "$PM_VERSION" "$TARGET" "$INDEX_URL_BASE"
echo
echo "build: OK"
