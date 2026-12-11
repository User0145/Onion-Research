local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local QuestRequest = Remotes:WaitForChild("QuestRequest")
local CommF = Remotes:FindFirstChild("CommF_")
-- UI library: download it from GitHub (loadstring needs the source, so HttpGet first);
-- if the download fails, fall back to LARPUI.lua in the executor workspace folder
local LARPUI_URL = "https://raw.githubusercontent.com/User0145/Onion-Research/refs/heads/main/LARPUI.lua"
local Library
do
	local ok, source = pcall(game.HttpGet, game, LARPUI_URL)
	local loader = ok and type(source) == "string" and loadstring(source)
	if not loader and typeof(readfile) == "function" and (typeof(isfile) ~= "function" or isfile("LARPUI.lua")) then
		loader = loadstring(readfile("LARPUI.lua"))
	end
	assert(loader, "LARPUI couldn't be loaded from GitHub or LARPUI.lua")
	Library = loader()
end

--------------------------------------------------------------------------------
-- Shared movement
--------------------------------------------------------------------------------
local Settings = { Mode = "Instant", Speed = 300, Height = 5 }
local currentTween
local pinCF -- while set, the character is held at this CFrame every frame

local function getRoot()
	local char = LocalPlayer.Character
	return char and char:FindFirstChild("HumanoidRootPart"), char
end

local function getHumanoid()
	local char = LocalPlayer.Character
	return char and char:FindFirstChildOfClass("Humanoid")
end

-- Moves the character to cf using the selected mode; yields until arrived
local function travel(cf)
	local root = getRoot()
	if not root then
		return false
	end
	pcall(function()
		LocalPlayer:RequestStreamAroundAsync(cf.Position)
	end)
	local distance = (root.Position - cf.Position).Magnitude
	if Settings.Mode == "Tween" and distance > 50 then
		currentTween = TweenService:Create(root, TweenInfo.new(distance / Settings.Speed, Enum.EasingStyle.Linear), { CFrame = cf })
		local hold = RunService.Heartbeat:Connect(function()
			root.AssemblyLinearVelocity = Vector3.zero
		end)
		currentTween:Play()
		currentTween.Completed:Wait()
		hold:Disconnect()
		currentTween = nil
	else
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = cf
	end
	return true
end

-- Each swing makes the game's CombatClient turn the character upright toward the
-- mouse on RenderStepped for 4 s (startPCLookMouse, CombatClient.lua:472). With fast
-- attack that never ends, so the farm pose (lying flat above/below the mob) was lost
-- and the legs hung down into the mob's reach. Re-apply the pin on every step:
-- after rendering (RenderPriority.Last), before physics (Stepped) and after it
-- (Heartbeat), so physics and replication always see our pose, not the game's turn.
local function applyPin()
	if not pinCF then
		return
	end
	local root = getRoot()
	if root then
		root.CFrame = pinCF
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end
end
RunService:BindToRenderStep("FFF_Pin", Enum.RenderPriority.Last.Value, applyPin)
RunService.Stepped:Connect(applyPin)
RunService.Heartbeat:Connect(applyPin)

--------------------------------------------------------------------------------
-- Island teleport
--------------------------------------------------------------------------------
-- Display name -> model name under workspace.Map
local Islands = {
	{ "Starter (Windmill)", "Windmill" },
	{ "Marine Start", "MarineStart" },
	{ "Jungle", "Jungle" },
	{ "Pirate Village", "Pirate" },
	{ "Desert", "Desert" },
	{ "Middle Town", "Town" },
	{ "Frozen Village", "Ice" },
	{ "Marine Fortress", "MarineBase" },
	{ "Colosseum", "Colosseum" },
	{ "Prison", "Prison" },
	{ "Magma Village", "Magma" },
	{ "Underwater City", "Fishmen" },
	{ "Fountain City", "Fountain" },
	{ "Skylands", "Sky" },
	{ "Sky Area 1", "SkyArea1" },
	{ "Sky Area 2", "SkyArea2" },
	{ "Mob Boss", "MobBoss" },
	{ "Teleport Spawn", "TeleportSpawn" },
}

local IslandNames, IslandModel = {}, {}
for _, v in ipairs(Islands) do
	table.insert(IslandNames, v[1])
	IslandModel[v[1]] = v[2]
end

-- Finds the ground under a position so we don't land inside the island
local function groundAt(pos, char)
	pcall(function()
		LocalPlayer:RequestStreamAroundAsync(pos)
	end)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	local hit = workspace:Raycast(pos + Vector3.new(0, 500, 0), Vector3.new(0, -1000, 0), params)
	return (hit and hit.Position or pos) + Vector3.new(0, Settings.Height, 0)
end

local function teleportTo(pos, label)
	local root, char = getRoot()
	if not root then
		return Library:Notify("Teleport", "Character not loaded", 3)
	end
	travel(CFrame.new(groundAt(pos, char)))
	Library:Notify("Teleport", "Arrived at " .. label, 3)
end

local function teleportIsland(name)
	local map = workspace:FindFirstChild("Map")
	local model = map and map:FindFirstChild(IslandModel[name] or "")
	if not model then
		return Library:Notify("Teleport", name .. " not found in workspace.Map", 3)
	end
	teleportTo(model:GetPivot().Position, name)
end

-- Gateway door spots: workspace._WorldOrigin.DoorTeleport.<Pirates/Marines>
local function doorFolder()
	local origin = workspace:FindFirstChild("_WorldOrigin")
	local doors = origin and origin:FindFirstChild("DoorTeleport")
	local team = LocalPlayer.Team
	return doors and team and doors:FindFirstChild(team.Name)
end

local function doorNames()
	local names, folder = {}, doorFolder()
	if folder then
		for _, v in ipairs(folder:GetChildren()) do
			if v:FindFirstChildWhichIsA("BasePart", true) then
				table.insert(names, v.Name)
			end
		end
		table.sort(names)
	end
	return #names > 0 and names or { "None (pick a team)" }
end

local function teleportDoor(name)
	local folder = doorFolder()
	local door = folder and folder:FindFirstChild(name)
	local part = door and door:FindFirstChildWhichIsA("BasePart", true)
	if not part then
		return Library:Notify("Teleport", "Door not found: " .. tostring(name), 3)
	end
	teleportTo(part.Position, name)
end

--------------------------------------------------------------------------------
-- Level + quest tracking
--------------------------------------------------------------------------------
local cachedLevel, lastStatsRequest = 0, 0
local lastStats -- latest table from CommF_ "RequestStats" / StatsChanged

local function valueOf(parent, name)
	local obj = parent and parent:FindFirstChild(name)
	return obj and obj:IsA("ValueBase") and tonumber(obj.Value) or nil
end

local function getLevel()
	local level = valueOf(LocalPlayer, "Level")
		or valueOf(LocalPlayer:FindFirstChild("Data"), "Level")
		or valueOf(LocalPlayer:FindFirstChild("leaderstats"), "Level")
	if level then
		return level
	end
	if CommF and os.clock() - lastStatsRequest > 10 then
		lastStatsRequest = os.clock()
		local ok, stats = pcall(CommF.InvokeServer, CommF, "RequestStats")
		if ok and type(stats) == "table" and tonumber(stats.Level) then
			cachedLevel, lastStats = tonumber(stats.Level), stats
		end
	end
	return cachedLevel
end

local function requestStats()
	if not CommF then
		return lastStats
	end
	local ok, stats = pcall(CommF.InvokeServer, CommF, "RequestStats")
	if ok and type(stats) == "table" and type(stats.Stats) == "table" then
		lastStats = stats
		cachedLevel = tonumber(stats.Level) or cachedLevel
	end
	return lastStats
end

local statsChanged = Remotes:FindFirstChild("StatsChanged")
if statsChanged then
	statsChanged.OnClientEvent:Connect(function(stats)
		if type(stats) == "table" and tonumber(stats.Level) then
			cachedLevel, lastStats = tonumber(stats.Level), stats
		end
	end)
end

local QuestState = { Active = false, Mob = nil }

local function questUIVisible()
	local main = LocalPlayer.PlayerGui:FindFirstChild("Main")
	local quest = main and main:FindFirstChild("Quest")
	return quest and quest.Visible or false
end
QuestState.Active = questUIVisible()

Remotes:WaitForChild("QuestEvent").OnClientEvent:Connect(function(kind, data)
	kind = tostring(kind)
	if kind:find("Start") or kind:find("Update") then
		QuestState.Active = true
		if type(data) == "table" and data.Mob then
			QuestState.Mob = tostring(data.Mob)
		end
	elseif kind:find("Complete") or kind:find("Abandon") or kind:find("Cancel") then
		QuestState.Active = false
		QuestState.Mob = nil
	end
end)

-- Flat list of quests: { Table, Number, Level, Mob, Count, Name }
local QuestList = {}
do
	-- The quest NPCs (DialoguesList) and the server use Modules.Quests. QuestData is an
	-- old copy with tables the server doesn't know (e.g. PrisonerQuest Lv. 190), so it is
	-- only used if Modules.Quests can't be loaded.
	local sources, seen = {}, {}
	pcall(function()
		table.insert(sources, require(ReplicatedStorage.Modules.Quests))
	end)
	if #sources == 0 then
		pcall(function()
			table.insert(sources, require(ReplicatedStorage.QuestData))
		end)
	end
	for _, src in ipairs(sources) do
		for tableName, entries in pairs(src) do
			if not seen[tableName] and type(entries) == "table" then
				seen[tableName] = true
				for number, q in ipairs(entries) do
					if type(q) == "table" and type(q.Task) == "table" and not q.MeetsRequirements then
						local mob, count = next(q.Task)
						if type(mob) == "string" and type(count) == "number" then
							table.insert(QuestList, {
								Table = tableName,
								Number = number,
								Level = q.LevelReq or 0,
								Mob = mob,
								Count = count,
								Name = q.Name or mob,
							})
						end
					end
				end
			end
		end
	end
	-- sorted by level so the quest picker dropdown reads low -> high
	table.sort(QuestList, function(a, b)
		if a.Level ~= b.Level then
			return a.Level < b.Level
		end
		if a.Table ~= b.Table then
			return a.Table < b.Table
		end
		return a.Number < b.Number
	end)
	for _, q in ipairs(QuestList) do
		q.Label = ("Lv. %d | %s x%d (%s #%d)"):format(q.Level, q.Mob, q.Count, q.Table, q.Number)
	end
end

local function questLabels()
	local labels = {}
	for _, q in ipairs(QuestList) do
		table.insert(labels, q.Label)
	end
	if #labels == 0 then
		labels[1] = "None"
	end
	return labels
end

local function questByLabel(label)
	for _, q in ipairs(QuestList) do
		if q.Label == label then
			return q
		end
	end
end

local function enemiesFolder()
	return workspace:FindFirstChild("Enemies")
end

