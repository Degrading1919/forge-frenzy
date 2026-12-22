--!strict
--[[
	Game passes and developer products (fun pass store, spec "Store"). Prices are proposals
	and NOT approved. Every `id` is 0 until the owner
	creates the real pass/product and approves prices.

	`LIVE = false` means MonetizationService never prompts a real purchase. Owned passes can
	still be simulated in Studio through MonetizationService.grantDev.

	Fields:
	  kind          "pass" (permanent) or "product" (repeatable dev product)
	  effects       additive bonus fractions in the same families as companions
	                { extract, smelt, prep, storage } plus `forgeSlots` (extra concurrent forges)
	  paidRandom    true when the purchase modifies or is tied to a randomized outcome; such
	                items are never offered where PolicyService restricts paid random items
	  grants        what a product/pass hands out on purchase (companion kind, coins, charges)
]]

export type Product = {
	key: string,
	kind: "pass" | "product",
	id: number,
	name: string,
	description: string,
	icon: string?,
	section: string?, -- store section; nil = hidden
	illustrativeRobux: number?,
	effects: { [string]: number }?,
	paidRandom: boolean?,
	retired: boolean?, -- never shown or prompted again; kept so old saves and tests still load
	once: boolean?, -- a product a player may buy only once
	includes: { string }?, -- a bundle pass: owning it counts as owning these passes
	grants: { [string]: any }?,
}

local Products = {}

Products.LIVE = false

-- Store sections, in display order.
Products.Sections = {
	{ id = "passes", title = "Passes", subtitle = "Yours forever" },
	{ id = "boosts", title = "Boosts", subtitle = "Right now" },
	{ id = "crates", title = "Crates and Spins", subtitle = "Random prizes: odds shown" },
	{ id = "specials", title = "Specials", subtitle = "Pick exactly what you get" },
	{ id = "season", title = "Season Pass", subtitle = "This month only" },
}

