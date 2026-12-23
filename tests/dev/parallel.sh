#!/bin/sh
# Dev helper: the same suites as tests/run.sh, each in its own process, one per CPU core.
# Usage: sh tests/dev/parallel.sh [suite ...]   (all of tests/run.luau's by default)
set -e
cd "$(dirname "$0")/../.."
G=tests/generated
mkdir -p $G/parallel
sh -c "$(grep '^for f in' -A3 tests/run.sh)"
[ $# -gt 0 ] || set -- $(sed -n 's/^[[:space:]]*require("\.\/\(test_[a-z_]*\)"),.*/\1/p' tests/run.luau)
for s in "$@"; do
	printf 'return { require("../../%s") }\n' "$s" > "$G/parallel/list_$s.luau"
	sed "s#\.\./generated/only_suites#./list_$s#" tests/dev/suites.luau > "$G/parallel/run_$s.luau"
done
printf '%s\n' "$@" | xargs -P "$(nproc)" -I{} sh -c "luau $G/parallel/run_{}.luau > $G/parallel/{}.log 2>&1 || echo 'FAIL crashed' >> $G/parallel/{}.log"
P=0; F=0
for s in "$@"; do
	L=$G/parallel/$s.log
	set -- $(sed -n 's/^\([0-9]*\) passed, \([0-9]*\) failed$/\1 \2/p' "$L")
	if [ $# -lt 2 ] || [ "$2" != 0 ]; then echo "-- $s"; grep -A2 'FAIL' "$L" || tail -5 "$L"; fi
	P=$((P + ${1:-0})); F=$((F + ${2:-1}))
done
echo "$P passed, $F failed"
[ "$F" = 0 ]
