-- Apparition des joueurs sur les points du stage, et réapparition après une sortie des limites ou une mort.
-- Tous les joueurs reçoivent le même rig R15 en blocs (pas leur avatar), habillé selon l'apparence de leur personnage ;
-- seul le haut du corps prend la couleur de leur point d'apparition.
-- Sortir des limites coûte une vie (Server.MatchService) : le joueur revient d'en haut, sur un socle (Server.RebirthService), ou
-- reste spectateur jusqu'à la partie suivante s'il n'a plus de vie. Le personnage de chacun vient de Server.CharacterService.
local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CharacterChoice = require(ReplicatedStorage.Shared.CharacterChoice)
local CharacterRegistry = require(ReplicatedStorage.Shared.CharacterRegistry)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Ledge = require(ReplicatedStorage.Shared.Combat.Ledge)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Rebirth = require(ReplicatedStorage.Shared.Combat.Rebirth)
local RebirthConfig = require(ReplicatedStorage.Shared.RebirthConfig)
local SelectionConfig = require(ReplicatedStorage.Shared.SelectionConfig)
local SpawnGate = require(ReplicatedStorage.Shared.SpawnGate)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local CharacterService = require(script.Parent.CharacterService)
local CombatService = require(script.Parent.CombatService)
local EffectsService = require(script.Parent.EffectsService)
local MatchService = require(script.Parent.MatchService)
local RebirthService = require(script.Parent.RebirthService)
local RigBuilder = require(script.Parent.RigBuilder)

local FighterSpawner = {}

-- Point d'apparition occupé par chaque joueur (index dans stage.spawnPoints)
local slots: { [Player]: number } = {}
-- Joueurs en attente de réapparition : ils ne sont plus cadrés ni contrôlés pour les limites
local respawning: { [Player]: boolean } = {}
-- Joueurs dont le personnage est en cours de chargement : un second appel pendant ce temps est ignoré
local loading: { [Player]: boolean } = {}
-- Heure (os.clock) de la dernière apparition de chaque joueur, et personnage que son client a annoncé piloter : d'ici là le
-- serveur le tient à son point d'apparition (Shared.SpawnGate)
local spawnedAt: { [Player]: number } = {}
local driven: { [Player]: Model } = {}
-- Joueurs dont le client s'est annoncé prêt à piloter
local ready: { [Player]: boolean } = {}
-- Regard de chaque joueur quand il a perdu sa dernière vie (il revient tourné pareil), et heure (os.clock) depuis laquelle il est
-- posé sur un bloc
local exitFacing: { [Player]: number } = {}
local groundedSince: { [Player]: number } = {}
-- Annonces d'apparition, dans les deux sens (GameConfig.DRIVEN_REMOTE)
local drivenRemote: RemoteEvent? = nil
-- Combattant de chaque joueur, déclaré au combat
local fighters: { [Player]: CombatService.Combatant } = {}

-- Cette méthode permet de donner l'identifiant de combattant d'un joueur lorsque la partie ou le combat le désigne.
local function combatantId(player: Player): string
	return CombatConfig.PLAYER_ID_PREFIX .. player.UserId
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

-- Cette méthode permet de donner le point d'apparition d'un joueur lorsqu'un autre combattant en cherche un libre ; nil s'il n'est pas
-- encore entré.
function FighterSpawner.slotOf(player: Player): number?
	return slots[player]
end

-- Cette méthode permet de donner la couleur d'un point d'apparition lorsqu'on colore le rig ou le HUD de celui
-- qui l'occupe.
function FighterSpawner.slotColor(slot: number): Color3
	local colors = GameConfig.PLAYER_COLORS
	local rgb = colors[(slot - 1) % #colors + 1]
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end
local slotColor = FighterSpawner.slotColor

-- Cette méthode permet de poser un personnage sur un point d'apparition (pieds sur le point, tourné dans le sens
-- prévu) lorsqu'il vient d'être chargé ; le point est aussi écrit en attribut, d'où le client démarre sa simulation. Il y
-- reste ancré jusqu'à ce que son client le pilote (onDriven) : propriétaire du personnage dès son chargement, un client lent
-- renvoyait pendant des secondes la position d'où Roblox le charge, au-dessus des limites.
local function placeOnSpawn(
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	spawn: Types.SpawnPoint,
	characterId: string
)
	local rootHeight = humanoid.HipHeight + root.Size.Y / 2
	local position = Vector3.new(spawn.x, spawn.y + rootHeight, GameConfig.PLANE_Z)
	root.Anchored = true
	character:PivotTo(CFrame.lookAt(position, position + Vector3.new(spawn.facing, 0, 0)))
	-- La chute commencée pendant le chargement ne doit pas reprendre une fois le personnage libéré
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	character:SetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE, rootHeight)
	character:SetAttribute(MovementConfig.SPAWN_ATTRIBUTE, Vector3.new(spawn.x, spawn.y, spawn.facing))
	character:SetAttribute(CombatConfig.CHARACTER_ATTRIBUTE, characterId)
