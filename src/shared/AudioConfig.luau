--!strict
-- Every sound the game can play, in one place.
--
-- HOW TO ADD A SOUND
--   1. Find an audio asset in the Creator Store (Studio: Toolbox -> Audio, or
--      create.roblox.com/store/audio). Copy its numeric asset ID.
--   2. Paste the number into `id` below, e.g.  id = "1234567890",
--   3. Play. Nothing else needs to change.
--
-- An id can also be a list of candidates: the game checks them when you start flying and
-- uses the first one that loads (Output prints "[Audio] N sounds loaded" and names any
-- slot with no working ID). The IDs below are starter picks from the Creator Store; swap
-- in ones you like better.
--
-- An empty id ("") means "no sound for this slot": the game stays silent there and never
-- errors. You can fill the slots in any order. Looping slots should be seamless loops;
-- one-shot slots should start immediately (no leading silence).
--
-- volume    : loudness at full effect (0..10, Roblox Sound.Volume; most sounds sit at 0.3..1)
-- pitchMin  : playback speed at the low end of the effect (idle, slow), loops only
-- pitchMax  : playback speed at the high end (full thrust, fast), loops only
-- group     : "exterior" sounds are muffled in the cockpit view, "cockpit" sounds are not

local AudioConfig = {}

AudioConfig.masterVolume = 1.0