-- Spawn markers in workspace._WorldOrigin.EnemySpawns are named "Mob [Lv. X]"
local function spawnsFor(mob)
	local origin = workspace:FindFirstChild("_WorldOrigin")
	local spawns = origin and origin:FindFirstChild("EnemySpawns")
	local found = {}
	if spawns then
		for _, part in ipairs(spawns:GetChildren()) do
			if part:IsA("BasePart") and (part.Name == mob or part.Name:sub(1, #mob + 2) == mob .. " [") then
				table.insert(found, part)
			end
		end
	end
	return found
end

local function mobExists(mob)
	local enemies = enemiesFolder()
	return (enemies and enemies:FindFirstChild(mob)) or #spawnsFor(mob) > 0
end

--------------------------------------------------------------------------------
-- Auto farm
--------------------------------------------------------------------------------
local Farm = {
	Enabled = false,
	SkipBosses = true,
	QuestMode = "Auto (Highest Level)", -- or "Selected Quest"
	SelectedQuest = nil, -- a QuestList entry's Label
	Weapon = "Combat",
	Height = 6,
	AutoHeight = true,
	Pose = "Above (face down)", -- or "Below (face up)" / "Behind (angled)"
	MaxReach = 8, -- auto height never goes above this (punch hitbox reach)
	Back = 3,
	AttackDelay = 0.15,
	Bring = true, -- gather mobs by pulling aggro
	BringRadius = 250,
	PullEvery = 8,
	PullMax = 6,
	PullTime = 0.3,
	MultiHit = true,
	HitRange = 60,
}
Farm.Freeze = true -- lock the character in place (no physics, no animations moving it)
-- Auto Saber state (logic further down); declared here so noclip/freeze/fast attack see it
local Saber = { Enabled = false, HoldItem = false, SickDone = false }
local God = {
	Enabled = false,
	Threshold = 35, -- retreat below this HP %
	Ken = true, -- keep Observation (Ken) on: the server drops hits on KenActive players
	SafeHeight = true, -- hover out of melee reach, damage goes through Multi Hit
	Height = 20,
}
-- Fast attack settings (logic further down); declared here so the farm loop can see it
local FastAttack = {
	Enabled = false,
	Mode = "Equip Swap", -- or "Direct Remote"
	Delay = 0.5, -- time from one swing to the next (0.5 = 2 swings/s)
	Burst = 1, -- Direct Remote only: fires per weapon per tick
	Weapons = { "Combat", "Katana" },
	SimulateClick = false,
	Swings = 0,
}
local statusLabel, questLabel, bringLabel

local function setStatus(text)
	if statusLabel then
		statusLabel:Set("Status: " .. text)
	end
end

local function pickQuest(level)
	if Farm.QuestMode == "Selected Quest" then
		-- the user's choice only: no boss filter / refused skip / fallback to another quest
		local q = questByLabel(Farm.SelectedQuest)
		if not q then
			return nil, "No quest selected"
		end
		if q.Level > level then
			return nil, ("Lv. %d too low for %s (needs %d)"):format(level, q.Mob, q.Level)
		end
		return q
	end
	local best
	for _, q in ipairs(QuestList) do
		local refused = q.RefusedAt and os.clock() - q.RefusedAt < 120
		if q.Level <= level and not refused and not (Farm.SkipBosses and q.Count == 1) and mobExists(q.Mob) then
			if not best or q.Level > best.Level then
				best = q
			end
		end
	end
	return best
end

local function findMob(name)
	local enemies, root = enemiesFolder(), getRoot()
	local best, bestDist
	for _, m in ipairs(enemies and enemies:GetChildren() or {}) do
		if m.Name == name then
			local hum, mroot = m:FindFirstChildOfClass("Humanoid"), m:FindFirstChild("HumanoidRootPart")
			if hum and mroot and hum.Health > 0 then
				local d = root and (mroot.Position - root.Position).Magnitude or 0
				if not best or d < bestDist then
					best, bestDist = m, d
				end
			end
		end
	end
	return best
end

local function weaponNames()
	local names = {}
	for _, container in ipairs({ LocalPlayer:FindFirstChild("Backpack"), LocalPlayer.Character }) do
		for _, tool in ipairs(container and container:GetChildren() or {}) do
			if tool:IsA("Tool") and not table.find(names, tool.Name) then
				table.insert(names, tool.Name)
			end
		end
	end
	return #names > 0 and names or { "Combat" }
end

local function equipWeapon()
	local char, hum = LocalPlayer.Character, getHumanoid()
	if not hum then
		return nil
	end
	local tool = char:FindFirstChild(Farm.Weapon)
	if tool and tool:IsA("Tool") then
		return tool
	end
	tool = LocalPlayer.Backpack:FindFirstChild(Farm.Weapon)
	if tool then
		hum:EquipTool(tool)
		return tool
	end
end

-- Multi hit: report every nearby mob of the farmed type through the combat framework
-- (ReplicatedStorage.Modules.Net["RE/RegisterAttack"] / ["RE/RegisterHit"])
local Net = ReplicatedStorage:FindFirstChild("Modules") and ReplicatedStorage.Modules:FindFirstChild("Net")
local RegisterAttack = Net and Net:FindFirstChild("RE/RegisterAttack")
local RegisterHit = Net and Net:FindFirstChild("RE/RegisterHit")

local function gameSendHits()
	local genv = typeof(getrenv) == "function" and getrenv()
	local g = genv and rawget(genv, "_G")
	local send = (type(g) == "table" and rawget(g, "SendHitsToServer")) or rawget(_G, "SendHitsToServer")
	return type(send) == "function" and send or nil
end

local function multiHit(name)
	local enemies, root = enemiesFolder(), getRoot()
	if not (RegisterAttack and RegisterHit and enemies and root) then
		return 0
	end
	local hits = {}
	-- reach at least past our hover height (God mode safe height hovers 20+ studs up)
	local range = math.max(Farm.HitRange, (God.Enabled and God.SafeHeight and God.Height or 0) + 15)
	for _, m in ipairs(enemies:GetChildren()) do
		local hum, part = m:FindFirstChildOfClass("Humanoid"), m:FindFirstChild("Head") or m:FindFirstChild("UpperTorso")
		if m.Name == name and hum and part and hum.Health > 0 and (part.Position - root.Position).Magnitude <= range then
			table.insert(hits, { m, part })
		end
	end
	if #hits > 0 then
		RegisterAttack:FireServer(0)
		-- Flags.COMBAT_REMOTE_THREAD is on: the game first sends RegisterHit a one-time
		-- code, then every hit as FireServer(part, hits, nil, code) from its own thread
		-- (CombatUtil.lua:583-598). Hits without that code are ignored, so send through
		-- the game's _G.SendHitsToServer, which adds it. The game's _G is getrenv()._G;
		-- the executor's own _G is a different table.
		local send = gameSendHits()
		if send then
			send(hits[1][2], hits)
		else
			RegisterHit:FireServer(hits[1][2], hits)
		end
	end
	return #hits
end

local combo = 0
local function attack(tool)
	combo = combo % 5 + 1
	local remote = tool:FindFirstChild("Remote")
	if remote and remote:IsA("RemoteEvent") then
		remote:FireServer(combo)
	else
		tool:Activate()
	end
end

-- Gather mobs (server side): mobs are owned by the server, so instead of moving them we
-- fly past each one to pull its aggro, then return to the target and let their AI walk to us.
local lastPull = 0

-- Auto height (safety first), learned per mob type:
--   Hurt   = highest height a mob hit us at -> we never go below Hurt + 2 again
--   Misses = how many 3 s windows the target took no damage -> drop 1 stud each,
--            but only while we've never been hurt, and never more than 3 studs below base
local Tune = { Mob = nil, Height = 6, Hurt = -1, Misses = 0, LastHurt = 0, LastMobHit = 0, Attacking = false }

local function resetTune(mob)
	Tune.Mob, Tune.Height, Tune.Hurt, Tune.Misses = mob, Farm.Height, -1, 0
	Tune.LastHurt, Tune.LastMobHit = 0, os.clock()
end

-- God mode safe height: hover out of every melee reach, Multi Hit does the damage
local function godSafe()
	return God.Enabled and God.SafeHeight
end

local function farmHeight()
	if godSafe() then
		return God.Height
	end
	return Farm.AutoHeight and math.min(Tune.Height, Farm.MaxReach) or Farm.Height
end

-- Where to hover while hitting a mob, always facing the mob's root. The melee hitbox
-- is a ~10x7.5x10 box in front of the HumanoidRootPart, so looking at the mob puts it
-- right into the mob (straight down from above, straight up from below).
local function attackCFrame(mroot)
	local target = mroot.Position
	local offset = Vector3.new(0, farmHeight(), 0)
	local pos
	if Farm.Pose == "Behind (angled)" then
		pos = target + offset - mroot.CFrame.LookVector * Farm.Back
	elseif Farm.Pose == "Below (face up)" then
		pos = target - offset -- underground under the mob (noclip + pin keep us there)
	else
		pos = target + offset
	end
	local dir = target - pos
	if dir.Magnitude < 0.05 then
		return CFrame.new(pos) * (mroot.CFrame - mroot.Position)
	end
	-- looking straight up/down: use the mob's facing as "up" so lookAt stays defined
	local up = Vector3.yAxis
	if math.abs(dir.Unit.Y) > 0.98 then
		local flat = mroot.CFrame.LookVector * Vector3.new(1, 0, 1)
		up = flat.Magnitude > 0.01 and flat.Unit or Vector3.zAxis
	end
	return CFrame.lookAt(pos, target, up)
end

local function updateTune(now)
	if now - Tune.LastHurt < 1 then
		Tune.Hurt = math.max(Tune.Hurt, Tune.Height)
	end
	if now - Tune.LastMobHit > 3 then
		Tune.LastMobHit = now
		Tune.Misses += 1
	end
	local safe = math.max(Farm.Height, Tune.Hurt + 2)
	local floor = Tune.Hurt >= 0 and safe or math.max(1, Farm.Height - 3)
	Tune.Height = math.clamp(math.max(floor, safe - Tune.Misses), 0, Farm.MaxReach)
end

local function watchHealth(char)
	local hum = char:WaitForChild("Humanoid", 10)
	if not hum then
		return
	end
	local last = hum.Health
	hum.HealthChanged:Connect(function(hp)
		if hp < last and Tune.Attacking then
			Tune.LastHurt = os.clock()
		end
		last = hp
	end)
end
if LocalPlayer.Character then
	task.spawn(watchHealth, LocalPlayer.Character)
end
LocalPlayer.CharacterAdded:Connect(watchHealth)

local function aliveMobs(name, center, radius)
	local list, enemies = {}, enemiesFolder()
	for _, m in ipairs(enemies and enemies:GetChildren() or {}) do
		local hum, mroot = m:FindFirstChildOfClass("Humanoid"), m:FindFirstChild("HumanoidRootPart")
		if m.Name == name and hum and mroot and hum.Health > 0 then
			local d = (mroot.Position - center).Magnitude
			if d <= radius then
				table.insert(list, { Model = m, Root = mroot, Dist = d })
			end
		end
	end
	table.sort(list, function(a, b)
		return a.Dist < b.Dist
	end)
	return list
end

local function pullAggro(name, center)
	local pulled = 0
	for _, info in ipairs(aliveMobs(name, center, Farm.BringRadius)) do
		if not Farm.Enabled or pulled >= Farm.PullMax then
			break
		end
		if info.Dist > 15 then
			pinCF = attackCFrame(info.Root)
			local tool = equipWeapon()
			if tool then
				attack(tool)
			end
			task.wait(Farm.PullTime)
			pulled += 1
		end
	end
	return pulled
end

local function lowHealth()
	local hum = getHumanoid()
	return hum and hum.MaxHealth > 0 and hum.Health / hum.MaxHealth * 100 < God.Threshold
end

-- God mode: fly straight up out of reach and wait until health is back
local function retreatIfHurt()
	if not (God.Enabled and lowHealth()) then
		return false
	end
	local root, hum = getRoot(), getHumanoid()
	setStatus("Low HP, retreating")
	pinCF = CFrame.new(root.Position + Vector3.new(0, 200, 0))
	repeat
		task.wait(0.5)
	until not Farm.Enabled or hum.Health <= 0 or hum.Health / hum.MaxHealth >= 0.9
	return true
end

local function farmStep()
	local root, hum = getRoot(), getHumanoid()
	if not root or not hum or hum.Health <= 0 then
		pinCF = nil
		setStatus("Waiting for character")
		return task.wait(1)
	end
	if retreatIfHurt() then
		return
	end

	local level = getLevel()
	local q, why = pickQuest(level)
	if not q then
		setStatus(why or ("No quest for Lv. " .. level))
		return task.wait(2)
	end

	-- holding a quest for another mob than the selected one: drop it and take the selected one
	if Farm.QuestMode == "Selected Quest" and QuestState.Active and QuestState.Mob and QuestState.Mob ~= q.Mob then
		pcall(QuestRequest.InvokeServer, QuestRequest, "AbandonQuest")
		QuestState.Active, QuestState.Mob = false, nil
		setStatus("Switching to selected quest: " .. q.Name)
		return task.wait(0.5)
	end

	if not QuestState.Active then
		local ok, res = pcall(QuestRequest.InvokeServer, QuestRequest, "StartQuest", { Table = q.Table, Number = q.Number })
		if ok and (res == "Accepted" or questUIVisible()) then
			QuestState.Active, QuestState.Mob = true, q.Mob
		else
			-- skip this quest for 2 minutes so the next best one gets picked instead
			-- of retrying the refused one forever
			if res ~= "LevelTooLow" or getLevel() >= q.Level then
				q.RefusedAt = os.clock()
			end
			if Farm.QuestMode == "Selected Quest" then
				setStatus(("Quest refused (%s): %s, retrying"):format(q.Name, tostring(res)))
				return task.wait(3)
			end
			setStatus(("Quest refused (%s): %s, trying another"):format(q.Name, tostring(res)))
			return task.wait(1)
		end
	end

	local mobName = QuestState.Mob or q.Mob
	if questLabel then
		questLabel:Set(("Lv. %d | %s (%s)"):format(level, mobName, q.Table))
	end

	local mob = findMob(mobName)
	if not mob then
		local spawn = spawnsFor(mobName)[1]
		if spawn then
			local wait = CFrame.new(spawn.Position + Vector3.new(0, 30, 0))
			if (root.Position - wait.Position).Magnitude > 60 then
				pinCF = nil
				travel(wait)
			end
			pinCF = wait
		end
		setStatus("Waiting for " .. mobName .. " to spawn")
		return task.wait(0.5)
	end

	local mroot, mhum = mob.HumanoidRootPart, mob:FindFirstChildOfClass("Humanoid")
	local function spot()
		return attackCFrame(mroot)
	end
	if (root.Position - mroot.Position).Magnitude > 60 then
		pinCF = nil
		travel(spot())
	end

	setStatus("Attacking " .. mobName)
	if Tune.Mob ~= mobName then
		resetTune(mobName)
	end
	Tune.LastMobHit = os.clock()
	local started, lastTune, mobHP = os.clock(), os.clock(), mhum.Health
	Tune.Attacking = true
	while Farm.Enabled and mob.Parent and mhum.Health > 0 and os.clock() - started < 60 do
		local now = os.clock()
		if mhum.Health < mobHP then
			Tune.LastMobHit = now
		end
		mobHP = mhum.Health
		if Farm.AutoHeight and not godSafe() and now - lastTune >= 1 then
			lastTune = now
			updateTune(now)
			setStatus(("Attacking %s | height %d%s"):format(mobName, Tune.Height,
				Tune.Hurt + 2 > Farm.MaxReach and " (can't dodge, at max reach)"
					or Tune.Hurt >= 0 and Tune.Misses > 0 and " (safe, hits may miss)" or ""))
		end
		if God.Enabled and lowHealth() then
			break
		end
		if Farm.Bring and os.clock() - lastPull > Farm.PullEvery then
			lastPull = os.clock()
			setStatus("Gathering " .. mobName)
			pullAggro(mobName, mroot.Position)
			setStatus("Attacking " .. mobName)
			Tune.LastMobHit = os.clock() -- time spent pulling isn't a miss
		end
		pinCF = spot()
		if not FastAttack.Enabled then -- fast attack does the swinging (and weapon swaps) itself
			local tool = equipWeapon()
			if tool then
				attack(tool)
			end
		end
		-- at God mode's safe height the swing can't reach, so Multi Hit is forced on
		local useMulti = Farm.MultiHit or godSafe()
		local multi = useMulti and multiHit(mobName) or 0
		if bringLabel then
			bringLabel:Set(("Gathered: %d near | Multi Hit: %s"):format(
				#aliveMobs(mobName, mroot.Position, 15),
				not useMulti and "off" or not RegisterHit and "remote missing"
					or (multi .. " mobs" .. (gameSendHits() and "" or " (no code, may be ignored)"))
			))
		end
		task.wait(Farm.AttackDelay)
	end
	Tune.Attacking = false
end

-- Noclip while farming so the character doesn't get stuck on the map
RunService.Stepped:Connect(function()
	if not (Farm.Enabled or Saber.Enabled) then
		return
	end
	local char = LocalPlayer.Character
	for _, part in ipairs(char and char:GetDescendants() or {}) do
		if part:IsA("BasePart") then
			part.CanCollide = false
		end
	end
end)

-- Freeze: while farming, hold the character completely still. PlatformStand stops the
-- humanoid from walking/falling/turning (and its run animations), a zero BodyVelocity +
-- BodyGyro hold position and facing between frames, and the pin re-applies the exact
-- CFrame every step. The root stays unanchored so the server keeps getting our position.
local FREEZE_NAME = "FFF_Freeze"

local function unfreeze()
	local root = getRoot()
	local hum = getHumanoid()
	if root then
		for _, v in ipairs(root:GetChildren()) do
			if v.Name == FREEZE_NAME then
				v:Destroy()
			end
		end
	end
	if hum then
		hum.PlatformStand = false
	end
end

local function freeze(cf)
	local root, hum = getRoot(), getHumanoid()
	if not (root and hum) then
		return
	end
	hum.PlatformStand = true
	local bv, bg
	for _, v in ipairs(root:GetChildren()) do
		if v.Name == FREEZE_NAME then
			if v:IsA("BodyVelocity") then
				bv = v
			elseif v:IsA("BodyGyro") then
				bg = v
			end
		end
	end
	if not bv then
		bv = Instance.new("BodyVelocity")
		bv.Name = FREEZE_NAME
		bv.MaxForce = Vector3.one * math.huge
		bv.P = 1e5
		bv.Parent = root
	end
	bv.Velocity = Vector3.zero
	if not bg then
		bg = Instance.new("BodyGyro")
		bg.Name = FREEZE_NAME
		bg.MaxTorque = Vector3.one * math.huge
		bg.P = 1e5
		bg.Parent = root
	end
	bg.CFrame = cf
end

RunService.Heartbeat:Connect(function()
	if (Farm.Enabled or Saber.Enabled) and Farm.Freeze and pinCF then
		freeze(pinCF)
	else -- travelling (pin released), farm off or freeze turned off
		local root = getRoot()
		if root and root:FindFirstChild(FREEZE_NAME) then
			unfreeze()
		end
	end
end)

local function setFarm(enabled)
	if enabled and Farm.Enabled then
		return
	end
	Farm.Enabled = enabled
	if enabled then
		task.spawn(function()
			while Farm.Enabled do
				local ok, err = pcall(farmStep)
				if not ok then
					setStatus("Error: " .. tostring(err))
					task.wait(1)
				end
				task.wait()
			end
		end)
	else
		pinCF = nil
		unfreeze()
		if currentTween then
			currentTween:Cancel()
		end
		local root, char = getRoot()
		if root then
			root.CanCollide = true
			root.AssemblyLinearVelocity = Vector3.zero
			root.CFrame = CFrame.new(groundAt(root.Position, char)) -- back on top of the ground (Below pose)
		end
		if bringLabel then
			bringLabel:Set("Gathered: - | Multi Hit: -")
		end
		setStatus("Idle")
	end
end

--------------------------------------------------------------------------------
-- God mode. Damage is decided on the server, so a client can't make itself truly
-- unkillable; this stacks every protection the game allows:
--  1. Ken: Remotes.CommE:FireServer("Ken", true) is what the K key sends
--     (Observation.lua:183). The server only accepts it while the character has the
--     "Ken" tag (Observation haki owned) and then sets the player's KenActive
--     attribute; CombatUtil.lua:1391/1654 skips hits on KenActive players.
--     Re-enabled automatically whenever it drops.
--  2. Safe height: the farm hovers God.Height studs above the mob, out of melee
--     reach, and damages through Multi Hit (RE/RegisterHit doesn't need contact).
--  3. Retreat: below God.Threshold HP, fly 200 studs up until healed to 90%.
--  4. Local death lock: the humanoid can't enter the Dead state client-side.
--------------------------------------------------------------------------------
local CollectionService = game:GetService("CollectionService")
local CommE = Remotes:FindFirstChild("CommE")
local godLabel
local lastKen = 0

local function kenStatus()
	local char = LocalPlayer.Character
	if not CommE then
		return "CommE missing"
	elseif not (char and CollectionService:HasTag(char, "Ken")) then
		return "not owned (buy Observation haki)"
	elseif LocalPlayer:GetAttribute("KenActive") then
		return "on (" .. tostring(LocalPlayer:GetAttribute("KenDodgesLeft") or "?") .. " dodges)"
	end
	return "off"
end

local function keepKen()
	local char = LocalPlayer.Character
	if not (God.Ken and CommE and char and CollectionService:HasTag(char, "Ken")) then
		return
	end
	if not LocalPlayer:GetAttribute("KenActive") and os.clock() - lastKen > 2 then
		lastKen = os.clock()
		CommE:FireServer("Ken", true)
	end
end

local function applyGod(char)
	local hum = char and char:WaitForChild("Humanoid", 10)
	if hum then
		hum:SetStateEnabled(Enum.HumanoidStateType.Dead, not God.Enabled)
		hum.BreakJointsOnDeath = not God.Enabled
	end
end

local godLoop = false
local function setGod(enabled)
	God.Enabled = enabled
	task.spawn(applyGod, LocalPlayer.Character)
	if not enabled or godLoop then
		if not enabled and godLabel then
			godLabel:Set("Protection: off")
		end
		return
	end
	godLoop = true
	task.spawn(function()
		while God.Enabled do
			pcall(keepKen)
			if godLabel then
				godLabel:Set(("Ken: %s | Height: %s"):format(kenStatus(),
					God.SafeHeight and (God.Height .. " (safe)") or "normal"))
			end
			task.wait(0.5)
		end
		godLoop = false
	end)
end
LocalPlayer.CharacterAdded:Connect(function(char)
	pinCF = nil
	if God.Enabled then
		applyGod(char)
	end
end)

--------------------------------------------------------------------------------
-- Fast attack. How the game swings (Backpack/CombatClient.lua, one copy per weapon):
--   tool.Activated -> canClickAttack() -> plays the animation and fires
--   tool.Remote:FireServer(comboStep) with comboStep 1..5, then locks further
--   clicks (u94 = false) for 0.3s (0.2s after the 5th hit).
--   tool.Equipped sets u94 = true again, so the lock is cleared on every equip.
-- "Equip Swap" mode uses that: for each weapon, (re)equip it to clear the lock,
-- then tool:Activate() so the game's own client does a real swing. With a single
-- weapon it unequips + re-equips the same one each time.
-- "Direct Remote" mode skips the client and fires tool.Remote itself.
--------------------------------------------------------------------------------
local fastLabel
local fastCombo = {} -- per weapon combo step, 1..5 like the game's client

-- "Simulate Click" used to send fake mouse presses through VirtualInputManager,
-- which held the real mouse button down at (500, 500) and blocked your own clicks.
-- Instead, run the tool's Activated handlers (the CombatClient swing) directly:
-- no input is sent, so the mouse and UI keep working.
local function simulateClick(tool)
	if typeof(firesignal) == "function" then
		pcall(firesignal, tool.Activated)
	elseif typeof(getconnections) == "function" then
		for _, conn in ipairs(getconnections(tool.Activated)) do
			pcall(function()
				conn:Fire()
			end)
		end
	end
end

local function findTool(name)
	local char, backpack = LocalPlayer.Character, LocalPlayer:FindFirstChild("Backpack")
	local tool = (char and char:FindFirstChild(name)) or (backpack and backpack:FindFirstChild(name))
	return tool and tool:IsA("Tool") and tool or nil
end

local function fireRemote(tool, remote)
	local step = (fastCombo[tool.Name] or 0) % 5 + 1
	fastCombo[tool.Name] = step
	remote:FireServer(step)
	FastAttack.Swings += 1
end

-- Equip Swap: (re)equip -> wait -> Activate, exactly like a real click
local function swapSwing(hum, tool)
	if tool.Parent == LocalPlayer.Character then
		hum:UnequipTools() -- re-equipping is what clears the swing lock
	end
	hum:EquipTool(tool)
	task.wait() -- one frame is enough for Equipped to fire and clear the lock
	if tool.Parent ~= LocalPlayer.Character then
		return
	end
	tool:Activate()
	if FastAttack.SimulateClick then
		simulateClick(tool)
	end
	FastAttack.Swings += 1
end

local function remoteSwing(hum, tool)
	local remote = tool:FindFirstChild("Remote")
	if not (remote and remote:IsA("RemoteEvent")) then
		return swapSwing(hum, tool)
	end
	for _ = 1, FastAttack.Burst do
		fireRemote(tool, remote)
	end
end

local function fastSwing(hum, name)
	local tool = findTool(name)
	if not tool then
		return
	end
	local started = os.clock()
	if FastAttack.Mode == "Direct Remote" then
		remoteSwing(hum, tool)
	else
		swapSwing(hum, tool)
	end
	-- Attack Delay is the full time from one swing to the next (0.1 = 10 swings/s)
	local left = FastAttack.Delay - (os.clock() - started)
	if left > 0 then
		task.wait(left)
	else
		task.wait()
	end
end

local function setFastAttack(enabled)
	if enabled and FastAttack.Enabled then
		return
	end
	FastAttack.Enabled = enabled
	_G.fastattack = enabled
	if not enabled then
		if fastLabel then
			fastLabel:Set("Swings/s: -")
		end
		return
	end
	-- swings per second readout
	task.spawn(function()
		while FastAttack.Enabled do
			FastAttack.Swings = 0
			task.wait(1)
			if fastLabel and FastAttack.Enabled then
				fastLabel:Set("Swings/s: " .. FastAttack.Swings)
			end
		end
	end)
	task.spawn(function()
		while FastAttack.Enabled do
			local hum = getHumanoid()
			-- Auto Saber holding a quest item (Torch / Cup / Relic): don't swap it away
			if hum and hum.Health > 0 and #FastAttack.Weapons > 0 and not Saber.HoldItem then
				for _, name in ipairs(FastAttack.Weapons) do
					if not FastAttack.Enabled then
						break
					end
					pcall(fastSwing, hum, name)
				end
				-- one RegisterHit per tick covers every nearby farmed mob
				if Farm.Enabled and (Farm.MultiHit or godSafe()) and Tune.Attacking and Tune.Mob then
					pcall(multiHit, Tune.Mob)
				end
			end
			task.wait() -- at least one frame so the client doesn't freeze
		end
		-- stopped: leave the first weapon in hand
		local hum, first = getHumanoid(), findTool(FastAttack.Weapons[1] or "")
		if hum and first and first.Parent ~= LocalPlayer.Character then
			pcall(hum.EquipTool, hum, first)
		end
	end)
end

--------------------------------------------------------------------------------
-- Auto Saber. The quest, as the game's own scripts run it (PlayerScripts.QuestPro,
-- DialoguesList.SickMan / RichMan, ShanksPuzzleComplete):
--  1. Jungle.QuestPlates.Plate1..5 -> CommF__("ProQuestProgress", "Plate", "1".."5")
--  2. Jungle.Torch -> "GetTorch", hold the Torch in Desert.Burn.Fire 5 s -> "DestroyTorch"
--  3. Desert.Cup -> "GetCup", touch Ice.ParticleDrop.Water -> "FillCup"
--  4. Sick Man: ShankPuzzleRequest:InvokeServer() -> "Success" / "Already"
--  5. Rich Man: RichManRequest:InvokeServer("Talk") -> "NeedKillMobLeader", kill the
--     Mob Leader, talk again -> "Rewarded" (gives the Relic)
--  6. Hold the Relic in Jungle.Final.Invis -> "PlaceRelic"
--  7. Kill the Saber boss that guards the sword, the Saber tool is the reward
-- CommF__("ProQuestProgress") returns { Plates = {["1"]=bool..}, UsedTorch, UsedCup,
-- KilledMob, UsedRelic }, so each tick reads the progress and does the next step.
--------------------------------------------------------------------------------
local CommF__ = Remotes:FindFirstChild("CommF__")
local ShankPuzzleRequest = Remotes:FindFirstChild("ShankPuzzleRequest")
local RichManRequest = Remotes:FindFirstChild("RichManRequest")
Saber.MobLeader = { "Mob Leader" }
Saber.Bosses = { "Saber Expert", "Shanks" } -- name of the final boss (first one found is used)
local saberLabel, saberStepLabel
local farmToggle -- set by the UI, so Auto Saber can switch Auto Farm off

Saber.Last = { Status = "off", SickMan = "not asked yet", RichMan = "not asked yet" }

local function saberStatus(text)
	Saber.Last.Status = text
	if saberLabel then
		saberLabel:Set("Saber: " .. text)
	end
end

local function hasSaber()
	return findTool("Saber") ~= nil
end

local function proProgress()
	if not CommF__ then
		return nil
	end
	local ok, res = pcall(CommF__.InvokeServer, CommF__, "ProQuestProgress")
	return ok and type(res) == "table" and res or nil
end

local function proInvoke(...)
	if not CommF__ then
		return nil
	end
	local ok, res = pcall(CommF__.InvokeServer, CommF__, "ProQuestProgress", ...)
	return ok and res or nil
end

local function positionOf(inst)
	if not inst then
		return nil
	end
	if inst:IsA("BasePart") then
		return inst.Position
	end
	local ok, pivot = pcall(inst.GetPivot, inst)
	return ok and pivot.Position or nil
end

local function mapPart(...)
	local obj = workspace:FindFirstChild("Map")
	for _, name in ipairs({ ... }) do
		obj = obj and obj:FindFirstChild(name)
	end
	return obj
end

-- Moves there (travel mode from the Teleport tab) and holds the spot with the pin
local function goTo(pos, up)
	local cf = CFrame.new(pos + Vector3.new(0, up or 0, 0))
	pinCF = nil
	travel(cf)
	pinCF = cf
	task.wait(0.3)
end

-- NPCs are children of workspace.NPCs named like the dialog ("Sick Man"); match loosely
-- ("SickMan", "sick man") in case the model name differs a little
local function npcModel(name)
	local key = name:lower():gsub("%s", "")
	for _, root in ipairs({ workspace:FindFirstChild("NPCs"), ReplicatedStorage:FindFirstChild("NPCs") }) do
		if root then
			local npc = root:FindFirstChild(name)
			if npc then
				return npc
			end
			for _, child in ipairs(root:GetChildren()) do
				if child.Name:lower():gsub("%s", "") == key then
					return child
				end
			end
		end
	end
end

-- NPCs only stream in near the player and the dump has no map positions, so search the
-- islands one by one: ask the server to stream each one, teleport there if that isn't
-- enough, and remember where the NPC was found for next time
Saber.NpcPos = {}
local function searchNpc(name)
	local npc = npcModel(name)
	if npc then
		return npc
	end
	local known = Saber.NpcPos[name]
	if known then
		goTo(known, 5)
		task.wait(1)
		npc = npcModel(name)
		if npc then
			return npc
		end
	end
	local map = workspace:FindFirstChild("Map")
	for _, island in ipairs(Islands) do
		if not Saber.Enabled then
			return nil
		end
		local pos = positionOf(map and map:FindFirstChild(island[2]))
		if pos then
			saberStatus(("looking for %s at %s"):format(name, island[1]))
			pcall(function()
				LocalPlayer:RequestStreamAroundAsync(pos)
			end)
			npc = npcModel(name)
			if not npc then
				goTo(pos, 20)
				task.wait(1.5)
				npc = npcModel(name)
			end
			if npc then
				return npc
			end
		end
	end
	return nil
end

-- Stands 4 studs in front of the NPC, facing it (not inside its model)
local function goToNpc(name)
	local npc = searchNpc(name)
	if npc then
		Saber.NpcPos[name] = positionOf(npc)
	end
	local ok, pivot = pcall(function()
		return npc:GetPivot()
	end)
	if not ok then
		saberStatus(name .. " not found on any island (stand next to it once, then retry)")
		return false
	end
	local spot = pivot.Position + pivot.LookVector * 4
	pinCF = nil
	travel(CFrame.lookAt(spot, Vector3.new(pivot.X, spot.Y, pivot.Z)))
	pinCF = CFrame.lookAt(spot, Vector3.new(pivot.X, spot.Y, pivot.Z))
	task.wait(0.3)
	return true
end

-- Waits for a quest tool to show up, then holds it (fast attack stays off it)
local function holdItem(name, timeout)
	local tool
	local deadline = os.clock() + (timeout or 6)
	repeat
		tool = findTool(name)
		if not tool then
			task.wait(0.2)
		end
	until tool or os.clock() > deadline or not Saber.Enabled
	local hum = getHumanoid()
	if tool and hum and tool.Parent ~= LocalPlayer.Character then
		Saber.HoldItem = true
		hum:EquipTool(tool)
		task.wait(0.3)
	end
	return tool
end

local function holdTool(tool)
	local hum = getHumanoid()
	if tool and hum and tool.Parent ~= LocalPlayer.Character then
		Saber.HoldItem = true
		hum:EquipTool(tool)
		task.wait(0.3)
	end
	Saber.HoldItem = tool ~= nil
end

-- The cup may be renamed when filled, so match any tool with "cup" in its name
local function cupTool()
	for _, container in ipairs({ LocalPlayer.Character, LocalPlayer:FindFirstChild("Backpack") }) do
		for _, tool in ipairs(container and container:GetChildren() or {}) do
			if tool:IsA("Tool") and tool.Name:lower():find("cup") then
				return tool
			end
		end
	end
end

-- Gets the Desert Cup and fills it at the Frozen Village water again (step 3 redone)
local function refillCup()
	if not cupTool() then
		local cup = mapPart("Desert", "Cup")
		if not cup then
			goTo(positionOf(mapPart("Desert")) or getRoot().Position, 20)
			task.wait(1)
			cup = mapPart("Desert", "Cup")
		end
		if not cup then
			saberStatus("Desert Cup not found")
			return false
		end
		saberStatus("getting a new Cup")
		goTo(positionOf(cup), 2)
		proInvoke("GetCup")
		local deadline = os.clock() + 6
		repeat
			task.wait(0.2)
		until cupTool() or os.clock() > deadline
	end
	local tool = cupTool()
	if not tool then
		saberStatus("couldn't get a Cup")
		return false
	end
	holdTool(tool)
	local water = mapPart("Ice", "ParticleDrop", "Water")
	if not water then
		goTo(positionOf(mapPart("Ice")) or getRoot().Position, 20)
		task.wait(1)
		water = mapPart("Ice", "ParticleDrop", "Water")
	end
	if not water then
		saberStatus("Frozen Village water not found")
		return false
	end
	saberStatus("filling the Cup")
	goTo(positionOf(water), 0)
	task.wait(0.5)
	proInvoke("FillCup")
	task.wait(0.5)
	return true
end

local function findEnemy(names)
	for _, name in ipairs(names) do
		local mob = findMob(name)
		if mob then
			return mob
		end
	end
end

-- Fights a boss with the farm settings (weapon, pose, fast attack, multi hit, protection)
local function killEnemy(names, label, fallbackPos)
	local waitedSince = os.clock()
	while Saber.Enabled do
		local mob = findEnemy(names)
		if not mob then
			if os.clock() - waitedSince > 90 then
				saberStatus(label .. " didn't spawn, trying again later")
				return false
			end
			local spawn
			for _, name in ipairs(names) do
				spawn = spawn or spawnsFor(name)[1]
			end
			local pos = spawn and spawn.Position or fallbackPos
			local root = getRoot()
			if pos and root and (root.Position - pos).Magnitude > 80 then
				goTo(pos, 30)
			end
			saberStatus(("waiting for %s to spawn (%ds)"):format(label, math.floor(os.clock() - waitedSince)))
			task.wait(1)
		else
			local mroot, mhum = mob:FindFirstChild("HumanoidRootPart"), mob:FindFirstChildOfClass("Humanoid")
			local root = getRoot()
			if root and mroot and (root.Position - mroot.Position).Magnitude > 60 then
				pinCF = nil
				travel(attackCFrame(mroot))
			end
			Saber.HoldItem = false
			Tune.Mob, Tune.Attacking = mob.Name, true
			while Saber.Enabled and mob.Parent and mhum and mhum.Health > 0 do
				if God.Enabled and lowHealth() then
					local r = getRoot()
					saberStatus("low HP, retreating")
					pinCF = CFrame.new(r.Position + Vector3.new(0, 200, 0))
					local hum = getHumanoid()
					repeat
						task.wait(0.5)
					until not Saber.Enabled or not hum or hum.Health <= 0 or hum.Health / hum.MaxHealth >= 0.9
				end
				saberStatus(("fighting %s (%d HP)"):format(label, math.floor(mhum.Health)))
				pinCF = attackCFrame(mroot)
				if not FastAttack.Enabled then
					local tool = equipWeapon()
					if tool then
						attack(tool)
					end
				end
				if Farm.MultiHit or godSafe() then
					multiHit(mob.Name)
				end
				task.wait(Farm.AttackDelay)
			end
			Tune.Attacking = false
			if not mob.Parent or not mhum or mhum.Health <= 0 then
				saberStatus(label .. " defeated")
				task.wait(1)
				return true
			end
		end
	end
	return false
end

local function saberStep()
	local hum = getHumanoid()
	if not hum or hum.Health <= 0 then
		pinCF = nil
		saberStatus("waiting for character")
		return task.wait(1)
	end
	if hasSaber() then
		saberStatus("done, you have the Saber!")
		Library:Notify("Auto Saber", "You have the Saber!", 5)
		Saber.Enabled = false
		return
	end
	if not CommF__ then
		saberStatus("CommF__ remote missing")
		return task.wait(3)
	end
	local st = proProgress()
	if not st then
		saberStatus("couldn't read quest progress")
		return task.wait(2)
	end
	local plates = type(st.Plates) == "table" and st.Plates or {}

	-- 1. plates
	for i = 1, 5 do
		local key = tostring(i)
		if plates[key] ~= true then
			if saberStepLabel then
				saberStepLabel:Set("Step 1/7: plates (" .. (i - 1) .. "/5)")
			end
			local plate = mapPart("Jungle", "QuestPlates", "Plate" .. key)
			local button = plate and plate:FindFirstChild("Button", true)
			if not button then
				-- the island streams in once we're near it
				local jungle = positionOf(mapPart("Jungle"))
				if jungle then
					goTo(jungle, 20)
				end
				saberStatus("loading Jungle plates")
				return task.wait(1)
			end
			saberStatus("standing on plate " .. key)
			goTo(button.Position, 3) -- QuestPro fires the plate itself when we stand on it
			task.wait(0.5)
			proInvoke("Plate", key)
			return task.wait(0.5)
		end
	end

	-- 2. torch
	if not st.UsedTorch then
		if saberStepLabel then
			saberStepLabel:Set("Step 2/7: torch")
		end
		if not findTool("Torch") then
			local torch = mapPart("Jungle", "Torch")
			if not torch then
				saberStatus("Torch not found in the Jungle")
				return task.wait(2)
			end
			saberStatus("taking the Torch")
			goTo(positionOf(torch), 2)
			proInvoke("GetTorch")
			holdItem("Torch", 6)
			return
		end
		holdItem("Torch", 1)
		local fire = mapPart("Desert", "Burn", "Fire")
		if not fire then
			goTo(positionOf(mapPart("Desert")) or getRoot().Position, 20)
			saberStatus("loading the Desert fire")
			return task.wait(1)
		end
		saberStatus("burning the Torch (5 s)")
		goTo(positionOf(fire), 0)
		task.wait(5.5)
		proInvoke("DestroyTorch")
		Saber.HoldItem = false
		return task.wait(0.5)
	end

	-- 3. cup
	if not st.UsedCup then
		if saberStepLabel then
			saberStepLabel:Set("Step 3/7: cup")
		end
		if not findTool("Cup") then
			local cup = mapPart("Desert", "Cup")
			if not cup then
				goTo(positionOf(mapPart("Desert")) or getRoot().Position, 20)
				saberStatus("loading the Desert cup")
				return task.wait(1)
			end
			saberStatus("taking the Cup")
			goTo(positionOf(cup), 2)
			proInvoke("GetCup")
			holdItem("Cup", 6)
			return
		end
		holdItem("Cup", 1)
		local water = mapPart("Ice", "ParticleDrop", "Water")
		if not water then
			goTo(positionOf(mapPart("Ice")) or getRoot().Position, 20)
			saberStatus("loading the Frozen Village water")
			return task.wait(1)
		end
		saberStatus("filling the Cup")
		goTo(positionOf(water), 0)
		task.wait(0.5)
		proInvoke("FillCup")
		return task.wait(0.5)
	end

	-- 4 + 5. Sick Man, Rich Man, Mob Leader
	if not st.KilledMob then
		if not Saber.SickDone then
			if saberStepLabel then
				saberStepLabel:Set("Step 4/7: give the Cup to the Sick Man")
			end
			-- Ask first: if he was already helped (earlier run / rejoin) no Cup is needed
			local cup = cupTool()
			if cup then
				holdTool(cup)
			end
			if not goToNpc("Sick Man") then
				return task.wait(2)
			end
			task.wait(0.4)
			local ok, res = pcall(ShankPuzzleRequest.InvokeServer, ShankPuzzleRequest)
			Saber.Last.SickMan = ok and tostring(res) or ("error: " .. tostring(res))
			if ok and (res == "Success" or res == "Already") then
				Saber.SickDone, Saber.SickTries, Saber.HoldItem = true, 0, false
				saberStatus("Sick Man helped")
			else
				-- he only accepts a filled Cup in hand. The server already counts step 3 as
				-- done, so if the Cup was lost (death, rejoin) or never really filled,
				-- fetch and fill a new one here, then ask again
				Saber.SickTries = (Saber.SickTries or 0) + 1
				saberStatus(("Sick Man said %s (try %d)"):format(tostring(res), Saber.SickTries))
				if not cup or Saber.SickTries % 2 == 0 then
					refillCup()
				end
				if Saber.SickTries >= 6 then
					saberStatus("Sick Man keeps refusing (" .. tostring(res) .. "), retrying in 10 s")
					Saber.SickTries = 0
					return task.wait(10)
				end
				return task.wait(1)
			end
		end
		if saberStepLabel then
			saberStepLabel:Set("Step 5/7: Rich Man + Mob Leader")
		end
		if not goToNpc("Rich Man") then
			return task.wait(2)
		end
		local ok, res = pcall(RichManRequest.InvokeServer, RichManRequest, "Talk")
		Saber.Last.RichMan = ok and tostring(res) or ("error: " .. tostring(res))
		res = ok and res or nil
		if res == "NoShankPuzzle2" then
			Saber.SickDone = false -- the Sick Man step didn't count, do it again
			saberStatus("Rich Man wants the Sick Man helped first")
			return task.wait(1)
		elseif res == "NeedKillMobLeader" then
			killEnemy(Saber.MobLeader, "Mob Leader", positionOf(mapPart("MobBoss")))
			return
		end
		saberStatus("Rich Man: " .. tostring(res))
		return task.wait(1)
	end

	-- 6. relic
	if not st.UsedRelic then
		if saberStepLabel then
			saberStepLabel:Set("Step 6/7: place the Relic")
		end
		if not findTool("Relic") then
			if not goToNpc("Rich Man") then
				return task.wait(2)
			end
			saberStatus("collecting the Relic")
			pcall(RichManRequest.InvokeServer, RichManRequest, "Talk")
			if not holdItem("Relic", 6) then
				saberStatus("no Relic received")
				return task.wait(2)
			end
		end
		holdItem("Relic", 1)
		local invis = mapPart("Jungle", "Final", "Invis") or (mapPart("Jungle", "Final") and mapPart("Jungle", "Final"):FindFirstChild("Invis", true))
		if not invis then
			goTo(positionOf(mapPart("Jungle")) or getRoot().Position, 20)
			saberStatus("loading the Relic altar")
			return task.wait(1)
		end
		Saber.AltarPos = positionOf(invis)
		saberStatus("placing the Relic")
		goTo(Saber.AltarPos, 0)
		task.wait(0.5)
		local placed = proInvoke("PlaceRelic")
		Saber.HoldItem = false
		saberStatus(placed and "Relic placed" or "the altar rejected the Relic, retrying")
		return task.wait(1)
	end

	-- 7. final boss
	if saberStepLabel then
		saberStepLabel:Set("Step 7/7: defeat the Saber boss")
	end
	if killEnemy(Saber.Bosses, "Saber boss", Saber.AltarPos or positionOf(mapPart("Jungle"))) then
		holdItem("Saber", 8)
		Saber.HoldItem = false
	end
end

local function setAutoSaber(enabled)
	if enabled and Saber.Enabled then
		return
	end
	Saber.Enabled = enabled
	Saber.HoldItem = false
	if not enabled then
		pinCF = nil
		unfreeze()
		saberStatus("off")
		return
	end
	-- Auto Farm moves the character too; only one of them can drive it
	if Farm.Enabled then
		if farmToggle and farmToggle.Set then
			pcall(farmToggle.Set, farmToggle, false)
		end
		setFarm(false)
		Library:Notify("Auto Saber", "Auto Farm turned off while Auto Saber runs", 4)
	end
	task.spawn(function()
		while Saber.Enabled do
			local ok, err = pcall(saberStep)
			if not ok then
				saberStatus("error: " .. tostring(err))
				task.wait(2)
			end
			task.wait(0.2)
		end
		Saber.HoldItem = false
		pinCF = nil
	end)
end

--------------------------------------------------------------------------------
-- Auto Buso (Armament Haki).
--  Owned:  the server tags the character with CollectionService "Buso"
--          (RigController.lua:309, JuiceWindow.lua:617). That can't be faked: a tag
--          added on the client never reaches the server.
--  Buy:    Remotes.AbilityTeacherRequest:InvokeServer("Buy", "Buso") -> { Status =
--          "Success" / "Already" / "NoMoney" }, costs $25,000 (DialoguesList.lua:1325)
--  Money:  LocalPlayer.Data.SecondData.Beli (UiController_.lua:216)
--  Active: character attribute BusoVisualActive / child HasBuso (AuraVisual.lua). The
--          game turns it on with the J key; the script that sends it isn't in the dump,
--          so the key press is simulated (keyboard only, the mouse isn't touched).
--------------------------------------------------------------------------------
local CollectionServiceB = game:GetService("CollectionService")
local VIM = game:GetService("VirtualInputManager")
local UserInputServiceB = game:GetService("UserInputService")
local AbilityTeacherRequest = Remotes:FindFirstChild("AbilityTeacherRequest")
local BUSO_COST = 25000
local AutoBuso = { Enabled = false, LastBuy = 0, LastPress = 0 }
local busoLabel

local function busoStatus(text)
	if busoLabel then
		busoLabel:Set("Buso: " .. text)
	end
end

local function beli()
	local ok, value = pcall(function()
		return LocalPlayer.Data.SecondData.Beli.Value
	end)
	return ok and tonumber(value) or 0
end

local function ownsBuso(char)
	return char ~= nil and CollectionServiceB:HasTag(char, "Buso")
end

local function busoActive(char)
	return char ~= nil and (char:GetAttribute("BusoVisualActive") == true or char:FindFirstChild("HasBuso") ~= nil)
end

local function pressJ()
	-- don't type a "j" into chat or a text box
	if UserInputServiceB:GetFocusedTextBox() then
		return false
	end
	VIM:SendKeyEvent(true, Enum.KeyCode.J, false, game)
	task.wait(0.05)
	VIM:SendKeyEvent(false, Enum.KeyCode.J, false, game)
	return true
end

local function busoStep()
	local char, hum = LocalPlayer.Character, getHumanoid()
	if not char or not hum or hum.Health <= 0 then
		return busoStatus("waiting for character")
	end
	if not ownsBuso(char) then
		local money = beli()
		if money < BUSO_COST then
			return busoStatus(("not owned, saving up ($%d / $%d)"):format(money, BUSO_COST))
		end
		if not AbilityTeacherRequest then
			return busoStatus("AbilityTeacherRequest remote missing")
		end
		if os.clock() - AutoBuso.LastBuy < 10 then
			return
		end
		AutoBuso.LastBuy = os.clock()
		local ok, res = pcall(AbilityTeacherRequest.InvokeServer, AbilityTeacherRequest, "Buy", "Buso")
		local status = ok and type(res) == "table" and res.Status or tostring(res)
		if status == "Success" or status == "Already" then
			Library:Notify("Auto Buso", "Buso learned!", 4)
			busoStatus("learned, turning on")
		elseif status == "NoMoney" then
			busoStatus("not enough Beli")
		else
			busoStatus("buy refused (" .. tostring(status) .. "), stand near the Ability Teacher")
		end
		return
	end
	if busoActive(char) then
		return busoStatus("on")
	end
	-- off (respawn, water, toggled): press J, at most every 3 s so it doesn't toggle off again
	if os.clock() - AutoBuso.LastPress >= 3 then
		AutoBuso.LastPress = os.clock()
		busoStatus(pressJ() and "turning on (J)" or "waiting (typing in a text box)")
	end
end

local function setAutoBuso(enabled)
	if enabled and AutoBuso.Enabled then
		return
	end
	AutoBuso.Enabled = enabled
	if not enabled then
		return busoStatus("off")
	end
	task.spawn(function()
		while AutoBuso.Enabled do
			local ok, err = pcall(busoStep)
			if not ok then
				busoStatus("error: " .. tostring(err))
			end
			task.wait(1)
		end
	end)
end

--------------------------------------------------------------------------------
-- No camera shake: every shake goes through a CameraShaker class
-- (ReplicatedStorage.Assets.CameraShaker.Main and its copies). Each swing does
-- shaker:Shake(Presets.CombatBump) and every frame shaker:Update() returns the
-- camera offset. Instances look methods up on the class (__index), so replacing
-- the class's Update with "drop all shakes, return no offset" stops all of them.
--------------------------------------------------------------------------------
local NoShake = { Enabled = true, Patched = {} } -- class -> original Update
local shakeLabel

local function isShakerClass(t)
	return type(t) == "table" and type(rawget(t, "Update")) == "function"
		and type(rawget(t, "ShakeOnce")) == "function" and type(rawget(t, "new")) == "function"
end

local function patchShaker(class)
	if NoShake.Patched[class] then
		return
	end
	local original = rawget(class, "Update")
	NoShake.Patched[class] = original
	class.Update = function(self, dt)
		if not NoShake.Enabled then
			return original(self, dt)
		end
		if type(self._camShakeInstances) == "table" then
			table.clear(self._camShakeInstances)
		end
		return CFrame.identity
	end
end

local function findShakers(quick)
	-- the module scripts themselves
	local roots = { ReplicatedStorage, LocalPlayer:FindFirstChild("PlayerScripts") }
	for _, root in ipairs(roots) do
		for _, m in ipairs(root and root:GetDescendants() or {}) do
			if m:IsA("ModuleScript") and m:FindFirstChild("CameraShakeInstance") then
				local ok, class = pcall(require, m)
				if ok and isShakerClass(class) then
					patchShaker(class)
				end
			end
		end
	end
	-- executors whose require() gives a separate copy: patch the game's own copies too
	if not quick and typeof(getgc) == "function" then
		pcall(function()
			for _, v in ipairs(getgc(true)) do
				if isShakerClass(v) then
					patchShaker(v)
				end
			end
		end)
	end
	local n = 0
	for _ in pairs(NoShake.Patched) do
		n += 1
	end
	return n
end

local function setNoShake(enabled, quick)
	NoShake.Enabled = enabled
	local n = enabled and findShakers(quick) or 0
	if shakeLabel then
		shakeLabel:Set(enabled and ("Camera shake: blocked (%d shakers)"):format(n) or "Camera shake: on")
	end
end

--------------------------------------------------------------------------------
-- No water damage: PlayerScripts.Water reports water damage itself with
-- Remotes.ServerDataSSS:FireServer(damage). Drop that call (swimming keeps working);
-- without hookmetamethod, fall back to disabling the Water script.
--------------------------------------------------------------------------------
local ServerDataSSS = Remotes:FindFirstChild("ServerDataSSS")
local NoWater = { Enabled = false, Hooked = false }
local waterLabel

local function installWaterHook()
	if NoWater.Hooked or not ServerDataSSS then
		return NoWater.Hooked
	end
	if typeof(hookmetamethod) ~= "function" or typeof(getnamecallmethod) ~= "function" then
		return false
	end
	local wrap = typeof(newcclosure) == "function" and newcclosure or function(f)
		return f
	end
	local old
	old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
		if NoWater.Enabled and self == ServerDataSSS and getnamecallmethod() == "FireServer"
			and not (typeof(checkcaller) == "function" and checkcaller()) then
			return nil
		end
		return old(self, ...)
	end))
	NoWater.Hooked = true
	return true
end

local function waterScript()
	local scripts = LocalPlayer:FindFirstChild("PlayerScripts")
	return scripts and scripts:FindFirstChild("Water")
end

local function setNoWater(enabled)
	NoWater.Enabled = enabled
	local text
	if not ServerDataSSS then
		text = "ServerDataSSS not found"
	elseif installWaterHook() then
		text = enabled and "blocked" or "off"
	else
		local script = waterScript()
		if script then
			script.Disabled = enabled
			text = enabled and "Water script disabled (swimming may break)" or "off"
		else
			text = "no hook and no Water script"
		end
	end
	if waterLabel then
		waterLabel:Set("Water damage: " .. text)
	end
end

--------------------------------------------------------------------------------
-- Auto stats: spends free points with Remotes.RequestAddStat:FireServer(stat, amount)
--------------------------------------------------------------------------------
local RequestAddStat = Remotes:FindFirstChild("RequestAddStat")
local StatNames = { "Melee", "Defense", "Sword", "Gun", "Blox Fruit" }
local AutoStats = { Enabled = false, Stats = { "Melee", "Defense" }, Interval = 2 }
local statsLabel

local function spendPoints()
	local stats = requestStats()
	local points = stats and math.floor(tonumber(stats.AvailablePoints) or 0) or 0
	local chosen = AutoStats.Stats
	if statsLabel then
		statsLabel:Set("Free points: " .. points)
	end
	if not RequestAddStat or points <= 0 or #chosen == 0 then
		return
	end
	local share = math.floor(points / #chosen)
	local extra = points - share * #chosen
	for i, stat in ipairs(chosen) do
		local amount = share + (i <= extra and 1 or 0)
		if amount > 0 then
			RequestAddStat:FireServer(stat, amount)
		end
	end
end

local function setAutoStats(enabled)
	if enabled and AutoStats.Enabled then
		return
	end
	AutoStats.Enabled = enabled
	if enabled then
		task.spawn(function()
			while AutoStats.Enabled do
				pcall(spendPoints)
				task.wait(AutoStats.Interval)
			end
		end)
	end
end

--------------------------------------------------------------------------------
-- Auto 2x EXP: buys the boost from the candy shop (Remotes.TestingEvent "Candy")
-- when it isn't active, we have enough candy and we aren't max level
--------------------------------------------------------------------------------
local TestingEvent = Remotes:FindFirstChild("TestingEvent")
local AutoX2 = { Enabled = false, Interval = 10 }
local x2Label

local function boostLeft()
	local boostEnd = LocalPlayer:FindFirstChild("ExpBoostEnd")
	return boostEnd and math.max(0, (tonumber(boostEnd.Value) or 0) - os.time()) or 0
end

local function formatTime(sec)
	return ("%02d:%02d:%02d"):format(sec // 3600, sec % 3600 // 60, sec % 60)
end

local function isMaxLevel()
	local stats = lastStats or requestStats()
	local maxLevel = stats and tonumber(stats.MaxLevel) or 750
	return getLevel() >= maxLevel, maxLevel
end

-- Returns candy count, item index and cost of the 2x EXP item (shop 1, defaults to item 1)
local function candyShop()
	local ok, candy, shop = pcall(TestingEvent.InvokeServer, TestingEvent, "Candy", "Check")
	if not ok or type(candy) ~= "number" or type(shop) ~= "table" or type(shop[1]) ~= "table" then
		return nil
	end
	local index, cost = 1, shop[1][1] and tonumber(shop[1][1][2])
	for i, item in ipairs(shop[1]) do
		local name = tostring(item[1]):lower()
		if name:find("2x") or name:find("x2") or name:find("exp") then
			index, cost = i, tonumber(item[2])
			break
		end
	end
	return candy, index, cost or math.huge
end

local function tryBuyX2()
	local function show(text)
		if x2Label then
			x2Label:Set("2x: " .. text)
		end
	end
	if not TestingEvent then
		return show("TestingEvent missing")
	end
	local left = boostLeft()
	if left > 0 then
		return show("active, " .. formatTime(left) .. " left")
	end
	local maxed, maxLevel = isMaxLevel()
	if maxed then
		return show("max level (" .. maxLevel .. "), not needed")
	end
	local candy, index, cost = candyShop()
	if not candy then
		return show("couldn't read candy shop")
	end
	if candy < cost then
		return show(("need %d candy, have %d"):format(cost, candy))
	end
	local ok, res = pcall(TestingEvent.InvokeServer, TestingEvent, "Candy", "Buy", 1, index)
	if ok and res == 1 then
		show("bought!")
		Library:Notify("Auto 2x EXP", ("Bought 2x EXP for %d candy"):format(cost), 4)
	elseif res == 2 then
		show("not enough candy")
	elseif res == 3 then
		show("already active")
	else
		show("buy failed: " .. tostring(res))
	end
end

local function setAutoX2(enabled)
	if enabled and AutoX2.Enabled then
		return
	end
	AutoX2.Enabled = enabled
	if enabled then
		task.spawn(function()
			while AutoX2.Enabled do
				pcall(tryBuyX2)
				task.wait(AutoX2.Interval)
			end
		end)
	end
end

--------------------------------------------------------------------------------
-- UI
--------------------------------------------------------------------------------
Library.ConfigFolder = "fffff" -- own folder for saved settings / configs
local Window = Library:CreateWindow({ Title = "LARP", Build = "Public" })

-- Auto Farm tab
local FarmTab = Window:AddTab("Auto Farm")

local FarmPanel = FarmTab:AddPanel("Farm")
farmToggle = FarmPanel:AddToggle({
	Name = "Auto Farm",
	Flag = "FF_FarmPanel_AutoFarm",
	Default = false,
	Module = true,
	Callback = setFarm,
})
statusLabel = FarmPanel:AddLabel("Status: Idle")
questLabel = FarmPanel:AddLabel("Lv. ? | no quest")
bringLabel = FarmPanel:AddLabel("Gathered: - | Multi Hit: -")
FarmPanel:AddToggle({
	Name = "Skip Bosses",
	Flag = "FF_FarmPanel_SkipBosses",
	Default = Farm.SkipBosses,
	Callback = function(v)
		Farm.SkipBosses = v
	end,
})
FarmPanel:AddDropdown({
	Name = "Quest Mode",
	Flag = "FF_FarmPanel_QuestMode",
	Options = { "Auto (Highest Level)", "Selected Quest" },
	Default = Farm.QuestMode,
	Callback = function(v)
		Farm.QuestMode = v
	end,
})
FarmPanel:AddDropdown({
	Name = "Selected Quest",
	Flag = "FF_FarmPanel_SelectedQuest",
	Options = questLabels(),
	Default = Farm.SelectedQuest,
	Callback = function(v)
		Farm.SelectedQuest = questByLabel(v) and v or nil
	end,
})
local weaponDropdown = FarmPanel:AddDropdown({
	Name = "Weapon",
	Flag = "FF_FarmPanel_Weapon",
	Options = weaponNames(),
	Default = Farm.Weapon,
	Callback = function(v)
		Farm.Weapon = v
	end,
})
FarmPanel:AddButton({
	Name = "Refresh Weapons",
	Callback = function()
		weaponDropdown:Refresh(weaponNames())
		weaponDropdown:Set(Farm.Weapon, true)
	end,
})
FarmPanel:AddButton({
	Name = "Abandon Quest",
	Callback = function()
		pcall(QuestRequest.InvokeServer, QuestRequest, "AbandonQuest")
		QuestState.Active, QuestState.Mob = false, nil
	end,
})

local FarmOptions = FarmTab:AddPanel("Farm Settings")
FarmOptions:AddToggle({
	Name = "Freeze In Place",
	Flag = "FF_FarmOptions_Freeze",
	Default = Farm.Freeze,
	Callback = function(v)
		Farm.Freeze = v
	end,
})
FarmOptions:AddToggle({
	Name = "Gather Mobs (Aggro)",
	Flag = "FF_FarmOptions_GatherMobsAggro",
	Default = Farm.Bring,
	Callback = function(v)
		Farm.Bring = v
	end,
})
FarmOptions:AddSlider({
	Name = "Gather Every",
	Flag = "FF_FarmOptions_GatherEvery",
	Min = 3,
	Max = 30,
	Suffix = "s",
	Default = Farm.PullEvery,
	Callback = function(v)
		Farm.PullEvery = v
	end,
})
FarmOptions:AddSlider({
	Name = "Max Mobs To Pull",
	Flag = "FF_FarmOptions_MaxMobsToPull",
	Min = 1,
	Max = 10,
	Default = Farm.PullMax,
	Callback = function(v)
		Farm.PullMax = v
	end,
})
FarmOptions:AddToggle({
	Name = "Multi Hit",
	Flag = "FF_FarmOptions_MultiHit",
	Default = Farm.MultiHit,
	Callback = function(v)
		Farm.MultiHit = v
	end,
})
FarmOptions:AddSlider({
	Name = "Multi Hit Range",
	Flag = "FF_FarmOptions_MultiHitRange",
	Min = 10,
	Max = 500,
	Increment = 10,
	Default = Farm.HitRange,
	Callback = function(v)
		Farm.HitRange = v
	end,
})
FarmOptions:AddSlider({
	Name = "Gather Radius",
	Flag = "FF_FarmOptions_GatherRadius",
	Min = 50,
	Max = 500,
	Increment = 10,
	Default = Farm.BringRadius,
	Callback = function(v)
		Farm.BringRadius = v
	end,
})
FarmOptions:AddToggle({
	Name = "Auto Height (dodge mobs)",
	Flag = "FF_FarmOptions_AutoHeightdodgemobs",
	Default = Farm.AutoHeight,
	Callback = function(v)
		Farm.AutoHeight = v
		resetTune(Tune.Mob)
	end,
})
FarmOptions:AddDropdown({
	Name = "Attack Position",
	Flag = "FF_FarmOptions_AttackPosition",
	Options = { "Above (face down)", "Below (face up)", "Behind (angled)" },
	Default = Farm.Pose,
	Callback = function(v)
		Farm.Pose = v
	end,
})
FarmOptions:AddSlider({
	Name = "Max Reach Height",
	Flag = "FF_FarmOptions_MaxReachHeight",
	Min = 3,
	Max = 15,
	Default = Farm.MaxReach,
	Callback = function(v)
		Farm.MaxReach = v
	end,
})
FarmOptions:AddSlider({
	Name = "Height Above Mob",
	Flag = "FF_FarmOptions_HeightAboveMob",
	Min = 0,
	Max = 25,
	Default = Farm.Height,
	Callback = function(v)
		Farm.Height = v
	end,
})
FarmOptions:AddSlider({
	Name = "Distance Behind",
	Flag = "FF_FarmOptions_DistanceBehind",
	Min = 0,
	Max = 10,
	Default = Farm.Back,
	Callback = function(v)
		Farm.Back = v
	end,
})
FarmOptions:AddSlider({
	Name = "Attack Delay",
	Flag = "FF_FarmOptions_AttackDelay",
	Min = 0.05,
	Max = 1,
	Increment = 0.05,
	Suffix = "s",
	Default = Farm.AttackDelay,
	Callback = function(v)
		Farm.AttackDelay = v
	end,
})

local ProtectPanel = FarmTab:AddPanel("Protection")
ProtectPanel:AddToggle({
	Name = "Protection",
	Flag = "FF_GodPanel_GodMode",
	Default = false,
	Module = true,
	Callback = setGod,
})
godLabel = ProtectPanel:AddLabel("Protection: off")
ProtectPanel:AddToggle({
	Name = "Auto Ken (server skips hits)",
	Flag = "FF_GodPanel_AutoKen",
	Default = God.Ken,
	Callback = function(v)
		God.Ken = v
	end,
})
ProtectPanel:AddToggle({
	Name = "Safe Height (out of reach)",
	Flag = "FF_GodPanel_SafeHeight",
	Default = God.SafeHeight,
	Callback = function(v)
		God.SafeHeight = v
	end,
})
ProtectPanel:AddSlider({
	Name = "Safe Height",
	Flag = "FF_GodPanel_SafeHeightStuds",
	Min = 10,
	Max = 60,
	Default = God.Height,
	Callback = function(v)
		God.Height = v
	end,
})
ProtectPanel:AddSlider({
	Name = "Retreat Below HP",
	Flag = "FF_GodPanel_RetreatBelowHP",
	Min = 5,
	Max = 90,
	Increment = 5,
	Suffix = "%",
	Default = God.Threshold,
	Callback = function(v)
		God.Threshold = v
	end,
})
ProtectPanel:AddToggle({
	Name = "No Water Damage",
	Flag = "FF_ProtectPanel_NoWaterDamage",
	Default = false,
	Module = true,
	Callback = setNoWater,
})
waterLabel = ProtectPanel:AddLabel("Water damage: off")
ProtectPanel:AddToggle({
	Name = "No Camera Shake",
	Flag = "FF_ProtectPanel_NoCameraShake",
	Default = NoShake.Enabled,
	Module = true,
	Callback = setNoShake,
})
shakeLabel = ProtectPanel:AddLabel("Camera shake: blocked")
task.spawn(setNoShake, NoShake.Enabled)
-- weapons and VFX modules can load later; pick up any new shaker copies
task.spawn(function()
	while true do
		task.wait(10)
		if NoShake.Enabled then
			setNoShake(true, true) -- quick: modules only, no getgc scan
		end
	end
end)

local function fastWeaponOptions()
	local names = weaponNames()
	for _, name in ipairs(FastAttack.Weapons) do
		if not table.find(names, name) then
			table.insert(names, name)
		end
	end
	return names
end

local FastPanel = FarmTab:AddPanel("Fast Attack")
FastPanel:AddToggle({
	Name = "Fast Attack (Katana)",
	Flag = "FF_FastPanel_FastAttack",
	Default = false,
	Module = true,
	Callback = setFastAttack,
})
fastLabel = FastPanel:AddLabel("Swings/s: -")
FastPanel:AddDropdown({
	Name = "Mode",
	Flag = "FF_FastPanel_Mode",
	Options = { "Equip Swap", "Direct Remote" },
	Default = FastAttack.Mode,
	Callback = function(v)
		FastAttack.Mode = v
	end,
})
local fastWeaponDropdown = FastPanel:AddDropdown({
	Name = "Weapons (cycled in order)",
	Flag = "FF_FastPanel_Weapons",
	Multi = true,
	Options = fastWeaponOptions(),
	Default = FastAttack.Weapons,
	Callback = function(v)
		FastAttack.Weapons = v
	end,
})
FastPanel:AddButton({
	Name = "Refresh Weapons",
	Callback = function()
		fastWeaponDropdown:Refresh(fastWeaponOptions())
		fastWeaponDropdown:Set(FastAttack.Weapons, true)
	end,
})
FastPanel:AddSlider({
	Name = "Time Between Swings",
	Flag = "FF_FastPanel_SwingInterval",
	Min = 0,
	Max = 1,
	Increment = 0.01,
	Suffix = "s",
	Default = FastAttack.Delay,
	Callback = function(v)
		FastAttack.Delay = v
	end,
})
FastPanel:AddSlider({
	Name = "Burst (Direct Remote only)",
	Flag = "FF_FastPanel_Burst",
	Min = 1,
	Max = 5,
	Default = FastAttack.Burst,
	Callback = function(v)
		FastAttack.Burst = v
	end,
})
FastPanel:AddToggle({
	Name = "Simulate Click (fires swing handler, no mouse)",
	Flag = "FF_FastPanel_SimulateClick",
	Default = FastAttack.SimulateClick,
	Callback = function(v)
		FastAttack.SimulateClick = v
	end,
})

local StatsPanel = FarmTab:AddPanel("Auto Stats")
StatsPanel:AddToggle({
	Name = "Auto Stats",
	Flag = "FF_StatsPanel_AutoStats",
	Default = false,
	Module = true,
	Callback = setAutoStats,
})
statsLabel = StatsPanel:AddLabel("Free points: ?")
StatsPanel:AddDropdown({
	Name = "Stats (split evenly)",
	Flag = "FF_StatsPanel_Statssplitevenly",
	Multi = true,
	Options = StatNames,
	Default = AutoStats.Stats,
	Callback = function(v)
		AutoStats.Stats = v
	end,
})
StatsPanel:AddSlider({
	Name = "Check Every",
	Flag = "FF_StatsPanel_CheckEvery",
	Min = 1,
	Max = 30,
	Suffix = "s",
	Default = AutoStats.Interval,
	Callback = function(v)
		AutoStats.Interval = v
	end,
})
StatsPanel:AddButton({
	Name = "Spend Points Now",
	Callback = function()
		pcall(spendPoints)
	end,
})

local X2Panel = FarmTab:AddPanel("Auto 2x EXP")
X2Panel:AddToggle({
	Name = "Auto Buy 2x EXP",
	Flag = "FF_X2Panel_AutoBuy2xEXP",
	Default = false,
	Module = true,
	Callback = setAutoX2,
})
x2Label = X2Panel:AddLabel("2x: ?")
X2Panel:AddSlider({
	Name = "Check Every",
	Flag = "FF_X2Panel_CheckEvery",
	Min = 5,
	Max = 120,
	Increment = 5,
	Suffix = "s",
	Default = AutoX2.Interval,
	Callback = function(v)
		AutoX2.Interval = v
	end,
})
X2Panel:AddButton({
	Name = "Buy 2x Now",
	Callback = function()
		pcall(tryBuyX2)
	end,
})

-- Teleport tab
-- Items tab
local ItemsTab = Window:AddTab("Items")
local SaberPanel = ItemsTab:AddPanel("Auto Saber (Bug)")
SaberPanel:AddToggle({
	Name = "Auto Saber",
	Flag = "FF_SaberPanel_AutoSaber",
	Default = false,
	Module = true,
	Callback = setAutoSaber,
})
saberLabel = SaberPanel:AddLabel("Saber: off")
saberStepLabel = SaberPanel:AddLabel("Step: -")
SaberPanel:AddButton({
	Name = "Check Progress",
	Callback = function()
		-- one popup at a time (pressing it repeatedly stacked them up)
		if Saber.LastCheck and os.clock() - Saber.LastCheck < 8 then
			return
		end
		Saber.LastCheck = os.clock()
		local st = proProgress()
		if not st then
			return Library:Notify("Auto Saber", "Couldn't read quest progress", 3)
		end
		local plates = 0
		for i = 1, 5 do
			if type(st.Plates) == "table" and st.Plates[tostring(i)] == true then
				plates += 1
			end
		end
		Library:Notify("Auto Saber", ("Plates %d/5 | Torch %s | Cup %s | Mob Leader %s | Relic %s | Saber %s"):format(
			plates, st.UsedTorch and "yes" or "no", st.UsedCup and "yes" or "no",
			st.KilledMob and "yes" or "no", st.UsedRelic and "yes" or "no", hasSaber() and "owned" or "no")
			.. ("\nNow: %s\nSick Man said: %s\nRich Man said: %s"):format(
				Saber.Last.Status, Saber.Last.SickMan, Saber.Last.RichMan), 8)
	end,
})
SaberPanel:AddLabel("Uses the Auto Farm weapon, pose,")
SaberPanel:AddLabel("Fast Attack and Protection settings.")

local BusoPanel = ItemsTab:AddPanel("Auto Buso")
BusoPanel:AddToggle({
	Name = "Auto Buso",
	Flag = "FF_BusoPanel_AutoBuso",
	Default = false,
	Module = true,
	Callback = setAutoBuso,
})
busoLabel = BusoPanel:AddLabel("Buso: off")
BusoPanel:AddLabel("Buys it at $25,000, then keeps it on.")

local Tab = Window:AddTab("Teleport")

local IslandPanel = Tab:AddPanel("Islands")
local selectedIsland = IslandNames[1]
IslandPanel:AddDropdown({
	Name = "Island",
	Flag = "FF_IslandPanel_Island",
	Options = IslandNames,
	Default = selectedIsland,
	Callback = function(v)
		selectedIsland = v
	end,
})
IslandPanel:AddButton({
	Name = "Teleport",
	Callback = function()
		teleportIsland(selectedIsland)
	end,
})

local DoorPanel = Tab:AddPanel("Gateway Doors")
local doorList = doorNames()
local selectedDoor = doorList[1]
local doorDropdown = DoorPanel:AddDropdown({
	Name = "Door (your team)",
	Options = doorList,
	Default = selectedDoor,
	Callback = function(v)
		selectedDoor = v
	end,
})
DoorPanel:AddButton({
	Name = "Teleport",
	Callback = function()
		teleportDoor(selectedDoor)
	end,
})
DoorPanel:AddButton({
	Name = "Refresh",
	Callback = function()
		doorList = doorNames()
		selectedDoor = doorList[1]
		doorDropdown:Refresh(doorList)
		doorDropdown:Set(selectedDoor, true)
	end,
})

local OptionPanel = Tab:AddPanel("Options")
OptionPanel:AddDropdown({
	Name = "Mode",
	Flag = "FF_OptionPanel_Mode",
	Options = { "Instant", "Tween" },
	Default = Settings.Mode,
	Callback = function(v)
		Settings.Mode = v
	end,
})
OptionPanel:AddSlider({
	Name = "Tween Speed",
	Flag = "FF_OptionPanel_TweenSpeed",
	Min = 50,
	Max = 1000,
	Increment = 10,
	Default = Settings.Speed,
	Callback = function(v)
		Settings.Speed = v
	end,
})
OptionPanel:AddSlider({
	Name = "Height",
	Flag = "FF_OptionPanel_Height",
	Min = 0,
	Max = 50,
	Default = Settings.Height,
	Callback = function(v)
		Settings.Height = v
	end,
})

--------------------------------------------------------------------------------
-- Server finder: Roblox public server list (games.roblox.com) sorted by ping
--------------------------------------------------------------------------------
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local ServerFinder = { List = {}, Selected = nil, MaxPing = 150, MinFree = 1 }

local function httpGet(url)
	if typeof(request) == "function" then
		local res = request({ Url = url, Method = "GET" })
		return res and res.Body
	end
	return game:HttpGet(url)
end

local function myPing()
	local ok, ping = pcall(function()
		return game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	return math.floor((ok and ping or LocalPlayer:GetNetworkPing() * 1000) + 0.5)
end

local function fetchServers()
	local list, cursor = {}, nil
	for _ = 1, 3 do
		local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s")
			:format(game.PlaceId, cursor and "&cursor=" .. cursor or "")
		local ok, data = pcall(function()
			return HttpService:JSONDecode(httpGet(url))
		end)
		if not ok or type(data) ~= "table" or type(data.data) ~= "table" then
			break
		end
		for _, s in ipairs(data.data) do
			local free = (s.maxPlayers or 0) - (s.playing or 0)
			if s.id ~= game.JobId and free >= ServerFinder.MinFree and s.ping then
				table.insert(list, { Id = s.id, Ping = s.ping, Players = s.playing or 0, Max = s.maxPlayers or 0 })
			end
		end
		cursor = data.nextPageCursor
		if not cursor then
			break
		end
	end
	table.sort(list, function(a, b)
		return a.Ping < b.Ping
	end)
	return list
end

local function serverLabel(s)
	return ("%dms | %d/%d | %s"):format(s.Ping, s.Players, s.Max, s.Id:sub(1, 6))
end

local function joinServer(s)
	if not s then
		return Library:Notify("Server", "No server selected", 3)
	end
	Library:Notify("Server", "Joining " .. serverLabel(s), 4)
	TeleportService:TeleportToPlaceInstance(game.PlaceId, s.Id, LocalPlayer)
end

local ServerTab = Window:AddTab("Server")
local InfoPanel = ServerTab:AddPanel("Current Server")
local pingLabel = InfoPanel:AddLabel("Ping: ?")
local playersLabel = InfoPanel:AddLabel("Players: ?")
InfoPanel:AddButton({
	Name = "Copy Job ID",
	Callback = function()
		if typeof(setclipboard) == "function" then
			setclipboard(game.JobId)
			Library:Notify("Server", "Job ID copied", 3)
		end
	end,
})
InfoPanel:AddButton({
	Name = "Rejoin",
	Callback = function()
		TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
	end,
})
task.spawn(function()
	while true do
		pingLabel:Set("Ping: " .. myPing() .. " ms")
		playersLabel:Set(("Players: %d/%d"):format(#Players:GetPlayers(), Players.MaxPlayers))
		task.wait(1)
	end
end)

local FinderPanel = ServerTab:AddPanel("Server Finder")
local finderStatus = FinderPanel:AddLabel("Press Refresh")
local serverDropdown = FinderPanel:AddDropdown({
	Name = "Servers (lowest ping first)",
	Options = { "None" },
	Callback = function(v)
		for _, s in ipairs(ServerFinder.List) do
			if serverLabel(s) == v then
				ServerFinder.Selected = s
			end
		end
	end,
})

local function refreshServers()
	finderStatus:Set("Loading...")
	local all = fetchServers()
	ServerFinder.List = {}
	local names = {}
	for _, s in ipairs(all) do
		if s.Ping <= ServerFinder.MaxPing and #names < 40 then
			table.insert(ServerFinder.List, s)
			table.insert(names, serverLabel(s))
		end
	end
	ServerFinder.Selected = ServerFinder.List[1]
	serverDropdown:Refresh(#names > 0 and names or { "None" })
	serverDropdown:Set(names[1] or "None", true)
	finderStatus:Set(("%d servers found, %d under %dms"):format(#all, #names, ServerFinder.MaxPing))
	return all
end

FinderPanel:AddButton({ Name = "Refresh", Callback = refreshServers })
FinderPanel:AddButton({
	Name = "Join Selected",
	Callback = function()
		joinServer(ServerFinder.Selected)
	end,
})
FinderPanel:AddButton({
	Name = "Join Lowest Ping",
	Callback = function()
		local all = refreshServers()
		joinServer(all[1])
	end,
})
FinderPanel:AddButton({
	Name = "Server Hop (random)",
	Callback = function()
		local all = #ServerFinder.List > 0 and ServerFinder.List or refreshServers()
		joinServer(all[math.random(1, math.max(#all, 1))])
	end,
})
FinderPanel:AddSlider({
	Name = "Max Ping",
	Flag = "FF_FinderPanel_MaxPing",
	Min = 30,
	Max = 500,
	Increment = 10,
	Suffix = "ms",
	Default = ServerFinder.MaxPing,
	Callback = function(v)
		ServerFinder.MaxPing = v
	end,
})
FinderPanel:AddSlider({
	Name = "Min Free Slots",
	Flag = "FF_FinderPanel_MinFreeSlots",
	Min = 1,
	Max = 10,
	Default = ServerFinder.MinFree,
	Callback = function(v)
		ServerFinder.MinFree = v
	end,
})

Window:AddSettingsTab("Settings")
Library:Notify("LARP", ("Loaded %d quests. RightShift toggles the menu."):format(#QuestList), 4)
