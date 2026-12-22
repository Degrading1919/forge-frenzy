--!strict
--[[
	CollectionService (fun pass, stage 3): rebirth looks and unlocks, relic crates, the Lucky
	Anvil, the Collection Book, toys and the Starforged Blade, on the server.

	World pieces it builds at start (so the live hand-placed world needs no edits):
	  * Hub.StarforgedPedestal: the dream blade spinning on a locked pedestal (300 degrees).
	  * Hub.LuckyAnvil: the spin wheel anvil (0 degrees, inside the leaderboards).
	Per player, every 2 seconds:
	  * the owner's yard takes the theme of their rebirth (floor and walls);
	  * an earned aura and title over the head (never sold); "Starforged" once the blade is made;
	  * the Toy attribute follows the equipped relic (powers are applied by the client).
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Collection = require(Shared:WaitForChild("Config"):WaitForChild("Collection")) :: any
local Materials = require(Shared.Config:WaitForChild("Materials")) :: any
local CollectionLogic = require(Shared:WaitForChild("CollectionLogic")) :: any
local Economy = require(Shared:WaitForChild("Economy")) :: any
local ForgeMath = require(Shared:WaitForChild("ForgeMath")) :: any
local DataService = require(script.Parent.DataService) :: any
local FunService = require(script.Parent.FunService) :: any

local CollectionService = {}
CollectionService.now = os.time
CollectionService.rng = Random.new()

local function rgb(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

local function cashMult(player: Player): number
	local ok, Forge = pcall(require, script.Parent.ForgeService)
	if ok and Forge.cashMultiplier then
		local okM, m = pcall(Forge.cashMultiplier, player)
		if okM and type(m) == "number" then
			return m
		end
	end
	return 1
end

local function nextIdFor(p: any): () -> string
	return function()
		local serial = math.max(1, math.floor(tonumber(p.nextWeaponId) or 1))
		p.nextWeaponId = serial + 1
		return "w" .. serial
	end
end

--------------------------------------------------------------------------------
-- Actions (called from Net/Remotes)
--------------------------------------------------------------------------------
function CollectionService.openCrate(player: Player, slot: any): (boolean, any)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	local ok, res = CollectionLogic.openCrate(p, slot, CollectionService.now(), CollectionService.rng, cashMult(player), nextIdFor(p))
	if ok then
		DataService.markDirty(player)
	end
	return ok, res
end

-- Minutes of cash for a spin prize: real $/s, with a floor so new rebirths still get a treat.
function CollectionService.cashFor(player: Player, minutes: number): number
	local p = DataService.get(player)
	local perSec = FunService.incomePerSec(player)
	local tier = math.clamp(p and p.unlockedTier or 1, 1, #Materials)
	local floor = ForgeMath.valueFor(tier, 3, 2, false, 0, 1, cashMult(player)) / 60
	return math.floor(math.max(perSec, floor) * 60 * minutes)
end

function CollectionService.spin(player: Player): (boolean, any)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	if not Collection.unlocked("spin", p.evolutionRank) then
		return false, "SpinLocked"
	end
	local every = Collection.SpinEverySec
	local okOwn, Mon = pcall(require, script.Parent:FindFirstChild("MonetizationService") :: any)
	if okOwn and Mon and Mon.owns and Mon.owns(player, "FasterTimers") then
		every = every / 2
	end
	local ok, res = CollectionLogic.spin(p, CollectionService.now(), CollectionService.rng, every)
	if not ok then
		return false, res
	end
	local prize = res.prize
	if prize.cashMin then
		res.coins = Economy.addEarnings(p, CollectionService.cashFor(player, prize.cashMin), "bank")
	end
	if prize.heat then
		FunService.addHeat(player, math.max(0, prize.heat - FunService.heat(player)) + 1)
	end
	DataService.markDirty(player)
	return true, res
end

function CollectionService.equipToy(player: Player, weaponId: any): (boolean, any)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	local ok, err = CollectionLogic.equipToy(p, weaponId)
	if ok then
		DataService.markDirty(player)
		player:SetAttribute("Toy", p.toy)
	end
	return ok, err
end

function CollectionService.claimBook(player: Player): (boolean, any)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	if not Collection.unlocked("book", p.evolutionRank) then
		return false, "BookLocked"
	end
	local granted = CollectionLogic.claimBook(p, CollectionService.now())
	if #granted > 0 then
		DataService.markDirty(player)
	end
	return true, { granted = granted }
end

function CollectionService.forgeDream(player: Player): (boolean, any)
	local p = DataService.get(player)
	if not p then
		return false, "NotLoaded"
	end
	local ok, err = CollectionLogic.forgeDream(p)
	if ok then
		DataService.markDirty(player)
	end
	return ok, err
end

-- Rebirth reward: an Iron crate from rebirth 2 on (crates unlock there).
function CollectionService.onRebirth(player: Player, rank: number)
	local p = DataService.get(player)
	if p and rank >= Collection.Unlocks.crates then
		CollectionLogic.addCrate(p, "iron", CollectionService.now())
		DataService.markDirty(player)
	end
end

--------------------------------------------------------------------------------
-- Looks: yard themes, auras, titles, toy attribute
--------------------------------------------------------------------------------
local appliedTheme: { [Instance]: string } = {}

local function themePlot(plot: Model, rank: number)
	local theme = Collection.themeFor(rank)
	if appliedTheme[plot] == theme.name then
		return
	end
	appliedTheme[plot] = theme.name
	for _, part in plot:GetChildren() do
		if part:IsA("BasePart") then
			if part.Name == "Floor" then
				part.Color = rgb(theme.floor)
				part.Material = (Enum.Material :: any)[theme.floorMat]
			elseif part.Name == "BackWall" or part.Name == "SideWall" or part.Name == "FrontWall" then
				part.Color = rgb(theme.wall)
				part.Material = (Enum.Material :: any)[theme.wallMat]
			end
		end
	end
	plot:SetAttribute("Theme", theme.name)
end

local CRATE_COLORS = {
	wooden = Color3.fromRGB(170, 110, 60),
	iron = Color3.fromRGB(150, 160, 175),
	royal = Color3.fromRGB(150, 80, 230),
}

-- Crates sit in the shelf cubbies: dull while unsealing, glowing when ready.
local function fillShelf(plot: Instance, p: any)
	local decor = plot:FindFirstChild("Decor")
	local shelf = decor and decor:FindFirstChild("CrateShelf")
	local back = shelf and shelf:FindFirstChild("Back") :: BasePart?
	if not back then
		return
	end
	local t = CollectionService.now()
	for i = 1, Collection.ShelfSlots do
		local slot = back:FindFirstChild("Slot" .. i) :: Attachment?
		local crate = p.crates and p.crates[i]
		local box = shelf:FindFirstChild("Crate" .. i) :: BasePart?
		if not crate or not slot then
			if box then
				box:Destroy()
			end
		else
			if not box then
				local b = Instance.new("Part")
				b.Name = "Crate" .. i
				b.Size = Vector3.new(2.2, 2.2, 2.2)
				b.Anchored = true
				b.CanCollide = false
				b.Parent = shelf
				box = b
			end
			local ready = t >= crate.at
			local b = box :: BasePart
			b.CFrame = slot.WorldCFrame * CFrame.new(0, 1.25, 0)
			b.Color = CRATE_COLORS[crate.k] or CRATE_COLORS.wooden
			b.Material = if ready then Enum.Material.Neon else Enum.Material.WoodPlanks
			b:SetAttribute("Kind", crate.k)
			b:SetAttribute("Ready", ready)
		end
	end
end

local function headTag(character: Model, title: string?, color: Color3?)
	local head = character:FindFirstChild("Head")
	if not head then
		return
	end
	local gui = head:FindFirstChild("FFTitle") :: BillboardGui?
	if not title then
		if gui then
			gui:Destroy()
		end
		return
	end
	if not gui then
		local g = Instance.new("BillboardGui")
		g.Name = "FFTitle"
		g.Size = UDim2.fromOffset(200, 34)
		g.StudsOffset = Vector3.new(0, 2.6, 0)
		g.MaxDistance = 80
		g.AlwaysOnTop = false
		local label = Instance.new("TextLabel")
		label.Name = "Label"
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextStrokeTransparency = 0
		label.Parent = g
		g.Parent = head
		gui = g
	end
	local label = (gui :: BillboardGui):FindFirstChild("Label") :: TextLabel
	label.Text = title
	label.TextColor3 = color or Color3.new(1, 1, 1)
end

local function aura(character: Model, row: any?)
	local hrp = character:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return
	end
	local e = hrp:FindFirstChild("FFAura") :: ParticleEmitter?
	if not row then
		if e then
			e:Destroy()
		end
		return
	end
	if not e then
		local em = Instance.new("ParticleEmitter")
		em.Name = "FFAura"
		em.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		em.LightEmission = 1
		em.Rate = 12
		em.Lifetime = NumberRange.new(0.8, 1.4)
		em.Speed = NumberRange.new(1, 2)
		em.SpreadAngle = Vector2.new(180, 180)
		em.Size = NumberSequence.new(0.5, 0)
		em.Parent = hrp
		e = em
	end
	if row.rainbow then
		(e :: ParticleEmitter).Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 60, 60)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(80, 255, 120)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 120, 255)),
		})
	else
		(e :: ParticleEmitter).Color = ColorSequence.new(rgb(row.color))
	end
	e:SetAttribute("Aura", row.name)
