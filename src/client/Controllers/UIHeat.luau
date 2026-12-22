--!nonstrict
--[[
	Forge Heat meter (fun pass): a big thermometer on the left edge that fills as you hammer,
	shows the cash multiplier (x2 HOT, x3 BLAZING, x5 WHITE-HOT) and cools down when you stop.
	The forges on your own plot flame up with the heat, and the Apprentice swings his hammer
	while Auto Forge runs. Everything reads the server attributes Heat / HeatStep / EarnMult.
]]
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Common = require(script.Parent.WorldUtil.Common)
local Sfx = require(script.Parent.WorldUtil.Sfx)
local UI = Common.Client.UI
local Theme = require(UI.Theme)
local Panels = require(UI.Panels)

local M = { Priority = 40 }
local C = Theme.Colors
local player = Players.LocalPlayer

local ui: any = {}
local shown = 0

local function rgb(t)
	return Color3.fromRGB(t[1], t[2], t[3])
end

local function fun()
	return Common.config("Fun")
end

local function build()
	local layer = Panels.layer("Hud")
	local root = Theme.make("Frame", {
		Name = "Heat",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.42, 0),
		Size = UDim2.fromOffset(84, 300),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = layer,
	})
	Theme.autoScale(root, 0.9)
	local tube = Theme.make("Frame", {
		Name = "Tube",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 36),
		Size = UDim2.fromOffset(44, 210),
		BackgroundColor3 = C.panelDark,
		Corner = 22,
		Stroke = { Color = C.ink, Thickness = 4 },
		ClipsDescendants = true,
		Parent = root,
	})
	local fill = Theme.make("Frame", {
		Name = "Fill",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 0),
		BackgroundColor3 = Color3.fromRGB(255, 140, 40),
		Corner = 22,
		Parent = tube,
	})
	-- Notches at each step.
	local F = fun()
	if F then
		for i = 2, #F.Heat.steps do
			local at = F.Heat.steps[i].at / F.Heat.max
			Theme.make("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 0, 1 - at, 0),
				Size = UDim2.new(1, 0, 0, 3),
				BackgroundColor3 = C.ink,
				ZIndex = fill.ZIndex + 1,
				Parent = tube,
			})
		end
	end
	ui.icon = Theme.text({ Text = "🔥", Size = UDim2.new(1, 0, 0, 40), TextSize = 36, TextStroke = false, Parent = root })
	ui.mult = Theme.chip("x1", C.orange, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 250), Size = UDim2.fromOffset(84, 40), TextSize = 28, Parent = root })
	ui.root, ui.fill, ui.scale = root, fill, Instance.new("UIScale")
	ui.scale.Parent = root
	-- Big centre callout when a new step is reached.
	ui.callout = Theme.text({
		Name = "HeatCallout",
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.32, 0),
		Size = UDim2.fromOffset(520, 90),
		TextSize = 72,
		Visible = false,
		Parent = layer,
	})
end

-- Flames over the forges of my own plot, sized by heat.
local flames: { ParticleEmitter } = {}
local flamesPlot: Instance? = nil
local function ensureFlames()
	local plot = Common.myPlot()
	if plot == flamesPlot then
		return
	end
	for _, f in flames do
		f:Destroy()
	end
	table.clear(flames)
	flamesPlot = plot
	local machines = plot and plot:FindFirstChild("Machines")
	if not machines then
		return
	end
	for _, model in machines:GetChildren() do
		if model:GetAttribute("ForgeIndex") then
			local anchor = model:FindFirstChild("PromptPoint", true)
			local host = if anchor and anchor:IsA("Attachment") then anchor.Parent else model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
			if host and host:IsA("BasePart") then
				local att = Instance.new("Attachment")
				att.Name = "HeatFlames"
				att.Position = Vector3.new(0, host.Size.Y / 2 + 1, 0)
				att.Parent = host
				local e = Instance.new("ParticleEmitter")
				e.Texture = "rbxasset://textures/particles/fire_main.dds"
				e.LightEmission = 1
				e.Lifetime = NumberRange.new(0.5, 0.9)
				e.Speed = NumberRange.new(6, 10)
				e.SpreadAngle = Vector2.new(18, 18)
				e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.2), NumberSequenceKeypoint.new(1, 0.2) })
				e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
				e.Rate = 0
				e.Parent = att
				table.insert(flames, e)
				att.AncestryChanged:Connect(function()
					if not att.Parent then
						flamesPlot = nil
					end
				end)
			end
		end
	end
