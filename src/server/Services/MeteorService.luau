--!strict
--[[
	MeteorService (fun pass, stage 2): the server event every ~10 minutes.

	* METEOR SHOWER: a glowing meteor crashes into the town plaza. Hold E on it to break off a
	  chunk (one each while chunks last), then RUN it home: within range of one of your own forges
	  it becomes a Meteor charge, and your next hand forge is a Meteor Forge (at least Rare, 60%
	  mutation, big Heat). While you carry a chunk others can grab it from you with a short hold,
	  except that nobody can rob a player who has not rebirthed yet, and a player who has not
	  rebirthed cannot rob anyone (the same protection as weapon stealing).
	* GOLD RUSH: everyone's cash x2 for 90 seconds.

	The carried chunk is a glowing ball over the carrier's head that everyone sees. Dying, leaving
	or the chunk timing out drops it. All checks are on the server.
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Fun = require(Shared:WaitForChild("Config"):WaitForChild("Fun")) :: any
local DataService = require(script.Parent.DataService) :: any
local FunService = require(script.Parent.FunService) :: any

local MeteorService = {}

local E = Fun.Events
local M = E.meteor

MeteorService.clock = os.clock
MeteorService.carrying = {} :: { [Player]: { ball: BasePart, prompt: ProximityPrompt, since: number } }
MeteorService.goldRushUntil = 0
local meteorModel: Model? = nil
local chunksLeft = 0
local takenBy: { [Player]: boolean } = {}

local function remotes(): any?
	local net = script.Parent.Parent:FindFirstChild("Net")
	local module = net and net:FindFirstChild("Remotes")
	if not module then
		return nil
	end
	local ok, R = pcall(require, module)
	return if ok then R else nil
end

local function announce(payload: any)
	local R = remotes()
	if R and R.pushAll then
		R.pushAll("Event", payload)
	end
end

local function toast(player: Player, text: string, kind: string?)
	local R = remotes()
	if R and R.toast then
		R.toast(player, text, kind)
	end
end

local function rankOf(player: Player): number
	local data = DataService.get(player)
	return if data then tonumber(data.evolutionRank) or 0 else 0
end

local function root(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- The world position of each of the player's own forges.
local function forgePositions(player: Player): { Vector3 }
	local out = {}
	local index = player:GetAttribute("PlotIndex")
	local world = Workspace:FindFirstChild("World")
	local plots = world and world:FindFirstChild("Plots")
	local plot = plots and plots:FindFirstChild("Plot" .. tostring(index))
	local machines = plot and plot:FindFirstChild("Machines")
	if machines then
		for _, m in machines:GetChildren() do
			if m:GetAttribute("ForgeIndex") and m:IsA("Model") then
				table.insert(out, m:GetPivot().Position)
			end
		end
	end
	return out
end

local function glowBall(color: Color3, size: number): Part
	local ball = Instance.new("Part")
	ball.Name = "MeteorChunk"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.new(size, size, size)
	ball.Material = Enum.Material.Neon
	ball.Color = color
	ball.CanCollide = false
	ball.CanQuery = false
	ball.CanTouch = false
	ball.Massless = true
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 14
	light.Brightness = 3
	light.Parent = ball
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(color)
	sparks.LightEmission = 1
	sparks.Rate = 25
	sparks.Lifetime = NumberRange.new(0.6, 1)
	sparks.Speed = NumberRange.new(2, 5)
	sparks.Parent = ball
	return ball
end

local METEOR_COLOR = Color3.fromRGB(140, 90, 255)

local function dropCarry(player: Player, reason: string?)
	local c = MeteorService.carrying[player]
	if not c then
		return
	end
	MeteorService.carrying[player] = nil
	player:SetAttribute("CarryingMeteor", nil)
	c.prompt:Destroy()
	c.ball:Destroy()
	if reason and player.Parent then
		toast(player, reason, "bad")
	end
end

local function giveCarry(player: Player)
	local hrp = root(player)
	if not hrp then
		return false
	end
	local ball = glowBall(METEOR_COLOR, 2.4)
	ball.CFrame = hrp.CFrame * CFrame.new(0, 4.5, 0)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = ball
	weld.Part1 = hrp
	weld.Parent = ball
	ball.Parent = player.Character
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "GrabMeteor"
	prompt.ActionText = "Grab Meteor!"
	prompt.ObjectText = player.DisplayName
	prompt.HoldDuration = M.grabHold
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = hrp
	prompt.Triggered:Connect(function(thief: Player)
		MeteorService.tryGrab(thief, player)
	end)
	MeteorService.carrying[player] = { ball = ball, prompt = prompt, since = MeteorService.clock() }
	player:SetAttribute("CarryingMeteor", true)
	return true
end

-- Thief takes the carried chunk from victim, if both are past their first rebirth.
function MeteorService.tryGrab(thief: Player, victim: Player): (boolean, string?)
	if thief == victim or not MeteorService.carrying[victim] or MeteorService.carrying[thief] then
		return false, "Nope"
	end
	if rankOf(victim) < 1 then
		toast(thief, "New smiths are protected until their first Rebirth!", "info")
		return false, "Protected"
	end
	if rankOf(thief) < 1 then
		toast(thief, "Rebirth once to grab meteors from others!", "info")
		return false, "Protected"
	end
	local a, b = root(thief), root(victim)
	if not a or not b or (a.Position - b.Position).Magnitude > 12 then
		return false, "TooFar"
	end
	dropCarry(victim, thief.DisplayName .. " grabbed your meteor!")
	giveCarry(thief)
	toast(thief, "GOT IT! Run it to your forge!", "good")
	return true
end

-- Is a meteor on the ground right now? (Meteor Weekend only drops a new one when not.)
function MeteorService.active(): boolean
	return meteorModel ~= nil
end

function MeteorService.deliver(player: Player): boolean
	local data = DataService.get(player)
	if not data or not MeteorService.carrying[player] then
		return false
	end
	dropCarry(player)
	data.meteorCharges = math.min(5, (tonumber(data.meteorCharges) or 0) + 1)
	data.meteorsDelivered = (tonumber(data.meteorsDelivered) or 0) + 1
	DataService.markDirty(player)
	toast(player, "☄️ METEOR FORGE READY! Hammer it at your forge", "good")
	player:SetAttribute("MeteorCharges", data.meteorCharges)
	return true
end

local function clearMeteor()
	if meteorModel then
		meteorModel:Destroy()
		meteorModel = nil
	end
	chunksLeft = 0
	table.clear(takenBy)
end

local function landingSpot(): Vector3
	local world = Workspace:FindFirstChild("World")
	local hub = world and world:FindFirstChild("Hub")
	local center = if hub and hub:IsA("Model") then hub:GetPivot().Position else Vector3.zero
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	if meteorModel then
		table.insert(exclude, meteorModel)
	end
	-- The invisible play-area ceiling and walls are not ground.
	local boundary = world and world:FindFirstChild("Boundary")
	if boundary then
		table.insert(exclude, boundary)
	end
	params.FilterDescendantsInstances = exclude
	-- Several tries; keep the lowest flat hit so it lands on the plaza, not on a sign or a tree.
	local best: Vector3? = nil
	for _ = 1, 12 do
		local a = math.random() * math.pi * 2
		local r = 18 + math.random() * 14
		local from = center + Vector3.new(math.cos(a) * r, 120, math.sin(a) * r)
		local hit = Workspace:Raycast(from, Vector3.new(0, -240, 0), params)
		if hit and hit.Normal.Y > 0.9 and (not best or hit.Position.Y < best.Y - 0.5) then
			best = hit.Position
		end
	end
	return best or center + Vector3.new(20, 2, 0)
end

function MeteorService.startMeteor(): Vector3
	clearMeteor()
	local pos = landingSpot()
	local model = Instance.new("Model")
	model.Name = "Meteor"
	local rock = Instance.new("Part")
	rock.Name = "Rock"
	rock.Shape = Enum.PartType.Ball
	rock.Size = Vector3.new(7, 7, 7)
	rock.Material = Enum.Material.CrackedLava
	rock.Color = Color3.fromRGB(70, 40, 110)
	rock.Anchored = true
	rock.CanCollide = true
	rock.CFrame = CFrame.new(pos + Vector3.new(0, 2.5, 0))
	rock.Parent = model
	local glow = glowBall(METEOR_COLOR, 8)
	glow.Transparency = 0.6
	glow.Anchored = true
	glow.CFrame = rock.CFrame
	glow.Parent = model
	local att = Instance.new("Attachment")
	att.Name = "PromptPoint"
	att.Position = Vector3.new(0, 3, 0)
	att.Parent = rock
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Break off a chunk"
	prompt.ObjectText = "Meteor"
	prompt.HoldDuration = M.pickupHold
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = att
	prompt.Triggered:Connect(function(player: Player)
		MeteorService.pickup(player)
	end)
	model.PrimaryPart = rock
	local world = Workspace:FindFirstChild("World")
	model.Parent = world or Workspace
	meteorModel = model
	chunksLeft = M.chunksBase + M.chunksPerPlayer * #Players:GetPlayers()
	model:SetAttribute("Chunks", chunksLeft)
	return pos
end

function MeteorService.pickup(player: Player): (boolean, string?)
	if not meteorModel or chunksLeft <= 0 then
		return false, "Gone"
	end
	if MeteorService.carrying[player] then
		return false, "Carrying"
	end
	if takenBy[player] then
		toast(player, "One chunk each! Grab one from someone else", "info")
		return false, "Taken"
	end
	local hrp = root(player)
	local rock = meteorModel.PrimaryPart
	if not hrp or not rock or (hrp.Position - rock.Position).Magnitude > 16 then
		return false, "TooFar"
	end
	if not giveCarry(player) then
		return false, "NoCharacter"
	end
	takenBy[player] = true
	chunksLeft -= 1
	meteorModel:SetAttribute("Chunks", chunksLeft)
	toast(player, "☄️ RUN it home to your forge!", "good")
	if chunksLeft <= 0 then
		clearMeteor()
	end
	return true
end

function MeteorService.startGoldRush()
	MeteorService.goldRushUntil = MeteorService.clock() + E.goldRush.durationSec
	announce({ kind = "goldRush", text = "💰 GOLD RUSH! All cash x2!", endsAt = workspace:GetServerTimeNow() + E.goldRush.durationSec })
end

function MeteorService.runEvent(kind: string)
	if kind == "meteor" then
		local pos = MeteorService.startMeteor()
		announce({ kind = "meteor", text = "☄️ METEOR in town! Grab a chunk!", position = pos, endsAt = workspace:GetServerTimeNow() + M.lifeSec })
		task.delay(M.lifeSec, function()
			if meteorModel then
				clearMeteor()
			end
		end)
	elseif kind == "goldRush" then
		MeteorService.startGoldRush()
	end
end

function MeteorService.init()
	FunService.registerMultiplier("goldRush", function()
		return if MeteorService.clock() < MeteorService.goldRushUntil then E.goldRush.mult else 1
	end)
end

function MeteorService.start()
	Players.PlayerRemoving:Connect(function(player)
		dropCarry(player)
		takenBy[player] = nil
	end)
	Players.PlayerAdded:Connect(function(player)
		player.CharacterRemoving:Connect(function()
			dropCarry(player, "You dropped the meteor!")
		end)
	end)
	for _, player in Players:GetPlayers() do
		player.CharacterRemoving:Connect(function()
			dropCarry(player, "You dropped the meteor!")
		end)
	end
	-- Delivery and timeout checks.
	task.spawn(function()
		while true do
			task.wait(0.25)
			for player, c in MeteorService.carrying do
				local hrp = root(player)
				if not hrp then
					dropCarry(player)
				elseif MeteorService.clock() - c.since > M.lifeSec then
					dropCarry(player, "The meteor chunk burned out!")
				else
					for _, at in forgePositions(player) do
						if (at - hrp.Position).Magnitude <= M.deliverRange then
							MeteorService.deliver(player)
							break
						end
					end
				end
			end
		end
	end)
	-- Studio-only test hook: ServerStorage.FFDebugEvent:Fire("meteor" | "goldRush").
	if game:GetService("RunService"):IsStudio() then
		local hook = Instance.new("BindableEvent")
		hook.Name = "FFDebugEvent"
		hook.Event:Connect(function(kind)
			MeteorService.runEvent(kind)
		end)
		hook.Parent = game:GetService("ServerStorage")
	end
	-- Meteor Weekend (Saturday and Sunday, UTC): a meteor every 45 seconds.
	task.spawn(function()
		local okR, Return = pcall(require, Shared.Config:WaitForChild("Return"))
		local okL, ReturnLogic = pcall(require, Shared:WaitForChild("ReturnLogic"))
		if not (okR and okL) then
			return
		end
		task.wait(E.firstAfterSec / 4)
		while true do
			if ReturnLogic.isWeekend(os.time()) and not meteorModel and #Players:GetPlayers() > 0 then
				local pos = MeteorService.startMeteor()
				announce({ kind = "meteor", text = "☄️ METEOR WEEKEND! Grab a chunk!", position = pos, endsAt = workspace:GetServerTimeNow() + Return.Weekend.meteorEverySec })
				task.delay(Return.Weekend.meteorEverySec, function()
					if meteorModel then
						clearMeteor()
					end
				end)
			end
			task.wait(Return.Weekend.meteorEverySec)
		end
	end)
	-- Event schedule.
	local i = 0
	task.wait(E.firstAfterSec)
	while true do
		i += 1
		MeteorService.runEvent(E.order[((i - 1) % #E.order) + 1])
		task.wait(E.everySec)
	end
end

return MeteorService
