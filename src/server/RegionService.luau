--!strict
-- Builds each world region (Regions.luau) only when someone heads its way: its land, its
-- airport, its town and its trees. With 20 regions spread over the sea, building them all
-- at start-up would hold up the server and fill every client with parts that nobody near
-- them can see, so a server only ever holds the regions its players have flown to.
--
-- A region is built when a player (in an aircraft or on foot) comes within BUILD_RADIUS of
-- its rectangle, or when someone picks one of its airports in the menu (the spawn waits
-- for it). Regions stay built once they are built. Ground contact never depends on the
-- parts (the flight model uses WorldGen.meshHeight), so a region that is still being
-- built is already solid.
--
-- Each region's state is mirrored on ReplicatedStorage as the attribute
-- "Region_<id>" = "building" | "built", which clients use to hold back people on foot
-- until the town is there.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Regions = require(Shared.Regions)
local RegionStream = require(Shared.RegionStream)

local World = script.Parent:WaitForChild("World")
local TerrainBuilder = require(World.TerrainBuilder)
local AirportBuilder = require(World.AirportBuilder)
local CityBuilder = require(World.CityBuilder)
local RegionScenery = require(World.RegionScenery)

local RegionService = {}

local state: { [string]: string } = {} -- id -> "queued" | "building" | "built"
local queue: { string } = {}
local running = false
local folders: { world: Instance, airports: Instance, scenery: Instance }? = nil

local function setState(id: string, s: string)
	state[id] = s
	ReplicatedStorage:SetAttribute(RegionStream.attribute(id), if s == "built" then "built" else "building")
end

local function build(r: any)
	local f = folders :: any
	local t0 = os.clock()
	setState(r.id, "building")
	local land = TerrainBuilder.buildRegion(f.world, r)
	for _, id in r.airports do
		AirportBuilder.build(id, f.airports)
	end
	local town = CityBuilder.buildRegion(r.id, f.scenery, f.world)
	local regionFolder = f.scenery:FindFirstChild("Regions")
	if not regionFolder then
		regionFolder = Instance.new("Folder")
		regionFolder.Name = "Regions"
		regionFolder.Parent = f.scenery
	end
	local trees = RegionScenery.buildRegion(r, regionFolder)
	setState(r.id, "built")
	print(string.format("[World] built %s: %d land, %d town, %d trees and landmarks in %.1fs", r.name, land, town, trees, os.clock() - t0))
end

local function runQueue()
	running = true
	while #queue > 0 do
		local id = table.remove(queue, 1) :: string
		local r = Regions.byId[id]
		local ok, err = pcall(build, r)
		if not ok then
			warn("[World] building " .. id .. " failed: " .. tostring(err))
			setState(id, "built") -- don't leave spawns waiting forever
		end
	end
	running = false
end

-- Ask for a region to be built (does nothing if it is built or on its way).
function RegionService.request(id: string)
	local r = Regions.byId[id]
	if not r or not r.rect or state[id] ~= nil then
		return
	end
	state[id] = "queued"
	table.insert(queue, id)
	ReplicatedStorage:SetAttribute(RegionStream.attribute(id), "building")
	if folders and not running then
		task.spawn(runQueue)
	end
end

function RegionService.isBuilt(id: string): boolean
	local r = Regions.byId[id]
	return r == nil or r.rect == nil or state[id] == "built"
end

-- The first unbuilt region among these airports' regions (nil when all are ready).
function RegionService.pendingFor(airportIds: { string? }): any?
	for _, a in airportIds do
		local r = if a then Regions.byAirport[a] else nil
		if r and r.rect and state[r.id] ~= "built" then
			return r
		end
	end
	return nil
end

-- Yield until every region these airports belong to is built (requesting them first).
function RegionService.waitFor(airportIds: { string? })
	while true do
		local r = RegionService.pendingFor(airportIds)
		if not r then
			return
		end
		RegionService.request(r.id)
		ReplicatedStorage:GetAttributeChangedSignal(RegionStream.attribute(r.id)):Wait()
	end
end

local function playerPosition(p: Player, aircraftFolder: Instance?): Vector3?
	if aircraftFolder then
		for _, m in aircraftFolder:GetChildren() do
			if m:IsA("Model") and m:GetAttribute("OwnerUserId") == p.UserId and m.PrimaryPart then
				return m.PrimaryPart.Position
			end
		end
	end
	local character = p.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if root then root.Position else nil
end

-- Start building on demand. `world` holds the terrain, `airports` the airport models and
-- `scenery` the towns and trees. Call after stage 1 of the world build.
function RegionService.init(world: Instance, airports: Instance, scenery: Instance)
	folders = { world = world, airports = airports, scenery = scenery }
	if #queue > 0 and not running then
		task.spawn(runQueue)
	end
	task.spawn(function()
		while true do
			local aircraftFolder = workspace:FindFirstChild("Aircraft")
			for _, p in Players:GetPlayers() do
				local pos = playerPosition(p, aircraftFolder)
				if pos then
					for _, id in RegionStream.toBuild(pos.X, pos.Z) do
						RegionService.request(id)
					end
				end
			end
			task.wait(1)
		end
	end)
end

return RegionService
