-- Combat côté serveur : reçoit les coups, les boucliers, les saisies et les esquives annoncés par les clients, les
-- valide (Shared.Combat.HitValidation), puis calcule les dégâts et l'éjection, ou le coup bloqué, qu'il fait
-- appliquer à la cible. Il arbitre aussi les prises (Shared.Combat.Defense) : saisie acceptée, durée du maintien,
-- matraquage, petits coups, projection, libération, y compris quand un tiers frappe l'un des deux. Il tient aussi
-- les rebords (issue #22) : un seul combattant par rebord (tant qu'il est tenu, un autre ne peut pas s'y accrocher),
-- intangibilité de l'accroche et des façons de le quitter. Spéciaux (issue #29) : il retient les objets lancés (le
-- trajet de chacun, rejoué pour juger un coup annoncé par le lanceur), la fenêtre de chaque contre, et applique
-- lui-même la riposte d'un contre qui prend un coup. Le serveur est la référence des pourcentages, de la réserve des boucliers, des prises,
-- des fenêtres intangibles et de l'éjection appliquée ; le déplacement reste simulé par chaque client (issue #7).
-- Voir docs/combat.md.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CombatTuning = require(ReplicatedStorage.Shared.CombatTuning)
local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)
local Defense = require(ReplicatedStorage.Shared.Combat.Defense)
local DefenseConfig = require(ReplicatedStorage.Shared.DefenseConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HitValidation = require(ReplicatedStorage.Shared.Combat.HitValidation)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Knockback = require(ReplicatedStorage.Shared.Combat.Knockback)
local Ledge = require(ReplicatedStorage.Shared.Combat.Ledge)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Projectile = require(ReplicatedStorage.Shared.Combat.Projectile)
local Shield = require(ReplicatedStorage.Shared.Combat.Shield)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local Special = require(ReplicatedStorage.Shared.Combat.Special)
local SpecialConfig = require(ReplicatedStorage.Shared.SpecialConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local MatchService = require(script.Parent.MatchService)

local CombatService = {}

-- Combattant connu du combat. `model` : son modèle s'il est en jeu ; `position` : ses pieds vus par le serveur ;
-- `launch` : applique une éjection (envoi au client du joueur, ou simulation du serveur pour le mannequin), avec
-- une phrase qui dit quel coup pour la sonde ; `block` : applique un coup bloqué par son bouclier ; `grabbed` : le
-- fait tenir (pieds en x, y, regard, durée maximale en ticks) ; `release` : finit sa prise sans projection
-- (poussée en studs/s, ticks sans contrôle) ; `ledgeRefused` : lui fait lâcher le rebord (bloc, côté) auquel il
-- s'est accroché alors qu'un autre le tenait déjà ; `countered` : son contre a pris un coup, il riposte tourné vers
-- l'attaquant (regard). `guard` (combattant simulé par le serveur) : son bouclier est-il levé, et sa réserve ; `intangible`
-- (idem) : est-il intangible ; `countering` (idem) : est-il dans la fenêtre de son contre. Sans eux, le serveur suit
-- bouclier, esquives, rebord et contre d'après les annonces du client.
export type Combatant = {
	id: string,
	name: string,
	character: CharacterTypes.Character,
	model: () -> Model?,
	position: () -> (number, number),
	launch: (Types.Launch, string) -> (),
	block: (Types.Block) -> (),
	grabbed: (number, number, number, number) -> (),
	release: (number, number) -> (),
	ledgeRefused: (number, number) -> (),
	countered: (number) -> (),
	guard: (() -> (boolean, number))?,
	intangible: (() -> boolean)?,
	countering: (() -> boolean)?,
}

-- Coup en cours ou dernier coup d'un joueur : emplacement, regard annoncé, heure de départ, arrêts sur image
-- accordés (ticks), cibles déjà touchées (et par quels groupes de zones : coups multiples), et charge retenue d'un
-- smash (nil tant qu'elle n'est pas annoncée).
type Attack = {
	moveId: string,
	facing: number,
	startedAt: number,
	hitlag: number,
	struck: { [string]: { [number]: boolean } },
	charge: number?,
}

-- Objet lancé par un combattant, vu par le serveur (issue #29) : heure de son départ (ticks), pieds du lanceur au
-- départ du coup et son regard, définition ; `consumed` : il a déjà touché.
type ThrownObject = {
	spawnAt: number,
	x: number,
	y: number,
	facing: number,
	def: Types.ProjectileDef,
	consumed: boolean,
}

-- Riposte d'un contre en attente (issue #29) : heure où elle frappe (ticks), cible (celui dont le coup a été contré),
-- ce qu'elle inflige, regard du contreur, contre (zone de la riposte) et nom du coup pour la sonde.
type PendingRiposte = {
	at: number,
	targetId: string,
	hit: Types.Hit,
	facing: number,
	counter: Types.Counter,
	label: string,
}

local combatants: { [string]: Combatant } = {}
local attacks: { [Player]: Attack } = {}
-- Bouclier de chaque combattant tenu par un client, vu par le serveur, et le modèle auquel il se rapporte (un
-- nouveau personnage repart d'une réserve pleine)
local guards: { [string]: { guard: Shield.Guard, model: Model? } } = {}
local playerIds: { [Player]: string } = {}
-- Prises en cours, par teneur, et teneur de chaque combattant tenu
local holds: { [string]: Defense.Hold } = {}
local heldBy: { [string]: string } = {}
-- Dernière fenêtre intangible acceptée (roulade, esquive aérienne) et heure de la dernière esquive aérienne (ticks)
-- de chaque combattant tenu par un client
local dodges: { [string]: HitValidation.Window } = {}
local lastAirDodge: { [string]: number } = {}
-- Rebords (issue #22) : occupant de chaque rebord (Ledge.key), rebord tenu par chaque combattant, accroches depuis
-- son dernier passage au sol ou dernier coup reçu (vu par le serveur), fenêtre intangible de l'accroche ou de la
-- façon de le quitter, et heure (ticks) de la dernière attaque de remontée annoncée
local ledgeOccupants: { [string]: string } = {}
local ledgeHeld: { [string]: string } = {}
local ledgeGrabs: { [string]: number } = {}
local ledgeWindows: { [string]: HitValidation.Window } = {}
local ledgeAttackAt: { [string]: number } = {}
-- Spéciaux (issue #29) : objets lancés par chaque combattant, fenêtre du contre de chaque combattant tenu par un
-- client (heures en ticks), ripostes en attente par contreur
local thrown: { [string]: { ThrownObject } } = {}
local counterWindows: { [string]: HitValidation.Window } = {}
local ripostes: { [string]: PendingRiposte } = {}
local currentStage: StageTypes.Stage? = nil
-- Numéro des annonces (coup, étourdissement) écrites sur les modèles : il change à chaque annonce
local stamp = 0
local remote: RemoteEvent? = nil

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

-- Cette méthode permet de savoir si un combattant est intangible maintenant (`now`, ticks) lorsqu'un coup ou une
-- saisie le vise : d'après sa simulation s'il est simulé par le serveur, sinon d'après sa dernière esquive acceptée.
local function isIntangible(combatant: Combatant, now: number): boolean
	if combatant.intangible then
		return combatant.intangible()
	end
	return HitValidation.isIntangible(dodges[combatant.id], now)
		or HitValidation.isIntangible(ledgeWindows[combatant.id], now)
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant ce qu'il fait au rebord lorsqu'il s'y accroche ou le
-- quitte : la sorte (LedgeConfig.Kinds), ses ticks intangibles et le rebord (Ledge.key), ou rien (nil). Les autres
-- clients jouent la pose, ne visent pas un combattant intangible et ne s'accrochent pas à un rebord tenu.
local function announceLedge(model: Model?, kind: string?, ticks: number?, key: string?)
	if not model then
		return
	end
	if kind then
		stamp += 1
		model:SetAttribute(LedgeConfig.ATTRIBUTE, string.format("%d:%s:%d:%s", stamp, kind, ticks or 0, key or ""))
	else
		model:SetAttribute(LedgeConfig.ATTRIBUTE, "")
	end
end

-- Cette méthode permet de libérer le rebord tenu par un combattant lorsqu'il le quitte, en est éjecté, est touché ou
-- sort du jeu : le rebord redevient libre (s'il l'occupait encore) et son intangibilité d'accroche est oubliée.
local function releaseLedge(id: string)
	local key = ledgeHeld[id]
	if key and ledgeOccupants[key] == id then
		ledgeOccupants[key] = nil
	end
	ledgeHeld[id] = nil
	ledgeWindows[id] = nil
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant sa part dans une prise lorsqu'elle commence ou
-- finit : il tient, il est tenu, ou rien (nil). Les autres clients jouent la pose.
local function announceGrab(model: Model?, kind: string?)
	if not model then
		return
	end
	if kind then
		stamp += 1
		model:SetAttribute(DefenseConfig.GRAB_ATTRIBUTE, stamp .. ":" .. kind)
	else
		model:SetAttribute(DefenseConfig.GRAB_ATTRIBUTE, "")
	end
end

-- Cette méthode permet de finir une prise lorsqu'elle s'arrête (projection, maintien écoulé, tiers, sortie du
-- jeu) : elle est oubliée, les annonces effacées, et chacun des deux reçoit sa libération s'il en faut une
-- (`holderRelease`, `targetRelease` : poussée et ticks sans contrôle ; nil : rien à envoyer).
local function endHold(hold: Defense.Hold, holderRelease: { number }?, targetRelease: { number }?)
	holds[hold.holderId] = nil
	heldBy[hold.targetId] = nil
	local holder, target = combatants[hold.holderId], combatants[hold.targetId]
	if holder then
		announceGrab(holder.model(), nil)
		if holderRelease then
			holder.release(holderRelease[1], holderRelease[2])
		end
	end
	if target then
		announceGrab(target.model(), nil)
		if targetRelease then
			target.release(targetRelease[1], targetRelease[2])
		end
	end
end

-- Cette méthode permet de lâcher une prise sans projection lorsqu'elle se termine d'elle-même ou que l'un sort du
-- jeu : les deux s'écartent (le teneur recule, la cible part devant lui) et restent un instant sans contrôle.
local function releaseHold(hold: Defense.Hold, reason: string)
	local stats = CombatTuning.current().grab
	local push = stats.releaseSpeed * hold.facing
	probe(string.format("prise de %s sur %s finie : %s", hold.holderId, hold.targetId, reason))
	endHold(hold, { -push, stats.releaseLag }, { push, stats.releaseLag })
end

-- Cette méthode permet de mettre fin à la prise d'un combattant touché par un coup lorsque le serveur applique ce
-- coup : touché, le tenu est libéré par l'éjection et son teneur reprend la main aussitôt ; touché, le teneur
-- lâche sa cible, qui s'écarte comme à une libération.
local function breakHoldOnHit(id: string)
	local holderId = heldBy[id]
	local held = if holderId then holds[holderId] else nil
	if held then
		probe(string.format("prise de %s libérée : %s touché", held.holderId, id))
		endHold(held, { 0, 0 }, nil)
	end
	local holding = holds[id]
	if holding then
		local stats = CombatTuning.current().grab
		probe(string.format("prise de %s libérée : teneur touché", id))
		endHold(holding, nil, { stats.releaseSpeed * holding.facing, stats.releaseLag })
	end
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
	if kind == CombatConfig.SHIELD_UP and (holds[defender.id] or heldBy[defender.id]) then
		probe(string.format("bouclier refusé à %s : %s", defender.name, HitValidation.Reasons.Holding))
		return
	elseif kind == CombatConfig.SHIELD_UP then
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

-- Cette méthode permet de faire le tri dans les objets lancés par un combattant lorsqu'il en lance un, en touche un
-- ou commence autre chose : ceux qui ont déjà touché ou dont la durée de vie est passée sont oubliés, et avec
-- `dropPending` ceux qui ne sont pas encore partis (le coup qui devait les lancer a été remplacé ou interrompu).
local function pruneThrown(id: string, now: number, dropPending: boolean)
	local list = thrown[id]
	if not list then
		return
	end
	local kept: { ThrownObject } = {}
	for _, object in list do
		local age = now - object.spawnAt
		local expired = age > object.def.lifetime + CombatConfig.WINDOW_TOLERANCE_TICKS
		if not object.consumed and not expired and not (dropPending and age < 0) then
			table.insert(kept, object)
		end
	end
	if #kept > 0 then
		thrown[id] = kept
	else
		thrown[id] = nil
	end
end

-- Cette méthode permet de retenir ce qu'un spécial accepté met en route lorsque le serveur reçoit son départ (issue
-- #29) : l'objet qu'il lancera (heure de départ, pieds et regard du lanceur), ou la fenêtre de son contre. Tout autre
-- coup ferme le contre en cours et oublie un objet qui n'est pas encore parti.
local function startSpecial(attacker: Combatant, move: Types.Move, facing: number, tuning: Types.Tuning)
	local start = nowTicks()
	pruneThrown(attacker.id, start, true)
	local def = move.projectile
	if def then
		local x, y = attacker.position()
		local list: { ThrownObject } = thrown[attacker.id] or {}
		table.insert(list, {
			spawnAt = start + def.spawnTick - 1,
			x = x,
			y = y,
			facing = facing,
			def = def,
			consumed = false,
		})
		thrown[attacker.id] = list
	end
	if move.counter then
		local from, to = Special.counterWindow(move, tuning.special)
		counterWindows[attacker.id] =
			{ from = start + from - 1, to = start + to + SpecialConfig.COUNTER_TOLERANCE_TICKS }
	else
		counterWindows[attacker.id] = nil
	end
end

-- Cette méthode permet d'annoncer sur le modèle d'un combattant simulé par le serveur (mannequin) le coup qu'il
-- lance, comme le serveur le fait pour un joueur : les autres clients jouent la pose et les effets.
function CombatService.announceMove(model: Model?, slot: string)
	announce(model, CombatConfig.MOVE_ATTRIBUTE, slot)
end

-- Cette méthode permet de traiter l'annonce d'un coup lorsqu'un client le lance : le coup doit exister dans son kit
-- et pouvoir s'enchaîner sur le précédent ; il est alors retenu avec son heure de départ et annoncé aux autres
-- clients (un smash, comme « en charge » jusqu'à l'annonce de sa charge). Un spécial retient en plus son objet ou
-- son contre.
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
	-- Prises : le teneur ne peut que projeter, le tenu rien du tout, une projection demande une prise ; roulade :
	-- depuis le bouclier levé seulement. Une saisie réussie s'arrête dès qu'elle attrape : c'est la prise en cours,
	-- pas la durée de la saisie, qui autorise la projection
	local hold = holds[attacker.id]
	local isThrow = typeof(moveId) == "string" and Moves.THROWS[moveId] == true
	local entry = guards[attacker.id]
	local Reasons = HitValidation.Reasons
	if not ok and reason == Reasons.TooEarly and hold and isThrow and not hold.throwAt then
		ok, reason = true, nil
	end
	if ok and (facing ~= 1 and facing ~= -1) then
		ok, reason = false, "regard invalide"
	end
	if ok and heldBy[attacker.id] then
		ok, reason = false, Reasons.Held
	elseif ok and hold and (not isThrow or hold.throwAt) then
		ok, reason = false, Reasons.Holding
	elseif ok and isThrow and not hold then
		ok, reason = false, Reasons.NoHold
	elseif ok and moveId == Moves.Slots.DodgeRoll and not (entry and guardOf(attacker, CombatTuning.current()).up) then
		ok, reason = false, Reasons.RollWithoutShield
	elseif ok and moveId == Moves.Slots.LedgeAttack then
		-- L'attaque de remontée suit une remontée annoncée depuis le rebord, au bout de sa durée
		local at = ledgeAttackAt[attacker.id]
		local limit = CombatTuning.current().ledge.attackClimbTicks + LedgeConfig.ATTACK_TOLERANCE_TICKS
		if not at or nowTicks() - at > limit then
			ok, reason = false, Reasons.LedgeAttackOffLedge
		end
		ledgeAttackAt[attacker.id] = nil
	end
	if not ok then
		probe(string.format("coup refusé à %s : %s", attacker.name, reason or "?"))
		return
	end
	local tuning = CombatTuning.current()
	-- Un coup lancé baisse le bouclier : un client ne peut pas attaquer derrière lui
	if entry and entry.guard.up then
		guardOf(attacker, tuning).up = false
		CombatService.announceShield(model, nil)
	end
	local move = attacker.character.moves[moveId :: string]
	if hold and isThrow then
		-- La projection part quand sa préparation est écoulée, vue par le serveur (Heartbeat)
		hold.throwSlot = moveId :: string
		hold.throwAt = nowTicks() + move.startup
	elseif moveId == Moves.Slots.DodgeRoll then
		dodges[attacker.id] = HitValidation.dodgeWindow(nowTicks(), move, tuning.dodge)
	end
	startSpecial(attacker, move, facing :: number, tuning)
	attacks[player] = {
		moveId = moveId :: string,
		facing = facing :: number,
		startedAt = now,
		hitlag = 0,
		struck = {},
		charge = nil,
	}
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

-- Cette méthode permet de savoir si un combattant est dans la fenêtre de son contre lorsqu'un coup l'atteint (issue
-- #29) : d'après sa simulation s'il est simulé par le serveur, sinon d'après le départ de son contre annoncé.
local function isCountering(combatant: Combatant, now: number): boolean
	if combatant.countering then
		return combatant.countering()
	end
	return HitValidation.isIntangible(counterWindows[combatant.id], now)
end

-- Cette méthode permet de trouver le coup de contre d'un personnage lorsque son contre prend un coup ; nil s'il n'en
-- a pas.
local function counterMoveOf(character: CharacterTypes.Character): Types.Move?
	for _, slot in Moves.ORDER do
		local move = character.moves[slot]
		if move and move.counter then
			return move
		end
	end
	return nil
end

-- Cette méthode permet de déclencher le contre d'un combattant lorsqu'un coup (`hit`) de `attacker` l'atteint dans
-- sa fenêtre : le coup ne fait rien, le contreur se tourne vers l'attaquant et riposte (intangible jusqu'à la fin de
-- sa fenêtre active) ; la riposte frappe `counter.startup` ticks plus tard, si l'attaquant est encore à portée.
local function triggerCounter(counterer: Combatant, attacker: Combatant, hit: Types.Hit): boolean
	local move = counterMoveOf(counterer.character)
	local counter = move and move.counter
	if not move or not counter then
		return false
	end
	local now = nowTicks()
	local countererX = counterer.position()
	local attackerX = attacker.position()
	local facing = if attackerX >= countererX then 1 else -1
	local riposte = Special.riposteHit(counter, hit.damage)
	counterWindows[counterer.id] = nil
	dodges[counterer.id] = { from = now, to = now + counter.startup + counter.active }
	ripostes[counterer.id] = {
		at = now + counter.startup,
		targetId = attacker.id,
		hit = riposte,
		facing = facing,
		counter = counter,
		label = move.label,
	}
	announce(counterer.model(), CombatConfig.MOVE_ATTRIBUTE, SpecialConfig.RIPOSTE_MOVE)
	probe(
		string.format(
			"%s de %s contre %s : coup de %.1f dégâts annulé, riposte de %.1f dégâts",
			move.label,
			counterer.name,
			attacker.name,
			hit.damage,
			riposte.damage
		)
	)
	counterer.countered(facing)
	return true
end

-- Résultat d'un coup appliqué par le serveur
local Outcomes = table.freeze({
	Hit = "hit",
	Blocked = "blocked",
	Countered = "countered",
})

-- Cette méthode permet d'appliquer à une cible un coup déjà jugé plausible (coup d'un joueur, objet lancé, riposte,
-- coup du mannequin) lorsque le serveur le résout : contre dans sa fenêtre (le coup ne fait rien et déclenche la
-- riposte), bouclier levé (coup bloqué), sinon dégâts et éjection. `facing` : regard de l'attaquant (ou du lanceur) ;
-- `fromX` : position d'où part le coup, qui décide du côté de la cible ; `label` : ce qu'écrit la sonde. Retourne le
-- résultat et l'arrêt sur image subi par l'attaquant.
local function applyStrike(
	attacker: Combatant,
	target: Combatant,
	model: Model,
	hit: Types.Hit,
	facing: number,
	fromX: number,
	label: string
): (string, number)
	local tuning = CombatTuning.current()
	local targetX = target.position()
	local side = if targetX > fromX then 1 elseif targetX < fromX then -1 else facing

	if isCountering(target, nowTicks()) and triggerCounter(target, attacker, hit) then
		return Outcomes.Countered, Knockback.hitlag(hit, tuning)
	end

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
				"%s bloqué par %s : réserve %.1f -> %.1f%s",
				label,
				target.name,
				reserve,
				block.shield,
				if block.broken then ", bouclier cassé" else string.format(", figé %d ticks", block.stun)
			)
		)
		target.block(block)
		return Outcomes.Blocked, block.hitlag
	end

	local before = MatchService.percent(target.id)
	local percent = Knockback.percentAfter(before, hit)
	local launch = Knockback.launch(hit, percent, target.character.movement.weight, facing, side, tuning)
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
	local described = string.format("%s sur %s à %d %%", label, target.name, before)
	probe(string.format("%s : %d %% -> %d %%, étourdi %d ticks", described, before, percent, launch.hitstun))
	breakHoldOnHit(target.id)
	-- Touché, il retrouve son esquive aérienne, lâche le rebord et le compte de ses accroches repart de zéro ; son
	-- contre, sa riposte et un objet qu'il n'a pas encore lancé sont perdus
	lastAirDodge[target.id] = nil
	if ledgeHeld[target.id] then
		probe(string.format("%s lâche le rebord %s : touché", target.name, ledgeHeld[target.id]))
		announceLedge(model, nil)
	end
	releaseLedge(target.id)
	ledgeGrabs[target.id] = nil
	counterWindows[target.id] = nil
	ripostes[target.id] = nil
	pruneThrown(target.id, nowTicks(), true)
	target.launch(launch, described)
	return Outcomes.Hit, launch.hitlag
end

-- Cette méthode permet de traiter un coup porté lorsqu'un client le signale : fenêtre active, portée et état de
-- la cible sont contrôlés, puis le serveur ajoute les dégâts, calcule l'éjection et la fait appliquer à la cible
-- (ou déclenche son contre, ou le fait bloquer par son bouclier). Une cible n'est touchée qu'une fois par groupe de
-- zones du coup (coups multiples).
local function onHit(player: Player, attacker: Combatant, targetModel: unknown, hitboxIndex: unknown)
	local attack = attacks[player]
	local target = combatantOf(targetModel)
	local attackerModel = modelInPlay(attacker)
	if not attack or not target or not attackerModel or target == attacker or not MatchService.isPlaying() then
		return
	end
	local model = modelInPlay(target)
	if not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) then
		return
	end

	local move = attacker.character.moves[attack.moveId]
	if holds[attacker.id] or heldBy[attacker.id] or isIntangible(target, nowTicks()) then
		local Reasons = HitValidation.Reasons
		local reason = if holds[attacker.id]
			then Reasons.Holding
			elseif heldBy[attacker.id] then Reasons.Held
			else Reasons.Intangible
		probe(string.format("%s de %s sur %s refusé : %s", move.label, attacker.name, target.name, reason))
		return
	end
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
	local hitbox = move.hitboxes[hitboxIndex :: number]
	local group = Moves.groupOf(hitbox)
	local struck = attack.struck[target.id] or {}
	if struck[group] then
		return
	end
	struck[group] = true
	attack.struck[target.id] = struck

	local hit = Moves.chargedHit(Moves.hitOf(move, hitbox), attack.charge)
	local label = string.format("%s de %s", move.label, attacker.name)
	if attack.charge then
		label ..= string.format(" (charge %d ticks, dégâts %.1f)", attack.charge, hit.damage)
	end
	local _, hitlag = applyStrike(attacker, target, model, hit, attack.facing, attackerX, label)
	attack.hitlag += hitlag
end

-- Cette méthode permet de traiter un objet qui touche lorsque son lanceur le signale (issue #29) : la cible doit être
-- en jeu, ni invulnérable ni intangible, et l'un des objets du lanceur, rejoué depuis son départ, doit avoir pu la
-- toucher à cette heure (WINDOW_TOLERANCE_TICKS et RANGE_TOLERANCE près). L'objet est alors consommé et le coup
-- appliqué ; le lanceur n'est pas figé (l'objet vole seul).
local function onProjectileHit(attacker: Combatant, targetModel: unknown)
	local target = combatantOf(targetModel)
	local stage = currentStage
	if not target or target == attacker or not stage or not modelInPlay(attacker) or not MatchService.isPlaying() then
		return
	end
	local model = modelInPlay(target)
	local now = nowTicks()
	if not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) then
		return
	elseif isIntangible(target, now) then
		probe(
			string.format(
				"objet de %s sur %s refusé : %s",
				attacker.name,
				target.name,
				HitValidation.Reasons.Intangible
			)
		)
		return
	end
	pruneThrown(attacker.id, now, false)
	local targetX, targetY = target.position()
	local rect = Hitboxes.hurtRect(targetX, targetY, target.character.hurtbox)
	local tolerance = CombatConfig.WINDOW_TOLERANCE_TICKS
	local found: ThrownObject? = nil
	local objects: { ThrownObject } = thrown[attacker.id] or {}
	for _, object in objects do
		local age = now - object.spawnAt
		if
			not object.consumed
			and age >= -tolerance
			and Projectile.reaches(
				object.def,
				object.x,
				object.y,
				object.facing,
				stage,
				math.max(age - tolerance, 0),
				age + tolerance,
				rect,
				CombatConfig.RANGE_TOLERANCE
			)
		then
			found = object
			break
		end
	end
	if not found then
		probe(
			string.format(
				"objet de %s sur %s refusé : %s",
				attacker.name,
				target.name,
				HitValidation.Reasons.OutOfRange
			)
		)
		return
	end
	found.consumed = true
	-- Les autres clients retirent l'objet qu'ils dessinent
	local attackerModel = attacker.model()
	if attackerModel then
		stamp += 1
		attackerModel:SetAttribute(SpecialConfig.PROJECTILE_HIT_ATTRIBUTE, stamp)
	end
	-- Le côté de la cible se juge depuis l'objet : il la pousse dans le sens de son vol
	local fromX = targetX - found.facing
	applyStrike(
		attacker,
		target,
		model,
		found.def.hit,
		found.facing,
		fromX,
		string.format("%s de %s", found.def.label, attacker.name)
	)
end

-- Cette méthode permet de frapper un combattant avec le coup d'un combattant simulé par le serveur (mannequin) lorsque
-- sa simulation le voit toucher : la cible doit être en jeu, ni invulnérable ni intangible. Retourne vrai si le coup
-- a été appliqué (contré et bloqué compris).
function CombatService.serverHit(
	attacker: Combatant,
	targetId: string,
	hit: Types.Hit,
	facing: number,
	label: string
): boolean
	local target = combatants[targetId]
	if not target or target == attacker or not modelInPlay(attacker) or not MatchService.isPlaying() then
		return false
	end
	local model = modelInPlay(target)
	if not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) or isIntangible(target, nowTicks()) then
		return false
	end
	if holds[attacker.id] or heldBy[attacker.id] then
		return false
	end
	local attackerX = attacker.position()
	applyStrike(attacker, target, model, hit, facing, attackerX, label)
	return true
