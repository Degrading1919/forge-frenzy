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

return Fun
