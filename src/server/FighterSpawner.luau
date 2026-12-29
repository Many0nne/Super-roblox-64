-- Apparition des joueurs sur les points du stage, et réapparition après une sortie des limites ou une mort.
-- Les joueurs ne reçoivent pas leur avatar mais le rig de leur personnage : le R15 en blocs commun, habillé selon son
-- apparence, ou son modèle 3D original (Server.CharacterModel). Le haut prend la couleur de leur point d'apparition.
-- Sortir des limites coûte une vie (Server.MatchService) : le joueur réapparaît invulnérable un court instant, ou
-- reste spectateur jusqu'à la partie suivante s'il n'a plus de vie.
local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Characters = require(ReplicatedStorage.Shared.Characters)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local CharacterModel = require(script.Parent.CharacterModel)
local CombatService = require(script.Parent.CombatService)
local MatchService = require(script.Parent.MatchService)

local FighterSpawner = {}

-- Point d'apparition occupé par chaque joueur (index dans stage.spawnPoints)
local slots: { [Player]: number } = {}
-- Joueurs en attente de réapparition : ils ne sont plus cadrés ni contrôlés pour les limites
local respawning: { [Player]: boolean } = {}
-- Joueurs dont le personnage est en cours de chargement : un second appel pendant ce temps est ignoré
local loading: { [Player]: boolean } = {}
-- Heure (os.clock) de la dernière apparition de chaque joueur : les limites ne sont contrôlées qu'un peu après
local spawnedAt: { [Player]: number } = {}

-- Personnage choisi par chaque joueur (celui par défaut sinon), et son combattant déclaré au combat
local chosen: { [Player]: CharacterTypes.Character } = {}
local fighters: { [Player]: CombatService.Combatant } = {}

-- Nom de l'attache et de la force qui annulent la gravité du moteur sur un personnage
local ANTI_GRAVITY_NAME = "AntiGravity"
-- Tête classique : pièce de 2 × 1 × 1 et maillage « Head » de Roblox, à la taille de la tête du rig (1,2 stud)
local CLASSIC_HEAD_NAME = "ClassicHead"
local CLASSIC_HEAD_SIZE = Vector3.new(2, 1, 1)
local CLASSIC_HEAD_MESH_SCALE = Vector3.new(1.2, 1.2, 1.2)

-- Cette méthode permet de donner l'identifiant de combattant d'un joueur lorsque la partie ou le combat le désigne.
local function combatantId(player: Player): string
	return "Player" .. player.UserId
end

-- Cette méthode permet de donner le personnage qu'un joueur a choisi lorsqu'il apparaît.
local function characterFor(player: Player): CharacterTypes.Character
	return chosen[player] or Characters[GameConfig.DEFAULT_CHARACTER]
end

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

-- Cette méthode permet de donner la couleur d'un point d'apparition lorsqu'on colore le rig ou le HUD du joueur
-- qui l'occupe.
local function slotColor(slot: number): Color3
	local colors = GameConfig.PLAYER_COLORS
	local rgb = colors[(slot - 1) % #colors + 1]
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

-- Cette méthode permet de convertir une couleur des données (RVB 0-255) lorsqu'elle est appliquée au rig.
local function rgb(values: { number }): Color3
	return Color3.fromRGB(values[1], values[2], values[3])
end

-- Cette méthode permet de décrire le rig d'un personnage lorsqu'il va être chargé : R15 en blocs aux proportions
-- fixes, avec les accessoires, le pantalon et les couleurs de son apparence (les mêmes pour tous les joueurs).
local function buildDescription(appearance: CharacterTypes.Appearance): HumanoidDescription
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
local function dressRig(character: Model, appearance: CharacterTypes.Appearance, color: Color3)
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
local function placeOnSpawn(
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	spawn: Types.SpawnPoint,
	characterId: string
)
	local rootHeight = humanoid.HipHeight + root.Size.Y / 2
	local position = Vector3.new(spawn.x, spawn.y + rootHeight, GameConfig.PLANE_Z)
	character:PivotTo(CFrame.lookAt(position, position + Vector3.new(spawn.facing, 0, 0)))
	character:SetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE, rootHeight)
	character:SetAttribute(MovementConfig.SPAWN_ATTRIBUTE, Vector3.new(spawn.x, spawn.y, spawn.facing))
	character:SetAttribute(CombatConfig.CHARACTER_ATTRIBUTE, characterId)
end

