--!strict
-- Rockets: the parts catalogue, design checks, stage maths (delta-v, thrust-to-weight),
-- and the flight physics. Pure: no Roblox APIs, so the offline tests fly the same code.
--
-- The planet is a small one (radius 600 km, normal gravity at the surface), so a
-- two-stage rocket can reach orbit in a few minutes. Flight happens in the plane of the
-- launch: positions are (x, y) in metres from the planet's centre. The launch pad is at
-- (0, R + pad height), straight "up" is +y there, and downrange is +x.
--
-- A design is a list of part ids from the top of the rocket to the bottom. Decouplers
-- split it into sections; the lowest section fires first and drops away when you stage.
-- Fins and side boosters are attached around the part above them in the list.

local Rocket = {}

Rocket.PLANET_RADIUS = 600000 -- m
Rocket.G0 = 9.80665
Rocket.MU = Rocket.G0 * Rocket.PLANET_RADIUS * Rocket.PLANET_RADIUS
Rocket.SCALE_HEIGHT = 5000 -- m: air density halves about every 3.5 km
Rocket.ATMO_TOP = 35000 -- m: no air above this (an orbit must stay above it)
Rocket.SPACE_LINE = 30000 -- m: "you are in space"
Rocket.MAX_PARTS = 30
Rocket.WORLD_TOP = 12000 -- m: above this the game shows the planet from space
Rocket.WORLD_RANGE = 25000 -- m: or this far downrange
Rocket.CRASH_SPEED = 12 -- m/s: touching ground faster than this breaks the rocket
Rocket.WATER_CRASH_SPEED = 16 -- m/s: water is a little softer
Rocket.CHUTE_MAX_SPEED = 450 -- m/s: an armed parachute opens below this speed (a small
-- drogue first; the main canopy fills as the rocket slows below 150 m/s)...
Rocket.CHUTE_MAX_ALT = 12000 -- m: ...and below this height
Rocket.WARPS = { 1, 2, 5, 10, 25, 50 }

Rocket.DIAMETERS = { S = 1.25, L = 2.5 } -- m

-- The launch site: an island off the south coast, east of Harbor City. Rockets fly
-- downrange toward the south (+Z), out over the open sea. Studs.
Rocket.SITE = {
	x = -20000,
	z = 11000,
	ground = 8, -- top of the island's concrete
	padTop = 24, -- top of the launch pad, where the rocket stands
	dirX = 0, -- downrange direction (unit, horizontal)
	dirZ = 1,
	spaceY = 60000, -- where the rocket is shown while the game draws the planet from space
}

export type PartDef = {
	id: string,
	name: string,
	category: string,
	size: string, -- "S" | "L"
	height: number, -- m in the stack (0 for parts attached around the one above)
	dry: number, -- kg
	fuel: number, -- kg
	thrust: number, -- N in vacuum
	ispVac: number,
	ispSL: number,
	solid: boolean, -- burns until empty once lit, ignores the throttle
	attach: boolean, -- fins and side boosters: radial, not stacked
	wheel: number, -- N m of reaction-wheel torque
	chute: number, -- m^2 of drag area when open
	crew: number,
	command: boolean,
	nose: boolean, -- pointy top: less drag
	decoupler: boolean,
	fins: boolean,
	adapter: boolean, -- narrow on top, wide at the bottom
	spike: boolean, -- an aerospike: a spike instead of a bell
	boosterCount: number, -- side boosters: how many around the part above
	finScale: number, -- fins: their size (1 = the small set)
	desc: string,
}

local function def(t: any): PartDef
	t.height = t.height or 0
	t.dry = t.dry or 0
	t.fuel = t.fuel or 0
	t.thrust = t.thrust or 0
	t.ispVac = t.ispVac or 0
	t.ispSL = t.ispSL or 0
	t.solid = t.solid == true
	t.attach = t.attach == true
	t.wheel = t.wheel or 0
	t.chute = t.chute or 0
	t.crew = t.crew or 0
	t.command = t.command == true
	t.nose = t.nose == true
	t.decoupler = t.decoupler == true
	t.fins = t.fins == true
	t.adapter = t.adapter == true
	t.spike = t.spike == true
	t.boosterCount = t.boosterCount or (if t.attach and t.solid then 2 else 0)
	t.finScale = t.finScale or 1
	return t :: PartDef
end

Rocket.CATEGORIES = {
	{ id = "command", name = "Command" },
	{ id = "nose", name = "Nose & chutes" },
	{ id = "tank", name = "Fuel tanks" },
	{ id = "engine", name = "Engines" },
	{ id = "booster", name = "Boosters" },
	{ id = "structure", name = "Decouplers & fins" },
}

