--!strict
--[[
	YardExtras (fun pass): builds the new pads and their buildings into every workshop at server
	start, so the live hand-placed world needs no edits. Objects follow the world contract
	(docs/22): pads are BaseParts "Pad_<id>" in BuildPads with a PadId attribute, PromptPoint and
	LabelSpot attachments; buildings are Models in Decor with the same PadId. Net/Plots then shows
	and hides them exactly like the original pads. Existing objects with the same name are kept.

	Coordinates are in the plot's own frame (WorldBuilder: +Z faces the hub, floor top at y = 1).
]]
local Workspace = game:GetService("Workspace")

local YardExtras = {}

local rgb = Color3.fromRGB
local PAD_COLOR = rgb(80, 255, 120)

type Spot = { pad: Vector3, size: Vector2 }
YardExtras.SPOTS = {
	apprentice = { pad = Vector3.new(6, 0, 6), size = Vector2.new(4, 4) },
	bellows = { pad = Vector3.new(-6, 0, 1), size = Vector2.new(4, 4) },
	quench_barrel = { pad = Vector3.new(6, 0, -4), size = Vector2.new(4, 4) },
	weapon_wall = { pad = Vector3.new(-28, 0, -16), size = Vector2.new(4, 4) },
	lanterns = { pad = Vector3.new(17, 0, 20), size = Vector2.new(4, 4) },
} :: { [string]: Spot }

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Parent = parent
	return p
end

local function attach(p: BasePart, name: string, offset: Vector3)
	local a = Instance.new("Attachment")
	a.Name = name
	a.Position = offset
	a.Parent = p
end

local function model(parent: Instance, name: string, padId: string): Model
	local m = Instance.new("Model")
	m.Name = name
	m:SetAttribute("PadId", padId)
	m.Parent = parent
	return m
end

local function buildApprentice(m: Model, at: (number, number, number) -> CFrame)
	-- A small blocky smith facing the forge (-X), with a hammer arm the client swings.
	local base = at(6, 1, 6) * CFrame.Angles(0, math.pi / 2, 0)
	local skin, apron, shirt = rgb(255, 205, 160), rgb(120, 70, 40), rgb(80, 140, 220)
	local legs = part(m, "Legs", Vector3.new(1.6, 1.8, 0.9), base * CFrame.new(0, 0.9, 0), rgb(60, 60, 80))
	m.PrimaryPart = legs
	part(m, "Body", Vector3.new(1.8, 1.8, 1), base * CFrame.new(0, 2.7, 0), shirt)
	part(m, "Apron", Vector3.new(1.6, 2.2, 0.15), base * CFrame.new(0, 2.3, -0.55), apron, Enum.Material.Fabric)
	part(m, "Head", Vector3.new(1.3, 1.3, 1.3), base * CFrame.new(0, 4.25, 0), skin)
	part(m, "Hat", Vector3.new(1.5, 0.5, 1.5), base * CFrame.new(0, 5.1, 0), rgb(200, 60, 50))
	part(m, "LeftArm", Vector3.new(0.6, 1.6, 0.6), base * CFrame.new(-1.2, 2.7, 0), shirt)
	local arm = part(m, "HammerArm", Vector3.new(0.6, 1.6, 0.6), base * CFrame.new(1.2, 2.7, -0.4), shirt)
	part(m, "HammerHandle", Vector3.new(0.25, 0.25, 1.8), arm.CFrame * CFrame.new(0, -0.7, -0.9), rgb(140, 90, 50), Enum.Material.Wood)
	part(m, "HammerHead", Vector3.new(0.8, 0.6, 0.6), arm.CFrame * CFrame.new(0, -0.7, -1.9), rgb(90, 95, 110), Enum.Material.Metal)
end

local function buildBellows(m: Model, at: (number, number, number) -> CFrame)
	local base = at(-6, 1, 1)
	local frame = part(m, "Stand", Vector3.new(2.6, 1, 2.6), base * CFrame.new(0, 0.5, 0), rgb(110, 70, 40), Enum.Material.Wood)
	m.PrimaryPart = frame
	part(m, "Bag", Vector3.new(2.2, 1.4, 2.6), base * CFrame.new(0, 1.7, 0), rgb(150, 90, 50), Enum.Material.Leather)
	part(m, "Board", Vector3.new(2.4, 0.2, 3), base * CFrame.new(0, 2.5, 0) * CFrame.Angles(0, 0, 0.12), rgb(120, 75, 45), Enum.Material.Wood)
	part(m, "Nozzle", Vector3.new(0.5, 0.5, 2), base * CFrame.new(1.6, 1.7, 0) * CFrame.Angles(0, math.pi / 2, 0), rgb(255, 190, 70), Enum.Material.Metal)
end

local function buildBarrel(m: Model, at: (number, number, number) -> CFrame)
	local base = at(6, 1, -4)
	local barrel = part(m, "Barrel", Vector3.new(3, 3, 3), base * CFrame.new(0, 1.5, 0) * CFrame.Angles(0, 0, math.pi / 2), rgb(130, 85, 45), Enum.Material.Wood, Enum.PartType.Cylinder)
	m.PrimaryPart = barrel
	part(m, "Water", Vector3.new(0.2, 2.6, 2.6), base * CFrame.new(0, 2.95, 0) * CFrame.Angles(0, 0, math.pi / 2), rgb(60, 170, 255), Enum.Material.Glass, Enum.PartType.Cylinder).Transparency = 0.2
	for _, y in { 0.5, 2.5 } do
		part(m, "Hoop", Vector3.new(0.25, 3.15, 3.15), base * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.pi / 2), rgb(80, 80, 90), Enum.Material.Metal, Enum.PartType.Cylinder)
	end
