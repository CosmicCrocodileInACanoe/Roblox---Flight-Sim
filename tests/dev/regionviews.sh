#!/bin/sh
# Dev helper: build the world through the Roblox mock and render an aerial view of each
# world region. Usage: sh tests/dev/regionviews.sh OUTDIR [region ...]
set -e
cd "$(dirname "$0")/../.."
OUT=${1:-/tmp/region-views}; shift || true
mkdir -p "$OUT" tests/generated
for f in src/server/World/Geometry.luau src/server/World/TerrainBuilder.luau src/server/World/AirportBuilder.luau src/server/World/CityBuilder.luau src/server/World/RegionScenery.luau; do
	n=$(basename "$f" .luau)
	{ printf 'return [=====['; cat "$f"; printf ']=====]\n'; } > "tests/generated/${n}_src.luau"
done
cat > tests/generated/region_cams.luau <<'LUAU'
local Regions = require("../../src/shared/Regions")
local Airports = require("../../src/shared/Airports")
for _, r in Regions.list do
	if r.rect then
		local l = Airports.layout(r.airports[1])
		print(r.id, l.cx, l.cz, r.rect.minX - 6000, 9000, r.rect.maxZ + 6000)
	end
end
LUAU
luau tests/generated/region_cams.luau > tests/generated/region_cams.txt
REGIONS=${*:-desert alpine tropical metro arctic canyon port mediterranean emerald atoll taiga polar summit karst saltflat savanna outback jungle volcanic prairie}
for r in $REGIONS; do
	echo "return \"$r\"" > tests/generated/region_dump.luau
	luau tests/dev/worldbuild.luau | grep '^R ' > "$OUT/dump_$r.txt"
	set -- $(grep "^$r[[:space:]]" tests/generated/region_cams.txt)
	python3 tests/dev/regionview.py "$OUT/dump_$r.txt" "$OUT/view_$r.png" $2 $3 $4 $5 $6 &
done
wait
rm -f tests/generated/region_dump.luau