local list: { Product } = {
	-- Passes ------------------------------------------------------------------------------
	{ key = "SmithBundle", kind = "pass", id = 0, icon = "🎁", section = "passes", name = "Smith Bundle",
		description = "2x Cash + Auto Collect + Long Offline in one pass (747 Robux bought one by one).",
		illustrativeRobux = 599, includes = { "DoubleCash", "CollectionMagnet", "LongOffline" } },
	{ key = "DoubleCash", kind = "pass", id = 0, icon = "💵", section = "passes", name = "2x Cash",
		description = "Every bit of cash you earn is doubled.", illustrativeRobux = 399 },
	{ key = "CollectionMagnet", kind = "pass", id = 0, icon = "🧲", section = "passes", name = "Auto Collect",
		description = "Podium cash flies straight into your wallet. No trip to the collector.", illustrativeRobux = 149 },
	{ key = "VIPWorkshop", kind = "pass", id = 0, icon = "👑", section = "passes", name = "VIP",
		description = "VIP tag, +25% smelting speed and the VIP corner in town.", illustrativeRobux = 299,
		effects = { smelt = 0.25 } },
	{ key = "LuckyX2", kind = "pass", id = 0, icon = "🍀", section = "passes", name = "Lucky x2",
		description = "Double forge luck on every forge. See the odds for exactly what changes.",
		illustrativeRobux = 449, paidRandom = true },
	{ key = "PremiumAutoForge", kind = "pass", id = 0, icon = "⚙️", section = "passes", name = "Premium Auto Forge",
		description = "Auto forging at 4x luck. Free auto forging is 1.5x and skilled hammering reaches 5x.",
		illustrativeRobux = 399, paidRandom = true },
	{ key = "FasterTimers", kind = "pass", id = 0, icon = "⏱️", section = "passes", name = "Faster Timers",
		description = "Crates unseal 2x faster and the free spin comes every 2 hours instead of 4.", illustrativeRobux = 349 },
	{ key = "ExtraCrateSlot", kind = "pass", id = 0, icon = "📦", section = "passes", name = "Extra Crate Slot",
		description = "A 4th slot on your Crate Shelf.", illustrativeRobux = 199 },
	{ key = "LongOffline", kind = "pass", id = 0, icon = "🌙", section = "passes", name = "Long Offline",
		description = "Your Apprentice earns for 12 hours while you're away instead of 2.", illustrativeRobux = 199 },

	-- Boosts ------------------------------------------------------------------------------
	{ key = "CashBoost", kind = "product", id = 0, icon = "⚡", section = "boosts", name = "Cash Boost",
		description = "x2 cash for 30 minutes. Buying again adds 30 more.", illustrativeRobux = 59,
		grants = { cashBoostSec = 1800 } },
	{ key = "LuckBoost", kind = "product", id = 0, icon = "🍀", section = "boosts", name = "Luck Boost",
		description = "x2 forge luck for 30 minutes. Buying again adds 30 more.", illustrativeRobux = 79,
		paidRandom = true, grants = { luckSec = 1800 } },
	{ key = "CashPack15", kind = "product", id = 0, icon = "💰", section = "boosts", name = "Cash Pouch",
		description = "15 minutes of your current income, now.", illustrativeRobux = 49, grants = { cashMin = 15 } },
	{ key = "CashPack40", kind = "product", id = 0, icon = "💰", section = "boosts", name = "Cash Bag",
		description = "40 minutes of your current income, now.", illustrativeRobux = 99, grants = { cashMin = 40 } },
	{ key = "CashPack120", kind = "product", id = 0, icon = "💰", section = "boosts", name = "Cash Chest",
		description = "2 hours of your current income, now.", illustrativeRobux = 249, grants = { cashMin = 120 } },
	{ key = "CashPack300", kind = "product", id = 0, icon = "💰", section = "boosts", name = "Cash Vault",
		description = "5 hours of your current income, now.", illustrativeRobux = 499, grants = { cashMin = 300 } },
	{ key = "ThiefShield", kind = "product", id = 0, icon = "🛡️", section = "boosts", name = "Thief Shield",
		description = "Nobody can steal from you for 1 hour. Buying again adds an hour.", illustrativeRobux = 49,
		grants = { shieldSec = 3600 } },
	{ key = "CashParty", kind = "product", id = 0, icon = "🎉", section = "boosts", name = "Cash Party",
		description = "x2 cash for EVERYONE on this server for 10 minutes. Everyone sees who threw it.",
		illustrativeRobux = 199, grants = { partySec = 600 } },

	-- Crates and spins (paid random: odds screen first, hidden where not allowed) ------------
	{ key = "Spin1", kind = "product", id = 0, icon = "🎰", section = "crates", name = "1 Lucky Anvil Spin",
		description = "One more spin of the Lucky Anvil.", illustrativeRobux = 49, paidRandom = true, grants = { spins = 1 } },
	{ key = "Spin5", kind = "product", id = 0, icon = "🎰", section = "crates", name = "5 Lucky Anvil Spins",
		description = "Five spins of the Lucky Anvil.", illustrativeRobux = 199, paidRandom = true, grants = { spins = 5 } },
	{ key = "Spin15", kind = "product", id = 0, icon = "🎰", section = "crates", name = "15 Lucky Anvil Spins",
		description = "Fifteen spins of the Lucky Anvil.", illustrativeRobux = 499, paidRandom = true, grants = { spins = 15 } },
	{ key = "RoyalCrate", kind = "product", id = 0, icon = "👑", section = "crates", name = "Royal Crate",
		description = "A Royal crate that opens at once. Counts toward the Royal Mythic pity.", illustrativeRobux = 99,
		paidRandom = true, grants = { royalCrates = 1 } },
	{ key = "RoyalCrate10", kind = "product", id = 0, icon = "👑", section = "crates", name = "10 Royal Crates",
		description = "Ten Royal crates that open at once. Counts toward the Royal Mythic pity.", illustrativeRobux = 849,
		paidRandom = true, grants = { royalCrates = 10 } },
	{ key = "CrateSkip1", kind = "product", id = 0, icon = "⏩", name = "Finish a Wooden Crate",
		description = "Finishes a crate with up to 1 hour left.", illustrativeRobux = 29, grants = { skipSec = 3600 } },
	{ key = "CrateSkip4", kind = "product", id = 0, icon = "⏩", name = "Finish an Iron Crate",
		description = "Finishes a crate with up to 4 hours left.", illustrativeRobux = 79, grants = { skipSec = 4 * 3600 } },
	{ key = "CrateSkip12", kind = "product", id = 0, icon = "⏩", name = "Finish a Royal Crate",
		description = "Finishes a crate with up to 12 hours left.", illustrativeRobux = 149, grants = { skipSec = 12 * 3600 } },

	-- Specials (direct buys: always allowed) -----------------------------------------------
	{ key = "StarterPack", kind = "product", id = 0, icon = "🎁", section = "specials", name = "Starter Pack",
		description = "30 minutes of cash, the Boing Hammer toy and the Apprentice Anvil Pup pet. Once per player.",
		illustrativeRobux = 99, once = true,
		grants = { cashMin = 30, relic = "boing_hammer", companion = "apprentice_anvil_pup" } },
	{ key = "PickRelic", kind = "product", id = 0, icon = "🎯", section = "specials", name = "Pick Your Relic",
		description = "Choose any relic toy you like. It arrives as a Legendary. No randomness.", illustrativeRobux = 299,
		grants = { relicTokens = 1 } },
	{ key = "WeeklyMythic", kind = "product", id = 0, icon = "🌟", section = "specials", name = "Weekly Mythic",
		description = "This week's featured relic as a Mythic. A new one every Monday. Once per week.",
		illustrativeRobux = 649, grants = { weeklyMythic = true } },

	-- Season pass -------------------------------------------------------------------------
	{ key = "SeasonPass", kind = "product", id = 0, icon = "🎟️", section = "season", name = "Season Pass",
		description = "Unlocks the premium track for this month's season.", illustrativeRobux = 499,
		grants = { seasonPass = true } },
	{ key = "SeasonPassPlus", kind = "product", id = 0, icon = "🎟️", section = "season", name = "Season Pass + 10 Tiers",
		description = "The premium track for this month's season, and 10 tiers right away.", illustrativeRobux = 999,
		grants = { seasonPass = true, tierSkips = 10 } },

	-- Retired (from the old shop; never on sale, kept so saves and tests load) ---------------
	{ key = "MultiForge", kind = "pass", id = 0, name = "Multi-Forge", retired = true, paidRandom = true,
		description = "Every forge makes two weapons at once.", effects = { forgeSlots = 1 } },
	{ key = "MultiHatch", kind = "pass", id = 0, name = "Multi-Hatch", retired = true, paidRandom = true,
		description = "Open 3 or 5 eggs at once." },
	{ key = "GoldenForgeDragon", kind = "pass", id = 0, name = "Golden Forge Dragon", retired = true,
		description = "Guaranteed companion: +100% extraction and +20% smelting.", grants = { companion = "golden_forge_dragon" } },
	{ key = "TitanExcavator", kind = "pass", id = 0, name = "Titan Excavator", retired = true,
		description = "Premium extractor: +100% ore output.", effects = { extract = 1.0 } },
	{ key = "DragonFurnace", kind = "pass", id = 0, name = "Dragon Furnace", retired = true,
		description = "Premium furnace: +50% heat preparation speed.", effects = { prep = 0.5 } },
	{ key = "ProtectedEvolution", kind = "product", id = 0, name = "Protected Evolution", retired = true,
		description = "Your next rebirth keeps your cash, materials and machine upgrades.", grants = { evolveCharges = 1 } },
	{ key = "StarterPackOld", kind = "product", id = 0, name = "Blacksmith Starter Pack", retired = true,
		description = "$5,000 cash and the Apprentice Anvil Pup companion.", grants = { coins = 5_000, companion = "apprentice_anvil_pup" } },
}

-- Cap on combined pass effects per family, so passes cannot stack into runaway multipliers.
Products.EffectCap = { extract = 1.0, smelt = 0.5, prep = 0.5, storage = 0.5, forgeSlots = 1 }

Products.List = list
Products.ByKey = {} :: { [string]: Product }
-- Pass ids and dev product ids are separate Roblox namespaces, so they get separate maps.
Products.PassById = {} :: { [number]: Product }
Products.ProductById = {} :: { [number]: Product }
for _, product in list do
	assert(Products.ByKey[product.key] == nil, "duplicate product key " .. product.key)
	Products.ByKey[product.key] = product
	if product.id ~= 0 then
		local map = if product.kind == "pass" then Products.PassById else Products.ProductById
		map[product.id] = product
	end
end

return Products
