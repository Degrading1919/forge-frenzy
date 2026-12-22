--!strict
-- Fun pass stage 3: relic crates, the Lucky Anvil, pity, the Collection Book, toys and the
-- Starforged Blade.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy")) :: any
local CL = require(Shared:WaitForChild("CollectionLogic")) :: any
local Collection = require(Shared.Config.Collection) :: any

local tests = {}

local function fakeRng(values: { number })
	local i = 0
	return {
		NextNumber = function(_)
			i += 1
			return values[((i - 1) % #values) + 1]
		end,
		NextInteger = function(_, lo: number, _hi: number)
			return lo
		end,
	}
end

local function ids()
	local n = 1000
	return function()
		n += 1
		return "w" .. n
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-9
end

tests["every crate and the spin wheel add up to exactly 100%"] = function()
	for kind, def in Collection.Crates do
		local sum = 0
		for _, row in CL.crateOdds(kind) do
			sum += row.chance
		end
		assert(near(sum, 1), kind .. " sums to " .. sum)
	end
	local sum = 0
	for _, row in CL.spinOdds() do
		sum += row.chance
	end
	assert(near(sum, 1), "spin sums to " .. sum)
end

tests["crates unseal on a three-slot shelf and a full shelf pays fragments"] = function()
	local p = Economy.newProfile()
	assert(CL.addCrate(p, "wooden", 100))
	assert(CL.addCrate(p, "iron", 100))
	assert(CL.addCrate(p, "royal", 100))
	local ok, err = CL.addCrate(p, "royal", 100)
	assert(not ok and err == "ShelfFull" and p.starFragments == Collection.Crates.royal.fragments)
	local okOpen, why = CL.openCrate(p, 1, 100 + 3599, fakeRng({ 0.5 }), 1, ids())
	assert(not okOpen and why == "NotReady")
	local okNow, res = CL.openCrate(p, 1, 100 + 3600, fakeRng({ 0.5 }), 1, ids())
	assert(okNow and res.weapon.rl and p.weapons[res.weapon.id] == res.weapon)
	assert(#p.crates == 2 and res.weapon.r >= 3 and res.weapon.v > 0)
end

tests["the 40th Royal crate without a Mythic is a Mythic"] = function()
	local p = Economy.newProfile()
	-- 0.5 never rolls Mythic in a Royal crate (Epic 55%) and 0.9 means no mutation.
	local rng = fakeRng({ 0.5, 0.9 })
	for i = 1, Collection.RoyalMythicPity - 1 do
		local w = CL.rollRelic(p, "royal", rng, 1, "r" .. i, 0)
		assert(w.r < 6, "early mythic at " .. i)
	end
	assert(p.royalPity == Collection.RoyalMythicPity - 1)
	local w = CL.rollRelic(p, "royal", rng, 1, "r40", 0)
	assert(w.r == 6 and p.royalPity == 0)
end

tests["a Legendary forge is guaranteed after 150 forges without one"] = function()
	local p = Economy.newProfile()
	local common = { r = 1 }
	for _ = 1, Collection.ForgeLegendaryPity - 1 do
		local w = CL.applyForgePity(p, common, function()
			return { r = 1 }
		end)
		assert(w.r == 1)
	end
	local rolls = 0
	local w = CL.applyForgePity(p, common, function()
		rolls += 1
		return { r = if rolls >= 3 then 5 else 2 }
	end)
	assert(w.r == 5 and p.forgePity == 0)
end

tests["real forging counts toward pity and fills the book"] = function()
	local p = Economy.newProfile()
	p.ingots[1] = 100
	local rng = Random.new(3)
	for _ = 1, 5 do
		Economy.completeForge(p, 1, 1, 1, rng, 0)
	end
	assert(p.forgePity >= 1 and CL.bookCount(p) >= 1, "pity " .. p.forgePity)
end

tests["the free spin pays once every 4 hours and applies its prize"] = function()
	local p = Economy.newProfile()
	-- 0.6 lands on the Wooden Crate row (0.30+0.18+0.15 = 0.63 > 0.6 would be blazing... pick explicitly)
	local u = 0.30 + 0.18 + 0.15 + 0.12 + 0.01 -- inside "wooden"
	local ok, res = CL.spin(p, 1000, fakeRng({ u }))
	assert(ok and res.prize.id == "wooden" and #p.crates == 1, tostring(res and res.prize.id))
	local again, why = CL.spin(p, 1000 + 3600, fakeRng({ u }))
	assert(not again and why == "NotReady")
	assert(CL.spin(p, 1000 + 4 * 3600, fakeRng({ 0.30 + 0.18 + 0.15 + 0.01 })))
	assert(p.luckUntil == 1000 + 4 * 3600 + 600)
end

tests["the book counts classes, relics and mutations and pays milestones once"] = function()
	local p = Economy.newProfile()
	assert(CL.bookTotal() == 48)
	assert(CL.record(p, { c = 1, r = 1 }))
	assert(not CL.record(p, { c = 1, r = 1 }), "duplicates are not new")
	for c = 1, 5 do
		for r = 1, 2 do
			CL.record(p, { c = c, r = r })
		end
	end
	assert(CL.bookCount(p) == 10)
	local granted = CL.claimBook(p, 0)
	assert(#granted == 1 and granted[1] == "wooden" and #p.crates == 1)
	assert(#CL.claimBook(p, 0) == 0)
	CL.record(p, { c = 1, r = 6, mu = "Void", rl = "boing_hammer" })
	assert(CL.bookCount(p) == 13)
end

tests["toys equip only from relics you own"] = function()
	local p = Economy.newProfile()
	p.weapons.a = { id = "a", c = 1, r = 3, v = 1 }
	p.weapons.b = { id = "b", c = 5, r = 3, v = 1, rl = "boing_hammer" }
	assert(not CL.equipToy(p, "a"))
	assert(CL.equipToy(p, "b") and p.toy == "boing_hammer" and CL.ownsToy(p))
	p.weapons.b = nil
	assert(not CL.ownsToy(p))
	assert(CL.equipToy(p, nil) and p.toy == nil)
end

tests["the Starforged Blade needs all five parts and spends the fragments"] = function()
	local p = Economy.newProfile()
	assert(not CL.forgeDream(p))
	p.meteorsDelivered = 15
	p.whiteHotSec = 1800
	p.royalSeal = true
	p.starFragments = 14
	p.evolutionRank = 2
	local ok, why = CL.forgeDream(p)
	assert(not ok and why == "MissingParts")
	p.evolutionRank = 3
	assert(CL.forgeDream(p) and p.starforged and p.starFragments == 2)
	assert(not CL.forgeDream(p))
end

tests["old saves get safe collection fields"] = function()
	local p = Economy.newProfile()
	p.crates = { { k = "nope", at = 1 }, { k = "iron", at = 0 / 0 } }
	p.book = "bad"
	p.toy = "not_a_relic"
	Economy.reconcile(p)
	assert(#p.crates == 1 and p.crates[1].at == 0 and type(p.book.cr) == "table" and p.toy == nil)
end

tests["themes, auras and titles follow the rebirth rank"] = function()
	assert(Collection.themeFor(0).name == "Stone Shed" and Collection.themeFor(1).name == "Brick Forge")
	assert(Collection.themeFor(99).name == "Star Forge")
	assert(Collection.auraFor(0) == nil and Collection.auraFor(1).name == "Ember" and Collection.auraFor(4).name == "Blue Flame")
	assert(Collection.titleFor(3).name == "Master Smith" and Collection.titleFor(12).name == "Mythsmith")
end

return tests
