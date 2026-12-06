-- Apparition des joueurs sur les points du stage, et réapparition après une sortie des limites ou une mort.
-- Tous les joueurs reçoivent le même rig R15 en blocs (pas leur avatar), à la couleur de leur point d'apparition.
-- Les vies arrivent avec le combat : pour l'instant, sortir des limites fait simplement réapparaître.
local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local FighterSpawner = {}

-- Point d'apparition occupé par chaque joueur (index dans stage.spawnPoints)
local slots: { [Player]: number } = {}
-- Joueurs en attente de réapparition : ils ne sont plus cadrés ni contrôlés pour les limites
local respawning: { [Player]: boolean } = {}
-- Joueurs dont le personnage est en cours de chargement : un second appel pendant ce temps est ignoré
local loading: { [Player]: boolean } = {}

-- Nom de l'attache et de la force qui annulent la gravité du moteur sur un personnage
local ANTI_GRAVITY_NAME = "AntiGravity"

-- Cette méthode permet d'attribuer à un joueur le premier point d'apparition libre lorsqu'il rejoint la partie ;
-- au-delà du nombre de points, les joueurs se partagent les points à tour de rôle.
local function claimSlot(player: Player, stage: Types.Stage): number
	local used = {}
	for _, slot in slots do
		used[slot] = true
	end
	local count = #stage.spawnPoints
	local slot = (#Players:GetPlayers() - 1) % count + 1
	for index = 1, count do
		if not used[index] then
			slot = index
			break
		end
	end
	slots[player] = slot
	return slot
end

-- Cette méthode permet de décrire le rig commun à tous les joueurs lorsqu'un personnage va être chargé : une
-- description vide (R15 en blocs, sans vêtement ni accessoire), aux proportions classiques, d'une seule couleur.
local function buildDescription(slot: number): HumanoidDescription
	local colors = GameConfig.PLAYER_COLORS
	local rgb = colors[(slot - 1) % #colors + 1]
	local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])

	local description = Instance.new("HumanoidDescription")
	-- Proportions fixées plutôt que laissées aux valeurs par défaut du moteur : mêmes hitbox pour tous
	local scales = GameConfig.RIG_SCALES
	description.HeightScale = scales.height
	description.WidthScale = scales.width
	description.DepthScale = scales.depth
	description.HeadScale = scales.head
	description.BodyTypeScale = scales.bodyType
	description.ProportionScale = scales.proportion
	description.HeadColor = color
	description.TorsoColor = color
	description.LeftArmColor = color
	description.RightArmColor = color
	description.LeftLegColor = color
	description.RightLegColor = color
	return description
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

-- Cette méthode permet de retirer le personnage à la physique de Roblox lorsqu'il vient d'être chargé : machine à
-- états du Humanoid coupée, pièces qui ne butent sur rien, gravité annulée. C'est la simulation du client qui le place.
local function prepareRig(character: Model, humanoid: Humanoid, root: BasePart)
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 then
		warn("Rig R15 attendu : régler le type d'avatar de l'expérience sur R15 (Paramètres du jeu > Avatar)")
	end
	humanoid.EvaluateStateMachine = false
	for _, descendant in character:GetDescendants() do
		setCollisionGroup(descendant)
	end
	character.DescendantAdded:Connect(setCollisionGroup)
	cancelGravity(root)
end

-- Cette méthode permet de poser un personnage sur un point d'apparition (pieds sur le point, tourné dans le sens
-- prévu) lorsqu'il vient d'être chargé ; le point est aussi écrit en attribut, d'où le client démarre sa simulation.
local function placeOnSpawn(character: Model, humanoid: Humanoid, root: BasePart, spawn: Types.SpawnPoint)
	local rootHeight = humanoid.HipHeight + root.Size.Y / 2
	local position = Vector3.new(spawn.x, spawn.y + rootHeight, GameConfig.PLANE_Z)
	character:PivotTo(CFrame.lookAt(position, position + Vector3.new(spawn.facing, 0, 0)))
	character:SetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE, rootHeight)
	character:SetAttribute(MovementConfig.SPAWN_ATTRIBUTE, Vector3.new(spawn.x, spawn.y, spawn.facing))
