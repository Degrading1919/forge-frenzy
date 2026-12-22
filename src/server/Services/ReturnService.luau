--!strict
--[[
	ReturnService (fun pass, stage 4): the login streak, daily quests, offline earnings, the
	weekly Forge League and the season pass, on the server. Rules live in shared/ReturnLogic.

	* Streak and quests open after 10 minutes of play (Fun.Unlocks.dailies); the season pass
	  and the league at rebirth 1. Locked crate or spin rewards become cash.
	* Offline: on join, half of the Apprentice's auto income for up to 2 hours (12 with the
	  season pass), shown as a WELCOME BACK reveal.
	* League: cash earned this week. Saved in an OrderedDataStore per week when Roblox allows
	  it (live servers); in Studio, or if the store fails, the board shows this server only.
	  Published as JSON in ReplicatedStorage.LeagueBoard.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Return = require(Shared:WaitForChild("Config"):WaitForChild("Return")) :: any
local Collection = require(Shared.Config:WaitForChild("Collection")) :: any
local Fun = require(Shared.Config:WaitForChild("Fun")) :: any
local ReturnLogic = require(Shared:WaitForChild("ReturnLogic")) :: any
local Economy = require(Shared:WaitForChild("Economy")) :: any
local Protocol = require(Shared:WaitForChild("Protocol")) :: any
local DataService = require(script.Parent.DataService) :: any
local FunService = require(script.Parent.FunService) :: any

local ReturnService = {}
ReturnService.now = os.time

local function owns(player: Player, key: string): boolean
	local found = script.Parent:FindFirstChild("MonetizationService")
	if not found then
		return false
	end
	local ok, res = pcall((require(found) :: any).owns, player, key)
	return ok and res == true
end

local function cashMult(player: Player): number
	local ok, Forge = pcall(require, script.Parent.ForgeService)
	if ok and Forge.cashMultiplier then
		local okM, m = pcall(Forge.cashMultiplier, player)
		if okM and type(m) == "number" then
			return m
		end
	end
	return 1
end

local function nextIdFor(p: any): () -> string
	return function()
		local serial = math.max(1, math.floor(tonumber(p.nextWeaponId) or 1))
		p.nextWeaponId = serial + 1
		return "w" .. serial
	end
end

local function ctxFor(player: Player, p: any): any
	local okC, Coll = pcall(require, script.Parent.CollectionService)
	local perMin = if okC then Coll.cashFor(player, 1) else 0
	return { cashPerMin = perMin, rank = tonumber(p.evolutionRank) or 0, mult = cashMult(player), nextId = nextIdFor(p), now = ReturnService.now() }
end

-- Applies a reward, pays its cash (as bank: the heat multiplier never doubles it) and heat.
local function give(player: Player, p: any, reward: any): any
	local out = ReturnLogic.applyReward(p, reward, ctxFor(player, p))
	if out.coins and out.coins > 0 then
		out.coins = Economy.addEarnings(p, out.coins, "bank")
	end
	if out.heat then
		FunService.addHeat(player, math.max(0, out.heat - FunService.heat(player)) + 1)
	end
	return out
end

local function dailiesOpen(p: any): boolean
	return Fun.unlocked("dailies", p)
end

--------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------
function ReturnService.claimStreak(player: Player): (boolean, any)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	if not dailiesOpen(p) then
		return false, "DailiesLocked"
	end
	local ok, res = ReturnLogic.claimStreak(p, ReturnService.now())
	if not ok then
		return false, res
	end
	res.got = give(player, p, res.reward)
	DataService.markDirty(player)
	return true, res
end

function ReturnService.claimQuest(player: Player, index: any): (boolean, any)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	local ok, res = ReturnLogic.claimQuest(p, index)
	if not ok then
		return false, res
	end
	res.got = give(player, p, res.reward)
	if res.bonus then
		res.bonusGot = give(player, p, res.bonus)
	end
	DataService.markDirty(player)
	return true, res
end

function ReturnService.claimPass(player: Player, tier: any, premium: any): (boolean, any)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	if not Collection.unlocked("spin", p.evolutionRank) then
		return false, "PassLocked"
	end
	ReturnLogic.ensure(p, ReturnService.now())
	local ok, reward = ReturnLogic.claimPass(p, tier, premium == true, owns(player, "SeasonPass"))
	if not ok then
		return false, reward
	end
	local got = give(player, p, reward)
	DataService.markDirty(player)
	return true, { reward = reward, got = got }
end

--------------------------------------------------------------------------------
-- Snapshot for the client (Remotes adds it to the profile push)
--------------------------------------------------------------------------------
function ReturnService.snapshot(player: Player, p: any): any
	local now = ReturnService.now()
	ReturnLogic.ensure(p, now)
	local day, canStreak = ReturnLogic.streakStatus(p, now)
	local quests = {}
	for i, e in p.quests.list do
		local q = ReturnLogic.questDef(e.id)
		local n, goal = ReturnLogic.questProgress(p, e)
		quests[i] = { id = e.id, text = q and q.text or e.id, n = n, goal = goal, claimed = e.claimed }
	end
	return {
		open = dailiesOpen(p),
		streakDay = p.streak.day,
		nextDay = day,
		canStreak = canStreak,
		quests = quests,
		questsBonus = p.quests.bonus,
		pass = {
			xp = p.pass.xp,
			tier = ReturnLogic.tierOf(p),
			free = p.pass.free,
			prem = p.pass.prem,
			premium = owns(player, "SeasonPass"),
			endsAt = ReturnLogic.seasonEndsAt(now),
		},
		league = { earned = p.league.earned, endsAt = ReturnLogic.weekEndsAt(now) },
		weekend = ReturnLogic.isWeekend(now),
		bonusSpins = p.bonusSpins or 0,
	}
end

--------------------------------------------------------------------------------
-- League board
--------------------------------------------------------------------------------
local boardValue: StringValue? = nil
local store: any = nil
local storeWeek = -1
local lastSaved: { [number]: number } = {}
local names: { [number]: string } = {}

local function leagueStore(week: number): any?
	if RunService:IsStudio() then
		return nil
	end
	if storeWeek ~= week then
		local ok, s = pcall(function()
			return game:GetService("DataStoreService"):GetOrderedDataStore("ForgeLeague_" .. week)
		end)
		store = if ok then s else nil
		storeWeek = week
		table.clear(lastSaved)
	end
	return store
end

function ReturnService.publishBoard()
	local now = ReturnService.now()
	local week = ReturnLogic.weekOf(now)
	local rows = {}
	local s = leagueStore(week)
	for _, player in Players:GetPlayers() do
		local p = DataService.get(player)
		if p then
			ReturnLogic.ensure(p, now)
			local earned = p.league.earned
			if s and earned > 0 and lastSaved[player.UserId] ~= earned then
				-- Ordered stores hold integers and totals grow past them: rank by log10 points.
				local score = math.floor(math.log10(earned) * 1e6)
				local ok = pcall(function()
					s:SetAsync(tostring(player.UserId), score)
				end)
				if ok then
					lastSaved[player.UserId] = earned
				end
			end
			table.insert(rows, { name = player.DisplayName, id = player.UserId, earned = earned })
		end
	end
	local global = false
	if s then
		local ok, pages = pcall(function()
			return s:GetSortedAsync(false, Return.League.top)
		end)
		if ok and pages then
			local list = {}
			for _, entry in pages:GetCurrentPage() do
				local uid = tonumber(entry.key) or 0
				local score = entry.value
				local earned = 10 ^ (score / 1e6)
				local name = names[uid]
				if not name then
					local okName, n = pcall(function()
						return Players:GetNameFromUserIdAsync(uid)
					end)
					name = if okName and n then n else "Player"
					names[uid] = name
				end
				table.insert(list, { name = name, id = uid, earned = earned })
			end
			rows, global = list, true
		end
	end
	table.sort(rows, function(a, b)
		return a.earned > b.earned
	end)
	while #rows > Return.League.top do
		table.remove(rows)
	end
	if boardValue then
		boardValue.Value = HttpService:JSONEncode({ week = week, global = global, rows = rows })
	end
end

--------------------------------------------------------------------------------
-- Life cycle
--------------------------------------------------------------------------------
local function onLoaded(player: Player, p: any)
	local now = ReturnService.now()
	ReturnLogic.ensure(p, now)
	ReturnLogic.refreshQuests(p, now, player.UserId)
	-- Offline earnings from the Apprentice.
	local gap = tonumber(p.offlineGapAuto) or 0
	p.offlineGapAuto = nil
	local cash, secs = ReturnLogic.offlineCash(p.autoPerSec or 0, gap, owns(player, "LongOffline"))
	if cash > 0 then
		local paid = Economy.addEarnings(p, cash, "bank")
		DataService.markDirty(player)
		task.delay(4, function()
			local ok, Remotes = pcall(function()
				return require(script.Parent.Parent:WaitForChild("Net"):WaitForChild("Remotes"))
			end)
			if ok and Remotes.push then
				Remotes.push(player, Protocol.Push.Welcome, { coins = paid, secs = secs, capped = gap > secs })
			end
		end)
	end
end

function ReturnService.init()
	DataService.profileLoaded.Event:Connect(function(player, data)
		local ok, err = pcall(onLoaded, player, data)
		if not ok then
			warn("[ReturnService] load", err)
		end
	end)
	local v = Instance.new("StringValue")
	v.Name = "LeagueBoard"
	v.Value = "{}"
	v.Parent = ReplicatedStorage
	boardValue = v
end

function ReturnService.start()
	-- League counts every cash gain this week. Chained here so FunService's hook (set in its
	-- init) runs first whatever order services load in.
	local previous = Economy.onEarn
	Economy.onEarn = function(p: any, amount: number, source: string)
		if previous then
			previous(p, amount, source)
		end
		pcall(ReturnLogic.addLeague, p, amount, ReturnService.now())
	end
	task.spawn(function()
		while true do
			pcall(ReturnService.publishBoard)
			task.wait(Return.League.publishSec)
		end
	end)
	local seenMeteors: { [Player]: number } = {}
	local seenSpins: { [Player]: number } = {}
	local seenCrates: { [Player]: number } = {}
	local seenRank: { [Player]: number } = {}
	Players.PlayerRemoving:Connect(function(player)
		seenMeteors[player], seenSpins[player], seenCrates[player], seenRank[player] = nil, nil, nil, nil
	end)
	while true do
		task.wait(1)
		local now = ReturnService.now()
		for _, player in Players:GetPlayers() do
			local p = DataService.get(player)
			if p then
				local ok, err = pcall(function()
					ReturnLogic.ensure(p, now)
					ReturnLogic.refreshQuests(p, now, player.UserId)
					ReturnLogic.noteAttr(p, "HeatStep", tonumber(player:GetAttribute("HeatStep")) or 1)
					ReturnLogic.playXp(p)
					-- Pass XP from what happened since the last tick.
					local function delta(seen, key, value, xp)
						local before = seen[player]
						if before and value > before then
							ReturnLogic.addXp(p, (value - before) * xp)
						end
						seen[player] = value
					end
					delta(seenMeteors, "m", tonumber(p.meteorsDelivered) or 0, Return.Pass.xp.meteor)
					delta(seenSpins, "s", tonumber(p.spinsTotal) or 0, Return.Pass.xp.spin)
					delta(seenCrates, "c", tonumber(p.cratesOpened) or 0, Return.Pass.xp.crate)
					delta(seenRank, "r", tonumber(p.evolutionRank) or 0, Return.Pass.xp.rebirth)
					-- What the Apprentice earns per second, without heat or events (for offline pay).
					local auto = FunService.autoPerSec(player)
					local mult = FunService.earnMultiplier(player)
					p.autoPerSec = if mult > 0 then auto / mult else auto
				end)
				if not ok then
					warn("[ReturnService]", err)
				end
			end
		end
	end
end

return ReturnService
