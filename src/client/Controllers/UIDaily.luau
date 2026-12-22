--!nonstrict
--[[
	Daily panel (fun pass, stage 4): login streak, daily quests, the season pass and the Forge
	League, plus the WELCOME BACK reveal for offline earnings. Opened from the DAILY button,
	which appears after 10 minutes of play and shows a red dot when something can be claimed.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")

local State = require(script.Parent.Parent.State)
local Net = require(script.Parent.Parent.Net)
local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Panels = require(UI.Panels)
local Kit = require(UI.Kit)
local Toast = require(UI.Toast)
local Reveal = require(UI.Reveal)

local Return = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Return"))

local M = { Priority = 10 }
local C = Theme.Colors
local ui: any = {}

local function clock(sec: number): string
	sec = math.max(0, math.floor(sec))
	local d = sec // 86400
	local h = (sec % 86400) // 3600
	local m = (sec % 3600) // 60
	if d > 0 then
		return string.format("%dd %dh", d, h)
	end
	return string.format("%dh %02dm", h, m)
end

local function header(parent, order, text, color)
	return Theme.text({ LayoutOrder = order, Text = text, Size = UDim2.new(1, -6, 0, 38), TextSize = 30, TextColor3 = color, Parent = parent })
end

local function small(parent, order, text, h)
	return Theme.text({ LayoutOrder = order, Text = text, Size = UDim2.new(1, -10, 0, h or 26), TextSize = 18, TextWrapped = true, Parent = parent })
end

local function gotText(got: any): string
	if not got then
		return ""
	end
	local parts = {}
	if got.coins and got.coins > 0 then
		table.insert(parts, "+" .. Theme.money(got.coins))
	end
	if got.crate then
		table.insert(parts, "crate on your shelf")
	end
	if got.spins then
		table.insert(parts, string.format("+%d spin%s", got.spins, if got.spins == 1 then "" else "s"))
	end
	if got.royalSeal then
		table.insert(parts, "ROYAL SEAL!")
	end
	return table.concat(parts, "  ")
end

--------------------------------------------------------------------------------
local function build()
	local _, body = Panels.create("Daily", "Daily", {
		width = 520,
		height = 640,
		color = Color3.fromRGB(40, 150, 220),
		subtitle = "Come back every day!",
		onOpen = function()
			M.refresh()
		end,
	})
	ui.body = body

	ui.weekend = Theme.card({ LayoutOrder = 1, Size = UDim2.new(1, -6, 0, 44), BackgroundColor3 = Color3.fromRGB(120, 70, 230), Visible = false, Parent = body })
	Theme.text({ Text = "☄️ METEOR WEEKEND! A meteor every 45 seconds", Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(6, 0), TextScaled = true, Parent = ui.weekend })

	-- Streak
	header(body, 10, "📅 LOGIN STREAK", C.yellow)
	local row = Theme.make("Frame", { LayoutOrder = 11, Size = UDim2.new(1, -6, 0, 70), BackgroundTransparency = 1, Parent = body })
	ui.days = {}
	for d = 1, 7 do
		local cell = Theme.card({
			Size = UDim2.new(1 / 7, -4, 1, 0),
			Position = UDim2.new((d - 1) / 7, 2, 0, 0),
			BackgroundColor3 = Theme.shade(C.yellow, -0.5),
			Parent = row,
		})
		local label = Theme.text({ Text = (if d == 7 then "👑" else "") .. tostring(d), Size = UDim2.new(1, 0, 1, 0), TextSize = 26, Parent = cell })
		ui.days[d] = { cell = cell, label = label }
	end
	ui.streakText = small(body, 12, "", 26)
	ui.streakButton = Theme.button({ LayoutOrder = 13, Text = "CLAIM", Color = C.green, Size = UDim2.new(1, -6, 0, 56), TextSize = 28, OnClick = function()
		local ok, res = Kit.call("ClaimStreak")
		if ok and res then
			Reveal.message(string.format("DAY %d!", res.day), res.reward.text, C.yellow, if res.day == 7 then "👑" else "📅", gotText(res.got))
		end
	end, Parent = body })

	-- Quests
	header(body, 20, "📜 DAILY QUESTS", C.orange)
	ui.quests = {}
	for i = 1, Return.QuestsPerDay do
		local card = Theme.card({ LayoutOrder = 20 + i, Size = UDim2.new(1, -6, 0, 62), BackgroundColor3 = Theme.shade(C.orange, -0.5), Parent = body })
		local bar = Theme.bar({ Size = UDim2.new(0.6, -10, 0, 40), Position = UDim2.new(0, 8, 0.5, -20), FillColor = C.orange, Parent = card })
		local btn = Theme.button({ Text = "CLAIM", Color = C.green, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.new(0.37, 0, 1, -12), TextSize = 22, OnClick = function()
			local ok, res = Kit.call("ClaimQuest", i)
			if ok and res then
				Toast.show("📜 Quest done! " .. gotText(res.got) .. "  +100 pass XP", "good")
				if res.bonus then
					Reveal.message("ALL QUESTS!", res.bonus.text, C.orange, "📜", gotText(res.bonusGot))
				end
			end
		end, Parent = card })
		ui.quests[i] = { card = card, bar = bar, button = btn }
	end
	ui.questNote = small(body, 25, "Each quest: 10 min of cash + 100 pass XP. All three: a Wooden Crate. New quests every day at 00:00 UTC.", 48)

	-- Season pass
	header(body, 30, "🎟️ SEASON PASS", C.purple)
	ui.passLocked = small(body, 31, "🔒 Opens after your first REBIRTH", 30)
	ui.passBar = Theme.bar({ LayoutOrder = 32, Size = UDim2.new(1, -6, 0, 40), FillColor = C.purple, Parent = body })
	ui.passEnds = small(body, 33, "", 26)
	ui.tierList = Theme.make("Frame", { LayoutOrder = 34, Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = body })
	Theme.list(ui.tierList, 4)
	ui.tiers = {}
	for t = 1, Return.Pass.tiers do
		local card = Theme.card({ LayoutOrder = t, Size = UDim2.new(1, 0, 0, 48), BackgroundColor3 = Theme.shade(C.purple, -0.55), Parent = ui.tierList })
		Theme.text({ Text = tostring(t), Size = UDim2.new(0, 40, 1, 0), TextSize = 22, Parent = card })
		local free = Theme.button({ Text = Return.freeReward(t).text, Color = C.green, Position = UDim2.new(0, 44, 0, 5), Size = UDim2.new(0.5, -50, 1, -10), TextSize = 16, OnClick = function()
			local ok, res = Kit.call("ClaimPass", t, false)
			if ok and res then
				Toast.show("🎟️ " .. res.reward.text .. "  " .. gotText(res.got), "good")
			end
		end, Parent = card })
		local prem = Theme.button({ Text = "⭐ " .. Return.premiumReward(t).text, Color = C.yellow, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 5), Size = UDim2.new(0.5, -10, 1, -10), TextSize = 16, OnClick = function()
			local ok, res = Kit.call("ClaimPass", t, true)
			if ok and res then
				Toast.show("⭐ " .. res.reward.text .. "  " .. gotText(res.got), "good")
			end
		end, Parent = card })
		ui.tiers[t] = { card = card, free = free, prem = prem }
	end
	ui.premNote = small(body, 35, "⭐ Premium track: needs the Season Pass (not on sale yet).", 30)

	-- League
	header(body, 40, "🏆 FORGE LEAGUE", C.yellow)
	ui.leagueLocked = small(body, 41, "🔒 Opens after your first REBIRTH", 30)
	ui.leagueMe = small(body, 42, "", 30)
	ui.leagueRows = Theme.text({ LayoutOrder = 43, Text = "", Size = UDim2.new(1, -10, 0, 260), TextSize = 20, TextYAlignment = Enum.TextYAlignment.Top, Parent = body })
end

--------------------------------------------------------------------------------
function M.claimable(d: any, rank: number): boolean
	if not d or not d.open then
		return false
	end
	if d.canStreak then
		return true
	end
	for _, q in d.quests or {} do
		if not q.claimed and q.n >= q.goal then
			return true
		end
	end
	if rank >= 1 and d.pass then
		for t = 1, d.pass.tier or 0 do
			if bit32.band(d.pass.free or 0, bit32.lshift(1, t - 1)) == 0 then
				return true
			end
		end
	end
	return false
end

function M.refresh()
	local p = State.profile
	local d = p and p.daily
	if not d or not ui.body then
		return
	end
	local rank = p.evolutionRank or 0
	local now = Workspace:GetServerTimeNow()
	ui.weekend.Visible = d.weekend == true

	-- Streak
	for day, cell in ui.days do
		local got = day <= d.streakDay and not d.canStreak or (d.canStreak and day < d.nextDay)
		local today = d.canStreak and day == d.nextDay
		cell.cell.BackgroundColor3 = if today then C.green elseif got then Theme.shade(C.yellow, -0.1) else Theme.shade(C.yellow, -0.55)
		cell.label.Text = (if got and not today then "✅" else "") .. (if day == 7 then "👑" else tostring(day))
	end
	local nextReward = Return.Streak[d.nextDay]
	ui.streakText.Text = if d.canStreak then "Today: " .. (nextReward and nextReward.text or "") else "Come back tomorrow for day " .. tostring((d.streakDay % 7) + 1) .. "!"
	ui.streakButton.Visible = d.canStreak

	-- Quests
	for i, q in ui.quests do
		local data = d.quests and d.quests[i]
		q.card.Visible = data ~= nil
		if data then
			local shown = if data.id == "play" then string.format("%d/%d min", data.n // 60, data.goal // 60)
				elseif data.goal <= 4 and (data.id == "blazing" or data.id == "whitehot") then (if data.n >= data.goal then "done" else "not yet")
				else string.format("%d/%d", data.n, data.goal)
			local heatQuest = data.id == "blazing" or data.id == "whitehot"
			-- Heat steps start at 1 (cold), so a cold forge shows an empty bar.
			local fill = if heatQuest then math.max(0, data.n - 1) / math.max(1, data.goal - 1) else data.n / data.goal
			Theme.setBar(q.bar, fill, data.text .. "  " .. shown)
			q.button.Visible = not data.claimed
			Theme.setEnabled(q.button, data.n >= data.goal)
			Theme.setText(q.button, if data.n >= data.goal then "CLAIM" else "...")
		end
	end

	-- Pass
	local passOpen = rank >= 1
	ui.passLocked.Visible = not passOpen
	ui.passBar.Visible = passOpen
	ui.passEnds.Visible = passOpen
	ui.tierList.Visible = passOpen
	ui.premNote.Visible = passOpen
	local pass = d.pass or {}
	local tier = pass.tier or 0
	local xpIn = (pass.xp or 0) - tier * Return.Pass.xpPerTier
	Theme.setBar(ui.passBar, if tier >= Return.Pass.tiers then 1 else xpIn / Return.Pass.xpPerTier, string.format("Tier %d · %d/%d XP", tier, if tier >= Return.Pass.tiers then Return.Pass.xpPerTier else xpIn, Return.Pass.xpPerTier))
	ui.passEnds.Text = "Season ends in " .. clock((pass.endsAt or now) - now)
	for t, row in ui.tiers do
		local bit = bit32.lshift(1, t - 1)
		local freeDone = bit32.band(pass.free or 0, bit) ~= 0
		local premDone = bit32.band(pass.prem or 0, bit) ~= 0
		local reached = t <= tier
		Theme.setEnabled(row.free, reached and not freeDone)
		Theme.setText(row.free, (if freeDone then "✅ " else "") .. Return.freeReward(t).text)
		Theme.setEnabled(row.prem, reached and pass.premium == true and not premDone)
		Theme.setText(row.prem, (if premDone then "✅ " elseif pass.premium then "⭐ " else "🔒 ") .. Return.premiumReward(t).text)
	end

	-- League
	ui.leagueLocked.Visible = not passOpen
	ui.leagueMe.Visible = passOpen
	ui.leagueRows.Visible = passOpen
	local league = d.league or {}
	ui.leagueMe.Text = string.format("You this week: %s · resets in %s", Theme.money(league.earned or 0), clock((league.endsAt or now) - now))
	local board = ReplicatedStorage:FindFirstChild("LeagueBoard")
	local ok, data = pcall(function()
		return HttpService:JSONDecode(board and board.Value or "{}")
	end)
	local lines = {}
	if ok and type(data) == "table" and type(data.rows) == "table" then
		for i, r in data.rows do
			local medal = ({ "🥇", "🥈", "🥉" })[i] or (tostring(i) .. ".")
			local me = r.id == Players.LocalPlayer.UserId
			table.insert(lines, string.format("%s %s  %s%s", medal, r.name, Theme.money(r.earned), if me then "  ← you" else ""))
		end
		if not data.global then
			table.insert(lines, "(this server)")
		end
	end
	ui.leagueRows.Text = if #lines > 0 then table.concat(lines, "\n") else "Earn cash to get on the board!"
end

--------------------------------------------------------------------------------
function M.init()
	build()
	Net.on("Welcome", function(payload)
		if type(payload) ~= "table" or not payload.coins then
			return
		end
		local mins = math.floor((payload.secs or 0) / 60)
		Reveal.message("WELCOME BACK!", "Your Apprentice kept forging", C.green, "🧑‍🏭", string.format("+%s  (%d min away%s)", Theme.money(payload.coins), mins, if payload.capped then ", max 2 h" else ""))
	end)
end

function M.start()
	local wasOpen = nil
	State.observe(function(p)
		local d = p and p.daily
		if d then
			if wasOpen == false and d.open then
				Toast.show("📅 Daily rewards unlocked! Tap DAILY", "good")
			end
			wasOpen = d.open
		end
		if Panels.isOpen("Daily") then
			M.refresh()
		end
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			if Panels.isOpen("Daily") then
				M.refresh()
			end
		end
	end)
end

return M
