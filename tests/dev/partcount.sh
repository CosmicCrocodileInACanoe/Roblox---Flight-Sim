#!/bin/sh
# Dev helper: print part counts per aircraft and component. PREVIEW_IDS="a b" limits it.
set -e
cd "$(dirname "$0")/../.."
mkdir -p tests/generated
{ printf 'return [=====['; cat src/shared/AircraftBuilder.luau; printf ']=====]\n'; } > tests/generated/AircraftBuilder_src.luau
rm -f tests/generated/only_preview.luau
if [ -n "$PREVIEW_IDS" ]; then
	{ printf 'return {'; for id in $PREVIEW_IDS; do printf '"%s",' "$id"; done; printf '}\n'; } > tests/generated/only_preview.luau
fi
luau tests/dev/partcount.luau
