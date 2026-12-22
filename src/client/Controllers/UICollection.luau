--!nonstrict
--[[
	Collection panel (fun pass, stage 3) and toy powers.

	One scrolling page, opened from the BOOK button, the Lucky Anvil, the Starforged pedestal
	or your Crate Shelf (the arg scrolls to that part):
	  * Starforged Blade: five part bars and FORGE.
	  * Lucky Anvil: SPIN or the countdown, with the exact odds right there.
	  * Crate Shelf: three slots with countdowns, OPEN, the odds and the Royal pity count.
	  * Pity: forges left until a guaranteed Legendary.
	  * Toys: your relics, EQUIP / UNEQUIP.
	  * Collection Book: class x rarity grid, relics and mutations, CLAIM for milestones.
	Locked parts say when they open (one new system at a time).

	Toy powers run here on your own character (movement is client-owned). They never touch
	earnings, and the dash is off while you carry loot.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local State = require(script.Parent.Parent.State)
local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Panels = require(UI.Panels)
local Data = require(UI.Data)
local Kit = require(UI.Kit)
local Toast = require(UI.Toast)
local Reveal = require(UI.Reveal)

local Collection = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Collection"))
local Fun = require(ReplicatedStorage.Shared.Config:WaitForChild("Fun"))

local M = { Priority = 10 }
local C = Theme.Colors
local player = Players.LocalPlayer
local ui: any = {}

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function clock(sec: number): string
	sec = math.max(0, math.floor(sec))
	local h = sec // 3600
	local m = (sec % 3600) // 60
	local s = sec % 60
	if h > 0 then
		return string.format("%d:%02d:%02d", h, m, s)
	end
	return string.format("%d:%02d", m, s)
end

local function pct(x: number): string
	local v = x * 100
	if v >= 1 then
		return string.format("%g%%", math.floor(v * 10 + 0.5) / 10)
	end
	return string.format("%g%%", math.floor(v * 100 + 0.5) / 100)
end

local function header(parent: Instance, order: number, text: string, color: Color3): TextLabel
	return Theme.text({ LayoutOrder = order, Text = text, Size = UDim2.new(1, -6, 0, 38), TextSize = 30, TextColor3 = color, Parent = parent })
end

local function small(parent: Instance, order: number, text: string, h: number?): TextLabel
	return Theme.text({
		LayoutOrder = order,
		Text = text,
		Size = UDim2.new(1, -10, 0, h or 26),
		TextSize = 18,
		TextWrapped = true,
		TextColor3 = C.text,
		Parent = parent,
	})
end

local function locked(parent: Instance, order: number, text: string): Frame
	local card = Theme.card({ LayoutOrder = order, Size = UDim2.new(1, -6, 0, 54), BackgroundColor3 = Theme.shade(C.grey, -0.4), Visible = false, Parent = parent })
	Theme.text({ Text = "🔒 " .. text, Size = UDim2.new(1, -16, 1, 0), Position = UDim2.fromOffset(8, 0), TextScaled = true, Parent = card })
	return card
end

--------------------------------------------------------------------------------
-- Build
--------------------------------------------------------------------------------
local function build()
	local window, body = Panels.create("Collection", "Collection", {
		width = 520,
		height = 640,
		color = Color3.fromRGB(120, 70, 220),
		subtitle = "Crates, spins and your dream blade",
		onOpen = function(arg)
			M.refresh()
			M.scrollTo(arg)
		end,
	})
	ui.window, ui.body = window, body

	-- Starforged Blade
	ui.dreamHeader = header(body, 10, "⭐ STARFORGED BLADE", C.yellow)
	ui.dreamBars = {}
	for i, part in Collection.DreamParts do
		local bar = Theme.bar({ LayoutOrder = 10 + i, Size = UDim2.new(1, -6, 0, 40), FillColor = C.yellow, Parent = body })
		ui.dreamBars[part.id] = bar
	end
	ui.dreamButton = Theme.button({ LayoutOrder = 17, Text = "FORGE IT!", Color = C.yellow, Size = UDim2.new(1, -6, 0, 58), TextSize = 30, Visible = false, OnClick = function()
		local ok = Kit.call("ForgeDream")
		if ok then
			Reveal.message("STARFORGED!", "The Starforged Blade", C.yellow, "⭐", "It's yours. Everyone saw!")
		end
	end, Parent = body })

	-- Lucky Anvil
	ui.spinHeader = header(body, 20, "🍀 LUCKY ANVIL", C.green)
	ui.spinLocked = locked(body, 21, "Opens after your first REBIRTH")
	ui.spinButton = Theme.button({ LayoutOrder = 22, Text = "SPIN!", Color = C.green, Size = UDim2.new(1, -6, 0, 60), TextSize = 32, OnClick = function()
		M.spin()
	end, Parent = body })
	-- Moment offer: one more spin now (random prize, so it opens the odds card first).
	ui.spinAgain = Theme.button({ Name = "zSpinAgain", LayoutOrder = 22, Text = "🎰 SPIN AGAIN NOW · SEE ODDS", Color = Color3.fromRGB(255, 170, 30), Size = UDim2.new(1, -6, 0, 44), TextSize = 22, Visible = false, OnClick = function()
		Panels.open("StoreItem", "Spin1")
	end, Parent = body })
	local odds = {}
	for _, row in Collection.Spin do
		table.insert(odds, string.format("%s %s", row.text, pct(row.chance)))
	end
	ui.spinOdds = small(body, 23, "Chances: " .. table.concat(odds, " · "), 66)

	-- Crate Shelf
	ui.crateHeader = header(body, 30, "📦 CRATE SHELF", C.orange)
	ui.crateLocked = locked(body, 31, "Opens after REBIRTH 2")
	ui.slots = {}
	for i = 1, Collection.ShelfSlots + 1 do -- the 4th slot is the Extra Crate Slot pass
		local card = Theme.card({ LayoutOrder = 31 + i, Size = UDim2.new(1, -6, 0, 64), BackgroundColor3 = Theme.shade(C.orange, -0.5), Parent = body })
		local name = Theme.text({ Text = "Empty slot", Size = UDim2.new(0.55, -10, 1, 0), Position = UDim2.fromOffset(10, 0), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 24, TextWrapped = true, Parent = card })
		local btn = Theme.button({ Text = "OPEN", Color = C.green, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.new(0.42, 0, 1, -12), TextSize = 26, OnClick = function()
			local slot = ui.slots[i]
			if slot.skipKey then
				-- Moment offer: finish this crate now.
				local okS, Store = pcall(require, script.Parent.UIStore)
				if okS then
					Store.buy(slot.skipKey, i)
				end
			else
				M.openCrate(i)
			end
		end, Parent = card })
		ui.slots[i] = { card = card, name = name, button = btn }
	end
	local crateOdds = {}
	for _, kind in Collection.CrateOrder do
		local def = Collection.Crates[kind]
		local parts = {}
		for r = 3, 6 do
			if (def.odds[r] or 0) > 0 then
				table.insert(parts, string.format("%s %s", Theme.RarityNames[r], pct(def.odds[r])))
			end
		end
		table.insert(crateOdds, def.name .. ": " .. table.concat(parts, ", "))
	end
	ui.crateOdds = small(body, 36, table.concat(crateOdds, "\n") .. "\nEvery relic: 30% mutation chance.", 98)
	ui.royalPity = small(body, 37, "")

	-- Pity
	ui.forgePity = Theme.bar({ LayoutOrder = 40, Size = UDim2.new(1, -6, 0, 40), FillColor = Theme.rarityColor(5), Parent = body })

	-- Toys
	ui.toyHeader = header(body, 50, "🧸 TOYS", C.pink)
	ui.toyList = Theme.make("Frame", { LayoutOrder = 51, Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = body })
	Theme.list(ui.toyList, 6)
	ui.toyEmpty = small(body, 52, "Relics from crates are toys. Each one has a silly power!", 48)

	-- Book
	ui.bookHeader = header(body, 60, "📖 COLLECTION BOOK", C.purple)
	ui.bookLocked = locked(body, 61, "Opens after REBIRTH 2")
	ui.bookBar = Theme.bar({ LayoutOrder = 62, Size = UDim2.new(1, -6, 0, 40), FillColor = C.purple, Parent = body })
	ui.bookClaim = Theme.button({ LayoutOrder = 63, Text = "CLAIM REWARD", Color = C.green, Size = UDim2.new(1, -6, 0, 52), TextSize = 26, Visible = false, OnClick = function()
		local ok, res = Kit.call("ClaimBook")
		if ok and res and #res.granted > 0 then
			Reveal.message("BOOK REWARD!", Collection.Crates[res.granted[1]].name, C.purple, "📦", "It's on your Crate Shelf")
		end
	end, Parent = body })
	ui.bookGrid = Theme.make("Frame", { LayoutOrder = 64, Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = body })
	Theme.list(ui.bookGrid, 4)
	ui.bookRows = {}
	for c, name in Data.ClassNames do
		local row = Theme.make("Frame", { LayoutOrder = c, Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, Parent = ui.bookGrid })
		Theme.text({ Text = name, Size = UDim2.new(0.34, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 20, Parent = row })
		local cells = {}
		for r = 1, 6 do
			cells[r] = Theme.make("Frame", {
				Size = UDim2.new(0.1, -4, 1, -4),
				Position = UDim2.new(0.34 + (r - 1) * 0.11, 0, 0, 2),
				BackgroundColor3 = Theme.rarityColor(r),
				Corner = 8,
				Stroke = { Color = C.ink, Thickness = 2 },
				Parent = row,
			})
		end
		ui.bookRows[c] = cells
	end
	ui.bookExtra = small(ui.bookGrid, 20, "", 52)
end

function M.scrollTo(arg: any)
	local target = ({ dream = ui.dreamHeader, spin = ui.spinHeader, crates = ui.crateHeader, book = ui.bookHeader })[arg]
	ui.body.CanvasPosition = Vector2.zero
	if target then
		task.defer(function()
			local y = target.AbsolutePosition.Y - ui.body.AbsolutePosition.Y + ui.body.CanvasPosition.Y
			ui.body.CanvasPosition = Vector2.new(0, math.max(0, y - 6))
		end)
	end
end

--------------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------------
local function popcount(x: number): number
	local n = 0
	while x ~= 0 do
		n += bit32.band(x, 1)
		x = bit32.rshift(x, 1)
	end
	return n
end

function M.refresh()
	local p = State.profile
	if not p or not ui.window then
		return
	end
	local coll = p.collection or {}
	local rank = p.evolutionRank or 0
	local t = now()

	-- Dream
	local allDone = true
	for _, part in coll.dream or {} do
		local def
		for _, d in Collection.DreamParts do
			if d.id == part.id then
				def = d
			end
		end
		local bar = ui.dreamBars[part.id]
		if bar and def then
			local shown = if part.id == "heartEmber" then string.format("%d/%d min", part.value // 60, part.goal // 60) else string.format("%d/%d", part.value, part.goal)
			Theme.setBar(bar, part.value / part.goal, string.format("%s %s: %s  %s", if part.done then "✅" else "⬜", def.name, def.text, shown))
		end
		allDone = allDone and part.done
	end
	ui.dreamButton.Visible = allDone and not coll.starforged
	ui.dreamHeader.Text = if coll.starforged then "⭐ STARFORGED BLADE: YOURS!" else "⭐ STARFORGED BLADE"

	-- Spin
	local spinOpen = Fun.unlocked("spin", p)
	ui.spinLocked.Visible = not spinOpen
	ui.spinButton.Visible = spinOpen
	ui.spinOdds.Visible = spinOpen
	if spinOpen then
		local left = (coll.spinAt or 0) - t
		local bonus = coll.bonusSpins or (p.daily and p.daily.bonusSpins) or 0
		if left > 0 and bonus > 0 then
			Theme.setText(ui.spinButton, string.format("SPIN! (%d saved)", bonus))
			Theme.setEnabled(ui.spinButton, true)
		else
			Theme.setText(ui.spinButton, if left <= 0 then "FREE SPIN!" else "Free spin in " .. clock(left))
			Theme.setEnabled(ui.spinButton, left <= 0)
		end
		local okS, Store = pcall(require, script.Parent.UIStore)
		ui.spinAgain.Visible = left > 0 and bonus <= 0 and okS and Store.open() and Store.canRandom()
	else
		ui.spinAgain.Visible = false
	end

	-- Crates
	local cratesOpen = Fun.unlocked("crates", p)
	ui.crateLocked.Visible = not cratesOpen
	ui.crateOdds.Visible = cratesOpen
	ui.royalPity.Visible = cratesOpen
	ui.royalPity.Text = string.format("Royal Crate: a Mythic for sure in %d more", Collection.RoyalMythicPity - (coll.royalPity or 0))
	local extraSlot = p.store and p.store.owned and p.store.owned.ExtraCrateSlot
	local okStore, Store = pcall(require, script.Parent.UIStore)
	local shopOpen = okStore and Store.open()
	for i, slot in ui.slots do
		local crate = coll.crates and coll.crates[i]
		slot.card.Visible = cratesOpen and (i <= Collection.ShelfSlots or extraSlot or crate ~= nil)
		slot.skipKey = nil
		if crate then
			local def = Collection.Crates[crate.k]
			local left = crate.at - t
			slot.name.Text = def.name .. (if left > 0 then "\n" .. clock(left) else "\nREADY!")
			slot.button.Visible = true
			if left > 0 and shopOpen then
				-- Moment offer: the cheapest skip that finishes this crate.
				local key = if left <= 3600 then "CrateSkip1" elseif left <= 4 * 3600 then "CrateSkip4" else "CrateSkip12"
				local Products = require(ReplicatedStorage.Shared.Config.Products)
				slot.skipKey = key
				Theme.setEnabled(slot.button, true)
				Theme.setText(slot.button, "⏩ R$ " .. tostring(Products.ByKey[key].illustrativeRobux))
			else
				Theme.setEnabled(slot.button, left <= 0)
				Theme.setText(slot.button, if left <= 0 then "OPEN" else "⏳")
			end
		else
			slot.name.Text = "Empty slot"
			slot.button.Visible = false
		end
	end

	-- Pity
	local forged = coll.forgePity or 0
	Theme.setBar(ui.forgePity, forged / Collection.ForgeLegendaryPity, string.format("Legendary for sure in %d forges", math.max(1, Collection.ForgeLegendaryPity - forged)))

	-- Toys (rebuilt only when the owned relics or the equipped toy change, so taps aren't lost)
	local keyParts = { tostring(coll.toy) }
	for _, w in p.weapons or {} do
		if w.rl then
			table.insert(keyParts, w.rl)
		end
	end
	table.sort(keyParts)
	local toyKey = table.concat(keyParts, ",")
	if ui.toyKey ~= toyKey then
	ui.toyKey = toyKey
	for _, child in ui.toyList:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local seen = {}
	local count = 0
	for _, w in p.weapons or {} do
		local relic = w.rl and Collection.RelicById[w.rl]
		if relic and not seen[w.rl] then
			seen[w.rl] = true
			count += 1
			local on = coll.toy == w.rl
			local row = Theme.card({ LayoutOrder = relic.index, Size = UDim2.new(1, 0, 0, 52), BackgroundColor3 = Theme.shade(C.pink, -0.5), Parent = ui.toyList })
			Theme.text({ Text = relic.name .. " · " .. relic.text, Size = UDim2.new(0.62, -10, 1, 0), Position = UDim2.fromOffset(10, 0), TextXAlignment = Enum.TextXAlignment.Left, TextScaled = true, Parent = row })
			Theme.button({ Text = if on then "PUT AWAY" else "PLAY", Color = if on then C.grey else C.pink, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0), Size = UDim2.new(0.36, 0, 1, -10), TextSize = 22, OnClick = function()
				Kit.call("EquipToy", if on then nil else w.id)
			end, Parent = row })
		end
	end
	ui.toyEmpty.Visible = count == 0
	end

	-- Book
	local bookOpen = Fun.unlocked("book", p)
	ui.bookLocked.Visible = not bookOpen
	ui.bookBar.Visible = bookOpen
	ui.bookGrid.Visible = bookOpen
	local book = coll.book or {}
	Theme.setBar(ui.bookBar, (coll.bookCount or 0) / math.max(1, coll.bookTotal or 48), string.format("%d / %d found", coll.bookCount or 0, coll.bookTotal or 48))
	local nextM = Collection.BookMilestones[(coll.bookClaimed or 0) + 1]
	ui.bookClaim.Visible = bookOpen and nextM ~= nil and (coll.bookCount or 0) >= nextM.at
	for c, cells in ui.bookRows do
		local mask = book.cr and book.cr[c] or 0
		for r, cell in cells do
			local has = bit32.band(mask, bit32.lshift(1, r - 1)) ~= 0
			cell.BackgroundTransparency = if has then 0 else 0.8
		end
	end
	ui.bookExtra.Text = string.format(
		"Relics %d/%d · Mutations %d/%d%s",
		popcount(book.rl or 0),
		#Collection.Relics,
		popcount(book.mu or 0),
		#Fun.Mutations,
		if nextM then string.format("\nNext reward at %d: %s", nextM.at, Collection.Crates[nextM.crate].name) else ""
	)
end

--------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------
function M.spin()
	if ui.spinning then
		return
	end
	ui.spinning = true
	local ok, res = Kit.call("Spin")
	ui.spinning = false
	if not ok or not res then
		return
	end
	local prize = res.prize
	local detail = if res.coins then "+" .. Theme.money(res.coins) elseif prize.crate then "It's on your Crate Shelf" else nil
	Reveal.message(prize.short or "PRIZE!", prize.text, C.green, "🍀", detail)
	M.refresh()
end

function M.openCrate(slot: number)
	local ok, res = Kit.call("OpenCrate", slot)
	if not ok or not res then
		return
	end
	local w = res.weapon
	Reveal.weapon(w, {})
	local relic = Collection.RelicById[w.rl]
	if relic then
		Toast.show(string.format("🧸 New toy: %s (%s)! +%d Star Fragment%s", relic.name, relic.text, res.fragments, if res.fragments == 1 then "" else "s"), "good")
	end
	M.refresh()
end

--------------------------------------------------------------------------------
-- Toy powers
--------------------------------------------------------------------------------
local TRAILS = {
	bubbles = { Color3.fromRGB(170, 230, 255), "rbxasset://textures/particles/smoke_main.dds" },
	snow = { Color3.fromRGB(235, 245, 255), "rbxasset://textures/particles/sparkles_main.dds" },
	ice = { Color3.fromRGB(150, 220, 255), "rbxasset://textures/particles/sparkles_main.dds" },
	sparks = { Color3.fromRGB(255, 220, 80), "rbxasset://textures/particles/sparkles_main.dds" },
	comet = { Color3.fromRGB(255, 240, 160), "rbxasset://textures/particles/sparkles_main.dds" },
	disco = { Color3.fromRGB(255, 80, 220), "rbxasset://textures/particles/sparkles_main.dds" },
	rainbow = { Color3.fromRGB(255, 120, 120), "rbxasset://textures/particles/sparkles_main.dds" },
}
local toyState: any = { power = nil, lastDash = 0 }

local function carrying(): boolean
	return player:GetAttribute("CarryingMeteor") == true or player:GetAttribute("Carrying") ~= nil
end

local function applyToy()
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hum or not hrp then
		return
	end
	local id = player:GetAttribute("Toy")
	local relic = id and Collection.RelicById[id]
	local power = relic and relic.power or nil
	if toyState.power == power and toyState.char == char then
		return
	end
	toyState.power, toyState.char = power, char
	local old = hrp:FindFirstChild("ToyTrail")
	if old then
		old:Destroy()
	end
	hum.UseJumpPower = false
	hum.JumpHeight = if power == "bounce" then 18 elseif power == "jelly" then 13 else 7.2
	local trail = TRAILS[power or ""]
	if trail then
		local e = Instance.new("ParticleEmitter")
		e.Name = "ToyTrail"
		e.Texture = trail[2]
		e.Color = if power == "rainbow" or power == "disco"
			then ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 70, 70)),
				ColorSequenceKeypoint.new(0.33, Color3.fromRGB(255, 220, 60)),
				ColorSequenceKeypoint.new(0.66, Color3.fromRGB(70, 230, 120)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 120, 255)),
			})
			else ColorSequence.new(trail[1])
		e.LightEmission = 0.8
		e.Rate = 24
		e.Lifetime = NumberRange.new(0.6, 1.2)
		e.Speed = NumberRange.new(0.5, 1.5)
		e.Size = NumberSequence.new(0.6, 0)
		e.Parent = hrp
	end
