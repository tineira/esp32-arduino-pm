#!/usr/bin/env bash
# Compare the built configuration with the shipped one, against the reviewed lists.
#
#   check_config.sh <shipped dir> <built esp32s3 dir> <expected dir> <actual out dir>
#
# - sdkconfig: setting lines only ("CONFIG_X=..." and "# CONFIG_X is not set"), diffed
#   with GNU diff; the "<" / ">" lines must equal <expected dir>/sdkconfig.diff.
# - <variant>/include/sdkconfig.h: the built memory variants must be exactly stock's, and each
#   file is diffed in full (every line); must equal <expected dir>/sdkconfig.h/<variant>.diff.
# - flags/*: each file equals stock. flags/includes and flags/ld_libs may list the same tokens in
#   another order: pinning adds the managed components to main's manifest, which changes the
#   component order. The link puts ld_libs inside -Wl,--start-group/--end-group, so their
#   order does not change symbol resolution.
# The actual diffs are written to <actual out dir> so a failed run shows them.
set -euo pipefail
shipped=$1 built=$2 expected=$3 actual=$4
mkdir -p "$actual/sdkconfig.h"
export LC_ALL=C
fail=0

settings() { grep -E '^(CONFIG_[A-Za-z0-9_]+=|# CONFIG_[A-Za-z0-9_]+ is not set$)' "$1" || true; }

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

want=$(cd "$shipped/sdkconfig.h" && ls *.h | sed 's/\.h$//' | sort | tr '\n' ' ')
have=$(cd "$built" && ls -d */include/sdkconfig.h 2>/dev/null | cut -d/ -f1 | sort | tr '\n' ' ')
if [ "$want" = "$have" ]; then
  echo "check_config: OK, memory variants are stock's: $have"
else
  echo "check_config: FAIL, memory variants: stock '$want', built '$have'" >&2; fail=1
fi
for h in "$shipped"/sdkconfig.h/*.h; do
  v=$(basename "$h" .h)
  if [ ! -f "$built/$v/include/sdkconfig.h" ]; then
    echo "check_config: FAIL, $v/include/sdkconfig.h was not built" >&2; fail=1; continue
  fi
  diff "$h" "$built/$v/include/sdkconfig.h" | grep -E '^[<>]' > "$actual/sdkconfig.h/$v.diff" || true
  compare "$v/include/sdkconfig.h" "$actual/sdkconfig.h/$v.diff" "$expected/sdkconfig.h/$v.diff"
done
tokens() { tr -s ' \t' '\n\n' < "$1" | grep -v '^$' | sort; }
for f in "$shipped"/flags/*; do
  n=$(basename "$f")
  if cmp -s "$f" "$built/flags/$n"; then
    echo "check_config: OK, flags/$n equals stock"
  elif { [ "$n" = includes ] || [ "$n" = ld_libs ]; } && cmp -s <(tokens "$f") <(tokens "$built/flags/$n"); then
    echo "check_config: OK, flags/$n has stock's $(tokens "$f" | wc -l) tokens, in another order"
  else
    echo "check_config: FAIL, flags/$n differs from stock beyond token order" >&2
    diff <(tokens "$f") <(tokens "$built/flags/$n") >&2 || true
    fail=1
  fi
done
exit $fail