end

-- Cette méthode permet de lister les cibles d'un combattant simulé par le serveur (mannequin) lorsqu'il porte un coup :
-- les autres combattants en jeu, là où le serveur les voit, sauf les invulnérables et les intangibles.
function CombatService.targetsFor(
	id: string
): { { id: any, x: number, y: number, hurtbox: Types.Hurtbox, grabbable: boolean? } }
	local targets = {}
	local now = nowTicks()
	for otherId, other in combatants do
		local model = if otherId ~= id then modelInPlay(other) else nil
		if model and not model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) and not isIntangible(other, now) then
			local x, y = other.position()
			table.insert(targets, { id = otherId, x = x, y = y, hurtbox = other.character.hurtbox, grabbable = false })
		end
	end
	return targets
end

-- Cette méthode permet de faire frapper les ripostes en attente à chaque image serveur (issue #29) : à l'heure de la
-- riposte, si le contreur et sa cible sont encore en jeu et la cible dans la zone de la riposte (marge de portée
-- comprise), elle prend le coup ; sinon la riposte est manquée.
local function updateRipostes()
	local now = nowTicks()
	for id, pending in ripostes do
		if now >= pending.at then
			ripostes[id] = nil
			local counterer, target = combatants[id], combatants[pending.targetId]
			local model = if target then modelInPlay(target) else nil
			if counterer and target and model and modelInPlay(counterer) and MatchService.isPlaying() then
				local x, y = counterer.position()
				local targetX, targetY = target.position()
				local shape = Hitboxes.place(pending.counter.hitbox, x, y, pending.facing, CombatConfig.RANGE_TOLERANCE)
				local rect = Hitboxes.hurtRect(targetX, targetY, target.character.hurtbox)
				local label = string.format("Riposte (%s) de %s", pending.label, counterer.name)
				if
					Hitboxes.overlaps(shape, rect)
					and not model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME)
					and not isIntangible(target, now)
				then
					applyStrike(counterer, target, model, pending.hit, pending.facing, x, label)
				else
					probe(label .. " manquée : cible hors de portée ou intangible")
				end
			end
		end
	end