end

function CollectionService.applyLooks(player: Player)
	local p = DataService.get(player)
	if not p then
		return
	end
	local rank = tonumber(p.evolutionRank) or 0
	local index = player:GetAttribute("PlotIndex")
	local world = Workspace:FindFirstChild("World")
	local plots = world and world:FindFirstChild("Plots")
	local plot = plots and plots:FindFirstChild("Plot" .. tostring(index))
	if plot and plot:IsA("Model") then
		themePlot(plot, rank)
		fillShelf(plot, p)
	end
	local character = player.Character
	if character then
		local title = Collection.titleFor(rank)
		if p.starforged then
			headTag(character, "⭐ Starforged", Color3.fromRGB(255, 230, 120))
		else
			headTag(character, title and title.name, Color3.fromRGB(255, 255, 255))
		end
		aura(character, Collection.auraFor(rank))
	end
	player:SetAttribute("Toy", if CollectionLogic.ownsToy(p) then p.toy else nil)
	player:SetAttribute("Starforged", p.starforged == true)
	player:SetAttribute("Rank", rank)
end

--------------------------------------------------------------------------------
-- Hub pieces
--------------------------------------------------------------------------------
local function hubSpot(angleDeg: number, radius: number): CFrame?
	local world = Workspace:FindFirstChild("World")
	local hub = world and world:FindFirstChild("Hub")
	if not hub then
		return nil
	end
	local center = if hub:IsA("Model") then hub:GetPivot().Position else Vector3.zero
	local flat = CFrame.new(center.X, 0, center.Z) * CFrame.Angles(0, math.rad(angleDeg), 0) * CFrame.new(0, 0, -radius)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local boundary = world:FindFirstChild("Boundary")
	params.FilterDescendantsInstances = if boundary then { boundary } else {}
	local hit = Workspace:Raycast(flat.Position + Vector3.new(0, 60, 0), Vector3.new(0, -120, 0), params)
	local y = if hit then hit.Position.Y else 1
	return CFrame.lookAt(Vector3.new(flat.X, y, flat.Z), Vector3.new(center.X, y, center.Z))
