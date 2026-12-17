--!strict
-- The view from space, drawn only on this client. Above the map's top (Rocket.WORLD_TOP)
-- the rocket is shown far above the island and the game puts a model planet under it:
-- a blue sphere with continents, ice caps and clouds, a thin glowing atmosphere, a sun,
-- and a black sky with stars. The planet is sized and placed so it looks exactly as big
-- as the real (small) planet would from the rocket's height, and it turns under the
-- rocket as the rocket goes round.
--
-- Also: as the rocket climbs inside the map, the sky darkens a little toward space.

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rocket = require(Shared.Rocket)
local WorldFx = require(script.Parent.WorldFx)

local SpaceView = {}
SpaceView.__index = SpaceView

-- The model planet's radius in studs. Parts can't be bigger than 2048 studs, so the
-- spheres are 2048-stud parts made bigger with a mesh scale (looks only, no collisions).
SpaceView.RADIUS = 20480
local MESH_SCALE = SpaceView.RADIUS * 2 / 2048

type Feature = { part: BasePart, cf: CFrame }

local function sphereDir(lat: number, lon: number): Vector3
	local la, lo = math.rad(lat), math.rad(lon)
	-- planet frame: Y = up at the launch site, Z = downrange (the flight plane is Y-Z)
	return Vector3.new(math.sin(la), math.cos(lo) * math.cos(la), math.sin(lo) * math.cos(la))
end

-- Continents and clouds as (lat from the flight plane, angle round the planet from the
-- launch site, size). Lat 0 is right under the rocket's path.
local LAND = {
	{ 4, 0, 5200 }, { -10, 18, 4200 }, { 12, 40, 6000 }, { -6, 75, 3600 }, { 20, 110, 7000 },
	{ -18, 150, 5000 }, { 6, 190, 6500 }, { -12, 230, 4400 }, { 15, 265, 5600 }, { -4, 300, 3800 },
	{ 25, 330, 5200 }, { -30, 60, 4800 }, { 35, 200, 5400 }, { -35, 280, 5000 },
}
local CLOUDS = {
	{ 2, 10, 3200 }, { -8, 55, 4000 }, { 10, 95, 2800 }, { -2, 135, 3600 }, { 14, 175, 3000 },
	{ -10, 215, 3800 }, { 4, 250, 2600 }, { -14, 290, 3400 }, { 8, 320, 3000 }, { 0, 350, 2400 },
	{ 20, 30, 2800 }, { -22, 160, 3000 },
}

local function makePart(parent: Instance, color: Color3, material: Enum.Material, size: Vector3, scale: Vector3, transparency: number?): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = material
	p.Transparency = transparency or 0
	local m = Instance.new("SpecialMesh")
	m.MeshType = Enum.MeshType.Sphere
	m.Scale = scale
	m.Parent = p
	p.Parent = parent
	return p
end

-- A flat lens on the surface: a squashed sphere whose middle pokes just out of the ocean.
local function lens(parent: Instance, dir: Vector3, radius: number, lift: number, color: Color3, material: Enum.Material, transparency: number?): Feature
	local thick = radius * 0.1
	local size = Vector3.new(radius * 2, thick * 2, radius * 2)
	local scale = Vector3.one
	local partSize = size
	local biggest = math.max(size.X, size.Y, size.Z)
	if biggest > 2000 then
		local k = biggest / 2000
		partSize = size / k
		scale = Vector3.new(k, k, k)
	end
	local p = makePart(parent, color, material, partSize, scale, transparency)
	local up = dir.Unit
	local ref = if math.abs(up.X) < 0.9 then Vector3.xAxis else Vector3.zAxis
	local right = ref:Cross(up).Unit
	local centre = up * (SpaceView.RADIUS - thick + lift)
	return { part = p, cf = CFrame.fromMatrix(centre, right, up) }
end

function SpaceView.new()
	local self = setmetatable({}, SpaceView) :: any
	self.active = false
	self.saved = nil :: any
	self.folder = nil :: Folder?
	self.features = {} :: { Feature }
	self.ocean = nil :: BasePart?
	self.air = nil :: BasePart?
	self.sun = nil :: BasePart?
	self.grade = nil :: ColorCorrectionEffect?
	return self
end

function SpaceView:build()
	if self.folder then
		return
	end
	local f = Instance.new("Folder")
	f.Name = "SpaceView"
	f.Parent = Workspace.CurrentCamera or Workspace
	self.folder = f
	local s = MESH_SCALE
	self.ocean = makePart(f, Color3.fromRGB(28, 78, 160), Enum.Material.SmoothPlastic, Vector3.new(2048, 2048, 2048), Vector3.new(s, s, s))
	-- the atmosphere: a thin pale-blue glow just above the surface
	local a = s * 1.012
	self.air = makePart(f, Color3.fromRGB(120, 180, 255), Enum.Material.Neon, Vector3.new(2048, 2048, 2048), Vector3.new(a, a, a), 0.86)
	for i, c in LAND do
		local green = if i % 3 == 0 then Color3.fromRGB(150, 130, 90) else Color3.fromRGB(70, 128, 62)
		table.insert(self.features, lens(f, sphereDir(c[1], c[2]), c[3], 25, green, Enum.Material.Grass))
	end
	for _, pole in { 90, -90 } do
		table.insert(self.features, lens(f, sphereDir(pole, 0), 7000, 30, Color3.fromRGB(240, 244, 250), Enum.Material.Snow))
	end
	for _, c in CLOUDS do
		table.insert(self.features, lens(f, sphereDir(c[1], c[2]), c[3], 90, Color3.fromRGB(250, 250, 252), Enum.Material.SmoothPlastic, 0.15))
	end
	self.sun = makePart(f, Color3.fromRGB(255, 244, 214), Enum.Material.Neon, Vector3.new(2048, 2048, 2048), Vector3.new(0.3, 0.3, 0.3))
	self:setVisible(false)
