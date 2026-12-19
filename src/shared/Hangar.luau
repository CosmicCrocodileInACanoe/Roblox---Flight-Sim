--!strict
-- The hangar: build your own aeroplane from parts and paint every part.
--
-- A design is a small table of choices (which nose, how long a body, which wing, where
-- the wing sits, which tail, which engines and how many, which landing gear, and a
-- colour for each part). Hangar.toConfig turns a design into a complete aircraft config
-- (the same shape as the hand-made ones in Shared/Aircraft), so the parametric builder
-- draws it and the FlightModel flies it with no special cases. The physics come from the
-- parts: mass and its centre add up from every part, the wing's size and shape set the
-- lift, the tail is sized from the wing and its arm, and the engines set the thrust.
-- Put the wing in the wrong place and the plane really is nose- or tail-heavy.
--
-- Pure Luau (no Roblox API), so the server, the client and the offline tests all build
-- exactly the same config from the same design. Body axes as everywhere: x = right wing,
-- y = up, z = toward the tail (nose -z), metres, origin at the centre of mass.

local Kit: any, Engine: any
if script then
	Kit = (require :: any)((script :: any).Parent.Aircraft.Kit)
	Engine = (require :: any)((script :: any).Parent.Engine)
else
	Kit = (require :: any)("./Aircraft/Kit")
	Engine = (require :: any)("./Engine")
end

local rad, deg, sqrt, tan, clamp, floor, max, min = math.rad, math.deg, math.sqrt, math.tan, math.clamp, math.floor, math.max, math.min

local Hangar = {}

Hangar.VERSION = 1
Hangar.ID_PREFIX = "custom_"
local RHO0 = 1.225
local G = 9.81
local KT = 1.943844 -- knots per m/s

-- Parts catalogue ------------------------------------------------------------------
-- Each list is in the order the hangar shows it.

Hangar.NOSES = {
	{ id = "cabin", label = "Glass cabin", desc = "Light-plane cabin with big windows and a yoke." },
	{ id = "airliner", label = "Flight deck", desc = "Airliner nose with a wraparound windscreen." },
	{ id = "canopy", label = "Bubble canopy", desc = "Short nose, clear canopy: you sit on top with a great view." },
	{ id = "fighter", label = "Jet nose", desc = "Long pointed jet nose with a radome, pitot and canopy." },
	{ id = "tandem", label = "Two-seat canopy", desc = "Long bubble canopy with two pilots, one behind the other." },
}

Hangar.BODIES = {
	{ id = "tiny", label = "Tiny", radius = 0.48, desc = "Racers and gliders: as small as a body gets." },
	{ id = "slim", label = "Slim", radius = 0.6, desc = "Light planes, racers and jets." },
	{ id = "medium", label = "Medium", radius = 1.0, desc = "Business jets and commuters." },
	{ id = "large", label = "Large", radius = 1.4, desc = "Regional jets and big turboprops." },
	{ id = "wide", label = "Wide", radius = 1.9, desc = "Airliners: six seats across." },
	{ id = "jumbo", label = "Jumbo", radius = 2.9, desc = "Giant twin-aisle body." },
	{ id = "giant", label = "Super jumbo", radius = 3.6, desc = "The biggest body of all: a double-deck giant, ten seats across." },
}
Hangar.MIN_SECTIONS, Hangar.MAX_SECTIONS = 1, 12

-- Wing shapes. aspect = span^2 / area; taper = tip / root chord; sweep of the leading edge.
Hangar.WINGS = {
	{ id = "straight", label = "Straight", desc = "Gentle and slow. Lands short.", aspect = 7.5, taper = 0.75, sweepDeg = 1, tc = 0.14, clAlpha = 4.9, cl0 = 0.3, stallDeg = 15.5, stallWidthDeg = 4, cd0 = 0.011, oswald = 0.8, maxMach = 0.6 },
	{ id = "tapered", label = "Tapered", desc = "A bit faster and smoother. Good all-rounder.", aspect = 8.5, taper = 0.45, sweepDeg = 6, tc = 0.13, clAlpha = 5.0, cl0 = 0.28, stallDeg = 15, stallWidthDeg = 4, cd0 = 0.010, oswald = 0.82, maxMach = 0.7 },
	{ id = "swept", label = "Swept", family = "swept", desc = "Airliner wing: fast cruise, needs a long runway.", aspect = 8.5, taper = 0.3, sweepDeg = 28, tc = 0.12, clAlpha = 4.6, cl0 = 0.2, stallDeg = 14, stallWidthDeg = 4, cd0 = 0.009, oswald = 0.8, maxMach = 0.86 },
	{ id = "delta", label = "Delta", family = "delta", desc = "Supersonic triangle. Very fast, lands very fast.", aspect = 2.4, taper = 0.12, sweepDeg = 52, tc = 0.05, clAlpha = 3.0, cl0 = 0.05, stallDeg = 22, stallWidthDeg = 8, cd0 = 0.008, oswald = 0.7, maxMach = 2.2 },
	{ id = "forward", label = "Forward swept", desc = "Tips swept forward: nimble, gentle stall, looks wild.", aspect = 7, taper = 0.45, sweepDeg = -12, tc = 0.11, clAlpha = 4.8, cl0 = 0.22, stallDeg = 16.5, stallWidthDeg = 5, cd0 = 0.010, oswald = 0.8, maxMach = 0.92 },
	{ id = "biplane", label = "Biplane", desc = "Two wings stacked: huge lift, slow and draggy. Lots of fun.", aspect = 5.2, taper = 1, sweepDeg = 3, tc = 0.13, clAlpha = 4.3, cl0 = 0.32, stallDeg = 15, stallWidthDeg = 4, cd0 = 0.024, oswald = 0.72, maxMach = 0.45 },
	{ id = "glider", label = "Glider", desc = "Long and thin: floats for ages, slow to roll.", aspect = 16, taper = 0.5, sweepDeg = 0, tc = 0.14, clAlpha = 5.5, cl0 = 0.4, stallDeg = 14, stallWidthDeg = 4, cd0 = 0.009, oswald = 0.88, maxMach = 0.5 },
	{ id = "elliptical", label = "Elliptical", desc = "The rounded wing of a classic fighter: the smoothest lift there is, and a gentle stall.", aspect = 6.5, taper = 0.55, sweepDeg = 2, tc = 0.13, clAlpha = 5.1, cl0 = 0.28, stallDeg = 15.5, stallWidthDeg = 5, cd0 = 0.0095, oswald = 0.95, maxMach = 0.75 },
	{ id = "supercritical", label = "Supercritical", family = "swept", desc = "Modern airliner wing: long, thin and swept. Cruises fast and far on little fuel.", aspect = 10, taper = 0.25, sweepDeg = 25, tc = 0.11, clAlpha = 4.9, cl0 = 0.24, stallDeg = 14, stallWidthDeg = 4, cd0 = 0.0085, oswald = 0.84, maxMach = 0.89 },
	{ id = "ogee", label = "Ogee delta", family = "delta", desc = "A curvy supersonic delta: the fastest wing in the hangar. Lands very fast.", aspect = 2.2, taper = 0.08, sweepDeg = 58, tc = 0.04, clAlpha = 2.7, cl0 = 0.04, stallDeg = 24, stallWidthDeg = 9, cd0 = 0.0075, oswald = 0.68, maxMach = 2.4 },
}
-- Wingspan steps, in fuselage radii (so a size fits whatever body you picked).
Hangar.WING_SPAN_R = { 7, 9, 11, 13, 15, 17, 19.5, 22, 25, 29 }
Hangar.MOUNTS = {
	{ id = "low", label = "Low" },
	{ id = "mid", label = "Middle" },
	{ id = "high", label = "High" },
}

Hangar.TAILS = {
	{ id = "conventional", label = "Classic", desc = "Tailplane on the body, one fin." },
	{ id = "ttail", label = "T-tail", desc = "Tailplane on top of the fin." },
	{ id = "cross", label = "Cross tail", desc = "Tailplane halfway up the fin." },
	{ id = "twin", label = "Twin fins", desc = "Two fins, leaning out, like a fighter." },
	{ id = "htail", label = "H-tail", desc = "A fin on each end of the tailplane." },
	{ id = "triple", label = "Triple fins", desc = "Three fins: one on the body and one on each end of the tailplane." },
}
Hangar.TAIL_SIZES = { 0.7, 0.85, 1, 1.2, 1.45 }

-- Engines, three sizes each. thrust (N) per engine at sea level, mass (kg) per engine,
-- fuel (kg/s per engine at full throttle). What kind of engine it is:
--   propeller: drives a propeller (one of them goes on the nose)
--   pod: a jet in a pod on the wings or the tail
--   tail: buried in the tail cone, with the nozzle at the very back
Hangar.ENGINES = {
	{
		id = "prop", label = "Propeller", desc = "Piston engine and propeller. Simple and thrifty.",
		counts = { 1, 2, 4, 6 }, sound = "piston", lapseSpeed = 270, propeller = true,
		sizes = {
			{ thrust = 2400, mass = 110, propRadius = 0.85, blades = 2, fuel = 0.011 },
			{ thrust = 4500, mass = 190, propRadius = 1.0, blades = 3, fuel = 0.02 },
			{ thrust = 8000, mass = 330, propRadius = 1.2, blades = 3, fuel = 0.034 },
		},
	},
	{
		id = "radial", label = "Radial piston", desc = "A big round engine with its cylinders in a ring: lots of pull, heavy, and a deep, lumpy rumble.",
		counts = { 1, 2, 4 }, sound = "radial", lapseSpeed = 290, propeller = true, radial = true,
		sizes = {
			{ thrust = 6000, mass = 330, propRadius = 1.15, blades = 3, fuel = 0.03 },
			{ thrust = 11000, mass = 600, propRadius = 1.5, blades = 3, fuel = 0.055 },
			{ thrust = 17000, mass = 1000, propRadius = 1.9, blades = 4, fuel = 0.09 },
		},
	},
	{
		id = "turboprop", label = "Turboprop", desc = "Turbine-driven propeller: strong pull, short runways.",
		counts = { 1, 2, 4, 6 }, sound = "turboprop", lapseSpeed = 330, propeller = true,
		sizes = {
			{ thrust = 10000, mass = 230, propRadius = 1.2, blades = 4, fuel = 0.06, length = 1.8, radius = 0.3 },
			{ thrust = 22000, mass = 480, propRadius = 1.7, blades = 5, fuel = 0.12, length = 2.4, radius = 0.42 },
			{ thrust = 42000, mass = 950, propRadius = 2.3, blades = 6, fuel = 0.24, length = 3.2, radius = 0.55 },
		},
	},
	{
		id = "propfan", label = "Propfan", desc = "An open rotor: a jet core turning many curved blades. Nearly jet speed on much less fuel, with a buzz-saw sound.",
		counts = { 2, 4 }, sound = "propfan", lapseSpeed = 450, propeller = true,
		sizes = {
			{ thrust = 18000, mass = 700, propRadius = 1.3, blades = 8, fuel = 0.12, length = 2.6, radius = 0.45, reverse = 0.3, spool = 1.6, start = 10 },
			{ thrust = 45000, mass = 1500, propRadius = 1.9, blades = 8, fuel = 0.28, length = 3.4, radius = 0.62, reverse = 0.3, spool = 1.9, start = 12 },
			{ thrust = 95000, mass = 3000, propRadius = 2.6, blades = 10, fuel = 0.58, length = 4.4, radius = 0.8, reverse = 0.3, spool = 2.2, start = 14 },
		},
	},
	{
		id = "turbofan", label = "Jet (turbofan)", desc = "Airliner and business-jet engine. Fast and quiet-ish.",
		counts = { 2, 4, 6 }, mounts = { "wing", "rear" }, sound = "turbofan", lapseSpeed = 600, pod = true,
		sizes = {
			{ thrust = 22000, mass = 480, fuel = 0.22, length = 2.3, radius = 0.5, reverse = 0.35, spool = 1.5, start = 8 },
			{ thrust = 75000, mass = 2300, fuel = 0.65, length = 3.6, radius = 0.95, reverse = 0.42, spool = 2.0, start = 12 },
			{ thrust = 190000, mass = 5600, fuel = 1.55, length = 5.4, radius = 1.5, reverse = 0.45, spool = 2.6, start = 15 },
		},
	},
	{
		id = "turbojet", label = "Jet (turbojet)", desc = "Early jet engine in a slim pod: loud, thirsty and very fast.",
		counts = { 2, 4, 6 }, mounts = { "wing", "rear" }, sound = "fighter", lapseSpeed = 750, pod = true,
		sizes = {
			{ thrust = 16000, mass = 420, fuel = 0.3, length = 3.0, radius = 0.36, reverse = 0, spool = 2.4, start = 10 },
			{ thrust = 40000, mass = 1150, fuel = 0.8, length = 4.2, radius = 0.56, reverse = 0, spool = 2.8, start = 12 },
			{ thrust = 85000, mass = 2400, fuel = 1.7, length = 5.6, radius = 0.8, reverse = 0, spool = 3.2, start = 14 },
		},
	},
	{
		id = "pulsejet", label = "Pulsejet", desc = "The simplest jet: a tube that bangs about 50 times a second. Light and cheap, but thirsty and very LOUD.",
		counts = { 2, 4 }, mounts = { "wing", "rear" }, sound = "pulsejet", lapseSpeed = 330, pod = true,
		sizes = {
			{ thrust = 3500, mass = 90, fuel = 0.09, length = 2.6, radius = 0.22, reverse = 0, spool = 0.4, start = 2 },
			{ thrust = 9000, mass = 170, fuel = 0.22, length = 3.6, radius = 0.32, reverse = 0, spool = 0.4, start = 2 },
			{ thrust = 20000, mass = 330, fuel = 0.5, length = 4.8, radius = 0.45, reverse = 0, spool = 0.5, start = 3 },
		},
	},
	{
		id = "jet", label = "Afterburner jet", desc = "Fighter engine in the tail. Full throttle lights the afterburner.",
		counts = { 1, 2 }, sound = "fighter", lapseSpeed = 900, tail = true,
		sizes = {
			{ thrust = 26000, mass = 700, fuel = 0.38, nozzle = 0.36 },
			{ thrust = 52000, mass = 1350, fuel = 0.75, nozzle = 0.48 },
			{ thrust = 92000, mass = 2300, fuel = 1.25, nozzle = 0.6 },
		},
	},
	{
		id = "ramjet", label = "Ramjet", desc = "A turbo-ramjet in the tail: weak at take-off, but the faster you go the harder it pushes, past Mach 3. Give it a delta wing.",
		counts = { 1, 2 }, sound = "ramjet", lapseSpeed = 900, tail = true,
		ramjet = { staticFrac = 0.45, fullMach = 1.8, peakMach = 3.2, gain = 1.8 },
		sizes = {
			{ thrust = 30000, mass = 800, fuel = 0.36, nozzle = 0.4 },
			{ thrust = 60000, mass = 1500, fuel = 0.7, nozzle = 0.52 },
			{ thrust = 110000, mass = 2600, fuel = 1.25, nozzle = 0.64 },
		},
	},
	{
		id = "electric", label = "Electric", desc = "Battery and electric motor: silent, starts instantly, never burns fuel.",
		counts = { 1, 2, 4, 6 }, sound = "electric", lapseSpeed = 250, propeller = true,
		sizes = {
			{ thrust = 2200, mass = 160, propRadius = 0.85, blades = 3, fuel = 0 },
			{ thrust = 4200, mass = 280, propRadius = 1.0, blades = 3, fuel = 0 },
			{ thrust = 7600, mass = 480, propRadius = 1.2, blades = 5, fuel = 0 },
		},
	},
	{
		id = "rocket", label = "Rocket", desc = "Enormous push at any height. Burns fuel in seconds!",
		counts = { 1 }, sound = "supersonic", lapseSpeed = 600, tail = true,
		sizes = {
			{ thrust = 35000, mass = 260, fuel = 6, nozzle = 0.36, chambers = 1 },
			{ thrust = 85000, mass = 620, fuel = 14, nozzle = 0.36, chambers = 3 },
			{ thrust = 200000, mass = 1300, fuel = 30, nozzle = 0.42, chambers = 4 },
		},
	},
}

