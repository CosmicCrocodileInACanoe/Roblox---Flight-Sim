--!strict
-- Draws what every rocket in the world is doing, on this client: engine flames (longer
-- and wider in thin air), smoke trails low down, the parachute canopy, the glow of
-- re-entry heat, and the engine roar. It reads the rocket model's attributes, which the
-- server copies from its owner (and the owner sets locally too, so there is no delay):
--   Burning ("3,7": part indices whose engines are firing), Throttle (0..1),
--   Chute ("stowed" | "armed" | "open"), Heat (0..1), Air (0..1 air density).
-- The flame and canopy parts are local only and follow the rocket's root every frame.

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioConfig = require(Shared.AudioConfig)
local Rocket = require(Shared.Rocket)

local RocketFx = {}

type Entry = {
	model: Model,
	root: BasePart,
	flames: { { marker: Attachment, part: BasePart, fire: Fire, smoke: Smoke, light: PointLight, index: number } },
	canopy: { marker: Attachment, part: BasePart }?,
	glow: BasePart,
	glowFire: Fire,
	sound: Sound?,
	burningText: string,
	burning: { [number]: boolean },
	open: number,
}

local entries: { [Model]: Entry } = {}
local folder: Folder? = nil

local function fxFolder(): Folder
	if folder and folder.Parent then
		return folder
	end
	local f = Instance.new("Folder")
	f.Name = "RocketFxLocal"
	f.Parent = Workspace.CurrentCamera or Workspace
	folder = f
	return f
end

