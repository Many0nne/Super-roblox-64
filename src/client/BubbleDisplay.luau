-- Montre dans une bulle, au bord de l'image, chaque combattant qui en est sorti : un anneau et une flèche à la couleur du joueur,
-- et au centre le personnage lui-même, dans sa pose du moment. Le calcul est dans Shared.OffscreenBubble ; ici, le relevé et le
-- dessin. Le personnage est une copie de ses pièces visibles dans un ViewportFrame, replacées à chaque image, seulement tant que
-- sa bulle se voit. Voir docs/stage-camera.md, « Bulle d'un combattant hors de l'image ».
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BubbleConfig = require(Shared.BubbleConfig)
local CameraFraming = require(Shared.CameraFraming)
local CombatConfig = require(Shared.CombatConfig)
local Drawings = require(Shared.Drawings)
local DrawnConfig = require(Shared.DrawnConfig)
local GameConfig = require(Shared.GameConfig)
local MovementConfig = require(Shared.MovementConfig)
local OffscreenBubble = require(Shared.OffscreenBubble)
local StageTypes = require(Shared.Stages.Types)

local CameraController = require(script.Parent.CameraController)
local DrawnFighters = require(script.Parent.DrawnFighters)
local DrawnMeshes = require(script.Parent.DrawnMeshes)
local HudController = require(script.Parent.HudController)
local RebirthDisplay = require(script.Parent.RebirthDisplay)

local BubbleDisplay = {}

local RENDER_STEP_NAME = "BubbleDisplay"
local GUI_NAME = "OffscreenBubbles"
-- Sous le HUD et les boutons
local DISPLAY_ORDER = -1
-- Copies cachées : hors de la vue de la bulle
local PARKED = CFrame.new(0, DrawnConfig.PARK_HEIGHT, 0)
-- La référence dessine le personnage sans perspective ; un ViewportFrame n'en est pas capable : champ étroit, vu de loin
local FIELD_OF_VIEW = 4
local CAMERA_DISTANCE = BubbleConfig.WINDOW_VIEW / 2 / math.tan(math.rad(FIELD_OF_VIEW / 2))
-- Éclairage de la bulle : franc et de face, pour lire la pose
local AMBIENT = Color3.fromRGB(215, 215, 215)
local LIGHT = Color3.fromRGB(150, 150, 150)
local LIGHT_DIRECTION = Vector3.new(-0.4, -0.6, -1)
-- Réserve de maillages : côté (points), transparence (à 1, le moteur ne la dessinerait pas), recul de sa caméra (studs)
local STOCK_SIZE = 4
local STOCK_TRANSPARENCY = 0.99
local STOCK_DISTANCE = 12
-- Ce qu'une copie garde de sa pièce : ce qui se dessine
local DRAWN_CLASSES = { "DataModelMesh", "Decal", "SurfaceAppearance" }

-- Bulle d'un combattant : ses éléments, le corps qui porte les copies de ses pièces (chacune par pièce copiée), et celles qui se
-- voient
type Widget = {
	holder: Frame,
	ring: UIStroke,
	pointer: Frame,
	halves: { Frame },
	world: WorldModel,
	camera: Camera,
	body: Model,
	copies: { [BasePart]: BasePart },
	shown: { [BasePart]: boolean },
}

local widgets: { [Model]: Widget } = {}
-- Maillages et jeux de dessins déjà en réserve
local stocked: { [string]: boolean } = {}

-- Cette méthode permet de créer un cadre carré et centré lorsqu'on assemble une bulle ; `size` : son côté, en part du parent.
local function createSquare(parent: Instance, size: number): Frame
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(size, size)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

-- Cette méthode permet de créer la moitié d'une flèche qui pointe vers le haut lorsqu'on assemble une bulle : un rectangle dont un
-- dégradé net efface le coin extérieur. `side` : -1 à gauche, 1 à droite.
local function createHalf(parent: Instance, side: number): Frame
	local span = 2 * BubbleConfig.ROOM
	local width, height = BubbleConfig.ARROW_WIDTH / 2, BubbleConfig.ARROW_TIP - BubbleConfig.ARROW_BASE
	local half = Instance.new("Frame")
	half.AnchorPoint = Vector2.new(if side < 0 then 1 else 0, 0)
	half.Position = UDim2.fromScale(0.5, 0.5 - BubbleConfig.ARROW_TIP / span)
	half.Size = UDim2.fromScale(width / span, height / span)
	half.BorderSizePixel = 0
	half.Parent = parent
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = math.deg(math.atan2(width, -side * height))
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.49, 1),
		NumberSequenceKeypoint.new(0.51, 0),
		NumberSequenceKeypoint.new(1, 0),
	})
	gradient.Parent = half
	return half
