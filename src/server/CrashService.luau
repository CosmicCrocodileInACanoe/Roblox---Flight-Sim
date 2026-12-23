--!strict
-- Server half of the crash system (pure maths lives in Shared/Crash):
--   * dents:     ReportImpact -> crumple the parts near the contact point (replicates).
--   * sections:  ReportSection -> tear a break-point section off a component as debris
--                that keeps the aircraft's momentum.
--   * breakup:   tracked debris splits again on hard secondary impacts, within budgets.
--   * effects:   CrashFx broadcasts sparks/shards so everyone sees them.
--
-- Rewelding: a dented part's WeldConstraints are removed, the part is moved, and new
-- WeldConstraints are made to the same partners. Nothing else in the assembly moves.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Crash = require(Shared.Crash)
local SoftBody = require(Shared.SoftBody)
local Wreckage = require(Shared.Wreckage)
local Damage = require(Shared.Damage)
local GameConfig = require(Shared.GameConfig)
local Registry = require(Shared.AircraftRegistry)
local Units = require(Shared.Units)

local S = Units.STUDS_PER_METER
local MPS = Units.METERS_PER_STUD
local CC = GameConfig.crash

local CrashService = {}

export type Hooks = {
	remotes: Folder,
	debrisFolder: Folder,
	getAircraft: (Player) -> Model?,
	registerDebris: (Player, Model) -> (),
	maxRecentSpeed: (Player, number) -> number, -- m/s
	groundBelow: ((Vector3, number) -> Vector3?)?, -- tests only: stands in for the raycast
}

local hooks: Hooks
local crumpleBudget: { [Player]: number } = {}
local splitBudget = 0

type Piece = {
	model: Model,
	owner: Player,
	profile: Crash.Profile,
	state: Crash.PieceState,
	lastV: Vector3?,
	lastFx: number,
	born: number,
}
local pieces: { [Model]: Piece } = {}

