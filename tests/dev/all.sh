#!/bin/sh
# Dev helper: every per-aircraft suite (fleet, easy, builder, handling, throttle, autoland)
# for some aircraft only. Usage: sh tests/dev/all.sh id [id...]
set -e
cd "$(dirname "$0")/../.."
mkdir -p tests/generated
{ printf 'return [=====['; cat src/shared/AircraftBuilder.luau; printf ']=====]\n'; } > tests/generated/AircraftBuilder_src.luau
{ printf 'return {'; for id in "$@"; do printf '"%s",' "$id"; done; printf '}\n'; } > tests/generated/only.luau
luau tests/dev/all.luau
