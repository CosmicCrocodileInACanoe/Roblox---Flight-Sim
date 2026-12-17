--!strict
-- Rocket autopilot. Pure: it reads a Rocket flight state and returns the input for this
-- frame, plus whether to stage. Two jobs:
--   "orbit": lift off, tip over gently (a gravity turn), stage when a stage burns out,
--            coast up to the top of the climb, then burn sideways to make a circle.
--   "home":  point backwards, burn until the path dips into the air, fall back with the
--            heat shield first, and open the parachute.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Rocket = req("Rocket")

local RocketPilot = {}

RocketPilot.TARGET_APO = 50000 -- m
RocketPilot.TARGET_PERI = Rocket.ATMO_TOP + 6000 -- m
RocketPilot.HOME_PERI = 12000 -- m: aim the fall this low so the air catches the rocket

export type Pilot = { mode: string, phase: string, stageTimer: number, done: boolean, message: string? }

function RocketPilot.new(mode: string): Pilot
	return { mode = mode, phase = "start", stageTimer = 0, done = false, message = nil }
end

-- Downrange-relative attitude angle: lean `deg` from local up toward downrange.
local function leanAngle(s: any, deg: number): number
	local phi = math.atan2(s.x, s.y)
	return Rocket.wrapPi(phi + math.rad(deg))
end

local function stageBurnedOut(s: any): boolean
	if not s.ignited then
		return false
	end
	local left = Rocket.stageFuel(s)
	-- nothing burning and no fuel left in this stage, or no engine in it at all
	return s.lastThrust <= 0 and (left <= 0.5 or s.throttle > 0)
end

-- Acceleration the rocket can make at full throttle with what is left in the current
-- stage (m/s^2): 0 when the stage is spent.
local function accel(s: any): number
	local m = Rocket.mass(s)
	local left = Rocket.stageFuel(s)
	local t = 0
	for i, id in s.design.parts do
		local p = Rocket.byId[id]
		if s.section[i] == s.bottom and p.thrust > 0 and not s.boosterGone[i] then
			if (p.solid and s.fuel[i] > 0) or (not p.solid and left > 0.5) then
				t += p.thrust
			end
		end
	end
	return t / m
end