end

-- Cette méthode permet de préparer le corps qui portera les copies d'un combattant lorsque sa bulle est assemblée. Un pantalon ne
-- se dessine que sur un corps qui a un Humanoid : il en a un, inerte.
local function createBody(source: Model): Model
	local body = Instance.new("Model")
	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.RequiresNeck = false
	humanoid.EvaluateStateMachine = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.Parent = body
	for _, child in source:GetChildren() do
		if child:IsA("Clothing") then
			child:Clone().Parent = body
		end
	end
	return body
end

-- Cette méthode permet d'assembler la bulle d'un combattant lorsqu'il sort de l'image pour la première fois.
local function createWidget(gui: ScreenGui, model: Model): Widget
	local span = 2 * BubbleConfig.ROOM
	local holder = createSquare(gui, 0)
	holder.Name = "Bubble"

	local disc = createSquare(holder, 2 * (BubbleConfig.RING_RADIUS - BubbleConfig.RING_THICKNESS) / span)
	local fill = BubbleConfig.FILL_COLOR
	disc.BackgroundColor3 = Color3.fromRGB(fill[1], fill[2], fill[3])
	disc.BackgroundTransparency = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = disc
	local ring = Instance.new("UIStroke")
	ring.Parent = disc

	local pointer = createSquare(holder, 1)
	local halves = { createHalf(pointer, -1), createHalf(pointer, 1) }

	local viewport = Instance.new("ViewportFrame")
	viewport.AnchorPoint = Vector2.new(0.5, 0.5)
	viewport.Position = UDim2.fromScale(0.5, 0.5)
	viewport.Size = UDim2.fromScale(BubbleConfig.WINDOW / span, BubbleConfig.WINDOW / span)
	viewport.BackgroundTransparency = 1
	viewport.Ambient = AMBIENT
	viewport.LightColor = LIGHT
	viewport.LightDirection = LIGHT_DIRECTION
	viewport.ZIndex = 2
	viewport.Parent = holder
	local camera = Instance.new("Camera")
	camera.FieldOfView = FIELD_OF_VIEW
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	local world = Instance.new("WorldModel")
	local body = createBody(model)
	body.Parent = world
	world.Parent = viewport

	return {
		holder = holder,
		ring = ring,
		pointer = pointer,
		halves = halves,
		world = world,
		camera = camera,
		body = body,
		copies = {},
		shown = {},
	}
end

-- Cette méthode permet de copier une pièce lorsqu'elle se montre pour la première fois : ancrée, sans articulation ni attache.
local function copyPart(source: BasePart, parent: Instance): BasePart
	local copy = source:Clone()
	for _, child in copy:GetChildren() do
		local drawn = false
		for _, class in DRAWN_CLASSES do
			drawn = drawn or child:IsA(class)
		end
		if not drawn then
			child:Destroy()
		end
	end
	copy.Anchored = true
	copy.Parent = parent
	return copy
end

-- Cette méthode permet de donner les pièces visibles du rig d'un combattant lorsqu'on le copie, avec ce qu'il tient.
local function rigParts(model: Model): { BasePart }
	local parts = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") and descendant.Transparency < 1 then
			table.insert(parts, descendant)
		end
	end
	return parts
end

-- Cette méthode permet de créer la réserve lorsque le client démarre. Un maillage met plusieurs images à venir la première fois
-- qu'un ViewportFrame le dessine, et rien ne s'y voit d'ici là : la réserve dessine d'avance, en quelques points presque
-- transparents, tous ceux dont une bulle aura besoin. Elle ne bouge pas.
local function createStock(gui: ScreenGui): WorldModel
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Stock"
	viewport.Size = UDim2.fromOffset(STOCK_SIZE, STOCK_SIZE)
	viewport.BackgroundTransparency = 1
	viewport.ImageTransparency = STOCK_TRANSPARENCY
	viewport.Parent = gui
	local camera = Instance.new("Camera")
	camera.CFrame = CFrame.new(0, 0, STOCK_DISTANCE)
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	local world = Instance.new("WorldModel")
	world.Parent = viewport
	return world
