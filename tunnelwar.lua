--!nocheck
--[[
	Tunnel War (keyless rebuild)

	Made for Wave. Paste this file into the executor and run it.
	Right Shift opens the menu by default; you can change the key in Options.
	Settings save in the executor workspace folder.

	Aim points go through the game's own weapon remotes, so the server still
	handles the hit. The menu is Rayfield, loaded from this repo's rayfield.lua.
	Each tab lists anything the server can notice under "Detectable".
]]

local RAYFIELD_URL = "https://raw.githubusercontent.com/haganahzion/tunnelwar/main/rayfield.lua"
local RAYFIELD_URL_FALLBACK = "https://cdn.jsdelivr.net/gh/haganahzion/tunnelwar@main/rayfield.lua"

local function fetchRemote(url)
	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	if ok and type(body) == "string" and #body > 0 then
		return body
	end
	ok, body = pcall(function()
		return game.HttpGet(game, url)
	end)
	if ok and type(body) == "string" and #body > 0 then
		return body
	end
	return nil
end

local function fetchRayfieldSource()
	for _, url in ipairs({ RAYFIELD_URL, RAYFIELD_URL_FALLBACK }) do
		local body = fetchRemote(url)
		if body then
			return body
		end
	end
	return nil
end


local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local VirtualInputManager = game:GetService("VirtualInputManager")
local TweenService = game:GetService("TweenService")

local env = (typeof(getgenv) == "function" and getgenv()) or _G
if env.TunnelWar and env.TunnelWar.unload then pcall(env.TunnelWar.unload) end

local player = Players.LocalPlayer