-- Returns (input, stage: boolean).
function RocketPilot.update(p: Pilot, s: any, dt: number): (any, boolean)
	local input: any = { turn = 0, throttle = s.throttle }
	local doStage = false
	if p.done or s.crashed then
		p.done = true
		return input, false
	end
	p.stageTimer = math.max(0, p.stageTimer - dt)
	local h = Rocket.altitude(s)
	local o = Rocket.orbit(s)
	if p.mode == "orbit" then
		if s.landed and not s.ignited then
			input.throttle = 1
			p.phase = "ascent"
			return input, true
		end
		if s.reachedOrbit and o.peri >= RocketPilot.TARGET_PERI - 500 then
			input.throttle = 0
			p.done = true
			p.phase = "orbit"
			p.message = "In orbit. Autopilot off."
			return input, false
		end
		-- stage when the stage is spent (and more engines wait above)
		if s.ignited and p.stageTimer <= 0 and stageBurnedOut(s) and Rocket.hasEnginesAbove(s) and (p.phase == "ascent" or p.phase == "circularize") then
			p.stageTimer = 1.0
			doStage = true
		end
		if p.phase == "start" then
			p.phase = "ascent"
		end
		if p.phase == "ascent" then
			if o.apo >= RocketPilot.TARGET_APO then
				p.phase = "coast"
				input.throttle = 0
			else
				input.throttle = 1
				-- gravity turn: straight up for the first km, then lean over steadily
				local lean = 0
				if h > 400 then
					lean = 85 * math.clamp((h - 400) / 34000, 0, 1) ^ 0.6
				end
				local want = leanAngle(s, lean)
				-- in thick, fast air never point far from where the rocket is going
				local pro = Rocket.progradeAngle(s)
				if pro and s.lastQ > 15000 then
					local d = Rocket.wrapPi(want - pro)
					local lim = math.rad(6)
					want = pro + math.clamp(d, -lim, lim)
				end
				input.holdAngle = want
			end
		end
		if p.phase == "coast" then
			input.throttle = 0
			input.hold = "prograde"
			if o.apo < RocketPilot.TARGET_APO - 1500 and h < Rocket.ATMO_TOP then
				input.throttle = 1 -- air drag pulled the top of the climb down: top up
			end
			local a = accel(s)
			-- drop a spent stage once out of the thick air, so the next one is ready
			if a <= 0 and h > Rocket.ATMO_TOP - 10000 and Rocket.hasEnginesAbove(s) and p.stageTimer <= 0 then
				doStage = true
				p.stageTimer = 1
			end
			local vApo = 0
			do
				-- speed at apoapsis and the circular speed there
				local ra = o.apo + Rocket.PLANET_RADIUS
				local mu = Rocket.MU
				local rp = o.peri + Rocket.PLANET_RADIUS
				local aa = (ra + rp) / 2
				vApo = math.sqrt(math.max(0, mu * (2 / ra - 1 / aa)))
				local need = math.sqrt(mu / ra) - vApo
				local burn = if a > 0 then need / a else math.huge
				if h > Rocket.ATMO_TOP and o.timeToApo <= burn * 0.5 + 2 then
					p.phase = "circularize"
				end
				if a <= 0 and not Rocket.hasEnginesAbove(s) then
					p.done = true
					p.message = "Out of fuel before orbit. Autopilot off."
				end
			end
		end
		if p.phase == "circularize" then
			input.throttle = 1
			-- burn along the horizon, pitched up just enough to hold the height
			local vUp, vT = Rocket.localVelocity(s)
			local r = Rocket.PLANET_RADIUS + h
			local g = Rocket.MU / (r * r)
			local a = math.max(accel(s), 0.01)
			local needUp = g - vT * vT / r - vUp * 0.08
			local pitch = math.deg(math.asin(math.clamp(needUp / a, -0.5, 0.95)))
			input.holdAngle = leanAngle(s, 90 - pitch)
			if a <= 0.01 and Rocket.hasEnginesAbove(s) and p.stageTimer <= 0 then
				doStage = true
				p.stageTimer = 1
			end
			if o.peri >= RocketPilot.TARGET_PERI then
				input.throttle = 0
			end
			if s.lastThrust <= 0 and not Rocket.hasEnginesAbove(s) and Rocket.stageFuel(s) <= 0.5 then
				p.done = true
				p.message = "Out of fuel before orbit. Autopilot off."
			end
		end
		return input, doStage
	elseif p.mode == "home" then
		if s.landed then
			p.done = true
			p.phase = "landed"
			input.throttle = 0
			return input, false
		end
		input.hold = "retrograde"
		local inAir = h < Rocket.ATMO_TOP
		if p.phase == "start" then
			p.phase = if o.peri > RocketPilot.HOME_PERI and not inAir then "deorbit" else "fall"
		end
		if p.phase == "deorbit" then
			local pro = Rocket.progradeAngle(s)
			local aligned = pro ~= nil and math.abs(Rocket.wrapPi(s.angle - (pro + math.pi))) < math.rad(8)
			input.throttle = if aligned then 1 else 0
			if o.peri <= RocketPilot.HOME_PERI then
				input.throttle = 0
				p.phase = "fall"
			elseif aligned and s.ignited and p.stageTimer <= 0 and stageBurnedOut(s) then
				if Rocket.hasEnginesAbove(s) then
					doStage = true
					p.stageTimer = 1
				else
					p.done = true
					p.message = "Not enough fuel to come home. Press R to go back to the pad."
				end
			elseif not s.ignited then
				doStage = true
			end
		end
		if p.phase == "fall" then
			input.throttle = 0
			-- drop any spent stages below the command part before the air gets thick
			if h < Rocket.ATMO_TOP and s.bottom > 1 and p.stageTimer <= 0 then
				doStage = true
				p.stageTimer = 1
			end
			if s.chute == "stowed" and s.bottom == 1 then
				Rocket.armChute(s)
			end
		end
		return input, doStage
	end
	return input, false
end

return RocketPilot
