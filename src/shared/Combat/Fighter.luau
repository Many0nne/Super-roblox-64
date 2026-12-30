-- Machine à états d'un combattant en fonctions pures : elle enveloppe la simulation du déplacement (Shared.Movement)
-- et y ajoute les coups, l'arrêt sur image, l'étourdissement et le vol d'éjection. État + entrées + personnage +
-- stage -> nouvel état, un tick (1/60 s) à la fois. L'accroche au rebord (issue #22) en fait partie. Rejouable à l'identique par le client, le serveur (mannequin) et
-- les tests Lune. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Clash = require(ReplicatedStorage.Shared.Combat.Clash)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Counter = require(ReplicatedStorage.Shared.Combat.Counter)
local Defense = require(ReplicatedStorage.Shared.Combat.Defense)
local DefenseConfig = require(ReplicatedStorage.Shared.DefenseConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Downed = require(ReplicatedStorage.Shared.Combat.Downed)
local Ejection = require(ReplicatedStorage.Shared.Combat.Ejection)
local GroundActions = require(ReplicatedStorage.Shared.Combat.GroundActions)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Hurtbox = require(ReplicatedStorage.Shared.Combat.Hurtbox)
local Ledge = require(ReplicatedStorage.Shared.Combat.Ledge)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local Movement = require(ReplicatedStorage.Shared.Movement)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Rebirth = require(ReplicatedStorage.Shared.Combat.Rebirth)
local RebirthConfig = require(ReplicatedStorage.Shared.RebirthConfig)
local Shield = require(ReplicatedStorage.Shared.Combat.Shield)
local Special = require(ReplicatedStorage.Shared.Combat.Special)
local SpecialConfig = require(ReplicatedStorage.Shared.SpecialConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local StruckLook = require(ReplicatedStorage.Shared.Combat.StruckLook)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Character = CharacterTypes.Character
type Stage = StageTypes.Stage
type Stats = CharacterTypes.MovementStats

-- Entrées d'un tick : celles du déplacement, plus `up` (haut tenu), `attack` (attaque tenue : elle charge aussi un
-- smash), `attackPressed` (nouvel appui depuis le tick précédent ; absent, il est déduit du passage de relâché à
-- tenu), `shield` (bouclier tenu ; pressé en l'air : esquive aérienne), `grab` et `grabPressed` (touche de saisie,
-- même règle d'appui), et les impulsions de direction de ce tick : `tapX` (-1 ou 1 : direction de côté fraîchement
-- pressée), `tapUp`, `tapDown`. `aim` : ces impulsions viennent du stick d'attaque, qui attaque aussi
-- (`attackPressed`) et dirige le coup sans déplacer le combattant. Voir docs/combat.md, « Entrées ».
-- `blockedLedges` : rebords tenus par un autre combattant (Ledge.key -> vrai), où l'on ne peut pas s'accrocher.
-- `special` et `specialPressed` : touche spéciale (issue #29), même règle d'appui que l'attaque. `shieldTapped` : bouclier
-- pressé depuis le dernier tick, même trop bref pour être vu tenu ; ne sert qu'à l'atterrissage (issue #96). `nudge` :
-- direction donnée d'un coup sec à ce tick, qui décale une cible pendant son arrêt sur image (issue #105).
export type Input = Movement.Input & {
	up: boolean?,
	attack: boolean?,
	attackPressed: boolean?,
	special: boolean?,
	specialPressed: boolean?,
	shieldTapped: boolean?,
	shield: boolean?,
	grab: boolean?,
	grabPressed: boolean?,
	tapX: number?,
	tapUp: boolean?,
	tapDown: boolean?,
	aim: boolean?,
	blockedLedges: { [string]: boolean }?,
	nudge: Types.Nudge?,
	-- Son pourcentage, s'il casse son bouclier à ce tick (issue #146)
	percent: number?,
}

-- État d'un combattant. `body` : état du déplacement (position des pieds, vitesse, regard) ; `name` : état nommé
-- (Fighter.States), celui du déplacement quand aucun état de combat ne s'applique.
export type State = {
	body: Movement.State,
	name: string,
	ticksInState: number,
	-- Coup en cours (emplacement du kit) et son tick (1 = premier tick, charge comprise) ; `moveSeq` compte les
	-- coups lancés
	moveId: string?,
	moveTick: number,
	moveSeq: number,
	-- Smash : ticks de charge (ceux déjà faits tant que `charging`, puis la charge retenue), et charge en cours
	charge: number,
	charging: boolean,
	-- Dernière impulsion de direction et ticks écoulés depuis (plafonnés) ; impulsion retenue avec l'appui sur
	-- attaque à servir (smash au sol), et ticks écoulés depuis cet appui
	tap: Types.Tap?,
	tapAge: number,
	attackTap: Types.Tap?,
	-- Cibles déjà touchées par le coup en cours, et par quels groupes de zones : un coup ne touche qu'une fois chaque
	-- cible par groupe (coups multiples, Types.Hitbox.group)
	struck: { [any]: { [number]: boolean } },
	-- Ticks d'arrêt sur image restants : rien ne bouge, ni le coup ni le corps
	hitlag: number,
	-- Éjection reçue, appliquée à la fin de l'arrêt sur image
	pending: Types.Launch?,
	-- Ticks d'étourdissement restants : aucun contrôle
	hitstun: number,
	-- Vrai si un décalage vers le bas l'a posé, ou gardé au sol, pendant l'arrêt sur image du dernier coup reçu : il glissera
	settled: boolean,
	-- Ticks restants de la récupération d'un coup aérien interrompu par l'atterrissage ; vrai si c'est une attaque
	-- aérienne (le bord l'arrête, issue #96)
	landingLag: number,
	attackLanding: boolean,
	-- Ticks pendant lesquels un appui sur attaque reste à servir
	attackBuffer: number,
	attackHeld: boolean,
	-- Vrai depuis un coup lancé bas tenu, jusqu'à ce que bas soit relâché : ce bas-là a servi à choisir le coup, il
	-- ne déclenche ni chute rapide ni descente de plateforme
	downLock: boolean,
	-- Bouclier (issue #146) : réserve (points) ; ticks depuis qu'il est levé, figements exclus (0 : la bulle ne protège pas, 1 : premier
	-- tick) ; ticks faits vers le prochain point de recharge ; ticks restants de figement après un coup bloqué et de baisse ; après une
	-- casse, ticks qu'il passera encore sonné une fois relevé. Sonné, dernières directions données, et appuis comptés
	shield: number,
	shieldUp: number,
	shieldRest: number,
	shieldStun: number,
	shieldDrop: number,
	shieldBreak: number,
	mashX: number,
	mashY: number,
	-- Touches tenues au tick précédent (bouclier, saisie) et ticks pendant lesquels un appui sur saisie reste à servir
	shieldHeld: boolean,
	-- Ticks écoulés depuis le dernier appui sur bouclier (plafonnés) : juste avant le sol, il évite la récupération
	-- d'une attaque aérienne
	shieldAge: number,
	grabHeld: boolean,
	grabBuffer: number,
	-- Sens de la direction tenue au dernier tick (-1, 0 ou 1)
	direction: number,
	-- Roulade : sens du déplacement (1 vers +X, -1 vers -X) ; et sens de celle que donne un bouclier pressé au tout début d'un
	-- départ de course, due au tick suivant (0 : aucune)
	rollDirection: number,
	dashRoll: number,
	-- Prise, côté teneur : cible tenue (identifiant), ticks de maintien, ticks au bout desquels il lâche de lui-même
	-- (attente de la confirmation du serveur, puis durée donnée par le serveur plus une marge), direction tenue au
	-- moment de la saisie (elle ne projette pas tant qu'elle reste tenue), tick du petit coup en cours (0 : aucun)
	holding: any?,
	holdTicks: number,
	holdLimit: number,
	holdLock: number,
	pummelTick: number,
	-- Prise, côté cible : tenu, ticks restants estimés (c'est le serveur qui libère), ticks avant le prochain appui
	-- de matraquage compté, appuis comptés (le client en annonce chacun au serveur)
	held: boolean,
	heldTicks: number,
	mashCooldown: number,
	mashSeq: number,
	-- Ticks sans contrôle après une prise finie sans projection
	releaseLag: number,
	-- Esquive aérienne : tick en cours (0 : aucune), direction, esquives lancées ; vrai si celle de ce passage en
	-- l'air est déjà prise (rendue à l'atterrissage et par un coup reçu) ; vrai si la récupération d'atterrissage en
	-- cours suit une esquive
	airDodgeTick: number,
	airDodgeX: number,
	airDodgeY: number,
	airDodgeSeq: number,
	airDodgeUsed: boolean,
	dodgeLanding: boolean,
	-- Rebord (issue #22) : bloc et côté du rebord tenu (nil : pas au rebord), façon de le quitter en cours
	-- (LedgeConfig.Kinds ; nil : il pend) et son tick, ticks passés accroché, accroches depuis le dernier passage au
	-- sol ou le dernier coup reçu, ticks intangibles restants (accroche ou façon de le quitter), ticks avant de pouvoir
	-- se raccrocher, accroches faites (le client annonce chacune)
	ledgePlatform: number?,
	ledgeSide: number,
	ledgeAction: string?,
	ledgeTick: number,
	ledgeHang: number,
	ledgeGrabs: number,
	ledgeIntangible: number,
	ledgeCooldown: number,
	ledgeSeq: number,
	-- Spéciaux (issue #29) : touche tenue au tick précédent, ticks pendant lesquels un appui reste à servir ; chute
	-- impuissante après le spécial haut (rendue au sol, au rebord ou par un coup reçu) et le coup qui l'a laissée (sa
	-- redescente flottante) ; objets lancés « un seul à la fois » encore en jeu : emplacement -> ticks avant la fin de
	-- leur durée de vie
	specialHeld: boolean,
	specialBuffer: number,
	helpless: boolean,
	helplessSlot: string?,
	objectTicks: { [string]: number },
	-- Recul après une attaque annulée (issue #97) : ticks restants et total, vitesse à prendre à la fin de la pause
	rebound: number,
	reboundTotal: number,
	reboundVx: number?,
	-- Contre (issue #75) : dégâts que rend la riposte en cours (nil : le coup en cours n'en est pas une), et numéro
	-- (`moveSeq`) du contre qui a ralenti la chute depuis le dernier passage au sol (0 : aucun)
	riposte: number?,
	counterAirSeq: number,
	-- Mis à terre (issue #103) : sorte en cours (DownConfig.Kinds ; nil : rien) et son tick, compteur de ce que le client
	-- annonce ; culbute : ticks depuis l'impact ; sur le ventre ou sur le dos ; roulade : son sens (1 vers
	-- +X) ; ticks pendant lesquels l'attaque de relevé reste demandée, et ticks intangibles restants
	downKind: string?,
	downTick: number,
	downSeq: number,
	tumbleTick: number,
	prone: boolean,
	downDirection: number,
	downBuffer: number,
	downIntangible: number,
	-- Réapparition (issue #124) : ticks passés sur son socle (nil : il n'y est pas, ou l'a quitté)
	rebirthTick: number?,
	-- Dernier coup reçu (issue #135) : le corps juste avant, et l'étourdissement donné, pour le reprendre s'il en croisait un autre
	struckFrom: { body: Movement.State, hitstun: number }?,
}

-- Cible possible d'un coup : identifiant libre (modèle, nom), position des pieds et boîte (Shared.Combat.Hurtbox). `grabbable` faux : une
-- saisie ne la prend pas (déjà tenue, ou elle tient quelqu'un) ; absent, elle peut être saisie. `bubble` : son bouclier levé
-- (Shield.bubble) ; une saisie passe au travers.
export type Target = {
	id: any,
	x: number,
	y: number,
	hurtbox: Types.Hurtbox,
	grabbable: boolean?,
	bubble: Hitboxes.Shape?,
}

-- Coup porté : cible, index de la zone dans le coup, ce qu'elle inflige et son groupe (coups multiples) ; `blocked` : sa bulle l'arrête.
export type Strike = {
	id: any,
	hitbox: number,
	hit: Types.Hit,
	group: number,
	blocked: boolean,
}

local Fighter = {}

-- États nommés : ceux du déplacement, plus coup au sol, coup aérien, récupération d'un coup aérien à
-- l'atterrissage, vol d'éjection (étourdi en l'air, ou figé par l'arrêt sur image d'un coup reçu), étourdi au sol,
-- et ceux du bouclier : levé, figé par un coup bloqué, baisse, étourdi après une casse. Prises et esquives (issue
-- #30) : roulade, saisie (préparation et récupération), il tient, petit coup du maintien, projection, il est tenu,
-- libéré, esquive aérienne, récupération à l'atterrissage d'une esquive. Rebord (issue #22) : accroché, remontée
-- (aussi avant l'attaque de remontée), roulade de remontée, saut depuis le rebord (le temps de se hisser). Spéciaux
-- (issue #29) : chute impuissante.
local states = table.clone(Movement.States) :: { [string]: string }
states.Attack = "Attack"
states.AirAttack = "AirAttack"
states.AttackLand = "AttackLand"
states.Tumble = "Tumble"
states.Stunned = "Stunned"
states.Shield = "Shield"
states.ShieldStun = "ShieldStun"
states.ShieldDrop = "ShieldDrop"
states.ShieldBreak = "ShieldBreak"
states.Roll = "Roll"
states.Grab = "Grab"
states.Hold = "Hold"
states.Pummel = "Pummel"
states.Throw = "Throw"
states.Held = "Held"
states.GrabRelease = "GrabRelease"
states.AirDodge = "AirDodge"
states.DodgeLand = "DodgeLand"
states.LedgeHang = "LedgeHang"
states.LedgeClimb = "LedgeClimb"
states.LedgeRoll = "LedgeRoll"
states.LedgeJump = "LedgeJump"
states.Helpless = "Helpless"
-- Recul après une attaque annulée par une autre (issue #97)
states.Rebound = "Rebound"
-- Mis à terre (issue #103) : culbute une fois l'étourdissement fini, écrasement, allongé, relevé, roulade au sol, rattrapage sur
-- place et en roulant
for key, name in Downed.States do
	states[key] = name
end
-- Sur son socle de réapparition (issue #124) : couché, en train de se relever, debout
for key, name in Rebirth.States do
	states[key] = name
end
Fighter.States = table.freeze(states)
local States = Fighter.States
local Slots = Moves.Slots
local LedgeKinds = LedgeConfig.Kinds
local DownKinds = DownConfig.Kinds
local DOWN_STATES = Downed.STATE_OF

-- Stats de mouvement dérivées, par table de stats du personnage : roulade (rien ne freine l'élan imposé au sol) et
-- déplacement d'une esquive aérienne (ni gravité, ni freinage, ni plafond de chute)
local rollCache: { [Stats]: Stats } = setmetatable({}, { __mode = "k" }) :: any
local dodgeCache: { [Stats]: Stats } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de donner les stats de mouvement d'une roulade lorsqu'elle déplace le combattant : la
-- vitesse imposée n'est ni freinée ni accélérée, les collisions restent celles du déplacement.
local function rollStats(stats: Stats): Stats
	local cached = rollCache[stats]
	if cached then
		return cached
	end
	local roll = table.clone(stats)
	roll.groundDeceleration = 0
	rollCache[stats] = roll
	return roll
end

-- Cette méthode permet de donner les stats de mouvement d'une esquive aérienne pendant son déplacement : vitesse
-- imposée gardée telle quelle, sans gravité ; murs, plafonds et sols arrêtent comme d'habitude.
local function dodgeStats(stats: Stats): Stats
	local cached = dodgeCache[stats]
	if cached then
		return cached
	end
	local dodge = table.clone(stats)
	dodge.gravity = 0
	dodge.airAcceleration = 0
	dodge.airDeceleration = 0
	dodge.maxFallSpeed = math.huge
	dodgeCache[stats] = dodge
	return dodge
end

local actionCache: { [Stats]: Stats } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de donner les stats de mouvement d'un combattant occupé au sol (coup, bouclier,
-- récupération) : l'élan qu'il avait se perd au freinage des actions, plus fort que celui de la course lâchée.
local function actionStats(stats: Stats): Stats
	local cached = actionCache[stats]
	if cached then
		return cached
	end
	local action = table.clone(stats)
	action.groundDeceleration = stats.actionDeceleration
	actionCache[stats] = action
	return action
end

-- Cette méthode permet de donner le coup que joue un combattant lorsqu'on le déroule, le dessine ou cherche ses cibles :
-- celui de son emplacement, ou la riposte de son contre quand il a pris. Nil sans coup en cours.
function Fighter.currentMove(state: State, character: Character): Types.Move?
	local move = if state.moveId then character.moves[state.moveId] else nil
	return if state.riposte then Counter.riposteOf(move) else move
end

local motionCache: { [Stats]: Stats } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de donner les stats de mouvement d'un segment de déplacement imposé par un coup (issue #29) :
-- la vitesse fixée par le segment n'est ni freinée, ni accélérée, ni tirée par la gravité ; murs, plafonds et sols
-- arrêtent comme d'habitude.
local function motionStats(stats: Stats): Stats
	local cached = motionCache[stats]
	if cached then
		return cached
	end
	local motion = table.clone(stats)
	motion.gravity = 0
	motion.airAcceleration = 0
	motion.airDeceleration = 0
	motion.maxFallSpeed = math.huge
	motion.groundDeceleration = 0
	motionCache[stats] = motion
	return motion
end

-- Cette méthode permet de rapprocher une vitesse d'une cible d'au plus `maxDelta` lorsqu'un segment de déplacement
-- laisse un contrôle léger.
local function approach(value: number, target: number, maxDelta: number): number
	if value < target then
		return math.min(value + maxDelta, target)
	end
	return math.max(value - maxDelta, target)
end

-- Cette méthode permet de nommer l'état d'un combattant qui exécute un coup du kit lorsqu'un tick se termine :
-- roulade, saisie, projection, coup aérien ou coup au sol ; un spécial utilisable partout prend le nom de l'endroit
-- où il se trouve.
local function moveStateName(slot: string, move: Types.Move, body: Movement.State): string
	if slot == Slots.DodgeRoll then
		return States.Roll
	elseif slot == Slots.Grab then
		return States.Grab
	elseif Moves.THROWS[slot] then
		return States.Throw
	elseif move.anywhere then
		return if body.grounded then States.Attack else States.AirAttack
	end
	return if move.air then States.AirAttack else States.Attack
end

-- Cette méthode permet de donner au déplacement les entrées d'un combattant qui ne peut pas bouger (coup au sol,
-- récupération) : aucune direction, aucun nouvel appui ; les touches tenues le restent pour ne rien déclencher ensuite.
local function lockedInput(input: Input): Movement.Input
	return {
		moveX = 0,
		run = false,
		jump = input.jump,
		down = input.down,
		jumpPressed = false,
		downPressed = false,
		locked = true,
		prepared = true,
	}
end

-- Cette méthode permet de donner au déplacement les entrées d'un combattant pendant un coup aérien : il garde son
-- élan et dérive, mais ne saute pas. `downLock` : bas ne lance pas la chute rapide (il a servi à choisir le coup, ou le coup
-- est une attaque aérienne) ; déjà lancée, elle continue.
local function driftInput(input: Input, downLock: boolean): Movement.Input
	return {
		moveX = input.moveX,
		run = input.run,
		jump = input.jump,
		down = input.down and not downLock,
		jumpPressed = false,
		downPressed = if downLock then false else input.downPressed,
		prepared = true,
	}
end

-- Cette méthode permet de donner au déplacement les entrées d'un combattant libre lorsque bas est encore tenu
-- depuis un coup lancé avec lui : tout passe, sauf ce bas-là.
local function freeInput(input: Input, downLock: boolean): Movement.Input
	if not downLock then
		return input
	end
	return {
		moveX = input.moveX,
		run = input.run,
		jump = input.jump,
		down = false,
		jumpPressed = input.jumpPressed,
		downPressed = false,
		heldX = input.heldX,
		prepared = true,
	}
end

-- Entrées données au déplacement d'un combattant étourdi : rien ne compte, pas même la direction tenue
local STUNNED_INPUT: Movement.Input = table.freeze({
	moveX = 0,
	run = false,
	jump = false,
	down = false,
	jumpPressed = false,
	downPressed = false,
	locked = true,
	prepared = true,
})

-- Âge plafond d'une impulsion de direction ou d'un appui : au-delà, il ne compte plus pour rien
local INPUT_AGE_CAP = 255

-- Cette méthode permet de terminer le coup en cours lorsqu'il arrive au bout ou qu'il est interrompu.
local function endMove(s: State)
	s.moveId = nil
	s.moveTick = 0
	s.charge = 0
	s.charging = false
	s.riposte = nil
end

-- Cette méthode permet de lire l'impulsion de direction d'un tick lorsque les entrées arrivent : haut, puis bas,
-- puis côté (même priorité que le choix du coup) ; nil sans impulsion.
local function readTap(input: Input): Types.Tap?
	local aim = input.aim == true
	if input.tapUp then
		return { kind = Moves.TapKinds.Up, sign = 0, aim = aim }
	elseif input.tapDown then
		return { kind = Moves.TapKinds.Down, sign = 0, aim = aim }
	elseif input.tapX and input.tapX ~= 0 then
		return { kind = Moves.TapKinds.Side, sign = if input.tapX > 0 then 1 else -1, aim = aim }
	end
	return nil
end

-- Cette méthode permet de mettre en route un coup choisi lorsqu'il part (appui servi, ou Direct changé en smash) :
-- regard, saut en préparation annulé, compteurs remis à zéro ; un smash commence par sa charge si l'attaque est
-- encore tenue, sinon il sort aussitôt. Une attaque aérienne garde la chute rapide déjà lancée, comme dans la référence ;
-- un spécial lancé bas tenu annule celle que ce bas vient de déclencher.
local function beginMove(s: State, input: Input, character: Character, slot: string, facing: number)
	local body = table.clone(s.body)
	body.facing = facing
	body.jumpSquat = 0
	body.jumpBuffer = 0
	s.downLock = input.down == true
	if character.moves[slot].air then
		-- Bas pressé en montée n'a encore rien lancé : il ne lancera rien pendant le coup
		body.fastFallArmed = false
	elseif s.downLock and not body.grounded then
		body.fastFalling = false
		body.fastFallArmed = false
		body.vy = math.max(body.vy, -character.movement.maxFallSpeed)
	end
	s.body = body
	s.moveId = slot
	s.moveTick = 0
	s.moveSeq += 1
	s.struck = {}
	s.attackBuffer = 0
	s.attackTap = nil
	s.grabBuffer = 0
	s.specialBuffer = 0
	s.charge = 0
	s.riposte = nil
	s.charging = character.moves[slot].chargeable == true and input.attack == true
end

-- Cette méthode permet de lancer le spécial demandé lorsqu'un appui sur la touche spéciale est à servir (issue #29) :
-- haut, bas ou neutre selon les directions tenues, au sol comme en l'air ; pendant la préparation d'un saut, il
-- annule le saut (spécial au sol). Un spécial dont l'objet « un seul à la fois » est encore en jeu ne part pas.
local function tryStartSpecial(s: State, input: Input, character: Character)
	if not GroundActions.special(s.body, input.down == true and input.up ~= true, character.movement) then
		return
	end
	local slot, facing = Moves.selectSpecial(input.moveX, input.up == true, input.down == true, s.body.facing)
	if character.moves[slot] and Fighter.canSpecial(s, character, slot) then
		beginMove(s, input, character, slot, facing)
	end
end

-- Cette méthode permet de changer le spécial neutre en spécial haut ou bas lorsque haut ou bas est pressé juste
-- après la touche spéciale (au plus SPECIAL_LATE_TICKS ticks) : au clavier, haut est aussi le saut, et les deux
-- touches pressées presque ensemble doivent donner le spécial haut dans les deux ordres.
local function tryUpgradeSpecial(s: State, input: Input, character: Character, tap: Types.Tap)
	local slot = if tap.kind == Moves.TapKinds.Up
		then Slots.SpecialUp
		elseif tap.kind == Moves.TapKinds.Down then Slots.SpecialDown
		else nil
	if
		not slot
		or not Moves.canUpgrade(s.moveId :: string, slot)
		or not character.moves[slot]
		or not Fighter.canSpecial(s, character, slot)
		or s.moveTick > CombatConfig.SPECIAL_LATE_TICKS
	then
		return
	end
	beginMove(s, input, character, slot, s.body.facing)
end

-- Cette méthode permet de lancer le coup demandé lorsqu'un appui sur attaque est à servir : elle choisit le coup
-- selon la situation, l'état au sol, l'impulsion retenue avec l'appui et les directions tenues, et oriente le
-- combattant. Pendant la préparation d'un saut, haut tenu (ou une impulsion de smash) annule le saut pour donner le
-- coup au sol ; sinon l'appui attend le décollage. Un smash absent du kit laisse place au coup ordinaire.
local function tryStartMove(s: State, input: Input, character: Character)
	local body = s.body
	local up = input.up == true
	local tap = s.attackTap
	if body.grounded and body.jumpSquat > 0 and not up and not tap then
		return
	end
	-- Ce que fait le déplacement décide de l'attaque possible ; refusée, elle attend dans son tampon
	local sideTap = tap ~= nil and tap.kind == Moves.TapKinds.Side
	local allowed, side = GroundActions.attack(body, input, sideTap, character.movement)
	if not allowed then
		return
	elseif allowed == GroundActions.Attacks.Smash then
		tap = { kind = Moves.TapKinds.Side, sign = side :: number, aim = false }
	end
	local running = allowed == GroundActions.Attacks.Dash
	local slot, facing = Moves.select(body.grounded, input.moveX, up, input.down, body.facing, running, tap)
	if not character.moves[slot] and tap then
		slot, facing = Moves.select(body.grounded, input.moveX, up, input.down, body.facing, false)
	end
	if not character.moves[slot] then
		return
	end
	beginMove(s, input, character, slot, facing)
end

-- Cette méthode permet de changer le Direct en smash lorsqu'une impulsion de direction arrive juste après
-- l'attaque (au plus SMASH_LATE_TICKS ticks) : le Direct ne doit avoir rien touché. Il frappe dès son 2e tick (issue #128), sa
-- préparation ne peut donc plus servir de limite.
-- Les deux touches pressées presque ensemble donnent ainsi le smash dans les deux ordres.
local function tryUpgradeMove(s: State, input: Input, character: Character, tap: Types.Tap)
	local slot = Moves.SMASH_OF_TAP[tap.kind]
	if
		not s.body.grounded
		or not Moves.canUpgrade(s.moveId :: string, slot)
		or not character.moves[slot]
		or s.moveTick > CombatConfig.SMASH_LATE_TICKS
		or next(s.struck) ~= nil
	then
		return
	end
	beginMove(s, input, character, slot, if tap.kind == Moves.TapKinds.Side then tap.sign else s.body.facing)
end

-- Cette méthode permet d'avancer d'un tick le corps d'un combattant pendant un segment de déplacement imposé par
-- son coup (issue #29) : vitesse verticale tenue sans gravité (un vy positif fait décoller), vitesse horizontale
-- imposée ou menée par la direction tenue (contrôle léger), regard gardé ; au dernier tick du segment, seule la part
-- `carry` de la vitesse verticale reste. Un segment sans vy laisse la gravité agir.
local function stepMotion(
	before: Movement.State,
	input: Input,
	character: Character,
	stage: Stage,
	segment: Types.Motion,
	tick: number,
	vy: number?
): Movement.State
	local stats = character.movement
	local dt = MovementConfig.TICK_DURATION
	local body = table.clone(before)
	if vy and vy > 0 and body.grounded then
		-- Il décolle avec ce qui reste d'une éjection, comme en sautant
		body = Movement.launch(body, body.vx, vy)
		body.pushX = before.pushX
	elseif vy then
		body.vy = vy
	elseif not body.grounded then
		body.vy = math.max(body.vy - stats.gravity * dt, -stats.maxFallSpeed)
	end
	if segment.vx then
		body.vx = body.facing * segment.vx
	elseif segment.drift then
		local direction = if input.moveX > 0 then 1 elseif input.moveX < 0 then -1 else 0
		body.vx = approach(body.vx, direction * segment.drift, (segment.driftAcceleration or 0) * dt)
	end
	local moved = Movement.step(body, lockedInput(input), motionStats(stats), stage)
	moved.facing = before.facing
	if vy and tick == segment.to and not moved.grounded then
		moved.vy = vy * (segment.carry or 0)
	end
	return moved
end

-- Cette méthode permet d'avancer d'un tick le corps d'un combattant qui contre en l'air, pendant sa fenêtre : direction
-- tenue sans effet, élan horizontal amorti ; en descente la chute est ralentie, en montée la gravité reste entière (le
-- contre ne fait jamais gagner de hauteur), poussée d'une éjection comprise. La chute rapide s'arrête.
local function stepCounterAir(
	before: Movement.State,
	input: Input,
	character: Character,
	stage: Stage,
	air: Types.CounterAir
): Movement.State
	local stats = character.movement
	local body = table.clone(before)
	body.fastFalling = false
	body.fastFallArmed = false
	return Movement.step(body, lockedInput(input), Counter.airStats(stats, air, body.vy, body.pushY), stage)
end

-- Cette méthode permet de savoir si le contre en cours ralentit la chute à ce tick lorsque son auteur est en l'air :
-- pendant sa fenêtre, et une seule fois par passage en l'air (c'est alors retenu).
local function takeCounterAir(s: State, move: Types.Move): Types.CounterAir?
	local counter = move.counter
	if not counter or Moves.phase(move, s.moveTick) ~= Moves.Phases.Active then
		return nil
	elseif s.counterAirSeq == 0 then
		s.counterAirSeq = s.moveSeq
	end
	return if s.counterAirSeq == s.moveSeq then counter.air else nil
end

-- Cette méthode permet de donner la récupération due lorsque l'atterrissage interrompt un coup à son tick `tick` : rien
-- hors de la fenêtre du coup, ni si le bouclier vient d'être pressé (attaque aérienne seulement).
local function landingCost(s: State, move: Types.Move, tick: number): number
	local lag = Moves.landingLagAt(move, tick)
	if lag == 0 or (move.air and s.shieldAge <= CombatConfig.SMOOTH_LANDING_TICKS) then
		return 0
	end
	return lag
end

-- Cette méthode permet d'avancer d'un tick la récupération d'un combattant posé : il glisse, sans contrôle. Après une
-- attaque aérienne, le bord l'arrête et le libère s'il lui fait face sans pousser à fond ; sinon il tombe.
local function stepLanding(s: State, input: Input, character: Character, stage: Stage)
	local before = s.body
	local body = Movement.step(before, lockedInput(input), actionStats(character.movement), stage)
	s.landingLag = if body.grounded then s.landingLag - 1 else 0
	if s.attackLanding and not body.grounded then
		-- Le côté par où il sort : son déplacement du tick, élan et poussée compris
		local leaving = (body.x - before.x) * before.facing > 0
		local pushing = input.run and input.moveX * before.facing >= MovementConfig.STICK.EDGE
		if leaving and not pushing then
			body = table.clone(before)
			body.vx = 0
			body.pushX = 0
			-- Libre aussitôt : l'atterrissage ordinaire ne le retient pas non plus
			body.landing = 0
		end
	end
	s.body = body
end

-- Cette méthode permet de retenir une roulade au bord lorsque son déplacement du tick (`moved`) l'en ferait tomber : elle reste où
-- elle était (`before`), et ce qui reste d'une éjection continue de s'user (docs/combat.md, « Ce que devient la poussée »).
local function heldAtEdge(before: Movement.State, moved: Movement.State): Movement.State
	local body = table.clone(before)
	body.vx = 0
	body.pushX = moved.pushX
	return body
end

-- Cette méthode permet d'avancer d'un tick un combattant qui porte un coup : au sol il ne se déplace plus (il
-- glisse sur son élan), en l'air il garde son élan et son regard ; l'atterrissage interrompt un coup aérien. Un
-- smash charge tant que l'attaque est tenue, jusqu'au plafond où il part tout seul : le tick où la charge cesse est
-- le premier de la préparation. Un segment de déplacement imposé mène le corps (spécial haut, issue #29 ; au sol,
-- poussée de la dash attack, issue #47). Spéciaux : un spécial
-- utilisable partout suit les règles de l'endroit où il se trouve sans s'interrompre (sauf s'il a une récupération
-- d'atterrissage) ; fini en l'air, un coup `helpless` laisse le combattant en chute impuissante.
local function stepMove(s: State, input: Input, character: Character, stage: Stage, tuned: Types.Tuning?)
	local specialStats = (tuned or CombatConfig.TUNING).special
	local slot = s.moveId :: string
	local move = Fighter.currentMove(s, character) :: Types.Move
	local before = s.body
	s.moveTick += 1
	if s.charging then
		if input.attack == true and s.charge < CombatConfig.SMASH_CHARGE_MAX_TICKS then
			s.charge += 1
		else
			s.charging = false
		end
	end
	local ownTick = s.moveTick - s.charge
	local segment = if s.charging then nil else Moves.motionAt(move, ownTick)
	local vy = if segment then Special.motionVy(slot, segment, specialStats) else nil
	local airborne = not before.grounded
	local counterAir = if airborne then takeCounterAir(s, move) else nil
	if counterAir then
		s.body = stepCounterAir(before, input, character, stage, counterAir)
	elseif segment and (airborne or (vy or 0) > 0 or segment.vx) then
		s.body = stepMotion(before, input, character, stage, segment, ownTick, vy)
		-- Poussé hors du bord par un coup au sol : même règle que sur son élan, le coup est abandonné
		if not vy and not s.body.grounded and not move.air and not move.anywhere then
			endMove(s)
			return
		end
	elseif move.air or (move.anywhere and airborne) then
		local stats = character.movement
		if move.float and move.motion and ownTick > move.motion[#move.motion].to then
			-- Après le déplacement imposé : la redescente flotte déjà
			stats = Special.floatStats(character.movement, move.float, specialStats)
		end
		if move.air and input.down and ownTick <= Moves.duration(move) - CombatConfig.FAST_FALL_BUFFER_TICKS then
			-- Pressé pendant l'attaque et gardé : il ne lancera pas la chute rapide après elle non plus
			s.downLock = true
		end
		local body = Movement.step(before, driftInput(input, s.downLock or move.air), stats, stage)
		s.body = body
		if body.grounded and (move.air or move.landingLag) then
			endMove(s)
			s.landingLag = landingCost(s, move, ownTick)
			s.attackLanding = move.air
			s.dodgeLanding = false
			return
		end
	elseif s.moveId == Slots.DodgeRoll then
		-- Roulade : vitesse constante pendant la préparation et la fenêtre intangible, puis arrêt net. Elle
		-- s'arrête au bord au lieu d'en tomber (heldAtEdge).
		local travelTicks = move.startup + move.active
		local moving = table.clone(before)
		local stats = character.movement
		if s.moveTick <= travelTicks then
			moving.vx = s.rollDirection * (move.travel or 0) / travelTicks * MovementConfig.TICK_RATE
			stats = rollStats(stats)
		else
			moving.vx = 0
		end
		local body = Movement.step(moving, lockedInput(input), stats, stage)
		s.body = if body.grounded then body else heldAtEdge(before, body)
	else
		local body = Movement.step(before, lockedInput(input), actionStats(character.movement), stage)
		s.body = body
		-- Glissé hors du bord : le coup au sol est abandonné, le combattant tombe (un spécial continue en l'air)
		if not body.grounded and not move.anywhere then
			endMove(s)
			return
		end
	end
	if move.hit and move.hit.push.back and ownTick == move.startup + 1 then
		-- Projection arrière : la cible lâchée, il lui fait face (règle de la référence)
		local turned = table.clone(s.body)
		turned.facing = -turned.facing
		s.body = turned
	end
	local def = move.projectile
	if def and def.single and not s.charging and ownTick == def.spawnTick then
		s.objectTicks = table.clone(s.objectTicks)
		s.objectTicks[slot] = Special.projectileDef(slot, def, specialStats).lifetime
	end
	if s.moveTick >= Moves.duration(move, s.charge) then
		endMove(s)
		if move.helpless and not s.body.grounded then
			s.helpless = true
			s.helplessSlot = slot
		end
	end
end

-- Cette méthode permet d'avancer d'un tick un combattant en chute impuissante (après le spécial haut) : il dérive
-- avec la direction tenue mais ne fait rien d'autre (ni saut, ni coup, ni spécial, ni esquive, ni chute rapide)
-- jusqu'au sol, où une courte récupération l'attend ; il flotte si le coup qui l'y a laissé a une redescente
-- flottante. Le rebord et un coup reçu l'en sortent aussi. Retourne le nom de l'état.
local function stepHelpless(s: State, input: Input, character: Character, stage: Stage, tuned: Types.Tuning): string
	local move = if s.helplessSlot then character.moves[s.helplessSlot] else nil
	local stats = if move and move.float
		then Special.floatStats(character.movement, move.float, tuned.special)
		else character.movement
	local body = Movement.step(s.body, driftInput(input, true), stats, stage)
	s.body = body
	if body.grounded then
		s.helpless = false
		s.helplessSlot = nil
		s.landingLag = SpecialConfig.HELPLESS_LANDING_TICKS
		s.attackLanding = false
		s.dodgeLanding = false
		return States.AttackLand
	end
	return States.Helpless
end

-- Cette méthode permet de faire entrer un combattant dans une situation au sol (ou de l'en sortir, `kind` nil) lorsque la
-- simulation le décide ; le client annonce chacune.
local function setDown(s: State, kind: string?)
	local _, intangible = Downed.timing(kind)
	s.downKind = kind
	s.downTick = 0
	s.downSeq += 1
	s.downIntangible = intangible
end

-- Cette méthode permet de décider comment un combattant étourdi ou en culbute touche le sol : bouclier pressé juste avant, il se
-- rattrape (en roulant vers le côté tenu) ; sinon il s'écrase, sur le ventre ou le dos. Ce tick en est le premier.
local function landTumble(s: State): string
	s.hitstun = 0
	s.attackBuffer = 0
	s.attackTap = nil
	s.specialBuffer = 0
	s.downBuffer = 0
	s.prone = Downed.isProne(s.tumbleTick)
	local kind = DownKinds.Crash
	if s.shieldAge < DownConfig.TECH_TICKS then
		s.downDirection = s.direction
		kind = if s.direction == 0
			then DownKinds.Tech
			elseif s.direction == s.body.facing then DownKinds.TechForward
			else DownKinds.TechBack
	end
	setDown(s, kind)
	s.downTick = 1
	return DOWN_STATES[kind] or States.Crash
end

-- Cette méthode permet d'avancer d'un tick un combattant en culbute, étourdissement fini : il tombe et dérive comme d'habitude.
-- Saut en l'air, spécial ou attaque aérienne l'en sortent, pas la direction seule ; le bouclier arme le rattrapage.
local function stepTumbleFall(
	s: State,
	input: Input,
	character: Character,
	stage: Stage,
	jumpPressed: boolean,
	tuned: Types.Tuning
): string
	if jumpPressed and s.body.airJumpsLeft > 0 then
		setDown(s, nil)
		s.body = Movement.step(s.body, freeInput(input, s.downLock), character.movement, stage)
		return s.body.name
	end
	if s.specialBuffer > 0 then
		tryStartSpecial(s, input, character)
	elseif s.attackBuffer > 0 then
		tryStartMove(s, input, character)
	end
	local move = Fighter.currentMove(s, character)
	if move then
		local slot = s.moveId :: string
		setDown(s, nil)
		stepMove(s, input, character, stage, tuned)
		return moveStateName(slot, move, s.body)
	end
	s.tumbleTick += 1
	s.body = Movement.step(s.body, driftInput(input, s.downLock), character.movement, stage)
	return if s.body.grounded then landTumble(s) else States.TumbleFall
end

-- Cette méthode permet de choisir comment un combattant allongé se relève à ce tick : attaque de relevé (pressée, ou retenue
-- depuis l'écrasement), roulade du côté tenu, ou relevé simple (`stand`). Retourne la sorte, ou nil s'il reste allongé.
local function downExit(s: State, character: Character, attacks: boolean, stand: boolean): string?
	if attacks or s.downBuffer > 0 then
		return if character.moves[Slots.GetUpAttack] then DownKinds.Attack else DownKinds.Stand
	elseif s.direction ~= 0 then
		return if s.direction == s.body.facing then DownKinds.RollForward else DownKinds.RollBack
	end
	return if stand then DownKinds.Stand else nil
end

-- Cette méthode permet d'avancer d'un tick un combattant mis à terre : écrasé (aucun contrôle), allongé (jusqu'à une action, ou
-- relevé seul), en train de se relever, de rouler ou de se rattraper. Retourne le nom de l'état.
local function stepDown(
	s: State,
	input: Input,
	character: Character,
	stage: Stage,
	attacks: boolean,
	stands: boolean,
	jumpPressed: boolean,
	tuned: Types.Tuning
): string
	if s.downBuffer > 0 then
		s.downBuffer -= 1
	end
	if s.downKind == DownKinds.Crash then
		if attacks then
			s.downBuffer = DownConfig.ATTACK_BUFFER_TICKS
		end
		local exit = nil
		if s.downTick >= DownConfig.CRASH_TICKS then
			exit = downExit(s, character, attacks, stands)
			if s.downTick >= DownConfig.CRASH_TICKS + DownConfig.LIE_MAX_TICKS then
				exit = exit or DownKinds.Stand
			end
		end
		if exit then
			s.downDirection = s.direction
			setDown(s, exit)
			if exit == DownKinds.Attack then
				-- L'attaque de relevé est un coup du kit : elle se déroule comme les autres, intangible au début
				s.downKind = nil
				s.downBuffer = 0
				beginMove(s, input, character, Slots.GetUpAttack, s.body.facing)
				stepMove(s, input, character, stage, tuned)
				return States.Attack
			end
		end
	end
	local kind = s.downKind :: string
	local before = s.body
	s.downTick += 1
	-- Se relever : un saut, ou bas sur une plateforme traversable, l'écourte sur la fin
	local under = if before.platform then stage.platforms[before.platform] else nil
	local drops = input.downPressed == true and under ~= nil and under.passThrough
	local leaves = jumpPressed or drops
	if kind == DownKinds.Stand and s.downTick > DownConfig.STAND_CANCEL_TICK and leaves then
		setDown(s, nil)
		s.body = Movement.step(before, input, character.movement, stage)
		return s.body.name
	end
	local speed = if kind == DownKinds.Crash then 0 else Downed.rollSpeed(kind, s.downTick)
	if s.downDirection ~= 0 and (DOWN_STATES[kind] == States.DownRoll or DOWN_STATES[kind] == States.TechRoll) then
		-- Roulade : elle s'arrête au bord au lieu d'en tomber. La poussée de l'éjection s'y ajoute, dans un sens comme dans l'autre
		local moving = table.clone(before)
		moving.vx = s.downDirection * speed
		local body = Movement.step(moving, lockedInput(input), rollStats(character.movement), stage)
		s.body = if body.grounded then body else heldAtEdge(before, body)
	else
		s.body = Movement.step(before, lockedInput(input), actionStats(character.movement), stage)
		if not s.body.grounded then
			-- Glissé hors du bord : il tombe, libre
			setDown(s, nil)
			return s.body.name
		end
	end
	if kind == DownKinds.Crash then
		return if s.downTick <= DownConfig.CRASH_TICKS then States.Crash else States.Downed
	end
	if s.downTick >= Downed.timing(kind) then
		s.downKind = nil
	end
	return DOWN_STATES[kind]
end

-- Cette méthode permet d'avancer d'un tick un combattant étourdi : il tombe comme d'habitude, poussé à part. Au sol, un coup qui met
-- à terre l'y laisse ou il se rattrape (issue #103) ; un coup plus faible l'y pose, et il finit son étourdissement en glissant.
-- Retourne le nom de l'état s'il vient de toucher le sol en culbute.
local function stepTumble(s: State, character: Character, stage: Stage): string?
	local before = s.body
	local body = Movement.step(before, STUNNED_INPUT, character.movement, stage)
	local landed = not before.grounded and body.grounded
	local tumbling = s.downKind == DownKinds.Tumble
	s.body = body
	s.hitstun -= 1
	if tumbling then
		s.tumbleTick += 1
		if landed then
			return landTumble(s)
		end
	end
	return nil
end

-- Cette méthode permet d'avancer d'un tick un combattant libre de ses mouvements.
local function stepFree(s: State, input: Input, character: Character, stage: Stage)
	s.body = Movement.step(s.body, freeInput(input, s.downLock), character.movement, stage)
end

-- Cette méthode permet de savoir si une éjection déjà orientée soulève une cible au sol : pas quand elle est trop faible, elle la
-- fait alors glisser (Ejection.aim).
local function lifts(launch: Types.Launch): boolean
	return launch.vy ~= 0 or Ejection.knocksDown(launch.impulse)
end

-- Cette méthode permet de nommer l'état d'un combattant éjecté ou étourdi lorsqu'un tick se termine : en vol (ou
-- figé par l'arrêt sur image du coup reçu), ou étourdi au sol.
local function stunName(s: State): string
	local pending = s.pending
	return if (pending and lifts(pending)) or not s.body.grounded then States.Tumble else States.Stunned
end

-- Cette méthode permet de savoir si une cible au sol va glisser au lieu de décoller : coup trop faible pour la soulever, ou cible
-- qu'un décalage vers le bas y a posée ou gardée.
local function slides(s: State, launch: Types.Launch): boolean
	return s.body.grounded and (s.settled or not lifts(launch))
end

-- Cette méthode permet de faire partir une éjection lorsque l'arrêt sur image est fini : l'élan du corps est effacé, il est poussé
-- à part.
local function eject(s: State, launch: Types.Launch)
	s.body = Movement.push(s.body, launch.vx, launch.vy, not slides(s, launch))
	s.hitstun = launch.hitstun
end

-- Cette méthode permet de décaler une cible lorsqu'une direction est donnée d'un coup sec pendant son arrêt sur image. Un geste
-- commencé avant l'impact ne compte pas. Ni sa force ni son étourdissement ne changent. Vers le bas contre le sol, elle s'y pose, ou
-- y reste, si le coup (`launch`) ne met pas à terre ; une cible qui va glisser reste au sol, vers le haut aussi.
local function stepNudge(s: State, input: Input, character: Character, stage: Stage, launch: Types.Launch)
	local nudge = input.nudge
	if nudge and nudge.age <= s.ticksInState + 1 then
		local distance = CombatConfig.PAUSE.nudgeDistance
		local up = if slides(s, launch) then 0 else nudge.y
		local lands = not Ejection.knocksDown(launch.impulse)
		local airborne = not s.body.grounded
		s.body = Movement.displace(s.body, nudge.x * distance, up * distance, character.movement, stage, lands)
		if lands and s.body.grounded and (airborne or up < 0) then
			s.settled = true
		end
	end
end

-- Cette méthode permet de savoir si un combattant libre lève (ou garde) son bouclier à ce tick : bouclier tenu, au
-- sol, hors de la préparation d'un saut, réserve non vide, et déplacement qui le permet (ni freinage, ni atterrissage).
local function wantsShield(s: State, input: Input): boolean
	return input.shield == true
		and s.body.grounded
		and s.body.jumpSquat == 0
		and s.shield > 0
		and GroundActions.guard(s.body)
end

-- Cette méthode permet de savoir si un combattant derrière son bouclier descend de sa plateforme à ce tick : coup sec vers le bas, sur
-- une plateforme traversable.
local function dropsThrough(s: State, input: Input, stage: Stage): boolean
	local under = if s.body.platform then stage.platforms[s.body.platform] else nil
	return input.downPressed == true and under ~= nil and under.passThrough == true
end

-- Cette méthode permet d'avancer d'un tick un combattant sans contrôle mais posé (figé derrière son bouclier,
-- bouclier qui se baisse, étourdi après une casse) : il glisse sur son élan, freiné par le sol.
local function stepLocked(s: State, input: Input, character: Character, stage: Stage)
	s.body = Movement.step(s.body, lockedInput(input), actionStats(character.movement), stage)
end

-- Cette méthode permet de casser le bouclier d'un combattant lorsque sa réserve tombe à zéro : projeté tout droit vers le haut, il
-- retombera, se relèvera, puis restera sonné `dizzy` ticks. Retourne le nom de l'état.
local function shatter(s: State, dizzy: number, stats: Types.ShieldStats): string
	s.shield = stats.breakReserve
	s.shieldRest = 0
	s.shieldUp = 0
	s.shieldStun = 0
	s.shieldDrop = 0
	s.shieldBreak = dizzy
	s.mashX = 0
	s.mashY = 0
	s.downKind = DownKinds.BreakFly
	s.downTick = 0
	s.tumbleTick = 0
	s.body = Movement.launch(s.body, 0, stats.breakSpeed)
	return States.TumbleFall
end

-- Cette méthode permet de compter les appuis d'un combattant sonné lorsqu'un tick est simulé : attaque, spécial, saisie ou bouclier
-- (un seul par tick), et une direction différente de la dernière donnée sur le même axe. Le saut ne compte pas.
local function dizzyMashes(s: State, input: Input, pressed: boolean): number
	local count = if pressed then 1 else 0
	local x = if math.abs(input.moveX) > 0.5 then math.sign(input.moveX) else s.mashX
	local y = if input.up == true then 1 elseif input.down then -1 else s.mashY
	if x ~= s.mashX or y ~= s.mashY then
		count += 1
	end
	s.mashX, s.mashY = x, y
	return count
end

-- Cette méthode permet d'avancer d'un tick un combattant dont le bouclier vient de casser : il vole, s'écrase, se relève, sans contrôle ;
-- puis, sonné, chaque appui l'écourte. Ni rattrapage, ni rebord, ni attaque de relevé. Retourne le nom de l'état.
local function stepShattered(
	s: State,
	input: Input,
	character: Character,
	stage: Stage,
	pressed: boolean,
	stats: Types.ShieldStats
): string
	local kind = s.downKind
	s.downTick += 1
	if kind == DownKinds.BreakFly then
		s.tumbleTick += 1
		s.body = Movement.step(s.body, STUNNED_INPUT, character.movement, stage)
		if s.body.grounded then
			s.prone = Downed.isProne(s.tumbleTick)
			s.downKind = DownKinds.BreakCrash
			s.downTick = 0
		end
		return States.TumbleFall
	end
	stepLocked(s, input, character, stage)
	if kind == DownKinds.BreakCrash or kind == DownKinds.BreakStand then
		if s.downTick >= Downed.timing(kind) then
			s.downKind = if kind == DownKinds.BreakCrash then DownKinds.BreakStand else nil
			s.downTick = 0
		end
		return DOWN_STATES[kind]
	elseif not s.body.grounded then
		-- Poussé hors du bord : il tombe, libre
		s.shieldBreak = 0
		return s.body.name
	end
	-- Un appui contre l'étourdissement ne lance rien quand il finit
	s.attackBuffer, s.attackTap, s.grabBuffer, s.specialBuffer = 0, nil, 0, 0
	local mashes = dizzyMashes(s, input, pressed)
	s.mashSeq += mashes
	s.shieldBreak = math.max(s.shieldBreak - 1 - mashes * stats.mashTicks, 0)
	return States.ShieldBreak
end

-- Cette méthode permet de faire évoluer le bouclier à la fin d'un tick, selon l'état qu'il a simulé : levé, il s'use (pas pendant un
-- figement, ni un arrêt sur image, `frozen`) et casse à zéro ; relâché trop tôt, sa bulle protège encore quelques ticks de sa
-- baisse ; sinon la réserve se recharge, sauf pendant une casse. Retourne le nom de l'état, changé s'il casse.
local function updateShield(s: State, name: string, frozen: boolean, input: Input, stats: Types.ShieldStats): string
	local covering = name == States.ShieldDrop and s.shieldUp > 0 and s.shieldUp < stats.coverTicks
	if name == States.ShieldStun then
		s.shieldUp = math.max(s.shieldUp, 1)
	elseif name == States.Shield or covering then
		if frozen then
			return name
		end
		s.shieldUp += 1
		if s.shieldUp > 1 then
			s.shield = Shield.drain(s.shield, s.shieldUp - 2, 1, stats)
			if s.shield <= 0 then
				return shatter(s, Shield.dizzyTicks(input.percent or 0, stats), stats)
			end
		end
	else
		s.shieldUp = 0
		if s.shieldBreak == 0 and not Downed.isBreak(s.downKind) then
			s.shield, s.shieldRest = Shield.regen(s.shield, s.shieldRest, 1, stats)
		end
	end
	return name
end

-- Cette méthode permet de finir une prise sans projection lorsqu'elle est lâchée (serveur, ou marge de sécurité
-- écoulée) : plus de teneur ni de tenu, petit coup abandonné, `lag` ticks sans contrôle, poussé à `vx`. Un tenu
-- repart du point où il était tenu et retombe s'il n'est pas sur le sol.
local function release(s: State, vx: number, lag: number)
	local wasHeld = s.held
	s.holding = nil
	s.holdTicks = 0
	s.pummelTick = 0
	s.held = false
	s.heldTicks = 0
	s.releaseLag = lag
	if wasHeld then
		s.body = Movement.launch(s.body, vx, 0)
	else
		local body = table.clone(s.body)
		body.vx = vx
		s.body = body
	end
end

-- Cette méthode permet de savoir si une touche vient d'être pressée par le combattant tenu lorsqu'un tick est
-- simulé : attaque, saut, bouclier, saisie ou impulsion de direction, toutes comptent pour le matraquage.
local function mashPressed(
	input: Input,
	attackPressed: boolean,
	jumpPressed: boolean,
	shieldPressed: boolean,
	grabPressed: boolean,
	tap: Types.Tap?
): boolean
	return attackPressed or jumpPressed or shieldPressed or grabPressed or tap ~= nil or input.downPressed == true
end

-- Cette méthode permet d'avancer d'un tick un combattant tenu : il reste là où le serveur l'a placé, sans contrôle ;
-- chaque appui compté (au plus un tous les `mashInterval` ticks) sera annoncé au serveur, qui décide de la libération. Il ne se libère
-- seul que longtemps après la fin prévue : une projection lancée au dernier moment, matraquée ou non, le tient encore.
local function stepHeld(s: State, mashing: boolean, stats: Types.GrabStats)
	s.heldTicks -= 1
	if s.mashCooldown > 0 then
		s.mashCooldown -= 1
	end
	if mashing and s.mashCooldown == 0 then
		s.mashSeq += 1
		s.mashCooldown = stats.mashInterval
	end
	if s.heldTicks <= -(DefenseConfig.HOLD_SAFETY_TICKS + DefenseConfig.HELD_THROW_TICKS) then
		release(s, 0, stats.releaseLag)
	end
end

-- Cette méthode permet d'avancer d'un tick un combattant qui en tient un autre : immobile ; attaque pressée, il
-- donne un petit coup (le suivant attend la fin du précédent) ; une direction, il projette la cible devant
-- (direction de son regard) ou derrière lui. La direction déjà tenue au moment de la saisie ne compte qu'une fois
-- relâchée. Rien ne part tant qu'il tire la cible à lui (PULL_TICKS). Sans réponse du serveur, ou passé la durée qu'il a donnée, il
-- lâche seul. Retourne le nom de l'état.
local function stepHold(
	s: State,
	input: Input,
	character: Character,
	stage: Stage,
	pressed: boolean,
	tap: Types.Tap?,
	stats: Types.GrabStats
): string
	local grab = character.moves[Slots.Grab]
	local pummel = grab and grab.pummel
	if s.pummelTick > 0 and pummel then
		s.pummelTick += 1
		if s.pummelTick > pummel.startup + pummel.active + pummel.recovery then
			s.pummelTick = 0
		end
	end
	local direction = s.direction
	if s.holdLock ~= 0 and direction ~= s.holdLock then
		s.holdLock = 0
	end
	if tap and tap.kind == Moves.TapKinds.Side then
		direction = tap.sign
	elseif s.holdLock ~= 0 then
		direction = 0
	end
	if s.holdTicks + 1 == DefenseConfig.PULL_TICKS then
		-- Attaque pressée pendant qu'il tirait : servie maintenant
		pressed = pressed or s.attackBuffer > 0
	end
	if s.pummelTick == 0 and s.holdTicks + 1 >= DefenseConfig.PULL_TICKS then
		local facing = s.body.facing
		local slot = if direction == facing
			then Slots.ThrowForward
			elseif direction == -facing then Slots.ThrowBack
			else nil
		if slot and character.moves[slot] then
			local held = s.holding
			s.holding = nil
			s.holdTicks = 0
			beginMove(s, input, character, slot, facing)
			-- Celui qu'il fait tourner frappe les autres, pas lui-même
			s.struck = { [held] = { [1] = true } }
			stepMove(s, input, character, stage)
			return States.Throw
		elseif pressed and pummel then
			s.attackBuffer = 0
			s.pummelTick = 1
		end
	end
	stepLocked(s, input, character, stage)
	s.holdTicks += 1
	if s.holdTicks > s.holdLimit then
		release(s, 0, stats.releaseLag)
		return States.GrabRelease
	end
	return if s.pummelTick > 0 then States.Pummel else States.Hold
end

-- Cette méthode permet de lancer une esquive aérienne lorsque le bouclier est pressé en l'air : direction tenue
-- (sur place sans direction), chute rapide et coup en attente abandonnés ; c'est la seule de ce passage en l'air.
local function beginAirDodge(s: State, input: Input)
	local x, y = Defense.airDodgeDirection(input.moveX, input.up == true, input.down == true)
	s.airDodgeTick = 0
	s.airDodgeUsed = true
	s.airDodgeX = x
	s.airDodgeY = y
	s.airDodgeSeq += 1
	s.attackBuffer = 0
	s.attackTap = nil
	s.grabBuffer = 0
	s.specialBuffer = 0
	local body = table.clone(s.body)
	body.fastFalling = false
	body.fastFallArmed = false
	s.body = body
end

-- Cette méthode permet d'avancer d'un tick une esquive aérienne, en gardant la maîtrise de la trajectoire comme
-- dans Ultimate. Sur place : élan conservé, gravité normale, dérive avec la direction tenue tout du long. Dirigée :
-- déplacement imposé à vitesse constante pendant `airTravel` ticks (sans gravité), dont une part (`airCarry`) reste
-- à la fin du trajet, puis dérive normale. Aucune action (coup, saut, bouclier, chute rapide) jusqu'à la fin de
-- l'esquive, plus longue dirigée que sur place ; ensuite le combattant reprend la main, sans chute impuissante.
-- L'atterrissage l'interrompt et donne la récupération d'atterrissage.
local function stepAirDodge(s: State, input: Input, character: Character, stage: Stage, stats: Types.DodgeStats)
	s.airDodgeTick += 1
	local before = s.body
	local directed = s.airDodgeX ~= 0 or s.airDodgeY ~= 0
	local body
	if directed and s.airDodgeTick <= stats.airTravel then
		local moving = table.clone(before)
		local speed = stats.airDistance / stats.airTravel * MovementConfig.TICK_RATE
		moving.vx = s.airDodgeX * speed
		moving.vy = s.airDodgeY * speed
		body = Movement.step(moving, lockedInput(input), dodgeStats(character.movement), stage)
		if s.airDodgeTick == stats.airTravel then
			-- Fin du trajet : une part de la vitesse reste, sans arrêt sec
			body.vx = moving.vx * stats.airCarry
			body.vy = moving.vy * stats.airCarry
		end
	else
		-- Dérive : la direction tenue agit comme d'habitude en l'air ; ni saut ni chute rapide
		body = Movement.step(before, driftInput(input, true), character.movement, stage)
	end
	s.body = body
	if body.grounded then
		s.airDodgeTick = 0
		s.landingLag = stats.airLandingLag
		s.attackLanding = false
		s.dodgeLanding = true
	elseif s.airDodgeTick >= Defense.airDodgeDuration(s.airDodgeX, s.airDodgeY, stats) then
		s.airDodgeTick = 0
	end
end

-- Cette méthode permet d'oublier le rebord d'un combattant lorsqu'il le quitte (ou en est arraché) : plus de bloc,
-- plus d'action en cours.
local function clearLedge(s: State)
	s.ledgePlatform = nil
	s.ledgeAction = nil
	s.ledgeTick = 0
	s.ledgeHang = 0
end

-- Cette méthode permet de savoir si un combattant peut s'accrocher à ce tick, d'après ce qu'il vient de simuler
-- (`name`) : libre en l'air, en esquive aérienne ou en chute impuissante, en descente, bas non tenu, sans prise en
-- cours ni coup (sauf la récupération d'un coup qui s'accroche, le spécial haut), et le délai avant de se raccrocher
-- écoulé. Un rebord tenu par un autre est écarté par Ledge.detect.
local function canCatch(s: State, input: Input, name: string, character: Character): boolean
	local body = s.body
	local move = if s.moveId then character.moves[s.moveId] else nil
	local moveCatches = move ~= nil
		and move.grabsLedge == true
		and Moves.phase(move, s.moveTick, s.charge) == Moves.Phases.Recovery
	return not body.grounded
		and body.vy + body.pushY <= 0
		and not input.down
		and s.ledgePlatform == nil
		and s.ledgeCooldown == 0
		and (s.moveId == nil or moveCatches)
		and s.hitstun == 0
		and not s.held
		and s.holding == nil
		and not Downed.isBreak(s.downKind)
		and (
			name == body.name
			or name == States.AirDodge
			or name == States.Helpless
			or name == States.TumbleFall
			or moveCatches
		)
end

-- Cette méthode permet d'accrocher un combattant à un rebord lorsqu'il passe à portée en tombant : placé contre le
-- bloc, tourné vers le stage, immobile ; esquive en cours (ou récupération du spécial haut) abandonnée ; saut en
-- l'air, esquive aérienne et spécial haut rendus (fin de la chute impuissante) ; intangible d'autant moins longtemps
-- qu'il s'est déjà accroché sans repasser par le sol.
local function grabLedge(s: State, ledge: Ledge.Ledge, character: Character, ledgeStats: Types.LedgeStats)
	local stats = character.movement
	endMove(s)
	if s.downKind then
		setDown(s, nil)
	end
	s.helpless = false
	s.helplessSlot = nil
	s.specialBuffer = 0
	local x, y = Ledge.hangPosition(ledge, stats)
	local body = Movement.launch(s.body, 0, 0)
	body.x = x
	body.y = y
	body.facing = -ledge.side
	body.airJumpsLeft = stats.airJumps
	s.body = body
	s.ledgePlatform = ledge.platform
	s.ledgeSide = ledge.side
	s.ledgeAction = nil
	s.ledgeTick = 0
	s.ledgeHang = 0
	s.ledgeGrabs += 1
	s.ledgeIntangible = Ledge.hangIntangible(s.ledgeGrabs, ledgeStats)
	s.ledgeSeq += 1
	s.airDodgeTick = 0
	s.airDodgeUsed = false
	s.counterAirSeq = 0
	s.dodgeLanding = false
	s.landingLag = 0
end

-- Cette méthode permet de lâcher le rebord lorsque le combattant le demande (bas, direction opposée au stage) ou
-- qu'il y est resté trop longtemps : il tombe de là où il pendait, saut en l'air gardé, et ne peut pas se raccrocher
-- tout de suite.
local function dropLedge(s: State, input: Input)
	local body = Movement.launch(s.body, 0, 0)
	body.jumpHeld = input.jump
	body.downHeld = input.down
	s.body = body
	clearLedge(s)
	s.ledgeCooldown = LedgeConfig.REGRAB_TICKS
end

-- Cette méthode permet d'avancer d'un tick une façon de quitter le rebord par le haut (remontée, roulade, remontée de
-- l'attaque, saut) : le corps suit le trajet de Ledge.actionPosition ; au bout, il est posé sur le dessus du bloc
-- (l'attaque lance alors son coup), ou part en saut haut, saut en l'air gardé. Retourne le nom de l'état.
local function stepLedgeAction(
	s: State,
	input: Input,
	character: Character,
	stage: Stage,
	ledge: Ledge.Ledge,
	ledgeStats: Types.LedgeStats
): string
	local stats = character.movement
	local kind = s.ledgeAction :: string
	s.ledgeTick += 1
	local x, y = Ledge.actionPosition(ledge, kind, s.ledgeTick, stage, stats, ledgeStats)
	local body = table.clone(s.body)
	-- Vitesse donnée pour la réplication : celle du trajet
	body.vx = (x - body.x) * MovementConfig.TICK_RATE
	body.vy = (y - body.y) * MovementConfig.TICK_RATE
	body.x = x
	body.y = y
	body.jumpHeld = input.jump
	body.downHeld = input.down
	s.body = body
	local name = if kind == LedgeKinds.Roll
		then States.LedgeRoll
		elseif kind == LedgeKinds.Jump then States.LedgeJump
		else States.LedgeClimb
	if s.ledgeTick < Ledge.actionTicks(kind, ledgeStats) then
		return name
	end
	local facing = -ledge.side
	if kind == LedgeKinds.Jump then
		local launched = Movement.launch(body, 0, stats.jumpSpeed)
		launched.vx = 0
		s.body = launched
		s.ledgeCooldown = LedgeConfig.REGRAB_TICKS
	else
		local standing = Movement.newState(x, ledge.y, facing, stats, stage)
		standing.airJumpsLeft = stats.airJumps
		standing.stickSide, standing.stickTicks = body.stickSide, body.stickTicks
		s.body = standing
		if kind == LedgeKinds.Attack and character.moves[Slots.LedgeAttack] then
			beginMove(s, input, character, Slots.LedgeAttack, facing)
		end
	end
	clearLedge(s)
	return name
end

-- Cette méthode permet de lancer une façon de quitter le rebord (remontée, roulade, attaque, saut) lorsque le
-- combattant accroché la demande : intangible le temps prévu, et le premier tick du trajet est simulé.
local function beginLedgeAction(
	s: State,
	input: Input,
	character: Character,
	stage: Stage,
	ledge: Ledge.Ledge,
	ledgeStats: Types.LedgeStats,
	kind: string
): string
	s.ledgeAction = kind
	s.ledgeTick = 0
	s.ledgeIntangible = Ledge.intangibleTicks(kind, ledgeStats)
	s.attackBuffer = 0
	s.attackTap = nil
	s.grabBuffer = 0
	s.specialBuffer = 0
	return stepLedgeAction(s, input, character, stage, ledge, ledgeStats)
end

-- Cette méthode permet d'avancer d'un tick un combattant au rebord : accroché, il reste contre le bloc ; passé le
-- temps de s'accrocher (CATCH_TICKS), saut = saut depuis le rebord, attaque = attaque de remontée, bouclier =
-- roulade de remontée, direction du stage (ou haut sans saut) = remontée, bas ou direction opposée = lâcher ; au bout
-- de `hangMax` ticks il lâche de lui-même. Retourne le nom de l'état.
local function stepLedge(
	s: State,
	input: Input,
	character: Character,
	stage: Stage,
	ledgeStats: Types.LedgeStats,
	attackPressed: boolean,
	jumpPressed: boolean,
	shieldPressed: boolean
): string
	local ledge = Ledge.get(stage, s.ledgePlatform, s.ledgeSide)
	if not ledge then
		dropLedge(s, input)
		return s.body.name
	end
	if s.ledgeAction then
		return stepLedgeAction(s, input, character, stage, ledge, ledgeStats)
	end
	s.ledgeHang += 1
	local body = table.clone(s.body)
	body.vx = 0
	body.vy = 0
	body.jumpHeld = input.jump
	body.downHeld = input.down
	s.body = body
	if s.ledgeHang > LedgeConfig.CATCH_TICKS then
		local toStage = -ledge.side
		if jumpPressed then
			return beginLedgeAction(s, input, character, stage, ledge, ledgeStats, LedgeKinds.Jump)
		elseif attackPressed or s.attackBuffer > 0 then
			local kind = if character.moves[Slots.LedgeAttack] then LedgeKinds.Attack else LedgeKinds.Climb
			return beginLedgeAction(s, input, character, stage, ledge, ledgeStats, kind)
		elseif shieldPressed then
			return beginLedgeAction(s, input, character, stage, ledge, ledgeStats, LedgeKinds.Roll)
		elseif s.direction == toStage or (input.up == true and not input.jump) then
			return beginLedgeAction(s, input, character, stage, ledge, ledgeStats, LedgeKinds.Climb)
		elseif s.direction == -toStage or input.down then
			dropLedge(s, input)
			return States.Fall
		end
	end
	if s.ledgeHang >= ledgeStats.hangMax then
		dropLedge(s, input)
		return States.Fall
	end
	return States.LedgeHang
end

-- Cette méthode permet de créer l'état d'un combattant lorsqu'il apparaît : immobile, sans coup en cours, réserve
-- du bouclier pleine (`tuning` : réglages en vigueur, CombatConfig.TUNING par défaut). Une attaque, un bouclier ou
-- une saisie déjà tenus ne déclenchent rien.
function Fighter.newState(
	x: number,
	y: number,
	facing: number,
	character: Character,
	stage: Stage,
	tuning: Types.Tuning?
): State
	local stats = (tuning or CombatConfig.TUNING).shield
	local body = Movement.newState(x, y, facing, character.movement, stage)
	return {
		body = body,
		name = body.name,
		ticksInState = 0,
		moveId = nil,
		moveTick = 0,
		moveSeq = 0,
		charge = 0,
		charging = false,
		tap = nil,
		tapAge = INPUT_AGE_CAP,
		attackTap = nil,
		struck = {},
		hitlag = 0,
		pending = nil,
		hitstun = 0,
		settled = false,
		landingLag = 0,
		attackLanding = false,
		attackBuffer = 0,
		attackHeld = true,
		downLock = false,
		shield = stats.max,
		shieldUp = 0,
		shieldRest = 0,
		shieldStun = 0,
		shieldDrop = 0,
		shieldBreak = 0,
		mashX = 0,
		mashY = 0,
		shieldHeld = true,
		shieldAge = INPUT_AGE_CAP,
		grabHeld = true,
		grabBuffer = 0,
		direction = 0,
		rollDirection = 0,
		dashRoll = 0,
		holding = nil,
		holdTicks = 0,
		holdLimit = 0,
		holdLock = 0,
		pummelTick = 0,
		held = false,
		heldTicks = 0,
		mashCooldown = 0,
		mashSeq = 0,
		releaseLag = 0,
		airDodgeTick = 0,
		airDodgeX = 0,
		airDodgeY = 0,
		airDodgeSeq = 0,
		airDodgeUsed = false,
		dodgeLanding = false,
		ledgePlatform = nil,
		ledgeSide = 0,
		ledgeAction = nil,
		ledgeTick = 0,
		ledgeHang = 0,
		ledgeGrabs = 0,
		ledgeIntangible = 0,
		ledgeCooldown = 0,
		ledgeSeq = 0,
		specialHeld = true,
		specialBuffer = 0,
		helpless = false,
		helplessSlot = nil,
		objectTicks = {},
		rebound = 0,
		reboundTotal = 0,
		reboundVx = nil,
		riposte = nil,
		counterAirSeq = 0,
		downKind = nil,
		downTick = 0,
		downSeq = 0,
		tumbleTick = 0,
		prone = false,
		downDirection = 0,
		downBuffer = 0,
		downIntangible = 0,
		rebirthTick = nil,
	}
end

-- Cette méthode permet de créer l'état d'un combattant lorsqu'il revient après une vie perdue : couché sur son socle, en haut des
-- limites, dans la colonne `x`.
function Fighter.newRebirth(x: number, facing: number, character: Character, stage: Stage, tuning: Types.Tuning?): State
	local s = Fighter.newState(x, Rebirth.height(stage, 0), facing, character, stage, tuning)
	s.rebirthTick = 0
	s.name = States.RebirthDown
	return s
end

-- Cette méthode permet de savoir si une touche vient d'être pressée : ce que dit l'entrée, sinon le passage de relâché à tenu.
local function newlyPressed(signalled: boolean?, down: boolean?, before: boolean): boolean
	return if signalled ~= nil then signalled else down == true and not before
end

-- Cette méthode permet de faire tomber un combattant de son socle lorsqu'il le quitte, ou que le serveur y met fin : ce qu'il tenait
-- reste tenu, son saut en l'air est intact. Retourne un nouvel état.
function Fighter.leaveRebirth(state: State): State
	local s = table.clone(state)
	s.rebirthTick = nil
	s.body = Movement.launch(state.body, 0, 0)
	s.name = States.Fall
	s.ticksInState = 0
	return s
end

-- Cette méthode permet d'avancer d'un tick un combattant sur son socle : il descend, se relève, puis tombe dès qu'il agit ou à la fin
-- du temps. L'action qui l'en fait partir est perdue, sauf un spécial, qui sort en l'air (règle de la référence).
local function stepRebirth(state: State, input: Input, stage: Stage): State
	local s = table.clone(state)
	local body = Movement.readStick(state.body, input)
	local special = newlyPressed(input.specialPressed, input.special, state.specialHeld)
	local acts = special
		or newlyPressed(input.attackPressed, input.attack, state.attackHeld)
		or newlyPressed(input.grabPressed, input.grab, state.grabHeld)
		or newlyPressed(input.jumpPressed, input.jump, state.body.jumpHeld)
		or input.moveX ~= 0
		or input.down == true
		or input.shield == true
	s.attackHeld, s.grabHeld = input.attack == true, input.grab == true
	s.shieldHeld, s.specialHeld = input.shield == true, input.special == true
	s.direction = math.sign(input.moveX)
	body.jumpHeld, body.downHeld = input.jump, input.down
	s.body = body

	local tick = (state.rebirthTick :: number) + 1
	if (acts and tick > RebirthConfig.READY_TICK) or tick >= RebirthConfig.MAX_TICKS then
		s = Fighter.leaveRebirth(s)
		s.specialBuffer = if special then CombatConfig.SPECIAL_BUFFER_TICKS else 0
		return s
	end
	s.rebirthTick = tick
	s.name = Rebirth.stateAt(tick)
	-- Vitesse du socle : montrée aux autres clients, elle ne le déplace pas
	local y = Rebirth.height(stage, tick)
	body.vy = (y - body.y) / MovementConfig.TICK_DURATION
	body.y = y
	s.ticksInState = if s.name == state.name then state.ticksInState + 1 else 0
	return s
end

-- Cette méthode permet d'avancer un combattant d'un tick lorsque ses entrées sont connues ; elle retourne un
-- nouvel état sans modifier celui qu'elle reçoit. Ordre : arrêt sur image, étourdissement, tenu, libéré, il tient,
-- casse du bouclier, figement derrière lui, récupération d'atterrissage, esquive aérienne, baisse
-- du bouclier, coup en cours, bouclier (roulade, saisie), esquive aérienne, saisie, nouveau coup, sinon déplacement
-- libre ; rebord : accroché (ou en train de le quitter) après la prise, et accroche au rebord
-- quand un combattant libre passe à portée en tombant. L'état porte le nom de ce que le tick a simulé : un coup de N ticks est nommé
-- « coup » pendant N ticks exactement. Mis à terre (issue #103) : culbute, écrasé, allongé ou en train de se relever, juste après
-- le rebord. `tuning` : réglages en vigueur (CombatConfig.TUNING par défaut).
function Fighter.step(state: State, input: Input, character: Character, stage: Stage, tuning: Types.Tuning?): State
	if state.rebirthTick then
		return stepRebirth(state, input, stage)
	end
	local s = table.clone(state)
	local name = state.name
	local frozen = state.hitlag > 0
	local tuned = tuning or CombatConfig.TUNING
	local shieldStats = tuned.shield
	local grabStats = tuned.grab
	local dodgeTuning = tuned.dodge
	local ledgeStats = tuned.ledge
	s.shield = math.min(s.shield, shieldStats.max)
	-- Le stick est suivi à chaque tick, même figé : une direction tenue pendant un coup n'est pas un coup sec à sa fin
	s.body = Movement.readStick(s.body, input)
	input = table.clone(input)
	input.prepared = true

	local pressed = input.attack == true and not state.attackHeld
	if input.attackPressed ~= nil then
		pressed = input.attackPressed
	end
	s.attackHeld = input.attack == true
	local grabPressed = input.grab == true and not state.grabHeld
	if input.grabPressed ~= nil then
		grabPressed = input.grabPressed
	end
	s.grabHeld = input.grab == true
	if grabPressed then
		s.grabBuffer = CombatConfig.ATTACK_BUFFER_TICKS
	end
	local shieldPressed = input.shield == true and not state.shieldHeld
	s.shieldHeld = input.shield == true
	-- Compté pendant un arrêt sur image aussi : l'appui fait à l'impact vaut encore à l'atterrissage qui suit
	s.shieldAge = if shieldPressed or input.shieldTapped then 0 else math.min(s.shieldAge + 1, INPUT_AGE_CAP)
	local specialPressed = input.special == true and not state.specialHeld
	if input.specialPressed ~= nil then
		specialPressed = input.specialPressed
	end
	s.specialHeld = input.special == true
	if specialPressed then
		s.specialBuffer = CombatConfig.SPECIAL_BUFFER_TICKS
	end
	s.direction = if input.moveX > 0 then 1 elseif input.moveX < 0 then -1 else 0
	-- Impulsion de direction : retenue avec l'appui sur attaque fait au plus SMASH_INPUT_WINDOW_TICKS ticks après
	-- elle, ou arrivée au plus SMASH_LATE_TICKS ticks après un appui pas encore servi
	local tap = readTap(input)
	if tap then
		s.tap = tap
		s.tapAge = 0
	else
		s.tapAge = math.min(s.tapAge + 1, INPUT_AGE_CAP)
	end
	if pressed then
		s.attackBuffer = CombatConfig.ATTACK_BUFFER_TICKS
		s.attackTap = if s.tap and s.tapAge <= CombatConfig.SMASH_INPUT_WINDOW_TICKS then s.tap else nil
	elseif
		tap
		and s.attackBuffer > 0
		and not s.attackTap
		and CombatConfig.ATTACK_BUFFER_TICKS - s.attackBuffer <= CombatConfig.SMASH_LATE_TICKS
	then
		s.attackTap = tap
	end
	if s.downLock and not input.down then
		s.downLock = false
	end
	-- Objets « un seul à la fois » : leur durée de vie s'écoule, même pendant un arrêt sur image du lanceur
	if next(s.objectTicks) ~= nil then
		local remaining = {}
		for objectSlot, ticks in s.objectTicks do
			if ticks > 1 then
				remaining[objectSlot] = ticks - 1
			end
		end
		s.objectTicks = remaining
	end

	if s.hitlag > 0 then
		-- Arrêt sur image : tout est figé (l'attaquant garde le nom de son coup), et l'éjection reçue part à la fin
		s.hitlag -= 1
		if s.downKind == DownKinds.Tumble then
			s.tumbleTick += 1
		end
		if s.pending then
			-- Il garde le nom pris à l'impact (stunName), même décalé hors du sol
			if s.hitlag == 0 then
				eject(s, s.pending)
				s.pending = nil
			else
				stepNudge(s, input, character, stage, s.pending)
			end
		elseif s.reboundVx and s.hitlag == 0 then
			-- Fin de la pause d'une attaque annulée : le recul part, à la place de l'élan (pas de la poussée, qui s'use à part)
			s.body = table.clone(s.body)
			s.body.vx = s.reboundVx
			s.reboundVx = nil
		end
	else
		if s.ledgeIntangible > 0 then
			s.ledgeIntangible -= 1
		end
		if s.downIntangible > 0 then
			s.downIntangible -= 1
		end
		if s.ledgeCooldown > 0 and s.ledgePlatform == nil then
			s.ledgeCooldown -= 1
		end
		local wasShielding = state.name == States.Shield or state.name == States.ShieldStun
		-- Nouvel appui sur saut, déduit comme le fait le déplacement : il fait sauter depuis le bouclier
		local jumpPressed = input.jump == true and not s.body.jumpHeld
		if input.jumpPressed ~= nil then
			jumpPressed = input.jumpPressed
		end
		if s.hitstun > 0 then
			name = stepTumble(s, character, stage) or stunName(s)
		elseif s.held then
			stepHeld(s, mashPressed(input, pressed, jumpPressed, shieldPressed, grabPressed, tap), grabStats)
			name = if s.held then States.Held else States.GrabRelease
		elseif s.releaseLag > 0 then
			-- Prise finie sans projection : il glisse sur la poussée, sans contrôle
			stepLocked(s, input, character, stage)
			s.releaseLag -= 1
			name = States.GrabRelease
		elseif s.holding ~= nil then
			name = stepHold(s, input, character, stage, pressed, tap, grabStats)
		elseif s.ledgePlatform ~= nil then
			name = stepLedge(s, input, character, stage, ledgeStats, pressed, jumpPressed, shieldPressed)
		elseif s.shieldBreak > 0 or Downed.isBreak(s.downKind) then
			local mashed = pressed or specialPressed or grabPressed or shieldPressed
			name = stepShattered(s, input, character, stage, mashed, shieldStats)
		elseif s.downKind == DownKinds.Tumble then
			name = stepTumbleFall(s, input, character, stage, jumpPressed, tuned)
		elseif s.downKind ~= nil then
			local stands = input.up == true or shieldPressed or jumpPressed
			name = stepDown(s, input, character, stage, pressed or specialPressed, stands, jumpPressed, tuned)
		elseif s.rebound > 0 then
			-- Repoussé par l'attaque croisée, sans contrôle ; poussé hors du bord, il tombe
			stepLocked(s, input, character, stage)
			s.rebound = if s.body.grounded then s.rebound - 1 else 0
			name = if s.body.grounded then States.Rebound else s.body.name
		elseif s.shieldStun > 0 then
			-- Figé derrière le bouclier, poussé par le coup bloqué ; poussé hors du bord, il tombe
			stepLocked(s, input, character, stage)
			s.shieldStun = if s.body.grounded then s.shieldStun - 1 else 0
			name = if s.body.grounded then States.ShieldStun else s.body.name
		elseif s.landingLag > 0 then
			stepLanding(s, input, character, stage)
			name = if s.dodgeLanding then States.DodgeLand else States.AttackLand
			if s.landingLag == 0 then
				s.dodgeLanding = false
			end
		elseif s.airDodgeTick > 0 then
			stepAirDodge(s, input, character, stage, dodgeTuning)
			name = States.AirDodge
		elseif s.helpless then
			name = stepHelpless(s, input, character, stage, tuned)
		else
			-- Bouclier relâché (sans saut) : il se baisse, sans action. À peine levé, il finit d'abord de se lever
			local entering = false
			if wasShielding and not wantsShield(s, input) and not jumpPressed and s.body.grounded then
				entering = state.name == States.Shield and s.shieldUp < shieldStats.entryTicks
				s.shieldDrop = if entering then 0 else shieldStats.dropLag
			end
			if tap and s.moveId then
				tryUpgradeMove(s, input, character, tap)
				tryUpgradeSpecial(s, input, character, tap)
			end
			local slot = s.moveId
			local move = Fighter.currentMove(s, character)
			if s.shieldDrop == 0 and not move and s.body.grounded then
				-- Libre au sol : départ, demi-tour, freinage et atterrissage avancent avant que ses actions soient lues
				s.body = Movement.advance(s.body, character.movement)
			end
			local dashRoll = s.dashRoll
			s.dashRoll = 0
			if s.shieldDrop > 0 then
				stepLocked(s, input, character, stage)
				s.shieldDrop = if s.body.grounded then s.shieldDrop - 1 else 0
				name = States.ShieldDrop
			elseif move then
				stepMove(s, input, character, stage, tuned)
				name = moveStateName(slot :: string, move, s.body)
			elseif (entering or wantsShield(s, input)) and not jumpPressed then
				-- Bouclier levé : immobile (il glisse sur son élan) ; il peut sauter, rouler (impulsion de côté), saisir (attaque ou
				-- touche de saisie) ou descendre d'une plateforme (coup sec vers le bas). Glissé hors du bord, le bouclier tombe
				local aimed = s.attackTap ~= nil and s.attackTap.aim
				local rollSide = if tap and tap.kind == Moves.TapKinds.Side then tap.sign else dashRoll
				if character.moves[Slots.DodgeRoll] and state.name == States.Shield and rollSide ~= 0 then
					beginMove(s, input, character, Slots.DodgeRoll, -rollSide)
					s.rollDirection = rollSide
					stepMove(s, input, character, stage)
					name = States.Roll
				elseif character.moves[Slots.Grab] and (s.grabBuffer > 0 or (s.attackBuffer > 0 and not aimed)) then
					beginMove(s, input, character, Slots.Grab, s.body.facing)
					stepMove(s, input, character, stage)
					name = States.Grab
				elseif state.name == States.Shield and dropsThrough(s, input, stage) then
					stepFree(s, input, character, stage)
					name = s.body.name
				else
					-- Pressé au tout début d'un départ, il donne la roulade avant ; le serveur doit voir le bouclier levé d'abord
					local dash = s.body.ground == Movement.States.Dash and s.body.groundFlag
					if dash and shieldPressed and s.body.groundTick <= DefenseConfig.DASH_ROLL_TICKS then
						s.dashRoll = s.body.facing
					end
					stepLocked(s, input, character, stage)
					name = if s.body.grounded then States.Shield else s.body.name
				end
			elseif not s.body.grounded and shieldPressed and not s.airDodgeUsed then
				-- Bouclier pressé en l'air : esquive aérienne, une par passage en l'air
				beginAirDodge(s, input)
				stepAirDodge(s, input, character, stage, dodgeTuning)
				name = States.AirDodge
			else
				-- Saut depuis le bouclier : le bouclier tombe sans délai, le saut part. La saisie passe avant un
				-- coup pressé au même moment, le spécial aussi ; tous deux annulent un saut en préparation
				local grabs = s.grabBuffer > 0 and s.body.grounded and GroundActions.guard(s.body)
				if grabs and character.moves[Slots.Grab] then
					beginMove(s, input, character, Slots.Grab, s.body.facing)
				elseif s.specialBuffer > 0 and not wasShielding then
					tryStartSpecial(s, input, character)
				elseif s.attackBuffer > 0 and not wasShielding then
					tryStartMove(s, input, character)
				end
				slot = s.moveId
				move = Fighter.currentMove(s, character)
				if move then
					stepMove(s, input, character, stage, tuned)
					name = moveStateName(slot :: string, move, s.body)
				else
					stepFree(s, input, character, stage)
					name = s.body.name
				end
			end
		end
		-- Rebord à portée en tombant : il s'y accroche, sans bouton
		if canCatch(s, input, name, character) then
			local ledge = Ledge.detect(stage, s.body.x, s.body.y, character.movement, ledgeStats, input.blockedLedges)
			if ledge then
				grabLedge(s, ledge, character, ledgeStats)
				name = States.LedgeHang
			end
		end
		if s.attackBuffer > 0 then
			s.attackBuffer -= 1
			if s.attackBuffer == 0 then
				s.attackTap = nil
			end
		end
		if s.grabBuffer > 0 then
			s.grabBuffer -= 1
		end
		if s.specialBuffer > 0 then
			s.specialBuffer -= 1
		end
	end

	-- Au sol, l'esquive aérienne et le ralentissement du contre sont rendus, le compte des accroches repart de zéro
	if s.body.grounded then
		s.airDodgeUsed = false
		s.counterAirSeq = 0
		s.ledgeGrabs = 0
	end
	name = updateShield(s, name, frozen, input, shieldStats)
	s.ticksInState = if name == state.name then state.ticksInState + 1 else 0
	s.name = name
	return s
end

-- Cette méthode permet de savoir si le bord vient d'écourter la récupération d'une attaque aérienne lorsqu'un tick se
-- termine : arrêté ou tombé, il est libre avant l'heure annoncée.
function Fighter.recoveredEarly(previous: State, state: State): boolean
	return previous.attackLanding and previous.landingLag > 1 and state.landingLag == 0
end

-- Cette méthode permet d'arracher un combattant à une prise, à une esquive ou au rebord lorsqu'un coup le touche,
-- qu'il est saisi ou qu'il bloque : il ne tient plus, n'est plus tenu, n'esquive plus, lâche le rebord (sans délai
-- pour s'y raccrocher ni intangibilité), retrouve son esquive aérienne et son spécial haut (fin de la chute
-- impuissante).
local function interrupt(s: State)
	s.holding = nil
	s.holdTicks = 0
	s.pummelTick = 0
	s.held = false
	s.heldTicks = 0
	s.releaseLag = 0
	s.rebound = 0
	s.reboundVx = nil
	s.airDodgeTick = 0
	s.airDodgeUsed = false
	s.counterAirSeq = 0
	s.dodgeLanding = false
	s.grabBuffer = 0
	clearLedge(s)
	s.ledgeIntangible = 0
	s.ledgeCooldown = 0
	-- Au sol ou en culbute : un coup reçu l'y remet s'il est assez fort
	s.downKind = nil
	s.downBuffer = 0
	s.downIntangible = 0
	-- Spéciaux : la chute impuissante s'arrête (le spécial haut est rendu)
	s.helpless = false
	s.helplessSlot = nil
	s.specialBuffer = 0
	-- Touché sur son socle, protection écoulée (client resté muet) : il en tombe
	s.rebirthTick = nil
end

-- Cette méthode permet de faire encaisser une éjection à un combattant lorsqu'un coup le touche : ce qu'il faisait
-- est interrompu (bouclier compris), il est figé le temps de l'arrêt sur image puis part étourdi. Sonné après une casse, il en sort. Le
-- compte des accroches au rebord repart de zéro. Il se tourne vers ce qui l'a frappé, au tick de l'impact (issue #130).
function Fighter.applyHit(state: State, launch: Types.Launch, _tuning: Types.Tuning?): State
	local s = table.clone(state)
	endMove(s)
	interrupt(s)
	s.ledgeGrabs = 0
	s.landingLag = 0
	s.attackBuffer = 0
	s.attackTap = nil
	s.hitstun = 0
	s.shieldUp = 0
	s.shieldStun = 0
	s.shieldDrop = 0
	s.shieldBreak = 0
	s.body = Movement.face(s.body, StruckLook.facing(launch.impulse.direction))
	-- Assez fort, il l'envoie en l'air : il culbutera jusqu'au sol
	if Ejection.knocksDown(launch.impulse) then
		s.downKind = DownKinds.Tumble
		s.tumbleTick = 1
	end
	-- La direction se décide ici, à l'impact : le serveur voit la cible en retard, elle seule sait si elle est au sol
	s.settled = false
	s.struckFrom = { body = state.body, hitstun = launch.hitstun }
	local pending: Types.Launch = table.clone(launch)
	pending.vx, pending.vy = Ejection.aim(launch.impulse, s.body.grounded)
	if launch.hitlag > 0 then
		s.hitlag = launch.hitlag
		s.pending = pending
	else
		s.hitlag = 0
		s.pending = nil
		eject(s, pending)
	end
	s.name = stunName(s)
	s.ticksInState = 0
	return s
end

-- Cette méthode permet de faire encaisser à un combattant un coup bloqué par son bouclier lorsque le serveur l'a
-- résolu : il est figé le temps de l'arrêt sur image, puis poussé et figé (shield stun) ; si la réserve est tombée
-- à zéro, le bouclier casse et le projette en l'air. La réserve devient celle calculée par le serveur. Le reste d'une
-- éjection n'est pas effacé : il finit de s'user. Déjà cassé ici (le serveur l'a vu se vider aussi) : rien de plus.
function Fighter.applyBlock(state: State, block: Types.Block, tuning: Types.Tuning?): State
	if block.broken and state.shieldBreak > 0 then
		return state
	end
	local s = table.clone(state)
	endMove(s)
	interrupt(s)
	s.landingLag = 0
	s.attackBuffer = 0
	s.attackTap = nil
	s.hitstun = 0
	s.pending = nil
	s.shieldDrop = 0
	s.shield = block.shield
	s.hitlag = block.hitlag
	if block.broken then
		s.name = shatter(s, block.stun, (tuning or CombatConfig.TUNING).shield)
	else
		s.shieldStun = block.stun
		s.shieldUp = math.max(s.shieldUp, 1)
		s.body = table.clone(s.body)
		s.body.vx = block.vx
		s.name = States.ShieldStun
	end
	s.ticksInState = 0
	return s
end

-- Cette méthode permet de savoir si un combattant est figé par un coup reçu ou étourdi lorsqu'on l'affiche : son demi-tour vers
-- l'attaquant ne se montre pas, il est déjà fait.
function Fighter.isStruck(state: State): boolean
	return state.pending ~= nil or state.hitstun > 0
end

-- Cette méthode permet de savoir si un combattant encaisserait un coup avec son contre lorsqu'on le vise : pendant la
-- fenêtre active, pas pendant la riposte.
function Fighter.isCountering(state: State, character: Character): boolean
	local move = Fighter.currentMove(state, character)
	return move ~= nil and move.counter ~= nil and Moves.phase(move, state.moveTick) == Moves.Phases.Active
end

-- Cette méthode permet de lancer la riposte d'un contre (`slot`) lorsque le serveur juge qu'il a encaissé un coup :
-- tourné vers l'attaquant (`facing`), figé `hitlag` ticks, puis le coup rendu part avec `damage` points. Le serveur
-- décide : le contre a pu finir chez le client entre-temps, il riposte quand même, sauf accroché ou pris dans une prise.
-- Le ralentissement en l'air n'est pas rendu.
function Fighter.applyCounter(
	state: State,
	character: Character,
	slot: string,
	facing: number,
	damage: number,
	hitlag: number
): State
	local occupied = state.held or state.holding ~= nil or state.ledgePlatform ~= nil
	if occupied or not Counter.riposteOf(character.moves[slot]) then
		return state
	end
	local s = table.clone(state)
	endMove(s)
	s.moveId = slot
	s.riposte = damage
	s.struck = {}
	s.hitlag = hitlag
	s.pending = nil
	s.hitstun = 0
	s.landingLag = 0
	s.rebound = 0
	s.reboundVx = nil
	s.airDodgeTick = 0
	s.attackBuffer = 0
	s.attackTap = nil
	s.grabBuffer = 0
	s.specialBuffer = 0
	s.shieldUp = 0
	s.shieldStun = 0
	s.shieldDrop = 0
	s.helpless = false
	s.helplessSlot = nil
	s.downKind = nil
	s.downIntangible = 0
	local body = table.clone(s.body)
	body.facing = if facing < 0 then -1 else 1
	body.jumpSquat = 0
	s.body = body
	s.name = if body.grounded then States.Attack else States.AirAttack
	s.ticksInState = 0
	return s
end

-- Cette méthode permet de savoir si la bulle d'un combattant le protège lorsqu'on l'annonce, qu'on le vise ou qu'on le dessine : figé
-- par un coup bloqué compris, et début d'une baisse commencée trop tôt.
function Fighter.isShielding(state: State): boolean
	return state.name == States.Shield
		or state.name == States.ShieldStun
		or (state.name == States.ShieldDrop and state.shieldUp > 0)
end

-- Cette méthode permet de placer la bulle d'un combattant simulé ici lorsqu'on le vise ou qu'on le dessine ; nil sans bouclier levé.
function Fighter.bubble(state: State, tuning: Types.Tuning?): Hitboxes.Shape?
	if not Fighter.isShielding(state) then
		return nil
	end
	local body = state.body
	return Shield.bubble(body.x, body.y, body.facing, state.shield, (tuning or CombatConfig.TUNING).shield)
end

-- Cette méthode permet de lister les zones du coup en cours placées dans le plan lorsqu'on cherche des cibles ou
-- qu'on les affiche (debug) ; `margin` les agrandit. La zone de la saisie suit la portée en vigueur (`tuning`,
-- CombatConfig.TUNING par défaut). Liste vide hors de la fenêtre active.
function Fighter.activeShapes(
	state: State,
	character: Character,
	margin: number?,
	tuning: Types.Tuning?
): { { index: number, shape: Hitboxes.Shape } }
	local shapes = {}
	local move = Fighter.currentMove(state, character)
	if not move then
		return shapes
	end
	local rangeScale = if state.moveId == Slots.Grab then (tuning or CombatConfig.TUNING).grab.rangeScale else 1
	local body = state.body
	for _, index in Moves.activeHitboxes(move, state.moveTick, state.charge) do
		local hitbox = Defense.grabHitbox(move.hitboxes[index], rangeScale)
		table.insert(shapes, {
			index = index,
			shape = Hitboxes.place(hitbox, body.x, body.y, body.facing, margin),
		})
	end
	return shapes
end

-- Cette méthode permet de trouver les cibles que touche le coup en cours à ce tick : pour chaque cible, la première
-- zone active (ordre de priorité) qui recouvre sa boîte et dont le groupe ne l'a pas encore touchée (un coup ne
-- touche qu'une fois chaque cible par groupe). Derrière un bouclier, celles qui touchent sa bulle passent d'abord : bloqué
-- (Shield.judge). Rien pour un coup qui ne frappe pas (roulade, saisie, projection, objet lancé).
function Fighter.detectHits(state: State, character: Character, targets: { Target }): { Strike }
	local strikes = {}
	local move = Fighter.currentMove(state, character)
	if not move or not Moves.strikes(move) then
		return strikes
	end
	local shapes = Fighter.activeShapes(state, character)
	if #shapes == 0 then
		return strikes
	end
	for _, target in targets do
		local struck = state.struck[target.id]
		local fresh, indexes = {}, {}
		for _, entry in shapes do
			if not (struck and struck[Moves.groupOf(move.hitboxes[entry.index])]) then
				table.insert(fresh, entry.shape)
				table.insert(indexes, entry.index)
			end
		end
		local rects = Hitboxes.hurtRects(target.x, target.y, target.hurtbox)
		local outcome, rank = Shield.judge(fresh, rects, target.bubble)
		if outcome and rank then
			local hitbox = move.hitboxes[indexes[rank]]
			local hit = Moves.hitOf(move, hitbox)
			table.insert(strikes, {
				id = target.id,
				hitbox = indexes[rank],
				hit = if state.riposte
					then Counter.riposteHit(hit, state.riposte)
					else Moves.chargedHit(hit, state.charge),
				group = Moves.groupOf(hitbox),
				blocked = outcome == Shield.Outcomes.Blocked,
			})
		end
	end
	return strikes
end

-- Cette méthode permet de trouver la cible qu'attrape la saisie en cours à ce tick : parmi celles que recouvre une
-- zone active (portée en vigueur, `tuning`) et qui peuvent être saisies, la plus proche. Retourne son identifiant
-- et l'index de la zone, ou nil.
function Fighter.detectGrab(
	state: State,
	character: Character,
	targets: { Target },
	tuning: Types.Tuning?
): (any, number?)
	if state.moveId ~= Slots.Grab or state.holding ~= nil then
		return nil, nil
	end
	local shapes = Fighter.activeShapes(state, character, nil, tuning)
	local best, bestIndex, bestDistance = nil, nil, math.huge
	for _, target in targets do
		if target.grabbable ~= false then
			local rect = Hitboxes.hurtRect(target.x, target.y, target.hurtbox)
			for _, entry in shapes do
				local distance = math.abs(target.x - state.body.x)
				if Hitboxes.overlaps(entry.shape, rect) and distance < bestDistance then
					best, bestIndex, bestDistance = target.id, entry.index, distance
					break
				end
			end
		end
	end
	return best, bestIndex
end

-- Cette méthode permet de retenir qu'une cible a été touchée par le coup en cours (par le groupe de zones `group`, 1
-- par défaut) et de figer l'attaquant le temps de l'arrêt sur image ; retourne un nouvel état.
function Fighter.registerHit(state: State, id: any, hitlag: number, group: number?): State
	local s = table.clone(state)
	s.struck = table.clone(state.struck)
	local groups = table.clone(s.struck[id] or {})
	groups[group or 1] = true
	s.struck[id] = groups
	s.hitlag = math.max(s.hitlag, hitlag)
	return s
end

-- Cette méthode permet de raccourcir l'arrêt sur image d'un attaquant lorsque le serveur dit que son coup fige moins longtemps
-- que prévu : il lui en reste au plus `remaining` ticks. Sans effet s'il vient lui-même d'être touché.
function Fighter.shortenHitlag(state: State, remaining: number): State
	if state.pending or state.hitlag <= remaining then
		return state
	end
	local s = table.clone(state)
	s.hitlag = math.max(remaining, 0)
	return s
end

-- Cette méthode permet de figer un combattant le temps d'un arrêt sur image lorsqu'il porte le petit coup
-- du maintien, qui n'a pas de zone ; retourne un nouvel état.
function Fighter.freeze(state: State, hitlag: number): State
	local s = table.clone(state)
	s.hitlag = math.max(s.hitlag, hitlag)
	return s
end

-- Cette méthode permet de faire reculer un combattant lorsque le serveur juge son attaque annulée (issue #97) : pause, puis
-- glisse. Sans recul demandé, pause seule et le coup continue sans toucher `opponent`. Sans effet s'il est éjecté ou pris, sauf pour
-- reprendre le coup reçu de cette attaque (`undo`, issue #135) tant qu'il en est figé, ou parti depuis CLASH.undoFlightTicks au plus :
-- il revient alors où il a été touché.
function Fighter.applyRebound(state: State, character: Character, opponent: any, rebound: Types.Rebound): State
	local from = state.struckFrom
	local flown = if state.pending
		then 0
		elseif from and state.hitstun > 0 then from.hitstun - state.hitstun
		else math.huge
	if rebound.undo and flown <= CombatConfig.CLASH.undoFlightTicks then
		state = table.clone(state)
		if not state.pending and from then
			state.body = from.body
		end
		state.pending = nil
		state.hitstun = 0
		state.hitlag = 0
		state.downKind = nil
		-- Une attaque qui en croise une autre ne retourne personne, un coup reçu si
		state.body = Movement.face(state.body, rebound.undo)
	end
	local busy = state.pending ~= nil or state.hitstun > 0 or state.shieldStun > 0 or state.shieldBreak > 0
	if busy or state.held or state.holding ~= nil or state.ledgePlatform ~= nil then
		return state
	elseif rebound.ticks <= 0 and rebound.slot and rebound.slot ~= state.moveId then
		-- Pause arrivée après la fin du coup annulé : ce qu'il fait maintenant n'y est pour rien
		return state
	end
	local s = table.clone(state)
	if rebound.ticks <= 0 or not s.body.grounded then
		local move = Fighter.currentMove(s, character)
		if rebound.ticks > 0 then
			-- Déjà sorti du bord ici : le serveur, qui le voyait encore au sol, a oublié son coup
			endMove(s)
		elseif move and opponent ~= nil then
			s.struck = Clash.mark(s.struck, move, opponent)
		end
		s.hitlag = math.max(s.hitlag, rebound.hitlag)
		return s
	end
	endMove(s)
	interrupt(s)
	s.landingLag = 0
	s.attackBuffer = 0
	s.attackTap = nil
	s.shieldDrop = 0
	local body = table.clone(s.body)
	body.jumpSquat = 0
	body.jumpBuffer = 0
	s.body = body
	s.hitlag = rebound.hitlag
	s.rebound = rebound.ticks
	s.reboundTotal = rebound.ticks
	s.reboundVx = rebound.vx
	s.name = States.Rebound
	s.ticksInState = 0
	return s
end

-- Cette méthode permet de faire tenir une cible à un combattant lorsque sa saisie l'attrape : la saisie s'arrête,
-- il s'immobilise et attend que le serveur confirme (au plus HOLD_CONFIRM_TICKS ticks). La direction tenue à cet
-- instant ne projettera qu'une fois relâchée ; une attaque pressée avant la prise est oubliée.
function Fighter.beginHold(state: State, id: any): State
	local s = table.clone(state)
	endMove(s)
	s.holding = id
	s.holdTicks = 0
	s.holdLimit = DefenseConfig.HOLD_CONFIRM_TICKS
	s.holdLock = s.direction
	s.pummelTick = 0
	s.attackBuffer = 0
	s.attackTap = nil
	local body = table.clone(s.body)
	body.vx = 0
	body.pushX = 0
	s.body = body
	s.name = States.Hold
	s.ticksInState = 0
	return s
end

-- Cette méthode permet d'appliquer la confirmation d'une saisie lorsque le serveur l'envoie : le teneur garde sa
-- cible au plus `limit` ticks (durée donnée par le serveur), plus la marge de sécurité ; le serveur libère avant.
function Fighter.confirmHold(state: State, limit: number): State
	if state.holding == nil then
		return state
	end
	local s = table.clone(state)
	s.holdLimit = limit + DefenseConfig.HOLD_SAFETY_TICKS
	return s
end

-- Cette méthode permet d'annuler une saisie refusée par le serveur lorsque le teneur tient déjà sa cible : il la
-- lâche et finit la récupération de sa saisie, comme s'il n'avait rien attrapé. Une projection déjà lancée s'arrête aussi.
function Fighter.cancelHold(state: State, character: Character): State
	local grab = character.moves[Slots.Grab]
	local throwing = state.moveId ~= nil and Moves.THROWS[state.moveId] == true
	if (state.holding == nil and not throwing) or not grab then
		return state
	end
	local s = table.clone(state)
	s.holding = nil
	s.holdTicks = 0
	s.pummelTick = 0
	s.moveId = Slots.Grab
	s.moveTick = grab.startup + grab.active
	s.struck = {}
	s.name = States.Grab
	s.ticksInState = 0
	return s
end

-- Cette méthode permet de faire tenir un combattant lorsque le serveur annonce qu'il est saisi : ce qu'il faisait
-- est interrompu (bouclier compris), il est placé en `x`, `y` (devant son teneur), tourné vers lui (`facing`), et
-- compte `limit` ticks avant d'être libéré, moins ce que son matraquage retire.
function Fighter.applyHeld(state: State, x: number, y: number, facing: number, limit: number): State
	local s = table.clone(state)
	endMove(s)
	interrupt(s)
	s.landingLag = 0
	s.attackBuffer = 0
	s.attackTap = nil
	s.hitstun = 0
	s.hitlag = 0
	s.pending = nil
	s.shieldUp = 0
	s.shieldStun = 0
	s.shieldDrop = 0
	s.shieldBreak = 0
	s.held = true
	s.heldTicks = limit
	s.mashCooldown = 0
	local body = Movement.launch(s.body, 0, 0)
	body.x = x
	body.y = y
	body.facing = if facing < 0 then -1 else 1
	s.body = body
	s.name = States.Held
	s.ticksInState = 0
	return s
end

-- Cette méthode permet de finir une prise sans projection lorsque le serveur l'annonce (maintien écoulé, cible
-- libérée par le matraquage, ou l'autre combattant touché par un tiers) : poussé à `vx`, `lag` ticks sans contrôle
-- (0 : il reprend la main aussitôt). Une projection refusée par le serveur est abandonnée.
function Fighter.applyRelease(state: State, vx: number, lag: number): State
	local throwing = state.moveId ~= nil and Moves.THROWS[state.moveId] == true
	if state.holding == nil and not state.held and not throwing then
		return state
	end
	local s = table.clone(state)
	endMove(s)
	release(s, vx, lag)
	s.name = if lag > 0 then States.GrabRelease else s.body.name
	s.ticksInState = 0
	return s
end

-- Cette méthode permet de savoir si un combattant est intangible lorsqu'un coup ou une saisie le vise : accroche au
-- rebord ou façon de le quitter, relevé ou rattrapage, casse du bouclier jusqu'à ce qu'il soit relevé, fenêtre active de sa roulade, début d'une projection, fenêtre intangible de son
-- esquive aérienne, ou riposte
-- jusqu'à la fin de sa fenêtre active (`tuning` : réglages en vigueur).
function Fighter.isIntangible(state: State, character: Character, tuning: Types.Tuning?): boolean
	local stats = (tuning or CombatConfig.TUNING).dodge
	if state.ledgeIntangible > 0 or state.downIntangible > 0 or state.rebirthTick or Downed.isBreak(state.downKind) then
		return true
	elseif state.riposte then
		local riposte = Fighter.currentMove(state, character)
		return riposte ~= nil and state.moveTick <= Counter.riposteIntangible(riposte, 0)
	elseif state.moveId == Slots.DodgeRoll then
		local from, to = Defense.intangibleWindow(character.moves[Slots.DodgeRoll], stats)
		return state.moveTick >= from and state.moveTick <= to
	elseif state.moveId and Moves.THROWS[state.moveId] then
		local window = character.moves[state.moveId].intangible
		return window ~= nil and state.moveTick >= window.from and state.moveTick <= window.to
	elseif state.airDodgeTick > 0 then
		local from, to = Defense.intangibleWindow(nil, stats)
		return state.airDodgeTick >= from and state.airDodgeTick <= to
	end
	return false
end

-- Cette méthode permet de donner la boîte dans laquelle un combattant simulé ici peut être touché lorsqu'on le vise ou qu'on la
-- dessine : celle de sa posture, tournée selon son regard, ou de son corps pendant un coup.
function Fighter.hurtbox(state: State, character: Character): Types.Hurtbox
	local move = Fighter.currentMove(state, character)
	local moment = if move
		then {
			move = move,
			tick = state.moveTick,
			charge = state.charge,
			charging = state.charging,
			riposting = state.riposte ~= nil,
			look = if Hurtbox.hasTurned(move, state.moveTick - state.charge)
				then -state.body.facing
				else state.body.facing,
			flags = { air = not state.body.grounded, prone = state.prone },
		}
		else nil
	local posture = if Fighter.isShielding(state)
		then Hitboxes.Postures.Guarding
		else Downed.posture(state.downKind, state.prone)
	return Hurtbox.of(character, posture, state.body.facing, moment)
end

-- Cette méthode permet de savoir si le petit coup du maintien porte à ce tick lorsque le client suit sa simulation
-- (`previous` : état du tick d'avant) : premier tick de sa fenêtre active, une seule fois même figé.
function Fighter.pummelLands(previous: State, current: State, character: Character): boolean
	local grab = character.moves[Slots.Grab]
	local pummel = grab and grab.pummel
	return pummel ~= nil and current.pummelTick ~= previous.pummelTick and current.pummelTick == pummel.startup + 1
end

-- Cette méthode permet de savoir si un objet part à ce tick lorsque le client suit sa simulation (issue #29) :
-- retourne l'emplacement du coup et la définition de son objet au réglage en vigueur (`tuning`) au tick où il part,
-- une seule fois même figé ; nil sinon.
function Fighter.projectileLaunch(
	previous: State,
	current: State,
	character: Character,
	tuning: Types.Tuning?
): (string?, Types.ProjectileDef?)
	local slot = current.moveId
	local move = if slot then character.moves[slot] else nil
	local def = move and move.projectile
	if not slot or not def or (current.moveTick == previous.moveTick and current.moveSeq == previous.moveSeq) then
		return nil, nil
	elseif current.moveTick - current.charge ~= def.spawnTick then
		return nil, nil
	end
	return slot, Special.projectileDef(slot, def, (tuning or CombatConfig.TUNING).special)
end

-- Cette méthode permet de savoir si un combattant peut lancer un spécial lorsqu'il le demande : non si l'objet « un
-- seul à la fois » de ce coup est encore en jeu (bombe posée), oui sinon.
function Fighter.canSpecial(state: State, character: Character, slot: string): boolean
	local move = character.moves[slot]
	local def = move and move.projectile
	return not (def and def.single and state.objectTicks[slot] ~= nil)
end

-- Cette méthode permet d'oublier un objet « un seul à la fois » lorsqu'il finit avant le bout de sa durée de vie
-- (sorti des limites) : le spécial qui le lance redevient disponible. Retourne un nouvel état.
function Fighter.objectGone(state: State, slot: string): State
	if state.objectTicks[slot] == nil then
		return state
	end
	local s = table.clone(state)
	s.objectTicks = table.clone(state.objectTicks)
	s.objectTicks[slot] = nil
	return s
end

-- Cette méthode permet de savoir si une projection part à ce tick lorsqu'un outil suit la simulation : premier
-- tick de sa fenêtre active, une seule fois même figé.
function Fighter.throwLands(previous: State, current: State, character: Character): boolean
	local slot = current.moveId
	if not slot or not Moves.THROWS[slot] or current.moveTick == previous.moveTick then
		return false
	end
	return current.moveTick == character.moves[slot].startup + 1
end

-- Cette méthode permet de savoir si un combattant pend à un rebord lorsqu'on choisit ses cibles (on ne saisit pas
-- un combattant accroché) ou qu'on annonce ce qu'il fait : accroché, sans façon de le quitter en cours.
function Fighter.isHanging(state: State): boolean
	return state.ledgePlatform ~= nil and state.ledgeAction == nil
end

-- Cette méthode permet de savoir ce qu'un combattant vient de faire au rebord lorsque son client (ou le serveur pour
-- le mannequin) suit sa simulation tick par tick (`previous` : état d'avant) : accroché, façon de le quitter qui
-- commence, ou lâché. Retourne la sorte (LedgeConfig.Kinds), le bloc et le côté du rebord, ou nil. Un coup reçu,
-- décidé par le serveur, ne s'annonce pas.
function Fighter.ledgeEvent(previous: State, current: State): (string?, number?, number?)
	if current.ledgeSeq ~= previous.ledgeSeq and current.ledgePlatform ~= nil then
		return LedgeKinds.Hang, current.ledgePlatform, current.ledgeSide
	elseif current.ledgeAction ~= nil and previous.ledgeAction == nil and current.ledgePlatform ~= nil then
		return current.ledgeAction, current.ledgePlatform, current.ledgeSide
	elseif Fighter.isHanging(previous) and current.ledgePlatform == nil and current.ledgeAction == nil then
		-- Lâché ou fini sans passer par une action : un lâcher (le serveur ignore un rebord qu'il a déjà libéré)
		if current.hitstun == 0 and current.hitlag == 0 then
			return LedgeKinds.Drop, previous.ledgePlatform, previous.ledgeSide
		end
	end
	return nil, nil, nil
end

-- Cette méthode permet de savoir ce qu'un combattant mis à terre vient de faire lorsque son client (ou le serveur pour le
-- mannequin) suit sa simulation tick par tick : la sorte à annoncer (DownConfig.Kinds) et vrai sur le ventre, ou nil. Le coup
-- qui l'a mis à terre, décidé par le serveur, ne s'annonce pas.
function Fighter.downEvent(previous: State, current: State): (string?, boolean)
	if current.downSeq == previous.downSeq then
		return nil, false
	elseif current.moveId == Slots.GetUpAttack then
		return DownKinds.Attack, current.prone
	end
	return current.downKind or DownKinds.Free, current.prone
end

-- Cette méthode permet de donner le rebord auquel pend un combattant (Ledge.key) lorsque l'on bloque ce rebord aux
-- autres (un seul combattant par rebord) ; nil s'il n'y pend pas (une remontée commencée le libère).
function Fighter.heldLedge(state: State): string?
	if not Fighter.isHanging(state) then
		return nil
	end
	return Ledge.key({ platform = state.ledgePlatform, side = state.ledgeSide, x = 0, y = 0 })
end

-- Cette méthode permet de faire lâcher un rebord que le serveur a refusé (un autre combattant le tenait déjà, les
-- deux annonces s'étant croisées) : il tombe de là où il pendait, sans intangibilité, et ne s'y raccroche pas aussitôt.
-- Sans effet s'il ne pend plus à ce rebord (`platform`, `side`), par exemple parce qu'il remonte déjà.
function Fighter.applyLedgeRefused(state: State, platform: unknown, side: unknown): State
	if not Fighter.isHanging(state) or state.ledgePlatform ~= platform or state.ledgeSide ~= side then
		return state
	end
	local s = table.clone(state)
	local body = Movement.launch(s.body, 0, 0)
	s.body = body
	clearLedge(s)
	s.ledgeIntangible = 0
	s.ledgeCooldown = LedgeConfig.REGRAB_TICKS
	s.name = States.Fall
	s.ticksInState = 0
	return s
end

return Fighter
