--!strict
-- Near-space sky: as the camera climbs, a dome of dark, self-lit panels fades in above
-- the horizon (deep blue low down, almost black overhead), the sun stays visible with a
-- glow around it, and stars come out above about 50,000 ft in daylight.
-- Local only: the parts live under the camera, so nobody else sees them, and they
-- follow the camera every frame so they look infinitely far away.
-- The maths (curves, layout, opacity) is in Shared/HighSky and tested offline.

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local HighSky = require(Shared.HighSky)
local Units = require(Shared.Units)

local SpaceDome = {}

local STAR_COUNT = 160
local STAR_SIZE = 5 -- studs at 0.96 x dome radius: a bright pixel or two

local folder: Folder? = nil
local panels: { BasePart } = {}
local panelOffsets: { CFrame } = {}
local panelInfo: { { elev: number, dir: Vector3 } } = {}
local stars: { BasePart } = {}
local starOffsets: { CFrame } = {}
local starBright: { number } = {}
local allParts: { BasePart } = {}
local allOffsets: { CFrame } = {}
local cfBuffer: { CFrame } = {}
local visible = false
local styleTimer = 0
local started = false

local function rgb(t: { number }): Color3
	return Color3.fromRGB(math.floor(t[1] + 0.5), math.floor(t[2] + 0.5), math.floor(t[3] + 0.5))
end

local function makePart(name: string, size: Vector3, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = size
	p.Transparency = 1
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

local function build(cam: Camera)
	local f = Instance.new("Folder")
	f.Name = "SpaceDome"
	local R = HighSky.DOME_RADIUS
	for i, c in HighSky.cells() do
		local x, y, z = HighSky.direction(c.elev, c.az)
		local dir = Vector3.new(x, y, z)
		local pos = dir * R
		-- face the centre: the panel's flat side looks at the camera
		local up = if c.cap then Vector3.zAxis else Vector3.yAxis
		local offset = CFrame.lookAt(pos, Vector3.zero, up)
		local p = makePart("Panel" .. i, Vector3.new(c.width, c.height, 2), rgb(HighSky.panelColor(c.elev)))
		p.Parent = f
		table.insert(panels, p)
		table.insert(panelOffsets, offset)
		table.insert(panelInfo, { elev = c.elev, dir = dir })
	end
	for i, s in HighSky.stars(STAR_COUNT) do
		local pos = Vector3.new(s[1], s[2], s[3]) * (R * 0.96)
		local p = makePart("Star" .. i, Vector3.new(STAR_SIZE, STAR_SIZE, STAR_SIZE), Color3.fromRGB(255, 255, 255))
		p.Shape = Enum.PartType.Ball
		p.Parent = f
		table.insert(stars, p)
		table.insert(starOffsets, CFrame.new(pos))
		table.insert(starBright, s[4])
	end
	for i, p in panels do
		table.insert(allParts, p)
		table.insert(allOffsets, panelOffsets[i])
	end
	for i, p in stars do
		table.insert(allParts, p)
		table.insert(allOffsets, starOffsets[i])
	end
	f.Parent = cam
	folder = f
end

local function follow()
	local cam = Workspace.CurrentCamera
	if not cam or not visible then
		return
	end
	local at = cam.CFrame.Position
	for i, o in allOffsets do
		cfBuffer[i] = o + at
	end
	Workspace:BulkMoveTo(allParts, cfBuffer, Enum.BulkMoveMode.FireCFrameChanged)
end

-- Opacity and colours change slowly, so they are set a few times a second.
local function restyle()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	if not folder or folder.Parent ~= cam then
		-- a new camera (respawn): rebuild under it
		if folder then
			folder:Destroy()
		end
		panels, panelOffsets, panelInfo, stars, starOffsets, starBright, allParts, allOffsets, cfBuffer = {}, {}, {}, {}, {}, {}, {}, {}, {}
		build(cam)
	end
	local altM = (cam.CFrame.Position.Y) * Units.METERS_PER_STUD
	local f = HighSky.darkness(altM)
	local sun = Lighting:GetSunDirection()
	local day = HighSky.dayness(sun.Y)
	local show = f > 0 and day > 0
	if show ~= visible then
		visible = show
		if not show then
			for _, p in allParts do
				p.Transparency = 1
			end
		end
	end
	if not show then
		return
	end
	for i, p in panels do
		local info = panelInfo[i]
		local angle = math.deg(math.acos(math.clamp(info.dir:Dot(sun), -1, 1)))
		p.Transparency = 1 - HighSky.panelAlpha(f, day, info.elev, angle)
	end
	local sa = HighSky.starAlpha(f, day)
	for i, p in stars do
		p.Transparency = 1 - sa * starBright[i]
	end
end

function SpaceDome.start()
	if started then
		return
	end
	started = true
	-- After the flight camera (Camera + 1) so the dome sits exactly on this frame's view.
	RunService:BindToRenderStep("SpaceDome", Enum.RenderPriority.Camera.Value + 2, function(dt: number)
		styleTimer -= dt
		if styleTimer <= 0 then
			styleTimer = 0.2
			restyle()
		end
		follow()
	end)
end

-- For WorldFx and RegionSky: how dark the sky is at the camera right now (0..1).
function SpaceDome.darknessAtCamera(): number
	local cam = Workspace.CurrentCamera
	if not cam then
		return 0
	end
	return HighSky.darkness(cam.CFrame.Position.Y * Units.METERS_PER_STUD)
end

return SpaceDome
