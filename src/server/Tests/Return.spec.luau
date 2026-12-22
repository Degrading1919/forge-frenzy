--!strict
-- Fun pass stage 4: streak, daily quests, offline cash, weekend, league and season pass.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy")) :: any
local RL = require(Shared:WaitForChild("ReturnLogic")) :: any
local CL = require(Shared:WaitForChild("CollectionLogic")) :: any
local Return = require(Shared.Config.Return) :: any

local tests = {}
local DAY = 86400
-- Tuesday 22 December 2026, 15:00 UTC.
local T = 20809 * DAY + 15 * 3600

tests["UTC calendar: weekday, weekend, week start and month season"] = function()
	assert(RL.weekday(T) == 1, "22 Dec 2026 is a Tuesday: " .. RL.weekday(T))
	assert(not RL.isWeekend(T) and RL.isWeekend(T + 4 * DAY) and RL.isWeekend(T + 5 * DAY) and not RL.isWeekend(T + 6 * DAY))
	-- The week ends next Monday 00:00 UTC.
	assert(RL.weekEndsAt(T) == (20809 + 6) * DAY, tostring(RL.weekEndsAt(T)))
	assert(RL.weekOf(T + 6 * DAY - 15 * 3600) == RL.weekOf(T) + 1)
	assert(RL.seasonOf(T) == 2026 * 12 + 11)
	assert(RL.seasonEndsAt(T) == (20809 + 10) * DAY, "season ends 1 Jan 2027")
	assert(RL.seasonOf(0) == 1970 * 12)
end

tests["the streak climbs day by day, wraps after 7 and restarts after a missed day"] = function()
	local p = Economy.newProfile()
	for d = 1, 7 do
		local ok, res = RL.claimStreak(p, T + (d - 1) * DAY)
		assert(ok and res.day == d, "day " .. d)
		assert(not RL.claimStreak(p, T + (d - 1) * DAY + 60), "only once a day")
	end
	assert(Return.Streak[7].royalSeal)
	local ok, res = RL.claimStreak(p, T + 7 * DAY)
	assert(ok and res.day == 1, "wraps to day 1")
	local _, res2 = RL.claimStreak(p, T + 8 * DAY)
	assert(res2.day == 2)
	local _, res3 = RL.claimStreak(p, T + 10 * DAY)
	assert(res3.day == 1, "a missed day restarts the calendar")
end

