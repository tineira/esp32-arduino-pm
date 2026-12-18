#!/usr/bin/env bash
# Copy the licence files of every source the libraries are built from.
#
#   collect_licenses.sh <lib-builder dir> <dest dir>
#
# Paths under <dest> follow the source tree, for example
#   esp-idf/LICENSE, esp-idf/components/lwip/lwip/COPYING,
#   arduino-esp32/LICENSE.md, tinyusb/LICENSE, managed_components/espressif__mdns/LICENSE.
set -euo pipefail
lb=$1 dest=$2
mkdir -p "$dest"
names=( -iname 'LICENSE' -o -iname 'LICENSE.*' -o -iname 'LICENSE-*' -o -iname 'LICENCE*'
        -o -iname 'COPYING' -o -iname 'COPYING.*' -o -iname 'NOTICE' -o -iname 'NOTICE.*' )

copy_tree() { # source dir, name under dest
  local src=$1 name=$2
  [ -d "$src" ] || { echo "collect_licenses: missing $src" >&2; exit 1; }
  (cd "$src" && find . -path ./.git -prune -o -type f \( "${names[@]}" \) -print) | LC_ALL=C sort |
  while read -r f; do
    mkdir -p "$dest/$name/$(dirname "$f")"
    cp "$src/$f" "$dest/$name/$f"
  done
}

copy_tree "$lb/esp-idf" esp-idf
copy_tree "$lb/components/arduino" arduino-esp32
copy_tree "$lb/components/arduino_tinyusb/tinyusb" tinyusb
for c in "$lb"/managed_components/*/; do
  copy_tree "$c" "managed_components/$(basename "$c")"
done

cat > "$dest/README.txt" <<'EOF'
Licences of the sources these libraries are built from.

The libraries in this archive are built from ESP-IDF (Apache-2.0), the Arduino-ESP32
core (LGPL-2.1), TinyUSB (MIT) and the managed components listed in versions.txt,
each under its own licence. The files below are copied from those source trees; the
folder names follow the source trees.

The build scripts that made this archive are MIT: https://github.com/tineira/esp32-arduino-pm
EOF
echo "collect_licenses: $(find "$dest" -type f | wc -l) files"
for want in esp-idf/LICENSE arduino-esp32/LICENSE.md tinyusb/LICENSE; do
  [ -f "$dest/$want" ] || { echo "collect_licenses: FAIL, no $want" >&2; exit 1; }
done
