--!strict
--[[
	CollectionLogic (fun pass, stage 3): pure rules for relic crates, the Lucky Anvil spin, pity,
	the Collection Book and the Starforged Blade. Server services call these; tests run them
	under Lune. Time is passed in (`now`, os.time seconds) so nothing here reads a clock.
]]
local Config = script.Parent.Config
local Collection = require(Config.Collection) :: any
local Fun = require(Config.Fun) :: any
local Balance = require(Config.Balance) :: any
local ForgeMath = require(script.Parent.ForgeMath) :: any

local CollectionLogic = {}

type Rng = { NextNumber: (any) -> number, NextInteger: (any, number, number) -> number }

-- Session-only perks from passes (Extra Crate Slot, Faster Timers), set by the server each
-- second. Weak-keyed by profile and never saved.
local perks: { [any]: { extraSlot: boolean?, fastTimers: boolean? } } = setmetatable({}, { __mode = "k" }) :: any
function CollectionLogic.setPerks(p: any, t: any)
	perks[p] = t
end
function CollectionLogic.shelfSlots(p: any): number
	local t = perks[p]
	return Collection.ShelfSlots + (if t and t.extraSlot then 1 else 0)
end
local function unsealFor(p: any, def: any): number
	local t = perks[p]
	return if t and t.fastTimers then math.floor(def.unsealSec / 2) else def.unsealSec
end
CollectionLogic.MaxBonusSpins = 100

local function int(v: any, fallback: number): number
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return fallback
	end
	return math.max(0, math.floor(v))
end

-- Makes every field safe on old or hand-edited saves.
function CollectionLogic.ensure(p: any)
	if type(p.crates) ~= "table" then
		p.crates = {}
	end
	local clean = {}
	for _, c in p.crates do
		if type(c) == "table" and Collection.Crates[c.k] and #clean < Collection.ShelfSlots + 1 then
			table.insert(clean, { k = c.k, at = int(c.at, 0) })
		end
	end
	p.crates = clean
	p.starFragments = int(p.starFragments, 0)
	p.spinAt = int(p.spinAt, 0)
	p.luckUntil = int(p.luckUntil, 0)
	p.royalPity = int(p.royalPity, 0)
	p.forgePity = int(p.forgePity, 0)
	p.whiteHotSec = int(p.whiteHotSec, 0)
	p.bookClaimed = int(p.bookClaimed, 0)
	p.bonusSpins = math.min(int(p.bonusSpins, 0), CollectionLogic.MaxBonusSpins)
	p.spinsTotal = int(p.spinsTotal, 0)
	p.cratesOpened = int(p.cratesOpened, 0)
	if p.aura ~= nil and type(p.aura) ~= "string" then
		p.aura = nil
	end
	if p.title ~= nil and type(p.title) ~= "string" then
		p.title = nil
	end
	p.royalSeal = p.royalSeal == true
	p.starforged = p.starforged == true
	if type(p.book) ~= "table" then
		p.book = {}
	end
	if type(p.book.cr) ~= "table" then
		p.book.cr = {}
	end
	for c = 1, #Balance.weaponClasses do
		p.book.cr[c] = int(p.book.cr[c], 0)
	end
	p.book.rl = int(p.book.rl, 0)
	p.book.mu = int(p.book.mu, 0)
	if p.toy ~= nil and not Collection.RelicById[p.toy] then
		p.toy = nil
	end
end

--------------------------------------------------------------------------------
-- Collection Book
--------------------------------------------------------------------------------
local function bit(n: number): number
	return bit32.lshift(1, n - 1)
end

local function mutationIndex(id: any): number?
	for i, m in Fun.Mutations do
		if m.id == id then
			return i
		end
	end
	return nil
end

