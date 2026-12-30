-- Ce que fait un combattant simulé ailleurs (un autre joueur, le mannequin), déduit tick par tick de ce qui est déjà répliqué :
-- annonces du serveur sur son modèle (coup, étourdissement, bouclier, rebord, prise, chute impuissante, arrêt sur image) et,
-- pour le déplacement, piste que joue son Animator. Fonctions pures : le client lit, ici on interprète. Rend la même vue que
-- la simulation du joueur local (Shared.Drawn.Choice). Voir docs/characters.md, « Du modèle au jeu ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimationTypes = require(ReplicatedStorage.Shared.Animations.Types)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Choice = require(ReplicatedStorage.Shared.Drawn.Choice)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CombatTypes = require(ReplicatedStorage.Shared.Combat.Types)
local Counter = require(ReplicatedStorage.Shared.Combat.Counter)
local DefenseConfig = require(ReplicatedStorage.Shared.DefenseConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Downed = require(ReplicatedStorage.Shared.Combat.Downed)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local Ledge = require(ReplicatedStorage.Shared.Combat.Ledge)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Shield = require(ReplicatedStorage.Shared.Combat.Shield)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local SpecialConfig = require(ReplicatedStorage.Shared.SpecialConfig)
local StruckLook = require(ReplicatedStorage.Shared.Combat.StruckLook)

local States = Fighter.States
local Slots = Moves.Slots
local LedgeKinds = LedgeConfig.Kinds

-- Ce que le client lit à un tick : attributs du modèle tels quels, état de déplacement montré par son Animator (nil : il n'en a
-- pas) et s'il va dos à son regard, pieds posés sur un bloc
export type Signals = {
	move: unknown,
	stun: unknown,
	shield: unknown,
	ledge: unknown,
	grab: unknown,
	helpless: unknown,
	freeze: unknown,
	rebound: unknown,
	landing: unknown,
	down: unknown,
	base: string?,
	-- État d'où il vient, quand la piste le dit (piste d'entrée propre à une origine)
	via: string?,
	-- La piste est la suite de l'état (`late`), pas son début
	late: boolean?,
	-- Position de lecture (secondes) de la piste de déplacement, si elle ne boucle pas
	position: number?,
	backwards: boolean,
	grounded: boolean,
}

-- Ce que montre une piste de déplacement ; `late` : la suite d'un état déjà commencé
export type Movement = { state: string, via: string?, backwards: boolean, late: boolean? }