end

-- Cette méthode permet de traiter une saisie annoncée lorsqu'un client dit avoir attrapé une cible : la saisie
-- doit être en cours, dans sa fenêtre, la cible à portée (marges serrées), en jeu, ni invulnérable, ni intangible,
-- ni déjà prise dans une prise. Acceptée, la prise commence : durée du maintien selon le pourcentage de la cible,
-- confirmée au teneur, et la cible est placée devant lui. Refusée, le teneur lâche (récupération de sa saisie).
local function onGrab(player: Player, attacker: Combatant, targetModel: unknown, hitboxIndex: unknown)
	local Reasons = HitValidation.Reasons
	-- Cette méthode permet de refuser la saisie lorsqu'un contrôle échoue : le teneur la lâche.
	local function refuse(reason: string)
		probe(string.format("saisie de %s refusée : %s", attacker.name, reason))
		if remote then
			remote:FireClient(player, CombatConfig.ACTION_GRAB_REFUSED)
		end
	end
	local attack = attacks[player]
	local target = combatantOf(targetModel)
	local attackerModel = modelInPlay(attacker)
	if not attack or not attackerModel then
		refuse(Reasons.NoMove)
		return
	elseif not target or target == attacker or not MatchService.isPlaying() then
		refuse(Reasons.OutOfRange)
		return
	end
	local model = modelInPlay(target)
	local now = nowTicks()
	if not model or model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) or attack.struck[target.id] ~= nil then
		refuse(Reasons.OutOfRange)
		return
	elseif holds[attacker.id] then
		refuse(Reasons.Holding)
		return
	elseif heldBy[attacker.id] then
		refuse(Reasons.Held)
		return
	elseif holds[target.id] or heldBy[target.id] or ledgeHeld[target.id] then
		refuse(Reasons.NotGrabbable)
		return
	elseif isIntangible(target, now) then
		refuse(Reasons.Intangible)
		return
	end
	local tuning = CombatTuning.current()
	local move = attacker.character.moves[attack.moveId]
	local elapsed = (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE - attack.hitlag
	local attackerX, attackerY = attacker.position()
	local targetX, targetY = target.position()
	local ok, reason = HitValidation.checkGrab(
		move,
		hitboxIndex,
		elapsed,
		attack.facing,
		attackerX,
		attackerY,
		targetX,
		targetY,
		target.character.hurtbox,
		tuning.grab.rangeScale
	)
	if not ok then
		refuse(reason or "?")
		return
	end

	local percent = MatchService.percent(target.id)
	local limit = Defense.holdLimit(percent, tuning.grab)
	local hold = Defense.newHold(attacker.id, target.id, attack.facing, now, limit)
	holds[attacker.id] = hold
	heldBy[target.id] = attacker.id
	attack.struck[target.id] = { [1] = true }
	-- Saisi, le bouclier tombe
	local entry = guards[target.id]
	if entry and entry.guard.up then
		guardOf(target, tuning).up = false
		CombatService.announceShield(model, nil)
	end
	local x, y = Defense.anchor(attackerX, attackerY, attack.facing, move.holdDistance or 0)
	announceGrab(attackerModel, DefenseConfig.KIND_HOLD)
	announceGrab(model, DefenseConfig.KIND_HELD)
	probe(
		string.format(
			"saisie de %s sur %s à %d %% : maintien %d ticks (%.2f s), écart %.2f studs",
			attacker.name,
			target.name,
			percent,
			limit,
			limit / MovementConfig.TICK_RATE,
			math.abs(targetX - attackerX)
		)
	)
	if remote then
		remote:FireClient(player, CombatConfig.ACTION_HOLD, limit)
	end
	lastAirDodge[target.id] = nil
	target.grabbed(x, y, -attack.facing, limit)
end

-- Cette méthode permet de compter un appui de matraquage lorsque le client du combattant tenu l'annonce : il
-- écourte le maintien, au rythme maximal permis (Defense.mash).
local function onMash(defender: Combatant)
	local holderId = heldBy[defender.id]
	local hold = if holderId then holds[holderId] else nil
	if hold and Defense.mash(hold, nowTicks(), CombatTuning.current().grab) then
		probe(
			string.format(
				"matraquage de %s : fin du maintien dans %.0f ticks",
				defender.name,
				Defense.releaseAt(hold) - nowTicks()
			)
		)
	end
end

-- Cette méthode permet de traiter un petit coup du maintien lorsque le teneur l'annonce : une prise est en cours et
-- le précédent a pu finir ; la cible prend ses dégâts, sans éjection.
local function onPummel(attacker: Combatant)
	local hold = holds[attacker.id]
	local grab = attacker.character.moves[Moves.Slots.Grab]
	local pummel = grab and grab.pummel
	local now = nowTicks()
	local ok, reason = HitValidation.checkPummel(hold, now, pummel)
	if not ok or not hold or not pummel then
		probe(string.format("petit coup de %s refusé : %s", attacker.name, reason or "?"))
		return
	end
	hold.lastPummel = now
	local target = combatants[hold.targetId]
	if target then
		local before = MatchService.percent(target.id)
		local percent = math.min(before + pummel.damage, CombatConfig.MAX_PERCENT)
		MatchService.setPercent(target.id, percent)
		probe(
			string.format("petit coup de %s sur %s : %.1f %% -> %.1f %%", attacker.name, target.name, before, percent)
		)
	end
	announce(attacker.model(), CombatConfig.MOVE_ATTRIBUTE, DefenseConfig.PUMMEL_MOVE)
end

-- Cette méthode permet de traiter une esquive aérienne lorsqu'un client l'annonce (`directed` : dans une direction,
-- ou sur place) : hors d'une éjection reçue, d'un coup en cours et d'une prise, pas plus souvent que permis ;
-- acceptée, le serveur retient sa fenêtre intangible et l'annonce aux autres clients (pose, intangibilité).
local function onAirDodge(player: Player, combatant: Combatant, directed: unknown)
	local model = modelInPlay(combatant)
	if not model then
		return
	end
	local tuning = CombatTuning.current()
	local guard = guardOf(combatant, tuning)
	local now = nowTicks()
	local attack = attacks[player]
	local elapsed = if attack then (os.clock() - attack.startedAt) * MovementConfig.TICK_RATE else 0
	local ok, reason = HitValidation.checkAirDodge(
		now,
		guard.stunnedUntil,
		lastAirDodge[combatant.id] or -math.huge,
		tuning.dodge,
		combatant.character.moves,
		if attack then attack.moveId else nil,
		elapsed,
		if attack then attack.charge else nil
	)
	if ok and (holds[combatant.id] or heldBy[combatant.id]) then
		ok, reason = false, HitValidation.Reasons.Holding
	end
	if not ok then
		probe(string.format("esquive aérienne refusée à %s : %s", combatant.name, reason or "?"))
		return
	end
	lastAirDodge[combatant.id] = now
	dodges[combatant.id] = HitValidation.dodgeWindow(now, nil, tuning.dodge)
	announce(
		model,
		CombatConfig.MOVE_ATTRIBUTE,
		if directed == true then DefenseConfig.AIR_DODGE_DIRECTED_MOVE else DefenseConfig.AIR_DODGE_MOVE
	)
end

-- Cette méthode permet de faire partir une projection lorsque sa préparation est écoulée sur l'horloge du
-- serveur : la cible tenue prend les dégâts et l'éjection de la projection (réglage en vigueur), la prise finit.
local function resolveThrow(hold: Defense.Hold, holder: Combatant, target: Combatant)
	local tuning = CombatTuning.current()
	local move = holder.character.moves[hold.throwSlot :: string]
	local hit = Defense.throwHit(move.hit :: Types.Hit, tuning.grab)
	local holderX = holder.position()
	local targetX = target.position()
	local side = if targetX > holderX then 1 elseif targetX < holderX then -1 else hold.facing
	local before = MatchService.percent(target.id)
	local percent = Knockback.percentAfter(before, hit)
	local launch = Knockback.launch(hit, percent, target.character.movement.weight, hold.facing, side, tuning)
	endHold(hold, nil, nil)
	local entry = guards[target.id]
	if entry then
		entry.guard.stunnedUntil = nowTicks() + launch.hitlag + launch.hitstun
	end
	MatchService.setPercent(target.id, percent)
	announce(target.model(), CombatConfig.STUN_ATTRIBUTE, launch.hitlag + launch.hitstun)
	local label = string.format("%s de %s sur %s à %d %%", move.label, holder.name, target.name, before)
	probe(string.format("%s : %d %% -> %d %%, étourdi %d ticks", label, before, percent, launch.hitstun))
	lastAirDodge[target.id] = nil
	ledgeGrabs[target.id] = nil
	target.launch(launch, label)
end

-- Cette méthode permet de traiter ce qu'un combattant fait au rebord lorsque son client l'annonce (ou que le
-- mannequin le simule) : accroche (`kind` Hang, avec le bloc et le côté du rebord), puis la façon de le quitter.
-- L'accroche doit être plausible (Ledge.checkGrab), hors d'une prise, et le rebord libre : un seul combattant par
-- rebord, un rebord tenu se refuse (le client, dont l'annonce a croisé celle de l'occupant, lâche). Acceptée, elle
-- donne l'intangibilité du nombre d'accroches vu par le serveur. Le quitter libère le rebord et donne l'intangibilité
-- de la façon choisie ; l'attaque de remontée est retenue pour autoriser son coup. Une accroche refusée ne donne
-- rien.
function CombatService.ledge(combatant: Combatant, kind: unknown, platform: unknown, side: unknown)
	local model = modelInPlay(combatant)
	local stage = currentStage
	if not model or not stage or typeof(kind) ~= "string" then
		return
	end
	local id = combatant.id
	local now = nowTicks()
	local stats = CombatTuning.current().ledge
	local Kinds = LedgeConfig.Kinds
	if kind == Kinds.Hang then
		if holds[id] or heldBy[id] then
			probe(string.format("accroche de %s refusée : %s", combatant.name, HitValidation.Reasons.Holding))
			return
		end
		local x, y = combatant.position()
		local ledge, reason = Ledge.checkGrab(stage, platform, side, x, y, combatant.character.movement)
		if not ledge then
			probe(string.format("accroche de %s refusée : %s", combatant.name, reason or "?"))
			return
		end
		local key = Ledge.key(ledge)
		local occupantId = ledgeOccupants[key]
		local occupant = if occupantId and occupantId ~= id then combatants[occupantId] else nil
		if occupant then
			probe(string.format("accroche de %s refusée : rebord %s tenu par %s", combatant.name, key, occupant.name))
			combatant.ledgeRefused(ledge.platform, ledge.side)
			return
		end
		releaseLedge(id)
		ledgeOccupants[key] = id
		ledgeHeld[id] = key
		local grabs = (ledgeGrabs[id] or 0) + 1
		ledgeGrabs[id] = grabs
		local ticks = Ledge.intangibleTicks(Kinds.Hang, stats, grabs)
		ledgeWindows[id] = { from = now, to = now + ticks }
		announceLedge(model, Kinds.Hang, ticks, key)
		probe(
			string.format(
				"%s accroché au rebord %s : accroche %d, intangible %d ticks",
				combatant.name,
				key,
				grabs,
				ticks
			)
		)
		return
	end
	-- Le quitter : seulement le rebord que le serveur lui connaît (accroche refusée, ou déjà éjecté : rien)
	if not ledgeHeld[id] then
		return
	end
	local key = ledgeHeld[id]
	releaseLedge(id)
	if kind == Kinds.Drop then
		announceLedge(model, nil)
		probe(string.format("%s lâche le rebord %s", combatant.name, key))
		return
	end
	local ticks = Ledge.intangibleTicks(kind, stats)
	if ticks > 0 then
		ledgeWindows[id] = { from = now, to = now + ticks }
	end
	if kind == Kinds.Attack then
		ledgeAttackAt[id] = now
	end
	announceLedge(model, kind, ticks, key)
	probe(string.format("%s quitte le rebord %s : %s, intangible %d ticks", combatant.name, key, kind, ticks))
end

-- Cette méthode permet de suivre les rebords à chaque image serveur : un combattant vu posé sur un bloc repart de
-- zéro accroche, et le rebord d'un combattant sorti du jeu redevient libre.
local function updateLedges()
	local stage = currentStage
	if not stage then
		return
	end
	for id in ledgeGrabs do
		local combatant = combatants[id]
		if not combatant then
			ledgeGrabs[id] = nil
		elseif not ledgeHeld[id] then
			local x, y = combatant.position()
			if Ledge.isGrounded(stage, x, y, combatant.character.movement) then
				ledgeGrabs[id] = nil
			end
		end
	end
	for id in ledgeHeld do
		local combatant = combatants[id]
		if not combatant or not modelInPlay(combatant) then
			if combatant then
				announceLedge(combatant.model(), nil)
			end
			releaseLedge(id)
		end
	end
end

-- Cette méthode permet de surveiller les prises à chaque image serveur : projection dont la préparation est
-- écoulée, maintien arrivé à son terme, partie finie, ou l'un des deux sorti du jeu (l'autre est libéré).
local function updateHolds()
	local now = nowTicks()
	for _, hold in holds do
		local holder, target = combatants[hold.holderId], combatants[hold.targetId]
		local holderIn = holder ~= nil and modelInPlay(holder) ~= nil
		local targetIn = target ~= nil and modelInPlay(target) ~= nil
		if not holderIn or not targetIn or not MatchService.isPlaying() then
			releaseHold(hold, "sortie du jeu ou fin de partie")
		elseif hold.throwAt and now >= hold.throwAt then
			resolveThrow(hold, holder :: Combatant, target :: Combatant)
		elseif Defense.isOver(hold, now) then
			releaseHold(hold, string.format("maintien écoulé (%d ticks, %d retirés)", hold.limit, hold.mashed))
		end
	end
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
	local holding = holds[id] or (if heldBy[id] then holds[heldBy[id]] else nil)
	if holding then
		releaseHold(holding, "combattant retiré")
	end
	combatants[id] = nil
	guards[id] = nil
	dodges[id] = nil
	lastAirDodge[id] = nil
	releaseLedge(id)
	ledgeGrabs[id] = nil
	ledgeAttackAt[id] = nil
	thrown[id] = nil
	counterWindows[id] = nil
	ripostes[id] = nil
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
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_LAUNCH, launch.vx, launch.vy, launch.hitstun, launch.hitlag)
end