AudioConfig.sounds = {
	-- Engines: jets (turbofan) -------------------------------------------------------
	jetWhine = { id = { "183339994", "11124180820", "123172515633498", "9116932100" }, volume = 0.7, pitchMin = 0.55, pitchMax = 1.35, looped = true, group = "exterior" },
	jetRumble = { id = { "169572883", "9113060656" }, volume = 0.9, pitchMin = 0.8, pitchMax = 1.1, looped = true, group = "exterior" },
	-- Engines: propellers (turboprop) --------------------------------------------------
	propDrone = { id = { "8907185231", "142317661", "117380424798601" }, volume = 0.8, pitchMin = 0.6, pitchMax = 1.25, looped = true, group = "exterior" },
	propRumble = { id = { "117380424798601", "142317661" }, volume = 0.6, pitchMin = 0.85, pitchMax = 1.1, looped = true, group = "exterior" },
	-- Engines: fighters and supersonic (turbojet roar, afterburner) ----------------------
	jetRoar = { id = { "169572883", "9113060656" }, volume = 0.9, pitchMin = 0.75, pitchMax = 1.2, looped = true, group = "exterior" },
	afterburner = { id = { "169572883" }, volume = 1.0, pitchMin = 0.7, pitchMax = 0.85, looped = true, group = "exterior" },
	-- Engines: pistons and turbine hum --------------------------------------------------
	pistonEngine = { id = { "141268701", "6596052671", "8907185231" }, volume = 0.8, pitchMin = 0.55, pitchMax = 1.3, looped = true, group = "exterior" },
	stuntEngine = { id = { "117380424798601", "8907185231", "141268701" }, volume = 0.8, pitchMin = 0.6, pitchMax = 1.45, looped = true, group = "exterior" },
	turbineHum = { id = { "11124180820", "183339994" }, volume = 0.5, pitchMin = 0.7, pitchMax = 1.3, looped = true, group = "exterior" },
	-- Engine start (one-shot, plays once when you press the start key)
	engineStart = { id = { "4686865643" }, volume = 0.7, looped = false, group = "exterior" },

	-- Airflow and rolling --------------------------------------------------------------
	wind = { id = { "9125742111", "147722270", "9125515917" }, volume = 0.8, pitchMin = 0.7, pitchMax = 1.3, looped = true, group = "exterior" },
	runwayRoll = { id = { "9125351349" }, volume = 0.6, pitchMin = 0.8, pitchMax = 1.25, looped = true, group = "exterior" },

	-- Mechanical -----------------------------------------------------------------------
	gearMotor = { id = { "9112838396", "9118977972" }, volume = 0.5, pitchMin = 1, pitchMax = 1, looped = true, group = "exterior" },
	gearLock = { id = { "9116673068" }, volume = 0.8, looped = false, group = "exterior" }, -- clunk when gear locks up/down
	flapMotor = { id = { "9118977972", "9112838396" }, volume = 0.4, pitchMin = 1, pitchMax = 1, looped = true, group = "exterior" },

	-- Touchdown and impacts ------------------------------------------------------------
	touchdown = { id = { "9113471570" }, volume = 1.0, looped = false, group = "exterior" }, -- tyre thump; louder on hard landings
	tyreSqueal = { id = { "772085046", "444542087" }, volume = 0.8, looped = false, group = "exterior" },
	impactLight = { id = { "9116523525" }, volume = 0.9, looped = false, group = "exterior" }, -- scrapes, bumps, clipped objects
	impactHeavy = { id = { "9116546593" }, volume = 1.2, looped = false, group = "exterior" }, -- big hits, parts breaking off
	crash = { id = { "9114224800", "9114554766" }, volume = 1.5, looped = false, group = "exterior" }, -- aircraft destroyed

	-- Cockpit warnings (not muffled) ----------------------------------------------------
	-- These behave like a real airliner's aural alerts. The most realistic versions are the
	-- original synthesised files in assets/audio/: upload them once and paste their IDs into
	-- AudioConfig.uploadedAlarms below (see docs/ALARMS.md). Until then the Creator Store
	-- picks here stand in.
	--
	-- stickShaker: the control column rattles as the wing nears the stall (the real stall
	-- warning) and keeps rattling while stalled
	stickShaker = { id = { "9114890677" }, volume = 0.8, pitchMin = 1, pitchMax = 1, looped = true, group = "cockpit" },
	-- stallWarning: the electronic "cricket" with the spoken STALL, once the wing has stalled
	stallWarning = { id = { "9113083860" }, volume = 0.5, pitchMin = 1, pitchMax = 1, looped = true, group = "cockpit" },
	-- fireBell: rings while an engine burns, until silenced; overspeedClacker: above Vmo
	fireBell = { id = { "130821037", "250244656" }, volume = 0.6, pitchMin = 1, pitchMax = 1, looped = true, group = "cockpit" },
	overspeedClacker = { id = { "rbxasset://sounds/clickfast.wav", "9114651987" }, volume = 0.6, pitchMin = 1, pitchMax = 1, looped = true, group = "cockpit" },
	-- Master warning (red: a part failing or breaking off): a repetitive chime that keeps
	-- going until you silence it (the silence key, like pushing the flashing light).
	-- Master caution (amber: engine out, jammed controls, hydraulics, fuel leak, low fuel,
	-- damage): a single chime.
	masterWarning = { id = { "9113086365", "9113085665" }, volume = 0.6, pitchMin = 1, pitchMax = 1, looped = true, group = "cockpit" },
	masterCaution = { id = { "7149373060", "2909601104" }, volume = 0.6, looped = false, group = "cockpit" },
	-- The GPWS "whoop whoop" siren, played just before the spoken "pull up" (the whoop is a
	-- sound, never a spoken word). maxSeconds: the voice starts when the whoop ends.
	gpwsWhoop = { id = { "386179883", "224090283" }, volume = 0.8, looped = false, group = "cockpit", maxSeconds = 1.3 },
	-- The reactive windshear siren: a two-tone hi-lo siren, then "Windshear" three times.
	-- Silent until assets/audio/windshear_siren.ogg is uploaded (see docs/ALARMS.md).
	windshearSiren = { id = "", volume = 0.8, looped = false, group = "cockpit", maxSeconds = 1.0 },
	gearWarning = { id = { "9113086365" }, volume = 0.5, pitchMin = 1, pitchMax = 1, looped = true, group = "cockpit" },
	-- The autopilot disconnect wail, when autoland or auto refill lets go
	autopilotDisconnect = { id = "", volume = 0.6, looped = false, group = "cockpit" },

	-- GPWS voice callouts (one-shots, repeated while the danger lasts) -----------------
	-- `text` is spoken with Roblox text-to-speech in the GPWS voice (gpwsVoice below) when
	-- the slot has no id. A recorded clip in `id` always wins. The wording follows the real
	-- airliner ground proximity warning system: short, hard, repeated with no pause.
	-- `prefix`: a sound played first, the voice starting as it ends (the "whoop whoop"
	-- before PULL UP, the siren before WINDSHEAR).
	calloutPullUp = { id = "", volume = 1.2, looped = false, group = "cockpit", text = "Pull up.", repeatEvery = 2.0, prefix = "gpwsWhoop" },
	calloutWindshear = { id = "", volume = 1.2, looped = false, group = "cockpit", text = "Windshear. Windshear. Windshear.", repeatEvery = 4.2, prefix = "windshearSiren" },
	calloutTerrain = { id = "", volume = 1.1, looped = false, group = "cockpit", text = "Terrain. Terrain.", repeatEvery = 2.4 },
	calloutCautionTerrain = { id = "", volume = 0.9, looped = false, group = "cockpit", text = "Caution, terrain. Caution, terrain.", repeatEvery = 7 },
	calloutOverspeed = { id = "", volume = 0.9, looped = false, group = "cockpit", text = "Overspeed. Overspeed.", repeatEvery = 6 },
	calloutSinkRate = { id = "", volume = 0.9, looped = false, group = "cockpit", text = "Sink rate.", repeatEvery = 2 },
	calloutTooLowGear = { id = "", volume = 0.9, looped = false, group = "cockpit", text = "Too low. Gear.", repeatEvery = 2.6 },
	calloutTooLowFlaps = { id = "", volume = 0.9, looped = false, group = "cockpit", text = "Too low. Flaps.", repeatEvery = 2.6 },
	calloutTooLowTerrain = { id = "", volume = 0.9, looped = false, group = "cockpit", text = "Too low. Terrain.", repeatEvery = 2.6 },
	calloutDontSink = { id = "", volume = 0.9, looped = false, group = "cockpit", text = "Don't sink.", repeatEvery = 2.2 },
	calloutBankAngle = { id = "", volume = 0.9, looped = false, group = "cockpit", text = "Bank angle. Bank angle.", repeatEvery = 3 },
	calloutStall = { id = "", volume = 1.0, looped = false, group = "cockpit", text = "Stall. Stall.", repeatEvery = 2 },

	-- Automatic radio altitude callouts on approach (GPWS voice) ------------------------
	calloutAlt2500 = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "Twenty five hundred." },
	calloutAlt1000 = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "One thousand." },
	calloutAlt500 = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "Five hundred." },
	calloutMinimums = { id = "", volume = 0.85, looped = false, group = "cockpit", text = "Minimums." },
	calloutAlt100 = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "One hundred." },
	calloutAlt50 = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "Fifty." },
	calloutAlt40 = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "Forty." },
	calloutAlt30 = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "Thirty." },
	calloutAlt20 = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "Twenty." },
	calloutAlt10 = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "Ten." },

	-- Takeoff callouts by the other pilot (a human voice, not the GPWS) ----------------
	calloutEightyKnots = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "Eighty knots.", voice = "pilot" },
	calloutRotate = { id = "", volume = 0.8, looped = false, group = "cockpit", text = "Rotate.", voice = "pilot" },

	-- Cabin and cockpit ambience ---------------------------------------------------------
	cabinChime = { id = { "154605406", "142301402" }, volume = 0.6, looped = false, group = "cockpit" }, -- climbing/descending through 10,000 ft
	cockpitAmbience = { id = "", volume = 0.25, pitchMin = 1, pitchMax = 1, looped = true, group = "cockpit" }, -- avionics fans and hum

	-- Background ATC radio chatter. Fill any of these with radio-chatter clips; they're
	-- picked at random. With none filled, made-up exchanges are spoken with text-to-speech.
	-- Clips longer than mix.atcMaxSeconds are cut off.
	atcChatter1 = { id = { "251668919" }, volume = 0.35, looped = false, group = "cockpit" },
	atcChatter2 = { id = { "676395133" }, volume = 0.35, looped = false, group = "cockpit" },
	atcChatter3 = { id = "", volume = 0.35, looped = false, group = "cockpit" },
	atcChatter4 = { id = "", volume = 0.35, looped = false, group = "cockpit" },
	atcChatter5 = { id = "", volume = 0.35, looped = false, group = "cockpit" },
}