end

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function sign(host: BasePart, text: string, offset: Vector3, size: Vector2)
	local g = Instance.new("BillboardGui")
	g.Name = "Sign"
	g.Size = UDim2.fromOffset(size.X, size.Y)
	g.StudsOffset = offset
	g.MaxDistance = 160
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0
	label.Text = text
	label.Parent = g
	g.Parent = host
end

-- Shared with StoreService (pass pads, purchases).
CollectionService.nextIdFor = nextIdFor
CollectionService.cashMult = cashMult
CollectionService.hubSpot = hubSpot
CollectionService.part = part
CollectionService.sign = sign

function CollectionService.buildHub()
	local world = Workspace:FindFirstChild("World")
	local hub = world and world:FindFirstChild("Hub")
	if not hub then
		return
	end
	if not hub:FindFirstChild("StarforgedPedestal") then
		local cf = hubSpot(300, 28)
		if cf then
			local m = Instance.new("Model")
			m.Name = "StarforgedPedestal"
			local base = part(m, "Base", Vector3.new(8, 3, 8), cf * CFrame.new(0, 1.5, 0), Color3.fromRGB(60, 50, 90), Enum.Material.Marble)
			part(m, "Top", Vector3.new(6, 0.6, 6), cf * CFrame.new(0, 3.3, 0), Color3.fromRGB(255, 215, 90), Enum.Material.Metal)
			local blade = part(m, "Blade", Vector3.new(0.5, 6, 1.2), cf * CFrame.new(0, 8, 0), Color3.fromRGB(180, 220, 255), Enum.Material.Neon)
			part(m, "Guard", Vector3.new(0.6, 0.5, 3), cf * CFrame.new(0, 4.8, 0), Color3.fromRGB(255, 215, 90), Enum.Material.Metal)
			local cage = part(m, "Cage", Vector3.new(5, 8, 5), cf * CFrame.new(0, 7.6, 0), Color3.fromRGB(150, 120, 255), Enum.Material.ForceField)
			cage.CanCollide = false
			blade.CanCollide = false
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(180, 200, 255)
			light.Range = 18
			light.Brightness = 3
			light.Parent = blade
			local att = Instance.new("Attachment")
			att.Name = "PromptPoint"
			att.Position = Vector3.new(0, 2, 0)
			att.Parent = base
			sign(blade, "⭐ STARFORGED BLADE ⭐", Vector3.new(0, 5.5, 0), Vector2.new(260, 50))
			m.PrimaryPart = base
			m.Parent = hub
		end
	end
	if not hub:FindFirstChild("LuckyAnvil") then
		local cf = hubSpot(0, 24)
		if cf then
			local m = Instance.new("Model")
			m.Name = "LuckyAnvil"
			local base = part(m, "Base", Vector3.new(5, 2, 3), cf * CFrame.new(0, 1, 0), Color3.fromRGB(70, 70, 80), Enum.Material.Metal)
			part(m, "Anvil", Vector3.new(6, 1.6, 3), cf * CFrame.new(0, 2.8, 0), Color3.fromRGB(110, 110, 125), Enum.Material.Metal)
			local wheel = part(m, "Wheel", Vector3.new(0.6, 8, 8), cf * CFrame.new(0, 8, 0) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(255, 200, 60), Enum.Material.Neon)
			wheel.Shape = Enum.PartType.Cylinder
			wheel.CanCollide = false
			local att = Instance.new("Attachment")
			att.Name = "PromptPoint"
			att.Position = Vector3.new(0, 2, 0)
			att.Parent = base
			sign(wheel, "🍀 LUCKY ANVIL", Vector3.new(0, 5.5, 0), Vector2.new(220, 46))
			m.PrimaryPart = base
			m.Parent = hub
		end
	end
