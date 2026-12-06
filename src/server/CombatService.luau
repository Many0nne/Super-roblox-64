-- Combat côté serveur : reçoit les coups annoncés par les clients, les valide (Shared.Combat.HitValidation), puis
-- calcule les dégâts et l'éjection, qu'il fait appliquer à la cible. Le serveur est la référence des pourcentages
-- et de l'éjection appliquée ; le déplacement reste simulé par chaque client (issue #7). Voir docs/combat.md.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CombatTuning = require(ReplicatedStorage.Shared.CombatTuning)
local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HitValidation = require(ReplicatedStorage.Shared.Combat.HitValidation)
local Knockback = require(ReplicatedStorage.Shared.Combat.Knockback)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local MatchService = require(script.Parent.MatchService)

local CombatService = {}

-- Combattant connu du combat. `model` : son modèle s'il est en jeu ; `position` : ses pieds vus par le serveur ;
-- `launch` : applique une éjection (envoi au client du joueur, ou simulation du serveur pour le mannequin), avec
-- une phrase qui dit quel coup pour la sonde.
export type Combatant = {
	id: string,
	name: string,
	character: CharacterTypes.Character,
	model: () -> Model?,
	position: () -> (number, number),
	launch: (Types.Launch, string) -> (),
}

-- Coup en cours ou dernier coup d'un joueur : emplacement, regard annoncé, heure de départ, arrêts sur image
-- accordés (ticks), cibles déjà touchées.
type Attack = {
	moveId: string,
	facing: number,
	startedAt: number,
	hitlag: number,
	struck: { [string]: boolean },
}

local combatants: { [string]: Combatant } = {}
local attacks: { [Player]: Attack } = {}
local playerIds: { [Player]: string } = {}
-- Numéro des annonces (coup, étourdissement) écrites sur les modèles : il change à chaque annonce
local stamp = 0

-- Cette méthode permet d'écrire une ligne dans la console du serveur lorsque la sonde de combat est active (debug
-- Studio) : coups validés et refusés.
local function probe(message: string)
	if RunService:IsStudio() and Workspace:GetAttribute(DebugConfig.COMBAT_PROBE_ATTRIBUTE) == true then
		print("[combat] " .. message)
	end
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant un coup ou un étourdissement lorsqu'il commence :
-- les autres clients jouent la pose correspondante.
local function announce(model: Model?, attribute: string, value: string | number)
	if model then
		stamp += 1
		model:SetAttribute(attribute, stamp .. ":" .. tostring(value))
	end
end

-- Cette méthode permet de savoir si un combattant peut donner ou recevoir un coup : en jeu (tag Fighter), encore
-- dans la partie ; retourne son modèle, ou nil.
local function modelInPlay(combatant: Combatant): Model?
	local model = combatant.model()
	if model and CollectionService:HasTag(model, GameConfig.FIGHTER_TAG) and MatchService.isActive(combatant.id) then
		return model
	end
	return nil
end

-- Cette méthode permet de retrouver le combattant auquel appartient un modèle lorsqu'un client désigne sa cible.
local function combatantOf(model: unknown): Combatant?
	if typeof(model) ~= "Instance" then
		return nil
	end
	for _, combatant in combatants do
		if combatant.model() == model then
			return combatant
		end
	end
	return nil
end

-- Cette méthode permet de traiter l'annonce d'un coup lorsqu'un client le lance : le coup doit exister dans son kit
-- et pouvoir s'enchaîner sur le précédent ; il est alors retenu avec son heure de départ et annoncé aux autres clients.
local function onStart(player: Player, attacker: Combatant, moveId: unknown, facing: unknown)
	local model = modelInPlay(attacker)
	if not model then
		return
	end
	local now = os.clock()
	local previous = attacks[player]
	local elapsed = if previous then (now - previous.startedAt) * MovementConfig.TICK_RATE else 0
	local ok, reason =
		HitValidation.checkStart(attacker.character.moves, moveId, if previous then previous.moveId else nil, elapsed)
	if not ok or (facing ~= 1 and facing ~= -1) then
		probe(string.format("coup refusé à %s : %s", attacker.name, reason or "regard invalide"))
		return
	end
	attacks[player] = {
		moveId = moveId :: string,
		facing = facing :: number,
		startedAt = now,
		hitlag = 0,
		struck = {},
	}
	announce(model, CombatConfig.MOVE_ATTRIBUTE, moveId :: string)
end