Hangar.GEARS = {
	{ id = "fixed", label = "Fixed wheels", desc = "Always down, a little draggy. Can't forget them!" },
	{ id = "retract", label = "Retractable", desc = "Folds away with G for a faster, cleaner plane." },
	{ id = "floats", label = "Floats", desc = "Seaplane floats with wheels inside: land on the sea or a runway." },
}

-- Building materials. Each group of parts (body, wings, tail, engines) is built from one.
--   mass: weight of the structure (x aluminium); the payload, fuel and engine cores stay
--   strength: how hard a hit, a hard landing or a high-g pull it takes before it hurts
--   dent: how deep it dents and bends (x aluminium); low = stiff
--   brittle: 0 bends and tears like metal .. 1 cracks and shatters into many pieces
--   look: the Roblox material and shine of its panels, and its own colour when unpainted
Hangar.MATERIALS = {
	{ id = "aluminium", label = "Aluminium", desc = "The standard: light and strong. Dents and bends in a crash.",
		mass = 1, strength = 1, dent = 1, brittle = 0, look = { material = "SmoothPlastic", reflectance = 0.04 } },
	{ id = "steel", label = "Steel", desc = "Very strong but very heavy. Takes big hits; it dents deep instead of tearing off.",
		mass = 1.9, strength = 1.6, dent = 1.35, brittle = 0, look = { material = "Metal", reflectance = 0.1, colour = { 150, 154, 160 } } },
	{ id = "titanium", label = "Titanium", desc = "Strong and fairly light: shrugs off hits and hardly dents. Dark grey metal.",
		mass = 1.2, strength = 1.45, dent = 0.7, brittle = 0, look = { material = "Metal", reflectance = 0.18, colour = { 112, 116, 128 } } },
	{ id = "carbon", label = "Carbon fibre", desc = "Super light and stiff: hardly dents. A really big hit shatters it into pieces.",
		mass = 0.6, strength = 1.15, dent = 0.35, brittle = 1, look = { material = "Fabric", reflectance = 0.08, colour = { 38, 40, 44 } } },
	{ id = "fibreglass", label = "Fibreglass", desc = "A light, cheap composite. Weaker: cracks and splinters in a crash.",
		mass = 0.8, strength = 0.85, dent = 0.5, brittle = 0.7, look = { material = "Plastic", reflectance = 0.06, colour = { 236, 234, 222 } } },
	{ id = "wood", label = "Wood and fabric", desc = "Old-school and very light, but weak: it breaks up easily.",
		mass = 0.5, strength = 0.55, dent = 0.6, brittle = 0.9, look = { material = "Wood", reflectance = 0, colour = { 168, 120, 72 } } },
}
Hangar.MATERIAL_GROUPS = {
	{ id = "body", label = "Body" },
	{ id = "wing", label = "Wings" },
	{ id = "tail", label = "Tail" },
	{ id = "engine", label = "Engines" },
}

-- Which material group a part (component or paint slot) belongs to, or nil (gear, trim).
local function groupOf(slot: string?): string?
	if slot == nil or slot:find("Gear") then
		return nil
	end
	if slot == "ForwardFuselage" or slot == "Fuselage" or slot == "AftFuselage" or slot == "Floats" or slot == "LeftFloat" or slot == "RightFloat" then
		return "body"
	elseif slot == "LeftWing" or slot == "RightWing" then
		return "wing"
	elseif slot == "VerticalStab" or slot == "HorizontalStab" then
		return "tail"
	elseif slot:find("Engine") then
		return "engine"
	end
	return nil
end
Hangar.groupOf = groupOf

-- Add-ons: any number of them, each changes the physics and adds parts to the model.
Hangar.EXTRAS = {
	{ id = "winglets", label = "Winglets", desc = "Wing tips that turn up: less drag, so it glides further and burns less fuel." },
	{ id = "tiptanks", label = "Wingtip tanks", desc = "Fuel tanks on the wing tips: much more range, but heavier and slower to roll." },
	{ id = "bellytank", label = "Belly tank", desc = "A big fuel tank under the body: more range, a little more drag." },
	{ id = "longrange", label = "Cabin fuel tanks", desc = "Extra tanks inside the cabin: half as much fuel again, but fewer seats." },
	{ id = "canards", label = "Canards", desc = "Little wings on the nose. They lift the front, so the main wing moves back, and stall before the main wing." },
	{ id = "strakes", label = "Wing strakes", desc = "Sharp extensions in front of the wing roots: the wing stalls later and lifts more at high angles." },
	{ id = "airbrakes", label = "Air brakes", desc = "Big panels on top of the wings that pop up with the speed-brake key (X): slow down fast." },
}

-- Colours offered by the paint shop (RGB). Any RGB is accepted from a saved design.
Hangar.PALETTE = {
	{ 250, 250, 250 }, { 200, 204, 210 }, { 120, 124, 132 }, { 40, 42, 48 },
	{ 220, 30, 40 }, { 245, 110, 30 }, { 250, 200, 40 }, { 120, 200, 60 },
	{ 30, 140, 70 }, { 40, 190, 200 }, { 40, 120, 220 }, { 25, 50, 130 },
	{ 120, 60, 200 }, { 230, 80, 170 }, { 150, 95, 55 }, { 240, 220, 170 },
	{ 255, 140, 140 }, { 160, 220, 255 }, { 200, 255, 160 }, { 255, 230, 120 },
}

local function byId(list: { any }, id: any): any
	for _, e in list do
		if e.id == id then
			return e
		end
	end
	return nil
end
Hangar.byId = byId

-- Paint ---------------------------------------------------------------------------
-- Every part (one aircraft component) has its own colour, keyed by component name, plus
-- two trim colours: the cheatline stripe and the tail logo.
Hangar.TRIM_SLOTS = { "Stripe", "Logo" }
local PART_LABELS = {
	ForwardFuselage = "Nose section", Fuselage = "Middle body", AftFuselage = "Tail cone",
	LeftWing = "Left wing", RightWing = "Right wing",
	VerticalStab = "Fin", HorizontalStab = "Tailplane",
	Engine = "Engine", LeftEngine = "Left engine", RightEngine = "Right engine",
	LeftOuterEngine = "Left outer engine", LeftInnerEngine = "Left inner engine",
	RightInnerEngine = "Right inner engine", RightOuterEngine = "Right outer engine",
	LeftMidEngine = "Left middle engine", RightMidEngine = "Right middle engine",
	Floats = "Floats", Stripe = "Stripe", Logo = "Tail logo",
}
function Hangar.partLabel(slot: string): string
	return PART_LABELS[slot] or slot
end

local function engineNames(n: number): { string }
	if n == 1 then
		return { "Engine" }
	elseif n == 2 then
		return { "LeftEngine", "RightEngine" }
	elseif n == 6 then
		return { "LeftOuterEngine", "LeftMidEngine", "LeftInnerEngine", "RightInnerEngine", "RightMidEngine", "RightOuterEngine" }
	end
	return { "LeftOuterEngine", "LeftInnerEngine", "RightInnerEngine", "RightOuterEngine" }
end

-- The paintable parts of a design, in the order the paint shop lists them.
function Hangar.paintSlots(design: any): { string }
	local out = { "ForwardFuselage", "Fuselage", "AftFuselage", "LeftWing", "RightWing", "VerticalStab", "HorizontalStab" }
	for _, n in engineNames(design.engineCount) do
		table.insert(out, n)
	end
	if design.gear == "floats" then
		table.insert(out, "Floats")
	end
	table.insert(out, "Stripe")
	table.insert(out, "Logo")
	return out
end

-- Which paint slot a built part belongs to (its component), or nil for parts that
-- can't be painted (landing gear).
function Hangar.slotForComponent(comp: string?): string?
	if comp == nil or comp:find("Gear") then
		return nil
	end
	if comp == "LeftFloat" or comp == "RightFloat" then
		return "Floats"
	end
	return comp
end

local DEFAULT_PAINT = {
	ForwardFuselage = { 250, 250, 250 }, Fuselage = { 250, 250, 250 }, AftFuselage = { 250, 250, 250 },
	LeftWing = { 250, 250, 250 }, RightWing = { 250, 250, 250 },
	VerticalStab = { 40, 120, 220 }, HorizontalStab = { 250, 250, 250 },
	Engine = { 200, 204, 210 }, Floats = { 240, 240, 236 }, Stripe = { 40, 120, 220 }, Logo = { 250, 200, 40 },
}

-- The material a part is built from (its definition), aluminium for gear and trim.
local function materialOf(design: any, slot: string?): any
	local g = groupOf(slot)
	local id = g and design.materials and design.materials[g]
	return byId(Hangar.MATERIALS, id) or Hangar.MATERIALS[1]
end
Hangar.materialOf = materialOf

-- A part's colour: its paint, else (unpainted) its material's own colour, else the
-- default white livery.
local function colourOf(design: any, slot: string): { number }
	local p = design.paint and design.paint[slot]
	if p then
		return p
	end
	if slot:find("Engine") then
		local e = design.paint and design.paint.Engine
		if e then
			return e
		end
	end
	local own = materialOf(design, slot).look.colour
	if own then
		return own
	end
	if slot:find("Engine") then
		return DEFAULT_PAINT.Engine
	end
	return DEFAULT_PAINT[slot] or { 250, 250, 250 }
end
Hangar.colourOf = colourOf

-- Is this extra fitted?
local function has(design: any, extra: string): boolean
	return type(design.extras) == "table" and table.find(design.extras, extra) ~= nil
end
Hangar.has = has

-- Designs ------------------------------------------------------------------------

function Hangar.default(): any
	return {
		v = Hangar.VERSION,
		name = "My Plane",
		nose = "cabin",
		body = "slim",
		sections = 2,
		wing = "straight",
		wingSize = 6,
		wingPos = 0.5,
		wingMount = "high",
		tail = "conventional",
		tailSize = 3,
		engine = "prop",
		engineSize = 2,
		engineCount = 1,
		engineMount = "wing",
		gear = "fixed",
		materials = { body = "aluminium", wing = "aluminium", tail = "aluminium", engine = "aluminium" },
		extras = {},
		paint = {},
	}
end

