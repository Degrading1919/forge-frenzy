--!strict
-- Fun pass rules: Forge Heat, the earn multiplier, the free Apprentice and early pads.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy")) :: any
local Fun = require(Shared.Config.Fun) :: any
local BuildPads = require(Shared.Config.BuildPads) :: any

local tests = {}

tests["heat steps give x1, x2, x3 and x5 and the meter is capped"] = function()
	assert(Fun.heatMultiplier(0) == 1 and Fun.heatMultiplier(24.9) == 1)
	assert(Fun.heatMultiplier(25) == 2 and Fun.heatMultiplier(50) == 3 and Fun.heatMultiplier(80) == 5)
	assert(Fun.heatMultiplier(1e9) == 5)
	assert(Fun.heatGain(0) == Fun.Heat.perForge)
	assert(Fun.heatGain(1e6) == Fun.Heat.maxPerForge, "a single forge can't fill the meter")
	assert(Fun.cool(10, 100) == 0 and Fun.cool(50, 1) < 50)
end

tests["a kid tapping 14 times per forge gets HOT in two forges and WHITE-HOT in about eight"] = function()
	-- One forge cycle is about 12 s: 2 s heat, 6 s hammering, 1.5 s reveal, a few seconds on the reveal.
	-- Cooling only starts graceSec after the last hit.
	local heat = 0
	local function cycle()
		heat = Fun.cool(heat + Fun.heatGain(14), math.max(0, 12 - Fun.Heat.graceSec))
	end
	cycle()
	cycle()
	assert(Fun.heatStep(heat) >= 2, "two forges: " .. heat)
	for _ = 3, 8 do
		cycle()
	end
	assert(Fun.heatStep(heat) == 4, "eight forges: " .. heat)
	-- Walking away cools a full meter in about two minutes.
	assert(Fun.cool(Fun.Heat.max, 130) == 0)
end

tests["the earn multiplier pays sales and auto sales but never the bank twice"] = function()
	local p = Economy.newProfile()
	local seen = {}
	Economy.onEarn = function(_, amount, source)
		table.insert(seen, { amount, source })
	end
	Economy.setEarnMultiplier(p, 3)
	assert(Economy.addEarnings(p, 10, "sale") == 30 and p.coins == 30)
	assert(Economy.addEarnings(p, 10, "bank") == 10 and p.coins == 40)
	assert(seen[1][1] == 30 and seen[1][2] == "sale" and seen[2][2] == "bank")
	Economy.setEarnMultiplier(p, 1)
	Economy.onEarn = nil
end

tests["the Apprentice is free, comes first and opens the early pads"] = function()
	local p = Economy.newProfile()
	local apprentice = BuildPads.ById.apprentice
	assert(apprentice and apprentice.cost == 0 and BuildPads.available(apprentice, p.pads, 1))
	assert(not BuildPads.available(BuildPads.ById.bellows, p.pads, 1), "bellows wait for the Apprentice")
	assert(Economy.buyPad(p, "apprentice") and p.coins == 0)
	assert(BuildPads.available(BuildPads.ById.bellows, p.pads, 1))
end

tests["old saves that unlocked Auto Forge keep it through the Apprentice"] = function()
	local p = Economy.newProfile()
	p.weaponsForged = 5
	Economy.reconcile(p)
	assert(p.pads.apprentice == true)
	local q = Economy.newProfile()
	Economy.reconcile(q)
	assert(q.pads.apprentice ~= true)
end

return tests
