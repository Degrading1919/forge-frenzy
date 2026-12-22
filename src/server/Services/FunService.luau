--!strict
--[[
	FunService (fun pass, stage 1): Forge Heat, the real $/s readout, instant selling from the
	forge reveal and play-time tracking.

	* Heat lives on the server only (never saved). Hand-forged weapons add heat from the
	  server-counted strikes; it cools every second. The heat step multiplies every cash gain
	  through Economy.setEarnMultiplier, together with event and paid multipliers.
	* $/s is the passive cash (auto-sell and podium income) actually earned over the last
	  Fun.IncomeWindowSec seconds. It is published as the player attribute "IncomePerSec".
	* Weapons forged in the last Fun.FreshSellSec seconds can be sold from the reveal.

	Player attributes for clients: Heat (0-100), HeatStep (1-4), EarnMult, IncomePerSec.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy")) :: any
local Fun = require(Shared:WaitForChild("Config"):WaitForChild("Fun")) :: any
local DataService = require(script.Parent.DataService) :: any

local FunService = {}

type State = {
	heat: number,
	lastGain: number,
	whiteHotSec: number,
	earned: { { t: number, amount: number } },
	fresh: { [string]: number }, -- weaponId -> forged at (clock)
}

local states: { [Player]: State } = {}
-- Extra multiplier sources (events, paid boosts) registered by other services:
-- name -> function(player) -> number
local multiplierSources: { [string]: (Player) -> number } = {}

FunService.clock = os.clock

local function stateOf(player: Player): State
	local s = states[player]
	if not s then
		s = { heat = 0, lastGain = 0, whiteHotSec = 0, earned = {}, fresh = {} }
		states[player] = s
	end
	return s
end

function FunService.registerMultiplier(name: string, fn: (Player) -> number)
	multiplierSources[name] = fn
end

function FunService.heat(player: Player): number
	return stateOf(player).heat
end

-- Product of heat and every registered source. Paid sources are capped by their owner.
function FunService.earnMultiplier(player: Player): number
	local mult = Fun.heatMultiplier(stateOf(player).heat)
	for _, fn in multiplierSources do
		local ok, m = pcall(fn, player)
		if ok and type(m) == "number" and m == m and m > 0 then
			mult *= m
		end
	end
	return mult
end

local function refresh(player: Player)
	local data = DataService.get(player)
	local s = stateOf(player)
	local mult = FunService.earnMultiplier(player)
	if data then
		Economy.setEarnMultiplier(data, mult)
	end
	player:SetAttribute("Heat", math.floor(s.heat + 0.5))
	player:SetAttribute("HeatStep", Fun.heatStep(s.heat))
	player:SetAttribute("EarnMult", mult)
end

function FunService.addHeat(player: Player, amount: number)
	local s = stateOf(player)
	local before = Fun.heatStep(s.heat)
	s.heat = math.clamp(s.heat + amount, 0, Fun.Heat.max)
	s.lastGain = FunService.clock()
	refresh(player)
	local after = Fun.heatStep(s.heat)
	if after > before then
		player:SetAttribute("HeatStepUpAt", workspace:GetServerTimeNow())
	end
end

-- Auto-sell income per second over the window (heat and events included).
function FunService.autoPerSec(player: Player): number
	local s = stateOf(player)
	local now = FunService.clock()
	local total = 0
	for _, e in s.earned do
		if now - e.t <= Fun.IncomeWindowSec then
			total += e.amount
		end
	end
	return total / Fun.IncomeWindowSec
end

-- Real passive income per second over the window.
function FunService.incomePerSec(player: Player): number
	local s = stateOf(player)
	local now = FunService.clock()
	local total = 0
	for _, e in s.earned do
		if now - e.t <= Fun.IncomeWindowSec then
			total += e.amount
		end
	end
	local data = DataService.get(player)
	-- Podium income accrues to the collector every second: count it as it accrues.
	local Workshop = (script.Parent :: any):FindFirstChild("WorkshopService")
	local display = 0
	if Workshop and data then
		local ok, W = pcall(require, Workshop)
		if ok and W.incomePerSec then
			local okRate, rate = pcall(W.incomePerSec, player)
			if okRate and type(rate) == "number" then
				display = rate * Economy.earnMultiplier(data)
			end
		end
	end
	return total / Fun.IncomeWindowSec + display
end

local function profileOwner(p: any): Player?
	for player in states do
		if DataService.get(player) == p then
			return player
		end
	end
	for _, player in Players:GetPlayers() do
		if DataService.get(player) == p then
			return player
		end
	end
	return nil
end

-- Sells a just-forged weapon from the reveal, wherever the player stands.
function FunService.sellFresh(player: Player, weaponId: any, mult: number?): (boolean, any)
	if type(weaponId) ~= "string" then
		return false, "UnknownWeapon"
	end
	local s = stateOf(player)
	local at = s.fresh[weaponId]
	if not at or FunService.clock() - at > Fun.FreshSellSec then
		return false, "NotFresh"
	end
	local data = DataService.get(player)
	if not data then
		return false, "NotLoaded"
	end
	local ok, res = Economy.sellWeapons(data, { weaponId }, nil, mult)
	if ok then
		s.fresh[weaponId] = nil
		DataService.markDirty(player)
	end
	return ok, res
end

function FunService.onForged(player: Player, info: any)
	local s = stateOf(player)
	local now = FunService.clock()
	for _, result in (type(info) == "table" and info.results) or {} do
		if result.weapon and not result.sold then
			s.fresh[result.weapon.id] = now
		end
	end
	if type(info) == "table" and not info.auto then
		FunService.addHeat(player, Fun.heatGain(tonumber(info.strikes) or 0) + (if info.meteor then Fun.Heat.meteorBonus else 0))
	end
end

function FunService.init()
	Economy.onEarn = function(p: any, amount: number, source: string)
		if source ~= "auto" then
			return
		end
		local player = profileOwner(p)
		if player then
			table.insert(stateOf(player).earned, { t = FunService.clock(), amount = amount })
		end
	end
end

function FunService.start()
	local ok, Forge = pcall(require, script.Parent:WaitForChild("ForgeService"))
	if ok and Forge.completed then
		Forge.completed.Event:Connect(function(player: Player, info: any)
			FunService.onForged(player, info)
		end)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
	local last = FunService.clock()
	while true do
		task.wait(1)
		local now = FunService.clock()
		local dt = now - last
		last = now
		for _, player in Players:GetPlayers() do
			local s = stateOf(player)
			if now - s.lastGain > (Fun.Heat.graceSec or 0) then
				s.heat = Fun.cool(s.heat, dt)
			end
			if Fun.heatStep(s.heat) == #Fun.Heat.steps then
				s.whiteHotSec += dt
			end
			-- Drop old income samples and stale fresh weapons.
			local keep = {}
			for _, e in s.earned do
				if now - e.t <= Fun.IncomeWindowSec then
					table.insert(keep, e)
				end
			end
			s.earned = keep
			for id, at in s.fresh do
				if now - at > Fun.FreshSellSec then
					s.fresh[id] = nil
				end
			end
			local data = DataService.get(player)
			if data then
				data.playSec = (data.playSec or 0) + dt
				if Fun.heatStep(s.heat) == #Fun.Heat.steps then
					data.whiteHotSec = (tonumber(data.whiteHotSec) or 0) + dt
				end
			end
			refresh(player)
			player:SetAttribute("IncomePerSec", FunService.incomePerSec(player))
		end
	end
end

function FunService._reset()
	table.clear(states)
	table.clear(multiplierSources)
end

return FunService
