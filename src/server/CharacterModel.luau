-- Personnage en modèle 3D original : assemble les pièces publiées sur le squelette de ses données (Characters.<id>.model)
-- en un rig que l'Animator anime comme un R15 (mêmes noms de pièces et d'articulations, plus celles des accessoires).
-- Les pièces n'ont ni masse ni collision : le HumanoidRootPart, le même que celui du R15 en blocs, porte tout.
-- Voir docs/characters.md.
local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Characters = require(ReplicatedStorage.Shared.Characters)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)

local CharacterModel = {}

-- Racine invisible aux mesures de celle du R15 : même masse, même centre
local ROOT_NAME = "HumanoidRootPart"
local ROOT_SIZE = Vector3.new(2, 2, 1)

-- Maillages déjà chargés de chaque personnage, clonés à chaque apparition ; une pièce qui a échoué n'y est pas
local templates: { [string]: { [string]: BasePart } } = {}

-- Cette méthode permet de convertir un triplet des données lorsqu'on place ou dimensionne une pièce.
local function vector(values: { number }): Vector3
	return Vector3.new(values[1], values[2], values[3])
end

-- Cette méthode permet de charger le maillage d'une pièce lorsque le modèle est préparé ; s'il ne se charge pas, un bloc
-- de la même taille le remplace et la console le dit, plutôt qu'un personnage incomplet. Rend aussi s'il s'est chargé.
local function loadPart(model: CharacterTypes.Model3D, name: string, size: Vector3): (BasePart, boolean)
	local mesh = model.meshes[name]
	local ok, result = false, "aucun maillage publié"
	if mesh then
		ok, result = pcall(function()
			return AssetService:CreateMeshPartAsync(Content.fromUri(mesh), {
				CollisionFidelity = Enum.CollisionFidelity.Box,
				RenderFidelity = Enum.RenderFidelity.Precise,
			})
		end)
	end
	local part: BasePart
	if ok then
		local meshPart = (result :: any) :: MeshPart
		-- TextureID seule ne laisse voir la couleur que sur les pièces du R15 : opaque sur la casquette
		model.surface:Clone().Parent = meshPart
		part = meshPart
	else
		warn(string.format("Modèle 3D : pièce %s remplacée par un bloc (%s)", name, tostring(result)))
		part = Instance.new("Part")
		local color = model.fallbackColors[name]
		if color then
			part.Color = Color3.fromRGB(color[1], color[2], color[3])
		end
	end
	part.Name = name
	part.Size = size
	part.Material = Enum.Material.SmoothPlastic
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	return part, ok
end

-- Cette méthode permet de préparer les pièces d'un personnage lorsqu'il va apparaître : les maillages pas encore chargés
-- (tous la première fois, ceux qui ont échoué ensuite) sont demandés en même temps. Elle attend leur arrivée.
local function templateOf(character: CharacterTypes.Character, model: CharacterTypes.Model3D): { [string]: BasePart }
	local loaded = templates[character.id] or {}
	templates[character.id] = loaded
	local parts = table.clone(loaded)
	local remaining = 0
	for _, piece in model.rig.parts do
		if not parts[piece.name] then
			remaining += 1
			task.spawn(function()
				local part, ok = loadPart(model, piece.name, vector(piece.size))
				parts[piece.name] = part
				if ok then
					loaded[piece.name] = part
				end
				remaining -= 1
			end)
		end
	end
	while remaining > 0 do
		task.wait()
	end
	return parts
end

-- Cette méthode permet de créer une attache d'articulation lorsqu'on relie deux pièces.
local function attach(part: BasePart, joint: string, frame: CFrame): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = joint .. "RigAttachment"
	attachment.CFrame = frame
	attachment.Parent = part
	return attachment
end

-- Cette méthode permet d'assembler le rig d'un personnage en modèle 3D lorsqu'un joueur apparaît : pièces, articulations,
-- Humanoid et Animator, à la couleur du joueur. Le modèle rendu n'est pas encore dans Workspace.
function CharacterModel.build(
	character: CharacterTypes.Character,
	model: CharacterTypes.Model3D,
	color: Color3
): (Model, Humanoid, BasePart)
	local parts = templateOf(character, model)
	local rig = Instance.new("Model")

	local root = Instance.new("Part")
	root.Name = ROOT_NAME
	root.Size = ROOT_SIZE
	root.Transparency = 1
	root.CanCollide = false
	root.Parent = rig
	rig.PrimaryPart = root

	-- Pièces posées, et repère de l'articulation de chacune dans la pièce : tous alignés sur le personnage au repos, même
	-- quand le maillage est tourné dans sa pièce
	local turn = CFrame.Angles(0, math.rad(model.meshYaw), 0)
	local placed: { [string]: { part: BasePart, joint: CFrame } } =
		{ [ROOT_NAME] = { part = root, joint = CFrame.new() } }
	for _, piece in model.rig.parts do
		local parent = placed[piece.parent]
		local part = parts[piece.name]:Clone()
		local own = (CFrame.new(vector(piece.center)) * turn):Inverse()
		local onParent = parent.joint * CFrame.new(vector(piece.offset))
		part.CFrame = parent.part.CFrame * onParent * own:Inverse()
		if table.find(model.playerColorParts, piece.name) then
			part.Color = color
		end
		local constraint = Instance.new("AnimationConstraint")
		constraint.Name = piece.joint
		constraint.Attachment0 = attach(parent.part, piece.joint, onParent)
		constraint.Attachment1 = attach(part, piece.joint, own)
		constraint.IsKinematic = true
		constraint.Parent = part
		part.Parent = rig
		placed[piece.name] = { part = part, joint = own }
	end

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.AutomaticScalingEnabled = false
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.HipHeight = model.rig.rootHeight - ROOT_SIZE.Y / 2
	humanoid.Parent = rig
	-- Créé par le serveur : c'est ce qui réplique aux autres joueurs les pistes jouées par le client du joueur
	local animator = Instance.new("Animator")
	animator.Parent = humanoid
	return rig, humanoid, root
end

-- Cette méthode permet de charger d'avance les maillages de tous les personnages lorsque le serveur démarre : le premier
-- changement de personnage n'attend pas.
function CharacterModel.preload()
	for _, character in Characters do
		if character.model then
			task.spawn(templateOf, character, character.model)
		end
	end
end

return CharacterModel