end

local function onJump()
	local power = toyState.power
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return
	end
	if power == "dash" and not carrying() and os.clock() - toyState.lastDash > 3 then
		toyState.lastDash = os.clock()
		hrp.AssemblyLinearVelocity += hrp.CFrame.LookVector * 70
	elseif power == "squeak" then
		local s = Instance.new("Sound")
		s.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		s.PlaybackSpeed = 1.6
		s.Volume = 0.6
		s.Parent = hrp
		s:Play()
		game:GetService("Debris"):AddItem(s, 2)
	end
end

local function floatStep()
	if toyState.power ~= "float" then
		return
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp and hrp.AssemblyLinearVelocity.Y < -12 then
		local v = hrp.AssemblyLinearVelocity
		hrp.AssemblyLinearVelocity = Vector3.new(v.X, -12, v.Z)
	end
end

--------------------------------------------------------------------------------
function M.init()
	build()
end

function M.start()
	State.observe(function()
		if Panels.isOpen("Collection") then
			M.refresh()
		end
	end)
	UserInputService.JumpRequest:Connect(onJump)
	RunService.Heartbeat:Connect(floatStep)
	task.spawn(function()
		while true do
			if Panels.isOpen("Collection") then
				M.refresh()
			end
			pcall(applyToy)
			task.wait(1)
		end
	end)
	-- Rebirth reward reveal when a new rank unlocks something.
	local lastRank = nil
	State.observe(function(p)
		local rank = p and p.evolutionRank or 0
		if lastRank and rank > lastRank then
			local theme = Collection.themeFor(rank)
			local unlock = if rank == Collection.Unlocks.spin then "🍀 Lucky Anvil + 🐾 Pets unlocked!"
				elseif rank == Collection.Unlocks.crates then "📦 Crate Shelf + 📖 Collection Book unlocked!"
				elseif rank == Collection.Unlocks.mastersMark then "⭐ Master's Mark earned!"
				else nil
			task.delay(2.5, function()
				Reveal.message("NEW YARD!", theme.name, C.purple, "🏰", unlock)
			end)
		end
		lastRank = rank
	end)
end

return M
