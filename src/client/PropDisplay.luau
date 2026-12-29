-- Dessine l'accessoire tenu pendant un coup (Shared.Combat.Props : le lance-fusée du Novice) : ses pièces sont soudées à la
-- pièce du corps qui le porte, sans masse ni collision, et suivent donc la pose sans retard. Mené par Client.PoseController,
-- au même tick que la pose, pour le joueur local comme pour les autres. Voir docs/combat.md, « Accessoires tenus ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Props = require(Shared.Combat.Props)

local PropDisplay = {}

type Piece = { part: Part, weld: Weld }
type Held = { name: string, limb: BasePart, pieces: { Piece } }

-- Accessoire de chaque combattant, gardé d'un coup à l'autre ; ses pièces sont sans parent quand il ne se voit pas
local held: { [Model]: Held } = setmetatable({}, { __mode = "k" }) :: any
local shown: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de fabriquer les pièces d'un accessoire lorsqu'un combattant le sort pour la première fois.
local function create(prop: Props.Prop, limb: BasePart): { Piece }
	local pieces = {}
	for _, spec in prop.parts do
		local part = Instance.new("Part")
		part.Name = "Prop" .. spec.name
		part.Shape = if spec.shape == "Cylinder"
			then Enum.PartType.Cylinder
			elseif spec.shape == "Ball" then Enum.PartType.Ball
			else Enum.PartType.Block
		part.Material = if spec.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		part.Color = Color3.fromRGB(spec.color[1], spec.color[2], spec.color[3])
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Massless = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		local weld = Instance.new("Weld")
		weld.Part0 = limb
		weld.Part1 = part
		weld.Parent = part
		table.insert(pieces, { part = part, weld = weld })
	end
	return pieces
end

-- Cette méthode permet de montrer l'accessoire d'un combattant à un tick de son coup lorsqu'une image est rendue. Un nom
-- inconnu ici (accessoire dessiné ailleurs), ou aucun, range celui qui se voyait.
function PropDisplay.show(model: Model, name: string?, tick: number, duration: number)
	local prop = Props.get(name)
	if not prop or not name then
		if shown[model] then
			shown[model] = nil
			for _, piece in held[model].pieces do
				piece.part.Parent = nil
			end
		end
		return
	end
	local current = held[model]
	if not current or current.name ~= name or current.limb.Parent ~= model then
		local limb = model:FindFirstChild(prop.limb)
		if not limb or not limb:IsA("BasePart") then
			return
		end
		if current then
			for _, piece in current.pieces do
				piece.part:Destroy()
			end
		end
		current = { name = name, limb = limb, pieces = create(prop, limb) }
		held[model] = current
	end
	shown[model] = true
	for index, placed in Props.layout(prop, tick, duration) do
		local piece = current.pieces[index]
		if placed.visible then
			piece.part.Size = placed.size
			piece.weld.C0 = placed.offset
		end
		local parent = if placed.visible then current.limb else nil
		if piece.part.Parent ~= parent then
			piece.part.Parent = parent
		end
	end
end

return PropDisplay