-- Ready-made starting points for the hangar's "Start from" buttons.
Hangar.PRESETS = {
	{
		label = "Trainer",
		design = { name = "Trainer", nose = "cabin", body = "slim", sections = 2, wing = "straight", wingSize = 6, wingPos = 0.5, wingMount = "high", tail = "conventional", tailSize = 3, engine = "prop", engineSize = 2, engineCount = 1, gear = "fixed",
			paint = { VerticalStab = { 220, 30, 40 }, Stripe = { 220, 30, 40 }, Engine = { 220, 30, 40 } } },
	},
	{
		label = "Stunt plane",
		design = { name = "Stunt", nose = "canopy", body = "slim", sections = 1, wing = "tapered", wingSize = 4, wingPos = 0.5, wingMount = "low", tail = "conventional", tailSize = 3, engine = "prop", engineSize = 3, engineCount = 1, gear = "fixed",
			paint = { ForwardFuselage = { 250, 200, 40 }, Fuselage = { 40, 120, 220 }, AftFuselage = { 40, 120, 220 }, LeftWing = { 250, 200, 40 }, RightWing = { 250, 200, 40 }, VerticalStab = { 40, 120, 220 }, HorizontalStab = { 250, 200, 40 }, Engine = { 250, 200, 40 }, Stripe = { 250, 250, 250 } } },
	},
	{
		label = "Twin prop",
		design = { name = "Twin", nose = "cabin", body = "medium", sections = 3, wing = "tapered", wingSize = 6, wingPos = 0.5, wingMount = "high", tail = "ttail", tailSize = 3, engine = "turboprop", engineSize = 1, engineCount = 2, gear = "retract",
			paint = { VerticalStab = { 30, 140, 70 }, Stripe = { 30, 140, 70 } } },
	},
	{
		label = "Jet fighter",
		design = { name = "Fighter", nose = "fighter", body = "slim", sections = 6, wing = "delta", wingSize = 3, wingPos = 0.62, wingMount = "mid", tail = "twin", tailSize = 3, engine = "jet", engineSize = 2, engineCount = 1, gear = "retract",
			paint = { ForwardFuselage = { 120, 124, 132 }, Fuselage = { 120, 124, 132 }, AftFuselage = { 120, 124, 132 }, LeftWing = { 120, 124, 132 }, RightWing = { 120, 124, 132 }, VerticalStab = { 120, 124, 132 }, HorizontalStab = { 120, 124, 132 }, Engine = { 40, 42, 48 }, Stripe = { 40, 42, 48 }, Logo = { 220, 30, 40 } } },
	},
	{
		label = "Business jet",
		design = { name = "Bizjet", nose = "airliner", body = "medium", sections = 3, wing = "swept", wingSize = 6, wingPos = 0.48, wingMount = "low", tail = "ttail", tailSize = 3, engine = "turbofan", engineSize = 1, engineCount = 2, engineMount = "rear", gear = "retract",
			paint = { VerticalStab = { 25, 50, 130 }, Stripe = { 25, 50, 130 }, Logo = { 250, 200, 40 } } },
	},
	{
		label = "Airliner",
		design = { name = "Airliner", nose = "airliner", body = "wide", sections = 6, wing = "swept", wingSize = 6, wingPos = 0.48, wingMount = "low", tail = "conventional", tailSize = 3, engine = "turbofan", engineSize = 2, engineCount = 2, engineMount = "wing", gear = "retract",
			paint = { VerticalStab = { 40, 120, 220 }, Stripe = { 40, 120, 220 }, Engine = { 200, 204, 210 } } },
	},
	{
		label = "Rocket plane",
		design = { name = "Rocket", nose = "fighter", body = "slim", sections = 7, wing = "delta", wingSize = 3, wingPos = 0.6, wingMount = "low", tail = "conventional", tailSize = 4, engine = "rocket", engineSize = 1, engineCount = 1, gear = "retract",
			paint = { ForwardFuselage = { 40, 42, 48 }, Fuselage = { 250, 250, 250 }, AftFuselage = { 250, 250, 250 }, VerticalStab = { 40, 42, 48 }, Engine = { 40, 42, 48 }, Stripe = { 245, 110, 30 }, Logo = { 245, 110, 30 } } },
	},
	{
		label = "Seaplane",
		design = { name = "Seaplane", nose = "cabin", body = "slim", sections = 2, wing = "straight", wingSize = 7, wingPos = 0.5, wingMount = "high", tail = "conventional", tailSize = 3, engine = "prop", engineSize = 3, engineCount = 1, gear = "floats",
			paint = { ForwardFuselage = { 250, 200, 40 }, Fuselage = { 250, 200, 40 }, AftFuselage = { 250, 200, 40 }, LeftWing = { 250, 200, 40 }, RightWing = { 250, 200, 40 }, VerticalStab = { 25, 50, 130 }, HorizontalStab = { 250, 200, 40 }, Engine = { 40, 42, 48 }, Floats = { 250, 250, 250 }, Stripe = { 25, 50, 130 } } },
	},
	{
		label = "Biplane",
		design = { name = "Biplane", nose = "tandem", body = "slim", sections = 1, wing = "biplane", wingSize = 5, wingPos = 0.5, wingMount = "low", tail = "conventional", tailSize = 3, engine = "prop", engineSize = 2, engineCount = 1, gear = "fixed",
			paint = { ForwardFuselage = { 220, 30, 40 }, Fuselage = { 220, 30, 40 }, AftFuselage = { 220, 30, 40 }, LeftWing = { 240, 220, 170 }, RightWing = { 240, 220, 170 }, VerticalStab = { 220, 30, 40 }, HorizontalStab = { 240, 220, 170 }, Engine = { 150, 95, 55 }, Stripe = { 240, 220, 170 } } },
	},
	{
		label = "Electric",
		design = { name = "Volt", nose = "canopy", body = "tiny", sections = 3, wing = "forward", wingSize = 7, wingPos = 0.5, wingMount = "mid", tail = "htail", tailSize = 3, engine = "electric", engineSize = 2, engineCount = 2, gear = "retract",
			paint = { VerticalStab = { 40, 190, 200 }, HorizontalStab = { 40, 190, 200 }, Engine = { 40, 190, 200 }, Stripe = { 40, 190, 200 }, Logo = { 120, 200, 60 } } },
	},
	{
		label = "Jet age",
		design = { name = "Comet", nose = "airliner", body = "large", sections = 5, wing = "swept", wingSize = 6, wingPos = 0.48, wingMount = "low", tail = "cross", tailSize = 3, engine = "turbojet", engineSize = 2, engineCount = 4, engineMount = "wing", gear = "retract",
			paint = { VerticalStab = { 220, 30, 40 }, Stripe = { 220, 30, 40 }, Engine = { 200, 204, 210 } } },
	},
	{
		label = "Six-engine giant",
		design = { name = "Goliath", nose = "airliner", body = "wide", sections = 7, wing = "swept", wingSize = 9, wingPos = 0.48, wingMount = "low", tail = "conventional", tailSize = 3, engine = "turbofan", engineSize = 2, engineCount = 6, engineMount = "wing", gear = "retract",
			paint = { VerticalStab = { 120, 60, 200 }, Stripe = { 120, 60, 200 }, Logo = { 250, 200, 40 } } },
	},
	{
		label = "Warbird",
		design = { name = "Warbird", nose = "canopy", body = "slim", sections = 3, wing = "elliptical", wingSize = 5, wingPos = 0.5, wingMount = "low", tail = "conventional", tailSize = 3, engine = "radial", engineSize = 2, engineCount = 1, gear = "retract",
			paint = { ForwardFuselage = { 30, 140, 70 }, Fuselage = { 30, 140, 70 }, AftFuselage = { 30, 140, 70 }, LeftWing = { 30, 140, 70 }, RightWing = { 30, 140, 70 }, VerticalStab = { 30, 140, 70 }, HorizontalStab = { 30, 140, 70 }, Engine = { 250, 200, 40 }, Stripe = { 250, 250, 250 }, Logo = { 220, 30, 40 } } },
	},
	{
		label = "Open-rotor liner",
		design = { name = "Rotorliner", nose = "airliner", body = "large", sections = 5, wing = "supercritical", wingSize = 6, wingPos = 0.48, wingMount = "low", tail = "ttail", tailSize = 3, engine = "propfan", engineSize = 2, engineCount = 2, gear = "retract",
			materials = { wing = "carbon" }, extras = { "winglets" },
			paint = { VerticalStab = { 40, 190, 200 }, Stripe = { 40, 190, 200 }, Engine = { 250, 250, 250 } } },
	},
	{
		label = "Ramjet dart",
		design = { name = "Dart", nose = "fighter", body = "slim", sections = 7, wing = "ogee", wingSize = 3, wingPos = 0.62, wingMount = "mid", tail = "conventional", tailSize = 3, engine = "ramjet", engineSize = 2, engineCount = 1, gear = "retract",
			materials = { body = "titanium", wing = "titanium", tail = "titanium", engine = "titanium" }, paint = { Stripe = { 245, 110, 30 }, Logo = { 245, 110, 30 } } },
	},
	{
		label = "Canard racer",
		design = { name = "Canard", nose = "canopy", body = "slim", sections = 1, wing = "tapered", wingSize = 4, wingPos = 0.5, wingMount = "low", tail = "conventional", tailSize = 3, engine = "prop", engineSize = 3, engineCount = 1, gear = "fixed",
			materials = { body = "carbon", wing = "carbon", tail = "carbon" }, extras = { "canards", "strakes" }, paint = { Stripe = { 220, 30, 40 }, Logo = { 220, 30, 40 }, Engine = { 220, 30, 40 } } },
	},
	{
		label = "Long-range twin",
		design = { name = "Longhaul", nose = "cabin", body = "medium", sections = 3, wing = "tapered", wingSize = 7, wingPos = 0.5, wingMount = "low", tail = "triple", tailSize = 3, engine = "turboprop", engineSize = 1, engineCount = 2, gear = "retract",
			extras = { "tiptanks", "bellytank", "longrange" }, paint = { VerticalStab = { 245, 110, 30 }, Stripe = { 245, 110, 30 } } },
	},
	{
		label = "Pulse racer",
		design = { name = "Buzzer", nose = "canopy", body = "slim", sections = 2, wing = "straight", wingSize = 5, wingPos = 0.5, wingMount = "low", tail = "conventional", tailSize = 3, engine = "pulsejet", engineSize = 1, engineCount = 2, engineMount = "rear", gear = "fixed",
			materials = { body = "fibreglass", wing = "fibreglass", tail = "fibreglass" }, paint = { Stripe = { 120, 60, 200 }, Logo = { 120, 60, 200 } } },
	},
	{
		label = "Wooden biplane",
		design = { name = "Woodie", nose = "tandem", body = "slim", sections = 1, wing = "biplane", wingSize = 5, wingPos = 0.5, wingMount = "low", tail = "conventional", tailSize = 3, engine = "radial", engineSize = 1, engineCount = 1, gear = "fixed",
			materials = { body = "wood", wing = "wood", tail = "wood" } },
	},
	{
		label = "Steel tank",
		design = { name = "Ironclad", nose = "cabin", body = "medium", sections = 3, wing = "tapered", wingSize = 6, wingPos = 0.5, wingMount = "high", tail = "ttail", tailSize = 3, engine = "turboprop", engineSize = 2, engineCount = 2, gear = "retract",
			materials = { body = "steel", wing = "steel", tail = "steel", engine = "steel" }, extras = { "airbrakes" } },
	},
	{
		label = "Super jumbo",
		design = { name = "Mammoth", nose = "airliner", body = "giant", sections = 6, wing = "supercritical", wingSize = 9, wingPos = 0.48, wingMount = "low", tail = "conventional", tailSize = 3, engine = "turbofan", engineSize = 3, engineCount = 6, engineMount = "wing", gear = "retract",
			extras = { "winglets" }, paint = { VerticalStab = { 25, 50, 130 }, Stripe = { 25, 50, 130 }, Logo = { 250, 200, 40 } } },
	},
}

local function isRgb(t: any): boolean
	if type(t) ~= "table" or #t ~= 3 then
		return false
	end
	for i = 1, 3 do
		local c = t[i]
		if type(c) ~= "number" or c ~= c then
			return false
		end
	end
	return true
end

local function pickId(list: { any }, v: any, fallback: string): string
	if type(v) == "string" and byId(list, v) then
		return v
	end
	return fallback
end

local function pickInt(v: any, lo: number, hi: number, fallback: number): number
	if type(v) ~= "number" or v ~= v then
		return fallback
	end
	return clamp(floor(v + 0.5), lo, hi)
end