-- YOUR UPLOADED ALARM SOUNDS ------------------------------------------------------------
-- The files in assets/audio/ are original cockpit alarms made for this game (see
-- tools/synth_alarms.py). Roblox can only play audio that has been uploaded, so:
--   1. Studio: View -> Asset Manager -> Bulk Import, pick every .ogg in assets/audio/
--      (or Creator Hub -> Creations -> Audio -> Upload, one at a time).
--   2. Right-click each uploaded sound -> Copy Asset ID, and paste it next to its file below.
-- A pasted ID is tried first; the Creator Store picks above stay as the fallback.
AudioConfig.uploadedAlarms = {
	masterWarning = { file = "master_warning_loop.ogg", id = "" },
	masterCaution = { file = "master_caution.ogg", id = "" },
	fireBell = { file = "fire_bell_loop.ogg", id = "" },
	overspeedClacker = { file = "overspeed_clacker_loop.ogg", id = "" },
	stickShaker = { file = "stick_shaker_loop.ogg", id = "" },
	stallWarning = { file = "stall_cricket_loop.ogg", id = "" },
	gearWarning = { file = "gear_horn_loop.ogg", id = "" },
	gpwsWhoop = { file = "gpws_whoop.ogg", id = "", maxSeconds = 0.9 },
	windshearSiren = { file = "windshear_siren.ogg", id = "", maxSeconds = 1.0 },
	autopilotDisconnect = { file = "autopilot_disconnect.ogg", id = "" },
	cabinChime = { file = "cabin_chime.ogg", id = "" },
}