-- Cette méthode permet de retirer un combattant du jeu lorsqu'il sort des limites ou meurt : il perd une vie, puis
-- après le délai prévu réapparaît invulnérable, ou perd son personnage s'il est éliminé (spectateur). Pendant ce
-- délai la caméra ne le cadre plus.
local function knockOut(player: Player, stage: Types.Stage)
	if respawning[player] then
		return
	end
	respawning[player] = true
	local character = player.Character
	if character then
		CollectionService:RemoveTag(character, GameConfig.FIGHTER_TAG)
	end
	local respawns = MatchService.knockOut(combatantId(player))
	task.delay(GameConfig.RESPAWN_DELAY, function()
		if player.Parent then
			if respawns then
				FighterSpawner.spawn(player, stage, true)
			elseif character and player.Character == character then
				player.Character = nil
				character:Destroy()
			end
		end
		-- Seulement après le chargement : tant qu'il dure, l'ancien personnage est encore hors limites et
		-- déclencherait une deuxième réapparition
		respawning[player] = nil
	end)
end

-- Cette méthode permet de charger le R15 en blocs habillé d'un joueur lorsque son personnage a une apparence ; nil si le
-- chargement échoue (le joueur part pendant qu'il dure).
local function loadBlockRig(
	player: Player,
	appearance: CharacterTypes.Appearance,
	color: Color3
): (Model?, Humanoid?, BasePart?)
	local ok = pcall(player.LoadCharacterWithHumanoidDescriptionAsync, player, buildDescription(appearance))
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not ok or not character or not humanoid or not root or not root:IsA("BasePart") then
		return nil
	end
	dressRig(character, appearance, color)
	return character, humanoid, root
end

-- Cette méthode permet de donner à un joueur son personnage en modèle 3D lorsqu'il en a un : le modèle devient son
-- Character, à la place de l'ancien, et le joueur en est propriétaire réseau comme d'un rig chargé par Roblox.
local function loadModelRig(
	player: Player,
	character: CharacterTypes.Character,
	model: CharacterTypes.Model3D,
	color: Color3
): (Model?, Humanoid?, BasePart?)
	local rig, humanoid, root = CharacterModel.build(character, model, color)
	-- Le joueur a pu partir pendant le chargement des maillages
	if not player.Parent then
		rig:Destroy()
		return nil
	end
	rig.Name = player.Name
	humanoid.DisplayName = player.DisplayName
	local previous = player.Character
	player.Character = rig
	rig.Parent = Workspace
	root:SetNetworkOwner(player)
	if previous then
		previous:Destroy()
	end
	return rig, humanoid, root
end

-- Cette méthode permet de charger le rig d'un joueur et de le placer sur son point d'apparition lorsqu'il
-- rejoint la partie ou réapparaît ; le tag Fighter, posé en dernier, donne la main à la simulation du client.
-- `shielded` : il est invulnérable un court instant (réapparition après une vie perdue).
function FighterSpawner.spawn(player: Player, stage: Types.Stage, shielded: boolean?)
	-- Un seul chargement à la fois par joueur : au démarrage du serveur, le même joueur peut arriver à la fois par
	-- PlayerAdded et par la boucle sur les joueurs déjà présents, et deux chargements simultanés prépareraient deux
	-- fois le même personnage
	if loading[player] then
		return
	end
	loading[player] = true
	local slot = slots[player] or claimSlot(player, stage)
	local played = characterFor(player)
	local character: Model?, humanoid: Humanoid?, root: BasePart?
	if played.model then
		character, humanoid, root = loadModelRig(player, played, played.model, slotColor(slot))
	elseif played.appearance then
		character, humanoid, root = loadBlockRig(player, played.appearance, slotColor(slot))
	end
	loading[player] = nil
	if not character or not humanoid or not root then
		return
	end
	-- Habillé avant la préparation : les pièces ajoutées passent aussi dans le groupe de collision des combattants
	prepareRig(character, humanoid, root)
	placeOnSpawn(character, humanoid, root, stage.spawnPoints[slot], played.id)
	-- Le serveur juge ses coups et sa boîte avec le personnage qui vient d'apparaître
	local fighter = fighters[player]
	if fighter then
		fighter.character = played
	end
	if shielded then
		CombatService.shield(character)
	end
	spawnedAt[player] = os.clock()
	CollectionService:AddTag(character, GameConfig.FIGHTER_TAG)

	humanoid.Died:Once(function()
		-- Un personnage remplacé (changement de personnage) ne coûte pas de vie
		if player.Character == character then
			knockOut(player, stage)
		end
	end)
end

-- Cette méthode permet de changer le personnage d'un joueur lorsqu'un outil de debug le demande : en jeu, il réapparaît
-- aussitôt sans perdre de vie ; en attente de réapparition ou éliminé, son choix vaudra à la prochaine apparition.
-- Retourne faux si un personnage est déjà en cours de chargement.
function FighterSpawner.setCharacter(player: Player, character: CharacterTypes.Character, stage: Types.Stage): boolean
	if loading[player] then
		return false
	end
	chosen[player] = character
	local model = player.Character
	if model and not respawning[player] and CollectionService:HasTag(model, GameConfig.FIGHTER_TAG) then
		-- Hors jeu le temps du chargement : l'ancien personnage peut sortir des limites sans coûter de vie
		CollectionService:RemoveTag(model, GameConfig.FIGHTER_TAG)
		CombatService.reset(combatantId(player), player)
		FighterSpawner.spawn(player, stage)
	end
	return true
end

-- Cette méthode permet de faire entrer un joueur dans la partie et dans le combat lorsqu'il rejoint le jeu, puis de
-- le faire apparaître. Déjà entré (arrivée signalée deux fois au démarrage du serveur), seule l'apparition est tentée.
local function addPlayer(player: Player, stage: Types.Stage)
	local id = combatantId(player)
	if not slots[player] then
		local slot = claimSlot(player, stage)
		MatchService.join(id, player.DisplayName, slotColor(slot), true)
		local fighter: CombatService.Combatant = {
			id = id,
			name = player.DisplayName,
			character = characterFor(player),
			model = function()
				return player.Character
			end,
			position = function()
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				local rootHeight = character and character:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
				if root and root:IsA("BasePart") and typeof(rootHeight) == "number" then
					return root.Position.X, root.Position.Y - rootHeight
				end
				return math.huge, math.huge
			end,
			launch = function(launch)
				CombatService.sendLaunch(player, launch)
			end,
			block = function(block)
				CombatService.sendBlock(player, block)
			end,
			grabbed = function(x, y, facing, limit)
				CombatService.sendHeld(player, x, y, facing, limit)
			end,
			release = function(vx, lag)
				CombatService.sendRelease(player, vx, lag)
			end,
			ledgeRefused = function(platform, side)
				CombatService.sendLedgeRefused(player, platform, side)
			end,
		}
		fighters[player] = fighter
		CombatService.register(fighter, player)
	end
	FighterSpawner.spawn(player, stage)
end

-- Cette méthode permet de retirer du jeu les combattants sortis des limites d'éjection lorsqu'une image serveur
-- passe. Seuls les personnages en jeu (tag Fighter) comptent, passé un court délai après l'apparition : Roblox
-- charge un personnage au-dessus des limites, et le client, qui en est propriétaire, renvoie encore cette position
-- quelques images après que le serveur l'a posé sur son point d'apparition. Cela ne doit pas coûter une vie.
local function checkBlastZone(stage: Types.Stage)
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local inPlay = character ~= nil
			and CollectionService:HasTag(character, GameConfig.FIGHTER_TAG)
			and now - (spawnedAt[player] or now) >= GameConfig.SPAWN_GRACE
		if root and root:IsA("BasePart") and inPlay and not respawning[player] then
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
-- le chargement automatique de Roblox est coupé, chaque personnage est placé sur un point du stage, et tous
-- réapparaissent quand une nouvelle partie commence.
function FighterSpawner.start(stage: Types.Stage)
	Players.CharacterAutoLoads = false
	registerCollisionGroup()
	CharacterModel.preload()

	Players.PlayerAdded:Connect(function(player)
		addPlayer(player, stage)
	end)
	Players.PlayerRemoving:Connect(function(player)
		local id = combatantId(player)
		slots[player] = nil
		respawning[player] = nil
		loading[player] = nil
		spawnedAt[player] = nil
		chosen[player] = nil
		fighters[player] = nil
		CombatService.unregister(id, player)
		MatchService.leave(id)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(addPlayer, player, stage)
	end

	MatchService.onRestart(function()
		for _, player in Players:GetPlayers() do
			task.spawn(FighterSpawner.spawn, player, stage)
		end
	end)

	RunService.Heartbeat:Connect(function()
		checkBlastZone(stage)
	end)
end

return FighterSpawner
