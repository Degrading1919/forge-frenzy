--!strict
--[[
	StoreService (fun pass, stage 5): the store on the server. Purchases themselves stay with
	MonetizationService, which never prompts while Products.LIVE is false or an id is 0.

	  * Store grants for bought products (StoreLogic.applyProduct): cash minutes, boosts,
	    Royal crates that open at once, crate skips, Pick Your Relic tokens, Weekly Mythic,
	    season pass, Thief Shield and the server-wide Cash Party.
	  * Pass effects: 2x Cash, Cash Boost and Cash Party as earnings multipliers; Extra Crate
	    Slot and Faster Timers as collection perks; Lucky x2 in ForgeService.
	  * Popups: at most one every 10 minutes, never before 10 minutes of play and the first
	    rebirth. The client shows it only when the player isn't busy and then reports it, and
	    only that report starts the 10-minute gap. No popups at all while the store is not live
	    (Studio shows them so they can be tested).
	  * Pass pads in the hub: stand on one for 1.5 s to see that pass (the client opens it).
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Products = require(Shared:WaitForChild("Config"):WaitForChild("Products")) :: any
local Balance = require(Shared.Config:WaitForChild("Balance")) :: any
local StoreLogic = require(Shared:WaitForChild("StoreLogic")) :: any
local CollectionLogic = require(Shared:WaitForChild("CollectionLogic")) :: any
local ReturnLogic = require(Shared:WaitForChild("ReturnLogic")) :: any
local Protocol = require(Shared:WaitForChild("Protocol")) :: any
local DataService = require(script.Parent.DataService) :: any
local FunService = require(script.Parent.FunService) :: any

local StoreService = {}
StoreService.now = os.time
StoreService.rng = Random.new()

-- Hub pass pads: always the same four passes (none of them random, so every player sees them).
StoreService.PadKeys = { "SmithBundle", "DoubleCash", "CollectionMagnet", "FasterTimers" }
StoreService.PadAngles = { 140, 155, 170, 185 }
StoreService.PadRadius = 34

local party = { untilAt = 0, by = "" }
local pendingSlot: { [Player]: number } = {}
local pendingOffer: { [Player]: { key: string, at: number } } = {}

local function mon(): any?
	local found = script.Parent:FindFirstChild("MonetizationService")
	if not found then
		return nil
	end
	local ok, m = pcall(require, found)
	return if ok then m else nil
end

local function coll(): any?
	local found = script.Parent:FindFirstChild("CollectionService")
	if not found then
		return nil
	end
	local ok, m = pcall(require, found)
	return if ok then m else nil
end

local function remotes(): any?
	local ok, r = pcall(function()
		return require(script.Parent.Parent:WaitForChild("Net"):WaitForChild("Remotes"))
	end)
	return if ok then r else nil
end

local function owns(player: Player, key: string): boolean
	local m = mon()
	if not m then
		return false
	end
	local ok, res = pcall(m.owns, player, key)
	return ok and res == true
end

local function storeOpen(): boolean
	return Products.LIVE == true or RunService:IsStudio()
end

--------------------------------------------------------------------------------
-- Purchases
--------------------------------------------------------------------------------
function StoreService.check(player: Player, key: string, slot: any?): (boolean, string?)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	local ok, why = StoreLogic.canBuy(p, key, StoreService.now(), function(k)
		return owns(player, k)
	end, slot)
	if ok then
		if type(slot) == "number" then
			pendingSlot[player] = slot
		else
			pendingSlot[player] = nil
		end
	end
	return ok, why
end

-- Called by MonetizationService once per receipt (or a Studio test grant).
function StoreService.grant(player: Player, profile: any, product: any, src: string): any
	local now = StoreService.now()
	local c = coll()
	local cashPerMin = if c and c.cashFor then c.cashFor(player, 1) else 0
	local out = StoreLogic.applyProduct(profile, product, {
		now = now,
		cashPerMin = cashPerMin,
		mult = if c and c.cashMult then c.cashMult(player) else 1,
		nextId = if c and c.nextIdFor then c.nextIdFor(profile) else nil,
		rng = StoreService.rng,
		slot = pendingSlot[player],
	})
	pendingSlot[player] = nil
	if out.coins > 0 then
		-- Bought cash is spendable only: never lifetime cash, leaderboards or the league.
		profile.coins = math.min(Balance.maxCoins, (profile.coins or 0) + out.coins)
	end
	if out.partySec then
		StoreService.startParty(player, out.partySec)
	end
	DataService.markDirty(player)
	local r = remotes()
	if r and r.push and Protocol.Push.Purchased then
		r.push(player, Protocol.Push.Purchased, {
			key = product.key,
			name = product.name,
			coins = out.coins,
			spins = out.spins,
			weapons = if out.opened then (function()
				local list = {}
				for _, o in out.opened do
					table.insert(list, o.weapon)
				end
				return list
			end)() elseif out.weapon then { out.weapon } else nil,
			relicTokens = out.relicTokens,
			test = src == "dev",
		})
	end
	return out
end

function StoreService.startParty(player: Player, secs: number)
	local now = StoreService.now()
	party.untilAt = math.max(party.untilAt, now) + secs
	party.by = player.DisplayName
	local r = remotes()
	if r and r.pushAll then
		r.pushAll(Protocol.Push.Announce, {
			text = string.format("🎉 %s threw a CASH PARTY! x2 cash for everyone for %d minutes!", player.DisplayName, math.floor(secs / 60)),
			rarity = 6,
		})
	end
end

function StoreService.pickRelic(player: Player, relicId: any): (boolean, any)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	local c = coll()
	local ok, res = StoreLogic.pickRelic(p, relicId, {
		now = StoreService.now(),
		mult = if c and c.cashMult then c.cashMult(player) else 1,
		nextId = if c and c.nextIdFor then c.nextIdFor(p) else nil,
	})
	if ok then
		DataService.markDirty(player)
	end
	return ok, res
end

--------------------------------------------------------------------------------
-- Popups
--------------------------------------------------------------------------------
function StoreService.offerShown(player: Player, key: any): (boolean, any)
	local p = DataService.get(player)
	local pending = pendingOffer[player]
	if not p or not pending or pending.key ~= key then
		return false, "NoOffer"
	end
	pendingOffer[player] = nil
	StoreLogic.notePopup(p, key, StoreService.now())
	DataService.markDirty(player)
	return true, nil
end

local function offerTick(player: Player)
	local p = DataService.get(player)
	if not p or not storeOpen() then
		return
	end
	local now = StoreService.now()
	local pending = pendingOffer[player]
	if pending and now - pending.at < 90 then
		return -- the client is holding it until the player is free
	end
	if not StoreLogic.canPopup(p, now) then
		return
	end
	local key = StoreLogic.popupChoice(p, now, function(k)
		return owns(player, k)
	end)
	if not key then
		return
	end
	pendingOffer[player] = { key = key, at = now }
	local r = remotes()
	if r and r.push and Protocol.Push.Offer then
		r.push(player, Protocol.Push.Offer, { key = key })
	end
end

--------------------------------------------------------------------------------
-- Snapshot
--------------------------------------------------------------------------------
function StoreService.snapshot(player: Player, p: any): any
	StoreLogic.ensure(p)
	local now = StoreService.now()
	local owned = {}
	for _, product in Products.List do
		if product.kind == "pass" and not product.retired and owns(player, product.key) then
			owned[product.key] = true
		end
	end
	local relic = StoreLogic.featuredRelic(now)
	local m = mon()
	return {
		now = now,
		live = Products.LIVE == true,
		studio = RunService:IsStudio(),
		allowed = m ~= nil and m.canOfferPaidRandom and m.canOfferPaidRandom(player) == true,
		owned = owned,
		bought = p.bought,
		season = owns(player, "SeasonPass"),
		cashBoostUntil = p.cashBoostUntil,
		luckUntil = p.luckUntil or 0,
		shieldUntil = p.shieldUntil,
		partyUntil = party.untilAt,
		partyBy = party.by,
		relicTokens = p.relicTokens,
		weekly = {
			relic = relic.id,
			name = relic.name,
			endsAt = ReturnLogic.weekEndsAt(now),
			bought = p.weeklyMythicWeek == ReturnLogic.weekOf(now),
		},
	}
end

--------------------------------------------------------------------------------
-- Pass pads
--------------------------------------------------------------------------------
function StoreService.buildPads()
	local c = coll()
	local world = Workspace:FindFirstChild("World")
	local hub = world and world:FindFirstChild("Hub")
	if not c or not hub or hub:FindFirstChild("PassPads") then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "PassPads"
	for i, key in StoreService.PadKeys do
		local product = Products.ByKey[key]
		local cf = c.hubSpot(StoreService.PadAngles[i], StoreService.PadRadius)
		if product and cf then
			local pad = c.part(folder, "Pad_" .. key, Vector3.new(7, 0.4, 7), cf * CFrame.new(0, 0.2, 0), Color3.fromRGB(255, 190, 40), Enum.Material.Neon)
			pad.CanCollide = false
			pad.CanTouch = false
			pad.Transparency = 0.15
			pad:SetAttribute("ProductKey", key)
			local rim = c.part(folder, "Rim_" .. key, Vector3.new(7.8, 0.3, 7.8), cf * CFrame.new(0, 0.1, 0), Color3.fromRGB(60, 40, 20), Enum.Material.Wood)
			rim.CanCollide = false
			local price = if product.illustrativeRobux then ("R$ " .. product.illustrativeRobux) else ""
			c.sign(pad, (product.icon or "⭐") .. " " .. product.name .. "\n" .. price, Vector3.new(0, 5, 0), Vector2.new(220, 80))
		end
	end
	folder.Parent = hub
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------
function StoreService.init() end

function StoreService.start()
	local m = mon()
	if m and m.setStoreHooks then
		m.setStoreHooks({
			productHook = function(player, profile, product, src)
				return StoreService.grant(player, profile, product, src)
			end,
			canBuy = function(player, key, ctx)
				return StoreService.check(player, key, ctx and ctx.slot)
			end,
			seasonOwned = function(profile)
				return StoreLogic.hasSeasonPass(profile, StoreService.now())
			end,
		})
	end
	FunService.registerMultiplier("DoubleCash", function(player)
		return if owns(player, "DoubleCash") then 2 else 1
	end)
	FunService.registerMultiplier("CashBoost", function(player)
		local p = DataService.get(player)
		return if p and (tonumber(p.cashBoostUntil) or 0) > StoreService.now() then 2 else 1
	end)
	FunService.registerMultiplier("CashParty", function(_player)
		return if party.untilAt > StoreService.now() then 2 else 1
	end)
	Players.PlayerRemoving:Connect(function(player)
		pendingSlot[player] = nil
		pendingOffer[player] = nil
	end)
	task.spawn(function()
		task.wait(2)
		pcall(StoreService.buildPads)
	end)
	task.spawn(function()
		local tick = 0
		while true do
			task.wait(1)
			tick += 1
			for _, player in Players:GetPlayers() do
				local p = DataService.get(player)
				if p then
					CollectionLogic.setPerks(p, {
						extraSlot = owns(player, "ExtraCrateSlot"),
						fastTimers = owns(player, "FasterTimers"),
					})
					if tick % 5 == 0 then
						pcall(offerTick, player)
					end
				end
			end
		end
	end)
end

return StoreService
