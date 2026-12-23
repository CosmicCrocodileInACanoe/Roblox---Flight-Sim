--!strict
-- Client entry point: menu -> spawn request -> flight controller, camera, HUD.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Registry = require(Shared.AircraftRegistry)
local Controls = require(Shared.Controls)
local Eject = require(Shared.Eject)
local Boarding = require(Shared.Boarding)
local Airlines = require(Shared.Airlines)

local Client = script.Parent
local InputController = require(Client.InputController)
local FlightController = require(Client.FlightController)
local CameraController = require(Client.CameraController)
local Hud = require(Client.Hud)
local Menu = require(Client.Menu)
local WorldFx = require(Client.WorldFx)
local Effects = require(Client.Effects)
local MeshSkins = require(Client.MeshSkins)
local ControlsPopup = require(Client.ControlsPopup)
local FlightPanel = require(Client.FlightPanel)
local Minimap = require(Client.Minimap)
local SoundController = require(Client.SoundController)
local StuntsHud = require(Client.StuntsHud)
local Stunts = require(Shared.Stunts)
local HazardController = require(Client.HazardController)
local HazardPanel = require(Client.HazardPanel)
local WeatherController = require(Client.WeatherController)
local EmergencyController = require(Client.EmergencyController)
local CrowdController = require(Client.CrowdController)
local RegionSky = require(Client.RegionSky)
local SpaceDome = require(Client.SpaceDome)
local HangarUI = require(Client.HangarUI)
local HangarSync = require(Client.HangarSync)
local RocketWorkshop = require(Client.RocketWorkshop)
local RocketController = require(Client.RocketController)
local RocketFx = require(Client.RocketFx)
local EjectController = require(Client.EjectController)
local SkydiveController = require(Client.SkydiveController)
local BoardingController = require(Client.BoardingController)

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("Remotes") :: Folder