end

function CollectionService.init()
	pcall(CollectionService.buildHub)
end

function CollectionService.start()
	-- Studio-only test hook (mock saves only): ServerStorage.FFDebugCollection:Fire(cmd, arg)
	--   "rank" n · "crate" kind (ready at once) · "spin" (free spin ready) · "dream" (all parts)
	--   "play" secs (play time) · "xp" n (season pass XP)
	if game:GetService("RunService"):IsStudio() then
		local hook = Instance.new("BindableEvent")
		hook.Name = "FFDebugCollection"
		hook.Event:Connect(function(cmd, arg)
			for _, player in Players:GetPlayers() do
				local p = DataService.get(player)
				if p then
					CollectionLogic.ensure(p)
					if cmd == "rank" then
						p.evolutionRank = tonumber(arg) or 1
					elseif cmd == "crate" then
						CollectionLogic.addCrate(p, arg or "wooden", CollectionService.now())
						p.crates[#p.crates].at = CollectionService.now()
					elseif cmd == "crateWait" then
						CollectionLogic.addCrate(p, tostring(arg or "iron"), CollectionService.now())
					elseif cmd == "play" then
						p.playSec = tonumber(arg) or 700
					elseif cmd == "xp" then
						p.pass.xp = tonumber(arg) or 1600
					elseif cmd == "spin" then
						p.spinAt = 0
					elseif cmd == "dream" then
						p.meteorsDelivered, p.whiteHotSec, p.royalSeal, p.starFragments = 15, 1800, true, 12
						p.evolutionRank = math.max(3, p.evolutionRank or 0)
					end
					DataService.markDirty(player)
				end
			end
		end)
		hook.Parent = game:GetService("ServerStorage")
	end
	while true do
		for _, player in Players:GetPlayers() do
			local ok, err = pcall(CollectionService.applyLooks, player)
			if not ok then
				warn("[CollectionService]", err)
			end
		end
		task.wait(2)
	end
end

return CollectionService