end

local function buildWeaponWall(m: Model, at: (number, number, number) -> CFrame)
	local base = at(-30.3, 1, -16)
	local board = part(m, "Board", Vector3.new(0.6, 6, 8), base * CFrame.new(0, 4, 0), rgb(120, 75, 45), Enum.Material.Wood)
	m.PrimaryPart = board
	local colors = { rgb(200, 120, 60), rgb(190, 190, 200), rgb(255, 200, 60), rgb(120, 220, 255) }
	for i = 1, 4 do
		local z = -3 + (i - 1) * 2
		part(m, "Blade", Vector3.new(0.2, 3.6, 0.5), base * CFrame.new(0.5, 4.4, z), colors[i], Enum.Material.Metal)
		part(m, "Guard", Vector3.new(0.3, 0.3, 1.3), base * CFrame.new(0.5, 2.5, z), rgb(90, 60, 40), Enum.Material.Wood)
	end
end

local function buildLanterns(m: Model, at: (number, number, number) -> CFrame)
	local colors = { rgb(255, 120, 60), rgb(255, 220, 80), rgb(120, 255, 140), rgb(120, 200, 255), rgb(255, 120, 220) }
	local first: Part? = nil
	for side = -1, 1, 2 do
		for i = 0, 6 do
			local x = side * (11 + i * 3)
			local ball = part(m, "Lantern", Vector3.new(1.2, 1.2, 1.2), at(x, 7.2, 31.2), colors[(i % #colors) + 1], Enum.Material.Neon, Enum.PartType.Ball)
			first = first or ball
			if i % 2 == 0 then
				local light = Instance.new("PointLight")
				light.Color = ball.Color
				light.Range = 10
				light.Brightness = 1
				light.Parent = ball
			end
		end
	end
	m.PrimaryPart = first
end

-- The Crate Shelf (rebirth 2): three cubbies where relic crates unseal. The client fills the
-- cubbies with crate models (CollectionService); the prompt opens the Collection panel on the shelf.
YardExtras.SHELF_AT = Vector3.new(-28, 0, 10)
local function buildShelf(decor: Instance, at: (number, number, number) -> CFrame)
	local m = Instance.new("Model")
	m.Name = "CrateShelf"
	local s = YardExtras.SHELF_AT
	local base = part(m, "Back", Vector3.new(0.6, 6, 10), at(s.X - 1.2, 4, s.Z), rgb(110, 70, 40), Enum.Material.WoodPlanks)
	for i, y in { 1.4, 4.2, 7 } do
		part(m, "Board" .. i, Vector3.new(3, 0.3, 10), at(s.X, y, s.Z), rgb(140, 95, 55), Enum.Material.Wood)
	end
	for i = 1, 3 do
		local slot = Instance.new("Attachment")
		slot.Name = "Slot" .. i
		slot.Position = Vector3.new(1.2, 0.2, (i - 2) * 3.2)
		slot.Parent = base
	end
	attach(base, "PromptPoint", Vector3.new(1.8, -1.5, 0))
	m.PrimaryPart = base
	m.Parent = decor
end

local BUILDERS = {
	apprentice = buildApprentice,
	bellows = buildBellows,
	quench_barrel = buildBarrel,
	weapon_wall = buildWeaponWall,
	lanterns = buildLanterns,
}

function YardExtras.ensurePlot(plot: Model)
	local floor = plot.PrimaryPart or plot:FindFirstChild("Floor") :: BasePart?
	if not floor then
		return
	end
	-- WorldBuilder's plot frame sits half a stud below the floor's centre.
	local frame = (floor :: BasePart).CFrame * CFrame.new(0, -0.5, 0)
	local function at(x: number, y: number, z: number): CFrame
		return frame * CFrame.new(x, y, z)
	end
	local pads = plot:FindFirstChild("BuildPads")
	if not pads then
		pads = Instance.new("Folder")
		pads.Name = "BuildPads"
		pads.Parent = plot
	end
	local decor = plot:FindFirstChild("Decor")
	if not decor then
		decor = Instance.new("Folder")
		decor.Name = "Decor"
		decor.Parent = plot
	end
	for padId, spot in YardExtras.SPOTS do
		if not (pads :: Instance):FindFirstChild("Pad_" .. padId) then
			local pad = part(pads :: Instance, "Pad_" .. padId, Vector3.new(spot.size.X, 0.4, spot.size.Y), at(spot.pad.X, 1.2, spot.pad.Z), PAD_COLOR, Enum.Material.Neon)
			pad.Transparency = 0.15
			pad.CanTouch = true
			pad:SetAttribute("PadId", padId)
			attach(pad, "PromptPoint", Vector3.new(0, 2, 0))
			attach(pad, "LabelSpot", Vector3.new(0, 4, 0))
		end
		if not (decor :: Instance):FindFirstChild("Decor_" .. padId) then
			BUILDERS[padId](model(decor :: Instance, "Decor_" .. padId, padId), at)
		end
	end
	if not (decor :: Instance):FindFirstChild("CrateShelf") then
		buildShelf(decor :: Instance, at)
	end
end

function YardExtras.init()
	local world = Workspace:FindFirstChild("World")
	local plots = world and world:FindFirstChild("Plots")
	if not plots then
		return
	end
	for _, plot in plots:GetChildren() do
		if plot:IsA("Model") then
			local ok, err = pcall(YardExtras.ensurePlot, plot)
			if not ok then
				warn("[YardExtras]", plot.Name, err)
			end
		end
	end
end

return YardExtras
