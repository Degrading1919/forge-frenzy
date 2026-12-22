--!strict
--[[
	Collection config (fun pass, stage 3): rebirth unlocks, yard themes, auras and titles, relic
	crates, the Lucky Anvil spin, pity counters, the Collection Book and the Starforged Blade.
	Pure data; CollectionLogic holds the rules. Every odds table adds up to exactly 1.
]]
local Collection = {}

-- Rarity indices match ForgeMath: 1 Common .. 5 Legendary, 6 Mythic.
Collection.RARE, Collection.EPIC, Collection.LEGENDARY, Collection.MYTHIC = 3, 4, 5, 6

--------------------------------------------------------------------------------
-- Rebirth unlocks (one new system at a time) and looks.
--------------------------------------------------------------------------------
Collection.Unlocks = {
	pets = 1,
	spin = 1,
	steal = 1, -- protection ends: you can rob and be robbed
	crates = 2,
	book = 2,
	mastersMark = 3,
}

function Collection.unlocked(key: string, rank: number?): boolean
	local need = Collection.Unlocks[key]
	return need == nil or (rank or 0) >= need
end

-- Yard looks by rebirth: floor and wall colors (RGB) and materials (Enum names).
Collection.Themes = {
	{ rank = 0, name = "Stone Shed", floor = { 214, 190, 150 }, floorMat = "WoodPlanks", wall = { 170, 160, 150 }, wallMat = "Brick" },
	{ rank = 1, name = "Brick Forge", floor = { 190, 120, 90 }, floorMat = "Brick", wall = { 160, 70, 50 }, wallMat = "Brick" },
	{ rank = 2, name = "Iron Works", floor = { 120, 125, 135 }, floorMat = "DiamondPlate", wall = { 80, 85, 95 }, wallMat = "Metal" },
	{ rank = 3, name = "Crystal Foundry", floor = { 150, 210, 255 }, floorMat = "Glass", wall = { 90, 150, 230 }, wallMat = "Ice" },
	{ rank = 4, name = "Lava Citadel", floor = { 60, 30, 30 }, floorMat = "Basalt", wall = { 255, 100, 30 }, wallMat = "CrackedLava" },
	{ rank = 5, name = "Star Forge", floor = { 40, 30, 80 }, floorMat = "Slate", wall = { 255, 220, 120 }, wallMat = "Neon" },
}

function Collection.themeFor(rank: number?)
	local best = Collection.Themes[1]
	for _, t in Collection.Themes do
		if (rank or 0) >= t.rank then
			best = t
		end
	end
	return best
end

-- Auras and titles are earned only (never sold).
Collection.Auras = {
	{ rank = 1, name = "Ember", color = { 255, 140, 40 } },
	{ rank = 3, name = "Blue Flame", color = { 80, 160, 255 } },
	{ rank = 5, name = "Gold", color = { 255, 215, 60 } },
	{ rank = 10, name = "Rainbow", color = { 255, 80, 200 }, rainbow = true },
}
Collection.Titles = {
	{ rank = 1, name = "Smith" },
	{ rank = 3, name = "Master Smith" },
	{ rank = 7, name = "Legend" },
	{ rank = 10, name = "Mythsmith" },
}

local function bestBy(list, rank: number?)
	local best = nil
	for _, row in list do
		if (rank or 0) >= row.rank then
			best = row
		end
	end
	return best
end
function Collection.auraFor(rank: number?)
	return bestBy(Collection.Auras, rank)
end
function Collection.titleFor(rank: number?)
	return bestBy(Collection.Titles, rank)
end

--------------------------------------------------------------------------------
-- Relics: twelve designs, each a toy with one silly power. Powers never change earnings.
-- class = Balance.weaponClasses index (1 Sword, 2 Greatsword, 3 Axe, 4 Dagger, 5 Hammer).
--------------------------------------------------------------------------------
Collection.Relics = {
	{ id = "boing_hammer", name = "Boing Hammer", class = 5, power = "bounce", text = "Super bounce" },
	{ id = "rocket_axe", name = "Rocket Axe", class = 3, power = "dash", text = "Rocket dash" },
	{ id = "slide_dagger", name = "Slide Dagger", class = 4, power = "ice", text = "Icy trail" },
	{ id = "balloon_sword", name = "Balloon Sword", class = 1, power = "float", text = "Slow fall" },
	{ id = "squeaky_mallet", name = "Squeaky Mallet", class = 5, power = "squeak", text = "SQUEAK!" },
	{ id = "disco_blade", name = "Disco Blade", class = 2, power = "disco", text = "Dance lights" },
	{ id = "bubble_sword", name = "Bubble Sword", class = 1, power = "bubbles", text = "Bubble trail" },
	{ id = "frost_axe", name = "Frost Axe", class = 3, power = "snow", text = "Snow trail" },
	{ id = "spark_dagger", name = "Spark Dagger", class = 4, power = "sparks", text = "Spark trail" },
	{ id = "jelly_greatsword", name = "Jelly Greatsword", class = 2, power = "jelly", text = "Wobbly high jump" },
	{ id = "comet_hammer", name = "Comet Hammer", class = 5, power = "comet", text = "Star trail" },
	{ id = "rainbow_sword", name = "Rainbow Sword", class = 1, power = "rainbow", text = "Rainbow trail" },
}
Collection.RelicById = {}
for i, r in Collection.Relics do
	(r :: any).index = i
	Collection.RelicById[r.id] = r