-- Clean up anything that came over the network (or from an old save): every field
-- present, in range, and every combination legal (e.g. a rocket has one engine).
function Hangar.sanitize(raw: any): any
	local d = Hangar.default()
	if type(raw) ~= "table" then
		return d
	end
	if type(raw.name) == "string" then
		local name = raw.name:gsub("[%c<>]", ""):sub(1, 24)
		name = name:match("^%s*(.-)%s*$") or ""
		if name ~= "" then
			d.name = name
		end
	end
	d.nose = pickId(Hangar.NOSES, raw.nose, d.nose)
	d.body = pickId(Hangar.BODIES, raw.body, d.body)
	d.sections = pickInt(raw.sections, Hangar.MIN_SECTIONS, Hangar.MAX_SECTIONS, d.sections)
	d.wing = pickId(Hangar.WINGS, raw.wing, d.wing)
	d.wingSize = pickInt(raw.wingSize, 1, #Hangar.WING_SPAN_R, d.wingSize)
	if type(raw.wingPos) == "number" and raw.wingPos == raw.wingPos then
		d.wingPos = clamp(floor(raw.wingPos * 100 + 0.5) / 100, 0, 1)
	end
	d.wingMount = pickId(Hangar.MOUNTS, raw.wingMount, d.wingMount)
	if d.wing == "biplane" then
		d.wingMount = "low" -- (the lower of the two wings; the upper one sits over the body)
	end
	d.tail = pickId(Hangar.TAILS, raw.tail, d.tail)
	d.tailSize = pickInt(raw.tailSize, 1, #Hangar.TAIL_SIZES, d.tailSize)
	d.engine = pickId(Hangar.ENGINES, raw.engine, d.engine)
	local eng = byId(Hangar.ENGINES, d.engine)
	d.engineSize = pickInt(raw.engineSize, 1, #eng.sizes, d.engineSize)
	d.engineCount = if table.find(eng.counts, raw.engineCount) then raw.engineCount else eng.counts[1]
	d.engineMount = if eng.mounts and table.find(eng.mounts, raw.engineMount) then raw.engineMount else (if eng.mounts then eng.mounts[1] else "wing")
	if d.engineCount ~= 2 and d.engineMount == "rear" then
		d.engineMount = "wing"
	end
	d.gear = pickId(Hangar.GEARS, raw.gear, d.gear)
	if type(raw.materials) == "table" then
		for _, g in Hangar.MATERIAL_GROUPS do
			d.materials[g.id] = pickId(Hangar.MATERIALS, raw.materials[g.id], "aluminium")
		end
	end
	-- extras: known ones, each once, in catalogue order; tip tanks leave no room for
	-- winglets, and a biplane's tips have neither
	if type(raw.extras) == "table" then
		for _, e in Hangar.EXTRAS do
			if table.find(raw.extras, e.id) then
				table.insert(d.extras, e.id)
			end
		end
		if has(d, "tiptanks") or d.wing == "biplane" then
			local i = table.find(d.extras, "winglets")
			if i then
				table.remove(d.extras, i)
			end
		end
		if d.wing == "biplane" then
			local i = table.find(d.extras, "tiptanks")
			if i then
				table.remove(d.extras, i)
			end
		end
	end
	d.paint = {}
	if type(raw.paint) == "table" then
		local allowed = Hangar.paintSlots(d)
		table.insert(allowed, "Engine")
		for _, slot in allowed do
			local c = raw.paint[slot]
			if isRgb(c) then
				d.paint[slot] = { clamp(floor(c[1] + 0.5), 0, 255), clamp(floor(c[2] + 0.5), 0, 255), clamp(floor(c[3] + 0.5), 0, 255) }
			end
		end
	end
	d.v = Hangar.VERSION
	return d
end

-- Plain-text round trip (DataStore and player attributes). Simple and dependency-free:
-- key=value pairs separated by ';', colours as r,g,b.
local FIELDS = { "nose", "body", "sections", "wing", "wingSize", "wingPos", "wingMount", "tail", "tailSize", "engine", "engineSize", "engineCount", "engineMount", "gear" }
function Hangar.encode(design: any): string
	local d = Hangar.sanitize(design)
	local parts = { "v=" .. Hangar.VERSION, "name=" .. d.name:gsub("[;=|]", " ") }
	for _, k in FIELDS do
		table.insert(parts, k .. "=" .. tostring(d[k]))
	end
	local slots = {}
	for slot, c in d.paint do
		table.insert(slots, slot .. ":" .. c[1] .. "," .. c[2] .. "," .. c[3])
	end
	table.sort(slots)
	table.insert(parts, "paint=" .. table.concat(slots, "|"))
	local mats = {}
	for _, g in Hangar.MATERIAL_GROUPS do
		table.insert(mats, g.id .. ":" .. d.materials[g.id])
	end
	table.insert(parts, "mat=" .. table.concat(mats, "|"))
	table.insert(parts, "extras=" .. table.concat(d.extras, ","))
	return table.concat(parts, ";")
end

function Hangar.decode(s: any): any
	if type(s) ~= "string" or #s > 2000 then
		return Hangar.default()
	end
	local raw: any = { paint = {} }
	for pair in s:gmatch("[^;]+") do
		local k, v = pair:match("^(%w+)=(.*)$")
		if k and v then
			if k == "paint" then
				for entry in v:gmatch("[^|]+") do
					local slot, r, g, b = entry:match("^(%w+):(%d+),(%d+),(%d+)$")
					if slot then
						raw.paint[slot] = { tonumber(r), tonumber(g), tonumber(b) }
					end
				end
			elseif k == "name" then
				raw.name = v
			elseif k == "mat" then
				raw.materials = {}
				for entry in v:gmatch("[^|]+") do
					local g, m = entry:match("^(%a+):(%a+)$")
					if g then
						raw.materials[g] = m
					end
				end
			elseif k == "extras" then
				raw.extras = {}
				for e in v:gmatch("[%a]+") do
					table.insert(raw.extras, e)
				end
			else
				raw[k] = tonumber(v) or v
			end
		end
	end
	return Hangar.sanitize(raw)
end

-- Physics ------------------------------------------------------------------------

-- Lay the design out in a "design frame" (z = 0 at the nose tip, y = 0 on the body
-- axis), add up the masses, then shift everything so the centre of mass is the origin.
-- Returns a table of everything toConfig and stats need.
local function layout(design: any): any
	local d = design
	local body = byId(Hangar.BODIES, d.body)
	local wingDef = byId(Hangar.WINGS, d.wing)
	local engDef = byId(Hangar.ENGINES, d.engine)
	local es = engDef.sizes[d.engineSize]
	local R = body.radius
	local L: any = { R = R, design = d, wingDef = wingDef, engDef = engDef, es = es }

	-- Fuselage stations ------------------------------------------------------------
	local noseLen = if d.nose == "fighter" then 5 * R elseif d.nose == "canopy" or d.nose == "tandem" then 2.2 * R elseif d.nose == "airliner" then 2.2 * R else 2.6 * R
	local secLen = 2.4 * R
	local barrel = d.sections * secLen
	-- a canopy needs a little barrel under it (a two-seater a longer one)
	if d.nose == "canopy" or d.nose == "fighter" then
		barrel = max(barrel, 3.4 * R)
	elseif d.nose == "tandem" then
		barrel = max(barrel, 5.2 * R)
	end
	local tailLen = 5.5 * R
	local tailJet = engDef.tail == true
	local cabinStart = noseLen
	local cabinEnd = noseLen + barrel
	local tailEnd = cabinEnd + tailLen
	local upsweep = if tailJet then 0 else 0.45 * R
	L.noseLen, L.barrel, L.tailLen, L.cabinStart, L.cabinEnd, L.tailEnd, L.upsweep = noseLen, barrel, tailLen, cabinStart, cabinEnd, tailEnd, upsweep
	L.length = tailEnd

	-- Wing -------------------------------------------------------------------------
	local span = R * Hangar.WING_SPAN_R[d.wingSize]
	local S = span * span / wingDef.aspect
	local biplane = d.wing == "biplane"
	local family = wingDef.family -- "delta" | "swept" | nil
	-- (a biplane's area is shared by two wings, each with half of it)
	local cbar = if biplane then S / 2 / span else S / span
	local taper = wingDef.taper
	local rootX = R * 0.85
	local halfSpan = span / 2 - rootX
	local cr = 2 * cbar / (1 + taper)
	local ct = cr * taper
	local mac = (2 / 3) * cr * (1 + taper + taper * taper) / (1 + taper)
	local yMac = (halfSpan / 3) * (1 + 2 * taper) / (1 + taper)
	local tanSweep = tan(rad(wingDef.sweepDeg))
	-- the slider moves the wing's quarter-chord from 15% to 80% of the body length
	local zAc = tailEnd * (0.15 + 0.65 * d.wingPos)
	local rootLEz = zAc - 0.25 * mac - yMac * tanSweep
	local mountY = if d.wingMount == "low" then -0.72 * R elseif d.wingMount == "high" then 0.82 * R else 0
	local dihedral = if biplane then 1.5 elseif family == "delta" then (if d.wingMount == "high" then -3 else 0) elseif d.wingMount == "low" then 5 elseif d.wingMount == "mid" then 3 else 1.5
	L.span, L.S, L.cbar, L.cr, L.ct, L.mac, L.halfSpan, L.rootX, L.rootLEz, L.zAc = span, S, cbar, cr, ct, mac, halfSpan, rootX, rootLEz, zAc
	L.mountY, L.dihedral, L.tanSweep = mountY, dihedral, tanSweep
	local function wingAt(x: number): (number, number, number)
		-- (leading edge y, leading edge z, chord) at |x|
		local s = clamp(math.abs(x) - rootX, 0, halfSpan)
		return mountY + s * tan(rad(dihedral)), rootLEz + s * tanSweep, cr + (ct - cr) * s / halfSpan
	end
	L.wingAt = wingAt
	-- how much lift the flaps add: a delta's trailing edge flaps (elevons) do little
	L.flapK = if family == "delta" then 0.55 elseif family == "swept" then 0.95 elseif d.wing == "biplane" then 0.7 else 1
	local panelX = rootX + yMac
	local panelY = mountY + yMac * tan(rad(dihedral))
	if biplane then
		-- the upper wing: over the body, a chord or so above the lower one, a little ahead
		local upY = max(1.15 * R, mountY + 1.05 * cr)
		local x0 = 0.45 * R
		L.upper = { x0 = x0, y = upY, z = rootLEz - 0.2 * cr, span = halfSpan + rootX - x0 }
		panelY = (panelY + upY + yMac * tan(rad(dihedral))) / 2
	end

	-- Tail (sized from the wing and its arm) ------------------------------------------
	local mult = Hangar.TAIL_SIZES[d.tailSize]
	local hAR, vAR = 4.2, 1.5
	local zT = tailEnd - 0.12 * tailLen -- first guess at the tail's quarter chord
	local Sh, Sv, bh, ch, hv, cv = 0, 0, 0, 0, 0, 0
	local finCount = if d.tail == "twin" or d.tail == "htail" then 2 elseif d.tail == "triple" then 3 else 1
	for _ = 1, 4 do
		local lt = max(zT - zAc, 1.5 * R)
		Sh = clamp(0.9 * mult * S * cbar / lt, 0.1 * S, 0.5 * S)
		Sv = clamp(0.06 * mult * S * span / lt, 0.06 * S, 0.4 * S)
		bh = sqrt(Sh * hAR)
		ch = Sh / bh
		hv = sqrt(Sv / finCount * vAR)
		cv = Sv / finCount / hv
		zT = tailEnd - 0.15 * R - 1.15 * ch + 0.25 * ch
	end
	-- fin: root/tip chords 1 : 0.5, leading edge swept 35 degrees
	local vRoot, vTip = cv * 2 / 1.5, cv * 2 / 1.5 * 0.5
	local vSweep = if family == "delta" then 45 else 35
	local tailTopY = upsweep + R * (if tailJet then 0.75 else 0.35)
	local vRootLE = { 0, tailTopY, tailEnd - vRoot - 0.1 * R }
	local hRoot, hTip = ch * 2 / 1.6, ch * 2 / 1.6 * 0.6
	local hSweep = if family == "swept" then 30 elseif family == "delta" then 40 else 6
	local hHalf = max(0.3, bh / 2 - 0.3 * R)
	local hRootLE
	if d.tail == "ttail" then
		-- on top of the fin, at its tip
		hRootLE = { 0.12, vRootLE[2] + hv, vRootLE[3] + hv * tan(rad(vSweep)) + (vTip - hTip) * 0.4 }
	elseif d.tail == "cross" then
		-- halfway up the fin
		hRootLE = { 0.12, vRootLE[2] + 0.45 * hv, vRootLE[3] + 0.45 * hv * tan(rad(vSweep)) + (vRoot - hRoot) * 0.3 }
	else
		hRootLE = { 0.3 * R, upsweep * 0.6 + 0.1 * R, tailEnd - hRoot - 0.2 * R }
	end
	if d.tail == "htail" or d.tail == "triple" then
		-- a fin on each tip of the tailplane, reaching a little below it (a triple tail has
		-- a third one in the middle, on the body)
		local tipLEz = hRootLE[3] + hHalf * tan(rad(hSweep))
		vRootLE = { 0, hRootLE[2] - 0.25 * hv, tipLEz + 0.5 * (hTip - vRoot) }
		L.finSpacing = 2 * (hRootLE[1] + hHalf)
	end
	-- the tailplane's quarter chord and the fin's quarter chord, for the aero panels
	local hYmac = hHalf / 3 * (1 + 2 * 0.6) / 1.6
	local hPos = { 0, hRootLE[2], hRootLE[3] + hYmac * tan(rad(hSweep)) + 0.25 * (hRoot * 0.85) }
	local vYmac = hv / 3 * (1 + 2 * 0.5) / 1.5
	local vPos = { 0, vRootLE[2] + vYmac, vRootLE[3] + vYmac * tan(rad(vSweep)) + 0.25 * (vRoot * 0.83) }
	L.Sh, L.Sv, L.bh, L.ch, L.hv, L.cv, L.finCount = Sh, Sv, bh, ch, hv, cv, finCount
	L.vRoot, L.vTip, L.vSweep, L.vRootLE = vRoot, vTip, vSweep, vRootLE
	L.hRoot, L.hTip, L.hSweep, L.hHalf, L.hRootLE = hRoot, hTip, hSweep, hHalf, hRootLE
	L.hPos, L.vPos = hPos, vPos

	-- Engines ----------------------------------------------------------------------
	local n = d.engineCount
	local names = engineNames(n)
	local engines = {}
	-- what the engines look like: a propeller on the nose ("piston"), propeller nacelles
	-- on the wings ("turboprop"), jet pods ("turbofan"), or a nozzle in the tail ("jet",
	-- "rocket")
	local visual
	local nose = false
	if engDef.propeller and n == 1 then
		visual = "piston" -- a propeller on the nose (spinner and blades)
		nose = true
	elseif engDef.propeller then
		visual = "turboprop" -- wing props: a nacelle on the wing
	elseif engDef.pod then
		visual = "turbofan" -- a pod
	elseif d.engine == "rocket" then
		visual = "rocket"
	else
		visual = "jet"
	end
	L.engineVisual, L.noseEngine = visual, nose
	local propR = es.propRadius or 0
	local nacR = es.radius or (if visual == "turboprop" then 0.28 + propR * 0.08 else 0)
	local nacLen = es.length or (if visual == "turboprop" then 1.2 + propR * 0.5 else 0)
	L.nacR, L.nacLen = nacR, nacLen
	if nose then
		table.insert(engines, { name = names[1], pos = { 0, 0, -0.05 }, parent = "ForwardFuselage" })
	elseif tailJet then
		local rn = es.nozzle
		if n == 1 then
			table.insert(engines, { name = names[1], pos = { 0, upsweep, tailEnd - 0.1 }, parent = "AftFuselage" })
		else
			for i, sx in { -1, 1 } do
				table.insert(engines, { name = names[i], pos = { sx * rn * 1.1, upsweep, tailEnd - 0.1 }, parent = "AftFuselage" })
			end
		end
	elseif visual == "turbofan" and d.engineMount == "rear" then
		for i, sx in { -1, 1 } do
			table.insert(engines, { name = names[i], pos = { sx * (R * 0.95 + nacR * 1.35), 0.3 * R, cabinEnd + 0.15 * tailLen }, parent = "AftFuselage" })
		end
	else
		-- on the wings: the inner pair clear of the body, the outer pair further out
		local gap = if visual == "turboprop" then propR + 0.25 else nacR * 1.2
		local innerX = max(R * 0.95 + gap, rootX + halfSpan * 0.3)
		local outerX = innerX + (if visual == "turboprop" then 2 * propR + 0.4 else max(nacR * 3, halfSpan * 0.3))
		innerX = min(innerX, rootX + halfSpan * 0.6)
		outerX = min(outerX, rootX + halfSpan * 0.85)
		local xs
		if n == 2 then
			xs = { -innerX, innerX }
		elseif n == 4 then
			xs = { -outerX, -innerX, innerX, outerX }
		else
			-- six: three a side, evenly spread from the inner one out toward the tip
			local step = if visual == "turboprop" then 2 * propR + 0.4 else max(nacR * 3, halfSpan * 0.22)
			innerX = min(innerX, rootX + halfSpan * 0.45)
			local midX = min(innerX + step, rootX + halfSpan * 0.67)
			outerX = min(midX + step, rootX + halfSpan * 0.88)
			xs = { -outerX, -midX, -innerX, innerX, midX, outerX }
		end
		for i, x in xs do
			local ly, lz, c = wingAt(x)
			local th = wingDef.tc * c
			local y, z
			if visual == "turboprop" then
				-- a nacelle hung under a high wing, sitting on a low one, through a mid one
				y = if d.wingMount == "high" then ly - th / 2 - nacR * 0.75 elseif d.wingMount == "low" then ly + th / 2 + nacR * 0.35 else ly
				z = lz + nacLen * 0.12
			else
				y = ly - th / 2 - nacR * 1.15
				z = lz - nacLen * 0.3
			end
			table.insert(engines, { name = names[i], pos = { x, y, z }, parent = if x < 0 then "LeftWing" else "RightWing" })
		end
	end
	L.engines = engines

	-- Masses --------------------------------------------------------------------
	-- (kg, position) for every lump; fuel sits in the wing
	local masses = {}
	-- (lx, lz: how far the lump spreads across and along the aircraft, for its own inertia)
	local function addMass(name: string, m: number, x: number, y: number, z: number, lx: number?, lz: number?)
		table.insert(masses, { name = name, m = m, x = x, y = y, z = z, lx = lx or 0, lz = lz or 0 })
	end
	-- the structure's weight follows its material (Hangar.MATERIALS)
	local mBody, mWing, mTail, mEngine = materialOf(d, "Fuselage").mass, materialOf(d, "LeftWing").mass, materialOf(d, "VerticalStab").mass, materialOf(d, "Engine").mass
	L.mBody = mBody
	local shell = 94 * R * R * tailEnd * mBody
	local fwdShare = (noseLen + barrel / 3) / tailEnd
	local aftShare = (tailLen + barrel / 3) / tailEnd
	addMass("ForwardFuselage", shell * fwdShare, 0, 0, (noseLen + barrel / 3) * 0.55, 2 * R, noseLen + barrel / 3)
	addMass("Fuselage", shell * (1 - fwdShare - aftShare), 0, 0, cabinStart + barrel / 2, 2 * R, barrel / 3)
	addMass("AftFuselage", shell * aftShare, 0, upsweep * 0.5, cabinEnd + barrel / 6 + (tailLen + barrel / 3) * 0.35, 2 * R, tailLen + barrel / 3)
	-- cabin, seats, systems and payload along the barrel, the pilot up front
	addMass("Payload", 250 * R * R * barrel, 0, -0.1 * R, cabinStart + barrel * 0.5, 1.4 * R, barrel)
	addMass("Pilot", 90, 0, 0, noseLen * 0.8)
	if d.nose == "fighter" then
		-- radar, guns and avionics fill a jet's long nose
		addMass("ForwardFuselage", 380 * (R / 0.6) ^ 2, 0, 0, noseLen * 0.55)
	end
	-- (kg per square metre grows with size, up to about what a jumbo's wing weighs)
	local wingMass = S * (6 + 0.35 * min(S, 150)) * (if family == "delta" then 1.4 elseif biplane then 1.15 else 1) * mWing
	local wingZ = rootLEz + yMac * tanSweep + 0.42 * mac
	addMass("LeftWing", wingMass / 2, -panelX, panelY, wingZ, halfSpan, mac)
	addMass("RightWing", wingMass / 2, panelX, panelY, wingZ, halfSpan, mac)
	local tailArea = Sh + Sv
	local tailMass = tailArea * (5 + 0.3 * min(tailArea, 100)) * mTail
	addMass("HorizontalStab", tailMass * Sh / tailArea, 0, hPos[2], hPos[3])
	addMass("VerticalStab", tailMass * Sv / tailArea, 0, vPos[2], vPos[3])
	for _, e in engines do
		-- (a nose engine sits behind its propeller; a tail jet's bulk is well ahead of its nozzle)
		local dz = if nose then 0.6 * R elseif tailJet then -(if d.engine == "rocket" then 3 else 5) * es.nozzle else 0
		-- (an electric motor is light: most of its weight is the battery, in the body)
		local own = if d.engine == "electric" then 0.35 else 1
		-- (the casing and nacelle, about 30% of it, are built from the engines' material)
		addMass(e.name, es.mass * own * (0.7 + 0.3 * mEngine), e.pos[1], e.pos[2], e.pos[3] + dz)
	end
	if d.engine == "electric" then
		addMass("Battery", es.mass * 0.65 * n, 0, -0.3 * R, cabinStart + barrel * 0.45, 1.2 * R, barrel * 0.6)
	end
	local fuelFlowMax = es.fuel * n
	local capacity = if d.engine == "rocket" then fuelFlowMax * 120 else clamp(fuelFlowMax * 3600 * 1.2, 40, S * 220)
	local fuelInitial = capacity * 0.65
	addMass("Fuel", fuelInitial, 0, panelY, wingZ, span * 0.6, mac * 0.5)

	-- Extras (Hangar.EXTRAS) ---------------------------------------------------------
	local baseCapacity = capacity
	-- a fuel tank of radius r and length len (an ellipsoid), at most `cap` kg of fuel:
	-- adds the fuel to the plane's tanks and returns (fuel, dry tank mass)
	local function tank(r: number, len: number, cap: number, mat: number): (number, number)
		local vol = (4 / 3) * math.pi * r * r * (len / 2)
		local fuel = min(0.85 * vol * 800, cap)
		capacity += fuel
		fuelInitial += fuel * 0.65
		return fuel, (0.12 * fuel + 5) * mat
	end
	if has(d, "longrange") then
		-- tanks in the cabin, over the wing: half as much fuel again
		local extra = baseCapacity * 0.5
		capacity += extra
		fuelInitial += extra * 0.65
		addMass("Fuel", extra * 0.65, 0, -0.2 * R, wingZ, 1.2 * R, barrel * 0.3)
		addMass("Fuselage", 0.1 * extra + 10, 0, -0.2 * R, wingZ)
	end
	local tipX = rootX + halfSpan
	local tipY, tipZ, tipC = wingAt(tipX)
	if has(d, "tiptanks") then
		local r = clamp(0.045 * span, 0.15, 1.3)
		local len = max(7 * r, tipC * 1.6)
		local fuel, dryT = tank(r, len, 0.35 * baseCapacity, mWing)
		tank(r, len, 0.35 * baseCapacity, mWing) -- (and the same again on the other tip)
		local z = tipZ + tipC * 0.45
		L.tipTank = { r = r, len = len, x = tipX + r * 0.35, y = tipY, z = z }
		for _, sx in { -1, 1 } do
			local comp = if sx < 0 then "LeftWing" else "RightWing"
			addMass(comp, dryT, sx * L.tipTank.x, tipY, z, 2 * r, len)
			addMass("Fuel", fuel * 0.65, sx * L.tipTank.x, tipY, z, 2 * r, len)
		end
	end
	if has(d, "winglets") then
		for _, sx in { -1, 1 } do
			addMass(if sx < 0 then "LeftWing" else "RightWing", wingMass * 0.02, sx * tipX, tipY + 0.06 * halfSpan, tipZ + tipC * 0.6)
		end
	end
	if has(d, "bellytank") then
		local r = clamp(0.35 * R, 0.2, 1.2)
		local len = clamp(5.5 * r, 1.5, 0.35 * tailEnd)
		local y = -R - r * 1.2 -- (hung on a short pylon under the belly)
		local fuel, dryT = tank(r, len, 0.4 * baseCapacity, mBody)
		L.bellyTank = { r = r, len = len, y = y, z = wingZ }
		addMass("Fuselage", dryT, 0, y, wingZ, 2 * r, len)
		addMass("Fuel", fuel * 0.65, 0, y, wingZ, 2 * r, len)
	end
	if has(d, "canards") then
		-- a small wing on each side of the nose (8% of the main wing's area, aspect 4)
		local Sc = 0.08 * S
		local bc = sqrt(Sc * 4)
		local cc = Sc / bc
		local rootXc = 0.8 * R
		local half = max(0.3, bc / 2)
		local z = noseLen + min(0.12 * barrel, 0.8 * R)
		local y = 0.2 * R
		L.canard = { S = Sc, span = half, chord = cc, rootX = rootXc, y = y, z = z, sweepDeg = if family == "delta" then 40 else 20 }
		local m = Sc * (6 + 0.35 * Sc) * mWing
		addMass("ForwardFuselage", m, 0, y, z + 0.5 * cc, 2 * (rootXc + half), cc)
	end
	if has(d, "strakes") then
		L.strake = { x = 0.75 * R, z0 = rootLEz - 0.9 * cr, reach = halfSpan * 0.12 }
		for _, sx in { -1, 1 } do
			addMass(if sx < 0 then "LeftWing" else "RightWing", wingMass * 0.015, sx * (rootX + 0.05 * halfSpan), mountY, rootLEz - 0.3 * cr)
		end
	end
	if has(d, "airbrakes") then
		for _, sx in { -1, 1 } do
			addMass(if sx < 0 then "LeftWing" else "RightWing", wingMass * 0.02, sx * panelX, panelY, wingZ)
		end
	end
	L.stallDeg = wingDef.stallDeg + (if has(d, "strakes") then 2 else 0)
	local dry = 0
	for _, e in masses do
		dry += e.m
	end
	local gearMass = dry * 0.045
	L.capacity, L.fuelInitial = capacity, fuelInitial

	-- Centre of mass (before the gear, which goes just behind it)
	local function centre(): (number, number, number, number)
		local m, sx, sy, sz = 0, 0, 0, 0
		for _, e in masses do
			m += e.m
			sx += e.m * e.x
			sy += e.m * e.y
			sz += e.m * e.z
		end
		return m, sx / m, sy / m, sz / m
	end
	local m0, _, cy0, cz0 = centre()

	-- Landing gear: the ground line, then the legs -------------------------------------
	local wheel = clamp(0.18 * (m0 / 1000) ^ 0.3, 0.15, 0.75)
	local groundY = -R - max(0.25, 0.3 * R) -- some clearance under the belly
	-- propellers and nacelles must clear the ground (and a nose prop with the tail down)
	for _, e in engines do
		local clearance = if visual == "piston" or visual == "turboprop" then propR + 0.25 else nacR + 0.35
		groundY = min(groundY, e.pos[2] - clearance)
	end
	-- a belly tank must clear the ground too
	if L.bellyTank then
		groundY = min(groundY, L.bellyTank.y - L.bellyTank.r - 0.25)
	end
	-- low wings and their tips must clear the ground (and tip tanks)
	if L.tipTank then
		groundY = min(groundY, L.tipTank.y - L.tipTank.r - 0.4)
	end
	do
		local ly = wingAt(rootX + halfSpan)
		groundY = min(groundY, ly - 0.5)
	end
	-- main wheels 15 degrees behind the CoM (seen from the wheels), the tail clear at 12 degrees
	local mainZ = cz0
	local tailBotY = upsweep - R * 0.35
	for _ = 1, 6 do
		mainZ = cz0 + (cy0 - groundY) * tan(rad(15))
		local need = tailBotY - tan(rad(12)) * (tailEnd - mainZ)
		if need < groundY then
			groundY = need
		end
	end
	local trackX = max(R * 1.1, span * 0.11)
	if d.wingMount == "high" then
		trackX = max(R * 1.25, min(trackX, R * 1.9))
	end
	local mainOnWing = d.wingMount ~= "high" and trackX > rootX
	local mainTopY = if mainOnWing then (wingAt(trackX)) - 0.1 else -0.75 * R
	local noseZ = max(noseLen * 0.55, 0.6 * R)
	local noseTopY = -0.7 * R
	if d.gear == "floats" then
		-- Two floats under the body, deep enough that the propellers and wing tips stay
		-- out of the water; the wheels fold up into them (down, they poke out below).
		local hw = clamp(0.36 * (m0 / 1600) ^ (1 / 3), 0.25, 1.8)
		local hh = hw * 1.05
		local len = clamp(0.72 * tailEnd, 3, 45)
		local bottom = groundY - 0.6
		local fx = max(1.9 * R, R + 1.6 * hw)
		local fy = bottom + hh
		local z0 = cz0 - 0.47 * len
		L.floats = { x = fx, y = fy, z0 = z0, z1 = z0 + len, hw = hw, hh = hh, bottom = bottom }
		groundY = bottom - 1.3 * wheel
		trackX, mainOnWing, mainTopY = fx, false, fy
		noseZ, noseTopY = z0 + 0.2 * len, fy
		addMass("LeftFloat", m0 * 0.05 * mBody, -fx, fy, z0 + len * 0.5, 2 * hw, len)
		addMass("RightFloat", m0 * 0.05 * mBody, fx, fy, z0 + len * 0.5, 2 * hw, len)
	end
	mainZ = cz0 + (cy0 - groundY) * tan(rad(15))
	L.groundY, L.wheel, L.mainZ, L.trackX, L.mainOnWing, L.mainTopY, L.noseZ, L.noseTopY = groundY, wheel, mainZ, trackX, mainOnWing, mainTopY, noseZ, noseTopY
	if L.floats then
		-- a nose wheel in each float
		addMass("LeftNoseGear", gearMass * 0.1, -trackX, groundY + wheel, noseZ)
		addMass("RightNoseGear", gearMass * 0.1, trackX, groundY + wheel, noseZ)
	else
		addMass("NoseGear", gearMass * 0.2, 0, groundY + wheel, noseZ)
	end
	addMass("LeftMainGear", gearMass * 0.4, -trackX, groundY + wheel, mainZ)
	addMass("RightMainGear", gearMass * 0.4, trackX, groundY + wheel, mainZ)

	local mass, _, _, cz = centre()
	-- The builder draws the body on y = 0, so keep the centre of mass on the body axis
	-- (its real height is within a few centimetres of it for any layout).
	local cx, cy = 0, 0
	L.mass, L.cy, L.cz = mass, cy, cz
	L.masses = masses

	-- Inertia about the CoM: point masses plus the spread of the long parts
	local Ir, Ip, Iy = 0, 0, 0
	for _, e in masses do
		local x, y, z = e.x - cx, e.y - cy, e.z - cz
		local sx2, sz2 = e.lx * e.lx / 12, e.lz * e.lz / 12
		Ir += e.m * (x * x + y * y + sx2)
		Ip += e.m * (y * y + z * z + sz2)
		Iy += e.m * (x * x + z * z + sx2 + sz2)
	end
	L.inertia = { roll = Ir, pitch = Ip, yaw = Iy }

	-- Aerodynamic panels positions (design frame)
	L.panelX, L.panelY = panelX, panelY
	L.fuelFlowMax = fuelFlowMax
	return L
end

local function shift(p: { number }, L: any): { number }
	return { p[1], p[2] - L.cy, p[3] - L.cz }
end

-- Lift-weighted aerodynamic centre ("centre of lift") of the wing and tailplane, in
-- the design frame, and the static margin in wing chords (positive = stable).
Hangar.CANARD_CL_ALPHA = 4.2
local function balance(L: any): (number, number)
	local w = L.wingDef
	local aw = w.clAlpha * L.S
	local at = 3.6 * 0.72 * L.Sh -- (tailplane lift slope with downwash, as in Kit.panels)
	local num, den = aw * L.zAc + at * L.hPos[3], aw + at
	if L.canard then
		-- canards lift ahead of the centre of mass: they move the centre of lift forward
		local ac = Hangar.CANARD_CL_ALPHA * L.canard.S
		num += ac * (L.canard.z + 0.25 * L.canard.chord)
		den += ac
	end
	local zNp = num / den
	return zNp, (zNp - L.cz) / L.mac
end

-- Share of its rated push an engine gives standing still (a ramjet: only its turbojet
-- core; everything else: all of it).
function Hangar.staticPush(engDef: any): number
	if engDef.ramjet then
		return Engine.lapse({ ramjet = engDef.ramjet }, 1, 0, 0)
	end
	return 1
end

-- Take-off, approach and cruise numbers from a simple drag polar.
local function performance(L: any, cfgEngines: { any }, cd0Total: number, frontCdA: number, tailInc: number): any
	local w = L.wingDef
	local W = L.mass * G
	local S = L.S
	local AR = w.aspect
	local e = w.oswald
	-- the tailplane pushes down to balance the wing: a few percent of the lift
	local tailLoss = 0.94
	local alphaStall = rad(L.stallDeg)
	local clMaxClean = (w.cl0 + w.clAlpha * (alphaStall + rad(1.5))) * tailLoss
	local flapK = L.flapK
	-- the tailplane lifts too near the stall (about half of what it could, once the
	-- elevator holds the nose up); a big tail on a delta carries a real share
	local function tailCl(alpha: number): number
		return 0.5 * 3.6 * 0.72 * min(alpha + tailInc, rad(15)) * L.Sh / S
	end
	local clMaxLand = w.cl0 + 0.82 * flapK + w.clAlpha * (alphaStall + rad(1.5 - 2.5)) + tailCl(alphaStall - rad(2.5))
	clMaxLand = min(clMaxLand, (w.cl0 + 0.82 * flapK + w.clAlpha * (alphaStall + rad(1.5 - 2.5))) * 1.2)
	local vsClean = sqrt(2 * W / (RHO0 * S * clMaxClean))
	local vsLand = sqrt(2 * W / (RHO0 * S * clMaxLand))
	-- lift-off: about 9 degrees nose up with take-off flaps (+0.5 CL), and the tailplane's
	-- own lift (usually a push down) at that angle
	local a9 = rad(if w.family == "delta" then 7.5 else 9)
	local clW = min(w.cl0 + 0.5 * flapK + w.clAlpha * (a9 + rad(1.5)), clMaxClean / tailLoss + 0.5 * flapK)
	local clT = 3.6 * 0.72 * (a9 + tailInc) * L.Sh / S
	local vLof = sqrt(2 * W / (RHO0 * S * max(0.3, clW + clT)))
	local thrust = 0
	for _, eng in cfgEngines do
		thrust += eng.maxThrust
	end
	local lapseSpeed = L.engDef.lapseSpeed
	-- thrust fraction for a lever position (the engines' N1 curve, Engine.thrustFraction;
	-- a rocket throttles deeper still)
	local idle = if L.design.engine == "turbofan" then 21 else 25
	local function leverThrust(lever: number): number
		local n1 = idle + (100 - idle) * lever
		local t = (n1 - idle) / (100 - idle)
		local f = 0.06 + 0.94 * t ^ 1.6
		return if L.design.engine == "rocket" then f ^ 2.4 else f
	end
	-- level-flight speed where thrust (at lever `frac`) equals drag
	local function levelSpeed(frac: number, rho: number, reheat: number): number
		local best = 0
		for v = 15, (if L.engDef.ramjet then 1150 else 900), 2.5 do
			local q = 0.5 * rho * v * v
			local cl = W / (q * S)
			local mach = v / 340
			local wave = if mach > L.wingDef.maxMach then (mach - L.wingDef.maxMach) * 0.04 else 0
			local drag = q * (S * (cd0Total + wave) + frontCdA) + q * S * cl * cl / (math.pi * AR * e)
			-- (a ramjet's push comes from the engine model itself: it grows with speed)
			local lapse = if L.design.engine == "rocket" then 1
				elseif L.engDef.ramjet then Engine.lapse(cfgEngines[1], rho / RHO0, v, mach)
				else (rho / RHO0) ^ 0.75 * max(0.45, 1 - v / lapseSpeed)
			local t = thrust * leverThrust(frac) * lapse * reheat
			if t >= drag then
				best = v
			end
		end
		return best
	end
	local reheat = if L.design.engine == "jet" then 1.45 else 1
	local vMax = levelSpeed(1, RHO0, reheat)
	local vMaxHigh = levelSpeed(1, 0.55, reheat)
	-- cruise: level flight at 55% throttle about 1,500 m up
	local vCruise = levelSpeed(0.55, 1.06, 1)
	return {
		vsClean = vsClean, vsLand = vsLand, vLof = vLof, thrust = thrust, vMax = max(vMax, vMaxHigh),
		vCruise = vCruise, twr = thrust * reheat * Hangar.staticPush(L.engDef) / W, wingLoading = L.mass / S,
	}
end

-- Passenger seats: rows along the cabin, more across in a wider body.
local function seatsFor(d: any, L: any): number
	local R = L.R
	if R >= 1.5 then
		return floor(L.barrel / 0.8) * (if R >= 3.3 then 10 elseif R >= 2.5 then 9 else 6)
	elseif R >= 1 then
		return floor(L.barrel / 0.9) * 2 + 2
	end
	return if d.nose == "canopy" or d.nose == "fighter" then 1 elseif d.nose == "tandem" then 2 else 2 + 2 * max(0, d.sections - 1)
end

-- Turn a design into a full aircraft config. `id` is the registry id it will fly under.
function Hangar.toConfig(rawDesign: any, id: string?): any
	local d = Hangar.sanitize(rawDesign)
	local L = layout(d)
	local R = L.R
	local w = L.wingDef
	local engDef = L.engDef
	local es = L.es
	local nEng = d.engineCount
	local tailJet = engDef.tail == true
	local piston = d.engine == "prop" or d.engine == "radial"
	local function P(x: number, y: number, z: number): { number }
		return shift({ x, y, z }, L)
	end

	-- engines ----------------------------------------------------------------------
	local engines = {}
	for _, e in L.engines do
		local spec: any = {
			name = e.name, component = e.name,
			pos = shift(e.pos, L), axis = { 0, 0, -1 },
			maxThrust = es.thrust, idleN1 = if d.engine == "turbofan" then 21 else 25,
			spoolUpTau = es.spool or (if piston then 0.7 elseif d.engine == "electric" then 0.35 elseif d.engine == "turboprop" then 1.2 else 0.9),
			spoolDownTau = (es.spool or (if d.engine == "electric" then 0.4 else 0.8)) * 0.7,
			startTime = es.start or (if d.engine == "electric" then 1 elseif d.engine == "prop" then 3 elseif d.engine == "radial" then 4 elseif d.engine == "rocket" then 3 else 6),
			reverseFraction = es.reverse or (if d.engine == "turboprop" then 0.35 else 0),
			lapseSpeed = engDef.lapseSpeed,
			fuelFlowIdle = es.fuel * 0.12, fuelFlowMax = es.fuel,
		}
		if d.engine == "jet" then
			spec.afterburner = { above = 0.95, thrustMul = 1.45, fuelMul = 3 }
			spec.ramGain, spec.ramDensitySpan, spec.ramPeakMach = 1.6, 0.04, 2.2
		elseif d.engine == "rocket" then
			spec.rocket = true
			spec.fuelFlowIdle = es.fuel * 0.03
		elseif engDef.ramjet then
			spec.ramjet = table.clone(engDef.ramjet)
		end
		table.insert(engines, spec)
	end

	-- aero ---------------------------------------------------------------------------
	local pY = L.panelY
	local wingPanelPos = P(L.panelX, pY, L.zAc)
	-- tail incidence so the plane trims level-ish near its approach-to-cruise lift
	local mass = L.mass
	local tailClAlpha = 3.6
	local panels = Kit.panels(
		{
			area = L.S, x = wingPanelPos[1], y = wingPanelPos[2], z = wingPanelPos[3], dihedralDeg = L.dihedral,
			aspect = w.aspect, oswald = w.oswald, clAlpha = w.clAlpha, cl0 = w.cl0, incidenceDeg = 1.5,
			stallDeg = L.stallDeg, stallWidthDeg = w.stallWidthDeg, cd0 = w.cd0, cm0 = if w.family == "delta" then 0 else -0.04, chord = L.mac,
		},
		{ area = L.Sh, pos = shift(L.hPos, L), aspect = 4.2, clAlpha = tailClAlpha, incidenceDeg = -2, chord = L.ch, downwash = 0.72 },
		{ area = L.Sv, pos = shift(L.vPos, L), aspect = 1.5, clAlpha = 2.7, chord = L.cv }
	)
	-- winglets: less induced drag (a higher span efficiency)
	if has(d, "winglets") then
		for i = 1, 2 do
			panels[i].oswald = min(0.98, panels[i].oswald + 0.06)
		end
	end
	-- canards: a fixed little wing on the nose, which stalls before the main wing
	local canard = L.canard
	if canard then
		table.insert(panels, {
			name = "Canard", component = "ForwardFuselage", role = "canard", side = 0,
			pos = P(0, canard.y, canard.z + 0.25 * canard.chord), normal = { 0, 1, 0 },
			area = canard.S, aspect = 4, oswald = 0.75,
			clAlpha = Hangar.CANARD_CL_ALPHA, cl0 = 0, incidence = rad(1),
			alphaStall = rad(L.stallDeg - 2), stallWidth = rad(4), -- (stalls just before the main wing)
			cd0 = 0.008, cm0 = 0, chord = canard.chord,
		})
	end
	local frontCdA = 0.1 * math.pi * R * R + (if L.design.gear == "fixed" then 0.02 * L.S else 0)
	if L.floats then
		frontCdA += 2 * 0.25 * math.pi * L.floats.hw * L.floats.hh -- (floats stay down)
	end
	for _ = 1, nEng do
		frontCdA += if L.engineVisual == "turbofan" then 0.06 * math.pi * L.nacR * L.nacR else 0.04
	end
	if L.tipTank then
		frontCdA += 2 * 0.08 * math.pi * L.tipTank.r * L.tipTank.r
	end
	if L.bellyTank then
		frontCdA += 0.08 * math.pi * L.bellyTank.r * L.bellyTank.r
	end
	local bodyDrag = {
		x = 0.55 * L.length * 2 * R + L.Sv * 0.9,
		y = 0.5 * L.length * 2 * R,
		z = frontCdA,
	}
	local cd0Total = w.cd0 + 0.008 * (L.Sh + L.Sv + (if canard then canard.S else 0)) / L.S

	local tc = w.tc
	local fk = L.flapK
	local ctlFlaps = {
		labels = { "UP", "1", "2", "3", "FULL" },
		deflectionDeg = { 0, 10, 20, 30, 40 },
		dCl = { 0, 0.25 * fk, 0.5 * fk, 0.7 * fk, 0.82 * fk },
		dCd = { 0, 0.008 * fk, 0.02 * fk, 0.04 * fk, 0.065 * fk },
		dStallDeg = { 0, -1, -1.5, -2, -2.5 },
		dCm = { 0, -0.02 * fk, -0.04 * fk, -0.06 * fk, -0.07 * fk },
		travelTime = if mass > 20000 then 3 else 2,
	}

	-- Trim: choose the tailplane incidence so the pitching moments balance in level
	-- flight at `vTrim` (flaps up), so hands off at cruise the plane flies straight.
	local function trimAt(vTrim: number)
		local wp, tp = panels[1], panels[3]
		local zw, zt = wp.pos[3], tp.pos[3]
		local q = 0.5 * 1.06 * vTrim * vTrim
		local clW = mass * G / (q * L.S) -- (ignoring the tail's small share)
		local alpha = (clW - w.cl0) / w.clAlpha - rad(1.5) -- body angle of attack
		-- moment: -zw * Lw - zt * Lt + q S c cm0 = 0  ->  Lt
		local Lw = q * L.S * clW
		-- (canards lift ahead of the centre of mass, nose up: the tail balances them too)
		local cp = if canard then panels[5] else nil
		local Lc = if cp then q * cp.area * cp.clAlpha * (alpha + cp.incidence) else 0
		local zc = if cp then cp.pos[3] else 0
		local Lt = (-zw * Lw - zc * Lc + q * L.S * L.mac * wp.cm0) / zt
		local clT = Lt / (q * L.Sh)
		tp.incidence = clamp(clT / tp.clAlpha - alpha, rad(-8), rad(4))
	end
	local vsClean = sqrt(2 * mass * G / (RHO0 * L.S * ((w.cl0 + w.clAlpha * rad(L.stallDeg + 1.5)) * 0.94)))
	trimAt(vsClean * 1.6)
	local perf = performance(L, engines, cd0Total, frontCdA, panels[3].incidence)
	trimAt(max(perf.vCruise, vsClean * 1.6))
	perf = performance(L, engines, cd0Total, frontCdA, panels[3].incidence)
	local function kt(v: number): number
		return floor(v * KT + 0.5)
	end
	-- (a plane with more push than weight is still speeding up hard while the nose comes
	-- up, so it really leaves the ground faster: say so in Vr)
	local rotate = kt(perf.vLof * 0.97) + floor(clamp((perf.twr - 1) * 15, 0, 20))
	local vref = kt(perf.vsLand * 1.3)
	local cruise = max(kt(perf.vCruise), kt(perf.vsClean * 1.6))
	local vmo = max(kt(perf.vMax * 1.08), cruise + 20)
	local big = mass > 20000
	local agile = (d.nose == "canopy" or d.nose == "fighter" or d.nose == "tandem") and mass < 30000
	local handling: string? = if mass < 6000 and engDef.propeller then "light"
		elseif agile then "fighter" else nil

	local I = L.inertia
	local soundProfile = engDef.sound
	if d.engine == "turbofan" then
		soundProfile = if nEng >= 4 or d.engineSize == 3 then "heavy" elseif d.engineSize == 1 then "bizjet" else "turbofan"
	end

	-- gear ---------------------------------------------------------------------------
	local wheel = L.wheel
	local gY = L.groundY
	local mainStrutTop = L.mainTopY
	local mainStrut = max(0.2, mainStrutTop - (gY + wheel))
	local noseWheel = wheel * 0.8
	local noseStrut = max(0.2, L.noseTopY - (gY + noseWheel))
	local retract = d.gear ~= "fixed" -- (floats: the wheels fold up into the floats)
	local twoWheels = mass > 25000
	local function gearUnit(name: string, x: number, z: number, nose: boolean, top: number, strut: number, wr: number): any
		local o: any = {
			nose = nose, strut = strut, wheel = wr, travel = clamp(strut * 0.3, 0.1, 0.5), leg = clamp(wr * 0.4, 0.06, 0.3),
			wheels = if twoWheels then 2 else 1, wheelSpacing = wr * 1.3,
			fairing = not retract and mass < 6000,
		}
		if nose then
			o.steerDeg = if mass > 20000 then 70 else 40
		end
		return Kit.gear(name, name, P(x, top, z), o)
	end
	local gearUnits, noseUnits
	if L.floats then
		gearUnits = {
			gearUnit("LeftNoseGear", -L.trackX, L.noseZ, true, L.noseTopY, noseStrut, noseWheel),
			gearUnit("LeftMainGear", -L.trackX, L.mainZ, false, mainStrutTop, mainStrut, wheel),
			gearUnit("RightMainGear", L.trackX, L.mainZ, false, mainStrutTop, mainStrut, wheel),
			gearUnit("RightNoseGear", L.trackX, L.noseZ, true, L.noseTopY, noseStrut, noseWheel),
		}
		noseUnits = { gearUnits[1], gearUnits[4] }
	else
		gearUnits = {
			gearUnit("NoseGear", 0, L.noseZ, true, L.noseTopY, noseStrut, noseWheel),
			gearUnit("LeftMainGear", -L.trackX, L.mainZ, false, mainStrutTop, mainStrut, wheel),
			gearUnit("RightMainGear", L.trackX, L.mainZ, false, mainStrutTop, mainStrut, wheel),
		}
		noseUnits = { gearUnits[1] }
	end
	-- the nose wheel touches at the same height as the mains (parked level)
	local mainBottom = gearUnits[2].pos[2] - gearUnits[2].strutLength - gearUnits[2].wheelRadius
	for _, nu in noseUnits do
		nu.strutLength = max(0.15, nu.pos[2] - nu.wheelRadius - mainBottom)
		nu.travel = clamp(nu.strutLength * 0.3, 0.08, 0.5)
	end

	-- damage components ---------------------------------------------------------------
	local function massOf(name: string): number
		local m = 0
		for _, e in L.masses do
			if e.name == name then
				m += e.m
			end
		end
		return floor(m + 0.5)
	end
	local tough = if big then 1 else 0
	local components: any = {
		Fuselage = Kit.comp(nil, 0, 8 + tough, 32 + tough, P(0, -0.3 * R, L.cabinStart + L.barrel / 2)),
		ForwardFuselage = Kit.comp("Fuselage", massOf("ForwardFuselage"), 7, 27, P(0, -0.2 * R, L.noseLen * 0.7)),
		AftFuselage = Kit.comp("Fuselage", massOf("AftFuselage"), 6, 25, P(0, 0, L.cabinEnd + L.tailLen * 0.3)),
		LeftWing = Kit.comp("Fuselage", massOf("LeftWing"), 6, 21, P(-(L.rootX + L.halfSpan * 0.4), L.mountY, L.zAc)),
		RightWing = Kit.comp("Fuselage", massOf("RightWing"), 6, 21, P(L.rootX + L.halfSpan * 0.4, L.mountY, L.zAc)),
		VerticalStab = Kit.comp("AftFuselage", massOf("VerticalStab"), 5, 17, shift(L.vPos, L)),
		HorizontalStab = Kit.comp(if d.tail == "ttail" or d.tail == "cross" then "VerticalStab" else "AftFuselage", massOf("HorizontalStab"), 5, 17, shift(L.hPos, L)),
	}
	local fl = L.floats
	if fl then
		local zm = (fl.z0 + fl.z1) / 2
		components.LeftFloat = Kit.comp("Fuselage", massOf("LeftFloat"), 8, 28, P(-fl.x, fl.y, zm))
		components.RightFloat = Kit.comp("Fuselage", massOf("RightFloat"), 8, 28, P(fl.x, fl.y, zm))
		components.LeftNoseGear = Kit.comp("LeftFloat", massOf("LeftNoseGear"), 6, 17, P(-L.trackX, gY + noseWheel, L.noseZ), { gear = true })
		components.RightNoseGear = Kit.comp("RightFloat", massOf("RightNoseGear"), 6, 17, P(L.trackX, gY + noseWheel, L.noseZ), { gear = true })
		components.LeftMainGear = Kit.comp("LeftFloat", massOf("LeftMainGear"), 6, 19, P(-L.trackX, gY + wheel, L.mainZ), { gear = true })
		components.RightMainGear = Kit.comp("RightFloat", massOf("RightMainGear"), 6, 19, P(L.trackX, gY + wheel, L.mainZ), { gear = true })
	else
		components.NoseGear = Kit.comp("ForwardFuselage", massOf("NoseGear"), 6, 17, P(0, gY + noseWheel, L.noseZ), { gear = true })
		components.LeftMainGear = Kit.comp(if L.mainOnWing then "LeftWing" else "Fuselage", massOf("LeftMainGear"), 6, 19, P(-L.trackX, gY + wheel, L.mainZ), { gear = true })
		components.RightMainGear = Kit.comp(if L.mainOnWing then "RightWing" else "Fuselage", massOf("RightMainGear"), 6, 19, P(L.trackX, gY + wheel, L.mainZ), { gear = true })
	end
	for _, e in L.engines do
		components[e.name] = Kit.comp(e.parent, massOf(e.name), 5, 18, shift(e.pos, L))
	end
	-- materials: how hard a hit each part takes (Hangar.MATERIALS), and how it breaks in
	-- a crash (Crash.profile: toughness, softness and brittleness)
	for name, c in components do
		local mat = materialOf(d, name)
		if groupOf(name) and mat.id ~= "aluminium" then
			c.impactThreshold *= mat.strength
			c.impactDestroy *= mat.strength
			c.crash = { toughness = mat.strength, softness = mat.dent, brittleness = mat.brittle }
			c.material = mat.id
		end
	end

	-- hull points (the belly line, the wing tips, the tail and low engines) -----------
	local tipY = (L.wingAt(L.rootX + L.halfSpan))
	local hullPoints = {
		{ 0, -R * 0.97, L.noseLen * 0.8, "ForwardFuselage" },
		{ 0, -R * 0.97, L.cabinStart + L.barrel / 2, "Fuselage" },
		{ 0, -R * 0.8, L.cabinEnd + L.tailLen * 0.3, "AftFuselage" },
		{ 0, L.upsweep - R * 0.35, L.tailEnd - 0.2 * R, "AftFuselage" },
		{ -(L.rootX + L.halfSpan), tipY, L.rootLEz + L.halfSpan * L.tanSweep + L.ct * 0.5, "LeftWing" },
		{ L.rootX + L.halfSpan, tipY, L.rootLEz + L.halfSpan * L.tanSweep + L.ct * 0.5, "RightWing" },
	}
	for i, hp in hullPoints do
		local p = P(hp[1], hp[2], hp[3])
		hullPoints[i] = { p[1], p[2], p[3], hp[4] }
	end
	if fl then
		-- float bottoms (planing surfaces) and bows: they ride on the water
		local len = fl.z1 - fl.z0
		for _, sx in { -1, 1 } do
			local comp = if sx < 0 then "LeftFloat" else "RightFloat"
			for _, f in { 0.25, 0.75 } do
				local p = P(sx * fl.x, fl.bottom, fl.z0 + f * len)
				table.insert(hullPoints, { p[1], p[2], p[3], comp, "float" })
			end
			local b = P(sx * fl.x, fl.bottom + 0.6 * fl.hh, fl.z0 + 0.06 * len)
			table.insert(hullPoints, { b[1], b[2], b[3], comp, "float" })
		end
	end
	for _, e in L.engines do
		if L.engineVisual == "turbofan" or L.engineVisual == "turboprop" then
			local p = shift(e.pos, L)
			table.insert(hullPoints, { p[1], p[2] - L.nacR, p[3], e.name })
		end
	end
	-- the bottoms of the extra fuel tanks touch first in a belly or wing-tip landing
	if L.bellyTank then
		local b = L.bellyTank
		for _, f in { -0.3, 0.3 } do
			local p = P(0, b.y - b.r, b.z + f * b.len)
			table.insert(hullPoints, { p[1], p[2], p[3], "Fuselage" })
		end
	end
	if L.tipTank then
		local t = L.tipTank
		for _, sx in { -1, 1 } do
			local p = P(sx * t.x, t.y - t.r, t.z)
			table.insert(hullPoints, { p[1], p[2], p[3], if sx < 0 then "LeftWing" else "RightWing" })
		end
	end

	-- cockpit eye and seat --------------------------------------------------------------
	local eye
	local canopyGeo: any = false
	if d.nose == "canopy" or d.nose == "fighter" or d.nose == "tandem" then
		local z0 = L.noseLen - (if d.nose == "fighter" then 1.4 * R else 0.2 * R)
		local len = if d.nose == "fighter" then 3.9 * R elseif d.nose == "tandem" then 5.2 * R else 3.3 * R
		local cy = 0.76 * R
		local front = if d.nose == "tandem" then 0.3 else 0.42
		eye = { 0, 1.1 * R + 0.05, z0 + len * front }
		canopyGeo = {
			z0 = z0 - L.cz, z1 = z0 + len - L.cz, y = cy - L.cy, halfWidth = 0.74 * R, height = 0.8 * R,
			frames = { z0 + len * (if d.nose == "tandem" then 0.2 else 0.3) - L.cz }, frameColor = { 40, 44, 50 },
			pilots = { P(0, 1.1 * R + 0.05, z0 + len * front) },
		}
		if d.nose == "tandem" then
			-- the back seat, under its own frame bow
			table.insert(canopyGeo.frames, z0 + len * 0.52 - L.cz)
			table.insert(canopyGeo.pilots, P(0, 1.1 * R + 0.05, z0 + len * 0.7))
		end
		-- the pilot's head should sit inside the bubble: no taller than the canopy
		eye[2] = min(eye[2], cy + 0.8 * R * 0.75)
	elseif d.nose == "airliner" then
		eye = { -0.28 * R, 0.43 * R, L.noseLen * 0.62 }
	else
		eye = { -min(0.3, 0.35 * R), 0.45 * R, L.noseLen + 0.9 * R }
	end
	local eyeB = P(eye[1], eye[2], eye[3])
	local seat = P(eye[1], eye[2] - 0.78, eye[3] + 0.15)

	-- geometry --------------------------------------------------------------------------
	local base = colourOf(d, "Fuselage")
	local function rgbOr(slot: string): { number }
		return colourOf(d, slot)
	end
	local zOff = -L.cz
	local fus: any = {
		radius = R,
		noseZ = zOff, cabinStartZ = L.cabinStart + zOff,
		forwardSplitZ = L.cabinStart + L.barrel / 3 + zOff, aftSplitZ = L.cabinStart + L.barrel * 2 / 3 + zOff,
		cabinEndZ = L.cabinEnd + zOff, tailEndZ = L.tailEnd + zOff,
		tailUpsweep = L.upsweep, noseDrop = if d.nose == "fighter" then 0 else 0.12 * R,
		tailTipFraction = if tailJet then (if nEng == 2 then 0.85 else 0.62) else 0.25,
		windowRows = {}, doors = {}, apu = false, bellyFairing = false,
	}
	if d.nose == "airliner" then
		if R >= 1 then
			fus.windowRows = { 0.3 * R }
			fus.windowPitch = 0.53
		end
		fus.windscreen = nil -- the builder's default: panes from the cockpit eye
	elseif d.nose == "cabin" then
		fus.windscreen = { yLow = 0.3 * R, yHigh = 0.86 * R, panes = { 2, 34, 64 } }
		local wz = L.cabinStart + zOff
		local n = max(1, min(4, floor(L.barrel / (1.6 * R))))
		local wins = {}
		for k = 0, n - 1 do
			local a = wz - 0.2 * R + k * 1.6 * R
			table.insert(wins, { a, a + 1.2 * R, 0.08 * R, 0.5 * R })
		end
		fus.cabin = { sideWindows = wins }
	else
		fus.windscreen = false
		fus.canopy = canopyGeo
		if d.nose == "fighter" then
			fus.noseColor = { 60, 64, 70 }
			fus.pitot = 0.5 * R / 0.72
		end
	end
	if (d.engine == "jet" or d.engine == "ramjet") and d.nose == "fighter" then
		fus.intakes = { { x = R, y = 0, z0 = L.cabinStart + zOff, z1 = L.cabinStart + L.barrel * 0.6 + zOff, w = 0.6 * R, h = 1.0 * R } }
	end

	local wingGeo: any = {
		mount = d.wingMount,
		rootLE = P(L.rootX, L.mountY, L.rootLEz),
		rootChord = L.cr, tipChord = L.ct, span = L.halfSpan,
		sweepDeg = w.sweepDeg, dihedralDeg = L.dihedral,
		rootThickness = tc * L.cr, tipThickness = max(0.05, tc * L.ct * 1.1),
		aileronStart = if w.family == "delta" then 0.45 else 0.62, flapEnd = if w.family == "delta" then 0.42 else 0.58,
		controlChord = 0.26, spoilers = (w.family == "swept" and R >= 1.5) or has(d, "airbrakes"),
		wingletHeight = if (w.family == "swept" and R >= 1.5) or has(d, "winglets") then 0.12 * L.halfSpan else 0,
		segments = if L.halfSpan > 8 then 4 else nil,
	}
	-- struts hold up the high wing of a light plane
	if L.upper then
		local u = L.upper
		wingGeo.upper = {
			rootLE = P(u.x0, u.y, u.z), rootChord = L.cr, tipChord = L.ct, span = u.span,
			sweepDeg = w.sweepDeg, dihedralDeg = 0, thickness = tc * L.cr, strutAt = 0.78,
		}
	elseif d.wingMount == "high" and (d.wing == "straight" or d.wing == "tapered" or d.wing == "glider" or d.wing == "forward" or d.wing == "elliptical") and R < 1.2 then
		wingGeo.strut = { at = 0.55, base = { R * 0.75, -0.75 * R - L.cy, L.rootLEz + L.cr * 0.45 - L.cz }, diameter = 0.07 + 0.02 * R }
	end
	if L.strake then
		wingGeo.strake = { x = L.strake.x, z0 = L.strake.z0 - L.cz, reach = L.strake.reach }
	end

	local engGeo: any
	local v = L.engineVisual
	if v == "piston" then
		local blades = es.blades
		engGeo = { kind = "piston", spinnerRadius = clamp(0.16 * es.propRadius / 0.85, 0.14, 0.32), spinnerLength = clamp(0.3 * es.propRadius, 0.25, 0.6), propRadius = es.propRadius, blades = blades, exhaustZ = 1.0 * R / 0.6, spinnerColor = rgbOr(engines[1].name) }
		if engDef.radial then
			-- a ring of cylinders behind the propeller, in a short cowling ring
			engGeo.radialCylinders = 9
			engGeo.bladeChord = clamp(0.14 * es.propRadius, 0.15, 0.28)
		end
	elseif v == "turboprop" then
		engGeo = { kind = "turboprop", length = L.nacLen, radius = L.nacR, propRadius = es.propRadius, blades = es.blades }
	elseif v == "turbofan" then
		engGeo = { kind = "turbofan", length = es.length, radius = es.radius, mount = if d.engineMount == "rear" then "fuselage" else "wing", ringSegments = if nEng >= 4 then 10 else 12, fanBlades = if d.engine == "pulsejet" then 0 elseif d.engine == "turbojet" then 8 elseif nEng >= 4 then 10 else 14 }
	elseif v == "jet" then
		engGeo = { kind = "jet", nozzleRadius = es.nozzle, flameLength = es.nozzle * 9 }
	else
		engGeo = { kind = "rocket", nozzleRadius = es.nozzle, chambers = es.chambers, flameLength = es.nozzle * 12 }
	end

	local hstabGeo = {
		rootLE = shift(L.hRootLE, L), rootChord = L.hRoot, tipChord = L.hTip, span = L.hHalf,
		sweepDeg = L.hSweep, dihedralDeg = if d.tail == "ttail" or d.tail == "cross" or d.tail == "htail" then 0 elseif d.wingMount == "low" and R >= 1 then 5 else 0,
		thickness = clamp(0.1 * L.hRoot, 0.06, 0.4), controlChord = 0.35,
	}
	local vstabGeo: any = {
		rootLE = shift(L.vRootLE, L), rootChord = L.vRoot, tipChord = L.vTip, height = L.hv,
		sweepDeg = L.vSweep, thickness = clamp(0.1 * L.vRoot, 0.06, 0.4), controlChord = 0.33,
	}
	if d.tail == "twin" then
		vstabGeo.count = 2
		vstabGeo.spacing = R * 1.3
		vstabGeo.cantDeg = 15
	elseif d.tail == "htail" then
		vstabGeo.count = 2
		vstabGeo.spacing = L.finSpacing
		vstabGeo.cantDeg = 0
	elseif d.tail == "triple" then
		vstabGeo.count = 3
		vstabGeo.spacing = L.finSpacing
		vstabGeo.cantDeg = 0
	end

	-- paint: the base livery from the middle body, wings, fin and tailplane; every other
	-- part's own colour goes in `paint`, which the builder applies part by part
	local paint = {}
	for _, slot in Hangar.paintSlots(d) do
		if slot ~= "Stripe" and slot ~= "Logo" then
			paint[slot] = colourOf(d, slot)
		end
	end
	local livery = {
		body = base, belly = base,
		stripe = colourOf(d, "Stripe"), accent = colourOf(d, "Logo"),
		tail = colourOf(d, "VerticalStab"), hstab = colourOf(d, "HorizontalStab"),
		wing = colourOf(d, "LeftWing"), engine = colourOf(d, engines[1].name),
		code = string.upper(d.name):sub(1, 8),
	}

	local difficulty = 1
	if vref > 95 or agile then
		difficulty = 2
	end
	if vref > 125 or mass > 60000 then
		difficulty = 3
	end
	if vref > 150 or d.engine == "rocket" then
		difficulty = 4
	end

	-- materials: the look of each part's panels (aluminium keeps the plain painted finish)
	local looks = {}
	for name in components do
		local mat = materialOf(d, name)
		if groupOf(name) and mat.id ~= "aluminium" then
			looks[name] = { material = mat.look.material, reflectance = mat.look.reflectance }
		end
	end
	-- extras: the parts they add to the model
	local extras = {}
	if L.tipTank then
		local t = L.tipTank
		for _, sx in { -1, 1 } do
			local comp = if sx < 0 then "LeftWing" else "RightWing"
			table.insert(extras, { component = comp, name = "TipTank", shape = "ellipsoid", pos = P(sx * t.x, t.y, t.z), size = { t.r, t.r, t.len / 2 }, color = colourOf(d, comp), hull = true })
		end
	end
	if L.bellyTank then
		local b = L.bellyTank
		table.insert(extras, { component = "Fuselage", name = "BellyTank", shape = "ellipsoid", pos = P(0, b.y, b.z), size = { b.r, b.r, b.len / 2 }, color = colourOf(d, "Fuselage"), hull = true })
		local top, bottom = -0.9 * R, b.y + 0.8 * b.r
		table.insert(extras, { component = "Fuselage", name = "TankPylon", shape = "block", pos = P(0, (top + bottom) / 2, b.z), size = { max(0.08, 0.25 * b.r), top - bottom, 0.45 * b.len }, color = colourOf(d, "Fuselage") })
	end
	if L.canard then
		local c = L.canard
		local tanS = math.tan(rad(c.sweepDeg))
		for _, sx in { -1, 1 } do
			local x = c.rootX + c.span / 2
			table.insert(extras, {
				component = "ForwardFuselage", name = "Canard", shape = "block",
				pos = P(sx * x, c.y, c.z + c.chord / 2 + (c.span / 2) * tanS),
				size = { c.span / math.cos(rad(c.sweepDeg)), max(0.05, 0.08 * c.chord), c.chord },
				rot = { 0, -sx * c.sweepDeg, 0 }, color = colourOf(d, "ForwardFuselage"), hull = true,
			})
		end
	end

	local airframeG = clamp(sqrt(min(materialOf(d, "Fuselage").strength, materialOf(d, "LeftWing").strength)), 0.7, 1.3)

	local cockpit: any
	if d.nose == "cabin" then
		cockpit = { style = "cabin", halfWidth = clamp(0.85 * R, 0.5, 1.6), seats = 2, panel = "gauges", screens = 6, panelDistance = 0.95 }
	elseif d.nose == "airliner" then
		cockpit = { style = "airliner", seats = 2, panel = if R >= 1.5 then "screens" else "gauges", screens = 6 }
	else
		cockpit = { style = "canopy", panel = "gauges", screens = 6, halfWidth = 0.66 * R, panelDistance = 0.75, hud = d.nose == "fighter" }
	end

	local cfg: any = {
		id = id or "custom",
		displayName = d.name,
		class = "Built in the hangar",
		description = Hangar.describe(d),
		unlocked = true,
		custom = true,
		design = d,
		seats = if has(d, "longrange") then max(1, floor(seatsFor(d, L) * 0.7)) else seatsFor(d, L),
		difficulty = difficulty,
		minRunwayM = clamp(floor((perf.vLof ^ 2) / (2 * G * max(0.08, perf.twr * 0.6 - 0.03)) * 1.3 / 50 + 1) * 50, 300, 3400),
		handling = handling,
		soundProfile = soundProfile,
		assist = if agile then { easyBankDeg = 60, easyPitchUpDeg = 30, easyPitchDownDeg = -20, easyPitchRateDeg = 10, easyRollLead = 0.4, aerobatic = true } else nil,
		mass = mass,
		inertia = { roll = L.inertia.roll, pitch = L.inertia.pitch, yaw = L.inertia.yaw },
		fuel = { capacity = L.capacity, initial = L.fuelInitial },
		speeds = {
			rotate = rotate, v2 = rotate + max(8, floor(rotate * 0.1)), approach = vref + 8, vref = vref,
			cruise = cruise, vmo = vmo,
			flapLimits = { 999, max(vref + 40, floor(cruise * 0.85)), max(vref + 30, floor(cruise * 0.75)), vref + 25, vref + 20 },
			gearLimit = if retract then max(vref + 60, floor(cruise * 0.8)) else 999,
		},
		aero = {
			wingSpan = L.span,
			wingArea = L.S,
			meanChord = L.cbar,
			panels = panels,
			bodyDrag = bodyDrag,
			bodyDragPos = { 0, 0, (L.length * 0.4) - L.cz },
			gearDragArea = 0.006 * L.S + 0.04,
			extraDamping = { roll = 0.0003 * I.roll, pitch = 0.0007 * I.pitch, yaw = 0.0006 * I.yaw },
			-- (jets get an all-moving tailplane: much more pitch power)
			elevator = { maxDeflection = rad(25), clPerRad = if tailJet then 3.4 else 2.4 },
			aileron = { maxDeflection = rad(20), clPerRad = if d.wing == "glider" then 0.4 elseif d.wing == "delta" then 0.5 else 0.45 },
			rudder = { maxDeflection = rad(28), clPerRad = 1.4 },
			trim = { maxDeflection = rad(12) },
			flaps = ctlFlaps,
			-- (air brakes: big panels that spoil lift and add a lot of drag)
			speedbrake = if has(d, "airbrakes") then { dCl = -0.1, dCd = 0.09 } else { dCl = 0, dCd = 0.03 },
			groundEffect = true,
			waveDrag = if w.maxMach > 1 or d.engine == "jet" or d.engine == "rocket" or d.engine == "ramjet" then { mcrit = min(0.95, w.maxMach), peak = 0.014 } else nil,
		},
		engines = engines,
		water = if fl then { restDepth = 0.3, keelDrag = 0.03, sideDrag = 1.2, heaveDamping = 0.8, humpSpeed = 9, safeSink = 2.5, linearDamping = if mass > 15000 then 0.6 else nil } else nil,
		gear = {
			fixed = not retract,
			retractTime = if retract then (if mass > 20000 then 8 else 4) else 1,
			units = gearUnits,
			friction = { rolling = 0.022, brake = 0.5, lateral = 0.8 },
		},
		components = components,
		gearLimits = { sinkDegrade = 3.3, sinkFail = 4.8, sinkDetach = 6.5, sideSpeedFail = 7 },
		-- (a strong airframe takes harder pulls: the weaker of the body and the wings counts)
		gLimit = (if agile then 7.5 elseif mass < 6000 then 3.8 else 2.8) * airframeG,
		-- the body's material: how hard a crash it takes before it wrecks or breaks up
		crashStrength = materialOf(d, "Fuselage").strength,
		hullPoints = hullPoints,
		cameras = {
			cockpit = eyeB,
			chaseDistance = clamp(L.length * 1.5 + L.span * 0.3, 12, 90),
			chaseHeight = clamp(L.length * 0.3, 3, 16),
		},
		geometry = {
			fuselage = fus,
			wing = wingGeo,
			engine = engGeo,
			hstab = hstabGeo,
			vstab = vstabGeo,
			cockpit = cockpit,
			seat = seat,
			livery = livery,
			paint = paint,
			materials = looks,
			extras = extras,
			floats = if fl then {
				x = fl.x, y = fl.y - L.cy, z0 = fl.z0 - L.cz, z1 = fl.z1 - L.cz, halfWidth = fl.hw, halfHeight = fl.hh,
				struts = {
					{ z = fl.z0 + (fl.z1 - fl.z0) * 0.3 - L.cz, x = 0.5 * R, y = -0.85 * R - L.cy },
					{ z = fl.z0 + (fl.z1 - fl.z0) * 0.62 - L.cz, x = 0.5 * R, y = -0.85 * R - L.cy },
				},
				color = colourOf(d, "Floats"),
			} else nil,
		},
	}
	return cfg
end

-- One line for the menu's aircraft card.
function Hangar.describe(d: any): string
	local eng = byId(Hangar.ENGINES, d.engine)
	local wing = byId(Hangar.WINGS, d.wing)
	local count = ({ "one", "two", "three", "four", "five", "six" })[d.engineCount] or tostring(d.engineCount)
	local body = materialOf(d, "Fuselage")
	local built = if body.id == "aluminium" then "" else " " .. body.label .. " body."
	return string.format("Your own design: %s wing, %s %s engine%s.%s Built in the hangar.", string.lower(wing.label), count, string.lower(eng.label), if d.engineCount == 1 then "" else "s", built)
end

-- Numbers for the hangar's stats panel (and the tests). Speeds in knots.
function Hangar.stats(rawDesign: any): any
	local d = Hangar.sanitize(rawDesign)
	local cfg = Hangar.toConfig(d, "preview")
	local L = layout(d)
	local zNp, margin = balance(L)
	local thrust = 0
	for _, e in cfg.engines do
		thrust += e.maxThrust
	end
	local reheat = if d.engine == "jet" then 1.45 else 1
	-- (at take-off: a ramjet only has its turbojet core)
	local twr = thrust * reheat * Hangar.staticPush(L.engDef) / (cfg.mass * G)
	local verdict, good
	if margin < 0.0 then
		verdict, good = "Tail-heavy: it will flip over! Move the wing back.", false
	elseif margin < 0.2 then
		verdict, good = "A bit tail-heavy: twitchy. Move the wing back a little.", false
	elseif margin > 0.85 then
		verdict, good = "Very nose-heavy: hard to lift the nose. Move the wing forward.", false
	elseif margin > 0.65 then
		verdict, good = "Nose-heavy but safe. Move the wing forward a little for lighter controls.", true
	else
		verdict, good = "Well balanced.", true
	end
	local power
	if twr < 0.15 then
		power = "Not enough power to take off! Add engines or a bigger engine."
	elseif twr < 0.22 then
		power = "Low power: needs a long runway."
	elseif twr > 1.0 then
		power = "More push than weight: it can climb straight up!"
	else
		power = "Plenty of power."
	end
	return {
		mass = cfg.mass,
		thrustKn = thrust * reheat / 1000,
		twr = twr,
		spanM = cfg.aero.wingSpan,
		lengthM = L.length,
		wingArea = cfg.aero.wingArea,
		rotateKt = cfg.speeds.rotate,
		vrefKt = cfg.speeds.vref,
		cruiseKt = cfg.speeds.cruise,
		topKt = cfg.speeds.vmo,
		runwayM = cfg.minRunwayM,
		margin = margin,
		balanceText = verdict,
		balanceGood = good,
		powerText = power,
		canFly = twr >= 0.15 and margin >= 0.0,
		fuelKg = cfg.fuel.capacity,
		strength = materialOf(d, "Fuselage").strength,
		gLimit = cfg.gLimit,
		-- marker positions, body metres: centre of mass is the origin; centre of lift
		com = { 0, 0, 0 },
		col = { 0, L.mountY - L.cy, zNp - L.cz },
		seats = cfg.seats,
	}
end

-- Static margin (in wing chords) the auto-balance aims for. The flight model's tail is
-- an efficient one (no fuselage upset), so the fleet's hand-made planes all sit near 0.5
-- with the wing's own lift just behind the centre of mass; built planes match them.
Hangar.TARGET_MARGIN = 0.45

-- Slide the wing to where the plane balances nicely (KSP-style "line up the CoM and
-- CoL"). Moving the wing moves its mass too, so search the slider.
function Hangar.autoBalance(rawDesign: any): any
	local d = Hangar.sanitize(rawDesign)
	local best, bestErr = d.wingPos, math.huge
	for i = 0, 100 do
		local t = table.clone(d)
		t.wingPos = i / 100
		local L = layout(t)
		local _, margin = balance(L)
		local err = math.abs(margin - Hangar.TARGET_MARGIN)
		if err < bestErr then
			best, bestErr = t.wingPos, err
		end
	end
	d.wingPos = best
	return d
end

-- Registry id for a player's design (one per save, so an old one still flying keeps
-- its config while a new one is registered next to it).
function Hangar.idFor(userId: number, rev: number): string
	return string.format("%s%d_%d", Hangar.ID_PREFIX, userId, rev)
end

function Hangar.isCustomId(id: any): boolean
	return type(id) == "string" and id:sub(1, #Hangar.ID_PREFIX) == Hangar.ID_PREFIX
end

function Hangar.ownerOf(id: string): number?
	local uid = id:match("^" .. Hangar.ID_PREFIX .. "(%-?%d+)_%d+$")
	return if uid then tonumber(uid) else nil
end

return Hangar