-- Cette méthode permet d'envoyer un coup bloqué au client d'un joueur lorsque son bouclier l'a encaissé : c'est sa
-- simulation qui l'applique.
function CombatService.sendBlock(player: Player, block: Types.Block)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_BLOCK, block.vx, block.stun, block.hitlag, block.shield, block.broken)
end

-- Cette méthode permet d'annoncer au client d'un joueur qu'il est saisi lorsque le serveur accepte la saisie :
-- c'est sa simulation qui le place devant son teneur et le tient.
function CombatService.sendHeld(player: Player, x: number, y: number, facing: number, limit: number)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_HELD, x, y, facing, limit)
end

-- Cette méthode permet d'annoncer au client d'un joueur la fin de sa prise sans projection lorsque le serveur la
-- décide (poussée, ticks sans contrôle).
function CombatService.sendRelease(player: Player, vx: number, lag: number)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_RELEASE, vx, lag)
end

-- Cette méthode permet d'annoncer au client d'un joueur que son contre a pris un coup (issue #29) : c'est sa
-- simulation qui joue la riposte, tournée vers l'attaquant (`facing`) ; le serveur applique le coup.
function CombatService.sendCounter(player: Player, facing: number)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_COUNTER, facing)
end

-- Cette méthode permet de faire lâcher au combattant d'un joueur un rebord que le serveur lui refuse (déjà tenu) :
-- c'est sa simulation qui l'applique (bloc et côté du rebord, pour ne rien faire s'il l'a déjà quitté).
function CombatService.sendLedgeRefused(player: Player, platform: number, side: number)
	local event = ReplicatedStorage:FindFirstChild(CombatConfig.REMOTE) :: RemoteEvent
	event:FireClient(player, CombatConfig.ACTION_LEDGE_REFUSED, platform, side)