end

-- Cette méthode permet de mettre des pièces en réserve lorsqu'elles arrivent : une par maillage, les formes de base du moteur
-- n'en ont pas besoin.
local function stock(world: WorldModel, parts: { BasePart })
	for _, part in parts do
		if part:IsA("MeshPart") and not stocked[part.MeshId] then
			stocked[part.MeshId] = true
			copyPart(part, world).CFrame = CFrame.identity
		end
	end
end

-- Cette méthode permet de tenir la réserve à jour lorsqu'une image est rendue : les dessins dès qu'ils sont chargés, et le rig de
-- chaque combattant qui apparaît (`known` : ceux déjà vus).
local function restock(world: WorldModel, known: OffscreenBubble.Memory, fighters: { [Model]: CameraFraming.Point })
	for id in Drawings do
		local bank = if stocked[id] then nil else DrawnMeshes.get(id)
		if bank then
			stocked[id] = true
			local parts: { BasePart } = {}
			for _, template in bank.body do
				table.insert(parts, template.part)
			end
			stock(world, parts)
		end
	end
	for model in fighters do
		if not known[model] then
			stock(world, rigParts(model))
		end
	end
end

-- Cette méthode permet de donner à la copie la pose du combattant lorsqu'une image est rendue : ses pièces à leur place dans le
-- monde, et la caméra de la bulle devant lui.
local function pose(widget: Widget, model: Model, feet: CameraFraming.Point)
	local parts, cframes, shown = {}, {}, {}
	-- Les pièces d'un personnage dessiné ont des noms de membres : sous un Humanoid, elles perdraient leur matière Neon
	local drawn = DrawnFighters.partsOf(model)
	local parent: Instance = if drawn then widget.world else widget.body
	for _, source in drawn or rigParts(model) do
		local copy = widget.copies[source]
		if not copy then
			copy = copyPart(source, parent)
			widget.copies[source] = copy
		end
		if copy.Color ~= source.Color then
			copy.Color = source.Color
		end
		-- Un accessoire change de taille pendant son coup
		if copy.Size ~= source.Size then
			copy.Size = source.Size
		end
		shown[source] = true
		table.insert(parts, copy)
		table.insert(cframes, source.CFrame)
	end
	for source in widget.shown do
		if not shown[source] then
			table.insert(parts, widget.copies[source])
			table.insert(cframes, PARKED)
		end
	end
	widget.shown = shown
	widget.world:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	local aim = Vector3.new(feet.x, feet.y + BubbleConfig.AIM, GameConfig.PLANE_Z)
	widget.camera.CFrame = CFrame.lookAt(aim + Vector3.new(0, 0, CAMERA_DISTANCE), aim)
end

-- Cette méthode permet de placer une bulle et de la peindre lorsqu'une image est rendue.
local function draw(widget: Widget, bubble: OffscreenBubble.Bubble, screen: OffscreenBubble.Screen, color: Color3)
	local side = 2 * BubbleConfig.ROOM * bubble.unit
	-- En parts de l'écran, pas en points : les points sont arrondis à l'entier, la bulle avancerait par à-coups
	widget.holder.Position = UDim2.fromScale(bubble.x / screen.width, bubble.y / screen.height)
	widget.holder.Size = UDim2.fromScale(side / screen.width, side / screen.height)
	widget.ring.Thickness = BubbleConfig.RING_THICKNESS * bubble.unit
	widget.ring.Color = color
	-- La flèche pointe vers le haut à la rotation 0
	widget.pointer.Rotation = math.deg(bubble.angle) + 90
	for _, half in widget.halves do
		half.BackgroundColor3 = color
	end
	widget.holder.Visible = true
end

