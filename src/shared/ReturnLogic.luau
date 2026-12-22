--!strict
--[[
	ReturnLogic (fun pass, stage 4): pure rules for the login streak, daily quests, offline
	earnings, Meteor Weekend timing, the weekly Forge League and the season pass.
	Time is passed in (os.time seconds, UTC); nothing here reads a clock or a player.
]]
local Config = script.Parent.Config
local Return = require(Config.Return) :: any
local Collection = require(Config.Collection) :: any
local CollectionLogic = require(script.Parent.CollectionLogic) :: any

local ReturnLogic = {}

local function int(v: any, fallback: number): number
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return fallback
	end
	return math.max(0, math.floor(v))
end

--------------------------------------------------------------------------------
-- Calendar (UTC)
--------------------------------------------------------------------------------
function ReturnLogic.dayOf(now: number): number
	return now // Return.DAY
end

-- 0 = Monday .. 6 = Sunday (1 Jan 1970 was a Thursday).
function ReturnLogic.weekday(now: number): number
	return (ReturnLogic.dayOf(now) + 3) % 7
end

function ReturnLogic.isWeekend(now: number): boolean
	return ReturnLogic.weekday(now) >= 5
end

-- Weeks start Monday 00:00 UTC.
function ReturnLogic.weekOf(now: number): number
	return (ReturnLogic.dayOf(now) + 3) // 7
end

function ReturnLogic.weekEndsAt(now: number): number
	return ((ReturnLogic.weekOf(now) + 1) * 7 - 3) * Return.DAY
end