-- Cette méthode permet de traiter un coup porté lorsqu'un client le signale : fenêtre active, portée et état de
-- la cible sont contrôlés, puis le serveur ajoute les dégâts, calcule l'éjection et la fait appliquer à la cible.
local function onHit(player: Player, attacker: Combatant, targetModel: unknown, hitboxIndex: unknown)
	local attack = attacks[player]
	local target = combatantOf(targetModel)
	local attackerModel = modelInPlay(attacker)
	if not attack or not target or not attackerModel or target == attacker or not MatchService.isPlaying() then
		return
	end
	local model = modelInPlay(target)
	if not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) or attack.struck[target.id] then
		return
	end

	local move = attacker.character.moves[attack.moveId]
	local elapsed = (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE - attack.hitlag
	local attackerX, attackerY = attacker.position()
	local targetX, targetY = target.position()
	local ok, reason = HitValidation.checkHit(
		move,
		hitboxIndex,
		elapsed,
		attack.facing,
		attackerX,
		attackerY,
		targetX,
		targetY,
		target.character.hurtbox
	)
	if not ok then
		probe(string.format("%s de %s sur %s refusé : %s", move.label, attacker.name, target.name, reason or "?"))
		return
	end

	local hit = Moves.hitOf(move, move.hitboxes[hitboxIndex :: number])
	local before = MatchService.percent(target.id)
	local percent = Knockback.percentAfter(before, hit)
	local side = if targetX > attackerX then 1 elseif targetX < attackerX then -1 else attack.facing
	local launch =
		Knockback.launch(hit, percent, target.character.movement.weight, attack.facing, side, CombatTuning.current())
	attack.struck[target.id] = true
	attack.hitlag += launch.hitlag
	MatchService.setPercent(target.id, percent)
	announce(model, CombatConfig.STUN_ATTRIBUTE, launch.hitlag + launch.hitstun)
	local label = string.format("%s de %s sur %s à %d %%", move.label, attacker.name, target.name, before)
	probe(string.format("%s : %d %% -> %d %%, étourdi %d ticks", label, before, percent, launch.hitstun))
	target.launch(launch, label)
end

-- Cette méthode permet de déclarer un combattant lorsqu'il rejoint le jeu : il peut dès lors être touché, et s'il
-- est tenu par un joueur (`player`), porter des coups.
function CombatService.register(combatant: Combatant, player: Player?)
	combatants[combatant.id] = combatant
	if player then
		playerIds[player] = combatant.id
	end
end

-- Cette méthode permet de retirer un combattant du combat lorsqu'il quitte le jeu.
function CombatService.unregister(id: string, player: Player?)
	combatants[id] = nil
	if player then
		playerIds[player] = nil
		attacks[player] = nil
	end
end

-- Cette méthode permet de rendre un combattant invulnérable le temps prévu lorsqu'il réapparaît : un ForceField
-- visible, que la validation des coups et les clients reconnaissent.
function CombatService.shield(model: Model)
	local previous = model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME)
	if previous then
		previous:Destroy()
	end
	local shield = Instance.new("ForceField")
	shield.Name = CombatConfig.SPAWN_SHIELD_NAME
	shield.Parent = model
	task.delay(CombatConfig.RESPAWN_INVULNERABILITY, function()
		shield:Destroy()
	end)
end

-- Cette méthode permet d'envoyer une éjection au client d'un joueur lorsqu'un coup l'a touché : c'est sa
-- simulation qui l'applique.
function CombatService.sendLaunch(player: Player, launch: Types.Launch)
	local remote = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	remote:FireClient(player, CombatConfig.ACTION_LAUNCH, launch.vx, launch.vy, launch.hitstun, launch.hitlag)
end

-- Cette méthode permet d'ouvrir le combat lorsque le serveur démarre : elle crée le RemoteEvent et traite les
-- annonces des clients, dont chaque argument est contrôlé.
function CombatService.start()
	local remote = Instance.new("RemoteEvent")
	remote.Name = CombatConfig.REMOTE
	remote.OnServerEvent:Connect(function(player, action, first, second)
		local id = playerIds[player]
		local attacker = if id then combatants[id] else nil
		if not attacker then
			return
		end
		if action == CombatConfig.ACTION_START then
			onStart(player, attacker, first, second)
		elseif action == CombatConfig.ACTION_HIT then
			onHit(player, attacker, first, second)
		elseif action == CombatConfig.ACTION_END then
			local model = attacker.model()
			if model then
				model:SetAttribute(CombatConfig.MOVE_ATTRIBUTE, "")
			end
		end
	end)
	remote.Parent = ReplicatedStorage

	Players.PlayerRemoving:Connect(function(player)
		attacks[player] = nil
	end)
end

return CombatService