-- Cette méthode permet de donner la couleur d'un combattant lorsqu'on peint sa bulle : celle de son panneau de vies.
local function colorOf(key: any): Color3
	local match = ReplicatedStorage:FindFirstChild(CombatConfig.MATCH_FOLDER)
	local entry = if match and typeof(key) == "string" then match:FindFirstChild(key) else nil
	local color = if entry then entry:GetAttribute(CombatConfig.COLOR_ATTRIBUTE) else nil
	return if typeof(color) == "Color3" then color else Color3.new(1, 1, 1)
end

-- Cette méthode permet de relever les pieds des combattants en jeu lorsqu'une image est rendue, par modèle : un personnage qui
-- réapparaît en est un autre, sa bulle et sa mémoire repartent de zéro. Sur son socle, il n'a jamais de bulle.
local function sightFighters(): { [Model]: CameraFraming.Point }
	local feet = {}
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		local root = model:FindFirstChild("HumanoidRootPart")
		local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
		local reborn = RebirthDisplay.tickOf(model) ~= nil
		local seen = not reborn and model:IsDescendantOf(Workspace)
		if seen and root and root:IsA("BasePart") and typeof(rootHeight) == "number" then
			feet[model] = { x = root.Position.X, y = root.Position.Y - rootHeight }
		end
	end
	return feet
end

-- Cette méthode permet de mesurer l'écran lorsqu'une image est rendue : l'image entière, et la place libre entre la barre du haut
-- (boutons de personnage), les panneaux de vies et les bords sûrs d'un téléphone. Nil tant que le HUD n'est pas là.
local function measure(gui: ScreenGui, safe: ScreenGui): OffscreenBubble.Screen?
	local screen = HudController.screen()
	if not screen or screen.width <= 0 or screen.height <= 0 then
		return nil
	end
	local corner = safe.AbsolutePosition - gui.AbsolutePosition
	local size = safe.AbsoluteSize
	return {
		width = screen.width,
		height = screen.height,
		free = {
			left = corner.X,
			right = corner.X + size.X,
			top = corner.Y,
			bottom = math.min(corner.Y + size.Y, screen.height - screen.covered),
		},
	}
end

-- Cette méthode permet de créer un écran d'interface lorsque le client démarre ; `insets` : les bords qu'il évite.
local function createGui(name: string, insets: Enum.ScreenInsets, parent: Instance): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.ScreenInsets = insets
	gui.DisplayOrder = DISPLAY_ORDER
	-- Une bulle s'empile d'un bloc : sinon deux bulles superposées mêleraient leurs disques et leurs personnages
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = parent
	return gui
end

-- Cette méthode permet d'afficher les bulles lorsque le client démarre : à chaque image, une fois la caméra et les personnages
-- placés. `stage` : le stage en cours.
function BubbleDisplay.start(stage: StageTypes.Stage)
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local gui = createGui(GUI_NAME, Enum.ScreenInsets.None, playerGui)
	local safe = createGui(GUI_NAME .. "Safe", Enum.ScreenInsets.CoreUISafeInsets, playerGui)
	local memory: OffscreenBubble.Memory = {}
	local reserve = createStock(gui)

	-- Après Client.PoseController et Client.HookedPrey, qui finissent de poser les corps : la bulle copie l'image en cours
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Character.Value + 2, function()
		local frame = CameraController.frame()
		local screen = measure(gui, safe)
		if not frame or not screen then
			return
		end
		local fighters = sightFighters()
		restock(reserve, memory, fighters)
		local bubbles =
			OffscreenBubble.update(memory, fighters, frame, screen, stage.blastZone, os.clock(), BubbleConfig)
		for model, bubble in bubbles do
			local widget = widgets[model]
			if not widget then
				widget = createWidget(gui, model)
				-- Deux bulles au même endroit se recouvrent, comme dans la référence : celle du joueur local passe devant
				widget.holder.ZIndex = if model == player.Character then 2 else 1
				widgets[model] = widget
			end
			pose(widget, model, fighters[model])
			draw(widget, bubble, screen, colorOf(model:GetAttribute(CombatConfig.COMBATANT_ATTRIBUTE)))
		end
		for model, widget in widgets do
			if not fighters[model] then
				widget.holder:Destroy()
				widgets[model] = nil
			elseif not bubbles[model] then
				widget.holder.Visible = false
			end
		end
	end)
end

return BubbleDisplay