end

local function stepInfo(step: number)
	local F = fun()
	return F and F.Heat.steps[step] or { mult = 1, name = "", color = { 255, 140, 40 } }
end

local lastStep = 1
local function onStep()
	local step = player:GetAttribute("HeatStep") or 1
	local info = stepInfo(step)
	ui.mult.Text = "x" .. tostring(info.mult)
	ui.fill.BackgroundColor3 = rgb(info.color)
	ui.mult.BackgroundColor3 = rgb(info.color)
	if step > lastStep and step > 1 then
		ui.callout.Text = string.format("%s  x%d CASH!", info.name, info.mult)
		ui.callout.TextColor3 = rgb(info.color)
		ui.callout.Visible = true
		ui.callout.TextTransparency = 0
		Theme.pop(ui.callout, 0.6)
		Sfx.play("upgrade")
		task.delay(1.4, function()
			if ui.callout.Text:find(info.name, 1, true) then
				ui.callout.Visible = false
			end
		end)
	end
	lastStep = step
	for _, f in flames do
		local color = rgb(info.color)
		f.Color = ColorSequence.new(color, Color3.new(1, 1, 0.6))
		f.Rate = ({ 0, 12, 30, 60 })[step] or 0
	end
end

-- Apprentice hammer swing while any forge auto-runs.
local ARM_PARTS = { "HammerArm", "HammerHandle", "HammerHead" }
local function apprenticeModel(): Model?
	local plot = Common.myPlot()
	local decor = plot and plot:FindFirstChild("Decor")
	return decor and decor:FindFirstChild("Decor_apprentice") :: Model?
end
local armBase: { [BasePart]: CFrame } = {}

local function autoRunning(): boolean
	local p = Common.State.profile
	for _, st in (p and p.forgeStatus) or {} do
		if st.auto then
			return true
		end
	end
	return false
end

function M.init()
	build()
	player:GetAttributeChangedSignal("HeatStep"):Connect(onStep)
end

function M.start()
	onStep()
	local t = 0
	RunService.RenderStepped:Connect(function(dt)
		t += dt
		local F = fun()
		local heat = player:GetAttribute("Heat") or 0
		shown += (heat - shown) * math.min(1, dt * 6)
		local max = F and F.Heat.max or 100
		ui.fill.Size = UDim2.new(1, 0, math.clamp(shown / max, 0, 1), 0)
		ui.root.Visible = shown > 0.5 and not Panels.isOpen()
		-- Shake a little when white-hot.
		local step = player:GetAttribute("HeatStep") or 1
		ui.scale.Scale = if step >= 4 then 1 + math.sin(t * 30) * 0.03 else 1
		local m = apprenticeModel()
		local arm = m and m:FindFirstChild("HammerArm") :: BasePart?
		if m and arm then
			armBase[arm] = armBase[arm] or arm.CFrame
			local pivot = armBase[arm] * CFrame.new(0, 0.8, 0)
			local swing = if autoRunning() then math.max(0, math.sin(t * 6)) * 1.2 else 0
			local move = pivot * CFrame.Angles(swing, 0, 0) * pivot:Inverse()
			for _, name in ARM_PARTS do
				local part = m:FindFirstChild(name) :: BasePart?
				if part then
					armBase[part] = armBase[part] or part.CFrame
					part.CFrame = move * armBase[part]
				end
			end
		end
	end)
	task.spawn(function()
		while true do
			ensureFlames()
			task.wait(2)
		end
	end)
end

return M