end

-- Cette méthode permet de retirer un combattant du jeu lorsqu'il sort des limites ou meurt : il perd une vie, puis
-- après le délai prévu revient d'en haut sur un socle, ou perd son personnage s'il est éliminé (spectateur). Pendant ce
-- délai la caméra ne cadre plus que son point de sortie, un instant.
local function knockOut(player: Player, stage: Types.Stage)
	if respawning[player] then
		return
	end
	respawning[player] = true
	local character = player.Character
	if character then
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			character:SetAttribute(GameConfig.EXIT_ATTRIBUTE, Vector2.new(root.Position.X, root.Position.Y))
			exitFacing[player] = if root.CFrame.LookVector.X < 0 then -1 else 1
			EffectsService.knockOut(root.Position.X, root.Position.Y, slotColor(slots[player] or 1))
		end
		CollectionService:RemoveTag(character, GameConfig.FIGHTER_TAG)
	end
	groundedSince[player] = nil
	RebirthService.forget(combatantId(player))
	local respawns = MatchService.knockOut(combatantId(player))
	CombatService.startLife(combatantId(player))
	RebirthService.later(combatantId(player), function()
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

-- Cette méthode permet de charger le rig d'un joueur et de le placer sur son point d'apparition lorsqu'il
-- rejoint la partie ou réapparaît ; le tag Fighter, posé en dernier, donne la main à la simulation du client.
-- `reborn` : il revient après une vie perdue, sur un socle en haut des limites ; sinon il garde ce qui lui restait
-- d'invulnérabilité, sans rien y gagner.
function FighterSpawner.spawn(player: Player, stage: Types.Stage, reborn: boolean?)
	-- Un seul chargement à la fois par joueur : une partie peut être relancée pendant qu'il change de personnage, et deux
	-- chargements simultanés prépareraient deux fois le même personnage
	if loading[player] then
		return
	end
	loading[player] = true
	local slot = slots[player] or claimSlot(player, stage)
	local played = CharacterService.take(player)
	local appearance = played.appearance
	-- Le chargement échoue si le joueur part pendant qu'il dure
	local ok = pcall(player.LoadCharacterWithHumanoidDescriptionAsync, player, RigBuilder.description(appearance))
	loading[player] = nil
	if not player.Parent then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not ok or not character or not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	-- Habillé avant la préparation : les pièces ajoutées passent aussi dans le groupe de collision des combattants
	RigBuilder.dress(character, appearance, slotColor(slot))
	RigBuilder.prepare(character, humanoid, root)
	local id = combatantId(player)
	local spawn = stage.spawnPoints[slot]
	-- Une partie relancée pendant le chargement le fait commencer comme les autres
	if reborn and RebirthService.isReturning(id) then
		local x = RebirthService.begin(id, character, stage)
		spawn = { x = x, y = Rebirth.height(stage, 0), facing = exitFacing[player] or spawn.facing }
	elseif RebirthService.remaining(id) > 0 then
		CombatService.shield(character, RebirthService.remaining(id))
	end
	placeOnSpawn(character, humanoid, root, spawn, played.id)
	-- Le serveur juge ses coups et sa boîte avec le personnage qui vient d'apparaître
	local fighter = fighters[player]
	if fighter then
		CombatService.setCharacter(fighter, played)
	end
	character:SetAttribute(CombatConfig.COMBATANT_ATTRIBUTE, id)
	spawnedAt[player] = os.clock()
	driven[player] = nil
	groundedSince[player] = nil
	CollectionService:AddTag(character, GameConfig.FIGHTER_TAG)

	humanoid.Died:Once(function()
		-- Un personnage remplacé (changement de personnage) ne coûte pas de vie
		if player.Character == character then
			knockOut(player, stage)
		end
	end)
end

-- Cette méthode permet de savoir si le personnage d'un joueur est en jeu lorsqu'on contrôle les limites ou une demande : ni en
-- attente de réapparition, ni éliminé, ni en chargement. Retourne son modèle, ou nil.
local function modelInPlay(player: Player): Model?
	local model = player.Character
	if model and not respawning[player] and CollectionService:HasTag(model, GameConfig.FIGHTER_TAG) then
		return model
	end
	return nil
end

-- Cette méthode permet de donner la main à un client lorsqu'il annonce qu'il pilote son personnage : libéré, celui-ci lui
-- appartient et ses sorties des limites comptent. Une annonce répétée, ou pour un autre modèle que le sien en jeu, est ignorée.
local function onDriven(player: Player, model: unknown)
	local character = modelInPlay(player)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or model ~= character or driven[player] == character or not root or not root:IsA("BasePart") then
		return
	end
	driven[player] = character
	root.Anchored = false
	root:SetNetworkOwner(player)
	RebirthService.drive(combatantId(player))
end

-- Cette méthode permet de retirer son socle à un joueur lorsque son client annonce l'avoir quitté : seulement pour le modèle qu'il
-- pilote.
local function onLeft(player: Player, model: unknown)
	if model ~= nil and (driven[player] :: unknown) == model then
		RebirthService.leave(combatantId(player))
	end
end

-- Cette méthode permet de décrire la situation d'un joueur lorsqu'il demande un autre personnage (Shared.CharacterChoice). Un
-- personnage que son client ne pilote pas encore est en chargement : en changer sans fin repousserait la limite de temps.
local function situationOf(player: Player): CharacterChoice.Situation
	local id = combatantId(player)
	local now = os.clock()
	local model = modelInPlay(player)
	return {
		phase = MatchService.phase(),
		loading = loading[player] == true or (model ~= nil and driven[player] ~= model),
		inPlay = model ~= nil,
		sinceSpawn = now - (spawnedAt[player] or now),
		percent = MatchService.percent(id),
		engaged = CombatService.isEngaged(id),
		occupation = CombatService.occupation(id, player),
		grounded = now - (groundedSince[player] or now) >= SelectionConfig.GROUND_SETTLE,
	}
end

-- Cette méthode permet de faire réapparaître un joueur avec son nouveau personnage lorsque le changement est immédiat : ni vie
-- ni pourcentage ne changent. Prise, contre, coup et rebord en cours sont oubliés.
local function respawnAs(player: Player, stage: Types.Stage)
	local model = modelInPlay(player)
	if model and not loading[player] then
		-- Hors jeu le temps du chargement : l'ancien personnage peut sortir des limites sans coûter de vie
		CollectionService:RemoveTag(model, GameConfig.FIGHTER_TAG)
		-- Changer de personnage sur son socle, c'est le quitter
		RebirthService.leave(combatantId(player))
		CombatService.reset(combatantId(player), player)
		FighterSpawner.spawn(player, stage)
	end
end

-- Cette méthode permet de faire entrer un joueur dans la partie et dans le combat lorsqu'il rejoint le jeu, puis de
-- le faire apparaître. Déjà entré, seule l'apparition est tentée.
local function addPlayer(player: Player, stage: Types.Stage)
	local id = combatantId(player)
	if not slots[player] then
		local slot = claimSlot(player, stage)
		MatchService.join(id, player.DisplayName, slotColor(slot), true)
		local fighter: CombatService.Combatant = {
			id = id,
			name = player.DisplayName,
			-- Remplacé à chaque apparition par celui qui apparaît
			character = CharacterRegistry.find(GameConfig.DEFAULT_CHARACTER) :: CharacterTypes.Character,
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
			ping = function()
				return player:GetNetworkPing()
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
			countered = function(moveId, facing, damage, hitlag)
				CombatService.sendCounter(player, moveId, facing, damage, hitlag)
			end,
			rebound = function(opponent, rebound)
				CombatService.sendRebound(player, if opponent then opponent.model() else nil, rebound)
			end,
			objectCancelled = function(moveId, age)
				CombatService.sendObjectCancelled(player, moveId, age)
			end,
		}
		fighters[player] = fighter
		CombatService.register(fighter, player)
	end
	FighterSpawner.spawn(player, stage)
end

-- Cette méthode permet de savoir si l'appareil d'un joueur a fini de charger le jeu lorsqu'on veut l'y faire entrer. Le
-- transtypage couvre les définitions de types de tools/check.sh, qui ne connaissent pas encore Player.Presence.
local function isConnected(player: Player): boolean
	return (player :: any).Presence == (Enum :: any).PlayerPresence.Connected
end

-- Cette méthode permet de faire entrer un joueur dans la partie lorsque son client s'annonce prêt et que son appareil a fini de
-- charger le jeu (publicité de lancement comprise), dans n'importe quel ordre. Avant, il ne pourrait pas prendre la main : il
-- n'est pas dans la partie, personne ne l'attend et il n'a rien à y perdre.
local function admit(player: Player, stage: Types.Stage)
	if ready[player] and isConnected(player) and not fighters[player] then
		addPlayer(player, stage)
	end
end

-- Cette méthode permet de retirer du jeu les combattants sortis des limites d'éjection, ou que leur client n'a pas pris en
-- main à temps, lorsqu'une image serveur passe (Shared.SpawnGate). Seuls les personnages en jeu (tag Fighter) comptent.
local function checkBlastZone(stage: Types.Stage)
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local character = modelInPlay(player)
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local sinceSpawn = now - (spawnedAt[player] or now)
			-- Aux pieds, comme la simulation et le mannequin
			local feet = root.Position.Y
				- ((character :: Model):GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE) or 0)
			local id, x = combatantId(player), root.Position.X
			local acted = CombatService.actedSince(player, RebirthService.drivenAt(id))
			local onHalo, mustLeave = RebirthService.check(id, stage, x, feet, acted)
			if mustLeave and drivenRemote then
				drivenRemote:FireClient(player, character, RebirthConfig.LEFT)
			end
			local verdict = SpawnGate.judge(stage, x, feet, sinceSpawn, driven[player] == character, onHalo)
			if verdict == SpawnGate.Verdicts.Out or verdict == SpawnGate.Verdicts.Late then
				knockOut(player, stage)
			end
		end
	end