local function localPart(size: Vector3, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = material
	p.Transparency = 1
	p.Parent = fxFolder()
	return p
end

local function soundId(entry: any): string
	local id = entry.id
	if type(id) == "table" then
		id = id[1]
	end
	if type(id) ~= "string" or id == "" then
		return ""
	end
	if id:find("rbxasset") then
		return id
	end
	return "rbxassetid://" .. id
end

local function makeEntry(model: Model): Entry?
	local root = model.PrimaryPart or model:FindFirstChild("Root") :: BasePart?
	if not root then
		return nil
	end
	local e: Entry = {
		model = model,
		root = root,
		flames = {},
		canopy = nil,
		glow = localPart(Vector3.new(4, 4, 4), Color3.fromRGB(255, 120, 50), Enum.Material.Neon),
		glowFire = Instance.new("Fire"),
		sound = nil,
		burningText = "",
		burning = {},
		open = 0,
	}
	local gm = Instance.new("SpecialMesh")
	gm.MeshType = Enum.MeshType.Sphere
	gm.Parent = e.glow
	e.glowFire.Enabled = false
	e.glowFire.Color = Color3.fromRGB(255, 120, 40)
	e.glowFire.SecondaryColor = Color3.fromRGB(255, 220, 160)
	e.glowFire.Size = 18
	e.glowFire.Heat = 4
	e.glowFire.Parent = e.glow
	for _, m in root:GetChildren() do
		if m:IsA("Attachment") and m.Name == "Nozzle" then
			local d = (m:GetAttribute("FlameSize") :: number?) or 4
			local p = localPart(Vector3.new(d, d * 3, d), Color3.fromRGB(255, 176, 80), Enum.Material.Neon)
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = p
			local fire = Instance.new("Fire")
			fire.Enabled = false
			fire.Size = math.clamp(d * 1.6, 2, 30)
			fire.Heat = 0
			fire.Color = Color3.fromRGB(255, 150, 60)
			fire.SecondaryColor = Color3.fromRGB(255, 230, 150)
			fire.Parent = p
			local smoke = Instance.new("Smoke")
			smoke.Enabled = false
			smoke.Size = math.clamp(d * 1.5, 2, 40)
			smoke.Opacity = 0.3
			smoke.RiseVelocity = -10
			smoke.Color = Color3.fromRGB(228, 228, 228)
			smoke.Parent = p
			local light = Instance.new("PointLight")
			light.Enabled = false
			light.Range = math.clamp(d * 6, 12, 60)
			light.Brightness = 3
			light.Color = Color3.fromRGB(255, 180, 100)
			light.Parent = p
			table.insert(e.flames, {
				marker = m, part = p, fire = fire, smoke = smoke, light = light,
				index = (m:GetAttribute("PartIndex") :: number?) or 0,
			})
		elseif m:IsA("Attachment") and m.Name == "Chute" and not e.canopy then
			local w = (m:GetAttribute("Width") :: number?) or 30
			local color = if m:GetAttribute("Color") == "orange" then Color3.fromRGB(236, 120, 40) else Color3.fromRGB(240, 240, 240)
			local p = localPart(Vector3.new(w, w * 0.45, w), color, Enum.Material.Fabric)
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = p
			e.canopy = { marker = m, part = p }
		end
	end
	local id = soundId(AudioConfig.sounds.afterburner or AudioConfig.sounds.jetRumble)
	if id ~= "" then
		local s = Instance.new("Sound")
		s.SoundId = id
		s.Looped = true
		s.Volume = 0
		s.RollOffMaxDistance = 6000
		s.RollOffMinDistance = 60
		s.Parent = root
		s:Play()
		e.sound = s
	end
	return e
end

local function destroyEntry(e: Entry)
	for _, f in e.flames do
		f.part:Destroy()
	end
	if e.canopy then
		e.canopy.part:Destroy()
	end
	e.glow:Destroy()
	if e.sound then
		e.sound:Destroy()
	end
end

local function parseBurning(e: Entry, text: string)
	if text == e.burningText then
		return
	end
	e.burningText = text
	table.clear(e.burning)
	for n in string.gmatch(text, "%d+") do
		e.burning[tonumber(n) :: number] = true
	end
end

-- Which engines burn, as the text RocketFx reads (part indices joined by commas).
function RocketFx.burningText(s: any): string
	local list = {}
	if s.ignited and not s.crashed then
		local liquidLeft = Rocket.stageFuel(s)
		for i, id in s.design.parts do
			local p = Rocket.byId[id]
			if s.section[i] == s.bottom and p.thrust > 0 then
				if p.solid then
					if s.fuel[i] > 0 and not s.boosterGone[i] then
						table.insert(list, tostring(i))
					end
				elseif s.throttle > 0 and liquidLeft > 0 then
					table.insert(list, tostring(i))
				end
			end
		end
	end
	return table.concat(list, ",")
end

-- Liquid engines follow the throttle; solids are always full.
local function isSolid(model: Model, index: number): boolean
	local ids = model:GetAttribute("SolidParts")
	if type(ids) ~= "string" then
		return false
	end
	return string.find("," .. ids .. ",", "," .. index .. ",", 1, true) ~= nil
end

function RocketFx.update(dt: number)
	local rockets = Workspace:FindFirstChild("Rockets")
	local seen: { [Model]: boolean } = {}
	if rockets then
		for _, m in rockets:GetChildren() do
			if m:IsA("Model") then
				seen[m] = true
				local e = entries[m]
				if not e then
					local made = makeEntry(m)
					if made then
						entries[m] = made
						e = made
					end
				end
				if e then
					RocketFx.updateOne(e, dt)
				end
			end
		end
	end
	for m, e in entries do
		if not seen[m] or not m.Parent then
			destroyEntry(e)
			entries[m] = nil
		end
	end
end

function RocketFx.updateOne(e: Entry, dt: number)
	local m, root = e.model, e.root
	if not root.Parent then
		return
	end
	local rootCf = root.CFrame
	local throttle = (m:GetAttribute("Throttle") :: number?) or 0
	local air = (m:GetAttribute("Air") :: number?) or 1
	local heat = (m:GetAttribute("Heat") :: number?) or 0
	local chute = m:GetAttribute("Chute")
	parseBurning(e, (m:GetAttribute("Burning") :: string?) or "")
	local loud = 0
	local flicker = 0.92 + 0.08 * math.sin(os.clock() * 37)
	for _, f in e.flames do
		local on = e.burning[f.index] == true and f.marker.Parent ~= nil
		local thr = if isSolid(m, f.index) then 1 else throttle
		if on and thr > 0.02 then
			local d = (f.marker:GetAttribute("FlameSize") :: number?) or 4
			local vac = 1 - air
			local len = d * (1.6 + 3.2 * thr) * (1 + vac * 1.4) * flicker
			local wid = d * (0.8 + 0.15 * thr) * (1 + vac * 1.3)
			f.part.Size = Vector3.new(wid, len, wid)
			f.part.CFrame = rootCf * f.marker.CFrame * CFrame.new(0, -len / 2, 0)
			f.part.Transparency = 0.12 + vac * 0.35
			f.fire.Enabled = air > 0.05
			f.smoke.Enabled = air > 0.25
			f.light.Enabled = true
			loud = math.max(loud, thr)
		elseif f.part.Transparency < 1 then
			f.part.Transparency = 1
			f.fire.Enabled = false
			f.smoke.Enabled = false
			f.light.Enabled = false
		end
	end
	-- parachute canopy, unfolding over a second
	if e.canopy then
		local target = if chute == "open" and e.canopy.marker.Parent then 1 else 0
		e.open += math.clamp(target - e.open, -dt * 3, dt * 1.2)
		local c = e.canopy.part
		if e.open > 0.02 then
			local w = (e.canopy.marker:GetAttribute("Width") :: number?) or 30
			local k = 0.2 + 0.8 * e.open
			-- the canopy stays above the rocket, along the way it is hanging
			c.Size = Vector3.new(w * k, w * 0.45 * k, w * k)
			c.CFrame = rootCf * e.canopy.marker.CFrame * CFrame.new(0, w * 0.9 * k + 4, 0)
			c.Transparency = 0
		elseif c.Transparency < 1 then
			c.Transparency = 1
		end
	end
	-- re-entry glow around the base (the end facing the airflow when falling backwards)
	if heat > 0.25 then
		local vel = root.AssemblyLinearVelocity
		local ahead = if vel.Magnitude > 1 then vel.Unit else -rootCf.UpVector
		local size = 8 + heat * 10
		e.glow.Size = Vector3.new(size, size, size)
		e.glow.CFrame = CFrame.new(rootCf.Position + ahead * 2)
		e.glow.Transparency = 1 - math.clamp((heat - 0.25) * 1.2, 0, 0.7)
		e.glowFire.Enabled = true
	elseif e.glow.Transparency < 1 then
		e.glow.Transparency = 1
		e.glowFire.Enabled = false
	end
	if e.sound then
		local target = loud * (0.35 + 0.65 * air)
		e.sound.Volume += (target * 1.4 - e.sound.Volume) * math.min(1, dt * 4)
		e.sound.PlaybackSpeed = 0.55 + 0.15 * loud
	end
end

return RocketFx
