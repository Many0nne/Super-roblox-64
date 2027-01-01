-- Corps des combattants : le même rig R15 en blocs pour tous, habillé selon l'apparence d'un personnage, et retiré à la physique de
-- Roblox. Sert aux joueurs (Server.FighterSpawner) et au mannequin de test (Server.Debug.TestDummy).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)

local RigBuilder = {}

-- Nom de l'attache et de la force qui annulent la gravité du moteur sur un personnage
local ANTI_GRAVITY_NAME = "AntiGravity"
-- Tête classique : pièce de 2 × 1 × 1 et maillage « Head » de Roblox, à la taille de la tête du rig (1,2 stud)
local CLASSIC_HEAD_NAME = "ClassicHead"
local CLASSIC_HEAD_SIZE = Vector3.new(2, 1, 1)
local CLASSIC_HEAD_MESH_SCALE = Vector3.new(1.2, 1.2, 1.2)

-- Cette méthode permet de convertir une couleur des données (RVB 0-255) lorsqu'elle est appliquée au rig.
local function rgb(values: { number }): Color3
	return Color3.fromRGB(values[1], values[2], values[3])
end

-- Cette méthode permet de décrire le rig d'un personnage lorsqu'il va être chargé : R15 en blocs aux proportions
-- fixes, avec les accessoires, le pantalon et les couleurs de son apparence (les mêmes pour tous les joueurs).
function RigBuilder.description(appearance: CharacterTypes.Appearance): HumanoidDescription
	local description = Instance.new("HumanoidDescription")
	-- Proportions fixées plutôt que laissées aux valeurs par défaut du moteur : mêmes hitbox pour tous
	local scales = GameConfig.RIG_SCALES
	description.HeightScale = scales.height
	description.WidthScale = scales.width
	description.DepthScale = scales.depth
	description.HeadScale = scales.head
	description.BodyTypeScale = scales.bodyType
	description.ProportionScale = scales.proportion
	description.HairAccessory = appearance.hairAccessory or ""
	description.Pants = appearance.pants or 0
	local skin, legs = rgb(appearance.skinColor), rgb(appearance.legColor)
	description.HeadColor = skin
	description.LeftArmColor = skin
	description.RightArmColor = skin
	-- Le bas du torse est sous le pantalon ; le haut prend la couleur du joueur (dressRig)
	description.TorsoColor = legs
	description.LeftLegColor = legs
	description.RightLegColor = legs
	return description
end

-- Cette méthode permet de poser une tête classique (forme arrondie, visage en décalque) sur la tête du rig lorsque
-- l'apparence donne un visage classique : la tête dynamique du rig ignore ces visages, elle devient invisible et
-- garde ses attaches (cheveux) et son articulation.
local function addClassicHead(head: BasePart, face: string)
	local classic = Instance.new("Part")
	classic.Name = CLASSIC_HEAD_NAME
	classic.Size = CLASSIC_HEAD_SIZE
	classic.Color = head.Color
	classic.CanCollide = false
	classic.CanQuery = false
	classic.CanTouch = false
	classic.Massless = true
	classic.CFrame = head.CFrame

	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Head
	mesh.Scale = CLASSIC_HEAD_MESH_SCALE
	mesh.Parent = classic

	local decal = Instance.new("Decal")
	decal.Name = "face"
	decal.Texture = face
	decal.Face = Enum.NormalId.Front
	decal.Parent = classic

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = head
	weld.Part1 = classic
	weld.Parent = classic

	head.Transparency = 1
	classic.Parent = head.Parent
end

-- Cette méthode permet d'habiller un personnage lorsqu'il vient d'être chargé : haut du corps à la couleur du
-- joueur, tête classique si l'apparence a un visage classique.
function RigBuilder.dress(character: Model, appearance: CharacterTypes.Appearance, color: Color3)
	for _, name in appearance.playerColorParts do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part.Color = color
		end
	end
	local head = character:FindFirstChild("Head")
	if appearance.classicFace and head and head:IsA("BasePart") then
		addClassicHead(head, appearance.classicFace)
	end
end

-- Cette méthode permet de mettre une pièce du personnage dans le groupe de collision des combattants lorsqu'elle
-- est créée : le moteur physique ne la fait buter ni sur le stage ni sur les autres combattants.
local function setCollisionGroup(instance: Instance)
	if instance:IsA("BasePart") then
		instance.CollisionGroup = MovementConfig.COLLISION_GROUP
	end
end

-- Cette méthode permet d'annuler la gravité du moteur physique sur un personnage lorsqu'il vient d'être chargé :
-- une force égale à son poids le porte, sinon les autres joueurs le voient s'enfoncer sous le niveau du sol.
local function cancelGravity(root: BasePart)
	-- Une seule force par personnage : deux forces le pousseraient vers le haut avec la valeur de la gravité
	if root:FindFirstChild(ANTI_GRAVITY_NAME) then
		return
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = ANTI_GRAVITY_NAME
	attachment.Parent = root

	local force = Instance.new("VectorForce")
	force.Name = ANTI_GRAVITY_NAME
	force.Attachment0 = attachment
	force.RelativeTo = Enum.ActuatorRelativeTo.World
	force.ApplyAtCenterOfMass = true
	force.Force = Vector3.new(0, root.AssemblyMass * Workspace.Gravity, 0)
	force.Parent = root
end

-- Cette méthode permet de donner des Motor6D à un corps lorsqu'il vient d'être chargé, à la place des AnimationConstraint que Roblox y
-- met : seuls leurs `C0` bougent les pièces avant le dessin de l'image (Client.PosedJoints). L'Animator les anime de la même façon.
local function useMotors(character: Model)
	for _, joint in character:GetDescendants() do
		local from = if joint:IsA("AnimationConstraint") then joint.Attachment0 else nil
		local to = if joint:IsA("AnimationConstraint") then joint.Attachment1 else nil
		if from and to then
			local motor = Instance.new("Motor6D")
			motor.Name = joint.Name
			motor.C0, motor.C1 = from.CFrame, to.CFrame
			motor.Part0, motor.Part1 = from.Parent :: BasePart, to.Parent :: BasePart
			local parent = joint.Parent
			joint:Destroy()
			motor.Parent = parent
		end
	end
end

-- Cette méthode permet de retirer le personnage à la physique de Roblox lorsqu'il vient d'être chargé : machine à
-- états du Humanoid coupée, pièces qui ne butent sur rien, gravité annulée. C'est la simulation du client qui le place.
function RigBuilder.prepare(character: Model, humanoid: Humanoid, root: BasePart)
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		warn("Rig R15 attendu : régler le type d'avatar de l'expérience sur R15 (Paramètres du jeu > Avatar)")
	end
	humanoid.EvaluateStateMachine = false
	useMotors(character)
	for _, descendant in character:GetDescendants() do
		setCollisionGroup(descendant)
	end
	character.DescendantAdded:Connect(setCollisionGroup)
	cancelGravity(root)
end

return RigBuilder
