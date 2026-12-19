#!/bin/sh
# Dev helper: run only some test suites. Usage: sh tests/dev/suites.sh test_world test_minimap
set -e
cd "$(dirname "$0")/../.."
mkdir -p tests/generated
for f in src/shared/AircraftBuilder.luau src/server/World/StuntCourseBuilder.luau src/server/CraterService.luau src/server/CrashService.luau src/client/ResponderModels.luau src/shared/RocketBuilder.luau src/client/EmergencyController.luau; do
	name=$(basename "$f" .luau)
	{ printf 'return [=====['; cat "$f"; printf ']=====]\n'; } > "tests/generated/${name}_src.luau"
done
{ printf 'return {'; for s in "$@"; do printf 'require("../%s"),' "$s"; done; printf '}\n'; } > tests/generated/only_suites.luau
luau tests/dev/suites.luau
