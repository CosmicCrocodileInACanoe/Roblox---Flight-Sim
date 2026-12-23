--!strict
-- The airlines you can fly for (all made up). The menu's Airline row picks one; the
-- server paints the aircraft in its colours and puts its name on the side
-- (AircraftBuilder reads the livery this returns). Pure: no Roblox APIs.
--
-- Airlines.OWN keeps the aircraft's own colours, and the airline or registration that
-- comes with it.

local Airlines = {}

Airlines.OWN = "own"

export type Airline = {
	id: string,
	name: string, -- in the menu and messages
	title: string, -- painted on the side
	body: { number },
	belly: { number },
	stripe: { number }, -- cheatline and titles
	tail: { number },
	accent: { number }, -- tail emblem
	engine: { number },
	emblem: string, -- "swoosh" | "bars" | "disc" | "chevron" | "diamond"
}

local WHITE = { 244, 245, 247 }
local PALE = { 214, 218, 224 }

-- (the same airlines the radio chatter talks to: AudioMix.atcExchange)
Airlines.list = {
	{ id = "skyline", name = "Skyline Airways", title = "SKYLINE", body = WHITE, belly = PALE, stripe = { 18, 58, 128 }, tail = { 18, 58, 128 }, accent = { 245, 170, 30 }, engine = { 18, 58, 128 }, emblem = "swoosh" },
	{ id = "coastal", name = "Coastal Air", title = "COASTAL", body = WHITE, belly = { 120, 200, 205 }, stripe = { 0, 122, 135 }, tail = { 0, 122, 135 }, accent = { 240, 244, 246 }, engine = WHITE, emblem = "disc" },
	{ id = "northwind", name = "Northwind", title = "NORTHWIND", body = { 226, 231, 236 }, belly = { 110, 118, 130 }, stripe = { 28, 40, 62 }, tail = { 28, 40, 62 }, accent = { 120, 200, 240 }, engine = { 110, 118, 130 }, emblem = "chevron" },
	{ id = "bluejay", name = "Bluejay", title = "BLUEJAY", body = { 62, 134, 214 }, belly = { 240, 243, 247 }, stripe = { 250, 250, 252 }, tail = { 24, 74, 156 }, accent = { 250, 250, 252 }, engine = { 24, 74, 156 }, emblem = "swoosh" },
	{ id = "summit", name = "Summit Airlines", title = "SUMMIT", body = WHITE, belly = PALE, stripe = { 32, 98, 62 }, tail = { 32, 98, 62 }, accent = { 240, 240, 240 }, engine = { 32, 98, 62 }, emblem = "chevron" },
	{ id = "harbor", name = "Harborline", title = "HARBORLINE", body = { 250, 246, 236 }, belly = { 38, 52, 78 }, stripe = { 196, 48, 44 }, tail = { 38, 52, 78 }, accent = { 196, 48, 44 }, engine = { 250, 246, 236 }, emblem = "bars" },
	{ id = "redtail", name = "Redtail", title = "REDTAIL", body = WHITE, belly = { 178, 182, 190 }, stripe = { 196, 24, 36 }, tail = { 196, 24, 36 }, accent = { 250, 250, 250 }, engine = { 178, 182, 190 }, emblem = "diamond" },
	{ id = "polar", name = "Polar Skies", title = "POLAR", body = { 236, 244, 250 }, belly = { 150, 190, 220 }, stripe = { 60, 120, 176 }, tail = { 222, 236, 246 }, accent = { 60, 120, 176 }, engine = { 150, 190, 220 }, emblem = "diamond" },
	{ id = "meadow", name = "Meadow Air", title = "MEADOW", body = WHITE, belly = { 170, 210, 120 }, stripe = { 90, 150, 40 }, tail = { 122, 184, 60 }, accent = { 255, 214, 60 }, engine = WHITE, emblem = "disc" },
	{ id = "falcon", name = "Falcon International", title = "FALCON", body = { 38, 40, 46 }, belly = { 24, 25, 29 }, stripe = { 212, 172, 84 }, tail = { 24, 25, 29 }, accent = { 212, 172, 84 }, engine = { 38, 40, 46 }, emblem = "bars" },
	{ id = "sunrise", name = "Sunrise Skies", title = "SUNRISE", body = WHITE, belly = { 250, 196, 80 }, stripe = { 226, 96, 28 }, tail = { 226, 96, 28 }, accent = { 255, 214, 90 }, engine = { 226, 96, 28 }, emblem = "disc" },
	{ id = "violet", name = "Violet Air", title = "VIOLET", body = WHITE, belly = PALE, stripe = { 96, 44, 140 }, tail = { 96, 44, 140 }, accent = { 236, 120, 180 }, engine = { 96, 44, 140 }, emblem = "swoosh" },
} :: { Airline }

local byId: { [string]: Airline } = {}
for _, a in Airlines.list do
	byId[a.id] = a
end

-- Choices for the menu, in order: the aircraft's own colours first.
Airlines.options = { Airlines.OWN } :: { string }
for _, a in Airlines.list do
	table.insert(Airlines.options, a.id)
end

function Airlines.get(id: any): Airline?
	return if type(id) == "string" then byId[id] else nil
end

-- A valid choice from anything a client sends.
function Airlines.sanitize(id: any): string
	return if Airlines.get(id) then id else Airlines.OWN
end

-- Fighters, racers and other single-canopy types keep their own colours: no airline
-- flies them. Everything with a cabin can be painted.
function Airlines.fits(cfg: any): boolean
	local fus = cfg and cfg.geometry and cfg.geometry.fuselage
	return fus ~= nil and not fus.canopy
end

-- What is written on the side of this aircraft for this airline.
function Airlines.titleFor(cfg: any, id: any): string
	local a = Airlines.get(id)
	if a and Airlines.fits(cfg) then
		return a.title
	end
	local liv = cfg.geometry.livery
	return liv.airline or liv.code or cfg.displayName
end

-- What the menu shows for the choice.
function Airlines.label(cfg: any, id: any): string
	if not Airlines.fits(cfg) then
		return "None (not an airline aircraft)"
	end
	local a = Airlines.get(id)
	if a then
		return a.name
	end
	return `Its own: {Airlines.titleFor(cfg, id)}`
end

-- The config to build the aircraft from: a copy in the airline's colours (the registry
-- is never touched). Planes from the hangar keep the paint you gave them and only get
-- the airline's name.
function Airlines.apply(cfg: any, id: any): any
	local a = Airlines.get(id)
	if not a or not Airlines.fits(cfg) then
		return cfg
	end
	local out = table.clone(cfg)
	local geo = table.clone(cfg.geometry)
	local liv = table.clone(geo.livery)
	liv.airline = a.title
	if not geo.paint then
		liv.body, liv.belly = a.body, a.belly
		liv.stripe, liv.tail, liv.accent = a.stripe, a.tail, a.accent
		liv.engine = a.engine
		liv.emblem = a.emblem
		if liv.wingStripe then
			liv.wingStripe = a.stripe
		end
		local fus = geo.fuselage
		if fus.noseColor then
			fus = table.clone(fus)
			fus.noseColor = a.body
			geo.fuselage = fus
		end
	end
	geo.livery = liv
	out.geometry = geo
	return out
end

return Airlines
