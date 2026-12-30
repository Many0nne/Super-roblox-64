-- Rendu des coups, par-dessus l'animation en cours : une animation en poses clés calées sur les ticks du coup
-- (Shared.Combat.MoveAnimation), ou à défaut une pose provisoire par coup, et un geste par état de combat (coup reçu,
-- bouclier, prise, rebord : Shared.Combat.Gesture), ou à défaut une pose. Chaque client les joue pour tous les combattants : le joueur local d'après sa simulation, les autres d'après
-- les attributs que le serveur écrit sur leur modèle. Voir docs/combat.md, « Animations des coups ».
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BodyPose = require(Shared.Combat.BodyPose)
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local Counter = require(Shared.Combat.Counter)
local DefenseConfig = require(Shared.DefenseConfig)
local DownConfig = require(Shared.DownConfig)
local Downed = require(Shared.Combat.Downed)
local DrawnConfig = require(Shared.DrawnConfig)
local Fighter = require(Shared.Combat.Fighter)
local GameConfig = require(Shared.GameConfig)
local Gesture = require(Shared.Combat.Gesture)
local Ledge = require(Shared.Combat.Ledge)
local LedgeConfig = require(Shared.LedgeConfig)
local MoveAnimation = require(Shared.Combat.MoveAnimation)
local MovementConfig = require(Shared.MovementConfig)
local Moves = require(Shared.Combat.Moves)
local ShieldConfig = require(Shared.ShieldConfig)
local SpecialConfig = require(Shared.SpecialConfig)
local StageGeometry = require(Shared.StageGeometry)
local StageTypes = require(Shared.Stages.Types)
local StruckLook = require(Shared.Combat.StruckLook)
local Types = require(Shared.Combat.Types)

local HookedPrey = require(script.Parent.HookedPrey)
local MovementController = require(script.Parent.MovementController)
local PropDisplay = require(script.Parent.PropDisplay)
local RebirthDisplay = require(script.Parent.RebirthDisplay)
local RigJoints = require(script.Parent.RigJoints)
local ShieldDisplay = require(script.Parent.ShieldDisplay)

local PoseController = {}

-- Durée (secondes) du fondu d'une pose : entrée, sortie, et lissage du poids pendant un coup
local BLEND_TIME = 0.06
-- Écart maximal (secondes) entre deux images dessinées dont on tient compte pour prévoir une chute
local MAX_RENDER_STEP = 0.1
-- Hauteur (studs) au-dessus du sol à partir de laquelle un combattant distant est montré en l'air
local AIRBORNE_HEIGHT = CombatConfig.AIRBORNE_HEIGHT
-- Images d'avance prises sur la chute d'un corps annoncé à terre : une image plus longue que la précédente ne l'enfonce pas
local LANDING_FRAMES = 2
-- Combattant distant frappé : déplacement par image sous lequel son corps affiché est immobile, distance à partir de laquelle
-- l'éjection l'a fait partir (studs)
local STILL_STEP = 0.03
local DEPART_DISTANCE = 0.15
-- Distance (studs) à laquelle ce départ dit s'il monte tout droit
local READ_DISTANCE = 0.6
-- Vitesse affichée (studs/s) sous laquelle un corps qui bouge se décale pendant son arrêt sur image (issue #105) : il n'est pas parti
local NUDGE_SPEED = 5
-- Temps (secondes) avant et après le début d'un coup pendant lequel un demi-tour affiché en fait partie
local TURN_EARLY = 0.05
local TURN_LATE = 0.2
-- Esquive aérienne lancée au ras du sol : ticks pendant lesquels le sol n'est pas encore une réception (l'annonce peut arriver
-- avant la position)
local DODGE_GRACE_TICKS = 10
-- Écart toléré (studs) entre une cible et la place où son teneur la tenait, quand elle vient d'être frappée ou s'envole déjà
local HOLD_TOLERANCE = 1.5

local RENDER_STEP_NAME = "FighterGroundClearance"

-- Animation de coup à montrer : son tick (charge comprise), sa charge, sa durée, et ce qui identifie ce coup-ci (une
-- autre valeur : un nouveau coup, le corps y passe par un fondu)
type Playing = {
	animation: Types.MoveAnimation,
	tick: number,
	charge: number,
	charging: boolean,
	duration: number,
	source: unknown,
	-- Accessoire tenu pendant le coup (Types.Move.prop)
	prop: string?,
	-- Geste décrit selon le regard d'avant (Types.MoveAnimation.before) : ce regard
	facing: number?,
	-- Vrai : geste d'une cible tenue, mené par son teneur
	held: boolean?,
	-- Vrai : projection en cours
	throwing: boolean?,
	-- Ce qui sépare la place où ce client voit cette cible de celle où son teneur la tient (studs, monde)
	apart: Vector3?,
	-- Vrai : réaction à un coup reçu
	hurt: boolean?,
	-- Vrai : il culbute jusqu'au sol ; ses gestes d'écrasement, dont il prend la pose en arrivant
	tumbles: boolean?,
	crash: Types.MoveAnimation?,
	-- Ticks avant le sol, et durée de l'étourdissement (une vrille bascule ensuite en culbute)
	left: number?,
	stunned: number?,
	-- Il tombera sur le ventre : dit par le serveur, sinon prévu une fois pour toutes quand il commence à se mettre à plat
	prone: boolean?,
}