-- Records a weapon in the book. Returns true when it was a new entry.
function CollectionLogic.record(p: any, w: any): boolean
	CollectionLogic.ensure(p)
	local before = CollectionLogic.bookCount(p)
	if type(w.c) == "number" and p.book.cr[w.c] ~= nil and type(w.r) == "number" and w.r >= 1 and w.r <= 6 then
		p.book.cr[w.c] = bit32.bor(p.book.cr[w.c], bit(w.r))
	end
	local mi = mutationIndex(w.mu)
	if mi then
		p.book.mu = bit32.bor(p.book.mu, bit(mi))
	end
	local relic = w.rl and Collection.RelicById[w.rl]
	if relic then
		p.book.rl = bit32.bor(p.book.rl, bit(relic.index))
	end
	return CollectionLogic.bookCount(p) > before
end

local function popcount(x: number): number
	local n = 0
	while x ~= 0 do
		n += bit32.band(x, 1)
		x = bit32.rshift(x, 1)
	end
	return n
end

function CollectionLogic.bookTotal(): number
	return #Balance.weaponClasses * 6 + #Collection.Relics + #Fun.Mutations
end

function CollectionLogic.bookCount(p: any): number
	local book = p.book
	if type(book) ~= "table" then
		return 0
	end
	local n = 0
	for _, mask in book.cr or {} do
		n += popcount(int(mask, 0))
	end
	return n + popcount(int(book.rl, 0)) + popcount(int(book.mu, 0))
end

-- Pays every reached milestone not yet paid. Returns the crate kinds granted.
function CollectionLogic.claimBook(p: any, now: number): { string }
	CollectionLogic.ensure(p)
	local granted = {}
	local count = CollectionLogic.bookCount(p)
	while p.bookClaimed < #Collection.BookMilestones do
		local m = Collection.BookMilestones[p.bookClaimed + 1]
		if count < m.at then
			break
		end
		p.bookClaimed += 1
		CollectionLogic.addCrate(p, m.crate, now)
		table.insert(granted, m.crate)
	end
	return granted
end

--------------------------------------------------------------------------------
-- Forge pity
--------------------------------------------------------------------------------
-- Called after each forge roll with a re-roll function. Guarantees a Legendary after
-- ForgeLegendaryPity forges without one; returns the (possibly re-rolled) weapon.
function CollectionLogic.applyForgePity(p: any, weapon: any, reroll: () -> any): any
	p.forgePity = int(p.forgePity, 0)
	if weapon.r < Collection.LEGENDARY and p.forgePity >= Collection.ForgeLegendaryPity - 1 then
		for _ = 1, 400 do
			weapon = reroll()
			if weapon.r >= Collection.LEGENDARY then
				break
			end
		end
	end
	if weapon.r >= Collection.LEGENDARY then
		p.forgePity = 0
	else
		p.forgePity += 1
	end
	return weapon
end

--------------------------------------------------------------------------------
-- Crates
--------------------------------------------------------------------------------
-- Puts a crate on the shelf, unsealing from now. A full shelf turns it into Star Fragments.
function CollectionLogic.addCrate(p: any, kind: string, now: number): (boolean, string?)
	local def = Collection.Crates[kind]
	if not def then
		return false, "InvalidCrate"
	end
	if type(p.crates) ~= "table" then
		p.crates = {}
	end
	if #p.crates >= CollectionLogic.shelfSlots(p) then
		p.starFragments = int(p.starFragments, 0) + def.fragments
		return false, "ShelfFull"
	end
	table.insert(p.crates, { k = kind, at = now + unsealFor(p, def) })
	return true
end

-- Exact odds for a crate, as { {rarity, chance} } summing to 1.
function CollectionLogic.crateOdds(kind: string): { { rarity: number, chance: number } }
	local def = Collection.Crates[kind]
	local out = {}
	for r = Collection.RARE, Collection.MYTHIC do
		table.insert(out, { rarity = r, chance = def.odds[r] or 0 })
	end
	return out
end

local function pickRarity(u: number, odds: { [number]: number }): number
	local acc = 0
	for r = Collection.RARE, Collection.MYTHIC do
		acc += odds[r] or 0
		if u < acc then
			return r
		end
	end
	return Collection.MYTHIC
end