end

function SpaceView:setVisible(on: boolean)
	local f = self.folder
	if not f then
		return
	end
	for _, d in f:GetChildren() do
		if d:IsA("BasePart") then
			(d :: any).LocalTransparencyModifier = if on then 0 else 1
		end
	end
end

local function saveLighting(): any
	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	local sky = Lighting:FindFirstChildOfClass("Sky")
	local clouds = Workspace.Terrain:FindFirstChildOfClass("Clouds")
	return {
		clock = Lighting.ClockTime,
		ambient = Lighting.Ambient,
		outdoor = Lighting.OutdoorAmbient,
		brightness = Lighting.Brightness,
		exposure = Lighting.ExposureCompensation,
		fogEnd = Lighting.FogEnd,
		atm = atm,
		atmDensity = if atm then atm.Density else nil,
		atmHaze = if atm then atm.Haze else nil,
		sky = sky,
		celestial = if sky then sky.CelestialBodiesShown else nil,
		stars = if sky then sky.StarCount else nil,
		clouds = clouds,
		cloudsOn = if clouds then clouds.Enabled else nil,
	}
end

-- Space lighting: a black night sky full of stars, no haze or clouds, and a bright
-- ambient light so the rocket and the planet are clearly lit.
function SpaceView:enter()
	if self.active then
		return
	end
	self:build()
	self.active = true
	self.saved = saveLighting()
	WorldFx.inSpace = true
	Lighting.ClockTime = 0
	Lighting.Ambient = Color3.fromRGB(120, 122, 130)
	Lighting.OutdoorAmbient = Color3.fromRGB(170, 172, 180)
	Lighting.Brightness = 3
	Lighting.ExposureCompensation = 0.4
	local sv = self.saved
	if sv.atm then
		sv.atm.Density = 0
		sv.atm.Haze = 0
	end
	if sv.sky then
		sv.sky.CelestialBodiesShown = false
		sv.sky.StarCount = 5000
	end
	if sv.clouds then
		sv.clouds.Enabled = false
	end
	self:setVisible(true)
end

function SpaceView:exit()
	if not self.active then
		return
	end
	self.active = false
	WorldFx.inSpace = false
	self:setVisible(false)
	local sv = self.saved
	if sv then
		Lighting.ClockTime = sv.clock
		Lighting.Ambient = sv.ambient
		Lighting.OutdoorAmbient = sv.outdoor
		Lighting.Brightness = sv.brightness
		Lighting.ExposureCompensation = sv.exposure
		if sv.atm and sv.atm.Parent then
			sv.atm.Density = sv.atmDensity
			sv.atm.Haze = sv.atmHaze
		end
		if sv.sky and sv.sky.Parent then
			sv.sky.CelestialBodiesShown = sv.celestial
			sv.sky.StarCount = sv.stars
		end
		if sv.clouds and sv.clouds.Parent then
			sv.clouds.Enabled = sv.cloudsOn
		end
	end
	self.saved = nil
end

-- anchor: the rocket's base in the world (studs). h: height (m). phi: how far round the
-- planet (rad). The planet turns about the world X axis because downrange is +Z.
function SpaceView:update(anchor: Vector3, h: number, phi: number)
	if not self.active or not self.ocean then
		return
	end
	local R = Rocket.PLANET_RADIUS
	local dist = SpaceView.RADIUS * (R + math.max(h, 0)) / R
	local centre = anchor - Vector3.new(0, dist, 0)
	local spin = CFrame.new(centre) * CFrame.Angles(-phi, 0, 0)
	self.ocean.CFrame = spin
	if self.air then
		self.air.CFrame = spin
	end
	for _, f in self.features do
		f.part.CFrame = spin * f.cf
	end
	if self.sun then
		-- the sun sits still in the sky of the orbit, so it wheels round as you go
		local dir = (CFrame.Angles(-phi, 0, 0) * Vector3.new(0, 0.35, -1)).Unit
		self.sun.CFrame = CFrame.new(anchor + dir * 30000)
	end
end

-- Inside the map: deepen the sky as the rocket climbs (0 on the ground, full at the top).
function SpaceView:updateClimb(h: number)
	local k = math.clamp(h / Rocket.WORLD_TOP, 0, 1)
	if k <= 0.02 then
		if self.grade then
			self.grade:Destroy()
			self.grade = nil
		end
		return
	end
	if not self.grade then
		local g = Instance.new("ColorCorrectionEffect")
		g.Name = "RocketClimb"
		g.Parent = Workspace.CurrentCamera
		self.grade = g
	end
	local g = self.grade :: ColorCorrectionEffect
	g.Brightness = -0.18 * k
	g.Contrast = 0.12 * k
	g.TintColor = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(170, 190, 255), k)
end

function SpaceView:destroy()
	self:exit()
	if self.grade then
		self.grade:Destroy()
		self.grade = nil
	end
	if self.folder then
		self.folder:Destroy()
		self.folder = nil
	end
	self.features = {}
end

return SpaceView
