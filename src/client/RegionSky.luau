--!strict
-- Local sky tint for the world regions: warm dusty haze over the desert, crisp blue
-- air in the Alps and the Arctic, bright clear light on the coral island and a grey
-- city haze over Lumina Bay. It eases in as the camera crosses into a region and back
-- out on the way home, and says the region's name when you arrive.
-- Only the atmosphere's colours and the colour grade's tint change, so the weather
-- (fog density and haze, set by WorldFx.setWeather) still works everywhere.

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Regions = require(Shared.Regions)
local HighSky = require(Shared.HighSky)
local Units = require(Shared.Units)

local RegionSky = {}
RegionSky.__index = RegionSky

local function rgb(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

local HOME = Regions.list[1].sky

-- Pure: the blended sky colours at (x, z) (Color3s), plus the region and its weight.
function RegionSky.colorsAt(x: number, z: number): (Color3, Color3, Color3, any, number)
	local r, w = Regions.skyAt(x, z)
	local sky = r.sky
	local function mix(a: { number }, b: { number }): Color3
		return rgb(a):Lerp(rgb(b), w)
	end
	return mix(HOME.color, sky.color), mix(HOME.decay, sky.decay), mix(HOME.tint, sky.tint), r, w
end

function RegionSky.new(notify: ((string) -> ())?)
	local self = setmetatable({}, RegionSky) :: any
	self.notify = notify
	self.timer = 0
	self.current = nil :: string?
	return self
end

function RegionSky:update(dt: number)
	self.timer -= dt
	if self.timer > 0 then
		return
	end
	self.timer = 0.25
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local p = cam.CFrame.Position
	local color, decay, tint, region, w = RegionSky.colorsAt(p.X, p.Z)
	-- Higher up, the air colour cools toward a deep blue (the dark dome is SpaceDome's).
	local high = HighSky.darkness(p.Y * Units.METERS_PER_STUD)
	if high > 0 then
		color = color:Lerp(rgb(HighSky.HIGH_COLOR), high)
		decay = decay:Lerp(rgb(HighSky.HIGH_DECAY), high)
	end
	local k = 0.25 -- ease toward the target over about a second
	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	if atm then
		atm.Color = atm.Color:Lerp(color, k)
		atm.Decay = atm.Decay:Lerp(decay, k)
	end
	local grade = Lighting:FindFirstChild("Grade")
	if grade and grade:IsA("ColorCorrectionEffect") then
		grade.TintColor = grade.TintColor:Lerp(tint, k)
	end
	-- Welcome message once you are properly inside a new region.
	local id = self.current
	if region.id == "home" then
		id = "home"
	elseif w > 0.5 then
		id = region.id
	end
	if id ~= self.current then
		self.current = id
		if id ~= "home" and self.notify then
			self.notify(`Welcome to {region.name}. {region.blurb}`)
		end
	end
end

return RegionSky