local function makeRelic(p: any, relic: any, rarity: number, rng: Rng, mult: number?, id: string, now: number): any
	local tier = math.clamp(int(p.unlockedTier, 1), 1, 32)
	local quality = 3
	local w = {
		id = id,
		m = tier,
		c = relic.class,
		q = quality,
		r = rarity,
		d = ForgeMath.designsFor(relic.class, rarity)[1], -- reuse the class model; rl names the relic
		rl = relic.id,
		v = ForgeMath.valueFor(tier, rarity, quality, false, 0, relic.class, mult),
		ts = now,
	} :: any
	if rng and rng:NextNumber() < Collection.relicMutateChance then
		-- Pick a mutation in the same proportions as the forge table.
		local total = Fun.mutateChance()
		local u = rng:NextNumber() * total
		local acc = 0
		for _, m in Fun.Mutations do
			acc += m.chance
			if u < acc then
				w.mu = m.id
				w.v = math.floor(w.v * m.mult)
				break
			end
		end
	end
	return w
end

-- Rolls the relic weapon inside a crate kind for this player.
function CollectionLogic.rollRelic(p: any, kind: string, rng: Rng, mult: number?, id: string, now: number): any
	local def = Collection.Crates[kind]
	local rarity = pickRarity(rng:NextNumber(), def.odds)
	if kind == "royal" then
		if rarity < Collection.MYTHIC and int(p.royalPity, 0) >= Collection.RoyalMythicPity - 1 then
			rarity = Collection.MYTHIC
		end
		p.royalPity = if rarity == Collection.MYTHIC then 0 else int(p.royalPity, 0) + 1
	end
	local relic = Collection.Relics[rng:NextInteger(1, #Collection.Relics)]
	return makeRelic(p, relic, rarity, rng, mult, id, now)
end

-- A chosen relic (season pass, Pick Your Relic, Weekly Mythic), Epic unless `rarity` says
-- otherwise, no mutation. Goes straight into the backpack.
function CollectionLogic.grantRelic(p: any, relicId: string, mult: number?, nextId: () -> string, now: number, rarity: number?): any?
	local relic = Collection.RelicById[relicId]
	if not relic then
		return nil
	end
	local w = makeRelic(p, relic, rarity or Collection.EPIC, nil :: any, mult, nextId(), now)
	p.highestWeaponValue = math.max(tonumber(p.highestWeaponValue) or 0, w.v)
	p.weapons[w.id] = w
	CollectionLogic.record(p, w)
	return w
end

-- Opens a ready crate in `slot`. The relic goes into the backpack (even when full: it's a prize).
function CollectionLogic.openCrate(p: any, slot: any, now: number, rng: Rng, mult: number?, nextId: () -> string): (boolean, any)
	CollectionLogic.ensure(p)
	if type(slot) ~= "number" or slot ~= math.floor(slot) or not p.crates[slot] then
		return false, "InvalidSlot"
	end
	local crate = p.crates[slot]
	if now < crate.at then
		return false, "NotReady"
	end
	table.remove(p.crates, slot)
	return true, CollectionLogic.openNow(p, crate.k, now, rng, mult, nextId)
end

-- Opens a crate of `kind` straight away (shelf crates once ready, bought Royal crates).
function CollectionLogic.openNow(p: any, kind: string, now: number, rng: Rng, mult: number?, nextId: () -> string): any
	CollectionLogic.ensure(p)
	p.cratesOpened = int(p.cratesOpened, 0) + 1
	local def = Collection.Crates[kind]
	local w = CollectionLogic.rollRelic(p, kind, rng, mult, nextId(), now)
	p.weapons[w.id] = w
	p.starFragments += def.fragments
	p.highestWeaponValue = math.max(tonumber(p.highestWeaponValue) or 0, w.v)
	CollectionLogic.record(p, w)
	return { weapon = w, fragments = def.fragments, kind = kind }
end

-- The shelf crate a skip with up to `maxLeft` seconds would finish: `slot` when it fits,
-- otherwise the waiting crate with the most time left that still fits. nil when none fits.
function CollectionLogic.skipTarget(p: any, now: number, maxLeft: number, slot: any?): number?
	CollectionLogic.ensure(p)
	local function fits(i: number): boolean
		local c = p.crates[i]
		return c ~= nil and c.at > now and c.at - now <= maxLeft
	end
	if type(slot) == "number" and fits(slot) then
		return slot
	end
	local best, bestLeft = nil, -1
	for i, c in p.crates do
		if fits(i) and c.at - now > bestLeft then
			best, bestLeft = i, c.at - now
		end
	end
	return best
end

function CollectionLogic.skipCrate(p: any, now: number, maxLeft: number, slot: any?): (boolean, number?)
	local target = CollectionLogic.skipTarget(p, now, maxLeft, slot)
	if not target then
		return false, nil
	end
	p.crates[target].at = now
	return true, target
end

--------------------------------------------------------------------------------
-- Lucky Anvil
--------------------------------------------------------------------------------
function CollectionLogic.spinOdds(): { any }
	return Collection.Spin
end

function CollectionLogic.canSpin(p: any, now: number): boolean
	return int(p.spinAt, 0) <= now or int(p.bonusSpins, 0) > 0
end

-- Rolls a prize and applies the profile-level part (crates, fragments, luck, timer).
-- Cash and heat are applied by the caller, which knows the player's income.
function CollectionLogic.spin(p: any, now: number, rng: Rng, everySec: number?): (boolean, any)
	CollectionLogic.ensure(p)
	if not CollectionLogic.canSpin(p, now) then
		return false, "NotReady"
	end
	local u = rng:NextNumber()
	local acc = 0
	local prize = Collection.Spin[#Collection.Spin]
	local index = #Collection.Spin
	for i, row in Collection.Spin do
		acc += row.chance
		if u < acc then
			prize, index = row, i
			break
		end
	end
	-- The free timer is used first; bonus spins (streak, pass) don't restart it.
	if int(p.spinAt, 0) <= now then
		p.spinAt = now + (everySec or Collection.SpinEverySec)
	else
		p.bonusSpins -= 1
	end
	p.spinsTotal += 1
	if prize.crate then
		CollectionLogic.addCrate(p, prize.crate, now)
	end
	if prize.fragments then
		p.starFragments += prize.fragments
	end
	if prize.luckSec then
		p.luckUntil = math.max(p.luckUntil, now) + prize.luckSec
	end
	return true, { prize = prize, index = index }
end

--------------------------------------------------------------------------------
-- Starforged Blade
--------------------------------------------------------------------------------
function CollectionLogic.dreamProgress(p: any): { { id: string, value: number, goal: number, done: boolean } }
	local values = {
		meteorCore = int(p.meteorsDelivered, 0),
		heartEmber = int(p.whiteHotSec, 0),
		royalSeal = if p.royalSeal == true then 1 else 0,
		starShard = int(p.starFragments, 0),
		mastersMark = int(p.evolutionRank, 0),
	}
	local out = {}
	for _, part in Collection.DreamParts do
		local v = values[part.id] or 0
		table.insert(out, { id = part.id, value = math.min(v, part.goal), goal = part.goal, done = v >= part.goal })
	end
	return out
end

function CollectionLogic.forgeDream(p: any): (boolean, string?)
	if p.starforged == true then
		return false, "AlreadyForged"
	end
	for _, part in CollectionLogic.dreamProgress(p) do
		if not part.done then
			return false, "MissingParts"
		end
	end
	p.starFragments = int(p.starFragments, 0) - Collection.DreamParts[4].goal
	p.starforged = true
	return true
end

--------------------------------------------------------------------------------
-- Toys
--------------------------------------------------------------------------------
-- Equips the toy of a relic weapon the player owns (nil unequips).
function CollectionLogic.equipToy(p: any, weaponId: any): (boolean, string?)
	if weaponId == nil then
		p.toy = nil
		return true
	end
	local w = type(weaponId) == "string" and p.weapons[weaponId]
	if not w or not w.rl or not Collection.RelicById[w.rl] then
		return false, "NotARelic"
	end
	p.toy = w.rl
	return true
end

-- A toy stays equipped only while a weapon of that relic is owned.
function CollectionLogic.ownsToy(p: any): boolean
	if not p.toy then
		return false
	end
	for _, w in p.weapons do
		if w.rl == p.toy then
			return true
		end
	end
	return false
end

return CollectionLogic