local connections = {}
local function track(conn)
	connections[#connections + 1] = conn
	return conn
end

local function untrackAll()
	for _, conn in ipairs(connections) do
		pcall(function() conn:Disconnect() end)
	end
	table.clear(connections)
end

-- Settings

local SETTINGS_FILE = "TunnelWar/settings.json"

local DEFAULTS = {
	-- Silent aim
	silentAim = false,
	silentPart = "Random",
	silentFov = 70,
	smartTarget = true,
	hitChance = 100,
	wallCheck = true,
	skipShield = true,
	highlight = true,
	aimMode = "Hold",
	-- Aimbot
	aimbot = false,
	aimPart = "Head",
	aimbotFov = 80,
	aimbotWallCheck = true,
	smooth = 0.35,
	-- Triggerbot
	triggerbot = false,
	triggerRadius = 12,
	triggerUsesSilent = true,
	-- ESP
	esp = false,
	espTeamCheck = true,
	espBox = true,
	espHealth = true,
	espName = true,
	espDistance = true,
	espTracer = true,
	espMaxDistance = 500,
	-- Guns
	noSpread = false,
	fullAuto = false,
	autoReload = false,
	cleanScope = false,
	scopeZoom = false,
	zoomFov = 35,
	-- Knife
	knifeReach = false,
	knifeAura = false,
	knifeAim = false,
	-- Grenade
	grenadeAim = false,
	-- Tunnels
	autoDig = false,
	quickDig = false,
	instaBuild = false,
	bore = false,
	boreDirection = "Down",
	-- Player
	fly = false,
	flySpeed = 60,
	invisible = false,
	speedGlitch = false,
	walkSpeed = 50,
	fullbright = false,
}

local ENUM_KEYS = {
	aimKey = Enum.KeyCode.LeftAlt,
	bind = Enum.KeyCode.RightShift,
}

local Settings = {}
for key, value in pairs(DEFAULTS) do
	Settings[key] = value
end
for key, value in pairs(ENUM_KEYS) do
	Settings[key] = value
end

local AIM_PARTS = {
	"Head",
	"HumanoidRootPart",
	"Torso",
	"UpperTorso",
	"LowerTorso",
	"LeftArm",
	"RightArm",
	"LeftLeg",
	"RightLeg",
	"Random",
}

local BORE_DIRECTIONS = { "Down", "Forward", "Up", "Left", "Right" }

local HIGHLIGHT_COLORS = {
	{ name = "Coral", color = Color3.fromHex("#FF6B57") },
	{ name = "Sky", color = Color3.fromHex("#3F8CFF") },
	{ name = "Mint", color = Color3.fromHex("#2F8F5B") },
	{ name = "Gold", color = Color3.fromHex("#F2B441") },
	{ name = "Ink", color = Color3.fromHex("#15213B") },
}

local highlightColor = HIGHLIGHT_COLORS[1].color
local espColor = HIGHLIGHT_COLORS[1].color

local saveQueued = false
local function saveSettings()
	if typeof(writefile) ~= "function" or saveQueued then
		return
	end
	saveQueued = true
	task.delay(0.4, function()
		saveQueued = false
		local out = {}
		for key, value in pairs(Settings) do
			if typeof(value) == "EnumItem" then
				out[key] = value.Name
			elseif typeof(value) == "boolean" or typeof(value) == "number" or typeof(value) == "string" then
				out[key] = value
			end
		end
		pcall(function()
			if typeof(isfolder) == "function" and typeof(makefolder) == "function" and not isfolder("TunnelWar") then
				makefolder("TunnelWar")
			end
			writefile(SETTINGS_FILE, HttpService:JSONEncode(out))
		end)
	end)
end

local function loadSettings()
	if typeof(isfile) ~= "function" or typeof(readfile) ~= "function" then
		return
	end
	pcall(function()
		if not isfile(SETTINGS_FILE) then
			return
		end
		local decoded = HttpService:JSONDecode(readfile(SETTINGS_FILE))
		if typeof(decoded) ~= "table" then
			return
		end
		for key, value in pairs(decoded) do
			if DEFAULTS[key] ~= nil and typeof(value) == typeof(DEFAULTS[key]) then
				Settings[key] = value
			elseif ENUM_KEYS[key] ~= nil and typeof(value) == "string" then
				local ok, enumValue = pcall(function()
					return Enum.KeyCode[value]
				end)
				if ok and enumValue then
					Settings[key] = enumValue
				end
			end
		end
	end)
end

-- Helpers

local function clamp(value, low, high)
	return math.max(low, math.min(high, value))
end

local function now()
	return os.clock()
end

local SILENT_DEBUG_FILE = "TunnelWar/silent_debug.txt"
local SILENT_DEBUG_MAX_LINES = 200
local SILENT_DEBUG_FLUSH = 0.25
local silentDebug = { lines = {}, history = {}, lastFlush = 0, lastPickNote = 0 }

local function silentNote(text)
	if not Settings.silentAim and not Settings.noSpread then
		return
	end
	if #silentDebug.lines >= SILENT_DEBUG_MAX_LINES then
		table.remove(silentDebug.lines, 1)
	end
	silentDebug.lines[#silentDebug.lines + 1] = string.format("[%6.2f] %s", now(), text)
end

local function silentFlush()
	if #silentDebug.lines == 0 or now() - silentDebug.lastFlush < SILENT_DEBUG_FLUSH then
		return
	end
	silentDebug.lastFlush = now()
	if typeof(writefile) ~= "function" then
		silentDebug.lines = {}
		return
	end
	for _, line in ipairs(silentDebug.lines) do
		silentDebug.history[#silentDebug.history + 1] = line
	end
	while #silentDebug.history > SILENT_DEBUG_MAX_LINES do
		table.remove(silentDebug.history, 1)
	end
	silentDebug.lines = {}
	local text = table.concat(silentDebug.history, "\n")
	pcall(writefile, SILENT_DEBUG_FILE, text)
end

local function partFromCharacter(character, partName)
	if not character then
		return nil
	end
	if partName == "Random" then
		local names = {
			"Head",
			"UpperTorso",
			"LowerTorso",
			"HumanoidRootPart",
			"LeftUpperArm",
			"RightUpperArm",
			"LeftLowerArm",
			"RightLowerArm",
			"LeftUpperLeg",
			"RightUpperLeg",
			"Torso",
			"Left Arm",
			"Right Arm",
			"Left Leg",
			"Right Leg",
		}
		local found = {}
		for _, name in ipairs(names) do
			local part = character:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				found[#found + 1] = part
			end
		end
		if #found > 0 then
			return found[math.random(1, #found)]
		end
		return character:FindFirstChild("HumanoidRootPart")
	end
	local aliases = {
		Head = { "Head" },
		HumanoidRootPart = { "HumanoidRootPart" },
		Torso = { "UpperTorso", "Torso" },
		UpperTorso = { "UpperTorso", "Torso" },
		LowerTorso = { "LowerTorso", "Torso" },
		LeftArm = { "LeftUpperArm", "Left Arm" },
		RightArm = { "RightUpperArm", "Right Arm" },
		LeftLeg = { "LeftUpperLeg", "Left Leg" },
		RightLeg = { "RightUpperLeg", "Right Leg" },
	}
	for _, name in ipairs(aliases[partName] or { partName }) do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	return character:FindFirstChild("HumanoidRootPart") or character:FindFirstChildWhichIsA("BasePart")
end

local BUILD_TOOL_WORDS = { "hammer", "build", "construct", "plank", "trowel" }
local GUN_TOOL_ATTRIBUTES = { "TunnelWeapon", "ShotInterval", "SpreadSeed", "SpreadAngle", "Ammo", "Capacity" }

local function toolKind(tool)
	if not tool then
		return "none"
	end
	local name = string.lower(tool.Name)
	if string.find(name, "grenade") or string.find(name, "frag") or string.find(name, "bomb") or string.find(name, "nade") then
		return "grenade"
	end
	if string.find(name, "knife") or string.find(name, "sword") or string.find(name, "blade") or string.find(name, "dagger") or string.find(name, "melee") then
		return "knife"
	end
	if string.find(name, "dig") or string.find(name, "shovel") or string.find(name, "pick") or string.find(name, "drill") or string.find(name, "bore") then
		return "dig"
	end
	for _, word in ipairs(BUILD_TOOL_WORDS) do
		if string.find(name, word) then
			return "build"
		end
	end
	for _, attribute in ipairs(GUN_TOOL_ATTRIBUTES) do
		if tool:GetAttribute(attribute) ~= nil then
			return "gun"
		end
	end
	return "other"
end

local function equippedTool()
	local character = player.Character
	if not character then
		return nil
	end
	return character:FindFirstChildOfClass("Tool")
end

local function dismissCharacterShield(character, humanoid)
	if not Settings.skipShield then
		return false
	end
	if character:FindFirstChildOfClass("ForceField") then
		return true
	end
	if humanoid:GetAttribute("SpawnShield") == true or humanoid:GetAttribute("Shield") == true or humanoid:GetAttribute("Invulnerable") == true then
		return true
	end
	return false
end

-- Targets

local Targets = {
	list = {},
	nextScan = 0,
}

local function cleanTeamName(value)
	if typeof(value) == "string" and value ~= "" then
		return value
	end
	return nil
end

local function teamFromFolder(character)
	local node = character
	while node and node ~= Workspace do
		local parent = node.Parent
		if parent and parent.Name == "TeamCharacters" and node.Name ~= "Humans" then
			local name = cleanTeamName(node.Name)
			if name then
				return name
			end
		end
		node = parent
	end
	return nil
end

local function characterTeam(character, owner)
	if not character then
		return nil
	end
	local plr = owner or Players:GetPlayerFromCharacter(character)
	if plr and plr.Team then
		local value = cleanTeamName(plr.Team.Name)
		if value then
			return value
		end
	end
	local value = cleanTeamName(character:GetAttribute("TestTeam"))
	if value then
		return value
	end
	value = teamFromFolder(character)
	if value then
		return value
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		value = cleanTeamName(humanoid:GetAttribute("TestTeam")) or cleanTeamName(humanoid:GetAttribute("Team"))
		if value then
			return value
		end
	end
	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("BasePart") then
			value = cleanTeamName(child:GetAttribute("TestTeam")) or cleanTeamName(child:GetAttribute("Team"))
			if value then
				return value
			end
		end
	end
	return nil
end

local function localTeamName()
	local fromCharacter = characterTeam(player.Character, player)
	if fromCharacter then
		return fromCharacter
	end
	if player.Team then
		local value = cleanTeamName(player.Team.Name)
		if value then
			return value
		end
	end
	return nil
end

local function isEnemyTeam(theirTeam)
	local mine = localTeamName()
	if mine == nil or theirTeam == nil then
		return true
	end
	return string.lower(mine) ~= string.lower(theirTeam)
end

local function describeCharacter(character)
	if not character or not character.Parent then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart") or character:FindFirstChildWhichIsA("BasePart")
	if not root then
		return nil
	end
	local owner = Players:GetPlayerFromCharacter(character)
	local team = characterTeam(character, owner)
	return {
		character = character,
		humanoid = humanoid,
		root = root,
		owner = owner,
		name = owner and owner.Name or character.Name,
		label = owner and owner.DisplayName or character.Name,
		team = team,
		enemy = isEnemyTeam(team),
	}
end

local function refreshTargets()
	local seen = {}
	local list = {}

	local own = player.Character
	if own then
		seen[own] = true
	end

	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= player and other.Character and not seen[other.Character] then
			seen[other.Character] = true
			local info = describeCharacter(other.Character)
			if info then
				info.isPlayer = true
				list[#list + 1] = info
			end
		end
	end

	local function consider(instance)
		local character = instance
		while character and character ~= Workspace do
			if character:IsA("Model") and not seen[character] then
				seen[character] = true
				local info = describeCharacter(character)
				if info then
					info.isPlayer = false
					list[#list + 1] = info
				end
				return
			end
			character = character.Parent
		end
	end

	local function scan(container, depth)
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Model") then
				consider(child)
			elseif child:IsA("Folder") and depth < 4 then
				scan(child, depth + 1)
			end
		end
	end
	scan(Workspace, 0)

	Targets.list = list
end

local function isVisible(target, part, fromPosition)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local filter = {}
	if player.Character then
		filter[#filter + 1] = player.Character
	end
	if Workspace.CurrentCamera then
		filter[#filter + 1] = Workspace.CurrentCamera
	end
	for _, other in ipairs(Targets.list) do
		if other.character ~= target.character and other.enemy == false then
			filter[#filter + 1] = other.character
		end
	end
	params.FilterDescendantsInstances = filter
	pcall(function()
		params.CollisionGroup = "TunnelWeaponRay"
	end)
	local direction = part.Position - fromPosition
	for _ = 1, 8 do
		local result = Workspace:Raycast(fromPosition, direction, params)
		if not result then
			return true
		end
		if result.Instance:IsDescendantOf(target.character) then
			return true
		end
		if result.Instance.Transparency >= 0.9 or not result.Instance.CanCollide then
			filter[#filter + 1] = result.Instance
			params.FilterDescendantsInstances = filter
		else
			return false
		end
	end
	return true
end

-- Smart targeting

local Smart = {
	attackers = setmetatable({}, { __mode = "k" }),
	remote = nil,
	nextBind = 0,
	healthHum = nil,
	healthValue = nil,
}

local SMART_THREAT_TIME = 2.5
local SMART_SHOT_THREAT_RANGE = 600
local SMART_SHOT_NEAR = 9
local SMART_SHOT_NEAR_MISS = 6
local SMART_FACING_RANGE = 70
local SMART_FACING_DOT = 0.82
local SMART_DAMAGE_RANGE = 120
local SMART_CYCLE_BAND = 0.35
local SMART_CYCLE_MIN_BAND = 12

local function smartRootPosition(root)
	if not root then
		return nil
	end
	if root.Position then
		return root.Position
	end
	local cframe = root.CFrame
	return cframe and cframe.Position or nil
end

local function smartBodyPosition()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local position = smartRootPosition(root)
	if position then
		return position + Vector3.new(0, 1, 0)
	end
	local cam = Workspace.CurrentCamera
	return cam and cam.CFrame.Position or nil
end

local function smartMark(character)
	if character and character ~= player.Character then
		Smart.attackers[character] = now() + SMART_THREAT_TIME
	end
end

local function smartIsThreat(character)
	local expires = character and Smart.attackers[character]
	return expires ~= nil and expires > now()
end

local function smartShooter(tool)
	local node = tool
	for _ = 1, 8 do
		node = node and node.Parent
		if not node then
			return nil
		end
		if node:FindFirstChildOfClass("Humanoid") then
			return node
		end
	end
	return nil
end

local function smartSegmentDistance(a, b, p)
	local abx, aby, abz = b.X - a.X, b.Y - a.Y, b.Z - a.Z
	local apx, apy, apz = p.X - a.X, p.Y - a.Y, p.Z - a.Z
	local length = abx * abx + aby * aby + abz * abz
	local t = 0
	if length > 0.0001 then
		t = math.clamp((apx * abx + apy * aby + apz * abz) / length, 0, 1)
	end
	local dx = apx - abx * t
	local dy = apy - aby * t
	local dz = apz - abz * t
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function smartShotAtUs(info, tool, traces, us)
	local handle = tool:FindFirstChild("Handle")
	local muzzle = handle and handle:FindFirstChild("Muzzle") or handle or info.root
	local from = muzzle.Position
	local distance = (from - us).Magnitude
	if distance > SMART_SHOT_THREAT_RANGE then
		return false
	end
	if type(traces) == "table" then
		for _, point in ipairs(traces) do
			if typeof(point) == "Vector3" then
				if (point - us).Magnitude <= SMART_SHOT_NEAR or smartSegmentDistance(from, point, us) <= SMART_SHOT_NEAR_MISS then
					return true
				end
			end
		end
		return false
	end
	if distance > SMART_FACING_RANGE then
		return false
	end
	local dx, dy, dz = us.X - from.X, us.Y - from.Y, us.Z - from.Z
	local length = math.sqrt(dx * dx + dy * dy + dz * dz)
	if length <= 0.001 then
		return false
	end
	local look = info.root.CFrame.LookVector
	return (look.X * dx + look.Y * dy + look.Z * dz) / length >= SMART_FACING_DOT
end

local function onWeaponShot(tool, method, traces)
	if method ~= "ShotEffects" or not tool then
		return
	end
	local shooter = smartShooter(tool)
	if not shooter or shooter == player.Character then
		return
	end
	local info = describeCharacter(shooter)
	if not info or not info.enemy then
		return
	end
	local us = smartBodyPosition()
	if us and smartShotAtUs(info, tool, traces, us) then
		smartMark(info.character)
	end
end

local function smartNearestEnemy(us)
	if not us then
		return nil
	end
	local best, bestScore
	for _, info in ipairs(Targets.list) do
		if info.enemy and info.character.Parent and info.humanoid.Parent and info.humanoid.Health > 0 and info.root then
			local rootPosition = smartRootPosition(info.root)
			local distance = rootPosition and (rootPosition - us).Magnitude or math.huge
			if distance <= SMART_DAMAGE_RANGE then
				local part = partFromCharacter(info.character, "Head") or info.root
				local ok, visible = pcall(isVisible, info, part, us)
				local score = distance + (ok and visible and 0 or 60)
				if not best or score < bestScore then
					best, bestScore = info, score
				end
			end
		end
	end
	return best
end

local function smartTick()
	local stamp = now()
	for character, expires in pairs(Smart.attackers) do
		if expires <= stamp then
			Smart.attackers[character] = nil
		end
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		Smart.healthHum = nil
		Smart.healthValue = nil
		return
	end
	local health = tonumber(humanoid.Health) or 0
	if Smart.healthHum ~= humanoid then
		Smart.healthHum = humanoid
		Smart.healthValue = health
		return
	end
	local previous = Smart.healthValue
	Smart.healthValue = health
	if previous and health < previous - 0.05 then
		local attacker = smartNearestEnemy(smartBodyPosition())
		if attacker then
			smartMark(attacker.character)
		end
	end
end

-- Aim

local Aim = {
	target = nil,
	part = nil,
	screen = nil,
	held = false,
	latched = false,
	nextPick = 0,
}

local function viewportSize()
	local cam = Workspace.CurrentCamera
	return cam.ViewportSize
end

local function fovRadius(degrees)
	local cam = Workspace.CurrentCamera
	local viewport = cam.ViewportSize
	local half = viewport.Y * 0.5
	local camFov = math.rad(clamp(cam.FieldOfView, 1, 179))
	local wanted = math.rad(clamp(degrees, 1, 179))
	return half * math.tan(wanted * 0.5) / math.tan(camFov * 0.5)
end

local function project(position)
	local cam = Workspace.CurrentCamera
	local screen, onScreen = cam:WorldToViewportPoint(position)
	if screen.Z <= 0 or not onScreen then
		return nil, screen
	end
	return screen, screen
end

local function targetCandidates(mode)
	local cam = Workspace.CurrentCamera
	local camPos = cam.CFrame.Position
	local center = cam.ViewportSize * 0.5
	local degrees
	if mode == "silent" then
		degrees = Settings.silentFov
	else
		degrees = Settings.aimbotFov
	end
	local radius = fovRadius(degrees)
	local partName = mode == "silent" and Settings.silentPart or Settings.aimPart
	local wall = mode == "silent" and Settings.wallCheck or Settings.aimbotWallCheck

	local ownPos = smartBodyPosition()
	local smart = mode == "silent" and Settings.smartTarget
	local candidates = {}
	local enemies, inRange, blocked = 0, 0, 0
	for _, info in ipairs(Targets.list) do
		if not info.enemy then
			continue
		end
		enemies = enemies + 1
		if not info.character.Parent or not info.humanoid.Parent or info.humanoid.Health <= 0 then
			continue
		end
		if not dismissCharacterShield(info.character, info.humanoid) then
			local part = partFromCharacter(info.character, partName)
			if part then
				local screen = project(part.Position)
				if screen then
					local offset = (Vector2.new(screen.X, screen.Y) - center).Magnitude
					if offset <= radius then
						inRange = inRange + 1
						local ok, visible = true, true
						if wall then
							ok, visible = pcall(isVisible, info, part, camPos)
						end
						if ok and visible then
							local playerDistance = (camPos - part.Position).Magnitude
							local rootPosition = smartRootPosition(info.root)
							if ownPos and rootPosition then
								playerDistance = (ownPos - rootPosition).Magnitude
							end
							candidates[#candidates + 1] = {
								info = info,
								part = part,
								screen = screen,
								offset = offset,
								distance = (camPos - part.Position).Magnitude,
								playerDistance = playerDistance,
								threat = mode == "silent" and smartIsThreat(info.character),
							}
						else
							blocked = blocked + 1
						end
					end
				end
			end
		end
	end
	if mode == "silent" and #candidates == 0 and now() - silentDebug.lastPickNote >= 0.5 then
		silentDebug.lastPickNote = now()
		local sample = {}
		for index = 1, math.min(#Targets.list, 4) do
			local info = Targets.list[index]
			sample[#sample + 1] = string.format("%s:%s", tostring(info.team), tostring(info.enemy))
		end
		silentNote(string.format(
			"pick none: list=%d enemies=%d inRange=%d blocked=%d fov=%.0f wall=%s mine=%s teams=%s",
			#Targets.list, enemies, inRange, blocked, degrees, tostring(wall), tostring(localTeamName()),
			table.concat(sample, ",")
		))
	end
	table.sort(candidates, function(a, b)
		if smart then
			if a.threat ~= b.threat then
				return a.threat
			end
			if math.abs(a.playerDistance - b.playerDistance) > 0.05 then
				return a.playerDistance < b.playerDistance
			end
		end
		if math.abs(a.offset - b.offset) > 0.001 then
			return a.offset < b.offset
		end
		return a.distance < b.distance
	end)
	return candidates
end

local function pickTarget(mode, useSilent)
	local first = targetCandidates(mode)[1]
	if first then
		return first.info, first.part, first.screen
	end
	return nil
end

local silentShotSeq = 0
local silentLastShot = setmetatable({}, { __mode = "k" })

local function silentTargetForShot(candidates)
	local first = candidates[1]
	if not first then
		return nil
	end
	local limit = math.huge
	if Settings.smartTarget then
		limit = first.playerDistance + math.max(SMART_CYCLE_MIN_BAND, first.playerDistance * SMART_CYCLE_BAND)
	end
	local chosen, chosenLast, chosenOffset, chosenDistance
	for _, candidate in ipairs(candidates) do
		local allowed = true
		if Settings.smartTarget then
			allowed = candidate.threat == first.threat and candidate.playerDistance <= limit
		end
		if allowed then
			local last = silentLastShot[candidate.info.character] or 0
			if not chosen
				or last < chosenLast
				or (last == chosenLast and (candidate.offset < chosenOffset
					or (candidate.offset == chosenOffset and candidate.distance < chosenDistance))) then
				chosen = candidate
				chosenLast = last
				chosenOffset = candidate.offset
				chosenDistance = candidate.distance
			end
		end
	end
	return chosen or first
end

local function recordSilentShot(candidate)
	silentShotSeq += 1
	silentLastShot[candidate.info.character] = silentShotSeq
end

local KNIFE_RANGE = 10
local KNIFE_AURA_RANGE = 10

local function ownRootPart()
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end

local function withinAuraRange(info)
	if not info or not info.character or not info.character.Parent or not info.root then
		return false
	end
	local ownRoot = ownRootPart()
	if not ownRoot then
		return false
	end
	return (ownRoot.Position - info.root.Position).Magnitude <= KNIFE_AURA_RANGE
end

local function pickNearby(radius, partName)
	local ownRoot = ownRootPart()
	if not ownRoot then
		return nil, nil, nil
	end
	local best, bestDistance, bestPart, bestScreen
	for _, info in ipairs(Targets.list) do
		if info.enemy and not dismissCharacterShield(info.character, info.humanoid) then
			local root = info.root
			if root then
				local distance = (root.Position - ownRoot.Position).Magnitude
				if distance <= radius and (not bestDistance or distance < bestDistance) then
					local part = partFromCharacter(info.character, partName) or root
					local screen = project(part.Position)
					if screen then
						best, bestDistance, bestPart, bestScreen = info, distance, part, screen
					end
				end
			end
		end
	end
	return best, bestPart, bestScreen
end

local function targetAlive(info, part)
	if not info or not info.character or not info.character.Parent then
		return false
	end
	if info.enemy == false then
		return false
	end
	if not info.humanoid.Parent or info.humanoid.Health <= 0 then
		return false
	end
	if dismissCharacterShield(info.character, info.humanoid) then
		return false
	end
	if not part or not part.Parent then
		return false
	end
	return true
end

local function setHighlight(info)
	if Aim.highlight then
		pcall(function() Aim.highlight:Destroy() end)
		Aim.highlight = nil
	end
	if info and Settings.highlight then
		local highlight = Instance.new("Highlight")
		highlight.Name = "TWLock"
		highlight.FillColor = highlightColor
		highlight.FillTransparency = 0.55
		highlight.OutlineColor = highlightColor
		highlight.OutlineSize = 2
		highlight.Adornee = info.character
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		highlight.Parent = info.character
		Aim.highlight = highlight
	end
end

local function lockTarget(info, part, screen)
	if Aim.target ~= info or Aim.part ~= part then
		Aim.target = info
		Aim.part = part
		setHighlight(info)
	end
	Aim.screen = screen
end

function Aim.clear()
	Aim.target = nil
	Aim.part = nil
	Aim.screen = nil
	setHighlight(nil)
end

function Aim.active()
	if Settings.aimMode == "Toggle" then
		return Aim.latched or Aim.held
	end
	return Aim.held
end

function Aim.update()
	smartTick()
	if now() >= Targets.nextScan then
		Targets.nextScan = now() + 0.25
		refreshTargets()
	end

	local keyed = Aim.active()
	local wantsSilent = Settings.silentAim
	local wantsAimbot = Settings.aimbot and keyed
	local wantsTrigger = Settings.triggerbot
	local wantsThrow = keyed and (Settings.knifeAim or Settings.knifeReach or Settings.grenadeAim)
	local wantsAura = Settings.knifeAura

	if not (wantsSilent or wantsAimbot or wantsTrigger or wantsThrow or wantsAura) then
		if Aim.target then
			Aim.clear()
		end
		return
	end

	if now() < Aim.nextPick then
		return
	end
	Aim.nextPick = now() + 0.06

	local onlyAura = wantsAura and not (wantsSilent or wantsAimbot or wantsTrigger or wantsThrow)

	if Aim.target and not wantsSilent then
		local screen = nil
		if targetAlive(Aim.target, Aim.part) then
			screen = project(Aim.part.Position)
		end
		if screen and (not onlyAura or withinAuraRange(Aim.target)) then
			lockTarget(Aim.target, Aim.part, screen)
			return
		end
	end

	local info, part, screen
	if wantsSilent or wantsThrow then
		info, part, screen = pickTarget("silent", Settings.silentAim)
	elseif wantsAimbot or wantsTrigger then
		info, part, screen = pickTarget("aimbot", false)
	elseif wantsAura then
		info, part, screen = pickNearby(KNIFE_AURA_RANGE, "HumanoidRootPart")
	end
	if info then
		lockTarget(info, part, screen)
	else
		Aim.clear()
	end
end

-- Weapon remotes

local remoteCache = setmetatable({}, { __mode = "k" })
local remoteNames = setmetatable({}, { __mode = "k" })
local spreadUse = setmetatable({}, { __mode = "k" })
local slashClaims = setmetatable({}, { __mode = "k" })

local lastWeaponAction = nil

local GRENADE_SPEED = 83
local GRENADE_LIFT = 28
local GRENADE_GRAVITY_FACTOR = 0.5
local KNIFE_CLAIM_DELAY = 0.15
local KNIFE_AURA_INTERVAL = 0.62
local KNIFE_AURA_HOLD = 0.04
local FULL_AUTO_MARGIN = 0.03
local FULL_AUTO_MIN_INTERVAL = 0.05
local AUTO_RELOAD_DELAY = 0.4
local AUTO_DIG_REFRESH = 2

local function isRemote(instance)
	local cached = remoteCache[instance]
	if cached ~= nil then
		return cached
	end
	local ok, class = pcall(function()
		return instance.ClassName
	end)
	local value = ok and (class == "RemoteEvent" or class == "UnreliableRemoteEvent" or class == "RemoteFunction")
	remoteCache[instance] = value or false
	return value or false
end

local function remoteName(remote)
	local cached = remoteNames[remote]
	if cached ~= nil then
		return cached
	end
	local ok, name = pcall(function()
		return remote.Name
	end)
	local value = ok and typeof(name) == "string" and name or ""
	remoteNames[remote] = value
	return value
end

local function directionFrame(direction)
	local ok, cf = pcall(function()
		return CFrame.lookAlong(Vector3.new(0, 0, 0), direction)
	end)
	if ok and cf then
		return cf
	end
	return CFrame.lookAt(Vector3.new(0, 0, 0), direction)
end

local function spreadDirection(seed, index, angle, baseDirection)
	local rng = Random.new(seed + index)
	local theta = rng:NextNumber(0, math.pi * 2)
	local magnitude = math.sqrt(rng:NextNumber()) * math.tan(math.rad(angle))
	local cf = directionFrame(baseDirection)
	local offset = cf.RightVector * math.cos(theta) + cf.UpVector * math.sin(theta)
	return (baseDirection + offset * magnitude).Unit
end

local function unspreadDirection(seed, index, angle, wanted)
	local adjusted = wanted
	for _ = 1, 5 do
		local produced = spreadDirection(seed, index, angle, adjusted)
		adjusted = (adjusted + (wanted - produced)).Unit
	end
	return adjusted
end

local function nextSpreadIndex(tool)
	local attribute = tonumber(tool:GetAttribute("SpreadShotIndex")) or 0
	local record = spreadUse[tool]
	if not record then
		spreadUse[tool] = { next = attribute + 1, lastSeen = attribute }
		return attribute, attribute
	end
	local index = math.max(attribute, record.next)
	if attribute < record.lastSeen then
		index = attribute
	end
	record.lastSeen = attribute
	record.next = index + 1
	return index, attribute
end

local function patchGunFire(tool, args)
	local originalTarget = args[3]
	local origin = args[4]
	local desired = originalTarget
	local overridden = false
	local keyed = Aim.active()
	local wantSilent = Settings.silentAim
	local wantAimbot = Settings.aimbot and keyed
	local silentCount = 0
	if wantSilent then
		local candidates = targetCandidates("silent")
		silentCount = #candidates
		local chosen = silentTargetForShot(candidates)
		if not chosen and Aim.target and Aim.part and targetAlive(Aim.target, Aim.part) then
			chosen = { info = Aim.target, part = Aim.part, screen = Aim.screen, offset = 0, distance = 0 }
		end
		if chosen then
			recordSilentShot(chosen)
			lockTarget(chosen.info, chosen.part, chosen.screen)
		end
	end
	if (wantSilent or wantAimbot) and Aim.target and Aim.part and targetAlive(Aim.target, Aim.part) then
		local allowed = true
		if wantSilent then
			allowed = math.random(1, 100) <= Settings.hitChance
		end
		if allowed then
			desired = Aim.part.Position
			overridden = true
		end
	end
	if Settings.silentAim then
		local target = Aim.target
		silentNote(string.format(
			"fire silent=%s keyed=%s latched=%s held=%s target=%s team=%s part=%s candidates=%d seq=%d override=%s dist=%.1f hitChance=%s noSpread=%s fullAuto=%s",
			tostring(wantSilent), tostring(keyed), tostring(Aim.latched), tostring(Aim.held),
			target and target.name or "nil", target and tostring(target.team) or "nil",
			Aim.part and Aim.part.Name or "nil", silentCount, silentShotSeq, tostring(overridden),
			target and Aim.part and (Aim.part.Position - origin).Magnitude or 0, tostring(Settings.hitChance),
			tostring(Settings.noSpread), tostring(Settings.fullAuto)
		))
	end

	local delta = desired - origin
	if not overridden and delta.Magnitude > 0.01 and Settings.noSpread then
		local wanted = delta.Unit
		local pellet = tool:GetAttribute("PelletCount")
		local angle = tonumber(tool:GetAttribute("SpreadAngle")) or 0
		if angle > 0 and not pellet then
			local seed = tonumber(tool:GetAttribute("SpreadSeed")) or 0
			local index, attribute = nextSpreadIndex(tool)
			local adjusted = unspreadDirection(seed, index, angle, wanted)
			if (adjusted - wanted).Magnitude > 0.0001 then
				desired = origin + adjusted * delta.Magnitude
			end
			silentNote(string.format(
				"spread tool=%s attr=%s index=%s seed=%s angle=%s moved=%s",
				tostring(tool.Name), tostring(attribute), tostring(index), tostring(seed), tostring(angle),
				tostring((adjusted - wanted).Magnitude > 0.0001)
			))
		end
	end

	if overridden or (desired - originalTarget).Magnitude > 0.001 then
		args[3] = desired
		return true
	end
	return false
end

local function grenadeDirection(aimPos, origin)
	local flat = Vector3.new(aimPos.X - origin.X, 0, aimPos.Z - origin.Z)
	local distance = flat.Magnitude
	if distance < 0.5 then
		local look = Workspace.CurrentCamera.CFrame.LookVector
		return Vector3.new(look.X, look.Y, look.Z)
	end
	local gravity = (tonumber(Workspace.Gravity) or 196.2) * GRENADE_GRAVITY_FACTOR
	local targetHeight = aimPos.Y - origin.Y
	local function miss(sine)
		local horizontalSpeed = GRENADE_SPEED * math.sqrt(math.max(0, 1 - sine * sine))
		if horizontalSpeed <= 0.01 then
			return nil
		end
		local time = distance / horizontalSpeed
		local verticalSpeed = GRENADE_SPEED * sine + GRENADE_LIFT
		return verticalSpeed * time - 0.5 * gravity * time * time - targetHeight
	end

	local root = nil
	local previousSine, previousMiss = nil, nil
	for step = 0, 90 do
		local sine = -0.9 + 1.8 * step / 90
		local value = miss(sine)
		if value then
			if previousMiss and previousMiss * value <= 0 then
				local low, high, lowMiss = previousSine, sine, previousMiss
				for _ = 1, 30 do
					local middle = (low + high) * 0.5
					local middleMiss = miss(middle) or 0
					if lowMiss * middleMiss <= 0 then
						high = middle
					else
						low = middle
						lowMiss = middleMiss
					end
				end
				root = (low + high) * 0.5
				break
			end
			previousSine, previousMiss = sine, value
		end
	end

	if not root then
		local lift = math.min(distance * 0.22, 26)
		local delta = aimPos + Vector3.new(0, lift, 0) - origin
		if delta.Magnitude > 0.01 then
			return delta.Unit
		end
		return nil
	end
	local horizontal = flat.Unit * math.sqrt(math.max(0, 1 - root * root))
	return (horizontal + Vector3.new(0, root, 0)).Unit
end

local function handleKnifeSlash(remote, args, count, stamp)
	local tool = args[1]
	local id = args[2]
	if typeof(tool) ~= "Instance" or not tool:IsA("Tool") or typeof(id) ~= "number" then
		return
	end
	if count <= 2 then
		local record = { id = id, stamp = stamp, claimed = false }
		slashClaims[tool] = record
		local reach = Settings.knifeReach and Aim.active()
		local aura = Settings.knifeAura
		if (reach or aura) and Aim.target and Aim.part and targetAlive(Aim.target, Aim.part) then
			local victim = Aim.target
			task.delay(KNIFE_CLAIM_DELAY, function()
				if slashClaims[tool] ~= record or record.claimed then
					return
				end
				if not victim.root or not victim.character or not victim.humanoid then
					return
				end
				if not victim.character.Parent or not victim.humanoid.Parent or victim.humanoid.Health <= 0 then
					return
				end
				local ownRoot = ownRootPart()
				if not ownRoot then
					return
				end
				if (ownRoot.Position - victim.root.Position).Magnitude > KNIFE_RANGE then
					return
				end
				record.claimed = true
				pcall(function()
					remote:FireServer(tool, id, victim.character, false)
				end)
			end)
		end
	else
		local record = slashClaims[tool]
		if record and record.id == id then
			record.claimed = true
		end
	end
end

local function handleCall(remote, method, ...)
	local count = select("#", ...)
	if count == 0 or not isRemote(remote) then
		return nil, false
	end
	local args = table.pack(...)
	local name = remoteName(remote)

	if name == "WeaponAction" then
		lastWeaponAction = remote
		if args[2] == "Fire" then
			local tool = args[1]
			if typeof(tool) == "Instance" and tool:IsA("Tool") and typeof(args[3]) == "Vector3" and typeof(args[4]) == "Vector3" then
				if patchGunFire(tool, args) then
					return args, true
				end
			end
		end
		return nil, false
	end

	if name == "ThrowGrenade" then
		local tool = args[1]
		if typeof(tool) == "Instance" and tool:IsA("Tool") and typeof(args[2]) == "Vector3" then
			if Settings.grenadeAim and Aim.active() and Aim.target and Aim.part and targetAlive(Aim.target, Aim.part) then
				local character = player.Character
				local head = character and character:FindFirstChild("Head")
				local handle = tool:FindFirstChild("Handle")
				local origin = handle and handle.Position or (head and head.Position) or Workspace.CurrentCamera.CFrame.Position
				local direction = grenadeDirection(Aim.part.Position, origin)
				if direction then
					args[2] = direction
					return args, true
				end
			end
		end
		return nil, false
	end

	if name == "KnifeThrow" then
		if args[2] == "release" and count >= 4 and typeof(args[4]) == "Vector3" and typeof(args[1]) == "Instance" then
			if Settings.knifeAim and Aim.active() and Aim.target and Aim.part and targetAlive(Aim.target, Aim.part) then
				args[4] = Aim.part.Position
				return args, true
			end
		end
		return nil, false
	end

	if name == "KnifeSlash" then
		handleKnifeSlash(remote, args, count, now())
		return nil, false
	end

	return nil, false
end

local oldNamecall = nil
local hooked = false
local shotPatternModule = nil
local shotPatternOriginal = nil

local function patchShotPattern()
	if shotPatternModule then
		return
	end
	local ok, module = pcall(function()
		local replicated = game:GetService("ReplicatedStorage")
		local found = replicated:WaitForChild("ShotPattern", 5)
		if not found then
			error("ShotPattern module not found")
		end
		return require(found)
	end)
	if ok and module and type(module) == "table" and typeof(module.getDirections) == "function" then
		shotPatternModule = module
		shotPatternOriginal = module.getDirections
		module.getDirections = function(self, value)
			if Settings.noSpread then
				return { value }
			end
			return shotPatternOriginal(self, value)
		end
	end
end

local function restoreShotPattern()
	if shotPatternModule and shotPatternOriginal then
		pcall(function()
			shotPatternModule.getDirections = shotPatternOriginal
		end)
	end
	shotPatternModule = nil
	shotPatternOriginal = nil
end

local hookBypass = false

local function installHook()
	if hooked or typeof(hookmetamethod) ~= "function" then
		return false
	end
	oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
		local method = getnamecallmethod()
		if hookBypass then
			return oldNamecall(self, ...)
		end
		if method == "FireServer" or method == "InvokeServer" then
			local ok, args, changed = pcall(handleCall, self, method, ...)
			local outArgs = args
			if not (ok and changed and args) then
				outArgs = table.pack(...)
			end
			hookBypass = true
			local callOk, callResult = pcall(function()
				if method == "FireServer" then
					return table.pack(self:FireServer(table.unpack(outArgs, 1, outArgs.n)))
				end
				return table.pack(self:InvokeServer(table.unpack(outArgs, 1, outArgs.n)))
			end)
			hookBypass = false
			if callOk then
				return table.unpack(callResult, 1, callResult.n)
			end
			if Settings.silentAim then
				silentNote("dispatch error: " .. tostring(callResult))
			end
			return nil
		end
		return oldNamecall(self, ...)
	end)
	hooked = true
	return true
end

local function removeHook()
	if not hooked or not oldNamecall then
		return
	end
	hooked = false
	pcall(function()
		hookmetamethod(game, "__namecall", function(self, ...)
			return oldNamecall(self, ...)
		end)
	end)
end

-- Feature loops

local timers = {
	tick = 0,
	trigger = 0,
	auto = 0,
	reload = 0,
	aura = 0,
	dig = 0,
	quickDig = 0,
}

local fullAutoHold = { tool = nil }
local autoDigHold = { tool = nil }

local function toolAmmo(tool)
	for _, child in ipairs(tool:GetDescendants()) do
		if child:IsA("IntValue") or child:IsA("NumberValue") then
			local name = string.lower(child.Name)
			if string.find(name, "ammo") or string.find(name, "mag") or string.find(name, "clip") then
				return child.Value
			end
		end
	end
	for _, attribute in ipairs({ "Ammo", "CurrentAmmo", "Clip", "Magazine", "Mag" }) do
		local value = tool:GetAttribute(attribute)
		if typeof(value) == "number" then
			return value
		end
	end
	return nil
end

local function mouseClick()
	if typeof(mouse1click) == "function" then
		pcall(mouse1click)
		return
	end
	local viewport = viewportSize()
	local x = math.floor(viewport.X * 0.5)
	local y = math.floor(viewport.Y * 0.5)
	pcall(function()
		VirtualInputManager:SendMouseButtonEvent(x, y, 0, true, game, 0)
		VirtualInputManager:SendMouseButtonEvent(x, y, 0, false, game, 0)
	end)
end

local function sendReload()
	if typeof(keypress) == "function" then
		pcall(keypress, 0x52)
		return
	end
	pcall(function()
		VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.R, false, game)
		task.delay(0.06, function()
			VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.R, false, game)
		end)
	end)
end

local function findRemote(name)
	local ok, replicated = pcall(function()
		return game:GetService("ReplicatedStorage")
	end)
	if not ok or not replicated then
		return nil
	end
	local found, remote = pcall(function()
		return replicated:FindFirstChild(name)
	end)
	return found and remote or nil
end

local function bindSmartListener()
	if Smart.remote or now() < Smart.nextBind then
		return
	end
	Smart.nextBind = now() + 0.25
	local remote = findRemote("WeaponAction")
	if not remote then
		return
	end
	local ok, signal = pcall(function()
		return remote.OnClientEvent
	end)
	if not ok or not signal then
		return
	end
	local connected, connection = pcall(function()
		return signal:Connect(onWeaponShot)
	end)
	if connected and connection then
		Smart.remote = remote
		track(connection)
	end
end

local function releaseFullAuto(force)
	local held = fullAutoHold.tool
	fullAutoHold.tool = nil
	local tool = held or (force and equippedTool()) or nil
	if tool then
		pcall(function()
			tool:Deactivate()
		end)
	end
end

local function releaseAutoDig()
	local held = autoDigHold.tool
	if held then
		autoDigHold.tool = nil
		pcall(function()
			held:Deactivate()
		end)
	end
end

-- Quick dig, insta build and player features

local tickPlayerFeatures, resetPlayerFeatures, crawlViewModelStep

do
local QUICK_DIG_INTERVAL = 0.05
local QUICK_DIG_RANGE = 60
local BUILD_RETRY_INTERVAL = 0.12
local BUILD_REPLY_TIMEOUT = 1.5
local FLY_TORQUE = 1000000
local FLY_FORCE = 1000000
local FLY_RESPONSIVENESS = 50
local CRAWL_VIEW_ALIGN_LIMIT = 0.94

local quickDigParams = nil

local function quickDigPoint(camera, character)
	if not quickDigParams and typeof(RaycastParams) == "table" and typeof(RaycastParams.new) == "function" then
		local ok, params = pcall(RaycastParams.new)
		if ok and params then
			quickDigParams = params
			pcall(function() quickDigParams.FilterType = Enum.RaycastFilterType.Exclude end)
			pcall(function() quickDigParams.IgnoreWater = true end)
		end
	end
	local origin = camera.CFrame.Position
	local direction = camera.CFrame.LookVector
	local point = origin + direction * QUICK_DIG_RANGE
	if quickDigParams and typeof(Workspace.Raycast) == "function" then
		pcall(function() quickDigParams.FilterDescendantsInstances = { character, camera } end)
		local ok, hit = pcall(function() return Workspace:Raycast(origin, direction * QUICK_DIG_RANGE, quickDigParams) end)
		if ok and hit and hit.Position then
			point = hit.Position
		end
	end
	return point
end

local function tickQuickDig(tool, kind, stamp)
	if not (Settings.quickDig and tool and kind == "dig") or stamp < timers.quickDig then
		return
	end
	local remote = tool:FindFirstChild("DigRequest")
	local character = player.Character
	if not remote and character then
		remote = character:FindFirstChild("DigRequest")
	end
	if not remote then
		remote = findRemote("DigRequest")
	end
	local camera = Workspace.CurrentCamera
	if not (remote and camera and character) then
		return
	end
	local ok, point = pcall(quickDigPoint, camera, character)
	if not ok or not point then
		return
	end
	timers.quickDig = stamp + QUICK_DIG_INTERVAL
	pcall(function() remote:FireServer(point, nil) end)
end

local Build = {
	remote = nil,
	connection = nil,
	locked = {},
	ownId = nil,
	ownLocked = false,
	sentAt = 0,
	nextAt = 0,
	nextId = 1000000 + math.random(0, 999999),
}

local function onBuildEvent(method, id)
	if id == nil then
		return
	end
	if method == "Locked" then
		Build.locked[id] = true
		if id == Build.ownId then
			Build.ownLocked = true
		end
	elseif method == "Done" or method == "Cancel" then
		Build.locked[id] = nil
		if id == Build.ownId then
			Build.ownId = nil
			Build.ownLocked = false
			Build.nextAt = method == "Cancel" and now() + BUILD_RETRY_INTERVAL or 0
		end
	end
end

local function ensureBuildHook()
	local remote = findRemote("BuildAction")
	if not remote or Build.remote == remote then
		return remote
	end
	if Build.connection then
		pcall(function() Build.connection:Disconnect() end)
		Build.connection = nil
	end
	Build.remote = remote
	table.clear(Build.locked)
	Build.ownId = nil
	Build.ownLocked = false
	Build.nextAt = 0
	local ok, conn = pcall(function() return remote.OnClientEvent:Connect(onBuildEvent) end)
	if ok and conn then
		Build.connection = track(conn)
	end
	return remote
end

local function selectedBuildType()
	local gui = player:FindFirstChild("PlayerGui")
	local buildGui = gui and gui:FindFirstChild("Build")
	local frame = buildGui and buildGui:FindFirstChild("Frame")
	local selection = frame and frame:FindFirstChild("Selection")
	local label = selection and selection:FindFirstChild("TextLabel")
	local text = label and label.Text
	if type(text) == "string" and #text > 0 then
		return text
	end
	return nil
end

local function tickInstaBuild(tool, kind, stamp)
	local remote = ensureBuildHook()
	if not (Settings.instaBuild and tool and kind == "build" and remote) then
		return
	end
	if Build.ownId ~= nil then
		if Build.ownLocked or stamp - Build.sentAt < BUILD_REPLY_TIMEOUT then
			return
		end
		Build.ownId = nil
		Build.nextAt = stamp + BUILD_RETRY_INTERVAL
	end
	if next(Build.locked) ~= nil or stamp < Build.nextAt then
		return
	end
	local camera = Workspace.CurrentCamera
	local buildType = selectedBuildType()
	if not camera or not buildType then
		return
	end
	Build.nextId = Build.nextId + 1
	local id = Build.nextId
	Build.ownId = id
	Build.ownLocked = false
	Build.sentAt = stamp
	local ok = pcall(function()
		remote:FireServer("Begin", id, buildType, camera.CFrame.LookVector, camera.CFrame.Position)
	end)
	if not ok then
		Build.ownId = nil
		Build.nextAt = stamp + BUILD_RETRY_INTERVAL
	end
end

local Fly = {
	active = false,
	character = nil,
	humanoid = nil,
	root = nil,
	attachment = nil,
	velocity = nil,
	rotation = nil,
	panelOwned = false,
}

function Fly.stop()
	if Fly.velocity then
		pcall(function() Fly.velocity:Destroy() end)
		Fly.velocity = nil
	end
	if Fly.rotation then
		pcall(function() Fly.rotation:Destroy() end)
		Fly.rotation = nil
	end
	if Fly.attachment then
		pcall(function() Fly.attachment:Destroy() end)
		Fly.attachment = nil
	end
	local humanoid = Fly.humanoid
	local character = Fly.character
	local owned = Fly.panelOwned
	Fly.active = false
	Fly.character = nil
	Fly.humanoid = nil
	Fly.root = nil
	Fly.panelOwned = false
	if humanoid and humanoid.Parent then
		pcall(function()
			if humanoid:GetState() == Enum.HumanoidStateType.Physics and not humanoid.PlatformStand then
				humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
			end
		end)
	end
	if owned and character then
		pcall(function() character:SetAttribute("PanelFlying", false) end)
	end
end

function Fly.start(character, humanoid, root)
	local attachment = Instance.new("Attachment")
	attachment.Name = "TWFlyAttachment"
	attachment.Parent = root

	local rotation = Instance.new("AlignOrientation")
	rotation.Name = "TWFlyRotation"
	rotation.Mode = Enum.OrientationAlignmentMode.OneAttachment
	rotation.Attachment0 = attachment
	local look = root.CFrame and root.CFrame.LookVector or Vector3.new(0, 0, -1)
	rotation.CFrame = CFrame.lookAlong(Vector3.zero, look)
	rotation.MaxTorque = FLY_TORQUE
	rotation.Responsiveness = FLY_RESPONSIVENESS
	rotation.Parent = root

	local velocity = Instance.new("LinearVelocity")
	velocity.Name = "TWFlyVelocity"
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	velocity.Attachment0 = attachment
	velocity.VectorVelocity = Vector3.zero
	velocity.MaxForce = FLY_FORCE
	velocity.Parent = root

	Fly.active = true
	Fly.character = character
	Fly.humanoid = humanoid
	Fly.root = root
	Fly.attachment = attachment
	Fly.velocity = velocity
	Fly.rotation = rotation

	Fly.panelOwned = character:GetAttribute("PanelFlying") ~= true
	if Fly.panelOwned then
		pcall(function() character:SetAttribute("PanelFlying", true) end)
	end
	pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.Physics) end)
end

local function flyKeyDown(key)
	if typeof(UserInputService.IsKeyDown) ~= "function" then
		return false
	end
	local ok, down = pcall(function() return UserInputService:IsKeyDown(key) end)
	return ok and down == true
end

local function tickFly()
	if not Settings.fly then
		if Fly.active then
			Fly.stop()
		end
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and (character:FindFirstChild("HumanoidRootPart") or (humanoid and humanoid.RootPart))
	local valid = humanoid and root and humanoid.Health > 0 and root.Parent == character
	if not valid then
		if Fly.active then
			Fly.stop()
		end
		return
	end
	if Fly.active and (Fly.humanoid ~= humanoid or Fly.root ~= root) then
		Fly.stop()
	end
	if not Fly.active then
		if root.Anchored or humanoid.SeatPart or character:GetAttribute("Ragdoll") == true then
			return
		end
		Fly.start(character, humanoid, root)
	end
	local camera = Workspace.CurrentCamera
	if not (Fly.active and camera and Fly.velocity and Fly.rotation) then
		return
	end
	local look = camera.CFrame.LookVector
	local move = humanoid.MoveDirection or Vector3.zero
	local moveX, moveZ = 0, 0
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude > 0.001 then
		local unit = flat.Unit
		local right = Vector3.new(-unit.Z, 0, unit.X)
		local forwardDot = move.X * unit.X + move.Z * unit.Z
		local rightDot = move.X * right.X + move.Z * right.Z
		moveX = unit.X * forwardDot + right.X * rightDot
		moveZ = unit.Z * forwardDot + right.Z * rightDot
	end
	local direction = Vector3.new(moveX, 0, moveZ)
	if not UserInputService:GetFocusedTextBox() then
		if flyKeyDown(Enum.KeyCode.Space) then
			direction += Vector3.new(0, 1, 0)
		end
		if flyKeyDown(Enum.KeyCode.LeftControl) then
			direction -= Vector3.new(0, 1, 0)
		end
	end
	Fly.rotation.CFrame = CFrame.lookAlong(Vector3.zero, look)
	Fly.velocity.VectorVelocity = direction * (Settings.flySpeed / math.max(1, direction.Magnitude))
end

local Invis = { character = nil, hidden = {}, humanoid = nil, displayDistance = nil, healthDisplay = nil }

local function invisRestoreNames()
	local humanoid = Invis.humanoid
	if humanoid and humanoid.Parent then
		if Invis.displayDistance ~= nil then
			pcall(function() humanoid.DisplayDistanceType = Invis.displayDistance end)
		end
		if Invis.healthDisplay ~= nil then
			pcall(function() humanoid.HealthDisplayType = Invis.healthDisplay end)
		end
	end
	Invis.humanoid = nil
	Invis.displayDistance = nil
	Invis.healthDisplay = nil
end

function Invis.restore()
	for part, original in pairs(Invis.hidden) do
		pcall(function() part.Transparency = original end)
	end
	table.clear(Invis.hidden)
	invisRestoreNames()
	Invis.character = nil
end

function Invis.apply(character)
	if Invis.character ~= character then
		if Invis.character then
			Invis.restore()
		end
		Invis.character = character
	end
	for _, item in ipairs(character:GetDescendants()) do
		local ok, original = pcall(function() return item.Transparency end)
		if ok and type(original) == "number" then
			if Invis.hidden[item] == nil then
				Invis.hidden[item] = original
			end
			if original ~= 1 then
				pcall(function() item.Transparency = 1 end)
			end
		end
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		if Invis.humanoid and Invis.humanoid ~= humanoid then
			invisRestoreNames()
		end
		if Invis.humanoid ~= humanoid then
			Invis.humanoid = humanoid
			local okDistance, distance = pcall(function() return humanoid.DisplayDistanceType end)
			Invis.displayDistance = okDistance and distance or nil
			local okHealth, health = pcall(function() return humanoid.HealthDisplayType end)
			Invis.healthDisplay = okHealth and health or nil
		end
		pcall(function() humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end)
		pcall(function() humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff end)
	end
end

local function tickInvis()
	if not Settings.invisible then
		if Invis.character then
			Invis.restore()
		end
		return
	end
	local character = player.Character
	if character then
		Invis.apply(character)
	end
end

local Speed = { humanoid = nil, serverWalkSpeed = nil, walkSpeed = nil, hadServerWalkSpeed = false }

function Speed.restore()
	local humanoid = Speed.humanoid
	if humanoid and humanoid.Parent then
		if Speed.hadServerWalkSpeed then
			pcall(function() humanoid:SetAttribute("ServerWalkSpeed", Speed.serverWalkSpeed) end)
		else
			pcall(function() humanoid:SetAttribute("ServerWalkSpeed", nil) end)
		end
		if Speed.walkSpeed ~= nil then
			pcall(function() humanoid.WalkSpeed = Speed.walkSpeed end)
		end
	end
	Speed.humanoid = nil
	Speed.serverWalkSpeed = nil
	Speed.walkSpeed = nil
	Speed.hadServerWalkSpeed = false
end

local function tickSpeed()
	if not Settings.speedGlitch then
		if Speed.humanoid then
			Speed.restore()
		end
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		if Speed.humanoid then
			Speed.restore()
		end
		return
	end
	if Speed.humanoid ~= humanoid then
		if Speed.humanoid then
			Speed.restore()
		end
		Speed.humanoid = humanoid
		local original = humanoid:GetAttribute("ServerWalkSpeed")
		Speed.hadServerWalkSpeed = type(original) == "number"
		Speed.serverWalkSpeed = original
		Speed.walkSpeed = humanoid.WalkSpeed
	end
	local target = Settings.walkSpeed
	-- MovementClient snaps WalkSpeed back to the ServerWalkSpeed attribute every frame.
	if humanoid:GetAttribute("ServerWalkSpeed") ~= target then
		pcall(function() humanoid:SetAttribute("ServerWalkSpeed", target) end)
	end
	if type(humanoid.WalkSpeed) ~= "number" or math.abs(humanoid.WalkSpeed - target) > 0.01 then
		pcall(function() humanoid.WalkSpeed = target end)
	end
end

local Fullbright = { saved = nil, active = false }
local FULLBRIGHT_VALUES = {
	Ambient = Color3.fromRGB(255, 255, 255),
	OutdoorAmbient = Color3.fromRGB(255, 255, 255),
	Brightness = 2,
	ClockTime = 12,
	GlobalShadows = false,
	FogEnd = 100000,
}

local function lightingService()
	local ok, lighting = pcall(function() return game:GetService("Lighting") end)
	return ok and lighting or nil
end

function Fullbright.restore()
	if not Fullbright.active then
		return
	end
	local lighting = lightingService()
	if lighting and Fullbright.saved then
		for key, value in pairs(Fullbright.saved) do
			pcall(function() lighting[key] = value end)
		end
	end
	Fullbright.saved = nil
	Fullbright.active = false
end

local function tickFullbright()
	if not Settings.fullbright then
		if Fullbright.active then
			Fullbright.restore()
		end
		return
	end
	local lighting = lightingService()
	if not lighting then
		return
	end
	if not Fullbright.active then
		Fullbright.saved = {}
		for key, _ in pairs(FULLBRIGHT_VALUES) do
			local ok, value = pcall(function() return lighting[key] end)
			if ok then
				Fullbright.saved[key] = value
			end
		end
		Fullbright.active = true
	end
	-- Reapply every frame because MobileAmbientLighting rewrites Ambient when the round mode changes.
	for key, value in pairs(FULLBRIGHT_VALUES) do
		pcall(function() lighting[key] = value end)
	end
end

local function crawlViewModelModel(camera)
	for _, child in ipairs(camera:GetChildren()) do
		if child:IsA("Model") and child:FindFirstChild("ViewModelTorso") then
			return child
		end
	end
	return nil
end

-- The game rotates its first-person viewmodel by the yaw gap between UpperTorso and HumanoidRootPart.
-- Crawling can leave that gap wrong after standing, so re-center the viewmodel until the body lines up again.
crawlViewModelStep = function()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local torso = character and character:FindFirstChild("UpperTorso")
	local camera = Workspace.CurrentCamera
	if not (character and humanoid and root and torso and camera) then
		return
	end
	if humanoid.Health <= 0 or humanoid:GetAttribute("Crawling") == true then
		return
	end
	local tool = equippedTool()
	if not tool or tool:GetAttribute("ViewModelDisabled") == true then
		return
	end
	local okFocus, focus = pcall(function() return camera.Focus.Position end)
	if okFocus and focus and typeof(focus) == "Vector3" and (camera.CFrame.Position - focus).Magnitude >= 1 then
		return
	end
	local torsoLook = torso.CFrame and torso.CFrame.LookVector
	local rootLook = root.CFrame and root.CFrame.LookVector
	if not (torsoLook and rootLook) then
		return
	end
	local alignment = torsoLook.X * rootLook.X + torsoLook.Y * rootLook.Y + torsoLook.Z * rootLook.Z
	if alignment >= CRAWL_VIEW_ALIGN_LIMIT then
		return
	end
	local model = crawlViewModelModel(camera)
	if not model then
		return
	end
	local offset = Vector3.zero
	local attribute = tool:GetAttribute("ViewModelOffset")
	if typeof(attribute) == "Vector3" then
		offset = attribute
	end
	pcall(function()
		model:PivotTo(camera.CFrame * CFrame.new(0, -0.5, 0) * CFrame.new(offset))
	end)
end

resetPlayerFeatures = function()
	Fly.stop()
	Invis.restore()
	Speed.restore()
	Fullbright.restore()
end

tickPlayerFeatures = function(tool, kind, stamp)
	tickQuickDig(tool, kind, stamp)
	tickInstaBuild(tool, kind, stamp)
	tickFly()
	tickInvis()
	tickSpeed()
	tickFullbright()
end
end

local function tickFeatures(dt)
	local stamp = now()
	if typeof(UserInputService.IsKeyDown) == "function" then
		if UserInputService:GetFocusedTextBox() then
			Aim.held = false
		else
			Aim.held = UserInputService:IsKeyDown(Settings.aimKey) == true
		end
	end
	Aim.update()
	bindSmartListener()
	silentFlush()

	if Settings.triggerbot and Aim.target and Aim.screen and stamp >= timers.trigger then
		local center = viewportSize() * 0.5
		local offset = (Vector2.new(Aim.screen.X, Aim.screen.Y) - center).Magnitude
		local allowed = Settings.triggerUsesSilent or offset <= Settings.triggerRadius
		if allowed and not UserInputService:GetFocusedTextBox() then
			timers.trigger = stamp + 0.07
			mouseClick()
		end
	end

	local tool = equippedTool()
	local kind = toolKind(tool)

	if Settings.fullAuto and tool and kind == "gun" then
		local mouseDown = false
		if typeof(UserInputService.IsMouseButtonPressed) == "function" then
			local ok, pressed = pcall(function()
				return UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
			end)
			mouseDown = ok and pressed == true
		end
		local want = mouseDown
		local reloading = tool:GetAttribute("Reloading") == true
		local ammo = tonumber(toolAmmo(tool))
		local canFire = not reloading and (ammo == nil or ammo > 0)
		if want and canFire then
			if fullAutoHold.tool and fullAutoHold.tool ~= tool then
				releaseFullAuto()
			end
			fullAutoHold.tool = tool
			local interval = (tonumber(tool:GetAttribute("ShotInterval")) or 0.2) + FULL_AUTO_MARGIN
			interval = math.max(interval, FULL_AUTO_MIN_INTERVAL)
			if stamp >= timers.auto then
				timers.auto = stamp + interval
				pcall(function()
					tool:Activate()
				end)
			end
		else
			releaseFullAuto()
		end
	else
		releaseFullAuto()
	end

	if Settings.autoReload and tool and kind == "gun" and stamp >= timers.reload then
		timers.reload = stamp + AUTO_RELOAD_DELAY
		local ammo = tonumber(toolAmmo(tool))
		local reloading = tool:GetAttribute("Reloading") == true
		if ammo and ammo <= 0 and not reloading then
			local remote = lastWeaponAction or findRemote("WeaponAction")
			if remote then
				pcall(function()
					remote:FireServer(tool, "Reload")
				end)
			else
				sendReload()
			end
		end
	end

	if Settings.knifeAura and tool and kind == "knife" and Aim.target and Aim.part and withinAuraRange(Aim.target) and stamp >= timers.aura then
		timers.aura = stamp + KNIFE_AURA_INTERVAL
		pcall(function()
			tool:Activate()
		end)
		task.delay(KNIFE_AURA_HOLD, function()
			pcall(function()
				tool:Deactivate()
			end)
		end)
	end

	if Settings.autoDig and tool and kind == "dig" then
		if autoDigHold.tool and autoDigHold.tool ~= tool then
			releaseAutoDig()
		end
		autoDigHold.tool = tool
		if stamp >= timers.dig then
			timers.dig = stamp + AUTO_DIG_REFRESH
			pcall(function()
				tool:Activate()
			end)
		end
	else
		releaseAutoDig()
	end

	tickPlayerFeatures(tool, kind, stamp)
end

-- Camera (bore, aimbot, scope)

local Render = {
	baseFov = nil,
	scoped = false,
	boreVelocity = nil,
	boreActive = false,
	boreFlat = nil,
	autoRotate = nil,
	nextScopeScan = 0,
	scopeHidden = {},
}

local function flatLook(look)
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then
		return nil
	end
	return flat.Unit
end

local function alignRootToCamera(camera, root)
	if not camera or not root then
		return
	end
	local flat = flatLook(camera.CFrame.LookVector)
	if not flat then
		return
	end
	root.CFrame = CFrame.lookAlong(root.Position, flat)
end

local function boreDirection(camera)
	local look = Render.boreFlat or camera.CFrame.LookVector
	local flat = flatLook(look) or Vector3.new(0, 0, -1)
	local right = Vector3.new(-flat.Z, 0, flat.X)
	local direction = Settings.boreDirection
	if direction == "Down" then
		return Vector3.new(0, -1, 0)
	elseif direction == "Up" then
		return Vector3.new(0, 1, 0)
	elseif direction == "Forward" then
		return flat
	elseif direction == "Left" then
		return -right
	elseif direction == "Right" then
		return right
	end
	return Vector3.new(0, -1, 0)
end

local function restoreScope()
	for _, entry in ipairs(Render.scopeHidden) do
		pcall(function()
			entry.object.Visible = entry.visible
		end)
	end
	table.clear(Render.scopeHidden)
end

local function gunScopeActive()
	if not Aim.active() then
		return false
	end
	local tool = equippedTool()
	return tool ~= nil and toolKind(tool) == "gun"
end

local function tickCleanScope()
	local wants = Settings.cleanScope and gunScopeActive()
	if wants then
		if now() >= Render.nextScopeScan then
			Render.nextScopeScan = now() + 2
			local guiParent = player:FindFirstChildOfClass("PlayerGui")
			if guiParent then
				for _, descendant in ipairs(guiParent:GetDescendants()) do
					if not Render.ownGui or not descendant:IsDescendantOf(Render.ownGui) then
						if descendant:IsA("GuiObject") and descendant.Visible then
							local name = string.lower(descendant.Name)
							if string.find(name, "scope") or string.find(name, "sniper") or string.find(name, "crosshair") or string.find(name, "reticle") then
								Render.scopeHidden[#Render.scopeHidden + 1] = { object = descendant, visible = true }
								descendant.Visible = false
							end
						end
					end
				end
			end
		end
	elseif #Render.scopeHidden > 0 then
		restoreScope()
	end
end

function Render.step(dt)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")

	if Settings.bore and humanoid and root then
		if not Render.boreActive then
			Render.boreActive = true
			Render.boreFlat = flatLook(camera.CFrame.LookVector)
		end
		local direction = boreDirection(camera)
		local up = math.abs(direction.Y) > 0.99 and Vector3.new(0, 0, -1) or Vector3.new(0, 1, 0)
		camera.CFrame = CFrame.lookAt(camera.CFrame.Position, camera.CFrame.Position + direction, up)
		alignRootToCamera(camera, root)
		if direction.Y ~= 0 then
			if not Render.boreVelocity or Render.boreVelocity.Parent ~= root then
				local velocity = Instance.new("BodyVelocity")
				velocity.Name = "TWBore"
				velocity.MaxForce = Vector3.new(100000, 100000, 100000)
				velocity.Velocity = Vector3.zero
				velocity.Parent = root
				Render.boreVelocity = velocity
			end
			Render.boreVelocity.Velocity = direction * 26
		else
			if Render.boreVelocity then
				Render.boreVelocity:Destroy()
				Render.boreVelocity = nil
			end
			humanoid:Move(direction, false)
		end
	else
		Render.boreActive = false
		Render.boreFlat = nil
		if Render.boreVelocity then
			Render.boreVelocity:Destroy()
			Render.boreVelocity = nil
		end
	end

	local aiming = Settings.aimbot and Aim.active() and Aim.target ~= nil and Aim.part ~= nil
	if aiming then
		local goal = CFrame.lookAt(camera.CFrame.Position, Aim.part.Position)
		local alpha = clamp(dt * (2 + (1 - Settings.smooth) * 28), 0, 1)
		camera.CFrame = camera.CFrame:Lerp(goal, alpha)
		alignRootToCamera(camera, root)
		if humanoid then
			if Render.autoRotate == nil then
				Render.autoRotate = humanoid.AutoRotate
			end
			if humanoid.AutoRotate then
				humanoid.AutoRotate = false
			end
		end
	elseif Render.autoRotate ~= nil then
		if humanoid then
			humanoid.AutoRotate = Render.autoRotate
		end
		Render.autoRotate = nil
	end

	local scoped = Settings.scopeZoom and gunScopeActive()
	if scoped then
		if not Render.baseFov then
			Render.baseFov = camera.FieldOfView
		end
		camera.FieldOfView = camera.FieldOfView + (Settings.zoomFov - camera.FieldOfView) * clamp(dt * 14, 0, 1)
		Render.scoped = true
	elseif Render.scoped then
		if Render.baseFov then
			camera.FieldOfView = Render.baseFov
		end
		Render.scoped = false
		Render.baseFov = nil
	end

	tickCleanScope()
end

function Render.reset()
	if Render.autoRotate ~= nil then
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			pcall(function()
				humanoid.AutoRotate = Render.autoRotate
			end)
		end
		Render.autoRotate = nil
	end
	Render.boreActive = false
	Render.boreFlat = nil
	if Render.boreVelocity then
		pcall(function()
			Render.boreVelocity:Destroy()
		end)
		Render.boreVelocity = nil
	end
	restoreScope()
	local camera = Workspace.CurrentCamera
	if camera and Render.baseFov then
		camera.FieldOfView = Render.baseFov
	end
	Render.scoped = false
	Render.baseFov = nil
end

-- FOV circle

local Drawings = { circle = nil, dot = nil, ok = false }

pcall(function()
	if Drawing and Drawing.new then
		Drawings.circle = Drawing.new("Circle")
		Drawings.dot = Drawing.new("Circle")
		for _, item in ipairs({ Drawings.circle, Drawings.dot }) do
			item.Visible = false
			item.Filled = false
			item.Thickness = 2
			item.Transparency = 1
			pcall(function()
				item.ZIndex = 5
			end)
		end
		Drawings.dot.Filled = true
		Drawings.dot.Radius = 2.5
		Drawings.ok = true
	end
end)

-- ESP

local Esp = { slots = {}, ok = Drawing ~= nil and Drawing.new ~= nil }

local ESP_HEALTH_GOOD = HIGHLIGHT_COLORS[3].color
local ESP_HEALTH_LOW = HIGHLIGHT_COLORS[1].color
local ESP_OUTLINE = HIGHLIGHT_COLORS[5].color
local ESP_BAR_BACK = HIGHLIGHT_COLORS[5].color
local ESP_BAR_WIDTH = 3
local ESP_BAR_GAP = 4
local ESP_FALLBACK_HEIGHT = 2.5
local ESP_FALLBACK_HEAD = 1
local ESP_FALLBACK_WIDTH = 0.55
local ESP_TEXT_WIDTH = 200
local ESP_TEXT_HEIGHT = 16

local function newDrawing(kinds)
	if not (Drawing and Drawing.new) then
		return nil
	end
	for _, kind in ipairs(kinds) do
		local ok, item = pcall(Drawing.new, kind)
		if ok and item then
			return item
		end
	end
	return nil
end

local function drawingSet(item, property, value)
	pcall(function()
		item[property] = value
	end)
end

local function createEspSlot()
	local box = newDrawing({ "Square", "Rectangle" })
	local healthBack = newDrawing({ "Square", "Rectangle" })
	local healthFill = newDrawing({ "Square", "Rectangle" })
	local name = newDrawing({ "Text" })
	local distance = newDrawing({ "Text" })
	local tracer = newDrawing({ "Line" })
	if not (box and healthBack and healthFill and name and distance and tracer) then
		for _, item in ipairs({ box, healthBack, healthFill, name, distance, tracer }) do
			if item then
				pcall(function()
					item:Remove()
				end)
			end
		end
		return nil
	end
	local slot = {
		box = box,
		healthBack = healthBack,
		healthFill = healthFill,
		name = name,
		distance = distance,
		tracer = tracer,
	}
	for _, item in pairs(slot) do
		drawingSet(item, "Visible", false)
	end
	Esp.ok = true
	return slot
end

local function espSlot(index)
	local slot = Esp.slots[index]
	if slot == nil then
		slot = createEspSlot() or false
		Esp.slots[index] = slot
	end
	return slot or nil
end

local function hideEspSlot(slot)
	if not slot then
		return
	end
	for _, item in pairs(slot) do
		drawingSet(item, "Visible", false)
	end
end

local function espRectFromBoundingBox(character, camera)
	local ok, modelCf, modelSize = pcall(function()
		return character:GetBoundingBox()
	end)
	if not ok or typeof(modelCf) ~= "CFrame" or typeof(modelSize) ~= "Vector3" then
		return nil
	end
	local half = modelSize * 0.5
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				local point = modelCf * Vector3.new(half.X * sx, half.Y * sy, half.Z * sz)
				local screen = camera:WorldToViewportPoint(point)
				if screen.Z <= 0 then
					return nil
				end
				minX = math.min(minX, screen.X)
				minY = math.min(minY, screen.Y)
				maxX = math.max(maxX, screen.X)
				maxY = math.max(maxY, screen.Y)
			end
		end
	end
	return minX, minY, maxX, maxY
end

local function espRectFallback(character, camera)
	local root = character:FindFirstChild("HumanoidRootPart") or character:FindFirstChildWhichIsA("BasePart")
	if not root then
		return nil
	end
	local head = character:FindFirstChild("Head")
	local topPosition
	if head and head:IsA("BasePart") then
		topPosition = head.Position + Vector3.new(0, ESP_FALLBACK_HEAD, 0)
	else
		topPosition = root.Position + Vector3.new(0, ESP_FALLBACK_HEIGHT, 0)
	end
	local bottomPosition = root.Position - Vector3.new(0, ESP_FALLBACK_HEIGHT, 0)
	local topScreen = camera:WorldToViewportPoint(topPosition)
	local bottomScreen = camera:WorldToViewportPoint(bottomPosition)
	if topScreen.Z <= 0 or bottomScreen.Z <= 0 then
		return nil
	end
	local height = math.abs(bottomScreen.Y - topScreen.Y)
	if height < 1 then
		return nil
	end
	local width = height * ESP_FALLBACK_WIDTH
	local centerX = (topScreen.X + bottomScreen.X) * 0.5
	local topY = math.min(topScreen.Y, bottomScreen.Y)
	return centerX - width * 0.5, topY, centerX + width * 0.5, topY + height
end

local function espRect(character, camera)
	local minX, minY, maxX, maxY = espRectFromBoundingBox(character, camera)
	if minX then
		return minX, minY, maxX, maxY
	end
	return espRectFallback(character, camera)
end

local function updateEspSlot(slot, label, humanoid, camera, distance, minX, minY, maxX, maxY)
	local viewport = camera.ViewportSize
	local width = math.max(maxX - minX, 1)
	local height = math.max(maxY - minY, 1)
	local centerX = (minX + maxX) * 0.5
	local maxHealth = math.max(tonumber(humanoid.MaxHealth) or 100, 1)
	local ratio = clamp((tonumber(humanoid.Health) or 0) / maxHealth, 0, 1)
	local healthColor = ratio > 0.5 and ESP_HEALTH_GOOD or ESP_HEALTH_LOW
	local barX = minX - ESP_BAR_GAP - ESP_BAR_WIDTH
	local fillHeight = height * ratio

	drawingSet(slot.box, "Visible", Settings.espBox)
	drawingSet(slot.box, "Position", Vector2.new(minX, minY))
	drawingSet(slot.box, "Size", Vector2.new(width, height))
	drawingSet(slot.box, "Color", espColor)
	drawingSet(slot.box, "Thickness", 1)
	drawingSet(slot.box, "Transparency", 1)
	drawingSet(slot.box, "Filled", false)

	drawingSet(slot.tracer, "Visible", Settings.espTracer)
	drawingSet(slot.tracer, "From", Vector2.new(viewport.X * 0.5, viewport.Y))
	drawingSet(slot.tracer, "To", Vector2.new(centerX, maxY))
	drawingSet(slot.tracer, "Color", espColor)
	drawingSet(slot.tracer, "Thickness", 1)
	drawingSet(slot.tracer, "Transparency", 1)

	drawingSet(slot.healthBack, "Visible", Settings.espHealth)
	drawingSet(slot.healthBack, "Position", Vector2.new(barX, minY))
	drawingSet(slot.healthBack, "Size", Vector2.new(ESP_BAR_WIDTH, height))
	drawingSet(slot.healthBack, "Color", ESP_BAR_BACK)
	drawingSet(slot.healthBack, "Filled", true)
	drawingSet(slot.healthBack, "Transparency", 0.35)

	drawingSet(slot.healthFill, "Visible", Settings.espHealth)
	drawingSet(slot.healthFill, "Position", Vector2.new(barX, maxY - fillHeight))
	drawingSet(slot.healthFill, "Size", Vector2.new(ESP_BAR_WIDTH, fillHeight))
	drawingSet(slot.healthFill, "Color", healthColor)
	drawingSet(slot.healthFill, "Filled", true)
	drawingSet(slot.healthFill, "Transparency", 1)

	drawingSet(slot.name, "Visible", Settings.espName)
	drawingSet(slot.name, "Text", label)
	drawingSet(slot.name, "Size", Vector2.new(ESP_TEXT_WIDTH, ESP_TEXT_HEIGHT))
	drawingSet(slot.name, "Center", true)
	drawingSet(slot.name, "Position", Vector2.new(centerX, minY - ESP_TEXT_HEIGHT))
	drawingSet(slot.name, "Color", espColor)
	drawingSet(slot.name, "Outline", true)
	drawingSet(slot.name, "OutlineColor", ESP_OUTLINE)
	drawingSet(slot.name, "Transparency", 1)

	drawingSet(slot.distance, "Visible", Settings.espDistance)
	drawingSet(slot.distance, "Text", string.format("%d studs", math.floor(distance + 0.5)))
	drawingSet(slot.distance, "Size", Vector2.new(ESP_TEXT_WIDTH, ESP_TEXT_HEIGHT))
	drawingSet(slot.distance, "Center", true)
	drawingSet(slot.distance, "Position", Vector2.new(centerX, maxY + 4))
	drawingSet(slot.distance, "Color", espColor)
	drawingSet(slot.distance, "Outline", true)
	drawingSet(slot.distance, "OutlineColor", ESP_OUTLINE)
	drawingSet(slot.distance, "Transparency", 1)
end

local function tickEsp(camera)
	local used = 0
	if Esp.ok and Settings.esp then
		local viewport = camera.ViewportSize
		local camPos = camera.CFrame.Position
		for _, info in ipairs(Targets.list) do
			local character = info.character
			if character and character.Parent and info.humanoid and info.humanoid.Health > 0 and info.owner ~= player then
				if not Settings.espTeamCheck or info.enemy then
					local root = info.root
					local position = root and root.Position
					if position then
						local distance = (position - camPos).Magnitude
						if distance <= Settings.espMaxDistance then
							local minX, minY, maxX, maxY = espRect(character, camera)
							if minX and maxX >= 0 and maxY >= 0 and minX <= viewport.X and minY <= viewport.Y then
								used += 1
								local slot = espSlot(used)
								if slot then
									updateEspSlot(slot, info.label, info.humanoid, camera, distance, minX, minY, maxX, maxY)
								end
							end
						end
					end
				end
			end
		end
	end
	for index = used + 1, #Esp.slots do
		local slot = Esp.slots[index]
		if slot then
			hideEspSlot(slot)
		end
	end
end

function Esp.clear()
	for _, slot in pairs(Esp.slots) do
		if slot then
			pcall(function()
				slot.box:Remove()
				slot.healthBack:Remove()
				slot.healthFill:Remove()
				slot.name:Remove()
				slot.distance:Remove()
				slot.tracer:Remove()
			end)
		end
	end
	table.clear(Esp.slots)
	Esp.ok = false
end

local function tickDrawings()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	tickEsp(camera)
	if not Drawings.ok then
		return
	end
	local viewport = camera.ViewportSize
	local center = Vector2.new(viewport.X * 0.5, viewport.Y * 0.5)
	local visible, radius = false, 0
	if Settings.silentAim then
		visible = true
		radius = fovRadius(Settings.silentFov)
	elseif Settings.aimbot then
		visible = true
		radius = fovRadius(Settings.aimbotFov)
	end
	pcall(function()
		Drawings.circle.Visible = visible
		Drawings.circle.Position = center
		Drawings.circle.Radius = radius
		Drawings.circle.Color = highlightColor
		Drawings.dot.Visible = true
		Drawings.dot.Position = center
		Drawings.dot.Color = highlightColor
	end)
end

local function clearDrawings()
	Esp.clear()
	if not Drawings.ok then
		return
	end
	pcall(function()
		Drawings.circle:Remove()
		Drawings.dot:Remove()
	end)
	Drawings.ok = false
end

-- UI

local AETOS_URL = "https://aetosai.app/"
local PROMO_SECONDS = 10
local PROMO_ORANGE = Color3.fromRGB(255, 122, 47)
local PROMO_BLUE = Color3.fromRGB(92, 160, 255)

local DARK_THEME = {
	TextColor = Color3.fromHex("#E8EEF9"),
	Background = Color3.fromHex("#0D111A"),
	Topbar = Color3.fromHex("#121826"),
	Shadow = Color3.fromHex("#000000"),
	NotificationBackground = Color3.fromHex("#141B2B"),
	NotificationActionsBackground = Color3.fromHex("#1E2A42"),
	TabBackground = Color3.fromHex("#161F30"),
	TabStroke = Color3.fromHex("#2A3650"),
	TabBackgroundSelected = Color3.fromHex("#FF7A2F"),
	TabTextColor = Color3.fromHex("#C7D2E6"),
	SelectedTabTextColor = Color3.fromHex("#0B0F17"),
	ElementBackground = Color3.fromHex("#151D2C"),
	ElementBackgroundHover = Color3.fromHex("#1C273B"),
	SecondaryElementBackground = Color3.fromHex("#1F2B42"),
	ElementStroke = Color3.fromHex("#2B3852"),
	SecondaryElementStroke = Color3.fromHex("#313F5C"),
	SliderBackground = Color3.fromHex("#1F2B42"),
	SliderProgress = Color3.fromHex("#FF7A2F"),
	SliderStroke = Color3.fromHex("#3A4A6A"),
	ToggleBackground = Color3.fromHex("#1F2B42"),
	ToggleEnabled = Color3.fromHex("#FF7A2F"),
	ToggleDisabled = Color3.fromHex("#273349"),
	ToggleEnabledStroke = Color3.fromHex("#FF9A5C"),
	ToggleDisabledStroke = Color3.fromHex("#3A4A6A"),
	ToggleEnabledOuterStroke = Color3.fromHex("#0D111A"),
	ToggleDisabledOuterStroke = Color3.fromHex("#2B3852"),
	DropdownSelected = Color3.fromHex("#2A3A58"),
	DropdownUnselected = Color3.fromHex("#151D2C"),
	InputBackground = Color3.fromHex("#111827"),
	InputStroke = Color3.fromHex("#334260"),
	PlaceholderColor = Color3.fromHex("#7F8BA3"),
}

local Ui = {
	rayfield = nil,
	window = nil,
	nextStatus = 0,
	targetLabel = nil,
	lastTargetText = nil,
	tracked = {},
	promo = nil,
	promoConnection = nil,
}

local unload
local rayfieldBind = nil

local function toast(message)
	local rayfield = Ui.rayfield
	if not rayfield then
		return
	end
	pcall(function()
		rayfield:Notify({ Title = "Tunnel War Exploits", Content = message, Duration = 3 })
	end)
end

local function openAetosLink(hint)
	local opened = false
	local okGui, guiService = pcall(function()
		return game:GetService("GuiService")
	end)
	if okGui and guiService then
		local okMethod, openBrowser = pcall(function()
			return guiService.OpenBrowserWindow
		end)
		if okMethod and typeof(openBrowser) == "function" then
			opened = pcall(function()
				guiService:OpenBrowserWindow(AETOS_URL)
			end)
		end
	end
	if not opened then
		local okEnv, env = pcall(getgenv)
		local envTable = okEnv and type(env) == "table" and env or nil
		for _, name in ipairs({ "open_url", "openurl", "openUrl" }) do
			local fn = nil
			if envTable then
				fn = rawget(envTable, name)
			end
			if type(fn) ~= "function" and typeof(getfenv) == "function" then
				local okFenv, fenv = pcall(getfenv)
				if okFenv and type(fenv) == "table" then
					fn = rawget(fenv, name)
				end
			end
			if type(fn) == "function" then
				opened = pcall(fn, AETOS_URL)
				if opened then
					break
				end
			end
		end
	end
	local copied = false
	if typeof(setclipboard) == "function" then
		copied = pcall(setclipboard, AETOS_URL)
	end
	if hint then
		if opened then
			hint.Text = "Opened in your browser - aetosai.app"
		elseif copied then
			hint.Text = "Link copied - paste it into your browser"
		else
			hint.Text = "Visit https://aetosai.app/"
		end
	end
end

local function tidyRayfieldTabs()
	local roots = {}
	local okHui, hui = pcall(function()
		return gethui and gethui() or nil
	end)
	if okHui and hui then
		roots[#roots + 1] = hui
	end
	local okCore, coreGui = pcall(function()
		return game:GetService("CoreGui")
	end)
	if okCore and coreGui then
		roots[#roots + 1] = coreGui
		local okRobloxGui, robloxGui = pcall(function()
			return coreGui:FindFirstChild("RobloxGui")
		end)
		if okRobloxGui and robloxGui then
			roots[#roots + 1] = robloxGui
		end
	end
	for _, root in ipairs(roots) do
		local okGui, gui = pcall(function()
			return root:FindFirstChild("Rayfield")
		end)
		if okGui and gui then
			local okTabs, tabs = pcall(function()
				local main = gui:FindFirstChild("Main")
				return main and main:FindFirstChild("TabList")
			end)
			if okTabs and tabs then
				local okTab, settingsTab = pcall(function()
					return tabs:FindFirstChild("Rayfield Settings")
				end)
				if okTab and settingsTab then
					pcall(function()
						settingsTab.Visible = false
					end)
				end
			end
		end
	end
end

local function showPromo(onContinue)
	local localPlayer = player
	if not localPlayer then
		onContinue()
		return
	end
	local parent = localPlayer:FindFirstChild("PlayerGui")
	if not parent then
		onContinue()
		return
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "TunnelWarPromo"
	gui.DisplayOrder = 10000
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.Parent = parent
	Ui.promo = gui

	local backdrop = Instance.new("Frame")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.fromRGB(5, 7, 12)
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Parent = gui

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(560, 344)
	card.BackgroundColor3 = Color3.fromRGB(13, 17, 26)
	card.BorderSizePixel = 0
	card.Parent = backdrop

	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 18)
	cardCorner.Parent = card

	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = PROMO_ORANGE
	cardStroke.Thickness = 1.5
	cardStroke.Transparency = 0.35
	cardStroke.Parent = card

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 24)
	padding.PaddingBottom = UDim.new(0, 24)
	padding.PaddingLeft = UDim.new(0, 28)
	padding.PaddingRight = UDim.new(0, 28)
	padding.Parent = card

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = card

	local function addLabel(name, text, width, height, textSize, bold, color, order)
		local label = Instance.new("TextLabel")
		label.Name = name
		label.LayoutOrder = order
		label.Size = UDim2.fromOffset(width, height)
		label.BackgroundTransparency = 1
		label.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
		label.Text = text
		label.TextSize = textSize
		label.TextColor3 = color or Color3.fromRGB(232, 238, 249)
		label.TextWrapped = true
		label.TextXAlignment = Enum.TextXAlignment.Center
		label.TextYAlignment = Enum.TextYAlignment.Center
		label.Parent = card
		return label
	end

	addLabel("Kicker", "TUNNEL WAR EXPLOITS", 480, 18, 14, true, PROMO_ORANGE, 1)
	addLabel("MadeBy", "This exploit was made by Aetos AI.", 500, 34, 25, true, nil, 2)
	addLabel("Tagline", "Make your own exploits today with this uncensored AI.", 500, 42, 16, false, Color3.fromRGB(184, 196, 218), 3)

	local link = Instance.new("TextButton")
	link.Name = "AetosLink"
	link.LayoutOrder = 4
	link.Size = UDim2.fromOffset(480, 28)
	link.BackgroundTransparency = 1
	link.AutoButtonColor = false
	link.Font = Enum.Font.GothamBold
	link.Text = AETOS_URL
	link.TextSize = 18
	link.TextColor3 = PROMO_BLUE
	link.Parent = card

	local hint = addLabel("LinkHint", "Click the link to open it in your browser.", 500, 16, 13, false, Color3.fromRGB(127, 139, 163), 5)

	link.Activated:Connect(function()
		pcall(openAetosLink, hint)
	end)

	local spacer = Instance.new("Frame")
	spacer.Name = "Spacer"
	spacer.LayoutOrder = 6
	spacer.Size = UDim2.fromOffset(1, 4)
	spacer.BackgroundTransparency = 1
	spacer.Parent = card

	local track = Instance.new("Frame")
	track.Name = "ProgressTrack"
	track.LayoutOrder = 7
	track.Size = UDim2.fromOffset(460, 10)
	track.BackgroundColor3 = Color3.fromRGB(34, 45, 66)
	track.BorderSizePixel = 0
	track.Parent = card
	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(1, 0)
	trackCorner.Parent = track

	local fill = Instance.new("Frame")
	fill.Name = "ProgressFill"
	fill.Size = UDim2.new(0, 0, 1, 0)
	fill.BackgroundColor3 = PROMO_ORANGE
	fill.BorderSizePixel = 0
	fill.Parent = track
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill

	local status = addLabel("PromoStatus", "Continue in " .. tostring(PROMO_SECONDS) .. "s", 500, 18, 14, false, Color3.fromRGB(184, 196, 218), 8)

	local button = Instance.new("TextButton")
	button.Name = "ContinueButton"
	button.LayoutOrder = 9
	button.Size = UDim2.fromOffset(210, 44)
	button.BackgroundColor3 = Color3.fromRGB(42, 51, 69)
	button.BorderSizePixel = 0
	button.AutoButtonColor = false
	button.Active = false
	button.Font = Enum.Font.GothamBold
	button.Text = "Continue"
	button.TextSize = 17
	button.TextColor3 = Color3.fromRGB(135, 148, 170)
	button.Parent = card
	local buttonCorner = Instance.new("UICorner")
	buttonCorner.CornerRadius = UDim.new(0, 10)
	buttonCorner.Parent = button

	TweenService:Create(backdrop, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { BackgroundTransparency = 0.25 }):Play()

	local startedAt = os.clock()
	local ready = false
	local closing = false
	local function stop()
		if Ui.promoConnection then
			pcall(function()
				Ui.promoConnection:Disconnect()
			end)
			Ui.promoConnection = nil
		end
	end
	local function finish(alpha)
		if ready then
			return
		end
		ready = true
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		status.Text = "Ready - click Continue"
		button.Active = true
		button.AutoButtonColor = true
		button.BackgroundColor3 = PROMO_ORANGE
		button.TextColor3 = Color3.fromRGB(13, 17, 26)
		stop()
	end
	Ui.promoConnection = RunService.RenderStepped:Connect(function()
		if closing then
			return
		end
		local elapsed = os.clock() - startedAt
		if elapsed >= PROMO_SECONDS then
			finish(1)
			return
		end
		local alpha = math.clamp(elapsed / PROMO_SECONDS, 0, 1)
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		status.Text = "Continue in " .. tostring(math.max(1, math.ceil(PROMO_SECONDS - elapsed))) .. "s"
	end)
	button.Activated:Connect(function()
		if not ready or closing then
			return
		end
		closing = true
		stop()
		pcall(function()
			TweenService:Create(backdrop, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 }):Play()
		end)
		task.delay(0.25, function()
			if Ui.promo == gui then
				Ui.promo = nil
			end
			pcall(function()
				gui:Destroy()
			end)
			onContinue()
		end)
	end)
end

local function buildUi()
	local ok, loaded = pcall(function()
		if typeof(loadstring) ~= "function" then
			error("loadstring is not available in this executor")
		end
		local source = fetchRayfieldSource()
		if not source then
			error("could not download Rayfield from GitHub")
		end
		local chunk = loadstring(source)
		if not chunk then
			error("the download of Rayfield did not compile")
		end
		return chunk()
	end)
	if not ok or typeof(loaded) ~= "table" then
		warn("Tunnel War: Rayfield failed to load (" .. tostring(loaded) .. ")")
		return
	end
	local rayfield = loaded
	Ui.rayfield = rayfield
	rayfieldBind = Settings.bind

	local window = rayfield:CreateWindow({
		Name = "Tunnel War Exploits",
		LoadingTitle = "Tunnel War Exploits",
		LoadingSubtitle = "Made by Aetos AI - Make your own exploits today!",
		Theme = DARK_THEME,
		ToggleUIKeybind = Settings.bind,
		ConfigurationSaving = { Enabled = false },
		Discord = { Enabled = false },
		KeySystem = false,
		DisableBuildWarnings = true,
		DisableRayfieldPrompts = true,
	})
	Ui.window = window
	if not window then
		return
	end
	tidyRayfieldTabs()

	local function addToggle(tab, name, key)
		tab:CreateToggle({
			Name = name,
			Flag = "tw_" .. key,
			CurrentValue = Settings[key] == true,
			Callback = function(value)
				Settings[key] = value
				if key == "fullAuto" and value == false then
					releaseFullAuto(true)
				end
				saveSettings()
			end,
		})
		Ui.tracked[#Ui.tracked + 1] = { flag = "tw_" .. key, key = key }
	end

	local function addSlider(tab, name, key, minValue, maxValue, step, suffix)
		tab:CreateSlider({
			Name = name,
			Flag = "tw_" .. key,
			Range = { minValue, maxValue },
			Increment = step,
			Suffix = suffix,
			CurrentValue = Settings[key],
			Callback = function(value)
				Settings[key] = value
				saveSettings()
			end,
		})
	end

	local function addDropdown(tab, name, key, options, onChange)
		tab:CreateDropdown({
			Name = name,
			Flag = "tw_" .. key,
			Options = options,
			CurrentOption = { tostring(Settings[key]) },
			Callback = function(selected)
				local value = type(selected) == "table" and selected[1] or selected
				if value == nil then
					return
				end
				Settings[key] = value
				saveSettings()
				if onChange then
					onChange(value)
				end
			end,
		})
	end

	local function addKeybind(tab, name, key, onChange)
		tab:CreateKeybind({
			Name = name,
			Flag = "tw_" .. key,
			CurrentKeybind = Settings[key].Name,
			HoldToInteract = false,
			CallOnChange = true,
			Callback = function(keyName)
				local okKey, code = pcall(function()
					return Enum.KeyCode[keyName]
				end)
				if not okKey or not code then
					return
				end
				Settings[key] = code
				saveSettings()
				if onChange then
					onChange(code)
				end
			end,
		})
	end

	local aimTab = window:CreateTab("Aim", 0)
	local targetLabel = aimTab:CreateParagraph({ Title = "Target", Content = "No target in view" })
	Ui.targetLabel = targetLabel

	aimTab:CreateSection("Silent aim")
	addToggle(aimTab, "Silent aim", "silentAim")
	addDropdown(aimTab, "Aim part", "silentPart", AIM_PARTS)
	addSlider(aimTab, "FOV", "silentFov", 5, 180, 1, "deg")
	addToggle(aimTab, "Smart targeting", "smartTarget")
	addSlider(aimTab, "Hit chance", "hitChance", 0, 100, 1, "%")
	addToggle(aimTab, "Wall check", "wallCheck")
	addToggle(aimTab, "Skip spawn shield", "skipShield")
	addToggle(aimTab, "Highlight target", "highlight")
	aimTab:CreateColorPicker({
		Name = "Highlight colour",
		Flag = "tw_highlightColor",
		Color = highlightColor,
		Callback = function(color)
			highlightColor = color
			if Aim.target and Settings.highlight then
				setHighlight(Aim.target)
			end
		end,
	})
	aimTab:CreateParagraph({
		Title = "Detectable: silent aim",
		Content = "Low risk. Works as soon as the toggle is on, no aim key needed. The server sees a normal shot aimed at your target; a strict aim-angle check or a watching player can tell. Keep Hit chance under 100% to look human. Smart targeting picks the closest enemy in view and puts enemies shooting at you first.",
	})

	aimTab:CreateSection("Aimbot")
	addToggle(aimTab, "Aimbot", "aimbot")
	addDropdown(aimTab, "Activation", "aimMode", { "Hold", "Toggle" }, function()
		Aim.latched = false
	end)
	addDropdown(aimTab, "Aim part", "aimPart", AIM_PARTS)
	addSlider(aimTab, "FOV", "aimbotFov", 5, 180, 1, "deg")
	addToggle(aimTab, "Wall check", "aimbotWallCheck")
	addSlider(aimTab, "Smoothing", "smooth", 0, 0.95, 0.05, "")
	aimTab:CreateParagraph({
		Title = "Detectable: aimbot",
		Content = "Medium risk. Moves your camera and turns your character, so other players can see it. Smoothing above 0.35 looks more natural.",
	})

	aimTab:CreateSection("Triggerbot")
	addToggle(aimTab, "Triggerbot", "triggerbot")
	addToggle(aimTab, "Use silent aim target", "triggerUsesSilent")
	addSlider(aimTab, "Crosshair radius", "triggerRadius", 2, 60, 1, "px")
	aimTab:CreateParagraph({
		Title = "Detectable: triggerbot",
		Content = "Medium risk. Fires the moment a target is in range, so very fast or perfectly timed shots can look suspicious. Works without the aim key.",
	})

	local espTab = window:CreateTab("ESP", 0)
	espTab:CreateSection("ESP")
	addToggle(espTab, "ESP", "esp")
	addToggle(espTab, "Team check", "espTeamCheck")
	addToggle(espTab, "Box", "espBox")
	addToggle(espTab, "Health bar", "espHealth")
	addToggle(espTab, "Name", "espName")
	addToggle(espTab, "Distance", "espDistance")
	addToggle(espTab, "Tracer", "espTracer")
	addSlider(espTab, "Max distance", "espMaxDistance", 50, 2000, 25, " studs")
	espTab:CreateColorPicker({
		Name = "ESP colour",
		Flag = "tw_espColor",
		Color = espColor,
		Callback = function(color)
			espColor = color
		end,
	})
	espTab:CreateParagraph({
		Title = "Detectable: ESP",
		Content = "Low risk. Draws only on your screen, so the server cannot see it; a player watching your screen can. Team check shows enemies only.",
	})

	local gunsTab = window:CreateTab("Guns", 0)
	gunsTab:CreateSection("Guns")
	addToggle(gunsTab, "No spread", "noSpread")
	gunsTab:CreateParagraph({
		Title = "Detectable: no spread",
		Content = "Low risk. Moves each shot's target so the game's own spread lands where you aimed. A strict aim check can notice.",
	})
	addToggle(gunsTab, "Full auto", "fullAuto")
	addToggle(gunsTab, "Auto reload", "autoReload")
	addToggle(gunsTab, "Clean scope", "cleanScope")
	addToggle(gunsTab, "Scope zoom", "scopeZoom")
	addSlider(gunsTab, "Zoomed FOV", "zoomFov", 10, 90, 1, "deg")
	gunsTab:CreateParagraph({
		Title = "Detectable: guns",
		Content = "Full auto and auto reload use the game's own limits. Clean scope and Scope zoom change only your screen, so the server cannot see them.",
	})

	local meleeTab = window:CreateTab("Melee", 0)
	meleeTab:CreateSection("Knife")
	addToggle(meleeTab, "Knife reach", "knifeReach")
	meleeTab:CreateParagraph({
		Title = "Detectable: knife reach",
		Content = "Medium risk. Sends the hit for your locked target up to 10 studs away when the aim key is held. The server enforces that 10 stud limit.",
	})
	addToggle(meleeTab, "Knife aura", "knifeAura")
	meleeTab:CreateParagraph({
		Title = "Detectable: knife aura",
		Content = "Medium risk. Swings every 0.62 s when an enemy is within 10 studs. The normal hit box reaches about 4.5 studs, so it can look suspicious.",
	})
	addToggle(meleeTab, "Knife throw aim", "knifeAim")
	meleeTab:CreateSection("Grenade")
	addToggle(meleeTab, "Grenade aimbot", "grenadeAim")
	meleeTab:CreateParagraph({
		Title = "Detectable: throws",
		Content = "Medium risk. Knife throw aim moves the release point to your target. Grenade aimbot solves the throw arc (speed 83, lift 28). Hold the aim key while throwing.",
	})

	local tunnelsTab = window:CreateTab("Tunnels", 0)
	tunnelsTab:CreateSection("Digging and building")
	addToggle(tunnelsTab, "Auto dig", "autoDig")
	addToggle(tunnelsTab, "Quick dig", "quickDig")
	addToggle(tunnelsTab, "Insta build", "instaBuild")
	tunnelsTab:CreateParagraph({
		Title = "Detectable: digging and building",
		Content = "Auto dig repeats the shovel's own dig loop every 2 s while equipped, so low risk. Quick dig sends the shovel's DigRequest directly 20 times a second (the normal loop is 10), so a dig-rate check could notice. Insta build sends the hammer's BuildAction the moment the last piece finishes, without clicking; the server still decides how long each piece takes.",
	})
	tunnelsTab:CreateSection("Tunnel bore")
	addToggle(tunnelsTab, "Tunnel bore", "bore")
	addDropdown(tunnelsTab, "Bore direction", "boreDirection", BORE_DIRECTIONS)
	tunnelsTab:CreateParagraph({
		Title = "Detectable: tunnel bore",
		Content = "Tunnel bore moves at 26 studs/s and turns your camera, so a speed check can notice.",
	})

	local playerTab = window:CreateTab("Player", 0)
	playerTab:CreateSection("Flight")
	addToggle(playerTab, "Fly", "fly")
	addSlider(playerTab, "Fly speed", "flySpeed", 10, 150, 5, " studs/s")
	playerTab:CreateParagraph({
		Title = "Detectable: fly",
		Content = "Low risk. Uses a physics mover like the game's own flight: WASD to move, Space to rise, Left Ctrl to sink. The speed guard is switched off for you, so keep the speed normal (under about 100) to avoid looking suspicious.",
	})
	playerTab:CreateSection("Invisibility")
	addToggle(playerTab, "Invisible", "invisible")
	playerTab:CreateParagraph({
		Title = "Detectable: invisible",
		Content = "Low risk. Makes your body, clothes and tool see-through and hides your name tag. Nothing is sent to the server. If other players still see you, the hide is only on your screen.",
	})
	playerTab:CreateSection("Walk speed")
	addToggle(playerTab, "Speed glitch", "speedGlitch")
	addSlider(playerTab, "Walk speed", "walkSpeed", 16, 150, 1, " studs/s")
	playerTab:CreateParagraph({
		Title = "Detectable: speed glitch",
		Content = "Medium risk. The game resets your speed to 16 from its saved value, so this changes that saved value as well. You walk at the slider speed without being snapped back; a server-side speed check or a watching player can still tell.",
	})
	playerTab:CreateSection("Lighting")
	addToggle(playerTab, "Fullbright", "fullbright")
	playerTab:CreateParagraph({
		Title = "Detectable: fullbright",
		Content = "No risk. Changes only your own Lighting settings (bright white ambient light, noon, no shadows or fog). The server cannot see it.",
	})

	local optionsTab = window:CreateTab("Options", 0)
	optionsTab:CreateSection("Keys")
	addKeybind(optionsTab, "Aim key", "aimKey", function()
		Aim.held = false
		Aim.latched = false
	end)
	addKeybind(optionsTab, "Menu key", "bind")
	optionsTab:CreateParagraph({
		Title = "Keys",
		Content = "The aim key covers aimbot, knife reach, knife throw aim and grenade aimbot. Silent aim, the trigger and knife aura work without it. A new Menu key works right away; the old one keeps working until you rerun the script.",
	})
	optionsTab:CreateSection("Script")
	optionsTab:CreateButton({
		Name = "Unload script",
		Callback = function()
			unload()
		end,
	})
	optionsTab:CreateParagraph({
		Title = "Unloading",
		Content = "Puts the camera, hook, FOV circle and window back the way they were.",
	})
	optionsTab:CreateSection("About")
	optionsTab:CreateParagraph({
		Title = "Made by Aetos AI",
		Content = "https://aetosai.app/",
	})
end

local function syncUiSettings()
	local rayfield = Ui.rayfield
	local flags = rayfield and rayfield.Flags
	if typeof(flags) ~= "table" then
		return
	end
	for _, item in ipairs(Ui.tracked) do
		local element = flags[item.flag]
		if element then
			local value = element.CurrentValue
			if typeof(value) == "boolean" and Settings[item.key] ~= value then
				Settings[item.key] = value
				if item.key == "fullAuto" and value == false then
					releaseFullAuto(true)
				elseif item.key == "aimMode" then
					Aim.latched = false
				end
				silentNote(string.format("ui sync %s=%s", tostring(item.key), tostring(value)))
				saveSettings()
			end
		end
	end
end

local function refreshStatus()
	local label = Ui.targetLabel
	if not label then
		return
	end
	local text
	if Aim.target and Aim.part then
		local camera = Workspace.CurrentCamera
		local distance = camera and math.floor((Aim.part.Position - camera.CFrame.Position).Magnitude + 0.5) or 0
		text = string.format("%s - %s, %d studs", Aim.target.name, Aim.part.Name, distance)
	else
		text = "No target in view"
	end
	if text ~= Ui.lastTargetText then
		Ui.lastTargetText = text
		local ok = pcall(function()
			label:Set({ Title = "Target", Content = text })
		end)
		if not ok then
			Ui.targetLabel = nil
		end
	end
end

-- Input

local function onInputBegan(input, processed)
	if input.KeyCode == Settings.aimKey then
		if UserInputService:GetFocusedTextBox() then
			return
		end
		Aim.held = true
		if Settings.aimMode == "Toggle" then
			Aim.latched = not Aim.latched
		end
		silentNote(string.format("aim key down mode=%s latched=%s", tostring(Settings.aimMode), tostring(Aim.latched)))
		return
	end
	if processed then
		return
	end
	if input.KeyCode == Settings.bind and Settings.bind ~= rayfieldBind then
		local rayfield = Ui.rayfield
		if rayfield then
			pcall(function()
				rayfield:SetVisibility(not rayfield:IsVisible())
			end)
		end
	end
end

local function onInputEnded(input)
	if input.KeyCode == Settings.aimKey then
		Aim.held = false
	end
end

-- Start and stop

unload = function()
	pcall(saveSettings)
	pcall(releaseFullAuto, true)
	pcall(releaseAutoDig)
	pcall(resetPlayerFeatures)
	untrackAll()
	pcall(function()
		RunService:UnbindFromRenderStep("TunnelWarRender")
		RunService:UnbindFromRenderStep("TunnelWarCrawlViewModelFix")
	end)
	removeHook()
	pcall(restoreShotPattern)
	pcall(Aim.clear)
	pcall(Render.reset)
	pcall(clearDrawings)
	if Ui.promoConnection then
		pcall(function()
			Ui.promoConnection:Disconnect()
		end)
		Ui.promoConnection = nil
	end
	if Ui.promo then
		pcall(function()
			Ui.promo:Destroy()
		end)
		Ui.promo = nil
	end
	if Ui.rayfield then
		pcall(function()
			Ui.rayfield:Destroy()
		end)
		Ui.rayfield = nil
	end
	Ui.window = nil
	Ui.targetLabel = nil
	Ui.lastTargetText = nil
	Render.ownGui = nil
	if env.TunnelWar and env.TunnelWar.unload == unload then
		env.TunnelWar = nil
	end
end

local function boot()
	loadSettings()
	buildUi()
	local rayfield = Ui.rayfield
	if rayfield then
		pcall(function()
			rayfield:SetVisibility(false)
		end)
		showPromo(function()
			local current = Ui.rayfield
			if current then
				pcall(function()
					current:SetVisibility(true)
				end)
			end
		end)
	end
	installHook()
	patchShotPattern()
	track(UserInputService.InputBegan:Connect(onInputBegan))
	track(UserInputService.InputEnded:Connect(onInputEnded))
	track(RunService.Heartbeat:Connect(function(dt)
		syncUiSettings()
		tickFeatures(dt)
	end))
	RunService:BindToRenderStep("TunnelWarRender", Enum.RenderPriority.Camera.Value + 20, function(dt)
		syncUiSettings()
		Render.step(dt)
		tickDrawings()
		if now() >= Ui.nextStatus then
			Ui.nextStatus = now() + 0.25
			refreshStatus()
		end
	end)
	RunService:BindToRenderStep("TunnelWarCrawlViewModelFix", 3001, function()
		if crawlViewModelStep then
			crawlViewModelStep()
		end
	end)
	env.TunnelWar = { unload = unload, version = "1.0" }
	toast("Loaded. " .. Settings.bind.Name .. " opens the panel.")
end

boot()