-- Put each pasted ID at the front of its slot's candidate list.
local allSounds: any = AudioConfig.sounds
for slot, up in AudioConfig.uploadedAlarms :: { [string]: any } do
	local sc: any = allSounds[slot]
	local id = string.match(tostring(up.id or ""), "%d+")
	if sc and id then
		local list: { any } = if type(sc.id) == "table" then table.clone(sc.id) elseif sc.id ~= "" then { sc.id } else {}
		table.insert(list, 1, id)
		sc.id = list
		if up.maxSeconds then
			sc.maxSeconds = up.maxSeconds
		end
	end
end

-- Background music: soft, upbeat tracks from Roblox's licensed music library, played in
-- a shuffled loop at low volume. It ducks under warnings, callouts and ATC. Toggle in
-- game with O. Swap in any Creator Store music IDs you like.
AudioConfig.music = {
	enabled = true, -- on when the game starts
	tracks = { "9043887091", "9046862738", "9046863579", "1837768517", "9046866578" },
	volume = 0.12, -- low: background only
	duckedVolume = 0.035, -- while a warning, callout or ATC is talking
	fade = 1.5, -- seconds to fade in or out
	gapSeconds = 4, -- quiet between tracks
}

-- Volume of spoken ATC chatter when no clips are filled in.
AudioConfig.atcVoiceVolume = 0.35

-- Speak callouts with Roblox text-to-speech when their slot has no id. Turn off to keep
-- callouts silent until recorded clips are added.
AudioConfig.useTextToSpeech = true
-- The GPWS voice: hard, clipped callouts through a small cockpit speaker, like the
-- American male voice of a real airliner's warning computer. voiceId: a Roblox
-- text-to-speech voice (list below): "3" is the US male voice ("1" is the British male
-- voice the first sound build used). pitch in semitones; speed 1 = normal; speaker =
-- band-limited, slightly gritty cockpit-speaker tone.
AudioConfig.gpwsVoice = { voiceId = "3", pitch = -2, speed = 1.12, speaker = true }
-- The other pilot's takeoff callouts ("eighty knots", "rotate"): a human voice in the cockpit.
AudioConfig.pilotVoice = { voiceId = "5", pitch = 0, speed = 1.0, speaker = false }
AudioConfig.ttsVoiceId = AudioConfig.gpwsVoice.voiceId -- older name, kept for anything that reads it