Rocket.PARTS = {
	-- command: every rocket needs exactly one
	def({ id = "pod", name = "Pod (1 seat)", category = "command", size = "S", height = 1.4, dry = 900, wheel = 15000, crew = 1, command = true,
		desc = "A small crew pod for one astronaut. Put a parachute on top to land." }),
	def({ id = "capsule", name = "Capsule (3 seats)", category = "command", size = "L", height = 2.4, dry = 3000, wheel = 40000, crew = 3, command = true,
		desc = "A big crew capsule. Heavy, so it needs a big rocket and the large parachute." }),
	def({ id = "probe", name = "Probe core", category = "command", size = "S", height = 0.6, dry = 150, wheel = 6000, command = true,
		desc = "A light robot brain with no crew. Great for small, fast rockets." }),
	-- nose cones and parachutes
	def({ id = "nose_s", name = "Nose cone (small)", category = "nose", size = "S", height = 1.2, dry = 60, nose = true,
		desc = "A pointy top: less air drag." }),
	def({ id = "nose_l", name = "Nose cone (large)", category = "nose", size = "L", height = 2.0, dry = 200, nose = true,
		desc = "A pointy top for wide rockets." }),
	def({ id = "chute_s", name = "Parachute (small)", category = "nose", size = "S", height = 0.4, dry = 100, chute = 220, nose = true,
		desc = "Lands about 1 tonne gently. Once armed it opens by itself below 12 km." }),
	def({ id = "chute_l", name = "Parachute (large)", category = "nose", size = "L", height = 0.6, dry = 300, chute = 760, nose = true,
		desc = "Lands about 3.5 tonnes gently." }),
	-- fuel tanks
	def({ id = "tank_s_short", name = "Small tank (short)", category = "tank", size = "S", height = 1.0, dry = 120, fuel = 1000, desc = "1 tonne of fuel." }),
	def({ id = "tank_s", name = "Small tank", category = "tank", size = "S", height = 2.0, dry = 240, fuel = 2000, desc = "2 tonnes of fuel." }),
	def({ id = "tank_s_long", name = "Small tank (long)", category = "tank", size = "S", height = 4.0, dry = 480, fuel = 4000, desc = "4 tonnes of fuel." }),
	def({ id = "tank_l", name = "Large tank", category = "tank", size = "L", height = 2.0, dry = 900, fuel = 8000, desc = "8 tonnes of fuel." }),
	def({ id = "tank_l_long", name = "Large tank (long)", category = "tank", size = "L", height = 4.0, dry = 1800, fuel = 16000, desc = "16 tonnes of fuel." }),
	def({ id = "tank_l_xl", name = "Large tank (huge)", category = "tank", size = "L", height = 8.0, dry = 3600, fuel = 32000, desc = "32 tonnes of fuel." }),
	def({ id = "tank_s_xl", name = "Small tank (huge)", category = "tank", size = "S", height = 6.0, dry = 720, fuel = 6000, desc = "6 tonnes of fuel in a tall, thin tank." }),
	def({ id = "tank_l_mega", name = "Large tank (mega)", category = "tank", size = "L", height = 12.0, dry = 5400, fuel = 48000, desc = "48 tonnes of fuel, for giant first stages." }),
	def({ id = "tank_adapter", name = "Adapter tank", category = "tank", size = "L", height = 2.0, dry = 500, fuel = 4000, adapter = true,
		desc = "Narrow on top, wide at the bottom: joins a narrow stage to a wide one, with 4 tonnes of fuel inside." }),
	-- liquid engines: burn the fuel in the tanks of their own section
	def({ id = "eng_tiny", name = "Nudge 8 thruster", category = "engine", size = "S", height = 0.5, dry = 60, thrust = 8000, ispVac = 315, ispSL = 200,
		desc = "Tiny and efficient. For probes already in space." }),
	def({ id = "eng_vac", name = "Void 60 vacuum engine", category = "engine", size = "S", height = 1.2, dry = 500, thrust = 60000, ispVac = 345, ispSL = 120,
		desc = "Very efficient in space, weak in thick air. The best upper stage." }),
	def({ id = "eng_s", name = "Climber 130 engine", category = "engine", size = "S", height = 1.5, dry = 1100, thrust = 130000, ispVac = 300, ispSL = 270,
		desc = "A strong small engine that works well at launch." }),
	def({ id = "eng_l", name = "Thunder 450 engine", category = "engine", size = "L", height = 2.4, dry = 3600, thrust = 450000, ispVac = 305, ispSL = 280,
		desc = "A big first-stage engine." }),
	def({ id = "eng_l_big", name = "Colossus 1300 engine", category = "engine", size = "L", height = 3.2, dry = 7000, thrust = 1300000, ispVac = 300, ispSL = 280,
		desc = "Huge thrust for giant rockets." }),
	def({ id = "eng_spike", name = "Spike 200 aerospike", category = "engine", size = "S", height = 1.4, dry = 1500, thrust = 200000, ispVac = 325, ispSL = 300, spike = true,
		desc = "A spike instead of a bell: almost as good in thick air as in space. Great for one-stage rockets." }),
	def({ id = "eng_nuke", name = "Atom 70 nuclear engine", category = "engine", size = "S", height = 2.4, dry = 3000, thrust = 70000, ispVac = 800, ispSL = 190,
		desc = "Heavy and weak in the air, but it sips fuel in space: enormous range for an upper stage." }),
	def({ id = "eng_l_vac", name = "Abyss 250 vacuum engine", category = "engine", size = "L", height = 2.6, dry = 2200, thrust = 250000, ispVac = 360, ispSL = 110,
		desc = "A big upper-stage engine with a huge bell. Very efficient in space, poor at launch." }),
	-- solid boosters: light once and burn to the end
	def({ id = "srb", name = "Solid booster", category = "booster", size = "S", height = 6.0, dry = 1200, fuel = 9000, thrust = 200000, ispVac = 240, ispSL = 220, solid = true,
		desc = "Fuel and engine in one. Can't be throttled or stopped once lit." }),
	def({ id = "boosters", name = "Side boosters (pair)", category = "booster", size = "S", dry = 2400, fuel = 18000, thrust = 400000, ispVac = 240, ispSL = 220, solid = true, attach = true,
		desc = "Two solid boosters strapped to the side of the part above. They fire at launch and drop off when empty." }),
	def({ id = "boosters4", name = "Side boosters (four)", category = "booster", size = "S", dry = 4800, fuel = 36000, thrust = 800000, ispVac = 240, ispSL = 220, solid = true, attach = true, boosterCount = 4,
		desc = "Four solid boosters around the part above. They fire at launch and drop off when empty." }),
	def({ id = "srb_l", name = "Big solid booster", category = "booster", size = "L", height = 10.0, dry = 4500, fuel = 36000, thrust = 900000, ispVac = 250, ispSL = 230, solid = true,
		desc = "A giant solid booster: wide, tall and enormously strong. Can't be throttled or stopped once lit." }),
	-- structure
	def({ id = "dec_s", name = "Decoupler (small)", category = "structure", size = "S", height = 0.3, dry = 50, decoupler = true,
		desc = "Splits the rocket into stages. Everything below it drops off when you stage." }),
	def({ id = "dec_l", name = "Decoupler (large)", category = "structure", size = "L", height = 0.4, dry = 150, decoupler = true,
		desc = "A decoupler for wide rockets." }),
	def({ id = "fins", name = "Fins (set of 4)", category = "structure", size = "S", dry = 120, fins = true, attach = true,
		desc = "Fitted around the part above. They keep the rocket pointing straight in the air." }),
	def({ id = "fins_l", name = "Big fins (set of 4)", category = "structure", size = "L", dry = 320, fins = true, attach = true, finScale = 1.7,
		desc = "Large fins for big rockets: they steer it straight more strongly than the small set." }),
}

