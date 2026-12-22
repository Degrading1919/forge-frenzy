--!nonstrict
--[[
	Store (fun pass, stage 5). Purchases stay off until Collin turns them on; in Studio every
	buy button is a free TEST BUY that runs the real grant on the test profile.

	  * Shop panel: passes, boosts, crates and spins, specials and the season pass, with what's
	    running now (boosts, party, shield) and a Pick Your Relic button when a token is owned.
	  * Item card ("StoreItem"): one product, its real price and, for anything random, the
	    exact odds BEFORE the buy button. Every random item is bought from this card.
	  * Paced popup offers: shown only when the player is free (no panel, no reveal, not
	    carrying), with a big close button; the server is told once it is really on screen.
	  * Moment offers: a small pill with a close button (crate skip, spin again, cash pouch on a
	    pad you can't afford, Thief Shield when a thief grabs your weapon).
	  * Pass pads in the hub: stand on one for 1.5 s to open its card.
	Paid random items never appear where the account can't buy them (server-checked too).
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local State = require(script.Parent.Parent.State)
local Net = require(script.Parent.Parent.Net)
local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Panels = require(UI.Panels)
local Kit = require(UI.Kit)
local Toast = require(UI.Toast)
local Reveal = require(UI.Reveal)

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Products = require(Shared:WaitForChild("Config"):WaitForChild("Products"))
local Collection = require(Shared.Config:WaitForChild("Collection"))
local StoreLogic = require(Shared:WaitForChild("StoreLogic"))

local M = { Priority = 10 }
local C = Theme.Colors
local player = Players.LocalPlayer
local shop: any = {}
local item: any = {}
local pick: any = {}
local moment: any = {}

local GOLD = Color3.fromRGB(255, 170, 30)

local function store(): any
	local p = State.profile
	return p and p.store
end

local function now(): number
	return math.floor(Workspace:GetServerTimeNow())
end

local function clock(sec: number): string
	sec = math.max(0, math.floor(sec))
	local d = sec // 86400
	local h = (sec % 86400) // 3600
	local m = (sec % 3600) // 60
	if d > 0 then
		return string.format("%dd %dh", d, h)
	end
	if h > 0 then
		return string.format("%dh %02dm", h, m)
	end
	return string.format("%d:%02d", m, sec % 60)
end

-- Exact percentage, trailing zeros trimmed: 0.0004 -> "0.04%", 1/12 -> "8.3333%".
local function pct(x: number): string
	local s = string.format("%.4f", x * 100)
	s = string.gsub(s, "0+$", "")
	s = string.gsub(s, "%.$", "")
	return s .. "%"
end

local function price(def: any): string
	return "R$ " .. tostring(def.illustrativeRobux or "?")
end

local function allowed(): boolean
	local s = store()
	return s ~= nil and s.allowed == true
end

-- "" when it can be bought, else a short reason shown instead of the price.
local function blockedText(def: any): string
	local s = store()
	if not s then
		return "..."
	end
	if def.paidRandom and not s.allowed then
		return "Not for your account"
	end
	if def.kind == "pass" and s.owned and s.owned[def.key] then
		return "OWNED ✔"
	end
	if def.includes and s.owned then
		for _, k in def.includes do
			if s.owned[k] then
				return "You own part"
			end
		end
	end
	if def.once and s.bought and s.bought[def.key] then
		return "BOUGHT ✔"
	end
	if def.key == "WeeklyMythic" and s.weekly and s.weekly.bought then
		return "BOUGHT ✔"
	end
	if def.grants and def.grants.seasonPass and s.season then
		return "OWNED ✔"
	end
	return ""
end

-- Buys `key` (or, while purchases are off in Studio, test-grants it). `slot` = crate shelf slot.
function M.buy(key: string, slot: number?)
	local s = store()
	local def = Products.ByKey[key]
	if not s or not def then
		return
	end
	if s.live then
		Kit.call("Purchase", key, slot)
	elseif s.studio then
		local ok = Kit.call("DevGrant", key, slot)
		if ok and def.kind == "pass" then
			Reveal.message("TEST PASS", def.name, C.blue, def.icon or "⭐", "Studio only. Nothing was charged.")
		end
	else
		Toast.show("The shop opens soon!", "info")
	end
end

local function buyLabel(def: any): string
	local s = store()
	if s and s.live then
		return price(def)
	elseif s and s.studio then
		return "TEST BUY · " .. price(def)
	end
	return "SOON · " .. price(def)
end

--------------------------------------------------------------------------------
-- Item card (and the odds screen)
--------------------------------------------------------------------------------
local function buildItem()
	local window, body, footer = Panels.create("StoreItem", "Shop", {
		width = 500,
		height = 620,
		color = GOLD,
		footer = 132,
		onOpen = function(arg)
			M.showItem(arg)
		end,
	})
	item.window, item.body = window, body
	item.buy = Theme.button({ Text = "BUY", Color = C.green, Size = UDim2.new(1, 0, 0, 64), Position = UDim2.fromOffset(0, 0), TextSize = 30, OnClick = function()
		if item.key then
			local key, slot = item.key, item.slot
			Panels.close()
			M.buy(key, slot)
		end
	end, Parent = footer })
	item.close = Theme.button({ Text = "NO THANKS", Color = C.grey, Size = UDim2.new(1, 0, 0, 54), Position = UDim2.fromOffset(0, 74), TextSize = 26, OnClick = function()
		Panels.close()
	end, Parent = footer })
end

local function clearBody(body: Instance)
	for _, c in body:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

-- arg = key, or { key, slot, offer }
function M.showItem(arg: any)
	local key = if type(arg) == "table" then arg.key else arg
	local def = Products.ByKey[key]
	if not def or not item.body then
		return
	end
	item.key = key
	item.slot = if type(arg) == "table" then arg.slot else nil
	item.offer = type(arg) == "table" and arg.offer == true
	Panels.setTitle(item.window, if item.offer then "Special Offer" else def.name, if def.paidRandom then "Random prize: exact odds below" else "")
	local body = item.body
	clearBody(body)
	if body:IsA("ScrollingFrame") then
		body.CanvasPosition = Vector2.zero
	end
	local order = 0
	local function add(inst)
		order += 1
		inst.LayoutOrder = order
		return inst
	end
	local odds = StoreLogic.odds(key)
	-- Random items keep the top short so the odds are on screen next to the buy button.
	add(Theme.text({ Text = def.icon or "⭐", Size = UDim2.new(1, 0, 0, if odds then 46 else 84), TextSize = if odds then 40 else 70, TextStroke = false, Parent = body }))
	add(Theme.text({ Text = def.name, Size = UDim2.new(1, -10, 0, 40), TextSize = 32, TextColor3 = C.yellow, Parent = body }))
	local desc = def.description
	local s = store()
	if key == "WeeklyMythic" and s and s.weekly then
		desc = string.format("This week: %s as a Mythic. A new relic in %s.", s.weekly.name, clock(s.weekly.endsAt - now()))
	end
	add(Theme.text({ Text = desc, Size = UDim2.new(1, -10, 0, if odds then 46 else 60), TextSize = if odds then 18 else 20, TextWrapped = true, Parent = body }))
	add(Theme.text({ Text = price(def) .. (if def.kind == "pass" then "  ·  yours forever" else ""), Size = UDim2.new(1, -10, 0, 34), TextSize = 26, TextColor3 = C.green, Parent = body }))
	if odds then
		add(Theme.text({ Text = "🎲 EXACT ODDS", Size = UDim2.new(1, -6, 0, 36), TextSize = 28, TextColor3 = GOLD, Parent = body }))
		for _, group in odds.groups do
			add(Theme.text({ Text = group.title, Size = UDim2.new(1, -10, 0, 30), TextSize = 22, TextColor3 = C.yellow, Parent = body }))
			local same = #group.rows > 3
			for _, row in group.rows do
				same = same and math.abs(row.chance - group.rows[1].chance) < 1e-12
			end
			if same then
				-- Many equal chances (which relic): one line instead of a long list.
				local names = {}
				for _, row in group.rows do
					table.insert(names, row.name)
				end
				local line = Theme.card({ Size = UDim2.new(1, -10, 0, 30), BackgroundColor3 = C.panelDark, Parent = body })
				add(line)
				Theme.text({ Text = string.format("Each of these %d (1 in %d)", #group.rows, #group.rows), Size = UDim2.new(0.7, -10, 1, 0), Position = UDim2.fromOffset(10, 0), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 18, Parent = line })
				Theme.text({ Text = pct(group.rows[1].chance), Size = UDim2.new(0.3, -10, 1, 0), Position = UDim2.new(0.7, 0, 0, 0), TextXAlignment = Enum.TextXAlignment.Right, TextSize = 18, Parent = line })
				add(Theme.text({ Text = table.concat(names, ", "), Size = UDim2.new(1, -10, 0, 66), TextSize = 16, TextWrapped = true, TextColor3 = C.dim, Parent = body }))
				continue
			end
			for _, row in group.rows do
				local line = Theme.card({ Size = UDim2.new(1, -10, 0, 30), BackgroundColor3 = C.panelDark, Parent = body })
				add(line)
				Theme.text({ Text = row.name, Size = UDim2.new(0.7, -10, 1, 0), Position = UDim2.fromOffset(10, 0), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 18, Parent = line })
				Theme.text({ Text = pct(row.chance), Size = UDim2.new(0.3, -10, 1, 0), Position = UDim2.new(0.7, 0, 0, 0), TextXAlignment = Enum.TextXAlignment.Right, TextSize = 18, Parent = line })
			end
		end
		for _, note in odds.notes do
			add(Theme.text({ Text = "• " .. note, Size = UDim2.new(1, -10, 0, 46), TextSize = 17, TextWrapped = true, TextColor3 = C.dim, Parent = body }))
		end
	end
	local why = blockedText(def)
	Theme.setText(item.buy, if why ~= "" then why else buyLabel(def))
	Theme.setEnabled(item.buy, why == "" and s ~= nil and (s.live or s.studio))
	Theme.setText(item.close, if item.offer then "NO THANKS" else "CLOSE")
end

--------------------------------------------------------------------------------
-- Shop panel
--------------------------------------------------------------------------------
local function buildShop()
	local window, body = Panels.create("Shop", "Shop", {
		width = 540,
		height = 660,
		color = GOLD,
		subtitle = "Optional: everything can be earned free",
		onOpen = function()
			shop.sig = nil
			M.refreshShop()
		end,
	})
	shop.window, shop.body = window, body
end

local function card(parent: Instance, order: number, def: any)
	local c = Theme.card({ LayoutOrder = order, Size = UDim2.new(1, -6, 0, 124), BackgroundColor3 = C.panelDark, Parent = parent })
	Theme.text({ Text = def.icon or "⭐", Size = UDim2.fromOffset(64, 64), Position = UDim2.fromOffset(8, 8), TextSize = 46, TextStroke = false, Parent = c })
	Theme.text({ Text = def.name, Position = UDim2.fromOffset(80, 6), Size = UDim2.new(1, -90, 0, 30), TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, Parent = c })
	local desc = Theme.text({ Text = def.description, Position = UDim2.fromOffset(80, 36), Size = UDim2.new(1, -90, 0, 40), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextSize = 16, TextWrapped = true, TextColor3 = C.dim, Parent = c })
	local why = blockedText(def)
	local label = if why ~= "" then why elseif def.paidRandom then "SEE ODDS · " .. price(def) else buyLabel(def)
	local b = Theme.button({ Text = label, Color = if why ~= "" then C.grey elseif def.paidRandom then GOLD else C.green, Size = UDim2.fromOffset(250, 40), AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -8, 1, -6), TextSize = 19, OnClick = function()
		if def.paidRandom or def.key == "WeeklyMythic" then
			Panels.open("StoreItem", def.key)
		else
			M.buy(def.key)
		end
	end, Parent = c })
	Theme.setEnabled(b, why == "")
	return c, desc
end

function M.refreshShop()
	local s = store()
	if not s or not shop.body then
		return
	end
	local t = now()
	local running = {}
	if (s.cashBoostUntil or 0) > t then
		table.insert(running, "⚡ x2 cash " .. clock(s.cashBoostUntil - t))
	end
	if (s.partyUntil or 0) > t then
		table.insert(running, string.format("🎉 %s's party %s", s.partyBy or "?", clock(s.partyUntil - t)))
	end
	if (s.luckUntil or 0) > t then
		table.insert(running, "🍀 x2 luck " .. clock(s.luckUntil - t))
	end
	if (s.shieldUntil or 0) > t then
		table.insert(running, "🛡️ shield " .. clock(s.shieldUntil - t))
	end
	local parts = { tostring(s.live), tostring(s.allowed), tostring(s.studio), tostring(s.season), tostring(s.relicTokens), tostring(s.weekly and s.weekly.bought) }
	for k in s.owned or {} do
		table.insert(parts, k)
	end
	for k in s.bought or {} do
		table.insert(parts, "b" .. k)
	end
	table.sort(parts)
	local sig = table.concat(parts, ",")
	if sig ~= shop.sig then
		shop.sig = sig
		clearBody(shop.body)
		local body = shop.body
		shop.notice = Theme.text({ LayoutOrder = 0, Text = "", Size = UDim2.new(1, -6, 0, 50), TextSize = 19, TextWrapped = true, TextColor3 = C.ink, BackgroundColor3 = C.yellow, BackgroundTransparency = 0, Corner = 12, TextStroke = false, Parent = body })
		shop.running = Theme.text({ LayoutOrder = 1, Text = "", Size = UDim2.new(1, -6, 0, 30), TextSize = 19, TextColor3 = C.green, Parent = body })
		if (s.relicTokens or 0) > 0 then
			Theme.button({ LayoutOrder = 2, Text = string.format("🎯 PICK YOUR RELIC (%d)", s.relicTokens), Color = C.purple, Size = UDim2.new(1, -6, 0, 56), TextSize = 26, OnClick = function()
				Panels.open("PickRelic")
			end, Parent = body })
		end
		local order = 10
		local visible = StoreLogic.visible(s.allowed == true)
		for _, section in Products.Sections do
			local any = false
			for _, def in visible do
				if def.section == section.id then
					if not any then
						any = true
						order += 1
						Theme.text({ LayoutOrder = order, Text = section.title, Size = UDim2.new(1, -6, 0, 38), TextSize = 30, TextColor3 = GOLD, Parent = body })
						order += 1
						Theme.text({ LayoutOrder = order, Text = section.subtitle, Size = UDim2.new(1, -6, 0, 22), TextSize = 17, TextColor3 = C.dim, Parent = body })
					end
					order += 1
					local _, desc = card(body, order, def)
					if def.key == "WeeklyMythic" then
						shop.weeklyDesc = desc
					end
				end
			end
		end
		if not s.allowed then
			order += 1
			Theme.text({ LayoutOrder = order, Text = "Random prizes aren't sold to your account. Pick Your Relic lets you choose any relic instead.", Size = UDim2.new(1, -6, 0, 50), TextSize = 17, TextWrapped = true, TextColor3 = C.dim, Parent = body })
		end
	end
	shop.notice.Text = if s.live then "Thanks for supporting the game!" elseif s.studio then "Studio test shop: TEST BUY is free and runs the real reward." else "The shop opens soon. Everything here can also be earned by playing."
	shop.running.Text = if #running > 0 then table.concat(running, "   ") else ""
	shop.running.Visible = #running > 0
	if shop.weeklyDesc and s.weekly then
		shop.weeklyDesc.Text = string.format("This week: %s as a Mythic. New relic in %s. Once per week.", s.weekly.name, clock(s.weekly.endsAt - t))
	end
end

--------------------------------------------------------------------------------
-- Pick Your Relic
--------------------------------------------------------------------------------
local function buildPick()
	local _, body = Panels.create("PickRelic", "Pick Your Relic", {
		width = 500,
		height = 620,
		color = C.purple,
		subtitle = "It arrives as a Legendary",
		onOpen = function()
			M.refreshPick()
		end,
	})
	pick.body = body
	for i, relic in Collection.Relics do
		local c = Theme.card({ LayoutOrder = i, Size = UDim2.new(1, -6, 0, 70), BackgroundColor3 = C.panelDark, Parent = body })
		Theme.text({ Text = relic.name, Size = UDim2.new(0.6, -10, 0, 34), Position = UDim2.fromOffset(10, 4), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 24, Parent = c })
		Theme.text({ Text = relic.text, Size = UDim2.new(0.6, -10, 0, 26), Position = UDim2.fromOffset(10, 38), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 18, TextColor3 = C.dim, Parent = c })
		Theme.button({ Text = "PICK", Color = C.purple, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.new(0.35, 0, 1, -14), TextSize = 26, OnClick = function()
			local ok, w = Kit.call("PickRelic", relic.id)
			if ok then
				Panels.close()
				if type(w) == "table" then
					Reveal.weapon(w)
				end
			end
		end, Parent = c })
	end
	pick.count = Theme.text({ LayoutOrder = 0, Text = "", Size = UDim2.new(1, -6, 0, 34), TextSize = 22, Parent = body })
end

function M.refreshPick()
	local s = store()
	if pick.count then
		pick.count.Text = string.format("Picks left: %d", s and s.relicTokens or 0)
	end
end

--------------------------------------------------------------------------------
-- Moment offers (small, inline, closable)
--------------------------------------------------------------------------------
local function buildMoment()
	local layer = Panels.layer("Moment")
	local f = Theme.card({ Name = "MomentOffer", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -150), Size = UDim2.fromOffset(520, 70), BackgroundColor3 = C.panelDark, Visible = false, Parent = layer })
	Theme.autoScale(f, 0.85)
	moment.frame = f
	moment.text = Theme.text({ Text = "", Size = UDim2.new(1, -290, 1, 0), Position = UDim2.fromOffset(12, 0), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 19, TextWrapped = true, Parent = f })
	moment.button = Theme.button({ Text = "", Color = C.green, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -66, 0.5, 0), Size = UDim2.fromOffset(200, 52), TextSize = 20, OnClick = function()
		local key, slot = moment.key, moment.slot
		f.Visible = false
		if key then
			local def = Products.ByKey[key]
			if def and def.paidRandom then
				Panels.open("StoreItem", { key = key, slot = slot })
			else
				M.buy(key, slot)
			end
		end
	end, Parent = f })
	Theme.button({ Text = "✕", Color = C.red, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(52, 52), TextSize = 26, OnClick = function()
		f.Visible = false
	end, Parent = f })
end

-- A small offer pill for 8 seconds. Nothing shows while the shop is closed (outside Studio).
function M.moment(text: string, key: string, slot: number?)
	local s = store()
	local def = Products.ByKey[key]
	if not s or not def or not moment.frame or not (s.live or s.studio) then
		return
	end
	if blockedText(def) ~= "" then
		return
	end
	moment.key, moment.slot = key, slot
	moment.text.Text = text
	Theme.setText(moment.button, if def.paidRandom then "SEE ODDS" else price(def))
	moment.frame.Visible = true
	local token = {}
	moment.token = token
	task.delay(8, function()
		if moment.token == token then
			moment.frame.Visible = false
		end
	end)
end

-- Whether moment buttons (crate skip, spin again) should show at all.
function M.open(): boolean
	local s = store()
	return s ~= nil and (s.live or s.studio)
end

function M.canRandom(): boolean
	return allowed()
end

--------------------------------------------------------------------------------
-- Paced popups
--------------------------------------------------------------------------------
local pendingOffer: any = nil
local idleSince = 0
local lastRank: number? = nil
local rankChangedAt = -math.huge

local function busy(): boolean
	if Panels.current() ~= nil or Reveal.isOpen() then
		return true
	end
	if player:GetAttribute("Carrying") ~= nil or player:GetAttribute("CarryingMeteor") == true then
		return true
	end
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.MoveDirection.Magnitude > 0.1
end

local function offerLoop()
	while true do
		task.wait(1)
		-- Track calm every second, offer or not, so a rebirth just before an offer still counts.
		local p = State.profile
		local rank = p and p.evolutionRank or 0
		if lastRank ~= nil and rank ~= lastRank then
			rankChangedAt = os.clock() -- a rebirth reveal is playing: let it finish first
		end
		lastRank = rank
		if busy() then
			idleSince = os.clock()
		end
		if pendingOffer then
			if os.clock() - pendingOffer.at > 60 then
				pendingOffer = nil -- never got a free moment: drop it
			else
				local s = store()
				local def = Products.ByKey[pendingOffer.key]
				local calm = os.clock() - idleSince >= 4 and os.clock() - rankChangedAt >= 20
				if s and def and blockedText(def) == "" and calm then
					local key = pendingOffer.key
					pendingOffer = nil
					local ok = Net.call("OfferShown", key)
					if ok then
						Panels.open("StoreItem", { key = key, offer = true })
					end
				end
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Pass pads
--------------------------------------------------------------------------------
local padState = { key = nil, since = 0, fired = false }

local function padLoop()
	while true do
		task.wait(0.2)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local world = Workspace:FindFirstChild("World")
		local hub = world and world:FindFirstChild("Hub")
		local pads = hub and hub:FindFirstChild("PassPads")
		local on = nil
		if root and pads then
			for _, pad in pads:GetChildren() do
				local key = pad:GetAttribute("ProductKey")
				if key and pad:IsA("BasePart") then
					local rel = pad.CFrame:PointToObjectSpace(root.Position)
					if math.abs(rel.X) <= pad.Size.X / 2 + 0.5 and math.abs(rel.Z) <= pad.Size.Z / 2 + 0.5 and rel.Y > -1 and rel.Y < 7 then
						on = key
						break
					end
				end
			end
		end
		if on ~= padState.key then
			padState.key, padState.since, padState.fired = on, os.clock(), false
		elseif on and not padState.fired and os.clock() - padState.since >= 1.5 then
			padState.fired = true
			if not Panels.isOpen("StoreItem") then
				Panels.open("StoreItem", on)
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Purchase results
--------------------------------------------------------------------------------
local function onPurchased(info: any)
	if type(info) ~= "table" then
		return
	end
	local tag = if info.test then " (test)" else ""
	if info.weapons and #info.weapons > 0 then
		for _, w in info.weapons do
			Reveal.weapon(w)
		end
		if info.coins and info.coins > 0 then
			Toast.show("+" .. Theme.money(info.coins) .. tag, "good")
		end
		return
	end
	local detail = ""
	if info.coins and info.coins > 0 then
		detail = "+" .. Theme.money(info.coins)
	elseif info.spins then
		detail = string.format("+%d Lucky Anvil spin%s", info.spins, if info.spins == 1 then "" else "s")
	elseif info.relicTokens then
		detail = "Open the shop to pick your relic!"
	end
	local def = Products.ByKey[info.key]
	Reveal.message("THANK YOU!", (info.name or "") .. tag, C.green, def and def.icon or "🎁", detail)
end

--------------------------------------------------------------------------------
function M.init()
	buildShop()
	buildItem()
	buildPick()
	buildMoment()
	Net.on("Purchased", onPurchased)
	Net.on("Offer", function(info)
		if type(info) == "table" and type(info.key) == "string" then
			pendingOffer = { key = info.key, at = os.clock() }
		end
	end)
	Net.on("Steal", function(info)
		if type(info) == "table" and info.victim == player.UserId and info.outcome == "Started" then
			task.delay(1.5, function()
				M.moment("Keep thieves out for an hour?", "ThiefShield")
			end)
		end
	end)
end

function M.start()
	State.observe(function()
		if Panels.isOpen("Shop") then
			M.refreshShop()
		end
		if Panels.isOpen("PickRelic") then
			M.refreshPick()
		end
	end)
	task.spawn(offerLoop)
	task.spawn(padLoop)
	task.spawn(function()
		while true do
			task.wait(1)
			if Panels.isOpen("Shop") then
				M.refreshShop()
			end
		end
	end)
end

return M
