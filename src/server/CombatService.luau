-- Combat côté serveur : reçoit les coups et les boucliers annoncés par les clients, les valide
-- (Shared.Combat.HitValidation), puis calcule les dégâts et l'éjection, ou le coup bloqué, qu'il fait appliquer à
-- la cible. Le serveur est la référence des pourcentages, de la réserve des boucliers et de l'éjection appliquée ;
-- le déplacement reste simulé par chaque client (issue #7). Voir docs/combat.md.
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
local Shield = require(ReplicatedStorage.Shared.Combat.Shield)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local MatchService = require(script.Parent.MatchService)

local CombatService = {}

-- Combattant connu du combat. `model` : son modèle s'il est en jeu ; `position` : ses pieds vus par le serveur ;
-- `launch` : applique une éjection (envoi au client du joueur, ou simulation du serveur pour le mannequin), avec
-- une phrase qui dit quel coup pour la sonde ; `block` : applique un coup bloqué par son bouclier ; `guard` (combattant
-- simulé par le serveur) : son bouclier est-il levé, et sa réserve. Sans `guard`, le serveur suit le bouclier
-- d'après les annonces du client.
export type Combatant = {
	id: string,
	name: string,
	character: CharacterTypes.Character,
	model: () -> Model?,
	position: () -> (number, number),
	launch: (Types.Launch, string) -> (),
	block: (Types.Block) -> (),
	guard: (() -> (boolean, number))?,
}

-- Coup en cours ou dernier coup d'un joueur : emplacement, regard annoncé, heure de départ, arrêts sur image
-- accordés (ticks), cibles déjà touchées, et charge retenue d'un smash (nil tant qu'elle n'est pas annoncée).
type Attack = {
	moveId: string,
	facing: number,
	startedAt: number,
	hitlag: number,
	struck: { [string]: boolean },
	charge: number?,
}

local combatants: { [string]: Combatant } = {}
local attacks: { [Player]: Attack } = {}
-- Bouclier de chaque combattant tenu par un client, vu par le serveur, et le modèle auquel il se rapporte (un
-- nouveau personnage repart d'une réserve pleine)
local guards: { [string]: { guard: Shield.Guard, model: Model? } } = {}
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

-- Cette méthode permet de donner l'heure du serveur en ticks lorsqu'on fait avancer une réserve de bouclier.
local function nowTicks(): number
	return os.clock() * MovementConfig.TICK_RATE
end

-- Cette méthode permet de lire la réserve de bouclier d'un combattant tenu par un client, avancée à maintenant,
-- lorsqu'une annonce ou un coup le concerne ; elle repart pleine pour un nouveau personnage.
local function guardOf(combatant: Combatant, tuning: Types.Tuning): Shield.Guard
	local model = combatant.model()
	local entry = guards[combatant.id]
	local now = nowTicks()
	if not entry or entry.model ~= model then
		entry = { guard = Shield.newGuard(tuning.shield, now), model = model }
		guards[combatant.id] = entry
	end
	entry.guard = Shield.advance(entry.guard, now, tuning.shield)
	return entry.guard
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant l'état de son bouclier lorsqu'il change : levé
-- (avec la réserve), cassé (avec la durée de l'étourdissement), ou baissé (nil). Les autres clients dessinent la
-- bulle et jouent la pose.
function CombatService.announceShield(model: Model?, kind: string?, value: number?)
	if not model then
		return
	end
	if kind then
		stamp += 1
		model:SetAttribute(ShieldConfig.ATTRIBUTE, string.format("%d:%s:%.2f", stamp, kind, value or 0))
	else
		model:SetAttribute(ShieldConfig.ATTRIBUTE, "")
	end
end

-- Cette méthode permet de traiter l'annonce d'un bouclier lorsqu'un client le lève, le baisse ou le casse : levé,
-- il doit avoir de quoi l'être (HitValidation.checkShield) ; un bouclier refusé reste baissé pour le serveur, et
-- les coups qui le visent touchent. Baissé ou cassé, rien à contrôler : c'est au détriment du client.
local function onShield(player: Player, defender: Combatant, kind: unknown)
	local model = modelInPlay(defender)
	if not model then
		return
	end
	local tuning = CombatTuning.current()
	local guard = guardOf(defender, tuning)
	local now = guard.at
	if kind == CombatConfig.SHIELD_UP then
		local attack = attacks[player]
		local elapsed = if attack then (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE else 0
		local ok, reason = HitValidation.checkShield(
			guard,
			now,
			defender.character.moves,
			if attack then attack.moveId else nil,
			elapsed,
			if attack then attack.charge else nil
		)
		if not ok then
			probe(string.format("bouclier refusé à %s : %s", defender.name, reason or "?"))
			return
		end
		guard.up = true
		CombatService.announceShield(model, ShieldConfig.KIND_UP, guard.reserve)
	elseif kind == CombatConfig.SHIELD_DOWN then
		-- Déjà baissé pour le serveur (bouclier refusé, ou cassé par un coup) : rien à annoncer
		if guard.up then
			guard.up = false
			CombatService.announceShield(model, nil)
		end
	elseif kind == CombatConfig.SHIELD_BREAK and now >= guard.brokenUntil then
		local stats = tuning.shield
		guard.up = false
		guard.reserve = 0
		guard.brokenUntil = now + stats.breakStun
		CombatService.announceShield(model, ShieldConfig.KIND_BREAK, stats.breakStun)
	end
end

-- Cette méthode permet de traiter l'annonce d'un coup lorsqu'un client le lance : le coup doit exister dans son kit
-- et pouvoir s'enchaîner sur le précédent ; il est alors retenu avec son heure de départ et annoncé aux autres
-- clients (un smash, comme « en charge » jusqu'à l'annonce de sa charge).
local function onStart(player: Player, attacker: Combatant, moveId: unknown, facing: unknown)
	local model = modelInPlay(attacker)
	if not model then
		return
	end
	local now = os.clock()
	local previous = attacks[player]
	local elapsed = if previous then (now - previous.startedAt) * MovementConfig.TICK_RATE else 0
	local ok, reason = HitValidation.checkStart(
		attacker.character.moves,
		moveId,
		if previous then previous.moveId else nil,
		elapsed,
		if previous then previous.charge else nil,
		if previous then next(previous.struck) ~= nil else nil
	)
	if not ok or (facing ~= 1 and facing ~= -1) then
		probe(string.format("coup refusé à %s : %s", attacker.name, reason or "regard invalide"))
		return
	end
	-- Un coup lancé baisse le bouclier : un client ne peut pas attaquer derrière lui
	local entry = guards[attacker.id]
	if entry and entry.guard.up then
		guardOf(attacker, CombatTuning.current()).up = false
		CombatService.announceShield(model, nil)
	end
	attacks[player] = {
		moveId = moveId :: string,
		facing = facing :: number,
		startedAt = now,
		hitlag = 0,
		struck = {},
		charge = nil,
	}
	local move = attacker.character.moves[moveId :: string]
	announce(
		model,
		CombatConfig.MOVE_ATTRIBUTE,
		if move.chargeable then moveId :: string .. ":" .. CombatConfig.MOVE_CHARGE_SUFFIX else moveId :: string
	)
end

-- Cette méthode permet de traiter la fin de la charge d'un smash lorsqu'un client l'annonce : le serveur retient la
-- charge que la durée qu'il a mesurée rend possible (HitValidation.checkCharge), qui fixera les dégâts et la
-- fenêtre des coups portés, puis annonce aux autres clients que le coup part.
local function onCharge(player: Player, attacker: Combatant, announced: unknown)
	local attack = attacks[player]
	local model = modelInPlay(attacker)
	if not attack or not model then
		return
	end
	local move = attacker.character.moves[attack.moveId]
	local measured = (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE
	local ok, charge, reason = HitValidation.checkCharge(move, announced, measured, attack.charge ~= nil)
	if not ok then
		probe(string.format("charge refusée à %s : %s", attacker.name, reason or "?"))
		return
	end
	attack.charge = charge
	probe(
		string.format(
			"charge de %s pour %s : %d ticks (annoncé %s, mesuré %.1f)%s",
			attacker.name,
			move.label,
			charge,
			tostring(announced),
			measured,
			if reason then ", " .. reason else ""
		)
	)
	announce(model, CombatConfig.MOVE_ATTRIBUTE, attack.moveId)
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
		target.character.hurtbox,
		attack.charge
	)
	if not ok then
		probe(string.format("%s de %s sur %s refusé : %s", move.label, attacker.name, target.name, reason or "?"))
		return
	end

	local hit = Moves.chargedHit(Moves.hitOf(move, move.hitboxes[hitboxIndex :: number]), attack.charge)
	local tuning = CombatTuning.current()
	local side = if targetX > attackerX then 1 elseif targetX < attackerX then -1 else attack.facing
	attack.struck[target.id] = true

	-- Bouclier levé : le coup est bloqué, ni dégâts ni éjection
	local guard = if target.guard then nil else guardOf(target, tuning)
	local shielding, reserve
	if target.guard then
		shielding, reserve = target.guard()
	else
		shielding, reserve = (guard :: Shield.Guard).up, (guard :: Shield.Guard).reserve
	end
	if shielding then
		local block = Shield.block(hit, reserve, side, tuning)
		attack.hitlag += block.hitlag
		if guard then
			guard.reserve = block.shield
			if block.broken then
				guard.up = false
				guard.brokenUntil = guard.at + block.hitlag + block.stun
			end
		end
		if block.broken then
			CombatService.announceShield(model, ShieldConfig.KIND_BREAK, block.stun)
		else
			CombatService.announceShield(model, ShieldConfig.KIND_UP, block.shield)
		end
		probe(
			string.format(
				"%s de %s bloqué par %s : réserve %.1f -> %.1f%s",
				move.label,
				attacker.name,
				target.name,
				reserve,
				block.shield,
				if block.broken then ", bouclier cassé" else string.format(", figé %d ticks", block.stun)
			)
		)
		target.block(block)
		return
	end

	local before = MatchService.percent(target.id)
	local percent = Knockback.percentAfter(before, hit)
	local launch = Knockback.launch(hit, percent, target.character.movement.weight, attack.facing, side, tuning)
	attack.hitlag += launch.hitlag
	if guard then
		guard.stunnedUntil = guard.at + launch.hitlag + launch.hitstun
		-- Touché pendant l'étourdissement d'une casse : il en sort avec la part de réserve rendue
		if guard.brokenUntil > guard.at then
			guard.brokenUntil = guard.at
			guard.reserve = tuning.shield.max * tuning.shield.breakRefill
		end
	end
	MatchService.setPercent(target.id, percent)
	announce(model, CombatConfig.STUN_ATTRIBUTE, launch.hitlag + launch.hitstun)
	local label = string.format("%s de %s sur %s à %d %%", move.label, attacker.name, target.name, before)
	if attack.charge then
		label ..= string.format(" (charge %d ticks, dégâts %.1f)", attack.charge, hit.damage)
	end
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
	guards[id] = nil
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

-- Cette méthode permet d'envoyer un coup bloqué au client d'un joueur lorsque son bouclier l'a encaissé : c'est sa
-- simulation qui l'applique.
function CombatService.sendBlock(player: Player, block: Types.Block)
	local remote = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	remote:FireClient(player, CombatConfig.ACTION_BLOCK, block.vx, block.stun, block.hitlag, block.shield, block.broken)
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
		elseif action == CombatConfig.ACTION_CHARGE then
			onCharge(player, attacker, first)
		elseif action == CombatConfig.ACTION_SHIELD then
			onShield(player, attacker, first)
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