-- What a part is built from. mass: x the part's structure (an engine is mostly engine,
-- so only part of it changes); strength: how fast a touchdown it survives when it is the
-- part that hits the ground. look: the Roblox material and shine of its painted panels.
Rocket.MATERIALS = {
	{ id = "aluminium", name = "Aluminium", mass = 1, strength = 1, look = { material = "SmoothPlastic", reflectance = 0 },
		desc = "The standard: light and strong enough." },
	{ id = "steel", name = "Stainless steel", mass = 1.6, strength = 1.6, look = { material = "Metal", reflectance = 0.25 },
		desc = "Heavy but very tough: survives a much harder landing. Shiny." },
	{ id = "titanium", name = "Titanium", mass = 1.15, strength = 1.4, look = { material = "Metal", reflectance = 0.12 },
		desc = "Strong and fairly light: survives a harder landing." },
	{ id = "carbon", name = "Carbon fibre", mass = 0.65, strength = 1.1, look = { material = "Fabric", reflectance = 0.05 },
		desc = "Very light, so more push for the same fuel. A little tougher than aluminium." },
}

local function materialShare(p: PartDef): number
	if p.thrust > 0 and not p.solid then
		return 0.3 -- (the engine itself: pumps, chamber and bell)
	elseif p.command then
		return 0.6 -- (seats, computers and the heat shield stay the same)
	elseif p.chute > 0 then
		return 0.4 -- (the canopy is cloth)
	end
	return 1
end

-- The material of part i of a design (its definition).
function Rocket.materialOf(design: any, i: number): any
	local m = design.materials and design.materials[i]
	return Rocket.MATERIALS[m or 1] or Rocket.MATERIALS[1]
end

-- Dry mass of part i of a design, with its material.
function Rocket.dryOf(design: any, i: number): number
	local p = Rocket.byId[design.parts[i]]
	local mat = Rocket.materialOf(design, i)
	return p.dry * (1 + (mat.mass - 1) * materialShare(p))
end

Rocket.byId = {} :: { [string]: PartDef }
for _, p in Rocket.PARTS do
	Rocket.byId[p.id] = p
end

-- Paint colours (RGB). A design can give each part one of these.
Rocket.COLORS = {
	{ name = "White", rgb = { 236, 238, 240 } },
	{ name = "Silver", rgb = { 170, 176, 184 } },
	{ name = "Black", rgb = { 36, 38, 44 } },
	{ name = "Orange", rgb = { 230, 120, 40 } },
	{ name = "Red", rgb = { 200, 40, 40 } },
	{ name = "Blue", rgb = { 40, 90, 200 } },
	{ name = "Yellow", rgb = { 240, 200, 50 } },
	{ name = "Green", rgb = { 60, 160, 80 } },
	{ name = "Purple", rgb = { 120, 70, 180 } },
	{ name = "Gold", rgb = { 212, 170, 70 } },
}

-- Ready-made rockets for the workshop.
Rocket.PRESETS = {
	{ id = "hopper", name = "Space Hopper", desc = "A small one-stage rocket. Goes up to space and falls back.",
		parts = { "chute_s", "pod", "dec_s", "tank_s", "eng_s", "fins" } },
	{ id = "orbiter", name = "Orbiter", desc = "Two stages: enough to reach orbit and come home.",
		parts = { "chute_s", "pod", "dec_s", "tank_s", "eng_vac", "dec_l", "tank_l", "eng_l", "fins" } },
	{ id = "heavy", name = "Heavy Lifter", desc = "Three crew, side boosters and three stages.",
		parts = { "chute_l", "capsule", "dec_l", "tank_l", "eng_s", "dec_l", "tank_l_xl", "boosters", "eng_l_big", "fins" } },
	{ id = "probe", name = "Speedy Probe", desc = "A light probe on a tall booster. Very fast, but no parachute.",
		parts = { "nose_s", "probe", "tank_s_short", "eng_tiny", "dec_s", "tank_s_long", "eng_s", "fins" } },
}

-- Design --------------------------------------------------------------------------

export type Design = { parts: { string }, colors: { number }, materials: { number }?, name: string? }

local function defaultColor(p: PartDef): number
	if p.category == "engine" then
		return 3 -- black bells
	elseif p.category == "booster" then
		return 1
	elseif p.decoupler then
		return 3
	elseif p.fins then
		return 5
	end
	return 1
end
Rocket.defaultColor = function(id: string): number
	local p = Rocket.byId[id]
	return if p then defaultColor(p) else 1
end