tests["locked crates and spins turn into cash; unlocked ones go on the shelf"] = function()
	local p = Economy.newProfile()
	local ctx = { cashPerMin = 100, rank = 0, now = T }
	local out = RL.applyReward(p, Return.Streak[1], ctx)
	assert(out.coins == 100 * (10 + Return.LockedCashMin.wooden) and #p.crates == 0, tostring(out.coins))
	local out2 = RL.applyReward(p, Return.Streak[4], ctx)
	assert(out2.coins == 100 * 2 * Return.LockedCashMin.spin and (p.bonusSpins or 0) == 0)
	ctx.rank = 2
	local out3 = RL.applyReward(p, Return.Streak[7], ctx)
	assert(out3.crate == "royal" and #p.crates == 1 and p.royalSeal == true)
	RL.applyReward(p, Return.Streak[4], ctx)
	assert(p.bonusSpins == 2)
end

tests["bonus spins don't restart the free spin timer"] = function()
	local p = Economy.newProfile()
	CL.ensure(p)
	p.spinAt = T + 3600
	p.bonusSpins = 1
	local rng = { NextNumber = function() return 0.1 end, NextInteger = function(_, a) return a end }
	assert(CL.spin(p, T, rng))
	assert(p.bonusSpins == 0 and p.spinAt == T + 3600 and p.spinsTotal == 1)
	assert(not CL.spin(p, T, rng))
end

tests["three daily quests, different heat goals, progress from counters and a bonus crate"] = function()
	local p = Economy.newProfile()
	RL.refreshQuests(p, T, 42)
	assert(#p.quests.list == 3)
	local heat = 0
	for _, e in p.quests.list do
		local q = RL.questDef(e.id)
		assert(q and (q.minRank or 0) == 0, "no locked quests at rank 0: " .. e.id)
		if q.attr then
			heat += 1
		end
	end
	assert(heat <= 1, "only one heat quest a day")
	assert(not RL.refreshQuests(p, T + 3600, 42), "same day keeps the quests")
	-- Finish all three.
	p.weaponsForged += 50
	p.weaponsSold += 50
	p.meteorsDelivered += 5
	p.playSec += 2000
	RL.noteAttr(p, "HeatStep", 4)
	local bonus = 0
	for i = 1, 3 do
		local ok, res = RL.claimQuest(p, i)
		assert(ok, tostring(res))
		if res.bonus then
			bonus += 1
		end
	end
	assert(bonus == 1, "all three done gives one crate")
	assert(p.pass.xp == 3 * Return.Pass.xp.quest)
	assert(RL.refreshQuests(p, T + DAY, 42), "a new day brings new quests")
	local ok, why = RL.claimQuest(p, 1)
	assert(not ok and why == "NotDone")
end

tests["season pass: tiers from XP, each claimed once, premium needs the pass, resets monthly"] = function()
	local p = Economy.newProfile()
	RL.ensure(p, T)
	RL.addXp(p, 1250)
	assert(RL.tierOf(p) == 2)
	assert(RL.claimPass(p, 1, false, false))
	assert(not RL.claimPass(p, 1, false, false))
	local ok, why = RL.claimPass(p, 3, false, false)
	assert(not ok and why == "NotReached")
	local ok2, why2 = RL.claimPass(p, 2, true, false)
	assert(not ok2 and why2 == "NeedsPass")
	assert(RL.claimPass(p, 2, true, true))
	RL.addXp(p, 1e9)
	assert(RL.tierOf(p) == 30)
	RL.ensure(p, T + 10 * DAY)
	assert(p.pass.xp == 0 and p.pass.free == 0, "a new month starts a new season")
	for tier = 1, 30 do
		assert(Return.freeReward(tier).text and Return.premiumReward(tier).text)
	end
end

tests["play time gives 100 pass XP per 20 minutes"] = function()
	local p = Economy.newProfile()
	RL.ensure(p, T)
	p.playSec += 2500
	RL.playXp(p)
	assert(p.pass.xp == 200, tostring(p.pass.xp))
end

tests["offline cash is half of auto income, capped at 2 hours (12 with the pass)"] = function()
	assert(RL.offlineCash(10, 60, false) == 0, "short gaps pay nothing")
	local cash, secs = RL.offlineCash(10, 3600, false)
	assert(cash == 18000 and secs == 3600)
	local cash2, secs2 = RL.offlineCash(10, 86400, false)
	assert(secs2 == 7200 and cash2 == 36000)
	local _, secs3 = RL.offlineCash(10, 86400, true)
	assert(secs3 == 12 * 3600)
end

tests["the league counts this week's cash and resets on Monday"] = function()
	local p = Economy.newProfile()
	RL.addLeague(p, 500, T)
	RL.addLeague(p, 0 / 0, T)
	RL.addLeague(p, -5, T)
	assert(p.league.earned == 500)
	RL.addLeague(p, 100, RL.weekEndsAt(T) + 1)
	assert(p.league.earned == 100)
end

tests["old saves get safe return fields"] = function()
	local p = Economy.newProfile()
	p.streak = "x"
	p.quests = { list = 5 }
	p.pass = { xp = -3 }
	p.autoPerSec = 0 / 0
	Economy.reconcile(p)
	assert(p.streak.day == 0 and type(p.quests.list) == "table" and p.pass.xp == 0 and p.autoPerSec == 0)
end

return tests
