--!strict
-- Runs the weather picked in the menu (Weather.luau): a fixed preset, Random or
-- Rotating. Every frame it steps the schedule, adds what the active hazards do to the
-- air (dust, ash, hail), hands the result to WorldFx (wind, fog, clouds, sky colour)
-- and draws the rain, snow, hail, blowing sand and ash around the camera.
-- About once a second, while you are airborne under the cloud tops, it rolls for the
-- weather's own events: lightning (near you, one in five on you), hailstones, wing ice
-- and sand in the engines. Everything here is local to this player.

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Units = require(Shared.Units)
local Weather = require(Shared.Weather)
local WorldFx = require(script.Parent.WorldFx)

local MPS = Units.METERS_PER_STUD

local WeatherController = {}
WeatherController.__index = WeatherController

-- How each kind of precipitation looks. fall: studs/s straight down; rate: particles/s
-- at full intensity; windK: how much the wind carries it.
local KINDS = {
	rain = {
		fall = 130, lifetime = 1.3, rate = 700, windK = 0.6, size = 0.18, squash = 3,
		color = Color3.fromRGB(200, 212, 228), transparency = 0.35, texture = nil :: string?,
	},
	snow = {
		fall = 14, lifetime = 5, rate = 380, windK = 1, size = 0.5, squash = 0,
		color = Color3.fromRGB(250, 252, 255), transparency = 0.1, texture = nil,
	},
	hail = {
		fall = 95, lifetime = 1.6, rate = 180, windK = 0.4, size = 0.35, squash = 0,
		color = Color3.fromRGB(240, 246, 250), transparency = 0, texture = nil,
	},
	dust = {
		fall = 3, lifetime = 3, rate = 70, windK = 1, size = 40, squash = 0,
		color = Color3.fromRGB(196, 158, 108), transparency = 0.45, texture = "rbxasset://textures/particles/smoke_main.dds",
	},
	ash = {
		fall = 5, lifetime = 3, rate = 60, windK = 1, size = 35, squash = 0,
		color = Color3.fromRGB(92, 86, 80), transparency = 0.4, texture = "rbxasset://textures/particles/smoke_main.dds",
	},
}

local function rng(): number
	return math.random()
end

function WeatherController.new(hazards: any, notify: (string) -> ())
	local self = setmetatable({}, WeatherController) :: any
	self.hazards = hazards
	self.notify = notify
	self.fc = nil
	self.optionId = "calm"
	self.schedule = Weather.newSchedule("calm", rng)
	self.state = Weather.current(self.schedule)
	self.applyTimer = 0
	self.eventTimer = 0
	self.emitters = {} :: { [string]: { part: BasePart, emitter: ParticleEmitter } }
	return self
end

-- From the menu: a preset id, "random" or "rotating".
function WeatherController:setOption(option: any)
	local id = if type(option) == "table" then option.id else tostring(option)
	self.optionId = id
	self.schedule = Weather.newSchedule(id, rng)
	self.state = Weather.current(self.schedule)
	self.applyTimer = 0
end

function WeatherController:attach(fc: any)
	self.fc = fc
end

-- "Heavy rain", or "Rotating: Heavy rain, next in 2:10".
function WeatherController:statusLine(): string
	local s = self.schedule
	local label = s.to.label
	if s.mode == "fixed" then
		return `Weather: {label}`
	end
	local left = math.ceil(Weather.secondsToChange(s))
	local mode = if s.mode == "random" then "Random" else "Rotating"
	return string.format("%s weather: %s, changes in %d:%02d", mode, label, left // 60, left % 60)
end

local function makeEmitter(kind: string): { part: BasePart, emitter: ParticleEmitter }
	local k = (KINDS :: any)[kind]
	local p = Instance.new("Part")
	p.Name = "Weather_" .. kind
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Transparency = 1
	p.Size = Vector3.new(180, 4, 180)
	local e = Instance.new("ParticleEmitter")
	if k.texture then
		e.Texture = k.texture
	end
	e.Shape = Enum.ParticleEmitterShape.Box
	e.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	e.EmissionDirection = Enum.NormalId.Bottom
	e.Color = ColorSequence.new(k.color)
	e.Size = if k.size > 5 then NumberSequence.new(k.size, k.size * 1.8) else NumberSequence.new(k.size)
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.1, k.transparency),
		NumberSequenceKeypoint.new(0.85, k.transparency),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Lifetime = NumberRange.new(k.lifetime * 0.8, k.lifetime)
	e.Rate = 0
	e.LightInfluence = 1
	e.Orientation = if k.squash > 0 then Enum.ParticleOrientation.VelocityParallel else Enum.ParticleOrientation.FacingCamera
	if k.squash > 0 then
		e.Squash = NumberSequence.new(k.squash)
	end
	if kind == "snow" then
		e.SpreadAngle = Vector2.new(25, 25)
		e.RotSpeed = NumberRange.new(-90, 90)
	elseif kind == "dust" or kind == "ash" then
		e.RotSpeed = NumberRange.new(-40, 40)
		e.Rotation = NumberRange.new(0, 360)
		e.SpreadAngle = Vector2.new(30, 30)
	end
	e.Parent = p
	p.Parent = Workspace.CurrentCamera
	return { part = p, emitter = e }