end

-- Cette méthode permet de suivre depuis quand chaque joueur est posé sur un bloc lorsqu'une image serveur passe : changer de
-- personnage tout de suite le demande.
local function trackGround(stage: Types.Stage)
	for player, fighter in fighters do
		local x, y = fighter.position()
		if modelInPlay(player) and Ledge.isGrounded(stage, x, y, fighter.character.movement) then
			groundedSince[player] = groundedSince[player] or os.clock()
		else
			groundedSince[player] = nil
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

	CharacterService.start({
		situation = situationOf,
		respawn = function(player)
			respawnAs(player, stage)
		end,
	})

	local remote = Instance.new("RemoteEvent")
	remote.Name = GameConfig.DRIVEN_REMOTE
	drivenRemote = remote
	remote.OnServerEvent:Connect(function(player: Player, model: unknown, event: unknown)
		if model == nil and player.Parent then
			ready[player] = true
			admit(player, stage)
		elseif event == RebirthConfig.LEFT then
			onLeft(player, model)
		else
			onDriven(player, model)
		end
	end)
	remote.Parent = ReplicatedStorage

	-- Cette méthode permet de suivre le chargement du jeu chez un joueur lorsqu'il arrive.
	local function watch(player: Player)
		(player :: any):GetPropertyChangedSignal("Presence"):Connect(function()
			admit(player, stage)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player)
		local id = combatantId(player)
		slots[player] = nil
		respawning[player] = nil
		loading[player] = nil
		spawnedAt[player] = nil
		driven[player] = nil
		ready[player] = nil
		exitFacing[player] = nil
		groundedSince[player] = nil
		fighters[player] = nil
		RebirthService.forget(id)
		CharacterService.forget(player)
		CombatService.unregister(id, player)
		MatchService.leave(id)
	end)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	MatchService.onRestart(function()
		-- Pas ceux qui chargent encore le jeu : ils entreront une fois prêts (admit)
		for player in fighters do
			CombatService.startLife(combatantId(player))
			RebirthService.forget(combatantId(player))
			-- Son retour prévu est oublié avec lui : il ne le rend plus au jeu
			respawning[player] = nil
			task.spawn(FighterSpawner.spawn, player, stage)
		end
	end)

	RunService.Heartbeat:Connect(function()
		checkBlastZone(stage)
		trackGround(stage)
	end)
end

return FighterSpawner
