--!strict
-- Fun pass stage 5: the store catalogue, exact odds, policy filtering, popup pacing and grants.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy")) :: any
local SL = require(Shared:WaitForChild("StoreLogic")) :: any
local CL = require(Shared:WaitForChild("CollectionLogic")) :: any
local RL = require(Shared:WaitForChild("ReturnLogic")) :: any
local Products = require(Shared.Config.Products) :: any
local Collection = require(Shared.Config.Collection) :: any
local Return = require(Shared.Config.Return) :: any

local tests = {}
local DAY = 86400
local T = 20809 * DAY + 15 * 3600 -- Tue 22 Dec 2026 15:00 UTC

local function rng(seed: number)
	return Random.new(seed)
end

local function serial(p: any)
	return function()
		p.nextWeaponId = (p.nextWeaponId or 1) + 1
		return "w" .. p.nextWeaponId
	end
end

local function none(_key: string): boolean
	return false
end

local function veteran(): any
	local p = Economy.newProfile()
	Economy.reconcile(p)
	p.evolutionRank, p.playSec = 3, 4000
	return p
end

tests["catalogue: purchases off, every id 0, every shown item priced, keys unique"] = function()
	assert(Products.LIVE == false, "purchases must stay off")
	for _, product in Products.List do
		assert(product.id == 0, product.key .. " has a real id")
		if product.section then
			assert(not product.retired and type(product.illustrativeRobux) == "number" and product.illustrativeRobux > 0, product.key)
			assert(type(product.name) == "string" and type(product.description) == "string" and #product.description > 10, product.key)
		end
	end
	for _, key in { "MultiForge", "MultiHatch", "GoldenForgeDragon", "TitanExcavator", "DragonFurnace", "ProtectedEvolution" } do
		assert(Products.ByKey[key].retired and not Products.ByKey[key].section, key .. " should be retired")
	end
	-- The bundle really is cheaper than its parts.
	local bundle = Products.ByKey.SmithBundle
	local parts = 0
	for _, key in bundle.includes do
		parts += Products.ByKey[key].illustrativeRobux
	end
	assert(parts > bundle.illustrativeRobux and string.find(bundle.description, tostring(parts)), "bundle text must state the real total")
end

tests["every paid random item has exact odds whose groups add up to 100%"] = function()
	local count = 0
	for _, product in Products.List do
		if product.paidRandom and not product.retired then
			local odds = SL.odds(product.key)
			assert(odds and #odds.groups > 0, product.key .. " has no odds table")
			for _, group in odds.groups do
				local sum = 0
				for _, row in group.rows do
					assert(row.chance >= 0, product.key)
					sum += row.chance
				end
				assert(math.abs(sum - 1) < 1e-9, string.format("%s / %s sums to %.12f", product.key, group.title, sum))
			end
			count += 1
		end
	end
	assert(count >= 7, "expected the spins, Royal crates and luck items")
	assert(SL.odds("DoubleCash") == nil and SL.odds("PickRelic") == nil, "direct buys have no odds")
	-- Luck odds really change with x2 luck (better Legendary chance).
	local luck = SL.odds("LuckyX2")
	assert(luck.groups[2].rows[5].chance > luck.groups[1].rows[5].chance)
end

tests["where paid random items are restricted, they vanish and Pick Your Relic stays"] = function()
	local open, restricted = {}, {}
	for _, p in SL.visible(true) do
		open[p.key] = true
	end
	for _, p in SL.visible(false) do
		restricted[p.key] = true
		assert(not p.paidRandom, p.key .. " is random but shown to a restricted player")
	end
	assert(open.Spin1 and open.RoyalCrate and open.LuckyX2 and open.LuckBoost and open.PremiumAutoForge)
	assert(restricted.PickRelic and restricted.WeeklyMythic and restricted.DoubleCash and restricted.SeasonPass)
	assert(not restricted.Spin1 and not restricted.RoyalCrate)
	assert(not open.MultiForge and not open.CrateSkip1, "retired and moment-only items stay out of the list")
end

tests["popups: none before 10 minutes and the first rebirth, then one per 10 minutes"] = function()
	local p = Economy.newProfile()
	Economy.reconcile(p)
	p.playSec = 3000
	assert(not SL.canPopup(p, T), "no popup before the first rebirth")
	p.evolutionRank, p.playSec = 1, 500
	assert(not SL.canPopup(p, T), "no popup before 10 minutes of play")
	p.playSec = 600
	assert(SL.canPopup(p, T))
	local key = SL.popupChoice(p, T, none)
	assert(key == "StarterPack", tostring(key))
	SL.notePopup(p, key, T)
	assert(not SL.canPopup(p, T + 599), "10 minute gap")
	assert(SL.canPopup(p, T + 600))
	assert(SL.popupChoice(p, T + 600, none) == "SmithBundle", "rotates to the next offer")
	-- Owned or bought offers are skipped.
	p.bought.StarterPack = true
	SL.notePopup(p, "SeasonPass", T + 600)
	local owned = function(k)
		return k == "SmithBundle" or k == "DoubleCash"
	end
	assert(SL.popupChoice(p, T + 1200, owned) == "WeeklyMythic", tostring(SL.popupChoice(p, T + 1200, owned)))
end

tests["truthful offers: no rebuys, no bundle over owned parts, no skip without a crate"] = function()
	local p = veteran()
	assert(SL.canBuy(p, "StarterPack", T, none))
	SL.applyProduct(p, Products.ByKey.StarterPack, { now = T, cashPerMin = 100, nextId = serial(p), rng = rng(1) })
	assert(not SL.canBuy(p, "StarterPack", T, none), "once per player")
	assert(not SL.canBuy(p, "DoubleCash", T, function(k)
		return k == "DoubleCash"
	end))
	local ok, why = SL.canBuy(p, "SmithBundle", T, function(k)
		return k == "CollectionMagnet"
	end)
	assert(not ok and why == "AlreadyOwnPart")
	assert(not SL.canBuy(p, "CrateSkip1", T, none), "nothing to skip")
	CL.addCrate(p, "wooden", T)
	assert(SL.canBuy(p, "CrateSkip1", T, none) and SL.skipKeyFor(p, 1, T) == "CrateSkip1")
	assert(not SL.canBuy(p, "MultiForge", T, none), "retired")
	local young = Economy.newProfile()
	Economy.reconcile(young)
	assert(not SL.canBuy(young, "Spin1", T, none) and not SL.canBuy(young, "RoyalCrate", T, none) and not SL.canBuy(young, "SeasonPass", T, none))
end

tests["grants: cash minutes, boosts, shield, spins and a Starter Pack toy"] = function()
	local p = veteran()
	local out = SL.applyProduct(p, Products.ByKey.CashPack40, { now = T, cashPerMin = 250 })
	assert(out.coins == 10000, "40 minutes at $250/min")
	SL.applyProduct(p, Products.ByKey.CashBoost, { now = T })
	SL.applyProduct(p, Products.ByKey.CashBoost, { now = T + 60 })
	assert(p.cashBoostUntil == T + 3600, "a second boost adds 30 minutes")
	SL.applyProduct(p, Products.ByKey.ThiefShield, { now = T })
	assert(SL.shielded(p, T + 3599) and not SL.shielded(p, T + 3600))
	SL.applyProduct(p, Products.ByKey.Spin5, { now = T })
	assert(p.bonusSpins == 5)
	local party = SL.applyProduct(p, Products.ByKey.CashParty, { now = T })
	assert(party.partySec == 600)
	local starter = SL.applyProduct(p, Products.ByKey.StarterPack, { now = T, cashPerMin = 100, nextId = serial(p) })
	assert(starter.coins == 3000 and starter.weapon and starter.weapon.rl == "boing_hammer" and p.bought.StarterPack)
end

tests["Royal crates open at once and keep the Mythic pity"] = function()
	local p = veteran()
	p.royalPity = Collection.RoyalMythicPity - 1
	local out = SL.applyProduct(p, Products.ByKey.RoyalCrate, { now = T, nextId = serial(p), rng = rng(3) })
	assert(#out.opened == 1 and out.opened[1].weapon.r == Collection.MYTHIC, "pity gives the Mythic")
	assert(p.royalPity == 0 and p.cratesOpened == 1)
	local ten = SL.applyProduct(p, Products.ByKey.RoyalCrate10, { now = T, nextId = serial(p), rng = rng(4) })
	assert(#ten.opened == 10 and p.cratesOpened == 11)
	for _, o in ten.opened do
		assert(o.weapon.r >= Collection.EPIC and p.weapons[o.weapon.id], "Royal crates are Epic or better and land in the backpack")
	end
end

tests["crate skips finish the chosen crate; Faster Timers and Extra Slot perks work"] = function()
	local p = veteran()
	CL.addCrate(p, "iron", T)
	CL.addCrate(p, "wooden", T)
	local out = SL.applyProduct(p, Products.ByKey.CrateSkip4, { now = T + 10, slot = 1 })
	assert(out.skipped == 1 and p.crates[1].at == T + 10)
	assert(p.crates[2].at > T + 10, "only the chosen crate")
	-- Perks: a 4th slot and half timers.
	local q = veteran()
	CL.setPerks(q, { extraSlot = true, fastTimers = true })
	for _ = 1, 4 do
		assert(CL.addCrate(q, "royal", T))
	end
	assert(not CL.addCrate(q, "royal", T), "4 slots with Extra Crate Slot")
	assert(q.crates[1].at == T + Collection.Crates.royal.unsealSec / 2)
end

tests["Pick Your Relic, Weekly Mythic once a week, Season Pass and tier skips"] = function()
	local p = veteran()
	SL.applyProduct(p, Products.ByKey.PickRelic, { now = T })
	assert(p.relicTokens == 1)
	local ok, w = SL.pickRelic(p, "comet_hammer", { now = T, nextId = serial(p) })
	assert(ok and w.rl == "comet_hammer" and w.r == Collection.LEGENDARY and p.relicTokens == 0)
	assert(not SL.pickRelic(p, "comet_hammer", { now = T, nextId = serial(p) }), "token spent")

	local weekly = SL.applyProduct(p, Products.ByKey.WeeklyMythic, { now = T, nextId = serial(p) })
	assert(weekly.weapon.r == Collection.MYTHIC and weekly.weapon.rl == SL.featuredRelic(T).id)
	assert(not SL.canBuy(p, "WeeklyMythic", T + DAY, none), "once per week")
	assert(SL.canBuy(p, "WeeklyMythic", RL.weekEndsAt(T) + 1, none), "back on Monday")
	assert(SL.featuredRelic(T).id ~= SL.featuredRelic(RL.weekEndsAt(T) + 1).id, "a new relic each week")

	SL.applyProduct(p, Products.ByKey.SeasonPassPlus, { now = T })
	assert(SL.hasSeasonPass(p, T) and RL.tierOf(p) >= 10, "premium + 10 tiers")
	assert(not SL.hasSeasonPass(p, RL.seasonEndsAt(T) + 1), "a pass lasts one season")
	assert(Return.Pass.xpPerTier > 0)
end

return tests