end

-- Cette méthode permet de retirer un combattant du jeu puis de le faire réapparaître après le délai prévu
-- lorsqu'il sort des limites ou meurt ; pendant ce délai la caméra ne le cadre plus.
local function knockOut(player: Player, stage: Types.Stage)
	if respawning[player] then
		return
	end
	respawning[player] = true
	if player.Character then
		CollectionService:RemoveTag(player.Character, GameConfig.FIGHTER_TAG)
	end
	task.delay(GameConfig.RESPAWN_DELAY, function()
		if player.Parent then
			FighterSpawner.spawn(player, stage)
		end
		-- Seulement après le chargement : tant qu'il dure, l'ancien personnage est encore hors limites et
		-- déclencherait une deuxième réapparition
		respawning[player] = nil
	end)
end

-- Cette méthode permet de charger le rig d'un joueur et de le placer sur son point d'apparition lorsqu'il
-- rejoint la partie ou réapparaît ; le tag Fighter, posé en dernier, donne la main à la simulation du client.
function FighterSpawner.spawn(player: Player, stage: Types.Stage)
	-- Un seul chargement à la fois par joueur : au démarrage du serveur, le même joueur peut arriver à la fois par
	-- PlayerAdded et par la boucle sur les joueurs déjà présents, et deux chargements simultanés prépareraient deux
	-- fois le même personnage
	if loading[player] then
		return
	end
	loading[player] = true
	local slot = slots[player] or claimSlot(player, stage)
	-- Le chargement échoue si le joueur part pendant qu'il dure
	local ok = pcall(player.LoadCharacterWithHumanoidDescriptionAsync, player, buildDescription(slot))
	loading[player] = nil
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not ok or not character or not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	prepareRig(character, humanoid, root)
	placeOnSpawn(character, humanoid, root, stage.spawnPoints[slot])
	CollectionService:AddTag(character, GameConfig.FIGHTER_TAG)

	humanoid.Died:Once(function()
		knockOut(player, stage)
	end)
end

-- Cette méthode permet de faire réapparaître les combattants sortis des limites d'éjection lorsqu'une image
-- serveur passe.
local function checkBlastZone(stage: Types.Stage)
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and not respawning[player] then
			if StageGeometry.isOutsideBlastZone(stage, root.Position.X, root.Position.Y) then
				knockOut(player, stage)
			end
		end
	end
end

-- Cette méthode permet de créer le groupe de collision des combattants lorsque le serveur démarre : il ne
-- collisionne ni avec le décor (groupe par défaut) ni avec lui-même.
local function registerCollisionGroup()
	local group = MovementConfig.COLLISION_GROUP
	if not PhysicsService:IsCollisionGroupRegistered(group) then
		PhysicsService:RegisterCollisionGroup(group)
	end
	PhysicsService:CollisionGroupSetCollidable(group, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(group, group, false)
end

-- Cette méthode permet de prendre en charge l'apparition de tous les joueurs lorsque le serveur démarre :
-- le chargement automatique de Roblox est coupé, chaque personnage est placé sur un point du stage.
function FighterSpawner.start(stage: Types.Stage)
	Players.CharacterAutoLoads = false
	registerCollisionGroup()

	Players.PlayerAdded:Connect(function(player)
		FighterSpawner.spawn(player, stage)
	end)
	Players.PlayerRemoving:Connect(function(player)
		slots[player] = nil
		respawning[player] = nil
		loading[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(FighterSpawner.spawn, player, stage)
	end

	RunService.Heartbeat:Connect(function()
		checkBlastZone(stage)
	end)
end

return FighterSpawner