end

-- Cette méthode permet de donner les rebords tenus par un autre que `exceptId` (Ledge.key -> vrai) lorsque le
-- serveur simule un combattant (mannequin) : il ne peut pas s'y accrocher.
function CombatService.blockedLedges(exceptId: string): { [string]: boolean }
	local blocked = {}
	for key, occupantId in ledgeOccupants do
		if occupantId ~= exceptId then
			blocked[key] = true
		end
	end
	return blocked
end

-- Cette méthode permet d'ouvrir le combat lorsque le serveur démarre sur `stage` : elle crée le RemoteEvent et
-- traite les annonces des clients, dont chaque argument est contrôlé.
function CombatService.start(stage: StageTypes.Stage)
	currentStage = stage
	local event = Instance.new("RemoteEvent")
	event.Name = CombatConfig.REMOTE
	remote = event
	event.OnServerEvent:Connect(function(player, action, first, second, third)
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
		elseif action == CombatConfig.ACTION_GRAB then
			onGrab(player, attacker, first, second)
		elseif action == CombatConfig.ACTION_MASH then
			onMash(attacker)
		elseif action == CombatConfig.ACTION_PUMMEL then
			onPummel(attacker)
		elseif action == CombatConfig.ACTION_AIR_DODGE then
			onAirDodge(player, attacker, first)
		elseif action == CombatConfig.ACTION_LEDGE then
			CombatService.ledge(attacker, first, second, third)
		elseif action == CombatConfig.ACTION_PROJECTILE_HIT then
			onProjectileHit(attacker, first)
		elseif action == CombatConfig.ACTION_END then
			local model = attacker.model()
			if model then
				model:SetAttribute(CombatConfig.MOVE_ATTRIBUTE, "")
			end
			-- Coup interrompu : son contre se ferme, l'objet qu'il devait lancer ne part pas
			counterWindows[attacker.id] = nil
			pruneThrown(attacker.id, nowTicks(), true)
		end
	end)
	event.Parent = ReplicatedStorage

	Players.PlayerRemoving:Connect(function(player)
		attacks[player] = nil
	end)
	RunService.Heartbeat:Connect(updateHolds)
	RunService.Heartbeat:Connect(updateLedges)
	RunService.Heartbeat:Connect(updateRipostes)
end

return CombatService