local function v3(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function finiteV(v: Vector3): boolean
	return v.X == v.X and v.Y == v.Y and v.Z == v.Z and v.Magnitude < 1e6
end

local function fx(kind: string, pos: Vector3, intensity: number, vel: Vector3?, except: Player?)
	local r = hooks.remotes:FindFirstChild("CrashFx") :: RemoteEvent?
	if not r then
		return
	end
	for _, pl in Players:GetPlayers() do
		if pl ~= except then
			r:FireClient(pl, kind, pos, intensity, vel)
		end
	end
end

-- Parts of a component that can dent or tear: visible, welded, not the joint root/seat.
local function componentParts(compModel: Instance): { BasePart }
	local out = {}
	for _, d in compModel:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Root" and not d:IsA("Seat") and not d:IsA("VehicleSeat") and d.Transparency < 1 then
			table.insert(out, d)
		end
	end
	return out
end

-- The same without the small detail parts (attribute FineDetail: panel lines, handles,
-- latches), which are too thin to dent.
local function structure(compModel: Instance): { BasePart }
	local out = {}
	for _, p in componentParts(compModel) do
		if not p:GetAttribute("FineDetail") then
			table.insert(out, p)
		end
	end
	return out
end

-- Small detail parts near a hit are knocked off, not dented: a panel line hanging in the
-- air over a dent would look wrong. With no point, all of them go. Cheap for the crash
-- too: hundreds of parts fewer to weld and throw around.
local function stripFine(container: Instance, pointW: Vector3?, radius: number?)
	for _, d in container:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("FineDetail") then
			if not pointW or (d.Position - pointW).Magnitude < (radius or 0) then
				d:Destroy()
			end
		end
	end
end

-- Move one welded part to `newCF`, keeping it welded to the same partners.
local function reweldTo(part: BasePart, newCF: CFrame): boolean
	-- A part driven by a Motor6D/Weld (gear leg, control surface) stays joined to the
	-- aircraft after its welds go, and moving it would move the whole aircraft. Skip it.
	for _, j in part:GetJoints() do
		if j:IsA("JointInstance") and j.Part1 == part then
			return false
		end
	end
	local partners = {}
	for _, j in part:GetJoints() do
		if j:IsA("WeldConstraint") then
			local other = if j.Part0 == part then j.Part1 else j.Part0
			if other then
				table.insert(partners, other)
			end
			j:Destroy()
		end
	end
	if #partners == 0 then
		return false
	end
	part.CFrame = newCF
	for _, other in partners do
		local w = Instance.new("WeldConstraint")
		w.Name = "Weld"
		w.Part0 = other
		w.Part1 = part
		w.Parent = part
	end
	return true
end

-- Dents -------------------------------------------------------------------------------
function CrashService.crumple(model: Model, cfg: any, compName: string, pointM: Vector3, dirBody: Vector3, dv: number): number
	local core = model.PrimaryPart
	local compModel = model:FindFirstChild(compName)
	if not core or not compModel then
		return 0
	end
	local profile = Crash.profiles(cfg)[compName]
	local depth = Crash.dentDepth(profile, dv)
	if depth <= 0 then
		return 0
	end
	local coreCF = core.CFrame
	local list: { Crash.CrumplePart } = {}
	local byId: { [number]: BasePart } = {}
	for i, p in structure(compModel) do
		local lp = coreCF:PointToObjectSpace(p.Position) * MPS
		byId[i] = p
		table.insert(list, { id = i, pos = { lp.X, lp.Y, lp.Z }, dent = (p:GetAttribute("DentM") :: number?) or 0 })
	end
	local seed = math.floor(os.clock() * 1000) % 100000 + #list
	local moves = Crash.crumple(profile, list, { pointM.X, pointM.Y, pointM.Z }, { dirBody.X, dirBody.Y, dirBody.Z }, depth, seed)
	if #moves > 0 then
		stripFine(compModel, coreCF:PointToWorldSpace(pointM * S), profile.dentRadius * 0.8 * S)
	end
	local dark = Color3.fromRGB(64, 64, 70)
	for _, m in moves do
		local part = byId[m.id]
		local offsetW = coreCF:VectorToWorldSpace(v3(m.offset) * S)
		local newCF = (part.CFrame + offsetW) * CFrame.Angles(m.twist[1], m.twist[2], m.twist[3])
		if reweldTo(part, newCF) then
			local amount = v3(m.offset).Magnitude
			part:SetAttribute("DentM", ((part:GetAttribute("DentM") :: number?) or 0) + amount)
			part.Color = part.Color:Lerp(dark, CC.scuffDarken * m.weight * math.min(1, amount / profile.maxDent))
		end
	end
	return #moves
end

-- Bending -----------------------------------------------------------------------------
-- Bends a wing/tail/nose like a beam (see Shared/SoftBody). Control surfaces hang off an
-- invisible Mount -> Motor6D -> Hinge; moving the Mount carries the surface with it, so
-- Hinge parts and the parts welded to them "ride" instead of being moved directly.
function CrashService.bend(model: Model, cfg: any, compName: string, pointM: Vector3, dirBody: Vector3, dv: number, toughness: number?): number
	local core = model.PrimaryPart
	local compModel = model:FindFirstChild(compName)
	if not core or not compModel then
		return 0
	end
	local kind = Crash.kind(compName)
	local bp = SoftBody.bendProfile(cfg, compName, kind)
	local point = { pointM.X, pointM.Y, pointM.Z }
	local axis = SoftBody.beamAxis(cfg, compName, kind, point)
	if not bp or not axis then
		return 0
	end
	local tough = toughness or 1
	if tough ~= 1 then
		local t: any = table.clone(bp :: any)
		t.bendThreshold *= tough
		bp = t
	end
	local driven: { [BasePart]: boolean } = {}
	for _, d in compModel:GetDescendants() do
		if d:IsA("Motor6D") and d.Part1 then
			driven[d.Part1 :: BasePart] = true
		end
	end
	local parts: { BasePart } = {}
	local list: { SoftBody.BendPart } = {}
	local isRider: { [BasePart]: boolean } = {}
	local coreCF = core.CFrame
	for _, d in compModel:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Root" and not d:IsA("Seat") and not d:IsA("VehicleSeat") then
			local rider = driven[d] == true
			if not rider then
				for _, j in d:GetJoints() do
					if j:IsA("WeldConstraint") then
						local other = if j.Part0 == d then j.Part1 else j.Part0
						if other and driven[other :: BasePart] then
							rider = true
							break
						end
					end
				end
			end
			table.insert(parts, d)
			isRider[d] = rider
			local lp = coreCF:PointToObjectSpace(d.Position) * MPS
			table.insert(list, { id = #parts, pos = { lp.X, lp.Y, lp.Z } })
		end
	end
	local already = {
		bentDeg = (model:GetAttribute("BendDeg_" .. compName) :: number?) or 0,
		crushed = (model:GetAttribute("CrushM_" .. compName) :: number?) or 0,
	}
	local res = SoftBody.bend(bp, list, axis, point, { dirBody.X, dirBody.Y, dirBody.Z }, dv, already)
	if #res.moves == 0 then
		return 0
	end
	model:SetAttribute("BendDeg_" .. compName, already.bentDeg + res.bentDeg)
	model:SetAttribute("CrushM_" .. compName, already.crushed + res.crushed)
	-- Targets from the original poses, then movers first, riders checked afterwards.
	local targets: { [BasePart]: CFrame } = {}
	for _, mv in res.moves do
		local part = parts[mv.id]
		local pivotW = coreCF:PointToWorldSpace(v3(mv.pivot) * S)
		local rotW = coreCF:VectorToWorldSpace(v3(mv.rotation))
		local angle = rotW.Magnitude
		local r = if angle > 1e-6 then CFrame.fromAxisAngle(rotW / angle, angle) else CFrame.identity
		local tW = coreCF:VectorToWorldSpace(v3(mv.translate) * S)
		targets[part] = (CFrame.new(pivotW) * r * CFrame.new(-pivotW) * part.CFrame) + tW
	end
	local moved = 0
	for part, cf in targets do
		if not isRider[part] and reweldTo(part, cf) then
			moved += 1
		end
	end
	for part, cf in targets do
		if isRider[part] and (part.Position - cf.Position).Magnitude > 0.05 then
			reweldTo(part, cf)
		end
	end
	return moved
end

-- Collapse ------------------------------------------------------------------------------
-- With break-apart off, a component whose health runs out stays on and collapses: wings
-- and tailplanes droop from the root, the fin leans over, and a wrecked centre fuselage
-- breaks its back (nose and tail sag). Each component collapses once.
local function rootPoint(model: Model, compName: string, axis: SoftBody.Vec, zone: number): Vector3?
	local core = model.PrimaryPart
	local compModel = model:FindFirstChild(compName)
	if not core or not compModel then
		return nil
	end
	local a = v3(axis)
	local sMin, best = math.huge, nil
	for _, d in compModel:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Root" then
			local lp = core.CFrame:PointToObjectSpace(d.Position) * MPS
			local sv = lp:Dot(a)
			if sv < sMin then
				sMin, best = sv, lp
			end
		end
	end
	if not best then
		return nil
	end
	return best + a * zone
end

function CrashService.collapse(model: Model, cfg: any, compName: string)
	local key = "Collapsed_" .. compName
	if model:GetAttribute(key) then
		return
	end
	model:SetAttribute(key, true)
	local kind = Crash.kind(compName)
	if compName == "Fuselage" then
		for _, sec in { "ForwardFuselage", "AftFuselage" } do
			if cfg.components[sec] and model:GetAttribute("Dmg_" .. sec) ~= "detached" then
				local bp = SoftBody.bendProfile(cfg, sec, "fuselage")
				local axis = SoftBody.beamAxis(cfg, sec, "fuselage", { 0, 0, 0 })
				if bp and axis then
					local pt = rootPoint(model, sec, axis, bp.bendZone * 0.5)
					if pt then
						CrashService.bend(model, cfg, sec, pt, Vector3.new(0, -1, 0), bp.bendThreshold + 12 / bp.bendPerMps)
					end
				end
			end
		end
		return
	end
	local bp = SoftBody.bendProfile(cfg, compName, kind)
	local ref = cfg.components[compName].ref or { 0, 0, 0 }
	local axis = SoftBody.beamAxis(cfg, compName, kind, ref)
	if not bp or not axis then
		return
	end
	local pt = rootPoint(model, compName, axis, bp.bendZone)
	if not pt then
		return
	end
	local dir = if axis[2] > 0.5 then Vector3.new(if math.random() < 0.5 then -1 else 1, 0, 0) else Vector3.new(0, -1, 0)
	CrashService.bend(model, cfg, compName, pt, dir, bp.bendThreshold + 25 / bp.bendPerMps)
end

-- Debris tracking -----------------------------------------------------------------------
function CrashService.track(owner: Player, debris: Model, profile: Crash.Profile, integrity: number?, site: Vector3?)
	local count = 0
	for _, d in debris:GetDescendants() do
		if d:IsA("BasePart") then
			count += 1
		end
	end
	pieces[debris] = {
		model = debris, owner = owner, profile = profile,
		state = { integrity = integrity or profile.integrity, parts = count },
		lastV = nil, lastFx = 0, born = os.clock(),
	}
	local anchor = debris.PrimaryPart
	if anchor then
		CrashService.settle(anchor, debris, site)
	end
end

-- Give a freshly separated assembly the velocity it had as part of the parent at that
-- point, plus a push away from the break (m/s).
local function inherit(anchor: BasePart, v: Vector3, w: Vector3, origin: Vector3, away: Vector3, pushMps: number)
	local r = anchor.Position - origin
	local nv = Crash.inheritVelocity({ v.X, v.Y, v.Z }, { w.X, w.Y, w.Z }, { r.X, r.Y, r.Z }, { away.X, away.Y, away.Z }, pushMps * S)
	local vel = v3(nv)
	if finiteV(vel) then
		anchor.AssemblyLinearVelocity = vel
		anchor.AssemblyAngularVelocity = w + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 1.5
	end
end

-- Wreckage grips the ground and barely bounces (Crash.DEBRIS), keeping the part's weight.
function CrashService.makeGritty(part: BasePart)
	local D = Crash.DEBRIS
	local ok, cur = pcall(function(): any
		return part.CurrentPhysicalProperties
	end)
	local density = if ok and cur and type(cur.Density) == "number" then cur.Density else 0.7
	pcall(function()
		part.CustomPhysicalProperties = PhysicalProperties.new(density, D.friction, D.elasticity, 5, 5)
	end)
end

local function prepareDebrisPart(part: BasePart, ownerId: number)
	if part.CanCollide then
		part.Massless = false
	end
	CrashService.makeGritty(part)
	part.CollisionGroup = GameConfig.CollisionGroups.Debris
	part:SetAttribute("DebrisOwner", ownerId)
end

-- Move `group` into a new debris model welded to one anchor. Joints from the group to
-- parts outside it are destroyed. Returns the model (unparented) and its anchor.
local function carve(group: { BasePart }, name: string, ownerId: number): (Model, BasePart)
	local inGroup: { [BasePart]: boolean } = {}
	local anchor = group[1]
	local best = -1
	for _, p in group do
		inGroup[p] = true
		local vol = p.Size.X * p.Size.Y * p.Size.Z
		if p.CanCollide and vol > best then
			anchor, best = p, vol
		end
	end
	for _, p in group do
		for _, j in p:GetJoints() do
			local a: Instance? = nil
			local b: Instance? = nil
			if j:IsA("WeldConstraint") then
				a, b = j.Part0, j.Part1
			elseif j:IsA("JointInstance") then
				a, b = j.Part0, j.Part1
			else
				continue
			end
			local other = if a == p then b else a
			if other and not inGroup[other :: BasePart] then
				j:Destroy()
			end
		end
	end
	local m = Instance.new("Model")
	m.Name = name
	m:SetAttribute("DebrisOwner", ownerId)
	for _, p in group do
		p.Parent = m
		prepareDebrisPart(p, ownerId)
		if p ~= anchor then
			local linked = false
			for _, j in p:GetJoints() do
				if j:IsA("WeldConstraint") or j:IsA("JointInstance") then
					linked = true
					break
				end
			end
			if not linked then
				local w = Instance.new("WeldConstraint")
				w.Name = "Weld"
				w.Part0 = anchor
				w.Part1 = p
				w.Parent = p
			end
		end
	end
	m.PrimaryPart = anchor
	return m, anchor
end

-- Break points ----------------------------------------------------------------------------
function CrashService.breakSection(p: Player, model: Model, cfg: any, compName: string, section: Crash.Section): Model?
	local core = model.PrimaryPart
	local compModel = model:FindFirstChild(compName)
	if not core or not compModel then
		return nil
	end
	local coreCF = core.CFrame
	local list: { Crash.CrumplePart } = {}
	local byId: { [number]: BasePart } = {}
	for i, part in componentParts(compModel) do
		local lp = coreCF:PointToObjectSpace(part.Position) * MPS
		byId[i] = part
		table.insert(list, { id = i, pos = { lp.X, lp.Y, lp.Z } })
	end
	local insideIds = Crash.partition(section, list)
	if #insideIds == 0 then
		return nil
	end
	local group: { BasePart } = {}
	local seen: { [BasePart]: boolean } = {}
	for _, id in insideIds do
		local part = byId[id]
		seen[part] = true
		table.insert(group, part)
	end
	-- Control surfaces hinge on a panel; they go with their panel.
	for _, part in componentParts(compModel) do
		if not seen[part] then
			for _, j in part:GetJoints() do
				if j:IsA("Motor6D") and j.Part0 and seen[j.Part0 :: BasePart] then
					seen[part] = true
					table.insert(group, part)
					break
				end
			end
		end
	end
	local v, w = core.AssemblyLinearVelocity, core.AssemblyAngularVelocity
	local origin = core.Position
	local debris, anchor = carve(group, `Debris_{p.UserId}_{compName}_{section.id}`, p.UserId)
	debris.Parent = hooks.debrisFolder
	-- Ragged edges on both sides of the tear: torn skin and broken ribs, not a clean cut.
	local nW = coreCF:VectorToWorldSpace(v3(section.normal))
	local planeW = coreCF:PointToWorldSpace(v3(section.normal) * (section.offset * S))
	CrashService.tearEdge(p, debris, anchor, planeW, nW, v, w, origin)
	local compRoot = compModel:FindFirstChild("Root")
	if compRoot and compRoot:IsA("BasePart") then
		CrashService.tearEdge(p, compModel, compRoot, planeW, nW, v, w, origin)
	end
	pcall(function()
		anchor:SetNetworkOwner(nil)
	end)
	inherit(anchor, v, w, origin, nW, 2.5)
	hooks.registerDebris(p, debris)
	CrashService.track(p, debris, Crash.profiles(cfg)[compName])
	fx("shards", anchor.Position, 1.5, anchor.AssemblyLinearVelocity, p)
	fx("sparks", anchor.Position, 2, nil, p)
	return debris
end

-- Secondary breakup ----------------------------------------------------------------------
local function split(piece: Piece): boolean
	local model = piece.model
	local anchor = model.PrimaryPart
	if not anchor or model:FindFirstChild("PilotSeat", true) then
		return false
	end
	local parts: { BasePart } = {}
	local list: { Crash.CrumplePart } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
			local lp = anchor.CFrame:PointToObjectSpace(d.Position) * MPS
			table.insert(list, { id = #parts, pos = { lp.X, lp.Y, lp.Z } })
		end
	end
	local n, off = Crash.splitPlane(list)
	if not n or not off then
		return false
	end
	local section: Crash.Section = { id = "split", normal = n, offset = off, lost = 0 }
	local insideIds, restIds = Crash.partition(section, list)
	if #insideIds == 0 or #restIds == 0 then
		return false
	end
	-- Keep the current anchor on the side that stays in this model.
	local anchorInside = false
	for _, id in insideIds do
		if parts[id] == anchor then
			anchorInside = true
			break
		end
	end
	if anchorInside then
		insideIds, restIds = restIds, insideIds
	end
	local group: { BasePart } = {}
	for _, id in insideIds do
		table.insert(group, parts[id])
	end
	local v, w = anchor.AssemblyLinearVelocity, anchor.AssemblyAngularVelocity
	local origin = anchor.Position
	local normalW = anchor.CFrame:VectorToWorldSpace(v3(n))
	if anchorInside then
		normalW = -normalW
	end
	-- Re-link the parts that stay, in case some hung off a part that just left.
	local rest: { BasePart } = {}
	for _, id in restIds do
		table.insert(rest, parts[id])
	end
	local newModel, newAnchor = carve(group, model.Name .. "_b", piece.owner.UserId)
	for _, p in rest do
		if p ~= anchor then
			local linked = false
			for _, j in p:GetJoints() do
				if j:IsA("WeldConstraint") or j:IsA("JointInstance") then
					linked = true
					break
				end
			end
			if not linked then
				local wc = Instance.new("WeldConstraint")
				wc.Name = "Weld"
				wc.Part0 = anchor
				wc.Part1 = p
				wc.Parent = p
			end
		end
	end
	newModel.Parent = hooks.debrisFolder
	pcall(function()
		newAnchor:SetNetworkOwner(nil)
	end)
	inherit(newAnchor, v, w, origin, normalW, CC.splitPush * 0.5)
	inherit(anchor, v, w, origin, -normalW, CC.splitPush * 0.5)
	piece.state.parts = #rest
	hooks.registerDebris(piece.owner, newModel)
	CrashService.track(piece.owner, newModel, piece.profile, piece.state.integrity, CrashService.siteOf(anchor))
	return true
end

local function stepPieces(dt: number)
	splitBudget = math.min(CC.maxSplitsPerSecond, splitBudget + CC.maxSplitsPerSecond * dt)
	for p, b in crumpleBudget do
		crumpleBudget[p] = math.min(CC.maxCrumplesPerSecond, b + CC.maxCrumplesPerSecond * dt)
	end
	local now = os.clock()
	for model, piece in pieces do
		local anchor = model.PrimaryPart
		if not model.Parent or not anchor then
			pieces[model] = nil
			continue
		end
		local v = anchor.AssemblyLinearVelocity
		local last = piece.lastV
		piece.lastV = v
		if not last or now - piece.born < 0.25 then
			continue -- let it clear the aircraft first
		end
		-- Velocity change the engine's gravity doesn't explain = an impact.
		local dvStuds = (v - last) - Vector3.new(0, -Units.GRAVITY_STUDS * dt, 0)
		local dv = dvStuds.Magnitude * MPS
		if dv > 6 and now - piece.lastFx > 0.25 then
			piece.lastFx = now
			fx("sparks", anchor.Position, math.clamp(dv / 8, 0.5, 3), nil, nil)
			if dv > 10 then
				fx("shards", anchor.Position, math.clamp(dv / 12, 0.5, 2), v * 0.4, nil)
			end
		end
		if splitBudget >= 1 and Crash.secondaryBreak(piece.profile, piece.state, dv) then
			if split(piece) then
				splitBudget -= 1
			else
				piece.state.integrity = 0
			end
		end
	end
end

local function zeroIfNil(v: Vector3?): Vector3
	return if v and finiteV(v) then v else Vector3.zero
end

-- Settling --------------------------------------------------------------------------------
-- The engine has no air drag and lets wreckage skate like plastic on ice, so on its own
-- a torn-off wing slides and bounces for hundreds of metres. Every loose piece (torn-off
-- parts, chunks, skin fragments, a retired wreck) is looked after here, ten times a
-- second: air drag slows light panels, wreckage touching the ground grinds to a stop and
-- stops tumbling, and nothing slides further than Crash.DEBRIS.maxSpread from where it
-- came off (or first landed, for parts lost high in the air). See Crash.DEBRIS.
type Body = {
	part: BasePart, -- moves the whole assembly it is in
	scope: Instance, -- the model (or the part itself) whose parts make up the piece
	site: Vector3?, -- crash site (studs) the piece stays near
	areaM2: number,
	massKg: number,
	reachStuds: number, -- centre to the bottom of the piece, roughly
	measuredAt: number,
	still: boolean,
}
local bodies: { [BasePart]: Body } = {}
local settleClock = 0
local SETTLE_STEP = 0.1 -- s
local MEASURE_EVERY = 2 -- s
local rayParams: RaycastParams? = nil

local function groundBelow(pos: Vector3, reachStuds: number): Vector3?
	if hooks and hooks.groundBelow then
		return hooks.groundBelow(pos, reachStuds)
	end
	local ws: any = Workspace
	if not ws.Raycast then
		return nil
	end
	if not rayParams then
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.IgnoreWater = false
		local skip: { Instance } = { hooks.debrisFolder }
		local ac = ws:FindFirstChild("Aircraft")
		if ac then
			table.insert(skip, ac)
		end
		rp.FilterDescendantsInstances = skip
		rayParams = rp
	end
	local hit = ws:Raycast(pos, Vector3.new(0, -reachStuds, 0), rayParams)
	return if hit then hit.Position else nil
end

local function measure(b: Body)
	local parts: { BasePart } = {}
	if b.scope:IsA("BasePart") then
		table.insert(parts, b.scope :: BasePart)
	end
	for _, d in b.scope:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
		end
	end
	local area, volume = 0, 0
	local lo, hi = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, p in parts do
		local sz = p.Size * MPS
		if p.Transparency < 0.9 then
			area += Crash.tumbleArea(sz.X, sz.Y, sz.Z)
		end
		volume += sz.X * sz.Y * sz.Z
		local r = p.Size.Magnitude / 2
		local pos = p.Position
		lo = Vector3.new(math.min(lo.X, pos.X - r), math.min(lo.Y, pos.Y - r), math.min(lo.Z, pos.Z - r))
		hi = Vector3.new(math.max(hi.X, pos.X + r), math.max(hi.Y, pos.Y + r), math.max(hi.Z, pos.Z + r))
	end
	if #parts == 0 then
		return
	end
	-- Parts inside the piece are shielded: no more than its outline shows.
	local ext = (hi - lo) * MPS
	area = math.min(area, Crash.tumbleArea(ext.X, ext.Y, ext.Z))
	-- Roblox mass is density (water = 1) x cubic studs.
	local ok, am = pcall(function(): any
		return b.part.AssemblyMass
	end)
	local kg = if ok and type(am) == "number" and am > 0 then am * 1000 * MPS ^ 3 else volume * 700
	b.areaM2 = math.max(area, 0.01)
	b.massKg = math.max(kg, 0.5)
	b.reachStuds = math.max(b.part.Position.Y - lo.Y, b.part.Size.Magnitude / 2) + 0.8 * S
	b.measuredAt = os.clock()
end

-- Start looking after a loose piece. `site` (studs) is the crash site it belongs to; with
-- none, a piece that came off near the ground starts its own, and one lost higher up
-- gets one where it first lands.
function CrashService.settle(part: BasePart, scope: Instance?, site: Vector3?)
	if not part or part.Anchored then
		return
	end
	local b: Body = {
		part = part, scope = scope or part, site = site,
		areaM2 = 1, massKg = 100, reachStuds = 4, measuredAt = -math.huge, still = false,
	}
	measure(b)
	if not b.site then
		local g = groundBelow(part.Position, Crash.DEBRIS.nearGround * S)
		if g then
			b.site = Vector3.new(part.Position.X, g.Y, part.Position.Z)
		end
	end
	bodies[part] = b
end

-- Crash site (studs) a piece belongs to, if it has one yet.
function CrashService.siteOf(part: BasePart?): Vector3?
	local b = part and bodies[part]
	return if b then b.site else nil
end

local function settleBody(b: Body, dt: number, seen: { [any]: boolean })
	local part = b.part
	local okRoot, root = pcall(function(): any
		return (part :: any).AssemblyRootPart
	end)
	local key = if okRoot and root then root else part
	if seen[key] then
		return -- another tracked part of the same assembly already did it
	end
	seen[key] = true
	local v = zeroIfNil(part.AssemblyLinearVelocity) * MPS
	local w = zeroIfNil(part.AssemblyAngularVelocity)
	local D = Crash.DEBRIS
	if b.still then
		if v.Magnitude < 1 and w.Magnitude < 1 then
			return -- resting; nothing to do until something knocks it
		end
		b.still = false
	end
	local now = os.clock()
	if now - b.measuredAt > MEASURE_EVERY then
		measure(b)
	end
	local pos = part.Position
	local ground = groundBelow(pos, b.reachStuds)
	local grounded = ground ~= nil
	if grounded and not b.site then
		b.site = ground
	end
	-- air drag on the whole velocity
	local speed = v.Magnitude
	if speed > 1e-3 then
		v *= Crash.dragSpeed(speed, b.massKg, b.areaM2, dt) / speed
	end
	if grounded then
		local h = Vector3.new(v.X, 0, v.Z)
		local hs = h.Magnitude
		if hs > 1e-3 then
			local k = Crash.scrapeSpeed(hs, dt) / hs
			v = Vector3.new(v.X * k, v.Y, v.Z * k)
		end
	end
	local site = b.site
	if site then
		local off = (pos - site) * MPS
		local vx, vz = Crash.holdNearSite(off.X, off.Z, v.X, v.Z, dt)
		v = Vector3.new(vx, v.Y, vz)
	end
	w *= Crash.spinFactor(grounded, dt)
	if grounded and v.Magnitude < D.restSpeed and w.Magnitude < D.restSpin then
		v, w = Vector3.zero, Vector3.zero
		b.still = true
	end
	local vs = v * S
	if finiteV(vs) and finiteV(w) then
		part.AssemblyLinearVelocity = vs
		part.AssemblyAngularVelocity = w
	end
end

local function stepSettle(dt: number)
	settleClock += dt
	if settleClock < SETTLE_STEP then
		return
	end
	local step = math.min(settleClock, 0.5)
	settleClock = 0
	local seen = {}
	for part, b in bodies do
		if not part.Parent or part.Anchored then
			bodies[part] = nil
			continue
		end
		settleBody(b, step, seen)
	end
end

function CrashService._settleStepForTest(dt: number)
	settleClock = 0
	stepSettle(math.max(dt, SETTLE_STEP))
end

-- Holes --------------------------------------------------------------------------------
-- A slower hit punches a hole: small skin panels at the contact fly off as fragments
-- (a real gap you can see into), and a dark hole ringed with torn metal petals bent
-- inward is fixed to the skin that was hit, so it stays with that part if it later
-- breaks off. Holes are capped per component (Crash profile maxHoles).
local fragmentModels: { [Player]: Model } = {}

-- A panel welded only to its component root, with nothing hanging off it (no control
-- surface, window GUI, fire or hole patch), can be knocked out on its own.
local function isLoosePanel(part: BasePart): boolean
	if part:GetAttribute("CrashHole") or part.Transparency > 0.5 then
		return false
	end
	for _, c in part:GetChildren() do
		if not c:IsA("WeldConstraint") then
			return false
		end
	end
	local joints = part:GetJoints()
	if #joints == 0 then
		return false
	end
	for _, j in joints do
		if not j:IsA("WeldConstraint") then
			return false
		end
		local other = if j.Part0 == part then j.Part1 else j.Part0
		if not other or other.Name ~= "Root" then
			return false
		end
	end
	return true
end

-- Throw one part off the aircraft as a free fragment (its own tiny assembly).
function CrashService.fragment(owner: Player, part: BasePart, v: Vector3, w: Vector3, origin: Vector3, away: Vector3, pushMps: number)
	for _, j in part:GetJoints() do
		j:Destroy()
	end
	local model = fragmentModels[owner]
	if not model or not model.Parent then
		model = Instance.new("Model")
		model.Name = `Fragments_{owner.UserId}`
		model:SetAttribute("DebrisOwner", owner.UserId)
		model.Parent = hooks.debrisFolder
		fragmentModels[owner] = model
		hooks.registerDebris(owner, model)
	end
	part.CanCollide = true
	part.CanQuery = true
	part.Parent = model
	prepareDebrisPart(part, owner.UserId)
	part.Massless = false
	local kids = model:GetChildren()
	if #kids > CC.maxFragments then
		kids[1]:Destroy() -- oldest first
	end
	pcall(function()
		part:SetNetworkOwner(nil)
	end)
	local r = part.Position - origin
	local nv = Crash.inheritVelocity({ v.X, v.Y, v.Z }, { w.X, w.Y, w.Z }, { r.X, r.Y, r.Z }, { away.X, away.Y, away.Z }, pushMps * S)
	local vel = v3(nv)
	if finiteV(vel) then
		part.AssemblyLinearVelocity = vel
		part.AssemblyAngularVelocity = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 12
	end
	CrashService.settle(part, part, nil)
end

local function visualPart(name: string, color: Color3, material: Enum.Material?): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = material or Enum.Material.Metal
	p.Color = color
	p:SetAttribute("CrashHole", true)
	return p
end

-- Build the hole patch on `part`: world position and outward surface normal, radius in
-- studs. Returns the parts made (all visual only, welded to `part`).
function CrashService.makeHole(part: BasePart, posW: Vector3, normalW: Vector3, radius: number, seed: number): { BasePart }
	local out: { BasePart } = {}
	local n = if normalW.Magnitude > 1e-6 then normalW.Unit else Vector3.new(0, 1, 0)
	local helper = if math.abs(n.Y) < 0.9 then Vector3.new(0, 1, 0) else Vector3.new(1, 0, 0)
	local t1 = n:Cross(helper).Unit
	local t2 = n:Cross(t1).Unit
	local parent = part.Parent
	local skin = part.Color
	local function attach(p: BasePart)
		p:SetAttribute("Component", part:GetAttribute("Component"))
		p.Parent = parent
		local wc = Instance.new("WeldConstraint")
		wc.Name = "Weld"
		wc.Part0 = part
		wc.Part1 = p
		wc.Parent = p
		table.insert(out, p)
	end
	-- the dark opening: a thin disc (Roblox cylinders run along their X axis)
	local core = visualPart("Hole", Color3.fromRGB(16, 14, 14), Enum.Material.SmoothPlastic)
	;(core :: Part).Shape = Enum.PartType.Cylinder
	core.Size = Vector3.new(0.06, radius * 2, radius * 2)
	core.CFrame = CFrame.fromMatrix(posW + n * 0.03, n, t1, t2)
	attach(core)
	-- scorched ring around it
	local ring = visualPart("HoleScorch", skin:Lerp(Color3.fromRGB(30, 26, 24), 0.7), Enum.Material.CorrodedMetal)
	;(ring :: Part).Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.05, radius * 2.7, radius * 2.7)
	ring.CFrame = CFrame.fromMatrix(posW + n * 0.02, n, t1, t2)
	attach(ring)
	-- torn petals: skin-coloured strips from the rim, bent in through the hole
	local petalColor = skin:Lerp(Color3.fromRGB(70, 70, 74), 0.35)
	for _, pt in Crash.holePetals(radius, seed) do
		local radial = t1 * math.cos(pt.angle) + t2 * math.sin(pt.angle)
		local tangent = n:Cross(radial).Unit
		local dir = -radial * math.cos(pt.bend) - n * math.sin(pt.bend)
		local len = math.max(0.2, pt.length)
		local rim = posW + radial * radius + n * 0.03
		local up = dir:Cross(tangent).Unit
		local petal = visualPart("HolePetal", petalColor)
		petal.Size = Vector3.new(math.max(0.2, radius * 2 * math.pi / 8 * 0.7), 0.06, len)
		petal.CFrame = CFrame.fromMatrix(rim + dir * (len / 2), tangent, up, -dir)
		attach(petal)
	end
	return out
end

function CrashService.punch(owner: Player, model: Model, cfg: any, compName: string, pointM: Vector3, dirBody: Vector3, dv: number, toughness: number?): number
	local core = model.PrimaryPart
	local compModel = model:FindFirstChild(compName)
	if not core or not compModel then
		return 0
	end
	local profile = Crash.profiles(cfg, toughness)[compName]
	local radiusM = if profile then Crash.holeRadius(profile, dv) else 0
	local key = "Holes_" .. compName
	local holes = (model:GetAttribute(key) :: number?) or 0
	if radiusM <= 0 or holes >= profile.maxHoles then
		return 0
	end
	local coreCF = core.CFrame
	local pointW = coreCF:PointToWorldSpace(pointM * S)
	local dirW = coreCF:VectorToWorldSpace(dirBody)
	if dirW.Magnitude < 1e-3 then
		dirW = core.Position - pointW
	end
	dirW = if dirW.Magnitude > 1e-6 then dirW.Unit else Vector3.new(0, -1, 0)
	-- Find the skin: cast from just outside the contact along the push.
	local hitPart: BasePart? = nil
	local hitPos, normal = pointW, -dirW
	local Workspace = game:GetService("Workspace") :: any
	if Workspace and Workspace.Raycast then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { compModel }
		local hit = Workspace:Raycast(pointW - dirW * (3 * S), dirW * (6 * S), params)
		if hit and hit.Instance:IsA("BasePart") and not hit.Instance:GetAttribute("CrashHole") then
			hitPart, hitPos, normal = hit.Instance :: BasePart, hit.Position, hit.Normal
		end
	end
	local parts = structure(compModel)
	if not hitPart then
		local best = math.huge
		for _, p in parts do
			if p.CanCollide and not p:GetAttribute("CrashHole") then
				local d = (p.Position - pointW).Magnitude
				if d < best then
					hitPart, best = p, d
				end
			end
		end
		if hitPart then
			hitPos = pointW
		end
	end
	if not hitPart then
		return 0
	end
	model:SetAttribute(key, holes + 1)
	-- Knock out the small panels inside the hole.
	local list: { Crash.PanelPart } = {}
	local byId: { [number]: BasePart } = {}
	for i, p in parts do
		local lp = coreCF:PointToObjectSpace(p.Position) * MPS
		byId[i] = p
		local sz = p.Size
		table.insert(list, { id = i, pos = { lp.X, lp.Y, lp.Z }, size = math.max(sz.X, sz.Y, sz.Z) * MPS, loose = isLoosePanel(p) })
	end
	local hitLocal = coreCF:PointToObjectSpace(hitPos) * MPS
	local out = Crash.punchPanels(list, { hitLocal.X, hitLocal.Y, hitLocal.Z }, radiusM, 1 + math.floor(radiusM * 1.5))
	local v, w = zeroIfNil(core.AssemblyLinearVelocity), zeroIfNil(core.AssemblyAngularVelocity)
	local punched: { [BasePart]: boolean } = {}
	for _, id in out do
		local part = byId[id]
		punched[part] = true
		CrashService.fragment(owner, part, v, w, core.Position, normal + dirW * 0.5, 3 + dv * 0.15)
	end
	-- The patch goes on the skin that was hit, or the nearest panel left around the gap.
	local target: BasePart? = if punched[hitPart] then nil else hitPart
	if not target then
		local best = math.huge
		for _, p in parts do
			if not punched[p] and p.CanCollide and not p:GetAttribute("CrashHole") then
				local d = (p.Position - hitPos).Magnitude
				if d < best then
					target, best = p, d
				end
			end
		end
	end
	if target then
		local seed = math.floor(os.clock() * 1000) % 100000 + holes * 31
		CrashService.makeHole(target, hitPos, normal, radiusM * S, seed)
	end
	return #out + 1
end

-- Wreckage ------------------------------------------------------------------------------
-- A big part that tears apart becomes what a real airframe is made of: torn skin
-- shards and plates, with ribs, a spar, frames and stringers showing (Shared/Wreckage).
-- The extra parts only exist in wreckage, so the flying aircraft costs nothing more. A
-- game-wide budget (GameConfig.crash.wreck) caps how many are made per second.
local WC = CC.wreck
local wreckTokens = WC.burst
local wreckAt = os.clock()

local function takeWreckBudget(want: number): number
	local now = os.clock()
	wreckTokens = math.min(WC.burst, wreckTokens + math.max(0, now - wreckAt) * WC.perSecond)
	wreckAt = now
	local n = math.max(0, math.min(want, math.floor(wreckTokens)))
	wreckTokens -= n
	return n
end

function CrashService._resetWreckBudgetForTest()
	wreckTokens, wreckAt = WC.burst, os.clock()
end

local PRIMER = Color3.fromRGB(118, 140, 96) -- zinc-chromate green, inside the skin
local BARE = Color3.fromRGB(170, 174, 180)
local SCORCH = Color3.fromRGB(46, 42, 40)
local KEEP_CHILD = { Fire = true, ParticleEmitter = true, PointLight = true, Smoke = true, Sound = true }
local DROP_CHILD = { WeldConstraint = true, SpecialMesh = true }

local function describe(part: BasePart): Wreckage.Desc?
	if part:IsA("WedgePart") then
		return { shape = "wedge", size = part.Size }
	end
	if not part:IsA("Part") or part:IsA("Seat") then
		return nil
	end
	local shape = (part :: any).Shape
	local shapeName = if shape then shape.Name else "Block"
	if shapeName == "Cylinder" then
		return { shape = "cylinder", size = part.Size }
	elseif shapeName ~= "Block" then
		return nil
	end
	local mesh = part:FindFirstChildOfClass("SpecialMesh")
	if mesh then
		local mt = (mesh :: any).MeshType
		local name = if mt then mt.Name else ""
		if name == "Sphere" then
			return { shape = "ellipsoid", size = part.Size }
		elseif name == "Cylinder" then
			return { shape = "cylinder", size = part.Size }
		end
		return nil
	end
	return { shape = "block", size = part.Size }
end

-- Can this part be torn into wreckage? Big, visible, plain (no hinge, GUI or seat on it).
function CrashService.canWreck(part: BasePart): boolean
	if not WC.enabled or part.Name == "Root" or part.Transparency > 0.3 then
		return false
	end
	if part:GetAttribute("CrashHole") or part:GetAttribute("Wreck") or not Wreckage.worthIt(part.Size, S) then
		return false
	end
	for _, c in part:GetChildren() do
		if not KEEP_CHILD[c.ClassName] and not DROP_CHILD[c.ClassName] then
			return false
		end
	end
	return describe(part) ~= nil
end

-- Replace `part` with its wreckage. New parts go where the part was (same parent),
-- unwelded; fires and smoke move to the biggest new piece. Returns the pieces that stay
-- together and the loose ones that should fly off alone, or nil if nothing was made.
function CrashService.wreckPart(part: BasePart, seed: number, maxPieces: number): ({ BasePart }?, { BasePart }?)
	local desc = describe(part)
	if not desc or maxPieces < 3 then
		return nil, nil
	end
	local list = Wreckage.fracture(desc, { seed = seed, studsPerMeter = S, maxPieces = maxPieces })
	if #list == 0 then
		return nil, nil
	end
	local cf = part.CFrame
	local parent = part.Parent
	local phys = part.CustomPhysicalProperties
	local stay: { BasePart } = {}
	local loose: { BasePart } = {}
	local biggest: BasePart? = nil
	local bestVol = -1
	local r = Random.new(seed)
	for _, pc in list do
		local np = Instance.new(if pc.shape == "wedge" then "WedgePart" else "Part") :: BasePart
		np.Name = if pc.role == "skin" then "WreckSkin" else "Wreck" .. string.upper(string.sub(pc.role, 1, 1)) .. string.sub(pc.role, 2)
		np.Anchored = false
		np.Size = Vector3.new(math.max(0.05, pc.size.X), math.max(0.05, pc.size.Y), math.max(0.05, pc.size.Z))
		np.CFrame = cf * CFrame.fromMatrix(Vector3.new(pc.pos.X, pc.pos.Y, pc.pos.Z), Vector3.new(pc.right.X, pc.right.Y, pc.right.Z), Vector3.new(pc.up.X, pc.up.Y, pc.up.Z), Vector3.new(pc.back.X, pc.back.Y, pc.back.Z))
		np.TopSurface = Enum.SurfaceType.Smooth
		np.BottomSurface = Enum.SurfaceType.Smooth
		np.CanCollide = pc.solid
		np.CanQuery = pc.solid
		np.CanTouch = false
		-- (parts on a flying aircraft are massless: the core carries its mass)
		np.Massless = part.Massless or not pc.solid
		np.CastShadow = pc.solid
		np.CollisionGroup = part.CollisionGroup
		if pc.role == "skin" then
			np.Material = part.Material
			np.Reflectance = part.Reflectance
			np.Color = part.Color:Lerp(SCORCH, r:NextNumber(0, 0.3))
			if phys then
				np.CustomPhysicalProperties = phys
			end
		else
			np.Material = Enum.Material.Metal
			np.Color = (if r:NextNumber() < 0.6 then PRIMER else BARE):Lerp(SCORCH, r:NextNumber(0, 0.25))
		end
		np:SetAttribute("Component", part:GetAttribute("Component"))
		np:SetAttribute("DebrisOwner", part:GetAttribute("DebrisOwner"))
		np:SetAttribute("Wreck", pc.role)
		np.Parent = parent
		if pc.loose then
			table.insert(loose, np)
		else
			table.insert(stay, np)
			local vol = np.Size.X * np.Size.Y * np.Size.Z
			if pc.solid and vol > bestVol then
				biggest, bestVol = np, vol
			end
		end
	end
	local holder = biggest or stay[1] or loose[1]
	for _, c in part:GetChildren() do
		if KEEP_CHILD[c.ClassName] and holder then
			c.Parent = holder
		end
	end
	-- the hole patches on this part go with it
	for _, j in part:GetJoints() do
		local other = if j.Part0 == part then j.Part1 else j.Part0
		if other and other:GetAttribute("CrashHole") then
			other:Destroy()
		end
		j:Destroy()
	end
	part:Destroy()
	return stay, loose
end

-- Wreck the biggest candidates in `parts`, within `budget` new parts (and the game-wide
-- budget). Returns the pieces made that stay, the loose ones, and how many parts went.
function CrashService.wreckMany(parts: { BasePart }, budget: number, seed: number): ({ BasePart }, { BasePart }, number)
	local stay: { BasePart }, loose: { BasePart } = {}, {}
	local cands: { BasePart } = {}
	for _, p in parts do
		if CrashService.canWreck(p) then
			table.insert(cands, p)
		end
	end
	if #cands == 0 then
		return stay, loose, 0
	end
	table.sort(cands, function(a: BasePart, b: BasePart): boolean
		return a.Size.X * a.Size.Y * a.Size.Z > b.Size.X * b.Size.Y * b.Size.Z
	end)
	local allowed = takeWreckBudget(budget)
	local per = math.clamp(math.floor(allowed / #cands), WC.minPiecesPerPart, WC.maxPiecesPerPart)
	local done = 0
	for i, p in cands do
		if allowed < WC.minPiecesPerPart then
			break
		end
		local s, l = CrashService.wreckPart(p, seed + i * 101, math.min(per, allowed))
		if s and l then
			allowed -= #s + #l
			done += 1
			for _, x in s do
				table.insert(stay, x)
			end
			for _, x in l do
				table.insert(loose, x)
			end
		end
	end
	wreckTokens += math.max(0, allowed) -- hand back what wasn't used
	return stay, loose, done
end

-- Tear the edge of a break: the few plain parts of `container` nearest the break (a
-- plane through `pointW` facing `normalW`, or just nearest `pointW`) turn into wreckage
-- welded to `anchor`, and their loose bits fly off as fragments. Works on a flying
-- aircraft's component as well as on a piece of debris. Returns parts wrecked.
function CrashService.tearEdge(owner: Player, container: Instance, anchor: BasePart, pointW: Vector3, normalW: Vector3?, v: Vector3, w: Vector3, origin: Vector3): number
	if not WC.enabled or WC.edgeParts <= 0 then
		return 0
	end
	local cands: { { part: BasePart, d: number } } = {}
	for _, d in container:GetDescendants() do
		if d:IsA("BasePart") and d ~= anchor and CrashService.canWreck(d) then
			-- only parts held on by plain welds to the anchor/root (not hinges)
			local ok = true
			for _, j in d:GetJoints() do
				local other = if j.Part0 == d then j.Part1 else j.Part0
				if not j:IsA("WeldConstraint") or not other or not (other == anchor or other.Name == "Root" or other:GetAttribute("CrashHole")) then
					ok = false
					break
				end
			end
			if ok then
				local dist = if normalW and normalW.Magnitude > 1e-6 then math.abs((d.Position - pointW):Dot(normalW.Unit)) else (d.Position - pointW).Magnitude
				table.insert(cands, { part = d, d = dist })
			end
		end
	end
	table.sort(cands, function(a, b)
		return a.d < b.d
	end)
	local pick: { BasePart } = {}
	for i = 1, math.min(WC.edgeParts, #cands) do
		table.insert(pick, cands[i].part)
	end
	if #pick == 0 then
		return 0
	end
	local seed = math.floor(os.clock() * 1000) % 100000
	local stay, loose, done = CrashService.wreckMany(pick, WC.edgeParts * WC.maxPiecesPerPart, seed)
	for _, p in stay do
		local wc = Instance.new("WeldConstraint")
		wc.Name = "Weld"
		wc.Part0 = anchor
		wc.Part1 = p
		wc.Parent = p
	end
	local away = if normalW and normalW.Magnitude > 1e-6 then normalW.Unit else Vector3.new(0, 1, 0)
	for _, p in loose do
		CrashService.fragment(owner, p, v, w, origin, away, 3)
	end
	return done
end

-- Shattering -----------------------------------------------------------------------------
-- A part torn off in a fast crash breaks into many small chunks (Crash.shatterGroups),
-- each its own piece of debris flying off with the momentum it had plus a scatter push.
-- The cockpit (with the pilot's seat) stays in one piece. Returns the number of pieces.
function CrashService.shatter(owner: Player, debris: Model, profile: Crash.Profile, dv: number, maxChunks: number?): number
	local anchor = debris.PrimaryPart
	if not anchor or debris:FindFirstChild("PilotSeat", true) then
		return 1
	end
	local v, w = zeroIfNil(anchor.AssemblyLinearVelocity), zeroIfNil(anchor.AssemblyAngularVelocity)
	local frame = anchor.CFrame
	local site = CrashService.siteOf(anchor)
	stripFine(debris)
	-- Big skins and body rings tear into sheet metal and structure first; the loose bits
	-- fly off on their own.
	local wrecked = 0
	do
		local all: { BasePart } = {}
		for _, d in debris:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(all, d)
			end
		end
		local seed = math.floor(os.clock() * 1000) % 100000 + #all
		local _, loose, done = CrashService.wreckMany(all, WC.perShatter, seed)
		wrecked = done
		local mid = frame.Position
		for _, p in loose do
			local away = p.Position - mid
			CrashService.fragment(owner, p, v, w, mid, if away.Magnitude > 1e-3 then away.Unit else Vector3.new(0, 1, 0), CC.shatterPush * 0.8)
		end
	end
	local parts: { BasePart } = {}
	local list: { Crash.ChunkPart } = {}
	for _, d in debris:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
			local lp = frame:PointToObjectSpace(d.Position) * MPS
			table.insert(list, { id = #parts, pos = { lp.X, lp.Y, lp.Z }, solid = d.CanCollide and not d:GetAttribute("CrashHole") })
		end
	end
	local groups = Crash.shatterGroups(list, Crash.chunkSize(dv), maxChunks or profile.maxChunks)
	if #groups == 0 or (#groups <= 1 and wrecked == 0) then
		return 1
	end
	local origin = Vector3.zero
	for _, p in parts do
		origin += p.Position
	end
	origin /= #parts
	-- Cut every joint inside the piece, then weld each chunk to its own anchor.
	for _, p in parts do
		for _, j in p:GetJoints() do
			if j.Name ~= "SeatWeld" then
				j:Destroy()
			end
		end
	end
	local push = CC.shatterPush * math.clamp(dv / Crash.STRENGTH.shatterDv, 1, 2)
	for gi, ids in groups do
		local best, bestVol = parts[ids[1]], -1
		local centre = Vector3.zero
		for _, id in ids do
			local p = parts[id]
			centre += p.Position
			local vol = p.Size.X * p.Size.Y * p.Size.Z
			if p.CanCollide and vol > bestVol then
				best, bestVol = p, vol
			end
		end
		centre /= #ids
		local m = debris
		if gi > 1 then
			m = Instance.new("Model")
			m.Name = `{debris.Name}_{gi}`
			m:SetAttribute("DebrisOwner", owner.UserId)
		end
		for _, id in ids do
			local p = parts[id]
			if gi > 1 then
				p.Parent = m
			end
			prepareDebrisPart(p, owner.UserId)
			if p ~= best then
				local wc = Instance.new("WeldConstraint")
				wc.Name = "Weld"
				wc.Part0 = best
				wc.Part1 = p
				wc.Parent = p
			end
		end
		best.Massless = false
		m.PrimaryPart = best
		if gi > 1 then
			m.Parent = hooks.debrisFolder
		end
		pcall(function()
			best:SetNetworkOwner(nil)
		end)
		local away = centre - origin
		inherit(best, v, w, origin, if away.Magnitude > 1e-3 then away.Unit else Vector3.new(0, 1, 0), push * (0.6 + math.random() * 0.8))
		if gi > 1 then
			hooks.registerDebris(owner, m)
			CrashService.track(owner, m, profile, 0, site)
		else
			CrashService.settle(best, m, site)
		end
	end
	local tracked = pieces[debris]
	if tracked then
		tracked.state.integrity = 0
		tracked.state.parts = #groups[1]
	end
	fx("shards", origin, 3, v, nil)
	fx("sparks", origin, 3, nil, nil)
	return #groups
end

-- Remotes -----------------------------------------------------------------------------
local function validAircraft(p: Player, model: any, compName: any): (Model?, any)
	if typeof(model) ~= "Instance" or model ~= hooks.getAircraft(p) or type(compName) ~= "string" then
		return nil, nil
	end
	local m = model :: Model
	local cfg = Registry.get(m:GetAttribute("AircraftId") :: string)
	if not cfg or not cfg.components[compName] then
		return nil, nil
	end
	if m:GetAttribute("Dmg_" .. compName) == "detached" then
		return nil, nil
	end
	if Crash.justRepaired(m:GetAttribute("RepairedAt"), os.clock()) then
		return nil, nil -- about parts that Fix all just replaced
	end
	return m, cfg
end

local function plausibleDv(p: Player, dv: any): number?
	if type(dv) ~= "number" or dv ~= dv or dv < 0 then
		return nil
	end
	local seen = hooks.maxRecentSpeed(p, 3)
	return math.min(dv, seen * 1.6 + 12, 150)
end

local function onReportImpact(p: Player, model: any, compName: any, point: any, dir: any, dv: any)
	local m, cfg = validAircraft(p, model, compName)
	if not m or typeof(point) ~= "Vector3" or typeof(dir) ~= "Vector3" then
		return
	end
	if not finiteV(point) or point.Magnitude > 150 or not finiteV(dir) then
		return
	end
	local d = plausibleDv(p, dv)
	if not d then
		return
	end
	local budget = crumpleBudget[p] or CC.maxCrumplesPerSecond
	if budget < 1 then
		return
	end
	crumpleBudget[p] = budget - 1
	local unitDir = if dir.Magnitude > 1e-6 then dir.Unit else Vector3.zero
	local tough = Crash.crashToughness((m:GetAttribute("Toughness") :: number?) or 1)
	local moved = CrashService.crumple(m, cfg, compName, point, unitDir, d)
	moved += CrashService.bend(m, cfg, compName, point, unitDir, d, tough)
	moved += CrashService.punch(p, m, cfg, compName, point, unitDir, d, tough)
	if compName == "Fuselage" and math.abs(unitDir.Y) > 0.4 then
		-- A hard belly/roof hit on the centre bends the whole airframe: nose and tail sag
		-- (or lift) the opposite way to the push.
		for _, sec in { "ForwardFuselage", "AftFuselage" } do
			local secCfg = cfg.components[sec]
			if secCfg and m:GetAttribute("Dmg_" .. sec) ~= "detached" then
				moved += CrashService.bend(m, cfg, sec, v3(secCfg.ref or { 0, 0, 0 }), Vector3.new(0, -unitDir.Y, 0), d * 0.8, tough)
			end
		end
	end
	-- Every client dents its own mesh skins (EditableMesh doesn't replicate).
	local depth = Crash.dentDepth(Crash.profiles(cfg, tough)[compName], d)
	if depth > 0 then
		local r = hooks.remotes:FindFirstChild("DentFx") :: RemoteEvent?
		if r then
			r:FireAllClients(m, compName, point, unitDir, depth, d)
		end
	end
	if moved > 0 and d > 8 and m.PrimaryPart then
		local worldPos = m.PrimaryPart.CFrame:PointToWorldSpace(point * S)
		fx("sparks", worldPos, math.clamp(d / 8, 0.5, 3), nil, p)
	end
end

-- Sections torn by the HUD's Events button (failures, tornado debris) need no impact;
-- they're rate limited instead. It only ever affects the reporting player's own aircraft.
local lastEventSection: { [Player]: { tokens: number, t: number } } = {}

local function onReportSection(p: Player, model: any, compName: any, sectionId: any, dv: any, cause: any)
	local m, cfg = validAircraft(p, model, compName)
	if not m or type(sectionId) ~= "string" then
		return
	end
	local profile = Crash.profiles(cfg)[compName]
	local section = Crash.findSection(profile, sectionId)
	local key = `Section_{compName}_{sectionId}`
	if not section or m:GetAttribute(key) then
		return
	end
	if cause == "event" then
		-- token bucket: up to 4 at once, refilling one every half second
		local now = os.clock()
		local b = lastEventSection[p] or { tokens = 4, t = now }
		b.tokens = math.min(4, b.tokens + (now - b.t) * 2)
		b.t = now
		lastEventSection[p] = b
		if b.tokens < 1 then
			return
		end
		b.tokens -= 1
	else
		local d = plausibleDv(p, dv)
		-- A tear needs a real impact the server could have seen.
		if not d or d < profile.sectionBreakDv * 0.6 then
			return
		end
	end
	m:SetAttribute(key, true)
	local debris = CrashService.breakSection(p, m, cfg, compName, section)
	local d = plausibleDv(p, dv)
	if debris and cause ~= "event" and d and Crash.shouldShatter(d) then
		CrashService.shatter(p, debris, profile, d, math.max(2, math.ceil(profile.maxChunks * section.lost)))
	end
end

function CrashService.init(h: Hooks)
	hooks = h
	;(h.remotes:FindFirstChild("ReportImpact") :: RemoteEvent).OnServerEvent:Connect(onReportImpact)
	;(h.remotes:FindFirstChild("ReportSection") :: RemoteEvent).OnServerEvent:Connect(onReportSection)
	RunService.Heartbeat:Connect(stepPieces)
	RunService.Heartbeat:Connect(stepSettle)
	Players.PlayerRemoving:Connect(function(p)
		crumpleBudget[p] = nil
		lastEventSection[p] = nil
		fragmentModels[p] = nil
		for model, piece in pieces do
			if piece.owner == p then
				pieces[model] = nil
			end
		end
	end)
	-- (settled bodies drop out on their own when Fix all or leaving destroys the parts)
end

-- Fire -----------------------------------------------------------------------------------
-- A crashed part burns: flames, black smoke and an orange glow on its biggest visible
-- part, so the fire stays on the piece if it breaks off. Once per component, capped per
-- aircraft and across the game, and it dies down after a while. Fix all removes the
-- burnt parts, so their fires go with them.
local fires: { { t: number, items: { Instance } } } = {}

function CrashService.ignite(model: Model, compName: string, intensity: number?): boolean
	local FC = CC.fire
	local key = "OnFire_" .. compName
	local count = (model:GetAttribute("FireCount") :: number?) or 0
	if model:GetAttribute(key) or count >= FC.maxPerAircraft then
		return false
	end
	local comp = model:FindFirstChild(compName)
	if not comp then
		return false
	end
	local best: BasePart? = nil
	local bestVol = 0
	for _, d in comp:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Root" and d.Transparency < 0.9 and not d:IsA("Seat") then
			local vol = d.Size.X * d.Size.Y * d.Size.Z
			if vol > bestVol then
				best, bestVol = d, vol
			end
		end
	end
	if not best then
		return false
	end
	model:SetAttribute(key, true)
	model:SetAttribute("FireCount", count + 1)
	local size = math.clamp(bestVol ^ (1 / 3) * 0.9 * (intensity or 1), 4, 24)
	local fire = Instance.new("Fire")
	fire.Name = "CrashFire"
	fire.Size = size
	fire.Heat = math.clamp(size * 0.8, 6, 25)
	fire.Color = Color3.fromRGB(255, 150, 40)
	fire.SecondaryColor = Color3.fromRGB(255, 70, 15)
	fire.Parent = best
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "CrashSmoke"
	smoke.Color = ColorSequence.new(Color3.fromRGB(45, 42, 40), Color3.fromRGB(110, 106, 100))
	smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size * 0.4), NumberSequenceKeypoint.new(1, size * 1.6) })
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
	smoke.Lifetime = NumberRange.new(4, 7)
	smoke.Speed = NumberRange.new(6, 12)
	smoke.Rate = 10
	smoke.SpreadAngle = Vector2.new(15, 15)
	smoke.Acceleration = Vector3.new(1, 4, 0)
	smoke.Parent = best
	local glow = Instance.new("PointLight")
	glow.Name = "CrashGlow"
	glow.Color = Color3.fromRGB(255, 140, 50)
	glow.Range = math.clamp(size * 2, 10, 50)
	glow.Brightness = 3
	glow.Parent = best
	local rec = { t = os.clock(), items = { fire, smoke, glow } :: { Instance } }
	table.insert(fires, rec)
	while #fires > FC.maxTotal do
		local old = table.remove(fires, 1) :: any
		for _, it in old.items do
			it:Destroy()
		end
	end
	task.delay(FC.burnTime, function()
		fire.Enabled = false
		smoke.Enabled = false
		glow.Enabled = false
		task.delay(8, function()
			for _, it in rec.items do
				it:Destroy()
			end
			local i = table.find(fires, rec)
			if i then
				table.remove(fires, i)
			end
		end)
	end)
	return true
end

-- Does a part of this kind burn when it breaks? Engines, wings (fuel tanks) and the body.
function CrashService.burns(compName: string): boolean
	local kind = Crash.kind(compName)
	return kind == "engine" or kind == "wing" or kind == "fuselage"
end

-- Tests (mock Roblox) set the hooks without connecting remotes.
function CrashService._setHooksForTest(h: any)
	hooks = h
end

-- Exposed for AircraftService when a whole component detaches.
CrashService.inherit = inherit
CrashService.fx = fx

-- Silence unused-import lint in strict mode: Damage is kept for future server-side checks.
local _ = Damage

return CrashService
