--!strict
--[[
	Return hooks config (fun pass, stage 4): login streak, daily quests, offline earnings,
	Meteor Weekend, the weekly Forge League and the season pass. Pure data.
	All days and weeks are UTC. Rewards a player can't use yet (locked crates or spins) turn
	into cash so nothing is wasted and nothing appears before its unlock step.
]]
local Return = {}

Return.DAY = 86400

-- 7-day streak. Missing a day restarts at day 1. Day 7 gives the Royal Seal (cannot be bought).
Return.Streak = {
	{ day = 1, text = "10 min of cash + Wooden Crate", cashMin = 10, crate = "wooden" },
	{ day = 2, text = "BLAZING heat + a free spin", heat = 50, spins = 1 },
	{ day = 3, text = "Iron Crate", crate = "iron" },
	{ day = 4, text = "Two free spins", spins = 2 },
	{ day = 5, text = "Iron Crate", crate = "iron" },
	{ day = 6, text = "Luck x2 for 30 minutes", luckSec = 1800 },
	{ day = 7, text = "Royal Crate + the ROYAL SEAL", crate = "royal", royalSeal = true },
}

-- Cash given instead of a locked reward, in minutes of income.
Return.LockedCashMin = { wooden = 10, iron = 20, royal = 40, spin = 5 }

-- Three daily quests from this pool. `counter` reads a profile number (progress = value now
-- minus value when the quest was handed out); `attr` reads the best value of a player
-- attribute seen today. minRank keeps quests for systems that aren't unlocked yet away.
Return.Quests = {
	{ id = "forge", text = "Forge 20 weapons", goal = 20, counter = "weaponsForged" },
	{ id = "sell", text = "Sell 15 weapons", goal = 15, counter = "weaponsSold" },
	{ id = "blazing", text = "Get your forge BLAZING", goal = 3, attr = "HeatStep" },
	{ id = "whitehot", text = "Reach WHITE-HOT", goal = 4, attr = "HeatStep" },
	{ id = "meteor", text = "Deliver a meteor chunk", goal = 1, counter = "meteorsDelivered" },
	{ id = "play", text = "Play for 15 minutes", goal = 900, counter = "playSec" },
	{ id = "spin", text = "Spin the Lucky Anvil", goal = 1, counter = "spinsTotal", minRank = 1 },
	{ id = "crate", text = "Open a relic crate", goal = 1, counter = "cratesOpened", minRank = 2 },
}
Return.QuestsPerDay = 3
Return.QuestCashMin = 10
Return.QuestXp = 100
Return.AllQuestsCrate = "wooden"

-- Offline earnings: half of your auto income for up to 2 hours (12 with the season pass).
Return.Offline = { efficiency = 0.5, maxSec = 2 * 3600, passMaxSec = 12 * 3600, minSec = 120 }

-- Meteor Weekend: Saturday and Sunday (UTC), a meteor every 45 seconds.
Return.Weekend = { meteorEverySec = 45 }

-- Forge League: cash earned this week. Weeks start Monday 00:00 UTC.
Return.League = { top = 10, publishSec = 60 }

-- Season pass: a season is one calendar month (UTC). 30 tiers of 500 XP.
Return.Pass = {
	tiers = 30,
	xpPerTier = 500,
	xp = { quest = 100, streak = 50, meteor = 25, spin = 10, crate = 20, play20min = 100, rebirth = 100 },
}

-- Free track: cash, crates and spins. Premium (the paid pass; purchases are off) adds relic toys,
-- a season aura and a season title that says it's a pass, never a rank.
function Return.freeReward(tier: number)
	if tier == 30 then
		return { text = "Royal Crate", crate = "royal" }
	elseif tier % 10 == 0 then
		return { text = "Iron Crate", crate = "iron" }
	elseif tier % 5 == 0 then
		return { text = "Wooden Crate", crate = "wooden" }
	elseif tier % 3 == 0 then
		return { text = "Free spin", spins = 1 }
	end
	return { text = string.format("%d min of cash", 5 + tier), cashMin = 5 + tier }
end

Return.PremiumSpecial = {
	[5] = { text = "Bubble Sword toy", relic = "bubble_sword" },
	[15] = { text = "Frost Axe toy", relic = "frost_axe" },
	[20] = { text = "Season Sparkle aura", aura = "Season Sparkle" },
	[25] = { text = "Comet Hammer toy", relic = "comet_hammer" },
	[30] = { text = "Title: Pass Holder", title = "🎟️ Pass Holder" },
}
function Return.premiumReward(tier: number)
	local special = Return.PremiumSpecial[tier]
	if special then
		return special
	end
	if tier % 10 == 0 then
		return { text = "Iron Crate", crate = "iron" }
	end
	return { text = string.format("%d min of cash", 10 + tier), cashMin = 10 + tier }
end

return Return