local fc: any = nil
local rocket: any = nil -- the rocket flight (RocketController) while flying one
local workshop: any = nil
local destination: string? = nil
local hud = Hud.new()
local camera = CameraController.new()
local controlsPopup = ControlsPopup.new()
local minimap = Minimap.new()
local sound = SoundController.new()
-- People on foot in the towns and at the airports (local only, near the camera)
local crowd = CrowdController.new()
local menu: any
-- World regions: sky tint and a welcome line when you arrive somewhere new
local regionSky = RegionSky.new(function(text: string)
	hud:notify(text, 6)
end)
-- The sky darkens toward a near-space look as you climb (stars above ~50,000 ft)
SpaceDome.start()
-- Failures and weather events (the HUD's Events button, J)
local hazards = HazardController.new({
	notify = function(text: string)
		hud:notify(text, 5)
	end,
})
-- The menu's weather (a preset, Random or Rotating): rain, snow, fog and its own events
local weatherCtl = WeatherController.new(hazards, function(text: string)
	hud:notify(text, 5)
end)
local hazardPanel = HazardPanel.new(function(id: string)
	if id == "fixall" then
		(remotes:WaitForChild("RequestRepair") :: RemoteEvent):FireServer()
		return
	end
	hud:notify(hazards:trigger(id), 5)
end)
-- Fire trucks, ambulances, police, rescue boats, helicopters and ferries (everyone sees them)
local emergency = EmergencyController.new(remotes, function(text: string)
	hud:notify(text, 5)
end)
-- Passengers walking out to the aircraft and getting on before departure
local boarding = BoardingController.new(function(text: string, seconds: number?)
	hud:notify(text, seconds or 5)
end)
-- Riding a skydive plane as a passenger (the menu's SKYDIVE button)
local skydive = SkydiveController.new(remotes, {
	notify = function(text: string, seconds: number?)
		hud:notify(text, seconds or 5)
	end,
})
-- After / : the parachute, and the aircraft flying on without you
local eject = EjectController.new(remotes, {
	notify = function(text: string, seconds: number?)
		hud:notify(text, seconds or 5)
	end,
	getAircraft = function(): Model?
		if fc and fc.model and fc.model.Parent then
			return fc.model
		end
		if not fc and skydive:getPlane() then
			return skydive:getPlane() -- the skydive plane you jumped from
		end
		-- it crashed and the flight controller is gone: the wreck is still lying there
		for _, folderName in { "Aircraft", "Debris" } do
			local f = workspace:FindFirstChild(folderName)
			if f then
				for _, m in f:GetChildren() do
					if m:IsA("Model") and (m:GetAttribute("OwnerUserId") == player.UserId or m.Name == `Wreck_{player.UserId}`) and m.PrimaryPart then
						return m
					end
				end
			end
		end
		return nil
	end,
})
local stunts = StuntsHud.new({
	onRetry = function()
		(remotes:WaitForChild("RequestReset") :: RemoteEvent):FireServer()
	end,
	onMenu = function()
		menu:show()
	end,
})

local function command(name: string)
	return function()
		if fc then
			fc:command(name)
		end
	end
end

local flightPanel: any
-- Riding as a passenger: the cabin seat's view, and no flying controls on screen (the
-- Events button, the map and everything else stay).
local riding = false
local function setRiding(on: boolean)
	if on == riding then
		return
	end
	riding = on
	if fc and not fc.pilotless then
		flightPanel:setFlying(not on)
		if on then
			camera:setMode("cabin")
		elseif camera.mode == "cabin" then
			camera:setMode("cockpit")
		end
	end
end
local input = InputController.new({
	camera = function()
		hud:notify("Camera: " .. camera:cycle(), 2)
	end,
	eject = function()
		if fc and not fc.pilotless then
			(remotes:WaitForChild("RequestEject") :: RemoteEvent):FireServer("eject")
		end
	end,
	hud = function()
		hud:toggle()
	end,
	debug = function()
		hud:toggleDebug()
	end,
	menu = function()
		if menu:isOpen() then
			menu:hide()
		else
			menu:show()
		end
	end,
	reset = function()
		(remotes:WaitForChild("RequestReset") :: RemoteEvent):FireServer()
	end,
	fixAll = function()
		if fc then
			(remotes:WaitForChild("RequestRepair") :: RemoteEvent):FireServer()
		end
	end,
	controls = function()
		controlsPopup:toggle()
	end,
	music = function()
		sound:toggleMusic()
	end,
	silenceAlarms = function()
		sound:silenceAlarms()
	end,
	panel = function()
		if flightPanel then
			flightPanel:toggle()
		end
	end,
	minimap = function()
		minimap:toggle()
	end,
	events = function()
		hazardPanel:toggle()
	end,
	engines = command("engines"),
	assist = command("assist"),
	autoland = command("autoland"),
	passenger = command("passenger"),
	refillWater = command("refillWater"),
	autoScoop = command("autoScoop"),
	nozzlesDown = command("nozzlesDown"),
	nozzlesUp = command("nozzlesUp"),
})

flightPanel = FlightPanel.new(input, {})

local function stopFlying(keepMenuClosed: boolean?)
	if fc then
		fc:destroy()
		fc = nil
	end
	riding = false
	boarding:stop()
	eject:stop()
	sound:detach()
	input:unbind()
	camera:detach()
	hud:setFlying(false)
	hud:setStuntsMode(false)
	hazards:attach(nil)
	weatherCtl:attach(nil)
	hazardPanel:setFlying(false)
	stunts:stop()
	flightPanel:setFlying(false)
	minimap:setFlying(false)
	menu.flying = false
	if not keepMenuClosed then
		menu:show()
	end
end

-- Rockets -----------------------------------------------------------------------------
local function endRocket()
	if rocket then
		rocket:destroy()
		rocket = nil
	end
end
local function leaveRocket()
	if rocket then
		endRocket()
		;(remotes:WaitForChild("RocketEvent") :: RemoteEvent):FireServer("leave")
	end
end
local function requestRocket(design: any)
	if ReplicatedStorage:GetAttribute("WorldReady") ~= true then
		workshop:setStatus("The world is still being built. Try again in a moment.")
		return
	end
	workshop:setStatus("Rolling the rocket out to the pad...")
	;(remotes:WaitForChild("RequestRocket") :: RemoteEvent):FireServer(design)
end
workshop = RocketWorkshop.new({
	onLaunch = function(design: any)
		requestRocket(design)
	end,
	onBack = function()
		workshop:hide()
		menu:show()
	end,
})

-- The hangar: build and paint a plane. Opening it mid-flight ends the flight first.
local hangar: any
local function openHangar()
	leaveRocket()
	if fc then
		(remotes:WaitForChild("RequestLeave") :: RemoteEvent):FireServer()
		stopFlying()
	end
	menu:hide()
	hangar:show(HangarSync.myDesign())
end

-- Ask the server for an aircraft. While the world is still being built the request is
-- held and sent automatically when it is ready; if nothing comes back, say so.
local pendingOptions: any = nil
local requestId = 0
local function sendRequest(options: any)
	requestId += 1
	local id = requestId
	destination = options.destination
	menu:setStatus("Requesting aircraft...")
	;(remotes:WaitForChild("RequestSpawn") :: RemoteEvent):FireServer(options)
	task.delay(10, function()
		if id == requestId and not fc and menu:isOpen() then
			menu:setStatus("No answer from the server yet. Press Fly again in a moment.")
		end
	end)
end
local function requestFlight(options: any)
	if ReplicatedStorage:GetAttribute("WorldReady") ~= true then
		pendingOptions = options
		menu:setStatus("The world is still being built. Your flight starts as soon as it is ready...")
		return
	end
	sendRequest(options)
end

menu = Menu.new({
	onFly = function(options: any)
		leaveRocket()
		requestFlight(options)
	end,
	onHangar = function()
		openHangar()
	end,
	onRockets = function()
		menu:hide()
		workshop:show()
	end,
	onSkydive = function()
		if ReplicatedStorage:GetAttribute("WorldReady") ~= true then
			menu:setStatus("The world is still being built. Try again in a moment.")
			return
		end
		-- off whatever you were doing: the server seats a fresh character on the plane
		leaveRocket()
		if fc then
			stopFlying(true)
		end
		eject:stop()
		menu:setStatus("Finding you a seat on a skydive plane...")
		;(remotes:WaitForChild("RequestSkydive") :: RemoteEvent):FireServer("board")
	end,
	onWeather = function(w: any)
		weatherCtl:setOption(w)
	end,
	onTime = function(t: any)
		WorldFx.setTime(t)
	end,
	onFailure = function(id: string, on: boolean)
		if fc and menu.selection.mode == "sandbox" then
			fc:setFailure(id, on)
		end
	end,
})
hangar = HangarUI.new({
	onClose = function()
		menu:show()
	end,
	onFly = function(id: string, stats: any)
		menu:setCustomAircraft(id, true)
		menu:show()
		local warn = if stats and not stats.canFly then " Careful: the hangar thinks it may not fly!" else ""
		menu:setStatus("Your plane is ready. Pick an airport and press FLY!" .. warn)
	end,
})
HangarSync.start()
HangarSync.onMine(function(id: string)
	menu:setCustomAircraft(id, false)
end)
weatherCtl:setOption("calm")
WorldFx.setTime(GameConfig.timeOfDay[2])

local function onAssigned(model: Model, options: any, sp: any, repaired: boolean?)
	if fc then
		if repaired and type(options) == "table" then
			-- same flight: whoever was flying it still is
			options = table.clone(options)
			options.passenger = fc.captain ~= nil
		end
		fc:destroy()
		fc = nil
	end
	eject:stop() -- back in a cockpit after ejecting
	skydive:stop()
	boarding:stop()
	hazards:attach(nil, repaired)
	weatherCtl:attach(nil)
	sound:detach()
	if not model then
		return
	end
	-- Start the race HUD before anything yields, so the server's first race update
	-- (sent right after this event) is never missed.
	local racing = type(options) == "table" and options.mode == Stunts.MODE
	if repaired then
		-- Fix all: same flight, keep the race and mission going.
	elseif racing then
		stunts:start()
	else
		stunts:stop()
	end
	hud:setStuntsMode(racing)
	model:WaitForChild("Core", 10)
	local cfg = Registry.get(model:GetAttribute("AircraftId") :: string)
	fc = FlightController.new(model, options, sp, remotes, input)
	-- Passengers get on first (before anything below can fail and skip it).
	if not repaired and type(sp) == "table" and Boarding.applies(cfg, sp.kind, options.mode) then
		local okB, errB = pcall(function()
			boarding:start(model, cfg, input)
		end)
		if not okB then
			warn("[Boarding] " .. tostring(errB))
		end
	end
	fc.windProvider = function(pos: Vector3, t: number): Vector3
		return WorldFx.wind(pos, t) + hazards:windAt(pos, t)
	end
	fc.boardingHold = function(): boolean
		return boarding.active -- the captain waits until everyone is on
	end
	hazards:attach(fc, repaired)
	weatherCtl:attach(fc)
	hazardPanel:setFlying(true)
	sound:attach(fc)
	destination = options.destination
	input:bind()
	camera:attach(model, cfg)
	hud:setFlying(true)
	flightPanel:setFlying(true)
	minimap:setFlying(true)
	menu.flying = true
	menu:hide()
	riding = false
	setRiding(fc.captain ~= nil)
	local airline = Airlines.get(options.airlineId)
	if not repaired and airline and Airlines.fits(cfg) then
		hud:notify(if riding then `Welcome aboard {airline.name}!` else `You're flying for {airline.name}`, 5)
	end
end

-- / : the server has put the pilot outside the aircraft. Everything that belongs to
-- flying it stops; the aircraft keeps going on its own (FlightController pilotless) and
-- the parachute takes over.
local function onEjected(kind: string, onGround: boolean, pos: Vector3, vel: Vector3)
	if skydive:isRiding() then
		-- out of the skydive plane's door
		skydive:stop()
		menu:hide()
	elseif not fc or fc.pilotless then
		return
	else
		fc:abandon(onGround)
		boarding:stop()
		input:unbind()
		camera:detach()
		sound:detach()
		hud:setFlying(false)
		flightPanel:setFlying(false)
		minimap:setFlying(false)
		hazardPanel:setFlying(false)
		controlsPopup:hide()
		menu.flying = false -- (nothing to resume: the menu offers FLY)
	end
	eject:start(kind, onGround, pos, vel)
	hud:notify(Eject.message(kind, onGround), 6)
end
;(remotes:WaitForChild("SkydiveBoarded") :: RemoteEvent).OnClientEvent:Connect(function(plane: any)
	if typeof(plane) ~= "Instance" or not plane:IsA("Model") then
		return
	end
	local ok, err = xpcall(function()
		eject:stop()
		if fc then
			stopFlying(true)
		end
		menu:hide()
		skydive:start(plane)
		hud:notify("You're on the skydive plane! Press / or J to jump when you're ready. Your parachute only opens when YOU press / or Space.", 8)
	end, debug.traceback)
	if not ok then
		warn("[Skydive] " .. tostring(err))
	end
end)
;(remotes:WaitForChild("Ejected") :: RemoteEvent).OnClientEvent:Connect(function(kind: any, onGround: any, pos: any, vel: any)
	if type(kind) ~= "string" or typeof(pos) ~= "Vector3" or typeof(vel) ~= "Vector3" then
		return
	end
	local ok, err = xpcall(onEjected, debug.traceback, kind, onGround == true, pos, vel)
	if not ok then
		warn("[Eject] " .. tostring(err))
	end
end)
;(remotes:WaitForChild("AircraftAssigned") :: RemoteEvent).OnClientEvent:Connect(function(model: Model, options: any, sp: any, repaired: any)
	requestId += 1 -- answered
	local ok, err = xpcall(onAssigned, debug.traceback, model, options, sp, repaired == true)
	if not ok then
		warn("[Flight] could not start the flight: " .. tostring(err))
		menu:setStatus("Could not start the flight (see Output, F9): " .. tostring(err):split("\n")[1])
	end
end)

-- Fix all: the server put new parts on this same aircraft. Keep flying, just repaired.
;(remotes:WaitForChild("AircraftRepaired") :: RemoteEvent).OnClientEvent:Connect(function(model: any)
	if not fc or fc.model ~= model then
		return
	end
	local ok, err = xpcall(function()
		fc:repairInPlace()
		hazards:attach(fc, true) -- engine fires out, weather stays
		camera:setMode(camera.mode) -- cockpit view hides the new outside parts
	end, debug.traceback)
	if not ok then
		warn("[Flight] Fix all: " .. tostring(err))
	end
end)

;(remotes:WaitForChild("RocketAssigned") :: RemoteEvent).OnClientEvent:Connect(function(model: any, design: any, slotX: any)
	local ok, err = xpcall(function()
		if typeof(model) ~= "Instance" or not model:IsA("Model") then
			return
		end
		-- leave the plane behind (the server already took it away)
		eject:stop()
		boarding:stop()
		if fc then
			fc:destroy()
			fc = nil
			sound:detach()
			input:unbind()
			camera:detach()
			hud:setFlying(false)
			hud:setStuntsMode(false)
			hazards:attach(nil)
			weatherCtl:attach(nil)
			hazardPanel:setFlying(false)
			stunts:stop()
			flightPanel:setFlying(false)
			minimap:setFlying(false)
			menu.flying = false
		end
		endRocket()
		menu:hide()
		workshop:hide()
		hud:setVisible(false)
		model:WaitForChild("Root", 10)
		rocket = RocketController.new(model, design, if type(slotX) == "number" then slotX else 0, remotes, {
			onWorkshop = function()
				leaveRocket()
				hud:setVisible(true)
				workshop:show()
			end,
			onRelaunch = function(d: any)
				requestRocket(d)
			end,
			onEnded = function()
				endRocket()
				hud:setVisible(true)
				workshop:show()
			end,
		})
	end, debug.traceback)
	if not ok then
		warn("[Rocket] could not start the rocket: " .. tostring(err))
		workshop:setStatus("Could not start the rocket (see Output, F9)")
	end
end)

;(remotes:WaitForChild("MissionUpdate") :: RemoteEvent).OnClientEvent:Connect(function(data: any)
	hud:setMission(data)
	if data and data.destination then
		destination = data.destination
	end
end)
;(remotes:WaitForChild("StuntsUpdate") :: RemoteEvent).OnClientEvent:Connect(function(data: any)
	stunts:onUpdate(data)
end)
;(remotes:WaitForChild("LandingResult") :: RemoteEvent).OnClientEvent:Connect(function(result: any)
	hud:showLanding(result)
end)
;(remotes:WaitForChild("DentFx") :: RemoteEvent).OnClientEvent:Connect(function(model: any, comp: any, point: any, dir: any, depth: any)
	if typeof(model) ~= "Instance" or not model:IsA("Model") or type(comp) ~= "string" then
		return
	end
	if typeof(point) ~= "Vector3" or typeof(dir) ~= "Vector3" or type(depth) ~= "number" or depth ~= depth or depth <= 0 then
		return
	end
	local cam = workspace.CurrentCamera
	local core = (model :: Model).PrimaryPart
	if not core or (cam and (cam.CFrame.Position - core.Position).Magnitude > 1500) then
		return -- too far away to see a dent
	end
	MeshSkins.onDent(model :: Model, comp, point, dir, math.min(depth, 2))
end)
;(remotes:WaitForChild("CrashFx") :: RemoteEvent).OnClientEvent:Connect(function(kind: any, pos: any, intensity: any, vel: any)
	if type(kind) ~= "string" or typeof(pos) ~= "Vector3" or type(intensity) ~= "number" or intensity ~= intensity then
		return
	end
	if vel ~= nil and typeof(vel) ~= "Vector3" then
		return
	end
	local cam = workspace.CurrentCamera
	if cam and (cam.CFrame.Position - pos).Magnitude > 4000 then
		return
	end
	Effects.crashFx(kind, pos, intensity, vel)
end)
;(remotes:WaitForChild("Notify") :: RemoteEvent).OnClientEvent:Connect(function(text: string)
	requestId += 1 -- answered
	hud:notify(text)
	if menu:isOpen() then
		menu:setStatus(text)
	end
	if workshop and workshop:isOpen() then
		workshop:setStatus(text)
	end
end)

-- The menu and controls keys work even when not flying (flight keys are unbound then).
local function keysFor(action: string): { [Enum.KeyCode]: boolean }
	local set = {}
	for _, b in Controls.KEYMAP do
		if b.action == action then
			for _, name in b.keys do
				local ok, code = pcall(function()
					return (Enum.KeyCode :: any)[name]
				end)
				if ok and code then
					set[code] = true
				end
			end
		end
	end
	return set
end
local menuKeys, controlsKeys, musicKeys = keysFor("menu"), keysFor("controls"), keysFor("music")
local resetKeys = keysFor("reset")
UserInputService.InputBegan:Connect(function(io, processed)
	-- (after ejecting, the aircraft flies on without you: the menu and R work again)
	if processed or (fc and not fc.pilotless) or rocket or workshop:isOpen() or hangar:isOpen() then
		return -- (the rocket, the workshop and the hangar have their own keys)
	end
	if menuKeys[io.KeyCode] then
		if menu:isOpen() then
			menu:hide()
		else
			menu:show()
		end
	elseif controlsKeys[io.KeyCode] then
		controlsPopup:toggle()
	elseif musicKeys[io.KeyCode] then
		sound:toggleMusic()
	elseif resetKeys[io.KeyCode] then
		-- R also works once the aircraft is gone (lost at sea, wrecked and cleared away):
		-- the flight keys are unbound then, so without this it did nothing.
		(remotes:WaitForChild("RequestReset") :: RemoteEvent):FireServer()
	end
end)

player.CharacterAdded:Connect(function(char)
	eject:stop()
	skydive:stop()
	-- A reset gives a fresh character for the new aircraft: only a flight that belongs to
	-- an older character ends here.
	if fc and fc.character ~= char then
		local seat = fc.model:FindFirstChild("PilotSeat", true)
		local occupant = seat and seat:IsA("Seat") and seat.Occupant
		if occupant and occupant.Parent == char then
			fc.character = char -- already seated in this flight's aircraft: keep flying
			task.defer(function()
				if fc and camera.model then
					workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
					camera:setMode(camera.mode)
				end
			end)
		else
			stopFlying()
		end
	end
	if rocket then
		endRocket()
		hud:setVisible(true)
		workshop:show()
	end
end)

RunService.PreSimulation:Connect(function(dt)
	eject:step(dt)
	if fc then
		fc:step(dt)
		if not fc.alive then
			if fc.pilotless then
				-- the empty aircraft is gone (lost at sea, cleared away): you're still out here
				fc:destroy()
				fc = nil
			else
				stopFlying()
			end
		end
	end
end)

-- Wildfire labels: live distance from the aircraft (or the character) under "WILDFIRE"
local fireLabelTimer = 0
local function updateFireDistances(dt: number)
	fireLabelTimer -= dt
	if fireLabelTimer > 0 then
		return
	end
	fireLabelTimer = 0.2
	local folder = workspace:FindFirstChild("Wildfires")
	if not folder then
		return
	end
	local from: Vector3? = nil
	if fc and fc.core and fc.core.Parent then
		from = fc.core.Position
	else
		local cam = workspace.CurrentCamera
		from = cam and cam.Focus.Position
	end
	if not from then
		return
	end
	for _, m in folder:GetChildren() do
		local gui = m:FindFirstChild("FireLabel", true)
		local dist = gui and gui:FindFirstChild("Distance")
		local base = gui and gui.Parent
		if dist and base and base:IsA("BasePart") then
			local p = base.Position
			local d = Vector3.new(p.X - from.X, 0, p.Z - from.Z).Magnitude * 0.28 -- metres
			local nm = d / 1852
			;(dist :: TextLabel).Text = if nm < 0.5 then string.format("%d m away", math.floor(d / 10 + 0.5) * 10) else string.format("%.1f nm away", nm)
		end
	end
end

RunService.Heartbeat:Connect(function(dt)
	updateFireDistances(dt)
	skydive:update()
	RocketFx.update(dt)
	emergency:update(dt)
	boarding:update(dt)
	crowd:update(dt)
	WorldFx.update(dt, if fc then fc.model else nil)
	regionSky:update(dt)
	hazards:update(dt)
	weatherCtl:update(dt)
	hazardPanel:setStatus(hazards:status() .. "\n" .. weatherCtl:statusLine())
	local piloting = fc ~= nil and not fc.pilotless
	if piloting then
		sound:update(dt, camera.mode)
	end
	sound:updateMusic(dt)
	if piloting then
		setRiding(fc.captain ~= nil)
		if fc.captain and fc.nav.destination then
			destination = fc.nav.destination -- where the captain is taking you
		end
		hud:update(fc.telemetry, destination)
		flightPanel:update(fc.telemetry)
		minimap:update(fc.telemetry, destination, fc.model)
		local core = fc.model.PrimaryPart
		stunts:update(if core then core.Position else nil)
	else
		hud:update(nil, nil)
	end
end)

-- Wait for the world last, so every handler above is already connected (a message the
-- server sends while the world builds is never lost).
if ReplicatedStorage:GetAttribute("WorldReady") ~= true then
	local function showStage()
		if pendingOptions == nil then
			local stage = ReplicatedStorage:GetAttribute("WorldStage")
			menu:setStatus("Building the world" .. (if type(stage) == "string" then ": " .. stage else "") .. " (first load takes a little while)...")
		end
	end
	showStage()
	local stageConn = ReplicatedStorage:GetAttributeChangedSignal("WorldStage"):Connect(showStage)
	task.spawn(function()
		while ReplicatedStorage:GetAttribute("WorldReady") ~= true do
			ReplicatedStorage:GetAttributeChangedSignal("WorldReady"):Wait()
		end
		stageConn:Disconnect()
		menu:refresh()
		if pendingOptions then
			local o = pendingOptions
			pendingOptions = nil
			sendRequest(o)
		else
			menu:setStatus("Ready. Press Fly!")
		end
	end)
end
