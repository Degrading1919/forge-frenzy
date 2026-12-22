--!strict
--[[
	StoreLogic (fun pass, stage 5): pure store rules. What the store shows a player, the exact
	odds of every paid random item, popup pacing, whether a product makes sense to buy right
	now, and what a bought product does to the profile. Server services call these; the client
	uses `visible` and `odds` so the screens match the server; tests run them under Lune.

	Nothing here prompts a purchase: MonetizationService does that, and only when
	Products.LIVE is true and the product has a real id.
]]
local Config = script.Parent.Config
local Products = require(Config.Products) :: any
local Collection = require(Config.Collection) :: any
local Fun = require(Config.Fun) :: any
local Return = require(Config.Return) :: any
local Balance = require(Config.Balance) :: any
local ForgeMath = require(script.Parent.ForgeMath) :: any
local CollectionLogic = require(script.Parent.CollectionLogic) :: any
local ReturnLogic = require(script.Parent.ReturnLogic) :: any

local StoreLogic = {}

-- Popup rules (Collin's brief): nothing big before 10 minutes of play AND the first rebirth,
-- then at most one every 10 minutes. Moment offers are small inline buttons, not popups.
StoreLogic.PopupFirstPlaySec = 600
StoreLogic.PopupMinRank = 1
StoreLogic.PopupGapSec = 600
StoreLogic.PopupOrder = { "StarterPack", "SmithBundle", "WeeklyMythic", "SeasonPass" }

local function int(v: any, fallback: number): number
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return fallback
	end
	return math.max(0, math.floor(v))
end

function StoreLogic.ensure(p: any)
	p.cashBoostUntil = int(p.cashBoostUntil, 0)
	p.shieldUntil = int(p.shieldUntil, 0)
	p.relicTokens = math.min(int(p.relicTokens, 0), 50)
	p.weeklyMythicWeek = int(p.weeklyMythicWeek, 0)
	p.lastPopupAt = int(p.lastPopupAt, 0)
	p.popupIndex = int(p.popupIndex, 0)
	if type(p.bought) ~= "table" then
		p.bought = {}
	end
	for k, v in p.bought do
		if type(k) ~= "string" or v ~= true then
			p.bought[k] = nil
		end
	end
end

--------------------------------------------------------------------------------
-- What the store shows
--------------------------------------------------------------------------------
-- Products on sale for a player, in catalogue order. Paid random items are left out entirely
-- where PolicyService restricts them (Pick Your Relic stays: it is a direct buy).
function StoreLogic.visible(allowedPaidRandom: boolean): { any }
	local out = {}
	for _, product in Products.List do
		if product.section and not product.retired and (allowedPaidRandom or not product.paidRandom) then
			table.insert(out, product)
		end
	end
	return out
end

-- This week's Weekly Mythic relic (changes Monday 00:00 UTC).
function StoreLogic.featuredRelic(now: number): any
	local week = ReturnLogic.weekOf(now)
	return Collection.Relics[(week % #Collection.Relics) + 1]
end

--------------------------------------------------------------------------------
-- Odds (shown before any paid random item can be bought)
--------------------------------------------------------------------------------
local function rarityName(r: number): string
	return Balance.forge.rarity.names[r] or tostring(r)
end

local function forgeGroup(title: string, luck: number): any
	local rows = {}
	for _, row in ForgeMath.oddsTable(luck).rarity do
		table.insert(rows, { name = row.name, chance = row.chance })
	end
	return { title = title, rows = rows }
end

local function mutationGroup(title: string, mutateChance: number): any
	local total = Fun.mutateChance()
	local rows = { { name = "No mutation", chance = 1 - mutateChance } }
	for _, m in Fun.Mutations do
		table.insert(rows, { name = string.format("%s (x%s value)", m.id, tostring(m.mult)), chance = mutateChance * m.chance / total })
	end
	return { title = title, rows = rows }
end

--[[
	Exact odds for a paid random product: { groups = { { title, rows = { {name, chance} } } },
	notes = { string } }. Every group's chances add up to exactly 1. nil for direct buys.
]]
function StoreLogic.odds(key: string): any?
	local product = Products.ByKey[key]
	if not product or not product.paidRandom then
		return nil
	end
	local g = product.grants or {}
	if g.spins then
		local rows = {}
		for _, row in Collection.Spin do
			table.insert(rows, { name = row.text, chance = row.chance })
		end
		return {
			groups = { { title = "Each spin", rows = rows } },
			notes = { "Every spin rolls on its own. Crates and luck you win go to your shelf and forge." },
		}
	end
	if g.royalCrates then
		local rarityRows = {}
		for _, row in CollectionLogic.crateOdds("royal") do
			if row.chance > 0 then
				table.insert(rarityRows, { name = rarityName(row.rarity), chance = row.chance })
			end
		end
		local relicRows = {}
		for _, relic in Collection.Relics do
			table.insert(relicRows, { name = relic.name, chance = 1 / #Collection.Relics })
		end
		return {
			groups = {
				{ title = "Rarity", rows = rarityRows },
				{ title = "Which relic", rows = relicRows },
				mutationGroup("Mutation", Collection.relicMutateChance),
			},
			notes = {
				string.format("Mythic is guaranteed by your %dth Royal crate in a row without one.", Collection.RoyalMythicPity),
				"Rarity, relic and mutation roll separately.",
			},
		}
	end
	local free = ForgeMath.autoLuck("free")
	local maxLuck = ForgeMath.MAX_LUCK
	if key == "LuckyX2" or key == "LuckBoost" then
		return {
			groups = {
				forgeGroup(string.format("Free auto forge now (luck %sx)", tostring(free)), free),
				forgeGroup(string.format("Free auto forge with x2 luck (luck %sx)", tostring(math.min(free * 2, maxLuck))), free * 2),
			},
			notes = {
				string.format("Luck is capped at %sx. Skilled hammering already reaches the cap, so x2 luck adds nothing there.", tostring(maxLuck)),
				"Mutation chances are not changed by luck.",
				"Lucky x2 and a Luck Boost multiply, still up to the cap.",
			},
		}
	end
	if key == "PremiumAutoForge" then
		local premium = ForgeMath.autoLuck("premium")
		return {
			groups = {
				forgeGroup(string.format("Free auto forge (luck %sx)", tostring(free)), free),
				forgeGroup(string.format("Premium auto forge (luck %sx)", tostring(premium)), premium),
			},
			notes = { "Mutation chances are not changed by luck." },
		}
	end
	-- Any other paid random item must get its own table before it can go on sale.
	return { groups = {}, notes = { "Odds not available" } }
end

--------------------------------------------------------------------------------
-- Popup pacing
--------------------------------------------------------------------------------
function StoreLogic.canPopup(p: any, now: number): (boolean, string?)
	StoreLogic.ensure(p)
	if int(p.playSec, 0) < StoreLogic.PopupFirstPlaySec then
		return false, "TooEarly"
	end
	if int(p.evolutionRank, 0) < StoreLogic.PopupMinRank then
		return false, "BeforeRebirth"
	end
	if now - p.lastPopupAt < StoreLogic.PopupGapSec then
		return false, "TooSoon"
	end
	return true, nil
end

-- The next popup offer for this player, rotating through PopupOrder and skipping anything
-- they already own or can't buy. `owns(key)` answers pass ownership.
function StoreLogic.popupChoice(p: any, now: number, owns: (string) -> boolean): string?
	StoreLogic.ensure(p)
	local n = #StoreLogic.PopupOrder
	for i = 0, n - 1 do
		local key = StoreLogic.PopupOrder[((p.popupIndex + i) % n) + 1]
		if StoreLogic.canBuy(p, key, now, owns) then
			return key
		end
	end
	return nil
end

-- Records that a popup was really shown (the client tells the server once it is on screen).
function StoreLogic.notePopup(p: any, key: string, now: number)
	StoreLogic.ensure(p)
	p.lastPopupAt = now
	local index = table.find(StoreLogic.PopupOrder, key)
	if index then
		p.popupIndex = index % #StoreLogic.PopupOrder
	end
end

--------------------------------------------------------------------------------
-- Can this be bought right now? (truthful offers: never sell something that does nothing)
--------------------------------------------------------------------------------
function StoreLogic.canBuy(p: any, key: string, now: number, owns: (string) -> boolean, slot: any?): (boolean, string?)
	StoreLogic.ensure(p)
	local product = Products.ByKey[key]
	if not product or product.retired then
		return false, "InvalidProduct"
	end
	if product.kind == "pass" and owns(key) then
		return false, "AlreadyOwned"
	end
	if product.includes then
		for _, inner in product.includes do
			if owns(inner) then
				-- Never sell a bundle to someone who already owns part of it at the full price.
				return false, "AlreadyOwnPart"
			end
		end
	end
	if product.once and p.bought[key] then
		return false, "AlreadyBought"
	end
	local g = product.grants or {}
	local rank = int(p.evolutionRank, 0)
	if g.weeklyMythic and p.weeklyMythicWeek == ReturnLogic.weekOf(now) then
		return false, "AlreadyBought"
	end
	if g.seasonPass and owns("SeasonPass") then
		return false, "AlreadyOwned"
	end
	if g.seasonPass and rank < 1 then
		return false, "PassLocked"
	end
	if g.spins and not Collection.unlocked("spin", rank) then
		return false, "SpinLocked"
	end
	if g.spins and int(p.bonusSpins, 0) + g.spins > CollectionLogic.MaxBonusSpins then
		return false, "TooManySpins"
	end
	if (g.royalCrates or g.skipSec or key == "ExtraCrateSlot" or key == "FasterTimers") and not Collection.unlocked("crates", rank) then
		return false, "CratesLocked"
	end
	if g.skipSec and not CollectionLogic.skipTarget(p, now, g.skipSec, slot) then
		return false, "NoCrateToSkip"
	end
	return true, nil
end

-- The cheapest crate skip that finishes `slot` (moment offer on a waiting crate).
function StoreLogic.skipKeyFor(p: any, slot: number, now: number): string?
	local crate = p.crates and p.crates[slot]
	if not crate or crate.at <= now then
		return nil
	end
	local left = crate.at - now
	for _, key in { "CrateSkip1", "CrateSkip4", "CrateSkip12" } do
		if left <= Products.ByKey[key].grants.skipSec then
			return key
		end
	end
	return nil
end

--------------------------------------------------------------------------------
-- What a purchase does
--------------------------------------------------------------------------------
--[[
	Applies a bought product's store grants (companions, coins and rebirth charges are done by
	MonetizationService). ctx = { now, cashPerMin, mult, nextId, rng, slot }.
	Returns a summary for the reveal: { coins, spins?, opened?, weapon?, partySec?, skipped? }.
	Coins are returned, not added: the caller pays them through the economy.
]]
function StoreLogic.applyProduct(p: any, product: any, ctx: any): any
	StoreLogic.ensure(p)
	CollectionLogic.ensure(p)
	local now = ctx.now
	local g = product.grants or {}
	local out = { coins = 0, key = product.key } :: any
	if g.cashMin then
		out.coins += math.floor(math.max(0, ctx.cashPerMin or 0) * g.cashMin)
	end
	if g.cashBoostSec then
		p.cashBoostUntil = math.max(p.cashBoostUntil, now) + g.cashBoostSec
	end
	if g.luckSec then
		p.luckUntil = math.max(int(p.luckUntil, 0), now) + g.luckSec
	end
	if g.shieldSec then
		p.shieldUntil = math.max(p.shieldUntil, now) + g.shieldSec
	end
	if g.partySec then
		out.partySec = g.partySec
	end
	if g.spins then
		p.bonusSpins = math.min(CollectionLogic.MaxBonusSpins, int(p.bonusSpins, 0) + g.spins)
		out.spins = g.spins
	end
	if g.royalCrates then
		out.opened = {}
		for _ = 1, g.royalCrates do
			table.insert(out.opened, CollectionLogic.openNow(p, "royal", now, ctx.rng, ctx.mult, ctx.nextId))
		end
	end
	if g.skipSec then
		local ok, slot = CollectionLogic.skipCrate(p, now, g.skipSec, ctx.slot)
		if ok then
			out.skipped = slot
		else
			-- The crate opened or vanished between the prompt and the receipt: give a matching
			-- crate that is ready now instead (fragments if the shelf is full).
			local kind = if g.skipSec <= 3600 then "wooden" elseif g.skipSec <= 4 * 3600 then "iron" else "royal"
			local added = CollectionLogic.addCrate(p, kind, now)
			if added then
				p.crates[#p.crates].at = now
			end
			out.crate = kind
		end
	end
	if g.relic and ctx.nextId then
		out.weapon = CollectionLogic.grantRelic(p, g.relic, ctx.mult, ctx.nextId, now)
	end
	if g.relicTokens then
		p.relicTokens = math.min(50, p.relicTokens + g.relicTokens)
		out.relicTokens = p.relicTokens
	end
	if g.weeklyMythic and ctx.nextId then
		local relic = StoreLogic.featuredRelic(now)
		out.weapon = CollectionLogic.grantRelic(p, relic.id, ctx.mult, ctx.nextId, now, Collection.MYTHIC)
		p.weeklyMythicWeek = ReturnLogic.weekOf(now)
	end
	if g.seasonPass then
		ReturnLogic.ensure(p, now)
		p.pass.premiumSeason = ReturnLogic.seasonOf(now)
		out.seasonPass = true
	end
	if g.tierSkips then
		ReturnLogic.ensure(p, now)
		ReturnLogic.addXp(p, g.tierSkips * Return.Pass.xpPerTier)
	end
	if product.once then
		p.bought[product.key] = true
	end
	return out
end

-- Spends a Pick Your Relic token on the chosen relic (Legendary).
function StoreLogic.pickRelic(p: any, relicId: any, ctx: any): (boolean, any)
	StoreLogic.ensure(p)
	CollectionLogic.ensure(p)
	if p.relicTokens <= 0 then
		return false, "NoToken"
	end
	if type(relicId) ~= "string" or not Collection.RelicById[relicId] then
		return false, "InvalidRelic"
	end
	p.relicTokens -= 1
	return true, CollectionLogic.grantRelic(p, relicId, ctx.mult, ctx.nextId, ctx.now, Collection.LEGENDARY)
end

-- Season pass premium owned for the current season.
function StoreLogic.hasSeasonPass(p: any, now: number): boolean
	return type(p.pass) == "table" and p.pass.premiumSeason == ReturnLogic.seasonOf(now)
end

-- Thief Shield bought and still running.
function StoreLogic.shielded(p: any, now: number): boolean
	return int(p.shieldUntil, 0) > now
end

return StoreLogic