-- Suivi d'un combattant : dernières annonces lues, et compteurs en ticks. `moveTick` : tick du coup annoncé (1 : le premier ;
-- nul ou négatif : il attend la fin d'un arrêt sur image) ; `flew` : il a quitté le sol depuis le début de ce coup ;
-- `landing` : récupération d'atterrissage restante, `landingState` son état, `landingWait` les ticks pendant lesquels elle
-- attend encore que ses pieds affichés touchent le sol ; `airborne` et `landed` : déplacement de celui
-- qui n'a pas d'Animator.
export type State = {
	started: boolean,
	stamps: { [string]: unknown },
	frozen: number,
	move: string?,
	charging: boolean,
	charge: number,
	riposting: boolean,
	moveTick: number,
	moveNewerThanLedge: boolean,
	flew: boolean,
	landing: number,
	landingState: string,
	landingWait: number,
	stun: number,
	hitstun: number,
	shield: string?,
	reserve: number,
	shieldStun: number,
	shieldDrop: number,
	shieldBreak: number,
	ledge: string?,
	ledgeTicks: number,
	grab: string?,
	release: number,
	-- Recul après une attaque annulée (issue #97) : ticks restants, durée
	rebound: number,
	reboundTotal: number,
	-- Mis à terre (issue #103) : sorte annoncée, sur le ventre, tick, et ticks pendant lesquels il finit encore de tomber
	down: string?,
	prone: boolean,
	downTick: number,
	downWait: number,
	airborne: boolean,
	landed: number,
	-- Dernier état de déplacement montré, dernière origine lue sur une piste ; chute impuissante au tick précédent
	shownBase: string?,
	via: string?,
	helpless: boolean,
	-- État de déplacement lu au tick précédent, et position de lecture de sa piste
	base: string?,
	position: number?,
}

local Remote = {}

-- États de déplacement qui prouvent qu'il a repris la main : une récupération supposée s'arrête là
local FREE = {
	[States.Walk] = true,
	[States.Run] = true,
	[States.Dash] = true,
	[States.TurnRun] = true,
	[States.JumpSquat] = true,
	[States.Jump] = true,
	[States.AirJump] = true,
}

local LEDGE_STATES = {
	[LedgeKinds.Hang] = States.LedgeHang,
	[LedgeKinds.Climb] = States.LedgeClimb,
	[LedgeKinds.Attack] = States.LedgeClimb,
	[LedgeKinds.Roll] = States.LedgeRoll,
	[LedgeKinds.Jump] = States.LedgeJump,
}

-- Cette méthode permet de créer le suivi d'un combattant lorsque ce client le voit apparaître.
function Remote.new(): State
	return {
		started = false,
		stamps = {},
		frozen = 0,
		move = nil,
		charging = false,
		charge = 0,
		riposting = false,
		moveTick = 0,
		moveNewerThanLedge = false,
		flew = false,
		landing = 0,
		landingState = States.AttackLand,
		landingWait = 0,
		stun = 0,
		hitstun = 0,
		shield = nil,
		reserve = 0,
		shieldStun = 0,
		shieldDrop = 0,
		shieldBreak = 0,
		ledge = nil,
		ledgeTicks = 0,
		grab = nil,
		release = 0,
		rebound = 0,
		reboundTotal = 0,
		down = nil,
		prone = false,
		downTick = 0,
		downWait = 0,
		airborne = false,
		landed = 0,
		shownBase = nil,
		via = nil,
		helpless = false,
		base = nil,
		position = nil,
	}
end

-- Cette méthode permet de savoir quel état de déplacement montre chaque piste d'un jeu d'animations lorsqu'on lit l'Animator
-- d'un autre joueur : identifiant de la piste -> état, état d'origine quand elle n'en a qu'une (sortie de freinage, demi-tour,
-- réception), et vrai pour une variante arrière. Les états de combat, qui n'ont pas de piste à eux, n'y sont pas.
function Remote.movementTracks(set: AnimationTypes.AnimationSet): { [string]: Movement }
	local result = {}
	-- Cette méthode permet de noter l'état d'une piste lorsqu'elle existe ; prise par une deuxième origine, elle n'en dit plus
	-- aucune.
	local function add(clipName: string?, state: string, backwards: boolean, via: string?)
		local clip = if clipName then set.clips[clipName] else nil
		if clip and not result[clip.id] then
			result[clip.id] = { state = state, via = via, backwards = backwards }
		elseif clip and result[clip.id].via ~= via then
			result[clip.id].via = nil
		end
	end
	-- Une piste qui sert à plusieurs états dit d'abord celui dont elle porte le nom (freinage, pris aussi par les demi-tours)
	for _, own in { true, false } do
		for _, name in Movement.States do
			local entry = set.states[name]
			if (entry.clip == name) == own then
				add(entry.clip, name, false)
				add(entry.backClip, name, true)
			end
		end
	end
	for _, name in Movement.States do
		local late = set.states[name].late
		local clip = if late then set.clips[late.clip] else nil
		if clip and not result[clip.id] then
			result[clip.id] = { state = name, backwards = false, late = true }
		end
	end
	for _, name in Movement.States do
		for from, lead in (set.states[name].leads or {}) :: { [string]: AnimationTypes.Lead } do
			add(lead.clip, name, false, from)
			add(lead.backClip, name, false, from)
		end
	end
	return result
end

-- Cette méthode permet de lire la valeur d'une annonce (« numéro:valeur ») lorsqu'elle vient de changer ; nil si elle est vide.
local function valueOf(raw: unknown): string?
	return if type(raw) == "string" then string.match(raw, "^%d+:(.+)$") else nil
end

-- Cette méthode permet de savoir si une annonce est nouvelle lorsqu'un tick la lit.
local function changed(state: State, name: string, raw: unknown): boolean
	if state.stamps[name] == raw then
		return false
	end
	state.stamps[name] = raw
	return true
end

-- Cette méthode permet de lire l'arrêt sur image, puis le coup reçu, lorsqu'ils viennent d'être annoncés : l'étourdissement
-- annoncé compte l'arrêt sur image.
local function readStrike(state: State, signals: Signals)
	local freeze = 0
	if changed(state, "freeze", signals.freeze) then
		freeze = tonumber(valueOf(signals.freeze)) or 0
		state.frozen = math.max(state.frozen, freeze)
	end
	if changed(state, "stun", signals.stun) then
		state.stun = StruckLook.parse(signals.stun)
		state.hitstun = math.max(state.stun - freeze, 0)
		state.move = nil
		state.landing, state.release, state.rebound = 0, 0, 0
		state.shieldStun, state.shieldDrop, state.shieldBreak = 0, 0, 0
	end
end

-- Cette méthode permet de lire la récupération d'un coup que l'atterrissage a interrompu lorsqu'elle est annoncée. Sans
-- annonce, l'atterrissage est ordinaire (issue #96).
local function readLanding(state: State, signals: Signals)
	if changed(state, "landing", signals.landing) then
		state.landing, state.landingState = tonumber(valueOf(signals.landing)) or 0, States.AttackLand
		state.landingWait = if signals.grounded then 0 else CombatConfig.LANDING_WAIT_TICKS
	end
end

-- Cette méthode permet de lire la situation au sol lorsqu'elle est annoncée, et de la faire avancer d'un tick : elle devance le
-- corps affiché, qui finit d'abord de tomber.
local function readDown(state: State, signals: Signals)
	if changed(state, "down", signals.down) then
		local was = state.down
		state.down, state.prone = Downed.parse(signals.down)
		state.downTick = 0
		local falls = was == DownConfig.Kinds.Tumble and state.down ~= was and not signals.grounded
		state.downWait = if falls then CombatConfig.LANDING_WAIT_TICKS else 0
	end
	if state.downWait > 0 then
		state.downWait = if signals.grounded then 0 else state.downWait - 1
	end
	if state.downWait == 0 then
		state.downTick += 1
	end
end

-- Cette méthode permet de lire le coup annoncé lorsqu'il change : un smash relâché garde les ticks de charge vus ici, une
-- riposte attend la fin de son arrêt sur image. Une annonce vide arrête le coup.
local function readMove(state: State, signals: Signals)
	if not changed(state, "move", signals.move) then
		return
	end
	local slot, suffix = string.match(valueOf(signals.move) or "", "^([^:]+):?(.*)$")
	local released = state.charging and slot == state.move and suffix ~= CombatConfig.MOVE_CHARGE_SUFFIX
	local lag = Counter.parseSuffix(suffix)
	state.charge = if released then math.clamp(state.moveTick, 0, CombatConfig.SMASH_CHARGE_MAX_TICKS) else 0
	state.charging = suffix == CombatConfig.MOVE_CHARGE_SUFFIX
	state.riposting = lag ~= nil
	state.move = slot
	state.moveTick = 1 - (lag or 0)
	state.moveNewerThanLedge = true
	state.flew = false
	if slot then
		state.stun, state.landing, state.release, state.rebound = 0, 0, 0, 0
		state.shieldStun, state.shieldDrop, state.shieldBreak = 0, 0, 0
	end
end

-- Cette méthode permet de lire le recul d'un combattant dont l'attaque est annulée lorsqu'il vient d'être annoncé (« pause:ticks »),
-- ou de l'oublier quand le serveur l'interrompt ; un coup reçu au même moment l'emporte.
local function readRebound(state: State, signals: Signals)
	if not changed(state, "rebound", signals.rebound) then
		return
	end
	local lag, ticks = string.match(valueOf(signals.rebound) or "", "^(%d+):(%d+)$")
	state.rebound = if state.stun > 0 then 0 else tonumber(ticks) or 0
	state.reboundTotal = state.rebound
	if state.rebound > 0 then
		state.frozen = math.max(state.frozen, tonumber(lag) or 0)
	end
end

-- Cette méthode permet de lire le bouclier lorsqu'il change. Annoncé levé alors qu'il l'était déjà, il vient de bloquer : la
-- réserve perdue donne les dégâts du coup, donc le figement. Baissé sans rien d'autre, il passe par sa baisse.
local function readShield(state: State, signals: Signals, stats: CombatTypes.ShieldStats)
	if not changed(state, "shield", signals.shield) then
		return
	end
	local kind, value = Shield.parseAnnouncement(signals.shield)
	local wasUp = state.shield == ShieldConfig.KIND_UP
	state.shieldStun, state.shieldDrop, state.shieldBreak = 0, 0, 0
	if kind == ShieldConfig.KIND_UP then
		if wasUp then
			local damage = math.max(state.reserve - (value or 0), 0) / stats.damageScale
			state.shieldStun = math.floor(stats.stunBase + stats.stunPerDamage * damage + 0.5)
		end
		state.reserve = value or 0
	elseif kind == ShieldConfig.KIND_BREAK then
		state.shieldBreak = value or 0
	elseif wasUp and not state.move and state.stun <= 0 and signals.grounded then
		state.shieldDrop = stats.dropLag
	end
	state.shield = kind
end

-- Cette méthode permet de lire le rebord et la prise lorsqu'ils changent ; une prise finie sans projection ni coup reçu laisse
-- les deux combattants un instant sans contrôle.
local function readHolds(state: State, signals: Signals, grabStats: CombatTypes.GrabStats)
	if changed(state, "ledge", signals.ledge) then
		state.ledge = if type(signals.ledge) == "string" then string.match(signals.ledge, "^%d+:(%a+)") else nil
		state.ledgeTicks = 0
		state.moveNewerThanLedge = false
	end
	if changed(state, "grab", signals.grab) then
		local kind = valueOf(signals.grab)
		local throwing = state.move ~= nil and Moves.THROWS[state.move] == true
		if state.grab and not kind and not throwing and state.stun <= 0 then
			state.release = grabStats.releaseLag
		end
		if kind then
			-- La saisie a pris (ou il est pris) : son coup ou sa récupération en cours s'arrête là
			state.move = nil
			state.landing, state.landingWait = 0, 0
		end
		state.grab = kind
	end
end

-- Cette méthode permet de faire avancer d'un tick la récupération d'atterrissage : comptée depuis le sol, oubliée si ses
-- pieds affichés ne le touchent pas à temps.
local function advanceLanding(state: State, grounded: boolean)
	if state.landingWait == 0 then
		state.landing = math.max(state.landing - 1, 0)
	elseif grounded then
		state.landingWait = 0
	else
		state.landingWait -= 1
		if state.landingWait == 0 then
			state.landing = 0
		end
	end
end

-- Cette méthode permet de faire avancer d'un tick les compteurs d'un combattant lorsqu'il n'est pas figé.
local function advance(state: State, grounded: boolean, stats: CombatTypes.ShieldStats)
	advanceLanding(state, grounded)
	for _, name in { "shieldStun", "shieldDrop", "shieldBreak", "release", "rebound", "landed" } do
		(state :: any)[name] = math.max((state :: any)[name] - 1, 0)
	end
	state.moveTick += 1
	state.ledgeTicks += 1
	if state.shield == ShieldConfig.KIND_UP then
		state.reserve = math.max(state.reserve - stats.holdDrain, 0)
	end
end

-- Cette méthode permet de donner l'état de déplacement lorsque rien d'autre ne le retient : celui que montre son Animator,
-- sinon repos, chute ou réception d'après ses pieds.
local function movementState(state: State, signals: Signals, landingTicks: number): string
	if not signals.grounded then
		state.airborne = true
	elseif state.airborne then
		state.airborne = false
		state.landed = landingTicks
	end
	if signals.base then
		-- Un état de quelques ticks (freinage d'un demi-tour) passe entre deux images : la piste qui le suit dit qu'il a eu
		-- lieu, il est montré un tick
		local missed = signals.via and signals.via ~= state.via and state.shownBase ~= signals.via
		state.via = signals.via
		state.shownBase = if missed then signals.via else signals.base
		return state.shownBase :: string
	elseif not signals.grounded then
		return States.Fall
	end
	return if state.landed > 0 then States.Land else States.Idle
end

-- Cette méthode permet de savoir si un déplacement recommence sans changer d'état lorsqu'un tick passe (départ relancé) : sa piste est
-- lue plus près du début qu'au tick précédent.
local function restarts(state: State, signals: Signals): boolean
	local last, position = state.position, signals.position
	local again = signals.base == state.base and last ~= nil and position ~= nil and position < last
	state.base, state.position = signals.base, position
	return again
end

-- Cette méthode permet de nommer l'état d'un combattant dont le coup annoncé se déroule encore ; nil s'il est fini. Un coup
-- aérien s'arrête au sol, une esquive y passe à sa récupération.
local function moveState(
	state: State,
	signals: Signals,
	character: CharacterTypes.Character,
	dodge: CombatTypes.DodgeStats
): string?
	local slot = state.move
	if not slot then
		return nil
	end
	state.flew = state.flew or not signals.grounded
	local touched = state.flew and signals.grounded
	if slot == DefenseConfig.PUMMEL_MOVE then
		local pummel = (character.moves[Slots.Grab] :: any).pummel
		local length = pummel.startup + pummel.active + pummel.recovery
		return if state.moveTick <= length then States.Pummel else nil
	elseif slot == DefenseConfig.AIR_DODGE_MOVE or slot == DefenseConfig.AIR_DODGE_DIRECTED_MOVE then
		local directed = slot == DefenseConfig.AIR_DODGE_DIRECTED_MOVE
		local length = if directed then dodge.airDirectedDuration else dodge.airDuration
		if touched then
			state.move = nil
			state.landing, state.landingState, state.landingWait = dodge.airLandingLag, States.DodgeLand, 0
			return States.DodgeLand
		end
		return if state.moveTick <= length then States.AirDodge else nil
	end
	local base = character.moves[slot]
	local move = if state.riposting then Counter.riposteOf(base) else base
	if not move then
		return nil
	elseif state.charging then
		local limit = CombatConfig.SMASH_CHARGE_MAX_TICKS + CombatConfig.CHARGE_TOLERANCE_TICKS
		return if state.moveTick <= limit then States.Attack else nil
	elseif move.air and touched then
		-- Posé : le coup est fini. Sa récupération, s'il en doit une, est annoncée à part
		state.move = nil
		return nil
	elseif state.moveTick > Moves.duration(move) then
		return nil
	elseif slot == Slots.DodgeRoll then
		return States.Roll
	elseif slot == Slots.Grab then
		return States.Grab
	elseif Moves.THROWS[slot] then
		return States.Throw
	end
	return if signals.grounded then States.Attack else States.AirAttack
end

-- Cette méthode permet de déduire ce que fait un combattant simulé ailleurs lorsqu'un tick passe : à appeler une fois par
-- tick. Ordre des priorités : coup reçu, bouclier, recul, rebord (sauf un coup annoncé depuis), coup, récupération, prise, chute
-- impuissante, déplacement.
function Remote.step(
	state: State,
	signals: Signals,
	character: CharacterTypes.Character,
	tuning: CombatTypes.Tuning
): Choice.View
	local fresh = not state.started
	state.started = true
	local frozen = state.frozen > 0
	if frozen then
		state.frozen -= 1
	else
		advance(state, signals.grounded, tuning.shield)
	end
	-- L'étourdissement annoncé compte l'arrêt sur image : il s'écoule toujours
	state.stun = math.max(state.stun - 1, 0)
	-- Avant le reste : un coup reçu ou lancé depuis y met fin
	readLanding(state, signals)
	readStrike(state, signals)
	readDown(state, signals)
	readMove(state, signals)
	readRebound(state, signals)
	readShield(state, signals, tuning.shield)
	readHolds(state, signals, tuning.grab)
	if fresh then
		-- Premier regard : un coup ou une réaction annoncés avant ne se rejouent pas ; bouclier, rebord et prise durent
		state.move, state.charging, state.riposting = nil, false, false
		state.stun, state.frozen, state.shieldBreak, state.release, state.rebound = 0, 0, 0, 0, 0
		state.landing = 0
		-- Allongé ou en culbute, il l'est encore ; un relevé ne se rejoue pas
		if state.down == DownConfig.Kinds.Crash then
			state.downTick = DownConfig.CRASH_TICKS + 1
		elseif state.down ~= DownConfig.Kinds.Tumble then
			state.down = nil
		end
	end

	if signals.helpless == true then
		state.helpless = true
	elseif state.helpless then
		-- Fin d'une chute impuissante : au sol, sa récupération ; au rebord ou touché, autre chose l'annonce
		state.helpless = false
		if signals.grounded and state.stun <= 0 then
			state.landing, state.landingState = SpecialConfig.HELPLESS_LANDING_TICKS, States.AttackLand
			state.landingWait = 0
		end
	end

	local again = restarts(state, signals)
	local base = movementState(state, signals, character.movement.landingTicks)
	if FREE[base] then
		state.shieldDrop, state.release = 0, 0
		-- Annoncé posé, son corps affiché peut encore monter : ce saut-là est celui d'avant
		if state.landingWait == 0 then
			state.landing = 0
		end
	end
	local onLedge = if state.ledge then LEDGE_STATES[state.ledge] else nil
	if onLedge and state.ledge ~= LedgeKinds.Hang then
		onLedge = if state.ledgeTicks < Ledge.actionTicks(state.ledge :: string, tuning.ledge) then onLedge else nil
	end

	if not signals.grounded then
		-- Poussé hors du bord, il tombe
		state.rebound = 0
	end

	local kind = state.down
	local tumbling = kind == DownConfig.Kinds.Tumble or (kind ~= nil and state.downWait > 0)
	local downName, downTick = nil, state.downTick
	if kind and not tumbling then
		downName, downTick = Downed.shown(kind, state.downTick)
	end

	local name
	if downName then
		name = downName
		state.stun = 0
	elseif tumbling and state.stun <= 0 then
		name = States.TumbleFall
	elseif state.stun > 0 then
		name = if signals.grounded and state.frozen <= 0 then States.Stunned else States.Tumble
	elseif state.shieldBreak > 0 then
		name = States.ShieldBreak
	elseif state.shield == ShieldConfig.KIND_UP then
		name = if state.shieldStun > 0 then States.ShieldStun else States.Shield
	elseif state.rebound > 0 then
		name = States.Rebound
	elseif onLedge and not (state.move and state.moveNewerThanLedge) then
		name = onLedge
	else
		name = moveState(state, signals, character, tuning.dodge)
		if not name then
			state.move = nil
			-- L'annonce d'un atterrissage devance le corps affiché : il finit d'abord de tomber
			name = if state.landing > 0 and signals.grounded
				then state.landingState
				elseif state.grab == DefenseConfig.KIND_HOLD then States.Hold
				elseif state.grab == DefenseConfig.KIND_HELD then States.Held
				elseif state.shieldDrop > 0 then States.ShieldDrop
				elseif state.release > 0 then States.GrabRelease
				elseif signals.helpless == true then States.Helpless
				else base
		end
	end

	local acting = name == States.Attack
		or name == States.AirAttack
		or name == States.Roll
		or name == States.Grab
		or name == States.Throw
	return {
		name = name,
		grounded = signals.grounded,
		moveId = if acting then state.move else nil,
		moveTick = math.max(state.moveTick, 1),
		charge = if state.charging then math.max(state.moveTick, 1) else state.charge,
		charging = state.charging and acting,
		riposting = state.riposting and acting,
		pummelTick = if name == States.Pummel then math.max(state.moveTick, 1) else 0,
		frozen = state.frozen > 0,
		hitstun = state.hitstun,
		ledgeAttack = state.ledge == LedgeKinds.Attack,
		backwards = signals.backwards,
		rebound = state.reboundTotal,
		prone = state.prone,
		downTick = downTick,
		late = signals.late == true and name == signals.base,
		restarted = again and name == signals.base,
	}
end

return Remote
