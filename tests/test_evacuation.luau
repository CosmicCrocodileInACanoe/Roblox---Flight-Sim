--!nonstrict
-- Runs the real client EmergencyController (against the Roblox mock) through a crash on
-- land: the exits open, every passenger comes out and every one is driven off by the
-- ambulances, which come back for more. Checks behaviour, not rendering.
local Mock = require("./RobloxMock")

local function load()
	local okR, rmSrc = pcall(require, "./generated/ResponderModels_src")
	local okE, src = pcall(require, "./generated/EmergencyController_src")
	assert(okR and okE, "run tests/run.sh")
	local req = function(p)
		return require(p)
	end
	local RM = Mock.loadModule(rmSrc, "ResponderModels", "../src/shared/", req)
	src = string.gsub(src, "require%(script%.Parent%.ResponderModels%)", "__RM")
	-- the mock CFrame has no Lerp/Rotation; vehicles only need them to turn smoothly
	local Cm = getmetatable(Mock.CFrame.new())
	if not Cm.__evacPatched then
		local idx = Cm.__index
		Cm.__index = function(c, k)
			if k == "Lerp" then
				return function(_a, b, _t)
					return b
				end
			elseif k == "Rotation" then
				return Mock.CFrame.fromMatrix(Mock.Vector3.zero, c.r, c.u, c.b)
			end
			if type(idx) == "function" then
				return idx(c, k)
			end
			return idx[k]
		end
		Cm.__evacPatched = true
	end
	local ws = Mock.Instance.new("Folder")
	ws.Raycast = function()
		return nil
	end
	local chunk = assert(loadstring(src, "=EmergencyController"))
	local shared = setmetatable({}, { __index = function(_, n)
		return { __module = "../src/shared/" .. n }
	end })
	shared.WaitForChild = function(_, n)
		return { __module = "../src/shared/" .. n }
	end
	local services = {
		ReplicatedStorage = { WaitForChild = function()
			return shared
		end },
		Workspace = ws,
		Players = { LocalPlayer = { UserId = 1 }, GetPlayers = function()
			return {}
		end },
	}
	setfenv(chunk, setmetatable({
		game = { GetService = function(_, n)
			return services[n] or {}
		end },
		require = function(m)
			if type(m) == "table" and m.__module then
				return require(m.__module)
			end
			return require(m)
		end,
		__RM = RM,
		Vector3 = Mock.Vector3, CFrame = Mock.CFrame, Color3 = Mock.Color3, Instance = Mock.Instance, Enum = Mock.Enum,
		NumberRange = Mock.NumberRange, NumberSequence = Mock.NumberSequence, NumberSequenceKeypoint = Mock.NumberSequenceKeypoint,
		ColorSequence = Mock.ColorSequence, Vector2 = Mock.Vector2, task = Mock.task,
		RaycastParams = { new = function()
			return {}
		end },
		warn = function() end,
		typeof = function(x)
			if type(x) == "table" and rawget(x, "__vec") then
				return "Vector3"
			end
			return typeof(x)
		end,
	}, { __index = _G }))
	return chunk()
end

return { name = "Evacuation (client controller, mock Roblox)", run = function(T)
	local okL, EC = pcall(load)
	T.test("the emergency controller loads", function()
		T.check(okL, tostring(EC))
	end)
	if not okL then
		return
	end
	local function run(aircraftId, passengers, seconds)
		local msgs = {}
		local remotes = { WaitForChild = function()
			return { OnClientEvent = { Connect = function() end } }
		end }
		local ec = EC.new(remotes, function(m)
			table.insert(msgs, m)
		end)
		ec:start({ id = "1-1", situation = "land_crash", pos = Mock.Vector3.new(0, 20, 0), aircraftId = aircraftId, ownerUserId = 1, passengers = passengers, age = 0 })
		local trips, maxAway = 0, 0
		for _ = 1, seconds * 10 do
			ec:update(0.1)
			local inc = ec.incidents["1-1"]
			for _, v in inc.vehicles do
				if v.role == "ambulance" and v.state == "away" then
					maxAway += 1
				end
			end
		end
		for _, m in msgs do
			if string.find(m, "Ambulance away") then
				trips += 1
			end
		end
		return ec.incidents["1-1"], msgs, trips, maxAway
	end

	T.test("airliner crash: exits open, all 180 out and driven off over several trips; crews stay", function()
		local inc, msgs, trips, away = run("meridian200", 180, 300)
		T.check(inc ~= nil, "the incident is still there after 5 minutes")
		T.check(#inc.evac.exits == 6, "six exits")
		for _, p in inc.evac.people do
			T.check(p.state == "gone", "everyone taken: " .. p.state)
		end
		T.check(inc.evac.taken == 180, "taken " .. inc.evac.taken)
		T.check(trips >= 4 and away > 0, "ambulances come and go: " .. trips)
		T.check(string.find(msgs[1], "Emergency exits open") ~= nil, msgs[1])
		T.check(string.find(msgs[#msgs], "all 180") ~= nil, msgs[#msgs])
		for _, v in inc.vehicles do
			T.check(v.state == "arrived", v.role .. " still at the scene: " .. v.state)
		end
	end)

	T.test("light aircraft: one person out of the cabin door", function()
		local inc, msgs, trips = run("sprite", 1, 90)
		T.check(#inc.evac.exits == 2 and inc.evac.taken == 1 and trips == 1, "one trip")
		T.check(msgs[#msgs] == "Everyone is out and on the way to hospital.", msgs[#msgs])
	end)
end }
