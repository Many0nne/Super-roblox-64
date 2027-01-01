-- Personnages montrés dans les menus (issue #161) : leur vrai modèle, dans une vraie pose de leurs gestes (Shared.Menus.Showcase), à la
-- couleur du joueur, dans un ViewportFrame ; leur ombre est une seconde vue, noircie. Rien ne bouge dans la vue : Roblox ne la redessine pas.
-- Corps en blocs : copie de celui que prépare Server.FigureService. Personnage dessiné : ses maillages (Client.DrawnMeshes).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterTypes = require(Shared.Characters.Types)
local Choice = require(Shared.Drawn.Choice)
local Drawings = require(Shared.Drawings)
local FigureConfig = require(Shared.Menus.FigureConfig)
local MenuLayout = require(Shared.Menus.MenuLayout)
local NeonColor = require(Shared.Drawn.NeonColor)
local Placement = require(Shared.Drawn.Placement)
local Showcase = require(Shared.Menus.Showcase)

local DrawnMeshes = require(script.Parent.Parent.DrawnMeshes)
local InterfaceShapes = require(script.Parent.Parent.InterfaceShapes)

local Figures = {}

local ROOT_NAME = "HumanoidRootPart"
-- Attente entre deux essais (secondes) tant que le modèle n'est pas arrivé, et temps au bout duquel un personnage dessiné se montre en blocs
local RETRY = 0.1
local DRAWN_PATIENCE = 6

-- Contenu d'une vue : ce qu'on y met, et comment on le regarde
type Content = { world: WorldModel, parts: { BasePart }, distance: number, pitch: number }

-- Cette méthode permet de donner la place de chaque pièce d'un corps lorsqu'on le met en pose : de la racine aux extrémités, articulation par
-- articulation, soudures comprises (cheveux). Ce qui n'en a pas (tête classique) suit la tête.
local function solve(body: Model, root: CFrame, joints: { [string]: CFrame }): { [BasePart]: CFrame }
	local links = {}
	for _, joint in body:GetDescendants() do
		local transform = joints[joint.Name] or CFrame.identity
		if joint:IsA("AnimationConstraint") and joint.Attachment0 and joint.Attachment1 then
			local from, to = joint.Attachment0, joint.Attachment1
			table.insert(links, { from.Parent, to.Parent, from.CFrame * transform * to.CFrame:Inverse() } :: { any })
		elseif joint:IsA("JointInstance") and joint.Part0 and joint.Part1 then
			local offset = joint.C0 * transform * joint.C1:Inverse()
			table.insert(links, { joint.Part0, joint.Part1, offset } :: { any })
		end
	end
	local placed: { [any]: CFrame } = { [body:FindFirstChild(ROOT_NAME)] = root }
	local moved = true
	while moved do
		moved = false
		for _, link in links do
			local parent, child = link[1], link[2]
			if placed[parent] and not placed[child] then
				placed[child] = placed[parent] * link[3]
				moved = true
			elseif placed[child] and not placed[parent] then
				-- Un accessoire porte sa soudure : c'est lui la première pièce
				placed[parent] = placed[child] * link[3]:Inverse()
				moved = true
			end
		end
	end
	local head = body:FindFirstChild("Head") :: BasePart?
	for _, part in body:GetDescendants() do
		if part:IsA("BasePart") and not placed[part] and head and placed[head] then
			placed[part] = placed[head] * head.CFrame:ToObjectSpace(part.CFrame)
		end
	end
	return placed
end

-- Cette méthode permet de préparer un corps en blocs lorsqu'on le montre ; nil tant que le serveur ne l'a pas envoyé en entier.
local function rigContent(character: CharacterTypes.Character, menu: boolean, color: Color3): Content?
	local folder = ReplicatedStorage:FindFirstChild(FigureConfig.FOLDER)
	local source = folder and folder:FindFirstChild(character.id)
	if not source or Showcase.pieceCount(source) < (source:GetAttribute(FigureConfig.SIZE_ATTRIBUTE) or math.huge) then
		return nil
	end
	local body = source:Clone() :: Model
	local choice = Showcase.choice(character, menu)
	-- Le rig regarde vers -Z, la caméra est en +Z
	local root = CFrame.Angles(0, math.pi + math.rad(Showcase.yaw(choice)), 0)
	local placed = solve(body, root, Showcase.joints(character, choice))
	local parts = {}
	for _, instance in body:GetDescendants() do
		if instance:IsA("BasePart") then
			instance.Anchored = true
			instance.CFrame = placed[instance] or instance.CFrame
			if table.find(character.appearance.playerColorParts, instance.Name) then
				instance.Color = color
			end
			if instance.Transparency < 1 then
				table.insert(parts, instance)
			end
		elseif instance:IsA("Constraint") or instance:IsA("JointInstance") or instance:IsA("WeldConstraint") then
			instance:Destroy()
		end
	end
	local world = Instance.new("WorldModel")
	body.Parent = world
	return { world = world, parts = parts, distance = FigureConfig.RIG_DISTANCE, pitch = FigureConfig.RIG_PITCH }
end

-- Cette méthode permet de préparer un personnage dessiné lorsqu'on le montre ; nil tant que ses maillages chargent.
local function drawnContent(character: CharacterTypes.Character, menu: boolean, color: Color3): Content?
	local bank = DrawnMeshes.get(character.drawings)
	if not bank then
		return nil
	end
	local set = Drawings[character.drawings :: string]
	local choice = Showcase.choice(character, menu)
	local pose = Showcase.drawing(set, choice)
	local shown = { track = if choice then choice.track else "Idle", frame = if choice then choice.at else 1 }
	local side = if choice and choice.mirrored then -1 else 1
	local feet = CFrame.lookAt(Vector3.zero, Vector3.new(side, 0, 0))
	local world = Instance.new("WorldModel")
	local parts = {}
	for _, template in bank.body do
		local at = Placement.piece(pose, template.piece)
		if at and Choice.isVisible(set, template.piece.owner, shown, false) then
			local part = template.part:Clone()
			part.Size = Vector3.new(part.Size.X, part.Size.Y, part.Size.Z * Placement.stretch(pose, template.piece))
			part.CFrame = feet * at
			if template.piece.tint then
				part.Color = NeonColor.of(color)
			end
			part.Parent = world
			table.insert(parts, part)
		end
	end
	return { world = world, parts = parts, distance = FigureConfig.DRAWN_DISTANCE, pitch = 0 }
end

-- Cette méthode permet de mesurer un personnage dans l'image lorsqu'on cadre sa vue : bords gauche, droit, bas et haut, en studs à la distance
-- visée.
local function measure(parts: { BasePart }, camera: CFrame, distance: number): (number, number, number, number)
	local left, right, bottom, top = math.huge, -math.huge, math.huge, -math.huge
	for _, part in parts do
		local half = part.Size / 2
		for corner = 0, 7 do
			local offset = Vector3.new(
				if corner % 2 == 0 then half.X else -half.X,
				if corner // 2 % 2 == 0 then half.Y else -half.Y,
				if corner // 4 == 0 then half.Z else -half.Z
			)
			local seen = camera:PointToObjectSpace(part.CFrame * offset)
			local ratio = distance / math.max(-seen.Z, 0.1)
			left, right = math.min(left, seen.X * ratio), math.max(right, seen.X * ratio)
			bottom, top = math.min(bottom, seen.Y * ratio), math.max(top, seen.Y * ratio)
		end
	end
	return left, right, bottom, top
end

-- Cette méthode permet d'ouvrir une vue sur un personnage lorsqu'il est prêt : le cadre juste assez grand, ses pieds à leur place.
local function show(holder: Frame, content: Content, place: MenuLayout.Figure)
	local aim = Vector3.zero
	local camera = CFrame.Angles(-math.rad(content.pitch), 0, 0) * CFrame.new(0, 0, content.distance)
	-- Deux passes : viser son milieu, puis mesurer depuis là
	for _ = 1, 2 do
		local left, right, bottom, top = measure(content.parts, camera + aim, content.distance)
		aim += (camera.RightVector * (left + right) + camera.UpVector * (bottom + top)) / 2
	end
	local left, right, bottom, top = measure(content.parts, camera + aim, content.distance)
	local halfWidth = math.max(-left, right) + FigureConfig.MARGIN
	local halfHeight = math.max(-bottom, top) + FigureConfig.MARGIN
	for _, isShadow in { true, false } do
		local viewport = Instance.new("ViewportFrame")
		local shift = if isShadow then place.shadow else 0
		viewport.Name = if isShadow then "Shadow" else "Figure"
		viewport.AnchorPoint = Vector2.new(0.5, 0.5)
		viewport.BackgroundTransparency = 1
		viewport.Position = UDim2.fromOffset(
			place.x - (left + right) / 2 * place.stud + shift,
			place.y + bottom * place.stud + shift * 0.8
		)
		viewport.Size = UDim2.fromOffset(2 * halfWidth * place.stud, 2 * halfHeight * place.stud)
		viewport.Ambient = InterfaceShapes.color(FigureConfig.AMBIENT)
		viewport.LightColor = InterfaceShapes.color(FigureConfig.LIGHT)
		local direction = FigureConfig.LIGHT_DIRECTION
		viewport.LightDirection = Vector3.new(direction[1], direction[2], direction[3])
		viewport.ImageColor3 = if isShadow then Color3.new(0, 0, 0) else Color3.new(1, 1, 1)
		viewport.ZIndex = if isShadow then 1 else 2
		local lens = Instance.new("Camera")
		lens.FieldOfView = math.deg(2 * math.atan(halfHeight / content.distance))
		lens.CFrame = camera + aim
		lens.Parent = viewport
		viewport.CurrentCamera = lens
		local world = if isShadow then content.world:Clone() else content.world
		world.Parent = viewport
		viewport.Parent = holder
	end
end

-- Cette méthode permet de montrer un personnage lorsqu'un écran s'affiche (`menu` : le menu, sinon la sélection). Rend son cadre tout de
-- suite ; le personnage y paraît dès que son modèle est là, et `onShown` reçoit alors le cadre et le temps attendu (secondes) : c'est à ce
-- moment qu'il fait son entrée.
function Figures.create(
	parent: Instance,
	character: CharacterTypes.Character,
	menu: boolean,
	color: Color3,
	place: MenuLayout.Figure,
	onShown: (Frame, number) -> ()
): Frame
	local holder = InterfaceShapes.holder(parent, 0, 0, 0, 0)
	holder.Name = character.id
	local started = os.clock()
	-- Cette méthode permet de préparer le personnage lorsque son modèle est là : ses dessins, ou son corps en blocs.
	local function prepare(): Content?
		if character.drawings then
			local content = drawnContent(character, menu, color)
			if content or os.clock() - started < DRAWN_PATIENCE then
				return content
			end
		end
		return rigContent(character, menu, color)
	end
	task.spawn(function()
		local content = prepare()
		while not content and holder:IsDescendantOf(game) do
			task.wait(RETRY)
			content = prepare()
		end
		if content and holder:IsDescendantOf(game) then
			show(holder, content, place)
			onShown(holder, os.clock() - started)
		end
	end)
	return holder
end

return Figures
