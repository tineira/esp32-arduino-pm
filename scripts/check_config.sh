#!/usr/bin/env bash
# Compare the built configuration with the shipped one, against the reviewed lists.
#
#   check_config.sh <shipped dir> <built esp32s3 dir> <expected dir> <actual out dir>
#
# - sdkconfig: setting lines only ("CONFIG_X=..." and "# CONFIG_X is not set"), diffed
#   with GNU diff; the "<" / ">" lines must equal <expected dir>/sdkconfig.diff.
# - <variant>/include/sdkconfig.h for each memory variant: "#define CONFIG_" lines,
#   diffed the same way; must equal <expected dir>/sdkconfig.h/<variant>.diff.
# The actual diffs are written to <actual out dir> so a failed run shows them.
set -euo pipefail
shipped=$1 built=$2 expected=$3 actual=$4
mkdir -p "$actual/sdkconfig.h"
export LC_ALL=C
fail=0

settings() { grep -E '^(CONFIG_[A-Za-z0-9_]+=|# CONFIG_[A-Za-z0-9_]+ is not set$)' "$1" || true; }
defines() { grep -E '^#define CONFIG_' "$1" || true; }

compare() { # label actual expected
  if diff -u "$3" "$2" > "$2.vs-expected"; then
    echo "check_config: OK, $1 differs from stock only as reviewed ($(wc -l < "$2") lines)"
    rm -f "$2.vs-expected"
  else
    echo "check_config: FAIL, $1 differs from the reviewed list ($3):" >&2
    cat "$2.vs-expected" >&2
    fail=1
  fi
}

diff <(settings "$shipped/sdkconfig") <(settings "$built/sdkconfig") | grep -E '^[<>]' > "$actual/sdkconfig.diff" || true
compare sdkconfig "$actual/sdkconfig.diff" "$expected/sdkconfig.diff"

for h in "$shipped"/sdkconfig.h/*.h; do
  v=$(basename "$h" .h)
  if [ ! -f "$built/$v/include/sdkconfig.h" ]; then
    echo "check_config: FAIL, $v/include/sdkconfig.h was not built" >&2; fail=1; continue
  fi
  diff <(defines "$h") <(defines "$built/$v/include/sdkconfig.h") | grep -E '^[<>]' > "$actual/sdkconfig.h/$v.diff" || true
  compare "$v/include/sdkconfig.h" "$actual/sdkconfig.h/$v.diff" "$expected/sdkconfig.h/$v.diff"
done
exit $fail