-- Year and month from a day number (Howard Hinnant's civil_from_days).
local function civil(day: number): (number, number)
	local z = day + 719468
	local era = z // 146097
	local doe = z - era * 146097
	local yoe = (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365
	local y = yoe + era * 400
	local doy = doe - (365 * yoe + yoe // 4 - yoe // 100)
	local mp = (5 * doy + 2) // 153
	local m = if mp < 10 then mp + 3 else mp - 9
	if m <= 2 then
		y += 1
	end
	return y, m
end

-- A season is one calendar month: 2026-12 -> 24323.
function ReturnLogic.seasonOf(now: number): number
	local y, m = civil(ReturnLogic.dayOf(now))
	return y * 12 + (m - 1)
end

function ReturnLogic.seasonEndsAt(now: number): number
	local day = ReturnLogic.dayOf(now)
	local season = ReturnLogic.seasonOf(now)
	while ReturnLogic.seasonOf(day * Return.DAY) == season do
		day += 1
	end
	return day * Return.DAY
end

--------------------------------------------------------------------------------
-- Profile fields
--------------------------------------------------------------------------------
function ReturnLogic.ensure(p: any, now: number?)
	if type(p.streak) ~= "table" then
		p.streak = {}
	end
	p.streak.day = math.clamp(int(p.streak.day, 0), 0, #Return.Streak)
	p.streak.last = int(p.streak.last, 0)
	if type(p.quests) ~= "table" then
		p.quests = {}
	end
	p.quests.day = int(p.quests.day, 0)
	if type(p.quests.list) ~= "table" then
		p.quests.list = {}
	end
	if type(p.quests.best) ~= "table" then
		p.quests.best = {}
	end
	p.quests.bonus = p.quests.bonus == true
	if type(p.pass) ~= "table" then
		p.pass = {}
	end
	p.pass.season = int(p.pass.season, 0)
	p.pass.xp = int(p.pass.xp, 0)
	p.pass.free = int(p.pass.free, 0)
	p.pass.prem = int(p.pass.prem, 0)
	p.pass.playMark = int(p.pass.playMark, 0)
	p.pass.premiumSeason = int(p.pass.premiumSeason, 0) -- the season a Season Pass was bought for
	if type(p.league) ~= "table" then
		p.league = {}
	end
	p.league.week = int(p.league.week, 0)
	p.league.earned = int(p.league.earned, 0)
	p.autoPerSec = if type(p.autoPerSec) == "number" and p.autoPerSec == p.autoPerSec then math.clamp(p.autoPerSec, 0, 1e30) else 0
	if now then
		local season = ReturnLogic.seasonOf(now)
		if p.pass.season ~= season then
			p.pass.season, p.pass.xp, p.pass.free, p.pass.prem = season, 0, 0, 0
			p.pass.playMark = int(p.playSec, 0)
		end
		local week = ReturnLogic.weekOf(now)
		if p.league.week ~= week then
			p.league.week, p.league.earned = week, 0
		end
	end
end

--------------------------------------------------------------------------------
-- Rewards
--------------------------------------------------------------------------------
--[[
	Applies a reward table to the profile. ctx = { cashPerMin, rank, mult, nextId, now }.
	Locked crates and spins become cash. Returns a summary; `heat` is for the caller to apply.
]]
function ReturnLogic.applyReward(p: any, reward: any, ctx: any): any
	CollectionLogic.ensure(p)
	local out = { coins = 0, text = reward.text }
	local rank = ctx.rank or 0
	local cashMin = reward.cashMin or 0
	if reward.crate then
		if Collection.unlocked("crates", rank) then
			local ok = CollectionLogic.addCrate(p, reward.crate, ctx.now)
			out.crate = if ok then reward.crate else nil
			out.fragments = if ok then nil else Collection.Crates[reward.crate].fragments
		else
			cashMin += Return.LockedCashMin[reward.crate] or 10
		end
	end
	if reward.spins then
		if Collection.unlocked("spin", rank) then
			p.bonusSpins = int(p.bonusSpins, 0) + reward.spins
			out.spins = reward.spins
		else
			cashMin += Return.LockedCashMin.spin * reward.spins
		end
	end
	if reward.luckSec then
		p.luckUntil = math.max(int(p.luckUntil, 0), ctx.now) + reward.luckSec
	end
	if reward.royalSeal then
		p.royalSeal = true
		out.royalSeal = true
	end
	if reward.relic and ctx.nextId then
		out.weapon = CollectionLogic.grantRelic(p, reward.relic, ctx.mult, ctx.nextId, ctx.now)
	end
	if reward.aura then
		p.aura = reward.aura
	end
	if reward.title then
		p.title = reward.title
	end
	out.heat = reward.heat
	if cashMin > 0 then
		out.coins = math.floor(math.max(0, ctx.cashPerMin or 0) * cashMin)
	end
	return out
end

--------------------------------------------------------------------------------
-- Streak
--------------------------------------------------------------------------------
-- Which streak day a claim today would be, and whether today is still unclaimed.
function ReturnLogic.streakStatus(p: any, now: number): (number, boolean)
	ReturnLogic.ensure(p)
	local today = ReturnLogic.dayOf(now)
	local s = p.streak
	if s.last == today then
		return s.day, false
	end
	if s.last == today - 1 and s.day > 0 then
		return (s.day % #Return.Streak) + 1, true
	end
	return 1, true
end

function ReturnLogic.claimStreak(p: any, now: number): (boolean, any)
	local day, can = ReturnLogic.streakStatus(p, now)
	if not can then
		return false, "AlreadyClaimed"
	end
	p.streak.day = day
	p.streak.last = ReturnLogic.dayOf(now)
	ReturnLogic.addXp(p, Return.Pass.xp.streak)
	return true, { day = day, reward = Return.Streak[day] }
end

--------------------------------------------------------------------------------
-- Daily quests
--------------------------------------------------------------------------------
local function questDef(id: string): any?
	for _, q in Return.Quests do
		if q.id == id then
			return q
		end
	end
	return nil
end
ReturnLogic.questDef = questDef

-- Hands out today's three quests (once per UTC day). seed makes each player's set different.
function ReturnLogic.refreshQuests(p: any, now: number, seed: number?): boolean
	ReturnLogic.ensure(p)
	local today = ReturnLogic.dayOf(now)
	if p.quests.day == today and #p.quests.list > 0 then
		return false
	end
	local rank = int(p.evolutionRank, 0)
	local pool = {}
	for _, q in Return.Quests do
		if rank >= (q.minRank or 0) then
			table.insert(pool, q)
		end
	end
	local rng = Random.new(today * 7919 + (seed or 0))
	local list = {}
	local usedAttr = {}
	while #list < Return.QuestsPerDay and #pool > 0 do
		local q = table.remove(pool, rng:NextInteger(1, #pool))
		-- Only one heat quest a day.
		if not (q.attr and usedAttr[q.attr]) then
			if q.attr then
				usedAttr[q.attr] = true
			end
			table.insert(list, { id = q.id, base = if q.counter then int(p[q.counter], 0) else 0, claimed = false })
		end
	end
	p.quests.day, p.quests.list, p.quests.best, p.quests.bonus = today, list, {}, false
	return true
end

-- Records the best value of an attribute today (heat steps).
function ReturnLogic.noteAttr(p: any, attr: string, value: number)
	ReturnLogic.ensure(p)
	p.quests.best[attr] = math.max(int(p.quests.best[attr], 0), int(value, 0))
end

function ReturnLogic.questProgress(p: any, entry: any): (number, number)
	local q = questDef(entry.id)
	if not q then
		return 0, 1
	end
	local n
	if q.counter then
		n = int(p[q.counter], 0) - int(entry.base, 0)
	else
		n = int(p.quests.best[q.attr], 0)
	end
	return math.clamp(n, 0, q.goal), q.goal
end

function ReturnLogic.claimQuest(p: any, index: any): (boolean, any)
	ReturnLogic.ensure(p)
	local entry = type(index) == "number" and p.quests.list[index]
	if not entry then
		return false, "InvalidQuest"
	end
	if entry.claimed then
		return false, "AlreadyClaimed"
	end
	local n, goal = ReturnLogic.questProgress(p, entry)
	if n < goal then
		return false, "NotDone"
	end
	entry.claimed = true
	ReturnLogic.addXp(p, Return.Pass.xp.quest)
	local allDone = true
	for _, e in p.quests.list do
		allDone = allDone and e.claimed
	end
	local bonus = allDone and not p.quests.bonus
	if bonus then
		p.quests.bonus = true
	end
	return true, { reward = { text = "10 min of cash", cashMin = Return.QuestCashMin }, bonus = if bonus then { text = "All three done: Wooden Crate", crate = Return.AllQuestsCrate } else nil }
end

--------------------------------------------------------------------------------
-- Season pass
--------------------------------------------------------------------------------
function ReturnLogic.addXp(p: any, n: number)
	if type(p.pass) ~= "table" then
		ReturnLogic.ensure(p)
	end
	p.pass.xp = math.min(int(p.pass.xp, 0) + int(n, 0), Return.Pass.tiers * Return.Pass.xpPerTier)
end

function ReturnLogic.tierOf(p: any): number
	return math.min(Return.Pass.tiers, int(p.pass and p.pass.xp, 0) // Return.Pass.xpPerTier)
end

-- Play time XP: 100 XP per 20 minutes played this season.
function ReturnLogic.playXp(p: any)
	ReturnLogic.ensure(p)
	local played = int(p.playSec, 0)
	if played < p.pass.playMark then
		p.pass.playMark = played
	end
	while played - p.pass.playMark >= 1200 do
		p.pass.playMark += 1200
		ReturnLogic.addXp(p, Return.Pass.xp.play20min)
	end
end

function ReturnLogic.claimPass(p: any, tier: any, premium: boolean, ownsPremium: boolean): (boolean, any)
	ReturnLogic.ensure(p)
	if type(tier) ~= "number" or tier ~= math.floor(tier) or tier < 1 or tier > Return.Pass.tiers then
		return false, "InvalidTier"
	end
	if tier > ReturnLogic.tierOf(p) then
		return false, "NotReached"
	end
	if premium and not ownsPremium then
		return false, "NeedsPass"
	end
	local key = if premium then "prem" else "free"
	local bit = bit32.lshift(1, tier - 1)
	if bit32.band(p.pass[key], bit) ~= 0 then
		return false, "AlreadyClaimed"
	end
	p.pass[key] = bit32.bor(p.pass[key], bit)
	return true, if premium then Return.premiumReward(tier) else Return.freeReward(tier)
end

--------------------------------------------------------------------------------
-- League and offline
--------------------------------------------------------------------------------
function ReturnLogic.addLeague(p: any, amount: number, now: number)
	ReturnLogic.ensure(p, now)
	if type(amount) == "number" and amount > 0 and amount == amount and amount < math.huge then
		p.league.earned = math.min(p.league.earned + math.floor(amount), 1e30)
	end
end

-- Offline cash: half of auto income per second, for up to 2 h (12 h with the pass).
function ReturnLogic.offlineCash(autoPerSec: number, gapSec: number, hasPass: boolean): (number, number)
	local o = Return.Offline
	if gapSec < o.minSec or autoPerSec <= 0 then
		return 0, 0
	end
	local secs = math.min(gapSec, if hasPass then o.passMaxSec else o.maxSec)
	return math.floor(autoPerSec * secs * o.efficiency), secs
end

return ReturnLogic