end
Collection.relicMutateChance = 0.3

--------------------------------------------------------------------------------
-- Relic crates: unseal on the Crate Shelf (3 slots), then open. Rarity of the relic inside.
--------------------------------------------------------------------------------
Collection.ShelfSlots = 3
Collection.Crates = {
	wooden = { name = "Wooden Crate", unsealSec = 3600, fragments = 1, odds = { [3] = 0.70, [4] = 0.25, [5] = 0.045, [6] = 0.005 } },
	iron = { name = "Iron Crate", unsealSec = 4 * 3600, fragments = 2, odds = { [3] = 0.40, [4] = 0.45, [5] = 0.13, [6] = 0.02 } },
	royal = { name = "Royal Crate", unsealSec = 12 * 3600, fragments = 4, odds = { [3] = 0, [4] = 0.55, [5] = 0.37, [6] = 0.08 } },
}
Collection.CrateOrder = { "wooden", "iron", "royal" }
Collection.RoyalMythicPity = 40 -- the 40th Royal crate without a Mythic is a Mythic

--------------------------------------------------------------------------------
-- Lucky Anvil spin: free every 4 hours from rebirth 1.
--------------------------------------------------------------------------------
Collection.SpinEverySec = 4 * 3600
Collection.Spin = {
	{ id = "cash5", short = "CASH!", text = "5 min of cash", chance = 0.30, cashMin = 5 },
	{ id = "cash20", short = "BIG CASH!", text = "20 min of cash", chance = 0.18, cashMin = 20 },
	{ id = "blazing", short = "BLAZING!", text = "Forge BLAZING", chance = 0.15, heat = 50 },
	{ id = "luck", short = "LUCK x2!", text = "Luck x2 (10 min)", chance = 0.12, luckSec = 600 },
	{ id = "wooden", short = "CRATE!", text = "Wooden Crate", chance = 0.12, crate = "wooden" },
	{ id = "iron", short = "IRON CRATE!", text = "Iron Crate", chance = 0.06, crate = "iron" },
	{ id = "frags", short = "STARS!", text = "3 Star Fragments", chance = 0.05, fragments = 3 },
	{ id = "royal", short = "ROYAL CRATE!", text = "Royal Crate", chance = 0.02, crate = "royal" },
}

--------------------------------------------------------------------------------
-- Pity: a Legendary (or better) forge after this many forges without one.
--------------------------------------------------------------------------------
Collection.ForgeLegendaryPity = 150

--------------------------------------------------------------------------------
-- Collection Book: 5 classes x 6 rarities, 12 relics, 6 mutations = 48 entries.
-- Milestones pay crates.
--------------------------------------------------------------------------------
Collection.BookMilestones = {
	{ at = 10, crate = "wooden" },
	{ at = 20, crate = "iron" },
	{ at = 30, crate = "iron" },
	{ at = 40, crate = "royal" },
	{ at = 48, crate = "royal" },
}

--------------------------------------------------------------------------------
-- The Starforged Blade: five parts from five systems.
--------------------------------------------------------------------------------
Collection.DreamParts = {
	{ id = "meteorCore", name = "Meteor Core", text = "Deliver 15 meteors", goal = 15 },
	{ id = "heartEmber", name = "Heart Ember", text = "30 minutes at WHITE-HOT", goal = 1800 },
	{ id = "royalSeal", name = "Royal Seal", text = "Day 7 of the login streak", goal = 1 },
	{ id = "starShard", name = "Star Shard", text = "Collect 12 Star Fragments", goal = 12 },
	{ id = "mastersMark", name = "Master's Mark", text = "Reach Rebirth 3", goal = 3 },
}

return Collection
