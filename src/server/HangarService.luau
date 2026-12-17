--!strict
-- The hangar on the server: checks a design a player saved, turns it into an aircraft
-- config (Shared.Hangar), registers it so it can be spawned, and tells every client
-- through two player attributes (HangarDesign: the encoded design; HangarAircraftId: the
-- registry id it flies under). Clients build the same config from the same design, so
-- nothing but the short design string crosses the network. The design is saved with the
-- player's progress and comes back next time.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Hangar = require(Shared.Hangar)
local Registry = require(Shared.AircraftRegistry)

local HangarService = {}

local revs: { [number]: number } = {}
local lastSave: { [Player]: number } = {}
local progress: any = nil

local function apply(p: Player, design: any, save: boolean): string
	-- round-trip through the text form so the server holds exactly what clients decode
	local encoded = Hangar.encode(design)
	local d = Hangar.decode(encoded)
	local uid = p.UserId
	revs[uid] = (revs[uid] or 0) + 1
	local id = Hangar.idFor(uid, revs[uid])
	local cfg = Hangar.toConfig(d, id)
	Registry.register(id, cfg)
	-- the design first, then the id: clients act when the id changes
	p:SetAttribute("HangarDesign", encoded)
	p:SetAttribute("HangarAircraftId", id)
	if save and progress then
		progress.setHangarDesign(p, encoded)
	end
	return id
end

function HangarService.init(remotes: Folder, progressService: any)
	progress = progressService
	;(remotes:FindFirstChild("SaveDesign") :: RemoteEvent).OnServerEvent:Connect(function(p: Player, raw: any)
		local now = os.clock()
		if lastSave[p] and now - lastSave[p] < 1 then
			return -- (one save a second is plenty)
		end
		lastSave[p] = now
		if type(raw) ~= "table" then
			return
		end
		local ok, err = pcall(apply, p, Hangar.sanitize(raw), true)
		if not ok then
			warn("[Hangar] could not save a design for " .. p.Name .. ": " .. tostring(err))
		end
	end)
	-- the saved design comes back when the player's progress loads
	progressService.onLoaded(function(p: Player, _data: any)
		local s = progressService.hangarDesign(p)
		if s and p.Parent then
			local ok, err = pcall(apply, p, Hangar.decode(s), false)
			if not ok then
				warn("[Hangar] could not load the saved design for " .. p.Name .. ": " .. tostring(err))
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		lastSave[p] = nil
	end)
end

-- May this player fly this aircraft id? (Your own hangar planes only.)
function HangarService.canFly(p: Player, id: string): boolean
	return Hangar.isCustomId(id) and Hangar.ownerOf(id) == p.UserId and Registry.get(id) ~= nil
end

return HangarService