-- Radio voices (Roblox voice IDs: 1 British male, 2 British female, 3 US male, 4 US
-- female, 5 US male #2, 6 US female #2, 7 Australian male, 8 Australian female).
-- Controllers and pilots use different voices; each pilot also gets a small pitch shift
-- so two pilots on the same voice still sound like different people.
AudioConfig.atcControllerVoices = { "4", "3" }
AudioConfig.atcPilotVoices = { "2", "6", "7", "8" } -- not "1" (the GPWS voice) or "5" (your co-pilot)
AudioConfig.atcPilotPitch = 2.5 -- +/- semitones

-- Engine sound types. Each has a main "whine" layer (pitch and level follow N1) and a
-- "rumble" layer (follows thrust), plus optional extra layers:
--   follow = "n1" | "thrust" | "afterburner" (lit afterburners only)
-- pitch scales every layer; whineGain / rumbleGain scale their volume.
AudioConfig.profiles = {
	turbofan = { whine = "jetWhine", rumble = "jetRumble" }, -- airliners
	heavy = { whine = "jetWhine", rumble = "jetRumble", pitch = 0.82, rumbleGain = 1.25, whineGain = 0.85 }, -- jumbos
	bizjet = { whine = "jetWhine", rumble = "jetRumble", pitch = 1.22, rumbleGain = 0.7 }, -- small fast whine
	fighter = { whine = "jetWhine", rumble = "jetRoar", pitch = 1.1, whineGain = 0.6, rumbleGain = 1.2 }, -- raw turbojet roar
	supersonic = { -- Concorde-style turbojets: roar, plus afterburners at full throttle
		whine = "jetWhine", rumble = "jetRoar", pitch = 0.95, whineGain = 0.5, rumbleGain = 1.2,
		extra = { { slot = "afterburner", follow = "afterburner", gain = 1 } },
	},
	turboprop = { -- propeller drone with a turbine whine underneath
		whine = "propDrone", rumble = "propRumble",
		extra = { { slot = "turbineHum", follow = "n1", gain = 0.35 } },
	},
	piston = { whine = "pistonEngine", rumble = "propRumble", rumbleGain = 0.6 }, -- light planes
	radial = { whine = "pistonEngine", rumble = "propRumble", pitch = 0.72, rumbleGain = 0.9 }, -- vintage biplane
	stunt = { whine = "stuntEngine", rumble = "propRumble", pitch = 1.15, rumbleGain = 0.5 }, -- high-revving aerobatic
	electric = { whine = "turbineHum", rumble = "propRumble", pitch = 1.45, whineGain = 0.55, rumbleGain = 0.35 }, -- quiet motor hum (hangar builds)
	-- hangar engines
	propfan = { -- open rotor: a fast, rasping propeller buzz over a jet core
		whine = "propDrone", rumble = "jetRumble", pitch = 1.35, whineGain = 1.1, rumbleGain = 0.6,
		extra = { { slot = "turbineHum", follow = "n1", gain = 0.5 } },
	},
	pulsejet = { -- a deep, rattling drone: the tube banging about 50 times a second
		whine = "pistonEngine", rumble = "jetRoar", pitch = 0.5, whineGain = 1.3, rumbleGain = 1.0,
	},
	ramjet = { -- a turbojet core that turns into a ramjet's roar as the ram burner lights
		whine = "jetWhine", rumble = "jetRoar", pitch = 0.85, whineGain = 0.45, rumbleGain = 1.1,
		extra = { { slot = "afterburner", follow = "afterburner", gain = 1.2 } },
	},
	helicopter = { -- turbine whine over a deep, slow rotor drone (the rotor's beat)
		whine = "turbineHum", rumble = "propDrone", pitch = 0.62, whineGain = 1.3, rumbleGain = 1.15,
		extra = { { slot = "propRumble", follow = "n1", gain = 0.7 } },
	},
}
-- Older names some aircraft configs use (their `soundProfile`).
AudioConfig.profileAliases = { jet = "turbofan", prop = "turboprop" }

-- Which sound type each aircraft uses, and its own pitch so planes of the same type
-- still sound different. Unknown aircraft use the config's soundProfile, else turbofan.
AudioConfig.aircraftProfile = {
	bumble = "radial",
	meadowlark4 = "piston",
	sprite = "stunt",
	ridgehopper = "piston",
	puffin = "piston",
	breezetwin = "turboprop",
	silverline8 = "bizjet",
	swiftletj3 = "fighter",
	vectorx1 = "fighter",
	nightjart2 = "fighter",
	kestrel72 = "turboprop",
	rainmaker = "turboprop",
	meridian200 = "turbofan",
	hauler4 = "turboprop",
	atlas400 = "heavy",
	arrowstar = "supersonic",
	celestia800 = "heavy",
	skylark90 = "turbofan",
	horizon350 = "heavy",
	colossus6 = "heavy",
	zenith990 = "heavy",
	leviathan8 = "turboprop",
	twinspan6 = "heavy",
	wren172 = "piston",
	hoverhawk = "fighter",
	herontr = "turboprop",
	starlancef4 = "fighter",
	gyrfalconf2 = "fighter",
	stormcresti25 = "fighter",
	wraiths5 = "fighter",
	nightstreakr3 = "supersonic",
	whitecrestxb = "supersonic",
	cometxr = "supersonic",
	crosswindx9 = "fighter",
	hushdartx = "bizjet",
	sonicjet55 = "supersonic",
	sunglider = "turboprop",
	redline = "radial",
	dragonflyh1 = "helicopter",
	wasph2 = "helicopter",
	kingfisherh3 = "helicopter",
	lifelinem4 = "helicopter",
	whirlwindx10 = "helicopter",
	ironwinga6 = "helicopter",
	muleu7 = "helicopter",
	tidewatchs5 = "helicopter",
	packhorsec9 = "helicopter",
	titant8 = "helicopter",
}
AudioConfig.aircraftPitch = {
	-- helicopters (all use the "helicopter" sound from their config): small ones higher
	dragonflyh1 = 1.3, -- a piston-engined trainer, a busy little rattle
	wasph2 = 1.15,
	kingfisherh3 = 1.08,
	lifelinem4 = 1.0,
	whirlwindx10 = 1.12,
	ironwinga6 = 0.96,
	muleu7 = 0.9,
	tidewatchs5 = 0.86,
	packhorsec9 = 0.78, -- two big rotors: a deep double beat
	titant8 = 0.74, -- the biggest rotor: the deepest
	meadowlark4 = 1.08, -- small trainer: a bit higher
	ridgehopper = 0.92, -- bigger bush-plane engine
	puffin = 1.0,
	breezetwin = 1.1,
	kestrel72 = 1.0,
	rainmaker = 0.9,
	hauler4 = 0.82, -- four big props
	swiftletj3 = 1.12, -- trainer jet
	vectorx1 = 1.05,
	nightjart2 = 0.94, -- twin engines, deeper
	meridian200 = 1.0,
	atlas400 = 1.0,
	celestia800 = 0.94,
	skylark90 = 1.08, -- smaller fans: a bit higher
	horizon350 = 0.9, -- two giant fans
	colossus6 = 0.86, -- six big engines: the deepest rumble
	zenith990 = 0.87, -- the two biggest fans of all
	leviathan8 = 0.78, -- eight big props: a deep drone
	twinspan6 = 0.84,
	wren172 = 1.14, -- the little trainer: higher still
	hoverhawk = 0.88, -- one big lift-jet
	herontr = 0.86, -- two huge tilting rotors
	starlancef4 = 0.98,
	gyrfalconf2 = 0.9, -- twin afterburning jets
	stormcresti25 = 0.84, -- the biggest fighter engines
	wraiths5 = 1.0,
	nightstreakr3 = 0.9,
	whitecrestxb = 0.82, -- six jets
	cometxr = 1.2, -- rocket: a harsh, high roar
	crosswindx9 = 1.08,
	hushdartx = 0.9,
	sonicjet55 = 1.1,
	sunglider = 1.3, -- small electric motors: a thin whine
	redline = 0.85, -- a huge racing piston engine
}
AudioConfig.defaultProfile = "turbofan"

-- Mixing ------------------------------------------------------------------------------
AudioConfig.mix = {
	windFullKts = 320, -- wind is at full volume at this indicated airspeed
	rollFullKts = 150, -- runway rolling noise is at full volume at this ground speed
	squealMinKts = 40, -- tyres only squeal on touchdown above this ground speed
	firmLandingFpm = 600, -- touchdown thump reaches full volume at this sink rate
	impactLightDv = 5, -- m/s local velocity change for a light impact sound
	impactHeavyDv = 15, -- m/s for a heavy one
	impactCooldown = 0.25, -- s between impact sounds
	gearWarningFt = 1000, -- gear horn below this radio altitude...
	gearWarningThrottle = 0.3, -- ...when the throttle is below this...
	gearWarningFlap = 4, -- ...or the flaps are at or past this notch (1 = up)
	warningsOutside = 0.6, -- warning volume in the chase/tower views
	towerFalloffStuds = 300, -- tower view: exterior sounds fade beyond this distance
	smoothing = 8, -- loop volume/pitch follow rate (1/s); higher is snappier

	-- Ground proximity warnings (GPWS) --------------------------------------------------
	gpwsMinFt = 50, -- no terrain callouts below this height (flare and touchdown)
	gpwsMaxFt = 2500, -- sink rate checks only below this height
	sinkRateBaseFpm = 1000, -- "sink rate" when descending faster than base + perFt * height
	sinkRatePerFt = 0.6,
	pullUpSinkFactor = 1.4, -- "pull up" at this multiple of the sink rate limit
	pullUpBelowSec = 8, -- "pull up" when the ground below is this many seconds away
	terrainAheadSec = 25, -- "terrain" when the flight path meets ground within this time
	pullUpAheadSec = 12, -- "pull up" when it's this close
	lookAheadMaxStuds = 6000, -- how far ahead the terrain check looks
	tooLowGearFt = 500, -- "too low, gear" below this height with the gear up
	tooLowTerrainKts = 190, -- below tooLowGearFt with the gear up: "too low, terrain" when faster than this
	tooLowFlapsFt = 245, -- "too low, flaps" below this height, gear down but flaps still up
	dontSinkFpm = 200, -- "don't sink" when descending faster than this after takeoff...
	dontSinkUntilFt = 1500, -- ...until the aircraft first climbs above this height
	bankAngleDeg = 35, -- "bank angle" past this bank in the air
	cautionTerrainSec = 40, -- "caution, terrain" when the flight path meets ground within this time
	windshearF = 0.12, -- "windshear" when the smoothed F-factor (energy lost to the wind) passes this
	windshearBelowFt = 1500, -- ...below this radio altitude (takeoff and approach)
	windshearSmoothS = 1.2, -- seconds of filtering, so one gust never warns
	lowFuelFraction = 0.05, -- master caution below this share of fuel capacity

	-- Pilot callouts and ambience --------------------------------------------------------
	altitudeCallouts = { 2500, 1000, 500, 200, 100, 50, 40, 30, 20, 10 }, -- feet, descending with gear or flaps out
	minimumsFt = 200, -- this height is called "minimums" (decision height) instead of a number
	takeoffMinThrottle = 0.5, -- "eighty knots" and "rotate" only on a takeoff roll
	chimeAltFt = 10000, -- cabin chime when crossing this altitude

	-- Background ATC chatter: never constant. After an exchange ends, the next one waits
	-- a random atcMinGap..atcMaxGap seconds. Each exchange is
	-- cut off after atcMaxSeconds.
	atcMinGap = 5,
	atcMaxGap = 35,
	atcMaxSeconds = 15,
	atcPoolMax = 16, -- spoken exchanges kept and reused (each new one costs 2 TTS requests)
	atcLineGap = 0.6, -- s between a call and its reply
	atcQuietAfterWarning = 4, -- no chatter for this long after a warning callout
	ttsWarmInterval = 9, -- s between pre-generating voices (Roblox allows ~7 TTS requests a minute solo)
}

-- Cockpit muffle: an equaliser on the exterior group while in the cockpit view (dB).
AudioConfig.cockpitMuffle = { lowGain = 0, midGain = -6, highGain = -20, volume = 0.8 }

return AudioConfig