-- Turns anything a client sent into a clean design, or nil.
function Rocket.sanitize(raw: any): Design?
	if type(raw) ~= "table" then
		return nil
	end
	local partsIn = raw.parts
	if type(partsIn) ~= "table" then
		return nil
	end
	local parts, colors, materials = {}, {}, {}
	for i = 1, math.min(#partsIn, Rocket.MAX_PARTS) do
		local id = partsIn[i]
		if type(id) ~= "string" or not Rocket.byId[id] then
			return nil
		end
		table.insert(parts, id)
		local c = if type(raw.colors) == "table" then raw.colors[i] else nil
		if type(c) ~= "number" or c ~= c or c < 1 or c > #Rocket.COLORS then
			c = defaultColor(Rocket.byId[id])
		end
		table.insert(colors, math.floor(c))
		local m = if type(raw.materials) == "table" then raw.materials[i] else nil
		if type(m) ~= "number" or m ~= m or m < 1 or m > #Rocket.MATERIALS then
			m = 1
		end
		table.insert(materials, math.floor(m))
	end
	if #parts == 0 then
		return nil
	end
	local name = if type(raw.name) == "string" then string.sub(raw.name, 1, 24) else nil
	return { parts = parts, colors = colors, materials = materials, name = name }
end

function Rocket.fromPreset(id: string): Design?
	for _, p in Rocket.PRESETS do
		if p.id == id then
			local colors, materials = {}, {}
			for i, pid in p.parts do
				table.insert(colors, Rocket.defaultColor(pid))
				table.insert(materials, if p.materials then p.materials[i] or 1 else 1)
			end
			return { parts = table.clone(p.parts), colors = colors, materials = materials, name = p.name }
		end
	end
	return nil
end

-- Sections, from the top (1) to the bottom (n). A decoupler starts a new section and
-- falls away with it. Attached parts (fins, side boosters) belong to the part above.
-- Returns section[i] for every part and host[i] (stack index an attached part hangs on).
function Rocket.layout(design: Design): ({ number }, { number? }, number)
	local section, host = {}, {}
	local s, lastStack = 1, nil :: number?
	for i, id in design.parts do
		local p = Rocket.byId[id]
		if p.decoupler and lastStack ~= nil then
			s += 1
		end
		section[i] = s
		if p.attach then
			host[i] = lastStack
		else
			lastStack = i
		end
	end
	return section, host, s
end

local function isp(p: PartDef, pressure: number): number
	return p.ispVac + (p.ispSL - p.ispVac) * math.clamp(pressure, 0, 1)
end

-- Checks and numbers for the workshop: problems stop a launch, warnings don't.
function Rocket.analyze(design: Design)
	local problems, warnings = {}, {}
	local parts = design.parts
	local section, host, nSections = Rocket.layout(design)
	local commands, engines, chutes, crew = 0, 0, 0, 0
	local mass, height, fins = 0, 0, false
	for i, id in parts do
		local p = Rocket.byId[id]
		mass += Rocket.dryOf(design, i) + p.fuel
		height += p.height
		if p.command then
			commands += 1
			crew += p.crew
		end
		if p.thrust > 0 then
			engines += 1
		end
		if p.chute > 0 then
			chutes += 1
		end
		if p.fins then
			fins = true
		end
		if p.attach and host[i] == nil then
			table.insert(problems, p.name .. " must go below another part (it fits around it).")
		end
	end
	if commands == 0 then
		table.insert(problems, "Add a command part (pod, capsule or probe core) to control the rocket.")
	elseif commands > 1 then
		table.insert(problems, "Only one command part, please.")
	end
	if engines == 0 then
		table.insert(problems, "Add an engine or a solid booster.")
	end
	if #parts > 0 and Rocket.byId[parts[#parts]].decoupler then
		table.insert(problems, "A decoupler at the very bottom has nothing to drop. Remove it or add parts below.")
	end
	-- the command part's section stays to the end
	local commandSection = nil :: number?
	for i, id in parts do
		if Rocket.byId[id].command then
			commandSection = section[i]
		end
	end
	if commandSection and commandSection ~= 1 then
		table.insert(problems, "The command part must be in the top stage (above every decoupler).")
	end

	-- Stage by stage, bottom first.
	local stages = {}
	local totalDv = 0
	local launchTwr = 0
	for k = nSections, 1, -1 do
		local wet, fuelK, thrustVac, thrustSL, flowVac = 0, 0, 0, 0, 0
		for i, id in parts do
			if section[i] <= k then
				local p = Rocket.byId[id]
				wet += Rocket.dryOf(design, i) + p.fuel
				if section[i] == k then
					if p.fuel > 0 and (p.solid or p.thrust == 0) then
						fuelK += p.fuel
					end
					if p.thrust > 0 then
						thrustVac += p.thrust
						thrustSL += p.thrust * p.ispSL / p.ispVac
						flowVac += p.thrust / (p.ispVac * Rocket.G0)
					end
				end
			end
		end
		local liquidFuel = 0
		local hasLiquid = false
		for i, id in parts do
			local p = Rocket.byId[id]
			if section[i] == k then
				if p.thrust == 0 and p.fuel > 0 then
					liquidFuel += p.fuel
				end
				if p.thrust > 0 and not p.solid then
					hasLiquid = true
				end
			end
		end
		if not hasLiquid then
			fuelK -= liquidFuel -- tanks with no engine to feed are dead weight
		end
		local dry = wet - fuelK
		local ispEff = if flowVac > 0 then thrustVac / (flowVac * Rocket.G0) else 0
		local dv = if fuelK > 0 and thrustVac > 0 then ispEff * Rocket.G0 * math.log(wet / dry) else 0
		local twr = thrustSL / (wet * Rocket.G0)
		local twrVac = thrustVac / (wet * Rocket.G0)
		if k == nSections then
			launchTwr = twr
		end
		table.insert(stages, { section = k, wet = wet, dry = dry, dv = dv, twr = twr, twrVac = twrVac, thrust = thrustVac,
			burn = if flowVac > 0 then fuelK / flowVac else 0 })
		totalDv += dv
	end
	if engines > 0 and launchTwr < 1 then
		table.insert(problems, string.format("Too heavy to lift off: thrust is only %.2f times the weight. Add engines or boosters, or use less fuel.", launchTwr))
	elseif launchTwr > 0 and launchTwr < 1.25 then
		table.insert(warnings, "Very slow lift-off. More thrust helps.")
	end
	if chutes == 0 then
		table.insert(warnings, "No parachute: you can't land safely.")
	elseif commandSection then
		-- is there enough parachute for what lands?
		local landMass, area = 0, 0
		for i, id in parts do
			local p = Rocket.byId[id]
			if section[i] == 1 then
				landMass += Rocket.dryOf(design, i)
				area += p.chute
			end
		end
		local v = math.sqrt(2 * landMass * Rocket.G0 / (1.225 * math.max(area, 1)))
		-- (what touches down is the bottom of the top stage: its material sets the limit)
		local lowest = nil :: number?
		for i, id in parts do
			if section[i] == 1 and not Rocket.byId[id].attach then
				lowest = i
			end
		end
		local limit = Rocket.CRASH_SPEED * (if lowest then Rocket.materialOf(design, lowest).strength else 1)
		if area == 0 then
			table.insert(warnings, "The parachute must be in the top stage.")
		elseif v > limit * 0.9 then
			table.insert(warnings, string.format("The parachute is too small: you would land at %d m/s. Use the large one or add another.", math.floor(v + 0.5)))
		end
	end
	if not fins and height > 12 then
		table.insert(warnings, "Tall rockets without fins can flip over in the air. Add fins near the bottom.")
	end
	return {
		ok = #problems == 0,
		problems = problems,
		warnings = warnings,
		stages = stages, -- bottom stage first
		totalDv = totalDv,
		mass = mass,
		height = height,
		crew = crew,
		sections = nSections,
		launchTwr = launchTwr,
		canSpace = totalDv >= Rocket.DV_SPACE,
		canOrbit = totalDv >= Rocket.DV_ORBIT,
	}
end
Rocket.DV_SPACE = 1300 -- m/s: about what a straight-up hop to 30 km needs
Rocket.DV_ORBIT = 3200 -- m/s: about what reaching a low orbit needs

-- Flight --------------------------------------------------------------------------

local function wrapPi(a: number): number
	a = (a + math.pi) % (2 * math.pi)
	if a < 0 then
		a += 2 * math.pi
	end
	return a - math.pi
end
Rocket.wrapPi = wrapPi

function Rocket.density(h: number): number
	if h >= Rocket.ATMO_TOP then
		return 0
	end
	local rho = 1.225 * math.exp(-math.max(h, 0) / Rocket.SCALE_HEIGHT)
	local fadeFrom = Rocket.ATMO_TOP - 5000
	if h > fadeFrom then
		rho *= 1 - (h - fadeFrom) / 5000
	end
	return rho
end

-- A new flight sitting on the pad. padAlt: height of the rocket's base above sea level.
function Rocket.newState(design: Design, padAlt: number?)
	local section, host, n = Rocket.layout(design)
	local fuel = {}
	for i, id in design.parts do
		fuel[i] = Rocket.byId[id].fuel
	end
	local base = padAlt or 0
	local offsets = {} -- height of each stack part's bottom above the rocket's base (m)
	local y = 0
	for i = #design.parts, 1, -1 do
		local p = Rocket.byId[design.parts[i]]
		offsets[i] = y
		y += p.height
	end
	local s = {
		design = design,
		section = section,
		host = host,
		sections = n,
		bottom = n, -- lowest section still attached
		fuel = fuel,
		boosterGone = {} :: { [number]: boolean },
		offsets = offsets,
		height = y,
		ignited = false,
		throttle = 1,
		chute = "stowed", -- stowed | armed | open
		x = 0,
		y = Rocket.PLANET_RADIUS + base,
		vx = 0,
		vy = 0,
		angle = 0, -- attitude: the nose points at (sin a, cos a)
		angVel = 0,
		landed = true,
		crashed = false,
		water = false,
		t = 0,
		maxAlt = base,
		maxSpeed = 0,
		reachedSpace = false,
		reachedOrbit = false,
		launched = false,
		phi0 = 0, -- downrange reference (see Rocket.placement)
		view = "world",
		heat = 0,
		lastThrust = 0,
		lastDrag = 0,
		lastQ = 0,
		padAlt = base,
	}
	return s
end

local function partOf(s: any, i: number): PartDef
	return Rocket.byId[s.design.parts[i]]
end

-- Is part i still on the rocket?
function Rocket.attached(s: any, i: number): boolean
	if s.section[i] > s.bottom then
		return false
	end
	if partOf(s, i).attach and partOf(s, i).solid and s.boosterGone[i] then
		return false
	end
	return true
end

function Rocket.mass(s: any): number
	local m = 0
	for i in s.design.parts do
		if Rocket.attached(s, i) then
			m += Rocket.dryOf(s.design, i) + s.fuel[i]
		end
	end
	return m
end

-- Height of the bottom of what is still attached above the original base (m).
function Rocket.bottomOffset(s: any): number
	local lo = math.huge
	for i in s.design.parts do
		if s.section[i] <= s.bottom and not partOf(s, i).attach then
			lo = math.min(lo, s.offsets[i])
		end
	end
	return if lo == math.huge then 0 else lo
end

-- How tough the bottom of the rocket is (its lowest attached stack part's material):
-- it scales the touchdown speed the rocket survives.
function Rocket.toughness(s: any): number
	local best, lo = 1, math.huge
	for i in s.design.parts do
		if s.section[i] <= s.bottom and not partOf(s, i).attach and s.offsets[i] < lo then
			lo = s.offsets[i]
			best = Rocket.materialOf(s.design, i).strength
		end
	end
	return best
end

function Rocket.altitude(s: any): number
	return math.sqrt(s.x * s.x + s.y * s.y) - Rocket.PLANET_RADIUS
end

-- Liquid fuel left in the bottom section, and the total it started with.
function Rocket.stageFuel(s: any): (number, number)
	local left, full = 0, 0
	for i in s.design.parts do
		local p = partOf(s, i)
		if s.section[i] == s.bottom and p.fuel > 0 and not (p.attach and s.boosterGone[i]) then
			left += s.fuel[i]
			full += p.fuel
		end
	end
	return left, full
end

-- Any engines (liquid or solid) left that could still push, in the bottom section or
-- above it.
function Rocket.hasEnginesAbove(s: any): boolean
	for i in s.design.parts do
		local p = partOf(s, i)
		if s.section[i] < s.bottom and p.thrust > 0 then
			return true
		end
	end
	return false
end

-- Thrust (N, current air) and fuel flow per part this instant.
local function engines(s: any, pressure: number)
	local thrust, flows = 0, {}
	if not s.ignited then
		return 0, flows
	end
	local k = s.bottom
	-- liquid fuel pool of the section
	local pool = 0
	for i in s.design.parts do
		local p = partOf(s, i)
		if s.section[i] == k and p.thrust == 0 and p.fuel > 0 then
			pool += s.fuel[i]
		end
	end
	local liquidFlow = 0
	for i in s.design.parts do
		local p = partOf(s, i)
		if s.section[i] ~= k or p.thrust <= 0 then
			continue
		end
		if p.solid then
			if s.fuel[i] > 0 and not s.boosterGone[i] then
				thrust += p.thrust * isp(p, pressure) / p.ispVac
				flows[i] = p.thrust / (p.ispVac * Rocket.G0)
			end
		elseif pool > 0 and s.throttle > 0 then
			thrust += s.throttle * p.thrust * isp(p, pressure) / p.ispVac
			liquidFlow += s.throttle * p.thrust / (p.ispVac * Rocket.G0)
		end
	end
	if liquidFlow > 0 then
		-- every tank in the section drains in proportion
		for i in s.design.parts do
			local p = partOf(s, i)
			if s.section[i] == k and p.thrust == 0 and p.fuel > 0 and pool > 0 then
				flows[i] = liquidFlow * s.fuel[i] / pool
			end
		end
	end
	return thrust, flows
end

local function dragArea(s: any): (number, number, number)
	-- frontal area of the widest attached part, pointiness of the top, fins
	local wide, top, fins, boosters = 0, nil :: PartDef?, 0, 0
	for i in s.design.parts do
		if Rocket.attached(s, i) then
			local p = partOf(s, i)
			if not p.attach then
				local d = Rocket.DIAMETERS[p.size]
				wide = math.max(wide, d)
				if top == nil then
					top = p
				end
			elseif p.fins then
				fins = math.max(fins, p.finScale)
			elseif p.solid then
				boosters += p.boosterCount
			end
		end
	end
	local area = math.pi * wide * wide / 4 + boosters * math.pi * 1.25 * 1.25 / 4
	local cd = if top and top.nose then 0.3 elseif top and top.command then 0.45 else 0.85
	return area, cd, fins
end

-- Stage: the first press lights the bottom engines; then each press drops the lowest
-- section and lights the next; with nothing left to drop it arms the parachute.
-- Returns a list of events.
function Rocket.stage(s: any): { any }
	local ev = {}
	if s.crashed then
		return ev
	end
	if not s.ignited then
		s.ignited = true
		table.insert(ev, { kind = "ignite", section = s.bottom })
	elseif s.bottom > 1 then
		local k = s.bottom
		s.bottom -= 1
		table.insert(ev, { kind = "drop", section = k })
		table.insert(ev, { kind = "ignite", section = s.bottom })
	elseif s.chute == "stowed" then
		local has = false
		for i in s.design.parts do
			if Rocket.attached(s, i) and partOf(s, i).chute > 0 then
				has = true
			end
		end
		if has then
			s.chute = "armed"
			table.insert(ev, { kind = "chute_armed" })
		else
			table.insert(ev, { kind = "nothing" })
		end
	else
		table.insert(ev, { kind = "nothing" })
	end
	return ev
end

function Rocket.armChute(s: any): { any }
	if s.chute ~= "stowed" or s.crashed then
		return {}
	end
	for i in s.design.parts do
		if Rocket.attached(s, i) and partOf(s, i).chute > 0 then
			s.chute = "armed"
			return { { kind = "chute_armed" } }
		end
	end
	return { { kind = "no_chute" } }
end

-- How much of the canopy is open at this speed: a drogue when fast, all of it when slow.
function Rocket.chuteFill(speed: number): number
	return 0.05 + 0.95 * math.clamp((150 - speed) / 90, 0, 1)
end

local function chuteArea(s: any): number
	local a = 0
	for i in s.design.parts do
		if Rocket.attached(s, i) then
			a += partOf(s, i).chute
		end
	end
	return a
end

-- Local frame at the rocket: up and downrange ("east") unit vectors.
function Rocket.frame(s: any): (number, number, number, number, number)
	local r = math.sqrt(s.x * s.x + s.y * s.y)
	local ux, uy = s.x / r, s.y / r
	return ux, uy, uy, -ux, r
end

-- Velocity split into upward and downrange parts (m/s).
function Rocket.localVelocity(s: any): (number, number)
	local ux, uy, ex, ey = Rocket.frame(s)
	return s.vx * ux + s.vy * uy, s.vx * ex + s.vy * ey
end

function Rocket.progradeAngle(s: any): number?
	local v = math.sqrt(s.vx * s.vx + s.vy * s.vy)
	if v < 3 then
		return nil
	end
	return math.atan2(s.vx, s.vy)
end

-- Orbit from position and velocity: apoapsis and periapsis altitudes (m, apoapsis is
-- math.huge on an escape path), eccentricity, period (s), and seconds to apoapsis.
function Rocket.orbit(s: any)
	local mu = Rocket.MU
	local r = math.sqrt(s.x * s.x + s.y * s.y)
	local v2 = s.vx * s.vx + s.vy * s.vy
	local energy = v2 / 2 - mu / r
	local hmom = s.x * s.vy - s.y * s.vx
	local e = math.sqrt(math.max(0, 1 + 2 * energy * hmom * hmom / (mu * mu)))
	local R = Rocket.PLANET_RADIUS
	if energy >= 0 then
		local p = hmom * hmom / mu
		return { apo = math.huge, peri = p / (1 + e) - R, e = e, period = math.huge, timeToApo = math.huge, a = math.huge }
	end
	local a = -mu / (2 * energy)
	local apo, peri = a * (1 + e) - R, a * (1 - e) - R
	local period = 2 * math.pi * math.sqrt(a * a * a / mu)
	local tApo = 0
	if e > 1e-6 then
		local rdotv = s.x * s.vx + s.y * s.vy
		local cosE = math.clamp((1 - r / a) / e, -1, 1)
		local E = math.acos(cosE)
		if rdotv < 0 then
			E = 2 * math.pi - E
		end
		local M = E - e * math.sin(E)
		local n = 2 * math.pi / period
		tApo = (math.pi - M) / n
		if tApo < 0 then
			tApo += period
		end
	end
	return { apo = apo, peri = peri, e = e, period = period, timeToApo = tApo, a = a }
end

-- Points along the current path (planet frame, metres), for the map. Stops at the ground.
function Rocket.path(s: any, n: number, maxTime: number?): { { number } }
	local o = Rocket.orbit(s)
	local span = if o.period < math.huge then o.period else (maxTime or 3000)
	span = math.min(span, maxTime or span)
	local dt = span / n
	local x, y, vx, vy = s.x, s.y, s.vx, s.vy
	local pts = { { x, y } }
	local sub = 20
	local h = dt / sub
	for _ = 1, n do
		for _ = 1, sub do
			local r2 = x * x + y * y
			local r = math.sqrt(r2)
			local g = Rocket.MU / (r2 * r)
			vx -= x * g * h
			vy -= y * g * h
			x += vx * h
			y += vy * h
		end
		table.insert(pts, { x, y })
		if math.sqrt(x * x + y * y) < Rocket.PLANET_RADIUS then
			break
		end
	end
	return pts
end

-- How fast the rocket can turn (rad/s^2) and the most it should turn (rad/s).
local function authority(s: any, thrust: number, mass: number): number
	local wheel = 0
	for i in s.design.parts do
		if Rocket.attached(s, i) then
			wheel += partOf(s, i).wheel
		end
	end
	local L = math.max(s.height - Rocket.bottomOffset(s), 1)
	local inertia = mass * (L * L / 12 + 0.4)
	local gimbal = thrust * L * 0.5 * 0.07 -- engines swivel about 4 degrees
	return math.clamp((wheel + gimbal) / inertia, 0.05, 4)
end

Rocket.MAX_TURN_RATE = 0.45 -- rad/s

export type Input = {
	turn: number?, -- -1..1: tilt back (-) or downrange (+)
	throttle: number?, -- 0..1
	hold: string?, -- "prograde" | "retrograde" | "up" | nil
	holdAngle: number?, -- hold this attitude angle (planet frame)
}

-- One step. env: { ground = height of the surface below (m above sea level), water = bool }
-- Returns a list of events.
function Rocket.step(s: any, input: Input, dt: number, env: any?): { any }
	local ev = {}
	if s.crashed then
		return ev
	end
	env = env or {}
	local ground = if env and type(env.ground) == "number" then env.ground else 0
	local water = env ~= nil and env.water == true
	if input.throttle ~= nil then
		s.throttle = math.clamp(input.throttle, 0, 1)
	end
	local R = Rocket.PLANET_RADIUS
	local r = math.sqrt(s.x * s.x + s.y * s.y)
	local h = r - R
	local ux, uy = s.x / r, s.y / r
	local rho = Rocket.density(h)
	local pressure = rho / 1.225
	local mass = Rocket.mass(s)
	local thrust, flows = engines(s, pressure)

	-- burn fuel
	for i, f in flows do
		local before = s.fuel[i]
		s.fuel[i] = math.max(0, before - f * dt)
		local p = partOf(s, i)
		if p.attach and p.solid and before > 0 and s.fuel[i] <= 0 then
			s.boosterGone[i] = true
			table.insert(ev, { kind = "boosters", part = i })
		end
	end

	-- attitude
	local speed = math.sqrt(s.vx * s.vx + s.vy * s.vy)
	local pro = Rocket.progradeAngle(s)
	local q = 0.5 * rho * speed * speed
	local area, cd, fins = dragArea(s)
	local chuteOpen = s.chute == "open"
	if s.landed then
		s.angVel = 0
	else
		local alpha = authority(s, thrust, mass)
		local maxRate = Rocket.MAX_TURN_RATE * math.clamp(alpha / 0.35, 0.15, 1)
		local target: number
		local turn = math.clamp(input.turn or 0, -1, 1)
		local holdAngle = input.holdAngle
		if input.hold == "prograde" and pro then
			holdAngle = pro
		elseif input.hold == "retrograde" and pro then
			holdAngle = wrapPi(pro + math.pi)
		elseif input.hold == "up" then
			holdAngle = math.atan2(ux, uy)
		end
		if math.abs(turn) > 0.01 then
			target = turn * maxRate
		elseif holdAngle then
			local err = wrapPi(holdAngle - s.angle)
			target = math.clamp(err * 1.6, -maxRate, maxRate)
		else
			target = 0 -- hold the current attitude
		end
		local diff = target - s.angVel
		s.angVel += math.clamp(diff, -alpha * dt, alpha * dt)
		-- the air turns the rocket: fins point it into the wind; without fins a tall
		-- rocket wants to turn sideways
		if pro and q > 1 and not chuteOpen then
			local aoa = wrapPi(s.angle - pro)
			local L = math.max(s.height - Rocket.bottomOffset(s), 1)
			local inertia = mass * (L * L / 12 + 0.4)
			local k = if fins > 0 then 0.35 * math.min(fins, 1.6) elseif L > 12 then -0.03 else 0.08
			local torque = -k * q * area * L * math.sin(aoa)
			s.angVel += torque / inertia * dt
			s.angVel *= math.exp(-dt * math.clamp(q / 20000, 0, 2)) -- air damps wobble
		end
		if chuteOpen and pro then
			-- hanging under the canopy: the top points away from the fall
			local up = wrapPi(pro + math.pi)
			local err = wrapPi(up - s.angle)
			s.angVel = s.angVel + (err * 1.5 - s.angVel) * math.min(1, dt * 2)
		end
		s.angle = wrapPi(s.angle + s.angVel * dt)
	end

	-- forces
	local tx, ty = math.sin(s.angle) * thrust, math.cos(s.angle) * thrust
	local dx, dy = 0, 0
	local drag = 0
	if speed > 0.01 and rho > 0 then
		local aoa = if pro then wrapPi(s.angle - pro) else 0
		local cda = cd * area * (1 + 3 * math.sin(aoa) ^ 2)
		if chuteOpen then
			cda += chuteArea(s) * Rocket.chuteFill(speed)
		end
		drag = q * cda
		dx, dy = -s.vx / speed * drag, -s.vy / speed * drag
	end
	local g = Rocket.MU / (r * r)
	local ax = (tx + dx) / mass - ux * g
	local ay = (ty + dy) / mass - uy * g
	s.lastThrust, s.lastDrag, s.lastQ = thrust, drag, q
	s.heat = math.clamp(rho * speed * speed * speed / 2.5e8, 0, 1)

	if s.landed then
		local up = ax * ux + ay * uy
		if up > 0.05 then
			s.landed = false
			if not s.launched then
				s.launched = true
				table.insert(ev, { kind = "liftoff" })
			else
				table.insert(ev, { kind = "takeoff" })
			end
		else
			s.vx, s.vy = 0, 0
			s.t += dt
			return ev
		end
	end

	s.vx += ax * dt
	s.vy += ay * dt
	s.x += s.vx * dt
	s.y += s.vy * dt
	s.t += dt

	-- chute opens when it is safe
	if s.chute == "armed" then
		local h2 = Rocket.altitude(s)
		local v = math.sqrt(s.vx * s.vx + s.vy * s.vy)
		if h2 < Rocket.CHUTE_MAX_ALT and v < Rocket.CHUTE_MAX_SPEED and rho > 0 then
			s.chute = "open"
			table.insert(ev, { kind = "chute_open" })
		end
	end

	-- records
	local h2 = Rocket.altitude(s)
	s.maxAlt = math.max(s.maxAlt, h2)
	s.maxSpeed = math.max(s.maxSpeed, math.sqrt(s.vx * s.vx + s.vy * s.vy))
	if not s.reachedSpace and h2 >= Rocket.SPACE_LINE then
		s.reachedSpace = true
		table.insert(ev, { kind = "space" })
	end
	if not s.reachedOrbit and h2 > Rocket.ATMO_TOP then
		local o = Rocket.orbit(s)
		if o.peri > Rocket.ATMO_TOP then
			s.reachedOrbit = true
			table.insert(ev, { kind = "orbit" })
		end
	end

	-- touching the ground or the sea
	local base = h2 + Rocket.bottomOffset(s)
	if base <= ground then
		local r2 = math.sqrt(s.x * s.x + s.y * s.y)
		local nx, ny = s.x / r2, s.y / r2
		local vDown = -(s.vx * nx + s.vy * ny)
		local v = math.sqrt(s.vx * s.vx + s.vy * s.vy)
		local tilt = math.abs(wrapPi(s.angle - math.atan2(nx, ny)))
		local limit = (if water then Rocket.WATER_CRASH_SPEED else Rocket.CRASH_SPEED) * Rocket.toughness(s)
		-- put the base back on the surface
		local want = R + ground - Rocket.bottomOffset(s)
		s.x, s.y = nx * want, ny * want
		if v > limit or (not water and tilt > math.rad(60) and v > 4) then
			s.crashed = true
			s.vx, s.vy, s.angVel = 0, 0, 0
			table.insert(ev, { kind = "crash", speed = v, water = water })
		elseif vDown > 0 or v > 0.5 then
			s.landed = true
			s.water = water
			s.vx, s.vy, s.angVel = 0, 0, 0
			if not water then
				s.angle = math.atan2(nx, ny) -- settle upright
			end
			-- the canopy is let go on touchdown and packed again, so the rocket can take
			-- off once more (with fuel left) and land under the parachute next time
			if s.chute ~= "stowed" then
				s.chute = "stowed"
			end
			if s.launched then
				table.insert(ev, { kind = "landed", speed = v, water = water })
			end
		end
	end
	return ev
end

-- Steps a frame in small pieces. warp > 1 runs time faster (only when coasting in space).
function Rocket.advance(s: any, input: Input, frameDt: number, warp: number?, env: any?): { any }
	local w = warp or 1
	local total = frameDt * w
	local maxDt = if w > 1 then 0.05 else 0.02
	local n = math.max(1, math.ceil(total / maxDt))
	n = math.min(n, 400)
	local dt = total / n
	local all = {}
	for _ = 1, n do
		for _, e in Rocket.step(s, input, dt, env) do
			table.insert(all, e)
		end
		if s.crashed then
			break
		end
	end
	return all
end

-- Time warp: when coasting above the air with nothing burning (up to the fastest), or
-- drifting down under an open parachute (up to 10x).
function Rocket.maxWarp(s: any): number
	if s.crashed or s.landed or s.lastThrust > 0 then
		return 1
	end
	if Rocket.altitude(s) > Rocket.ATMO_TOP then
		return Rocket.WARPS[#Rocket.WARPS]
	end
	if s.chute == "open" and math.sqrt(s.vx * s.vx + s.vy * s.vy) < 40 then
		return 10
	end
	return 1
end

function Rocket.canWarp(s: any): boolean
	return Rocket.maxWarp(s) > 1
end

-- Where to show the rocket. "world": in the real map, `s` metres downrange of the launch
-- pad and `h` metres up. "space": above a model of the planet. tilt: the rocket's lean
-- from straight up toward downrange (rad). phi: how far round the planet it is (rad).
-- Coming back down far from home, the map is placed so the rocket arrives a few km
-- short of the launch site.
function Rocket.placement(s: any)
	local R = Rocket.PLANET_RADIUS
	local phi = math.atan2(s.x, s.y)
	local h = Rocket.altitude(s)
	local tilt = wrapPi(s.angle - phi)
	local down = R * wrapPi(phi - s.phi0)
	local view = s.view
	if view == "world" then
		if h > Rocket.WORLD_TOP + 500 or math.abs(down) > Rocket.WORLD_RANGE + 2000 then
			view = "space"
		end
	else
		if h < Rocket.WORLD_TOP - 500 then
			view = "world"
			if math.abs(down) > Rocket.WORLD_RANGE then
				local _, vt = Rocket.localVelocity(s)
				local back = if math.abs(vt) > 30 then 8000 * (if vt > 0 then 1 else -1) else 2000
				s.phi0 = phi + back / R
				down = R * wrapPi(phi - s.phi0)
			end
		end
	end
	local changed = view ~= s.view
	s.view = view
	return { view = view, down = down, h = h, tilt = tilt, phi = phi, changed = changed }
end

return Rocket