end

-- Keep each emitter upstream of the camera so its particles stream past the eye,
-- whatever speed you are flying: a particle of age a sits at
-- cam + (camVel - vp) * (tau - a), so they form a line through the camera.
function WeatherController:drawPrecip(precip: { [string]: number }, wind: Vector3)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local camPos = cam.CFrame.Position
	local camVel = Vector3.zero
	local fc = self.fc
	if fc and fc.alive and fc.core and fc.core.Parent then
		camVel = fc.core.AssemblyLinearVelocity
	end
	local windStuds = wind / MPS
	for kind, k in KINDS do
		local amount = precip[kind] or 0
		local rec = self.emitters[kind]
		if amount <= 0.01 then
			if rec then
				rec.emitter.Rate = 0
			end
			continue
		end
		if not rec or not rec.part.Parent then
			rec = makeEmitter(kind)
			self.emitters[kind] = rec
		end
		local vp = Vector3.new(0, -k.fall, 0) + windStuds * k.windK
		local speed = math.max(vp.Magnitude, 0.5)
		local tau = k.lifetime * 0.5
		local centre = camPos + camVel * tau - vp * tau
		-- the part's bottom face (-Y) points along vp
		local down = vp.Unit
		local any = if math.abs(down.Y) < 0.95 then Vector3.yAxis else Vector3.xAxis
		local right = any:Cross(-down).Unit
		local back = right:Cross(-down).Unit
		rec.part.CFrame = CFrame.fromMatrix(centre, right, -down, back)
		local e = rec.emitter
		e.Speed = NumberRange.new(speed)
		-- faster flight sweeps through more air, so fill the tube a bit more
		local sweep = math.clamp(1 + (camVel.Magnitude * MPS) / 120, 1, 3)
		e.Rate = k.rate * amount * sweep
	end
end

function WeatherController:rollEvents(state: any, dt: number)
	local fc = self.fc
	if not fc or not fc.alive or fc.crashed or not fc.core then
		return
	end
	local t = fc.telemetry
	if not t or t.onGround then
		return
	end
	local altM = fc.core.Position.Y * MPS
	local under = Weather.belowCloud(altM)
	if under <= 0 then
		return
	end
	local hz = self.hazards
	if rng() < Weather.chance(state.lightningPerMin, dt) * under then
		if rng() < 0.2 then
			self.notify(hz:lightning())
		else
			hz:nearbyLightning()
		end
	end
	if rng() < Weather.chance(state.hailPerMin, dt) * under then
		local msg = hz:hailHit()
		if msg then
			self.notify(msg)
		end
	end
	if rng() < Weather.chance(state.icingPerMin, dt) * under then
		local msg = hz:weatherIcing()
		if msg then
			self.notify(msg)
		end
	end
	-- blowing sand only low down
	if altM < 1500 and rng() < Weather.chance(state.dustPerMin, dt) then
		local msg = hz:dustIngest()
		if msg then
			self.notify(msg)
		end
	end
end

function WeatherController:update(dt: number)
	local state = Weather.step(self.schedule, dt)
	self.state = state
	if self.schedule.changed then
		self.notify(`The weather is changing: {self.schedule.to.label}. {self.schedule.to.hint or ""}`)
	end
	-- what the hazards add (dust storm, ash cloud, hail, the microburst's rain)
	local extra = self.hazards:atmosphere()
	local cam = Workspace.CurrentCamera
	local camAlt = if cam then cam.CFrame.Position.Y * MPS else 0
	local under = Weather.belowCloud(camAlt)
	local precip: { [string]: number } = {}
	for _, kind in Weather.PRECIP_KINDS do
		local v = ((state.precip or {})[kind] or 0) * under + (extra.precip[kind] or 0)
		precip[kind] = math.clamp(v, 0, 1)
	end
	self.applyTimer -= dt
	if self.applyTimer <= 0 then
		self.applyTimer = 0.2
		local shown = table.clone(state)
		shown.fog = math.clamp(state.fog + extra.fog, 0, 1.6)
		if extra.tint and extra.tintK > 0 then
			local a = state.tint or { 255, 255, 255 }
			local k = extra.tintK
			shown.tint = { a[1] + (extra.tint[1] - a[1]) * k, a[2] + (extra.tint[2] - a[2]) * k, a[3] + (extra.tint[3] - a[3]) * k }
			shown.dim = math.max(state.dim or 0, 0.2 * k)
		end
		WorldFx.setWeather(shown)
	end
	local wind = if cam then WorldFx.wind(cam.CFrame.Position, os.clock()) else Vector3.zero
	if self.fc and self.fc.windProvider and cam then
		wind = self.fc.windProvider(cam.CFrame.Position, self.fc.time or 0)
	end
	self:drawPrecip(precip, wind)
	self.eventTimer += dt
	if self.eventTimer >= 1 then
		self:rollEvents(state, self.eventTimer)
		self.eventTimer = 0
	end
end

return WeatherController