-- Pose en cours d'un modèle : ses articulations (par nom), la pose jouée et son poids (0 : animation seule, 1 :
-- pose seule), et pour un combattant distant le coup et l'étourdissement annoncés par le serveur avec l'heure
-- locale de leur arrivée.
type Rig = {
	joints: { [string]: Instance },
	pose: { [string]: CFrame }?,
	weight: number,
	-- Mouvement du bassin d'une proie pendue à un hameçon, tant que sa pose se voit
	hang: CFrame?,
	move: string?,
	-- Vrai tant que le coup annoncé est un smash en charge ; `charge` : ticks de charge faits quand il est parti
	charging: boolean,
	charge: number,
	-- Arrêt sur image (ticks) de la riposte annoncée par un contre, nil sinon
	riposteLag: number?,
	-- Fondu entre une animation de coup et ce que le corps faisait avant ou fera après
	fade: MoveAnimation.Fade,
	-- Vrai : la dernière animation jouée est celle d'un coup aérien, ses pieds ne doivent pas entrer dans le sol
	aerial: boolean,
	-- Vrai : c'est tout son corps qui ne doit pas y entrer (Types.MoveAnimation.whole)
	whole: boolean,
	-- Façon dont tout son corps touche le sol (Types.MoveAnimation.contact)
	contact: string?,
	-- Côté sur lequel son corps se met à plat, tant qu'il culbute
	landing: boolean?,
	-- Ce dont il en décolle dans ce geste (studs)
	rise: number,
	-- Hauteur prévue au-dessus du sol à la prochaine image dessinée
	clearance: number,
	-- Mis à terre (issue #103) : annonce, sorte, sur le ventre, début affiché ; `falling` : son corps affiché n'a pas encore touché
	-- le sol
	downStamp: unknown,
	downKind: string?,
	downProne: boolean,
	downAt: number,
	downFalling: boolean,
	-- Vrai : le corps affiché a quitté le sol depuis le coup qui l'a mis à terre
	downFlown: boolean,
	moveStamp: unknown,
	-- Annonce qui a commencé le coup : la charge d'un smash et le coup qui la suit sont le même geste
	moveSource: unknown,
	moveStart: number,
	-- Arrêts sur image de ce coup (issue #78) : temps déjà passé figé (secondes), fin de celui en cours, dernière annonce lue
	movePaused: number,
	pauseTill: number,
	pauseRead: number,
	freezeStamp: unknown,
	stunTicks: number,
	stunStamp: unknown,
	stunStart: number,
	-- Rebord annoncé par le serveur : sorte (LedgeConfig.Kinds) et heure locale de sa réception
	ledgeStamp: unknown,
	ledgeKind: string?,
	ledgeStart: number,
	-- Ce que l'état du joueur local ne dit pas (dernier coup reçu, demi-tour au début d'un coup)
	memory: Gesture.Memory,
	-- Combattant distant : regard affiché, heure de son dernier changement ; roulade commencée en se retournant (nil : pas
	-- encore su) ; circonstances du coup reçu et si son mouvement les a confirmées
	look: number,
	lookAt: number,
	-- Regard de la dernière image posée
	shownLook: number,
	hurt: Gesture.Flags,
	-- Son arrêt sur image (ticks), et le corps affiché depuis le coup : sa dernière place, celle où il s'est immobilisé, et
	-- l'heure où l'éjection l'en a fait partir
	freeze: number,
	hurtPosition: Vector3?,
	stillPosition: Vector3?,
	departAt: number?,
	-- Vrai : son éjection a été vue, on sait si elle monte tout droit
	hurtRead: boolean,
	-- Vrai : il a été vu en l'air depuis le début du coup annoncé
	flown: boolean,
	-- Heure de réception des annonces du bouclier (levé, dernier coup bloqué), de la prise et de la chute impuissante
	shieldStamp: unknown,
	shieldKind: string?,
	shieldStart: number,
	-- Ticks de figement du dernier coup bloqué ; heure où il s'est retrouvé sonné après une casse, et où elle a commencé, avec sa pause
	blockTicks: number,
	dizzyStart: number?,
	breakAt: number?,
	breakLag: number,
	blockStart: number,
	grabStamp: unknown,
	grabStart: number,
	-- Vrai à l'image où la prise annoncée prend fin (autrement que par une projection de son auteur)
	grabEnded: boolean,
	helplessStart: number?,
	-- Recul annoncé (issue #97) : heure de réception, pause et durée (ticks)
	reboundStamp: unknown,
	reboundStart: number,
	reboundLag: number,
	reboundTicks: number,
	-- Récupération annoncée (atterrissage d'un coup) ou déduite de la fin d'une annonce (bouclier baissé, prise lâchée) : état,
	-- début, durée (ticks) ; `falling` : son corps affiché n'a pas encore touché le sol
	after: { key: string, at: number, duration: number, falling: boolean }?,
	landingStamp: unknown,
	-- Geste montré à cette image : la cible tenue y lit le sien
	playing: Playing?,
	-- Geste de cible tenue montré à l'image précédente, et ticks du fondu qui l'a suivi
	victim: Types.MoveAnimation?,
	-- Côté de son teneur où il a été pris (1 : vers +X), tant qu'il est tenu
	heldSide: number?,
	leaving: number,
	-- Numéro du coup reçu qui l'a fait lâcher par son teneur, tant que dure ce fondu
	released: number?,
	-- Ticks que prendra la sortie du geste d'état en cours ; vrai : la cible lâchée attend la fin de l'arrêt sur image
	exit: number,
	frozen: boolean,
}

local rigs: { [Model]: Rig } = setmetatable({}, { __mode = "k" }) :: any
-- Poses déjà converties en CFrame, par table de pose
local compiled: { [Types.Pose]: { [string]: CFrame } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de convertir une pose en données (degrés, studs) en transformations d'articulations
-- lorsqu'elle est jouée pour la première fois.
local function compile(pose: Types.Pose): { [string]: CFrame }
	local cached = compiled[pose]
	if cached then
		return cached
	end
	local result = {}
	for joint, values in pose do
		local rotation = CFrame.Angles(math.rad(values[1]), math.rad(values[2]), math.rad(values[3]))
		result[joint] = CFrame.new(values[4] or 0, values[5] or 0, values[6] or 0) * rotation
	end
	compiled[pose] = result
	return result
end

-- Cette méthode permet de retrouver ce qu'un modèle affiche lorsqu'on le pose : ses articulations, complétées à mesure
-- qu'elles arrivent chez le client (aucune pour le mannequin), et ses poses en cours.
local function rigOf(model: Model): Rig
	local rig = rigs[model]
	if rig then
		return rig
	end
	-- Mis à terre avant que ce client voie le modèle : une culbute ou un allongé durent encore, un relevé ne se rejoue pas
	local down, prone = Downed.parse(model:GetAttribute(DownConfig.ATTRIBUTE))
	local lasting = down == DownConfig.Kinds.Crash or down == DownConfig.Kinds.Tumble
	local created: Rig = {
		joints = RigJoints.track(model),
		pose = nil,
		weight = 0,
		hang = nil,
		move = nil,
		charging = false,
		charge = 0,
		riposteLag = nil,
		fade = MoveAnimation.newFade(),
		aerial = false,
		whole = false,
		contact = nil,
		landing = nil,
		rise = 0,
		clearance = math.huge,
		downStamp = model:GetAttribute(DownConfig.ATTRIBUTE),
		downKind = if lasting then down else nil,
		downProne = prone,
		downAt = os.clock() - DownConfig.CRASH_TICKS / MovementConfig.TICK_RATE,
		downFalling = false,
		downFlown = false,
		moveStamp = nil,
		moveSource = nil,
		moveStart = 0,
		movePaused = 0,
		pauseTill = 0,
		pauseRead = 0,
		freezeStamp = model:GetAttribute(CombatConfig.FREEZE_ATTRIBUTE),
		stunTicks = 0,
		stunStamp = nil,
		stunStart = 0,
		ledgeStamp = nil,
		ledgeKind = nil,
		ledgeStart = 0,
		memory = Gesture.newMemory(),
		look = 0,
		lookAt = -math.huge,
		shownLook = 0,
		hurt = {},
		freeze = 0,
		hurtPosition = nil,
		stillPosition = nil,
		departAt = nil,
		hurtRead = false,
		flown = false,
		shieldStamp = nil,
		shieldKind = nil,
		shieldStart = 0,
		blockTicks = 0,
		dizzyStart = nil,
		breakAt = nil,
		breakLag = 0,
		blockStart = -math.huge,
		grabStamp = nil,
		grabStart = 0,
		grabEnded = false,
		helplessStart = nil,
		-- Un recul annoncé avant que ce client voie le modèle ne se rejoue pas
		reboundStamp = model:GetAttribute(CombatConfig.REBOUND_ATTRIBUTE),
		reboundStart = 0,
		reboundLag = 0,
		reboundTicks = 0,
		after = nil,
		-- Une récupération annoncée avant qu'on ne l'affiche ne se rejoue pas
		landingStamp = model:GetAttribute(CombatConfig.LANDING_ATTRIBUTE),
		playing = nil,
		victim = nil,
		heldSide = nil,
		leaving = 0,
		released = nil,
		exit = 0,
		frozen = false,
	}
	rigs[model] = created
	return created
end

-- Déroulé minimal d'une pose minutée : préparation, fenêtre active, récupération (ticks), et la pose
type Timed = {
	startup: number,
	active: number,
	recovery: number,
	pose: Types.Pose?,
}

-- Cette méthode permet de décrire l'animation à montrer lorsqu'un coup est en cours : ses circonstances (`flags`) choisissent
-- sa variante, et passer de l'une à l'autre est un fondu, comme d'un geste à un autre. `facing` : regard du combattant avant qu'il
-- ne se retourne pendant ce coup.
local function play(
	move: Types.Move,
	animation: Types.MoveAnimation,
	flags: Gesture.Flags,
	facing: number,
	tick: number,
	charge: number,
	charging: boolean,
	source: unknown
): Playing
	local variant = MoveAnimation.pick(animation, flags)
	return {
		animation = variant,
		tick = tick,
		charge = charge,
		charging = charging,
		duration = Moves.duration(move, charge),
		source = if variant == animation then source else tostring(source) .. tostring(variant),
		prop = move.prop,
		facing = if variant.before then facing else nil,
		throwing = Moves.THROWS[move.id],
	}
end

-- Cette méthode permet de décrire un geste sans coup du kit (état de combat, petit coup du maintien) lorsqu'on le montre : il
-- tient tout le corps jusqu'à ce qu'un autre le remplace.
local function stand(animation: Types.MoveAnimation, moment: Gesture.Moment): Playing
	local variant = MoveAnimation.pick(animation, moment.flags)
	return {
		animation = variant,
		tick = MoveAnimation.tickIn(variant, moment.tick, moment.duration),
		charge = 0,
		charging = false,
		duration = math.huge,
		source = moment.key .. tostring(moment.seq) .. tostring(variant),
		prop = nil,
		facing = nil,
		hurt = moment.key == Fighter.States.Tumble or moment.key == Fighter.States.Stunned,
	}
end

-- Cette méthode permet de montrer un état de combat lorsqu'aucun coup ne l'emporte : son geste, ou à défaut sa pose provisoire.
local function show(character: CharacterTypes.Character, moment: Gesture.Moment): (Types.Pose?, number, Playing?)
	local gesture = if character.animations then character.animations[moment.key] else nil
	if gesture then
		local playing = stand(gesture, moment)
		if moment.tumbles and character.animations then
			playing.tumbles = true
			playing.stunned = moment.stunned
			playing.crash = character.animations[Fighter.States.Crash]
		end
		return nil, 0, playing
	end
	return character.poses[moment.key], 1
end

-- Cette méthode permet de calculer le poids de la pose d'un coup lorsque son tick est connu (charge non comprise) :
-- elle se met en place pendant la préparation, tient pendant la fenêtre active et se défait pendant la récupération.
local function moveWeight(move: Timed, tick: number): number
	if tick <= move.startup then
		return tick / move.startup
	elseif tick <= move.startup + move.active then
		return 1
	end
	return math.max(1 - (tick - move.startup - move.active) / math.max(move.recovery, 1), 0)
end

-- Cette méthode permet de lire une annonce du serveur ("numéro:valeur") lorsqu'un attribut de combat change ;
-- retourne la valeur, ou nil si l'attribut est vide ou mal formé.
local function parse(value: unknown): string?
	if typeof(value) ~= "string" then
		return nil
	end
	return string.match(value, "^%d+:(.+)$")
end

-- Cette méthode permet de donner le petit coup du maintien d'un personnage lorsqu'on le pose ; nil s'il n'en a pas.
local function pummelOf(character: CharacterTypes.Character): Types.Pummel?
	local grab = character.moves[Moves.Slots.Grab]
	return grab and grab.pummel
end

-- Cette méthode permet de choisir la pose du joueur local et son poids lorsqu'une image est rendue, d'après l'état
-- de sa simulation : coup en cours (son animation s'il en a une ; la riposte d'un contre compte comme un coup), petit
-- coup du maintien, sinon état de combat (coup reçu, il tient, il est tenu, esquive aérienne, chute impuissante...).
local function localPose(
	rig: Rig,
	state: Fighter.State,
	character: CharacterTypes.Character
): (Types.Pose?, number, Playing?)
	local move = Fighter.currentMove(state, character)
	local pummel = pummelOf(character)
	local moment = Gesture.ofState(state, rig.memory, CombatTuning.current())
	if move and move.animation then
		return nil,
			0,
			play(
				move,
				move.animation,
				moment.flags,
				-- Une roulade se retourne au départ, une projection arrière quand elle lâche sa cible
				if Moves.THROWS[move.id] and state.moveTick <= move.startup
					then state.body.facing
					else -state.body.facing,
				state.moveTick,
				state.charge,
				state.charging,
				-- Une projection refusée redevient la fin de la saisie sans nouveau départ : le geste change quand même
				move.id .. state.moveSeq
			)
	elseif move and state.charging then
		return move.chargePose or move.pose, 1
	elseif move then
		return move.pose, moveWeight(move, state.moveTick - state.charge)
	elseif state.pummelTick > 0 and pummel then
		if pummel.animation then
			return nil, 0, stand(pummel.animation, moment)
		end
		return pummel.pose, moveWeight(pummel, state.pummelTick)
	elseif not character.animations then
		return character.poses[state.name], 1
	end
	return show(character, moment)
end

-- Cette méthode permet de retrouver le déroulé d'un coup annoncé par le serveur pour un autre combattant lorsqu'on
-- le pose : un emplacement du kit, le petit coup du maintien, ou l'esquive aérienne (sa pose, sur sa durée, plus
-- longue dirigée que sur place).
local function announcedMove(character: CharacterTypes.Character, slot: string?): Timed?
	if not slot then
		return nil
	elseif slot == DefenseConfig.PUMMEL_MOVE then
		return pummelOf(character)
	elseif slot == DefenseConfig.AIR_DODGE_MOVE or slot == DefenseConfig.AIR_DODGE_DIRECTED_MOVE then
		local pose = character.poses[Fighter.States.AirDodge]
		local stats = CombatTuning.current().dodge
		local duration = if slot == DefenseConfig.AIR_DODGE_DIRECTED_MOVE
			then stats.airDirectedDuration
			else stats.airDuration
		return if pose then { startup = 2, active = math.max(duration - 4, 1), recovery = 2, pose = pose } else nil
	end
	return character.moves[slot]
end

-- État dont un combattant distant prend la pose pour chaque sorte d'annonce du rebord
local LEDGE_STATES = {
	[LedgeConfig.Kinds.Hang] = Fighter.States.LedgeHang,
	[LedgeConfig.Kinds.Climb] = Fighter.States.LedgeClimb,
	[LedgeConfig.Kinds.Attack] = Fighter.States.LedgeClimb,
	[LedgeConfig.Kinds.Roll] = Fighter.States.LedgeRoll,
	[LedgeConfig.Kinds.Jump] = Fighter.States.LedgeJump,
}

-- Cette méthode permet de donner le moment d'un combattant distant au rebord lorsqu'une image est rendue, d'après
-- l'annonce du serveur : accroché tant que l'annonce dure, puis la façon de le quitter pendant sa durée (réglages en
-- vigueur). Nil sans rien au rebord.
local function ledgeMoment(model: Model, rig: Rig, now: number): Gesture.Moment?
	local value = model:GetAttribute(LedgeConfig.ATTRIBUTE)
	if value ~= rig.ledgeStamp then
		rig.ledgeStamp = value
		rig.ledgeKind = if typeof(value) == "string" then string.match(value, "^%d+:(%a+)") else nil
		rig.ledgeStart = now
	end
	local kind = rig.ledgeKind
	local state = if kind then LEDGE_STATES[kind] else nil
	if not kind or not state then
		return nil
	end
	local elapsed = (now - rig.ledgeStart) * MovementConfig.TICK_RATE
	local duration = Ledge.actionTicks(kind, CombatTuning.current().ledge)
	if kind == LedgeConfig.Kinds.Hang then
		return { key = state, tick = elapsed + 1, duration = nil, flags = {}, seq = 0 }
	elseif elapsed > duration then
		return nil
	end
	return { key = state, tick = math.min(elapsed + 1, duration), duration = duration, flags = {}, seq = 0 }
end

-- Cette méthode permet de suivre le regard affiché d'un combattant distant lorsqu'une image est rendue : son dernier demi-tour
-- dit s'il a commencé sa roulade en se retournant.
local function readLook(rig: Rig, root: BasePart?, now: number)
	local x = if root then root.CFrame.LookVector.X else 0
	local look = if x < 0 then -1 else 1
	if root and look ~= rig.look then
		rig.lookAt = if rig.look == 0 then -math.huge else now
		rig.look = look
	end
end

-- Cette méthode permet de suivre le corps affiché d'un combattant distant depuis un coup reçu lorsqu'une image est rendue : il a
-- d'abord son élan d'avant, l'arrêt sur image l'immobilise, puis l'éjection part, plus tard que l'annonce (réseau). Son
-- déplacement dit alors s'il monte tout droit ; le côté, lui, est annoncé.
local function followBody(rig: Rig, root: BasePart?, now: number)
	if not root or rig.hurtRead then
		return
	end
	local position = root.Position
	local last = rig.hurtPosition
	rig.hurtPosition = position
	local from = rig.stillPosition
	local velocity = root.AssemblyLinearVelocity
	if not from then
		if last and (position - last).Magnitude < STILL_STEP then
			rig.stillPosition = position
		end
	elseif velocity.Magnitude < NUDGE_SPEED then
		-- Décalé sans élan : il attend là son éjection
		rig.stillPosition = position
	else
		local way = position - from
		if not rig.departAt and way.Magnitude > DEPART_DISTANCE then
			rig.departAt = now
		end
		if way.Magnitude > READ_DISTANCE then
			rig.hurtRead = true
			-- Un décalage a pu s'ajouter à ce chemin (issue #105) : c'est la vitesse affichée qui compte
			rig.hurt = Gesture.hurtFlags(rig.hurt.heavy, velocity.X, velocity.Y)
		end
	end
end

-- Cette méthode permet de donner le moment d'un combattant distant étourdi lorsqu'une image est rendue : force d'après la durée
-- annoncée, regard annoncé avec elle, montée d'après son vol dès qu'il part. L'arrêt sur image dure jusqu'à ce départ :
-- la culbute se voit en vol, pas au sol pendant le délai du réseau. Nil s'il n'est pas étourdi.
local function hurtMoment(
	model: Model,
	rig: Rig,
	character: CharacterTypes.Character,
	root: BasePart?,
	now: number
): Gesture.Moment?
	local stunStamp = model:GetAttribute(CombatConfig.STUN_ATTRIBUTE)
	if stunStamp ~= rig.stunStamp then
		rig.stunStamp = stunStamp
		local ticks, facing = StruckLook.parse(stunStamp)
		rig.stunTicks = ticks
		rig.look = facing or rig.look
		rig.stunStart = now
		local freeze = tonumber(parse(model:GetAttribute(CombatConfig.FREEZE_ATTRIBUTE))) or 0
		rig.freeze = math.clamp(freeze, 0, rig.stunTicks)
		rig.hurtPosition, rig.stillPosition, rig.departAt = nil, nil, nil
		rig.hurtRead = false
		rig.memory.seq += 1
		local heavy = rig.downKind == DownConfig.Kinds.Tumble
		rig.hurt = Gesture.hurtFlags(heavy, 0, 0)
	end
	local rate = MovementConfig.TICK_RATE
	local elapsed = (now - rig.stunStart) * rate
	local tick = elapsed + 1
	if character.animations and rig.stunTicks > 0 then
		followBody(rig, root, now)
		if rig.departAt then
			tick = rig.freeze + 1 + (now - rig.departAt) * rate
		elseif elapsed < rig.stunTicks + CombatConfig.BODY_LATE_TICKS then
			tick = math.min(tick, rig.freeze + 1)
		end
		-- Ce qu'il fait ensuite est annoncé avant que son corps y arrive : l'étourdissement ne le cache pas
		if
			elapsed >= rig.stunTicks
			and not rig.downFalling
			and math.max(rig.moveStart, rig.ledgeStart, rig.shieldStart) > rig.stunStart
		then
			return nil
		end
	end
	-- Mis à terre : il culbute jusqu'au sol, étourdissement fini compris
	local tumbling = character.animations ~= nil and (rig.downKind == DownConfig.Kinds.Tumble or rig.downFalling)
	if rig.stunTicks <= 0 or (tick >= rig.stunTicks + 1 and not tumbling) then
		return nil
	end
	-- Parti en culbute, il y reste jusqu'à l'annonce de sa chute, même au ras du sol
	local airborne = rig.clearance > AIRBORNE_HEIGHT
	rig.downFlown = tumbling and (rig.downFlown or airborne)
	airborne = airborne or rig.downFlown
	local flags = table.clone(rig.hurt)
	flags.air = airborne
	return {
		key = if airborne then Fighter.States.Tumble else Fighter.States.Stunned,
		tick = tick,
		duration = rig.stunTicks,
		flags = flags,
		seq = rig.memory.seq,
		stunned = rig.stunTicks,
		tumbles = tumbling and airborne,
	}
end

-- Cette méthode permet de retenir la situation au sol annoncée par le serveur pour un combattant distant lorsqu'une image est
-- rendue. Elle devance le corps affiché : il finit d'abord de tomber (LANDING_WAIT_TICKS au plus).
local function readDown(model: Model, rig: Rig, now: number)
	local value = model:GetAttribute(DownConfig.ATTRIBUTE)
	if value ~= rig.downStamp then
		local was = rig.downKind
		rig.downStamp = value
		rig.downKind, rig.downProne = Downed.parse(value)
		rig.downAt = now
		rig.downFlown = rig.downFlown and rig.downKind ~= DownConfig.Kinds.Tumble
		rig.downFalling = Downed.isFlying(was) and rig.downKind ~= nil and rig.downKind ~= was
		if rig.downKind == DownConfig.Kinds.BreakFly then
			-- Cassé par un coup, il attend la fin de sa pause ; usé jusqu'au bout, il part aussitôt
			rig.breakAt = now
			rig.breakLag = math.max(rig.pauseTill - now, 0) * MovementConfig.TICK_RATE
		elseif not Downed.isBreak(rig.downKind) then
			rig.breakAt = nil
		end
	end
	if rig.downFalling then
		local waited = (now - rig.downAt) * MovementConfig.TICK_RATE
		if rig.clearance < AIRBORNE_HEIGHT or waited > CombatConfig.LANDING_WAIT_TICKS then
			rig.downFalling, rig.downAt = false, now
		end
	end
end

-- Cette méthode permet de donner le moment d'un combattant distant mis à terre lorsqu'une image est rendue : écrasé, allongé, ou en
-- train de se relever. Nil s'il ne l'est pas, culbute encore, ou attaque en se relevant.
local function downMoment(rig: Rig, now: number): Gesture.Moment?
	local kind = rig.downKind
	if rig.breakAt and (kind == DownConfig.Kinds.BreakFly or rig.downFalling) then
		-- Bouclier cassé : il culbute jusqu'à ce que son corps affiché touche le sol, la pause du coup d'abord
		local ticks = (now - rig.breakAt) * MovementConfig.TICK_RATE - rig.breakLag
		return {
			key = Fighter.States.Tumble,
			tick = math.max(ticks, 0) + 1,
			duration = nil,
			flags = { heavy = true, air = true },
			seq = rig.breakAt,
			stunned = 0,
			tumbles = true,
		}
	end
	if not kind or kind == DownConfig.Kinds.Tumble or rig.downFalling then
		return nil
	end
	local key, tick, duration = Downed.shown(kind, (now - rig.downAt) * MovementConfig.TICK_RATE + 1)
	if not key then
		return nil
	end
	local flags = { prone = rig.downProne, backward = Downed.BACKWARD[kind] == true }
	return { key = key, tick = tick, duration = duration, flags = flags, seq = rig.downStamp }
end

-- Cette méthode permet de retenir la récupération d'un combattant distant lorsqu'une annonce prend fin : le serveur ne la dit
-- pas, mais la fin de ce qu'il faisait suffit à la connaître. Rien pour une durée nulle.
local function recover(rig: Rig, key: string, duration: number, now: number)
	if duration > 0 then
		rig.after = { key = key, at = now, duration = duration, falling = false }
	end
end

-- Cette méthode permet de donner le moment du bouclier d'un combattant distant lorsqu'une image est rendue : cassé, levé, ou
-- frappé (une nouvelle réserve annoncée pendant qu'il est levé est un coup bloqué). Nil sans bouclier.
local function shieldMoment(model: Model, rig: Rig, now: number): Gesture.Moment?
	local kind, _, more = ShieldDisplay.remoteStatus(model, now)
	local stamp = model:GetAttribute(ShieldConfig.ATTRIBUTE)
	local fresh = stamp ~= rig.shieldStamp
	if stamp ~= rig.shieldStamp or kind ~= rig.shieldKind then
		if kind == ShieldConfig.KIND_UP and fresh and more > 0 then
			rig.blockStart, rig.blockTicks = now, more
			rig.memory.seq += 1
			rig.shieldStart = if rig.shieldKind == kind then rig.shieldStart else now
		elseif kind ~= rig.shieldKind then
			rig.shieldStart = now
			if rig.shieldKind == ShieldConfig.KIND_UP and not kind then
				recover(rig, Fighter.States.ShieldDrop, CombatTuning.current().shield.dropLag, now)
			end
		end
		rig.shieldStamp, rig.shieldKind = stamp, kind
	end
	if not kind then
		return nil
	end
	local rate = MovementConfig.TICK_RATE
	if kind == ShieldConfig.KIND_BREAK then
		-- Sonné : compté depuis qu'il est relevé, ses gestes au sol passent avant
		if more <= 0 then
			rig.dizzyStart = rig.dizzyStart or now
		else
			rig.dizzyStart = nil
		end
		local since = (now - (rig.dizzyStart or now)) * rate + 1
		return { key = Fighter.States.ShieldBreak, tick = since, duration = nil, flags = {}, seq = rig.memory.seq }
	end
	rig.dizzyStart = nil
	if more > 0 then
		local since = (now - rig.blockStart) * rate + 1
		local key = Fighter.States.ShieldStun
		return { key = key, tick = since, duration = rig.blockTicks, flags = {}, seq = rig.memory.seq }
	end
	local tick = (now - rig.shieldStart) * rate + 1
	return { key = Fighter.States.Shield, tick = tick, duration = nil, flags = {}, seq = rig.memory.seq }
end

-- Cette méthode permet de retenir la récupération d'un combattant distant lorsque le serveur annonce que l'atterrissage a
-- interrompu son coup (issue #96) ; sans annonce, il s'est posé sans rien devoir. Une annonce nulle y met fin.
local function readLanding(model: Model, rig: Rig, now: number)
	local stamp = model:GetAttribute(CombatConfig.LANDING_ATTRIBUTE)
	if stamp ~= rig.landingStamp then
		rig.landingStamp = stamp
		local duration = tonumber(parse(stamp)) or 0
		rig.after = if duration > 0
			then { key = Fighter.States.AttackLand, at = now, duration = duration, falling = true }
			else nil
	end
end

-- Cette méthode permet de retenir le coup annoncé par le serveur pour un combattant distant lorsqu'une image est rendue : son
-- heure est celle de l'arrivée de l'annonce, même si autre chose (la fin d'une remontée) l'empêche encore de se voir.
local function readMove(model: Model, rig: Rig, now: number)
	local tickRate = MovementConfig.TICK_RATE
	local moveStamp = model:GetAttribute(CombatConfig.MOVE_ATTRIBUTE)
	if moveStamp ~= rig.moveStamp then
		rig.moveStamp = moveStamp
		local announced = parse(moveStamp)
		local slot, suffix = string.match(announced or "", "^([^:]+):?(.*)$")
		if slot then
			rig.after = nil
		end
		local released = rig.charging and slot == rig.move and suffix ~= CombatConfig.MOVE_CHARGE_SUFFIX
		-- Le smash part de la pose où sa charge s'est arrêtée
		rig.charge = if released
			then math.clamp((now - rig.moveStart) * tickRate, 0, CombatConfig.SMASH_CHARGE_MAX_TICKS)
			else 0
		if not released then
			rig.moveSource = moveStamp
		end
		rig.move = slot
		rig.charging = suffix == CombatConfig.MOVE_CHARGE_SUFFIX
		rig.riposteLag = Counter.parseSuffix(suffix)
		rig.moveStart = now
		rig.movePaused, rig.pauseTill, rig.pauseRead = 0, 0, now
		rig.flown = false
	end
end

-- Cette méthode permet de figer le coup d'un combattant distant lorsqu'il touche (issue #78) : son geste attend la fin de chaque arrêt sur
-- image annoncé, un coup multiple en compte un par coup porté. Déjà figé, il ne l'est que plus longtemps, comme chez lui.
local function readFreeze(model: Model, rig: Rig, now: number)
	rig.movePaused += math.max(math.min(now, rig.pauseTill) - rig.pauseRead, 0)
	rig.pauseRead = now
	local freezeStamp = model:GetAttribute(CombatConfig.FREEZE_ATTRIBUTE)
	if freezeStamp ~= rig.freezeStamp then
		rig.freezeStamp = freezeStamp
		local ticks = tonumber(parse(freezeStamp)) or 0
		rig.pauseTill = math.max(rig.pauseTill, now + ticks / MovementConfig.TICK_RATE)
	end
end

-- Cette méthode permet de donner le moment du recul d'un combattant distant dont l'attaque vient d'être annulée lorsqu'une image
-- est rendue : la pause, puis la glisse. Nil une fois fini, tombé du bord, ou reparti sur un autre coup.
local function reboundMoment(model: Model, rig: Rig, now: number): Gesture.Moment?
	local stamp = model:GetAttribute(CombatConfig.REBOUND_ATTRIBUTE)
	if stamp ~= rig.reboundStamp then
		local lag, ticks = string.match(parse(stamp) or "", "^(%d+):(%d+)$")
		rig.reboundStamp, rig.reboundStart = stamp, now
		rig.reboundLag, rig.reboundTicks = tonumber(lag) or 0, tonumber(ticks) or 0
	end
	local tick = (now - rig.reboundStart) * MovementConfig.TICK_RATE + 1 - rig.reboundLag
	local resumed = rig.move ~= nil and rig.moveStart > rig.reboundStart
	if tick > rig.reboundTicks or resumed or rig.clearance > AIRBORNE_HEIGHT then
		-- Fini pour de bon : reposé ailleurs, il ne reprend pas
		rig.reboundTicks = 0
		return nil
	end
	return {
		key = Fighter.States.Rebound,
		tick = math.max(tick, 1),
		duration = rig.reboundTicks,
		flags = {},
		seq = rig.reboundStart,
	}
end

-- Cette méthode permet de retenir la prise annoncée d'un combattant distant lorsqu'une image est rendue : ce qu'il était avant, et
-- depuis quand.
local function readGrab(model: Model, rig: Rig, now: number)
	local stamp = model:GetAttribute(DefenseConfig.GRAB_ATTRIBUTE)
	if stamp ~= rig.grabStamp then
		rig.grabEnded = parse(rig.grabStamp) ~= nil and parse(stamp) == nil
		-- Une projection finit la prise de son auteur sans qu'il ait lâché
		if rig.move and Moves.THROWS[rig.move] and rig.moveStart > rig.grabStart then
			rig.grabEnded = false
		end
		rig.grabStamp = stamp
		rig.grabStart = now
	else
		rig.grabEnded = false
	end
end

-- Cette méthode permet de savoir si une prise finit parce que la cible vient d'être frappée lorsqu'on cherche pourquoi un teneur
-- a lâché : il reprend alors la main aussitôt.
local function targetStruck(model: Model, now: number): boolean
	local root = model:FindFirstChild("HumanoidRootPart")
	for other, rig in rigs do
		local otherRoot = if other ~= model and root then other:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") and otherRoot and otherRoot:IsA("BasePart") then
			local grab = CharacterRegistry.of(model).moves[Moves.Slots.Grab]
			local reach = (grab and grab.holdDistance or 0) + 2 * HOLD_TOLERANCE
			local near = math.abs(root.Position.X - otherRoot.Position.X) < reach
			local stunned = other:GetAttribute(CombatConfig.STUN_ATTRIBUTE)
			if near and stunned ~= nil and (stunned ~= rig.stunStamp or rig.stunStart == now) then
				return true
			end
		end
	end
	return false
end

-- Cette méthode permet de déduire d'une annonce qui finit la récupération d'un combattant distant lorsqu'une image est rendue :
-- prise lâchée, chute impuissante finie au sol. Lue avant tout le reste : un coup reçu ou un rebord y met fin sans récupération,
-- et abandonne aussi le coup annoncé avant lui.
local function readEnds(model: Model, rig: Rig, hurt: boolean, now: number)
	local grounded = rig.clearance < AIRBORNE_HEIGHT
	if rig.grabEnded and not hurt and not targetStruck(model, now) then
		recover(rig, Fighter.States.GrabRelease, CombatTuning.current().grab.releaseLag, now)
	end
	if model:GetAttribute(CombatConfig.HELPLESS_ATTRIBUTE) == true then
		rig.helplessStart = rig.helplessStart or now
	elseif rig.helplessStart then
		rig.helplessStart = nil
		if grounded and not hurt then
			recover(rig, Fighter.States.AttackLand, SpecialConfig.HELPLESS_LANDING_TICKS, now)
		end
	end
	if hurt and rig.moveStart <= rig.stunStart then
		rig.move = nil
	end
end

-- Cette méthode permet de choisir la pose d'un combattant distant et son poids lorsqu'une image est rendue,
-- d'après les annonces du serveur : étourdissement en cours, sinon bouclier (cassé ou levé), sinon recul, sinon rebord
-- (accroché, ou la façon de le quitter), sinon coup en cours (petit coup du maintien et esquive aérienne compris),
-- sinon prise (il tient, il est tenu), sinon chute impuissante, minutés sur l'horloge locale.
local function remotePose(
	model: Model,
	rig: Rig,
	character: CharacterTypes.Character,
	now: number
): (Types.Pose?, number, Playing?)
	local tickRate = MovementConfig.TICK_RATE
	local part = model:FindFirstChild("HumanoidRootPart")
	local root = if part and part:IsA("BasePart") then part else nil
	-- Avant le coup : celui qu'il a lancé depuis y met fin
	readLanding(model, rig, now)
	readMove(model, rig, now)
	readFreeze(model, rig, now)
	readLook(rig, root, now)
	readGrab(model, rig, now)
	readDown(model, rig, now)
	local down = if character.animations then downMoment(rig, now) else nil
	local hurt = if down then nil else hurtMoment(model, rig, character, root, now)
	local shield = shieldMoment(model, rig, now)
	local rebound = reboundMoment(model, rig, now)
	if character.animations then
		readEnds(model, rig, hurt ~= nil or down ~= nil, now)
	end
	local grab = parse(rig.grabStamp)
	local grabbed = grab == DefenseConfig.KIND_HOLD or grab == DefenseConfig.KIND_HELD
	if hurt or shield or down then
		rig.after = nil
	end
	-- Sur son socle, rien d'autre ne se montre : couché, il se relève, puis le repos
	local reborn = RebirthDisplay.tickOf(model)
	if reborn then
		local moment = Gesture.ofRebirth(reborn)
		if moment then
			return show(character, moment)
		end
		return nil, 0
	elseif down then
		return show(character, down)
	elseif hurt then
		-- Sans gestes, un combattant étourdi n'a qu'une pose, au sol comme en l'air
		if not character.animations then
			hurt.key = Fighter.States.Tumble
		end
		return show(character, hurt)
	elseif shield then
		return show(character, shield)
	elseif rebound then
		return show(character, rebound)
	end

	-- L'attaque de remontée est annoncée pendant que la remontée se termine : elle l'emporte
	local onLedge = ledgeMoment(model, rig, now)
	if onLedge and not (rig.move and rig.moveStart > rig.ledgeStart) then
		if character.animations then
			-- L'accroche a mis fin à ce qu'il faisait : une esquive ne reprend pas après
			rig.move = nil
		end
		return show(character, onLedge)
	end

	-- Une saisie qui réussit n'annonce pas la fin de son coup : le maintien, plus récent, l'emporte
	if grabbed and character.animations and rig.grabStart >= rig.moveStart then
		local key = if grab == DefenseConfig.KIND_HOLD then Fighter.States.Hold else Fighter.States.Held
		local since = (now - rig.grabStart) * tickRate + 1
		return show(character, { key = key, tick = since, duration = nil, flags = {}, seq = 0 })
	end

	-- Riposte d'un contre : sa pose, minutée depuis la fin de l'arrêt sur image
	local riposte = if rig.riposteLag and rig.move then Counter.riposteOf(character.moves[rig.move]) else nil
	local own = (now - rig.moveStart) * tickRate + 1
	local pummel = if rig.move == DefenseConfig.PUMMEL_MOVE then pummelOf(character) else nil
	if pummel and pummel.animation and own <= pummel.startup + pummel.active + pummel.recovery then
		local moment = { key = Fighter.States.Pummel, tick = own, duration = nil, flags = {}, seq = rig.moveStamp }
		return nil, 0, stand(pummel.animation, moment)
	end
	local dodge = if character.animations then character.animations[Fighter.States.AirDodge] else nil
	if dodge and (rig.move == DefenseConfig.AIR_DODGE_MOVE or rig.move == DefenseConfig.AIR_DODGE_DIRECTED_MOVE) then
		local stats = CombatTuning.current().dodge
		local directed = rig.move == DefenseConfig.AIR_DODGE_DIRECTED_MOVE
		local duration = if directed then stats.airDirectedDuration else stats.airDuration
		rig.flown = rig.flown or rig.clearance > AIRBORNE_HEIGHT
		if own > duration then
			-- Finie en l'air : ce qui suit, jusqu'au sol, n'est plus elle
			rig.move = nil
		elseif
			rig.clearance < AIRBORNE_HEIGHT
			and (not root or math.abs(root.AssemblyLinearVelocity.Y) < 1)
			and (rig.flown or own > DODGE_GRACE_TICKS)
		then
			-- L'atterrissage l'interrompt, sans annonce ; la réception suit
			rig.move = nil
			recover(rig, Fighter.States.DodgeLand, stats.airLandingLag, now)
		else
			local moment = { key = Fighter.States.AirDodge, tick = own, duration = nil, flags = {}, seq = 0 }
			return nil, 0, stand(dodge, moment)
		end
	end
	local move = riposte or announcedMove(character, rig.move)
	-- Smash en charge : sa pose tient jusqu'à l'annonce du départ du coup (au plus la charge pleine, marge comprise)
	local chargeLimit = CombatConfig.SMASH_CHARGE_MAX_TICKS + CombatConfig.CHARGE_TOLERANCE_TICKS
	local kitMove = if rig.move then character.moves[rig.move] else nil
	local animation = if kitMove and not riposte then kitMove.animation else nil
	if kitMove and animation then
		local elapsed = (now - rig.moveStart - (if rig.charging then 0 else rig.movePaused)) * tickRate
		local duration = Moves.duration(kitMove, rig.charge)
		local tick = if rig.charging then elapsed else rig.charge + elapsed + 1
		if (rig.charging and elapsed < chargeLimit) or (not rig.charging and tick < duration) then
			-- Roulade avant : son modèle fait volte-face au départ. L'élan ne le dit pas : il peut être celui d'avant
			local turned = rig.lookAt > rig.moveStart - TURN_EARLY and rig.lookAt < rig.moveStart + TURN_LATE
			-- Projection arrière : son modèle se retourne quand il lâche sa cible
			local ahead = Moves.THROWS[kitMove.id] and rig.lookAt < rig.moveStart + TURN_LATE
			return nil,
				0,
				play(
					kitMove,
					animation,
					{ air = rig.clearance > AIRBORNE_HEIGHT, turned = turned, prone = rig.downProne },
					if ahead then rig.look else -rig.look,
					tick,
					if rig.charging then tick else rig.charge,
					rig.charging,
					rig.moveSource
				)
		end
		move = nil
	end
	local chargePose = if kitMove then kitMove.chargePose else nil
	if move and rig.charging and (now - rig.moveStart) * tickRate < chargeLimit then
		return chargePose or move.pose, 1
	elseif move and not rig.charging then
		-- La riposte part après l'arrêt sur image du coup encaissé, déjà compté
		local paused = if rig.riposteLag then rig.riposteLag else rig.movePaused * tickRate
		local tick = math.max((now - rig.moveStart) * tickRate + 1 - paused, 0)
		if tick <= move.startup + move.active + move.recovery then
			return move.pose, moveWeight(move, tick)
		end
	end

	if grabbed then
		local key = if grab == DefenseConfig.KIND_HOLD then Fighter.States.Hold else Fighter.States.Held
		return show(
			character,
			{ key = key, tick = (now - rig.grabStart) * tickRate + 1, duration = nil, flags = {}, seq = 0 }
		)
	end
	if model:GetAttribute(CombatConfig.HELPLESS_ATTRIBUTE) == true then
		return show(character, {
			key = Fighter.States.Helpless,
			tick = (now - (rig.helplessStart or now)) * tickRate + 1,
			duration = nil,
			flags = {},
			seq = 0,
		})
	end
	local after = rig.after
	if after and character.animations then
		local landed = rig.clearance < AIRBORNE_HEIGHT
		if after.falling and landed then
			after.falling, after.at = false, now
		end
		local tick = (now - after.at) * tickRate + 1
		if landed and tick <= after.duration then
			return show(character, { key = after.key, tick = tick, duration = after.duration, flags = {}, seq = 0 })
		elseif not after.falling or tick > CombatConfig.LANDING_WAIT_TICKS then
			rig.after = nil
		end
	end
	return nil, 0
end

-- Cette méthode permet de donner les transformations voulues lorsqu'une image est rendue : l'animation du coup, mêlée à
-- celle de fond selon son poids, et ce dont il décolle du sol. `root` : pièce racine du modèle, pour un geste décrit selon le regard d'avant
-- ou une cible tenue.
local function playingTarget(
	playing: Playing,
	shown: { [string]: CFrame },
	root: BasePart?
): ({ [string]: CFrame }, number)
	local animation = playing.animation
	local pose = MoveAnimation.sample(animation, playing.tick, playing.charge, playing.charging)
	local weight = if playing.charging then 1 else MoveAnimation.weight(animation, playing.tick, playing.duration)
	local target = {}
	local since = playing.tick - (playing.stunned or math.huge)
	if playing.tumbles and animation.fall and since > 0 then
		-- Étourdissement fini : la vrille s'arrête là où elle en était et bascule dans la culbute
		local upright = MoveAnimation.sample(animation, playing.tick - since)
		local tumbling = MoveAnimation.sample(animation.fall, playing.tick)
		pose = Downed.topple(upright, tumbling, playing.tick, since)
	end
	if playing.tumbles and playing.crash and playing.left then
		-- Il culbute : près du sol, il se met à plat pour y arriver dans la première pose de son écrasement
		local at = playing.tick + playing.left
		local flat = MoveAnimation.pick(playing.crash, { prone = playing.prone == true }).keys[1].pose
		local turn = Downed.rotation(playing.tick) - Downed.rotation(at)
		pose = Downed.settle(pose, flat, turn, playing.left)
	end
	local joints = BodyPose.solve(pose, animation.legs)
	if playing.facing and root then
		joints.Root = Gesture.facing(root.CFrame, playing.facing) * joints.Root
	end
	if playing.apart and root then
		joints.Root = CFrame.new(root.CFrame:VectorToObjectSpace(playing.apart)) * joints.Root
	end
	for name, transform in joints do
		local under = shown[name]
		target[name] = if under then under:Lerp(transform, weight) else transform
	end
	return target, pose.rise or 0
end

-- Cette méthode permet de donner la hauteur d'un combattant au-dessus du bloc sous lui, là où ce client le verra à la prochaine
-- image dessinée (`step` : secondes entre deux images), lorsqu'un coup aérien descend vers le sol ; infinie dans le vide. Annoncé à
-- terre par le serveur, il y est posé même si sa racine passe dessous.
local function clearanceOf(model: Model, rig: Rig, stage: StageTypes.Stage, step: number): number
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		return math.huge
	elseif RebirthDisplay.tickOf(model) then
		-- Posé sur son socle, que le stage ne connaît pas
		return 0
	end
	local halfWidth = CharacterRegistry.of(model).movement.bodyHalfWidth
	local x, y, vy = root.Position.X, root.Position.Y - rootHeight, root.AssemblyLinearVelocity.Y
	local down = rig.downKind ~= nil and not Downed.isFlying(rig.downKind) and rig.contact ~= nil
	if down and model ~= Players.LocalPlayer.Character then
		return Downed.shownHeight(stage, x, y, halfWidth, vy, step * LANDING_FRAMES, not rig.downFalling)
	end
	local height = StageGeometry.heightAbove(stage, x, y, halfWidth)
	return MoveAnimation.clearanceAhead(height, vy, step)
end

-- Cette méthode permet de prévoir dans combien de ticks un corps qui culbute touchera le sol lorsqu'une image est rendue, d'après la
-- place et la vitesse qu'il montre.
local function ticksToGround(model: Model, clearance: number, stunned: boolean): number?
	local root = model:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local gravity, maxFall = Downed.fallOf(CharacterRegistry.of(model).movement, stunned)
	return Downed.ticksToGround(clearance, root.AssemblyLinearVelocity.Y, gravity, maxFall)
end

-- Cette méthode permet de choisir le côté sur lequel un corps qui culbute se met à plat lorsqu'une image est rendue : celui que le
-- serveur a annoncé si le corps affiché finit de tomber, sinon celui que donne sa rotation, prévu une fois et gardé.
local function landingSide(rig: Rig, playing: Playing): boolean?
	local left = playing.left
	if not playing.tumbles or not left or left >= DownConfig.SETTLE_TICKS then
		rig.landing = nil
	elseif rig.downFalling then
		rig.landing = rig.downProne
	elseif rig.landing == nil then
		rig.landing = Downed.isProne(playing.tick + left)
	end
	return rig.landing
end

-- Cette méthode permet de garder la silhouette d'un corps lorsqu'un coup vient de tourner son modèle : le geste d'avant se lit en miroir,
-- l'avance et le penché restent du même côté à l'écran. Une cible projetée en arrière part ainsi des mains qui la tenaient.
local function mirrored(shown: { [string]: CFrame }): { [string]: CFrame }
	local result = {}
	for name, transform in shown do
		local x, y, z, xx, xy, xz, yx, yy, yz, zx, zy, zz = transform:GetComponents()
		result[name] = CFrame.new(x, y, -z, xx, xy, -xz, yx, yy, -yz, -zx, -zy, zz)
	end
	return result
end

-- Cette méthode permet de mener les fondus d'un modèle lorsqu'une image est rendue : une animation de coup remplace la pose
-- provisoire et part de la dernière image affichée, ce qui la suit aussi. Sans animation ni fondu en cours, rien n'est lu.
-- `look` : regard du modèle.
local function applyPlaying(rig: Rig, playing: Playing?, dt: number, model: Model, look: number)
	local fade = rig.fade
	local turned = rig.shownLook == -look
	rig.shownLook = look
	if not playing and fade.source == nil and not fade.from then
		return
	end
	local shown = {}
	for name, joint in rig.joints do
		shown[name] = (joint :: any).Transform
	end
	if playing then
		rig.pose, rig.weight = nil, 0
		rig.aerial = playing.animation.legs == BodyPose.Legs.Air
		rig.whole = playing.animation.whole == true
		-- Un corps qui culbute arrive au sol comme il s'y écrase
		rig.contact = playing.animation.contact or (if playing.tumbles then MoveAnimation.Contacts.Clear else nil)
		if next(fade.shown) == nil then
			-- Rien n'a été posé à l'image précédente : le corps quitte l'animation de fond
			fade.shown = shown
		end
		if turned and playing.hurt then
			fade.shown = mirrored(fade.shown)
		end
	end
	local target = shown
	if playing then
		local stunned = playing.tick <= (playing.stunned or 0)
		playing.left = if playing.tumbles then ticksToGround(model, rig.clearance, stunned) else nil
		playing.prone = landingSide(rig, playing)
		local root = if playing.facing or playing.apart then model:FindFirstChild("HumanoidRootPart") else nil
		target, rig.rise = playingTarget(playing, shown, if root and root:IsA("BasePart") then root else nil)
	end
	local length = if playing
		then playing.animation.enter or MoveAnimation.ENTER_TICKS
		else MoveAnimation.INTERRUPT_TICKS
	-- Ce qui suit un geste d'état y met `leave` ticks : un corps qui culbutait se redresse, une cible lâchée par son teneur part
	-- d'où il la tenait. Un nouveau geste ne l'attend pas, sauf pour cette cible
	local source = if playing then playing.source else nil
	if source ~= fade.source then
		local hurt = playing ~= nil and playing.hurt == true
		local held = if rig.victim then rig.victim.leave or 0 else nil
		rig.frozen = held ~= nil and held > 0 and hurt
		if held then
			rig.leaving = held
			rig.released = if hurt then rig.memory.seq else nil
		elseif hurt and fade.from and rig.released == rig.memory.seq then
			-- Lâchée, elle décolle avant la fin de ce fondu : il continue vers le geste en vol. Un autre coup, lui, se voit aussitôt
			rig.leaving = fade.length - fade.elapsed
		else
			rig.leaving = if playing then 0 else rig.exit
			rig.released = nil
		end
	end
	length = math.max(length, rig.leaving)
	rig.victim = if playing and playing.held then playing.animation else nil
	if playing then
		rig.exit = if playing.duration == math.huge then playing.animation.leave or 0 else 0
	end
	local ticks = dt * MovementConfig.TICK_RATE
	if rig.frozen and source == fade.source then
		-- Figée par l'arrêt sur image, elle reste dans ses mains
		local root = model:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and root.AssemblyLinearVelocity.Magnitude < 1 then
			ticks = 0
		else
			rig.frozen = false
		end
	end
	local image = MoveAnimation.fade(fade, source, target, length, ticks)
	-- Pendant un fondu aussi : entre des jambes libres et des pieds posés, le mélange plonge
	if rig.contact then
		image = MoveAnimation.onGround(image, rig.clearance, rig.contact, if playing then rig.rise else 0)
	elseif rig.aerial or fade.from then
		image = MoveAnimation.aboveGround(image, rig.clearance, rig.whole)
	end
	for name, transform in image do
		local joint = rig.joints[name] :: any
		if joint then
			joint.Transform = transform
		end
	end
	if not playing and not fade.from then
		fade.shown = {}
		rig.contact = nil
	end
end

-- Cette méthode permet de montrer l'accessoire du coup en cours lorsqu'une image est rendue ; sans coup, il est rangé.
local function showProp(model: Model, playing: Playing?)
	if playing then
		PropDisplay.show(model, playing.prop, playing.tick - playing.charge, playing.duration - playing.charge)
	else
		PropDisplay.show(model, nil, 0, 0)
	end
end

-- Cette méthode permet d'appliquer la pose provisoire d'un modèle lorsqu'une image est rendue, après l'Animator : chaque
-- articulation de la pose est tournée vers elle selon le poids, les autres gardent l'animation.
local function apply(rig: Rig, pose: Types.Pose?, weight: number, dt: number)
	local target = if pose then weight else 0
	if pose then
		rig.pose = compile(pose)
	end
	local maxDelta = dt / BLEND_TIME
	rig.weight = if rig.weight < target
		then math.min(rig.weight + maxDelta, target)
		else math.max(rig.weight - maxDelta, target)
	local playing = rig.pose
	if not playing or rig.weight <= 0 then
		rig.pose = if pose then rig.pose else nil
		rig.hang = if pose then rig.hang else nil
		return
	end
	for name, transform in playing do
		local joint = rig.joints[name] :: any
		if joint then
			joint.Transform = (joint.Transform :: CFrame):Lerp(transform, rig.weight)
		end
	end
	local pelvis = if rig.hang then rig.joints.Root :: any else nil
	if pelvis and rig.hang then
		pelvis.Transform = (pelvis.Transform :: CFrame):Lerp(rig.hang, rig.weight)
	end
end

-- Cette méthode permet de pendre un combattant tenu par un hameçon lorsqu'une image est rendue : sa pose de proie remplace celle
-- d'un combattant tenu à la main, et son bassin suit l'hameçon.
local function hangPose(model: Model, rig: Rig, character: CharacterTypes.Character, pose: Types.Pose?): Types.Pose?
	if not pose or pose ~= character.poses[Fighter.States.Held] then
		if pose then
			rig.hang = nil
		end
		return pose
	end
	rig.hang = HookedPrey.rootOf(model)
	return if rig.hang then character.poses.Hooked or pose else pose
end

-- Cette méthode permet de donner la hauteur de la racine d'un modèle au-dessus de ses pieds lorsqu'on compare deux combattants.
local function heightOf(model: Model): number
	local height = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	return if typeof(height) == "number" then height else 0
end

-- Cette méthode permet de donner le geste d'une cible tenue lorsque celui de son teneur le prévoit (`victim`) : les deux corps
-- suivent alors les mêmes ticks. Le teneur est celui dont elle est le plus près de la place de maintien. La prise l'y met d'un coup, et ce
-- déplacement arrive jusqu'à une demi-seconde plus tard chez les autres : l'écart est rendu (`apart`) pour la dessiner déjà dans ses mains.
local function heldGesture(model: Model): Playing?
	local root = model:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local own = rigs[model]
	-- Il s'envole déjà : la fin de la prise arrive après, il n'est plus ramené dans les mains
	local leaves = root.AssemblyLinearVelocity.Magnitude > NUDGE_SPEED
	local best, found = if leaves then HOLD_TOLERANCE else DrawnConfig.HOOK_REACH, nil :: Playing?
	local kept = nil
	for other, rig in rigs do
		local playing = rig.playing
		local victim = playing and playing.animation.victim
		local holder = if victim and other ~= model then other:FindFirstChild("HumanoidRootPart") else nil
		if playing and victim and holder and holder:IsA("BasePart") then
			local grab = CharacterRegistry.of(other).moves[Moves.Slots.Grab]
			-- Elle reste du côté où il l'a prise : il se retourne en la lâchant (projection arrière), et son modèle tourne en retard
			local side = (own and own.heldSide) or (if root.Position.X < holder.Position.X then -1 else 1)
			local hold = grab and grab.holdDistance or 0
			-- De pieds à pieds : la racine n'est pas à la même hauteur chez tous
			local heights = heightOf(model) - heightOf(other)
			local apart = Vector3.new(
				holder.Position.X + side * hold - root.Position.X,
				holder.Position.Y - root.Position.Y + heights,
				0
			)
			local gap = math.abs(apart.X) + math.abs(apart.Y)
			if gap < best then
				best, kept = gap, side
				found = {
					animation = victim,
					tick = playing.tick,
					charge = 0,
					charging = false,
					duration = math.huge,
					source = "tenu" .. tostring(playing.source),
					prop = nil,
					facing = nil,
					held = true,
					throwing = playing.throwing,
					apart = apart,
				}
			end
		end
	end
	if own and kept then
		own.heldSide = kept
	end
	return found
end

-- Cette méthode permet de donner la place d'une cible pendant qu'un corps articulé la projette lorsqu'elle est dessinée : avance et hauteur de
-- ses hanches dans son repère, puis direction de son buste (avance, hauteur), et l'écart (studs, monde) entre sa place vue et celle où elle
-- est tenue. Nil sinon.
function PoseController.thrownBody(model: Model): (number?, number, number, number, Vector3)
	if parse(model:GetAttribute(DefenseConfig.GRAB_ATTRIBUTE)) ~= DefenseConfig.KIND_HELD then
		return nil, 0, 0, 1, Vector3.zero
	end
	local playing = heldGesture(model)
	if not playing or not playing.throwing then
		return nil, 0, 0, 1, Vector3.zero
	end
	local animation = playing.animation
	local joints = BodyPose.solve(MoveAnimation.sample(animation, playing.tick), animation.legs)
	local chest = joints.Root * joints.Waist
	-- Le rig regarde vers -Z ; ses hanches sont à HOOK_HIP_HEIGHT studs du sol
	return -joints.Root.Position.Z,
		joints.Root.Position.Y + DrawnConfig.HOOK_HIP_HEIGHT,
		-chest.UpVector.Z,
		chest.UpVector.Y,
		playing.apart or Vector3.zero
end

-- Cette méthode permet de savoir si un combattant est tenu lorsqu'une image est rendue : son geste se lit après celui des
-- autres. Un personnage sans gestes garde sa pose.
local function isHeld(model: Model, state: Fighter.State?, character: CharacterTypes.Character): boolean
	if not character.animations then
		return false
	elseif state then
		return state.held
	end
	return parse(model:GetAttribute(DefenseConfig.GRAB_ATTRIBUTE)) == DefenseConfig.KIND_HELD
end

-- Cette méthode permet de jouer les poses de combat lorsque le client démarre : à chaque image, juste après
-- l'Animator et avant la physique, pour tous les combattants en jeu qui ont un rig articulé. `stage` : le stage en cours.
function PoseController.start(stage: StageTypes.Stage)
	local player = Players.LocalPlayer
	-- Lue quand l'image est dessinée, après MovementController : entre deux images, la physique fait encore descendre la
	-- racine, parfois sous le sol quand plusieurs pas de simulation les séparent (appareil lent, fenêtre en arrière-plan)
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Character.Value, function(dt: number)
		for model, rig in rigs do
			rig.clearance = clearanceOf(model, rig, stage, math.min(dt, MAX_RENDER_STEP))
		end
	end)
	RunService.PreSimulation:Connect(function(dt: number)
		local localState, localModel = MovementController.getState()
		local now = os.clock()
		-- Les combattants tenus passent en dernier : leur geste suit celui que leur teneur montre à cette image
		local waiting = {}
		-- Cette méthode permet de poser un combattant lorsqu'une image est rendue ; tenu, il attend le second passage (`late`)
		local function pose(model: Model, late: boolean)
			local rig = rigOf(model)
			local own = if model == localModel then localState else nil
			if parse(model:GetAttribute(DefenseConfig.GRAB_ATTRIBUTE)) ~= DefenseConfig.KIND_HELD then
				rig.heldSide = nil
			end
			if next(rig.joints) == nil or (not own and model == player.Character) then
				return
			end
			local character = CharacterRegistry.of(model)
			local held = isHeld(model, own, character)
			if held and not late then
				table.insert(waiting, model)
				return
			end
			local shape, weight, playing
			if own then
				-- Ses propres coups reçus disent aussi pourquoi son teneur l'a lâché
				local stunned = model:GetAttribute(CombatConfig.STUN_ATTRIBUTE)
				if stunned ~= rig.stunStamp then
					rig.stunStamp, rig.stunStart = stunned, now
				end
				shape, weight, playing = localPose(rig, own, character)
			else
				shape, weight, playing = remotePose(model, rig, character, now)
			end
			if held and HookedPrey.rootOf(model) then
				-- Pendu à un hameçon : sa pose de proie, quel que soit son geste
				shape, weight, playing = character.poses[Fighter.States.Held], 1, nil
			elseif held and playing then
				playing = heldGesture(model) or playing
			end
			shape = hangPose(model, rig, character, shape)
			rig.playing = playing
			-- Une animation part de la pose provisoire telle qu'affichée : sans temps écoulé, elle ne faiblit pas
			apply(rig, shape, weight, if playing then 0 else dt)
			applyPlaying(rig, playing, dt, model, if own then own.body.facing else rig.look)
			showProp(model, playing)
		end
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			pose(model, false)
		end
		for _, model in waiting do
			pose(model, true)
		end
	end)
end

return PoseController
