--!nonstrict
--[[
	Server events on the client (fun pass, stage 2).

	* A big banner with a countdown when a METEOR lands or a GOLD RUSH starts.
	* A bouncing arrow over the meteor, and a glowing beam from you to it.
	* While you carry a chunk: "RUN HOME!" and the beam points at your own forge.
	* Your own "Grab Meteor" prompt is hidden (only others can grab it from you).
	* A purple flame on your forge while a Meteor Forge charge is waiting.
]]
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Common = require(script.Parent.WorldUtil.Common)
local Sfx = require(script.Parent.WorldUtil.Sfx)
local UI = Common.Client.UI
local Theme = require(UI.Theme)
local Panels = require(UI.Panels)
local Net = require(Common.Client.Net)

local M = { Priority = 30 }
local C = Theme.Colors
local player = Players.LocalPlayer

local ui: any = {}
local current: any = nil -- last event payload
local beam: Beam? = nil
local a0: Attachment? = nil
local a1: Attachment? = nil
local arrow: BillboardGui? = nil

local function build()
	local layer = Panels.layer("Hud")
	local banner = Theme.make("Frame", {
		Name = "EventBanner",
		-- Bottom centre: clear of the cash pill, tutorial and toasts, between the thumbstick and jump.
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(520, 64),
		BackgroundColor3 = Color3.fromRGB(120, 70, 230),
		Corner = 18,
		Stroke = { Color = C.ink, Thickness = 4 },
		Visible = false,
		Parent = layer,
	})
	Theme.autoScale(banner)
	ui.banner = banner
	ui.text = Theme.text({ Text = "", Size = UDim2.new(1, -110, 1, 0), Position = UDim2.fromOffset(12, 0), TextScaled = true, TextXAlignment = Enum.TextXAlignment.Left, Parent = banner })
	ui.timer = Theme.chip("0:00", C.panelDark, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(86, 40), TextSize = 26, Parent = banner })
end

local function ensureGuide()
	if beam and beam.Parent then
		return
	end
	a0 = Instance.new("Attachment")
	a0.Name = "EventGuide0"
	a1 = Instance.new("Attachment")
	a1.Name = "EventGuide1"
	a1.Parent = Workspace.Terrain
	beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Width0, beam.Width1 = 1.2, 1.2
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	beam.TextureMode = Enum.TextureMode.Static
	beam.TextureSpeed = 2
	beam.Transparency = NumberSequence.new(0.2)
	beam.Parent = Workspace.Terrain
	arrow = Instance.new("BillboardGui")
	arrow.Name = "EventArrow"
	arrow.Size = UDim2.fromOffset(120, 120)
	arrow.AlwaysOnTop = true
	arrow.MaxDistance = 600
	local label = Theme.text({ Text = "⬇", Size = UDim2.new(1, 0, 1, 0), TextSize = 96, Parent = arrow })
	label.Name = "Arrow"
	arrow.Parent = player:WaitForChild("PlayerGui")
end

local function hideGuide()
	if beam then
		beam.Enabled = false
	end
	if arrow then
		arrow.Enabled = false
	end
end

local function myForge(): BasePart?
	local plot = Common.myPlot()
	local machines = plot and plot:FindFirstChild("Machines")
	local forge = machines and machines:FindFirstChild("Forge1")
	return forge and (forge.PrimaryPart or forge:FindFirstChildWhichIsA("BasePart", true))
end

local function meteorRock(): BasePart?
	local world = Workspace:FindFirstChild("World")
	local m = world and world:FindFirstChild("Meteor")
	return m and m:FindFirstChild("Rock") :: BasePart?
end

local function guideTo(target: BasePart?, color: Color3)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not target or not hrp then
		hideGuide()
		return
	end
	ensureGuide()
	if a0.Parent ~= hrp then
		a0.Parent = hrp
	end
	a1.WorldPosition = target.Position + Vector3.new(0, 2, 0)
	beam.Color = ColorSequence.new(color)
	beam.Enabled = true
	arrow.Adornee = target
	arrow.StudsOffset = Vector3.new(0, target.Size.Y / 2 + 5, 0)
	arrow.Enabled = true
	local label = arrow:FindFirstChild("Arrow")
	if label then
		label.TextColor3 = color
		label.Position = UDim2.fromOffset(0, math.sin(os.clock() * 6) * 10)
	end
end

local function fmt(sec: number): string
	sec = math.max(0, math.floor(sec))
	return string.format("%d:%02d", sec // 60, sec % 60)
end

local meteorFlame: ParticleEmitter? = nil
local function updateMeteorFlame()
	local p = Common.State.profile
	local ready = p and (p.meteorCharges or 0) > 0
	local forge = myForge()
	if ready and forge then
		if not meteorFlame or meteorFlame.Parent ~= forge then
			if meteorFlame then meteorFlame:Destroy() end
			local e = Instance.new("ParticleEmitter")
			e.Name = "MeteorReady"
			e.Texture = "rbxasset://textures/particles/fire_main.dds"
			e.Color = ColorSequence.new(Color3.fromRGB(170, 110, 255))
			e.LightEmission = 1
			e.Rate = 40
			e.Lifetime = NumberRange.new(0.6, 1)
			e.Speed = NumberRange.new(6, 10)
			e.Size = NumberSequence.new(2.5, 0.2)
			e.Parent = forge
			meteorFlame = e
		end
	elseif meteorFlame then
		meteorFlame:Destroy()
		meteorFlame = nil
	end
end

local function hideOwnGrabPrompt()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local prompt = hrp and hrp:FindFirstChild("GrabMeteor")
	if prompt and prompt:IsA("ProximityPrompt") then
		prompt.Enabled = false
	end
end

function M.init()
	build()
	Net.on("Event", function(payload)
		if type(payload) ~= "table" then return end
		current = payload
		Sfx.play("reveal_legendary")
		ui.banner.BackgroundColor3 = if payload.kind == "goldRush" then Color3.fromRGB(240, 170, 30) else Color3.fromRGB(120, 70, 230)
		Theme.pop(ui.banner, 0.7)
	end)
end

function M.start()
	RunService.Heartbeat:Connect(function()
		local now = Workspace:GetServerTimeNow()
		local carrying = player:GetAttribute("CarryingMeteor") == true
		local busy = Panels.isOpen()
		if carrying then
			hideOwnGrabPrompt()
			ui.banner.Visible = not busy
			ui.banner.BackgroundColor3 = C.red
			ui.text.Text = "☄️ RUN HOME to your forge!"
			ui.timer.Visible = false
			guideTo(myForge(), Color3.fromRGB(255, 220, 80))
		elseif current and current.endsAt and now < current.endsAt and (current.kind ~= "meteor" or meteorRock()) then
			ui.banner.Visible = not busy
			ui.banner.BackgroundColor3 = if current.kind == "goldRush" then Color3.fromRGB(240, 170, 30) else Color3.fromRGB(120, 70, 230)
			ui.text.Text = current.text or ""
			ui.timer.Visible = true
			ui.timer.Text = fmt(current.endsAt - now)
			if current.kind == "meteor" then
				guideTo(meteorRock(), Color3.fromRGB(190, 140, 255))
			else
				hideGuide()
			end
		else
			ui.banner.Visible = false
			hideGuide()
		end
	end)
	task.spawn(function()
		while true do
			updateMeteorFlame()
			task.wait(1)
		end
	end)
end

return M
