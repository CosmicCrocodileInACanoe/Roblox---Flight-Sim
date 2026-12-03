--!strict
-- All aircraft types. Each one must pass the offline fleet tests (tests/test_fleet.luau).

local Registry = {}

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent.Aircraft[name])
	end
	return (require :: any)("./Aircraft/" .. name)
end

Registry.types = {
	meadowlark4 = req("Meadowlark4"),
	sprite = req("Sprite"),
	bumble = req("Bumble"),
	puffin = req("Puffin"),
	breezetwin = req("BreezeTwin"),
	ridgehopper = req("Ridgehopper"),
	silverline8 = req("Silverline8"),
	vectorx1 = req("VectorX1"),
	nightjart2 = req("NightjarT2"),
	swiftletj3 = req("SwiftletJ3"),
	kestrel72 = req("Kestrel72"),
	skylark90 = req("Skylark90"),
	meridian200 = req("Meridian200"),
	horizon350 = req("Horizon350"),
	hauler4 = req("Hauler4"),
	atlas400 = req("Atlas400"),
	arrowstar = req("Arrowstar"),
	celestia800 = req("Celestia800"),
	colossus6 = req("Colossus6"),
	rainmaker = req("Rainmaker"),
	hoverhawk = req("Hoverhawk"),
	herontr = req("HeronTR"),
	wren172 = req("Wren172"),
	starlancef4 = req("StarlanceF4"),
	gyrfalconf2 = req("GyrfalconF2"),
	stormcresti25 = req("StormcrestI25"),
	wraiths5 = req("WraithS5"),
	nightstreakr3 = req("NightstreakR3"),
	whitecrestxb = req("WhitecrestXB"),
	cometxr = req("CometXR"),
	crosswindx9 = req("CrosswindX9"),
	hushdartx = req("HushdartX"),
	sonicjet55 = req("Sonicjet55"),
	sunglider = req("Sunglider"),
	redline = req("Redline"),
	-- Stunts-mode placeholder; not in `order`, so the airliner fleet checks skip it.
}

-- Smallest to largest; the menu shows them in this order.
Registry.order = { "bumble", "sunglider", "meadowlark4", "wren172", "sprite", "ridgehopper", "redline", "puffin", "breezetwin", "silverline8", "swiftletj3", "vectorx1", "hoverhawk", "nightjart2", "starlancef4", "gyrfalconf2", "stormcresti25", "wraiths5", "kestrel72", "herontr", "rainmaker", "skylark90", "meridian200", "hauler4", "horizon350", "atlas400", "arrowstar", "nightstreakr3", "whitecrestxb", "cometxr", "crosswindx9", "hushdartx", "sonicjet55", "celestia800", "colossus6" }

Registry.planned = {}

-- The aircraft Stunts mode always uses: the fleet's own aerobatic plane when it is
-- registered, otherwise the placeholder racer.
Registry.stuntAircraftId = "sprite"

function Registry.get(id: string): any
	return Registry.types[id]
end

return Registry
