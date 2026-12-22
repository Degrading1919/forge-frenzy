--!strict
--[[
	Fun pass (December 2026): the numbers behind the VOLTWORKS lessons applied to forging.
	Spec: "Forge Frenzy: audit and fun-pass build spec" (Claude Doc, linked from docs/README.md).

	Pure data plus small pure functions, so the server, clients and Lune tests share one truth.
	Anything shown to players (odds, timers, prices) is read from here, never retyped.
]]

local Fun = {}

--------------------------------------------------------------------------------
-- Forge Heat: the active multiplier. Hand forging heats the forge; heat multiplies all income.
--------------------------------------------------------------------------------
Fun.Heat = {
	max = 100,
	perForge = 10, -- every hand-forged weapon
	perHit = 1, -- plus this per hammer hit (playtest: kids land about 10 valid hits a forge)
	maxPerForge = 30,
	meteorBonus = 30,
	coolPerSec = 0.8,
	graceSec = 8, -- no cooling this long after the last hit, so a forge-reveal-forge rhythm keeps building
	-- Steps from the lowest; `at` is the heat needed for the step.
	steps = {
		{ at = 0, mult = 1, name = "", color = { 150, 150, 160 } },
		{ at = 25, mult = 2, name = "HOT", color = { 255, 170, 40 } },
		{ at = 50, mult = 3, name = "BLAZING", color = { 255, 90, 30 } },
		{ at = 80, mult = 5, name = "WHITE-HOT", color = { 255, 250, 230 } },
	},
}

function Fun.heatGain(hits: number): number
	local h = Fun.Heat
	return math.min(h.maxPerForge, h.perForge + h.perHit * math.max(0, hits))
end

function Fun.heatStep(heat: number): number
	local step = 1
	for i, s in Fun.Heat.steps do
		if heat >= s.at then
			step = i
		end
	end
	return step
end

function Fun.heatMultiplier(heat: number): number
	return Fun.Heat.steps[Fun.heatStep(heat)].mult
end

-- Heat after `dt` seconds of cooling.
function Fun.cool(heat: number, dt: number): number
	return math.clamp(heat - Fun.Heat.coolPerSec * math.max(0, dt), 0, Fun.Heat.max)
end

--------------------------------------------------------------------------------
-- Income readout: real passive cash over a rolling window (never an estimate).
--------------------------------------------------------------------------------
Fun.IncomeWindowSec = 30

--------------------------------------------------------------------------------
-- Instant selling from the forge reveal (money in seconds). A weapon can be sold on the
-- spot for this long after it was forged; after that it is sold at the booth as before.
--------------------------------------------------------------------------------
Fun.FreshSellSec = 120

--------------------------------------------------------------------------------
-- What stays hidden until it unlocks ("one new system at a time").
--------------------------------------------------------------------------------
Fun.Unlocks = {
	pets = { rank = 1 },
	altar = { forged = 15 }, -- the rebirth altar appears once the bar is worth looking at
	dailies = { playSec = 600 },
	spin = { rank = 1 },
	crates = { rank = 2 },
	book = { rank = 2 },
}

function Fun.unlocked(key: string, p: { [string]: any }?): boolean
	local rule = Fun.Unlocks[key]
	if not rule or not p then
		return rule == nil
	end
	local rank = p.evolutionRank or 0
	if rule.rank and rank < rule.rank then
		return false
	end
	if rule.forged and rank == 0 and (p.weaponsForged or 0) < rule.forged then
		return false
	end
	if rule.playSec and rank == 0 and (p.playSec or 0) < rule.playSec then
		return false
	end
	return true
end

--------------------------------------------------------------------------------
-- Mutations (stage 2): a rare glow on any forged weapon that multiplies its value.
-- Names avoid the existing traits (Infernal, Frozen, Stormforged, Radiant).
-- `chance` is out of 1 for a normal forge; a Meteor Forge mutates `meteorMutateChance` of the
-- time, split in the same proportions as the mutated rows. Shown exactly in the odds panel.
--------------------------------------------------------------------------------
Fun.Mutations = {
	{ id = "Gilded", mult = 1.5, chance = 0.04, color = { 255, 215, 60 } },
	{ id = "Molten", mult = 2, chance = 0.02, color = { 255, 110, 30 } },
	{ id = "Glacial", mult = 3, chance = 0.0104, color = { 120, 220, 255 } },
	{ id = "Thunder", mult = 5, chance = 0.0064, color = { 190, 120, 255 } },
	{ id = "Starlit", mult = 10, chance = 0.0028, color = { 255, 255, 200 } },
	{ id = "Void", mult = 25, chance = 0.0004, color = { 60, 0, 90 } },
}
Fun.meteorMutateChance = 0.6
Fun.meteorMinRarity = 3 -- a Meteor Forge is at least Rare

-- Total chance a normal forge mutates (0.08).
function Fun.mutateChance(): number
	local total = 0
	for _, m in Fun.Mutations do
		total += m.chance
	end
	return total
end

-- Exact odds table { {id, mult, chance} } including "None"; sums to 1.
function Fun.mutationOdds(meteor: boolean?): { { id: string, mult: number, chance: number } }
	local base = Fun.mutateChance()
	local scale = if meteor then Fun.meteorMutateChance / base else 1
	local out = {}
	local used = 0
	for _, m in Fun.Mutations do
		local c = m.chance * scale
		used += c
		table.insert(out, { id = m.id, mult = m.mult, chance = c })
	end
	table.insert(out, 1, { id = "None", mult = 1, chance = 1 - used })
	return out
end

-- Rolls a mutation index (0 = none) from a number in [0, 1).
function Fun.rollMutation(u: number, meteor: boolean?): number
	local odds = Fun.mutationOdds(meteor)
	local acc = 0
	for i = 2, #odds do
		acc += odds[i].chance
		if u < acc then
			return i - 1
		end
	end
	return 0
end

--------------------------------------------------------------------------------
-- Server events (stage 2): one every ~10 minutes, alternating.
--------------------------------------------------------------------------------
Fun.Events = {
	firstAfterSec = 240, -- the first meteor lands at about 4:00 into a server
	everySec = 600,
	meteor = { chunksBase = 3, chunksPerPlayer = 1, lifeSec = 120, pickupHold = 1, grabHold = 1.5, deliverRange = 14 },
	goldRush = { mult = 2, durationSec = 90 },
	order = { "meteor", "goldRush", "meteor", "meteor" },
}

return Fun
