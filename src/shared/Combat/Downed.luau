-- Culbute, chute allongée, relevé et rattrapage en fonctions pures (issue #103) : rotation du corps, façon de tomber, vitesse des
-- roulades, mise à plat du geste avant le sol, et ce que le serveur sait et accepte de chacun. La simulation tick par tick
-- est dans Shared.Combat.Fighter, les valeurs dans Shared.DownConfig. Voir docs/combat.md, « Mis à terre ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyPose = require(ReplicatedStorage.Shared.Combat.BodyPose)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Ejection = require(ReplicatedStorage.Shared.Combat.Ejection)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local StruckLook = require(ReplicatedStorage.Shared.Combat.StruckLook)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Kinds = DownConfig.Kinds

type Action = { ticks: number, intangible: number, distance: number?, from: number?, to: number? }
local ACTIONS: { [string]: Action } = DownConfig.ACTIONS :: any

-- Ce que le serveur retient d'un combattant mis à terre. `kind` : dernière sorte acceptée ; `at` : heure (ticks) où elle commence
-- (à venir pour une sortie arrivée trop tôt : il est encore écrasé d'ici là) ; `freeAt` : culbute, fin de l'étourdissement ;
-- `landAt` : culbute, sol possible au plus tôt ; `till` : relevé ou rattrapage, sa fin ; `attack` : l'attaque de relevé est permise ;
-- `prone` : tombé sur le ventre ; `facing` : regard donné par le coup, qui ne change pas avant qu'il soit relevé
export type Record = {
	kind: string,
	at: number,
	freeAt: number,
	landAt: number,
	till: number,
	attack: boolean,
	prone: boolean,
	facing: number,
}

local Downed = {}

-- État nommé (Fighter.States) de chaque situation : écrasé, allongé, relevé, roulade au sol, rattrapage sur place et en roulant ;
-- culbute une fois l'étourdissement fini
Downed.States = table.freeze({
	TumbleFall = "TumbleFall",
	Crash = "Crash",
	Downed = "Downed",
	GetUp = "GetUp",
	DownRoll = "DownRoll",
	Tech = "Tech",
	TechRoll = "TechRoll",
})
local States = Downed.States
-- État de chaque sorte, sauf l'écrasement (suivi de l'allongé) et l'attaque (un coup du kit)
Downed.STATE_OF = table.freeze({
	[Kinds.Stand] = States.GetUp,
	[Kinds.RollForward] = States.DownRoll,
	[Kinds.RollBack] = States.DownRoll,
	[Kinds.Tech] = States.Tech,
	[Kinds.TechForward] = States.TechRoll,
	[Kinds.TechBack] = States.TechRoll,
	[Kinds.BreakFly] = States.TumbleFall,
	[Kinds.BreakCrash] = States.Crash,
	[Kinds.BreakStand] = States.GetUp,
})
-- Sortes qui vont dos au regard
Downed.BACKWARD = table.freeze({ [Kinds.RollBack] = true, [Kinds.TechBack] = true })

-- Façons de se rattraper, et de quitter le sol une fois allongé
local TECHS = { [Kinds.Tech] = true, [Kinds.TechForward] = true, [Kinds.TechBack] = true }
local EXITS = { [Kinds.Stand] = true, [Kinds.RollForward] = true, [Kinds.RollBack] = true, [Kinds.Attack] = true }

-- Temps d'une casse du bouclier (issue #146), avant qu'il soit sonné
local BREAKS = { [Kinds.BreakFly] = true, [Kinds.BreakCrash] = true, [Kinds.BreakStand] = true }

-- Cette méthode permet de savoir si un combattant est projeté, écrasé ou se relève parce que son bouclier vient de casser : il est
-- intangible, et rien ne l'en sort.
function Downed.isBreak(kind: string?): boolean
	return kind ~= nil and BREAKS[kind] == true
end

-- Cette méthode permet de savoir si une sorte de situation est un corps en l'air qui culbute jusqu'au sol lorsqu'on choisit son geste.
function Downed.isFlying(kind: string?): boolean
	return kind == Kinds.Tumble or kind == Kinds.BreakFly
end

-- Cette méthode permet de donner l'angle dont un corps qui culbute a tourné, `tick` ticks après l'impact.
function Downed.rotation(tick: number): number
	local law = DownConfig.ROTATION
	if tick <= law.at then
		return law.angle * math.max(tick, 0) / law.at
	end
	return law.angle + 360 * (tick - law.at) / law.turn
end

-- Cette méthode permet de savoir si un corps tombe sur le ventre lorsqu'il touche le sol au tick `tick` de sa culbute. Il culbute
-- toujours en arrière : frappé, il s'est tourné vers l'attaquant.
function Downed.isProne(tick: number): boolean
	return Downed.rotation(tick) % 360 >= 180
end

-- Cette méthode permet de donner la durée et l'intangibilité (ticks) d'une façon de quitter le sol ; 0, 0 pour une autre sorte.
function Downed.timing(kind: string?): (number, number)
	local action = if kind then ACTIONS[kind] else nil
	if not action then
		return 0, 0
	end
	return action.ticks, action.intangible
end

-- Cette méthode permet de donner la posture (Hitboxes.Postures) d'un combattant d'après sa situation au sol lorsqu'on cherche sa
-- boîte touchée : couché pendant l'écrasement et l'allongé, debout dès qu'il en sort (l'intangibilité couvre le passage).
function Downed.posture(kind: string?, prone: boolean): string
	if kind ~= Kinds.Crash and kind ~= Kinds.BreakCrash then
		return Hitboxes.Postures.Standing
	end
	return if prone then Hitboxes.Postures.Prone else Hitboxes.Postures.Supine
end

-- Cette méthode permet de donner la vitesse (studs/s, sans signe) d'une roulade à son tick `tick` : vive au départ, nulle à
-- la fin de son trajet, dont la somme vaut sa distance.
function Downed.rollSpeed(kind: string, tick: number): number
	local action = ACTIONS[kind]
	local from, to = action.from, action.to
	if not action.distance or not from or not to or tick < from or tick > to then
		return 0
	end
	local count = to - from + 1
	local share = 2 * (count - (tick - from)) / (count * (count + 1))
	return action.distance * share * MovementConfig.TICK_RATE
end

-- Cette méthode permet de donner l'accélération et la chute maximale d'un corps en culbute lorsqu'on prévoit son atterrissage :
-- étourdi, la poussée qui s'use compte seule ; ensuite, sa gravité.
function Downed.fallOf(stats: CharacterTypes.MovementStats, stunned: boolean): (number, number)
	return if stunned then Ejection.stunnedGravity() else stats.gravity, stats.maxFallSpeed
end

-- Cette méthode permet de donner la hauteur à laquelle poser un corps que le serveur dit au sol lorsqu'un autre client le dessine :
-- le moteur l'interpole, il arrive en retard, puis passe sous le bloc avant d'y revenir. Négative sous le dessus du bloc. `landed` :
-- son geste au sol se joue, il repose sur ses pieds où qu'ils soient ; sinon il finit de tomber, `step` secondes d'avance.
function Downed.shownHeight(
	stage: StageTypes.Stage,
	x: number,
	y: number,
	halfWidth: number,
	vy: number,
	step: number,
	landed: boolean
): number
	local reach = DownConfig.SINK_MAX
	local height = StageGeometry.heightAbove(stage, x, y + reach, halfWidth) - reach
	local ahead = math.max(height + math.min(vy, 0) * step, -reach)
	return if landed then math.min(ahead, 0) else ahead
end

-- Cette méthode permet de prévoir dans combien de ticks un corps touchera le sol lorsqu'il tombe : `height` au-dessus du bloc,
-- `vy` (studs/s), gravité (studs/s²) et chute maximale (studs/s). Infini au-dessus du vide ou en montée.
function Downed.ticksToGround(height: number, vy: number, gravity: number, maxFall: number): number
	if height == math.huge or vy > 0 then
		return math.huge
	elseif height <= 0 then
		return 0
	end
	local speed, cap = -vy, math.max(maxFall, -vy)
	local fall = (cap * cap - speed * speed) / (2 * gravity)
	local seconds = if fall >= height
		then (math.sqrt(speed * speed + 2 * gravity * height) - speed) / gravity
		else (cap - speed) / gravity + (height - fall) / cap
	return seconds * MovementConfig.TICK_RATE
end

-- Cette méthode permet de ramener un angle au plus près d'un autre, à des tours entiers près, lorsqu'un corps qui a tourné
-- plusieurs fois rejoint une pose.
local function nearest(angle: number, reference: number): number
	return angle + 360 * math.round((reference - angle) / 360)
end

-- Cette méthode permet de faire basculer un corps qui vrille debout dans la culbute commune lorsque son étourdissement finit.
-- `upright` : sa pose à ce moment-là ; `tumbling` : celle de la culbute au tick `tick` ; `since` : ticks passés depuis.
-- La vrille ralentit, le corps roule jusqu'à l'angle de la culbute, sans jamais s'arrêter.
function Downed.topple(upright: Types.BodyPose, tumbling: Types.BodyPose, tick: number, since: number): Types.BodyPose
	local length = DownConfig.TOPPLE_TICKS
	local progress = math.clamp(since / length, 0, 1)
	-- Angle de la culbute à la fin de la bascule, ramené à moins d'un tour devant lui : il part surtout dans son sens
	local final = Downed.rotation(tick + math.max(length - since, 0))
	local turns = 360 * math.floor((final + 60) / 360)
	local target = table.clone(tumbling)
	target.roll = turns - Downed.rotation(tick)
	-- La vrille finit sur un tour entier, le plus souvent un peu plus loin
	local whole = upright.spin or 0
	target.spin = 360 * math.ceil((whole - 45) / 360)
	local pose = BodyPose.blend(upright, target, progress * progress * (3 - 2 * progress))
	local slowing = 1 - (1 - progress) * (1 - progress)
	pose.spin = whole + (target.spin - whole) * slowing
	return pose
end

-- Cette méthode permet de mettre un corps qui culbute à plat dans ses derniers ticks de chute (`left` : ticks avant le sol) :
-- il rejoint `flat`, la première pose de son écrasement. `turn` : ce qu'il tournera encore d'ici là (degrés) ; un corps qui
-- vrille debout n'a pas de `roll`, il bascule seulement.
function Downed.settle(pose: Types.BodyPose, flat: Types.BodyPose, turn: number, left: number): Types.BodyPose
	local progress = 1 - left / DownConfig.SETTLE_TICKS
	if progress <= 0 then
		return pose
	end
	local alpha = math.min(progress, 1)
	local target = table.clone(flat)
	target.roll = nearest(flat.roll or 0, if pose.roll then pose.roll + turn else 0)
	target.spin = nearest(flat.spin or 0, pose.spin or 0)
	return BodyPose.blend(pose, target, alpha * alpha * (3 - 2 * alpha))
end

-- Cette méthode permet de donner ce que montre un combattant mis à terre à son tick `tick` (1 : le premier) d'une sorte annoncée :
-- état, tick dans cet état et sa durée (nil : sans fin connue). Nil quand elle est finie, ou que ce n'est pas un état au sol.
function Downed.shown(kind: string, tick: number): (string?, number, number?)
	if kind == Kinds.Crash then
		local crash = DownConfig.CRASH_TICKS
		if tick < crash + 1 then
			return States.Crash, tick, crash
		end
		-- Allongé jusqu'à l'annonce suivante : vu en retard, il ne se redresse pas de lui-même
		return States.Downed, tick - crash, nil
	end
	local state = Downed.STATE_OF[kind]
	local ticks = Downed.timing(kind)
	if BREAKS[kind] then
		-- Bouclier cassé : le serveur annonce chaque temps, le geste attend le suivant
		return state, math.min(tick, ticks), ticks
	end
	if not state or tick >= ticks + 1 then
		return nil, 0, nil
	end
	return state, tick, ticks
end

-- Cette méthode permet de lire l'annonce du serveur sur un modèle lorsqu'un client l'affiche : sorte, et vrai sur le ventre.
function Downed.parse(value: unknown): (string?, boolean)
	if type(value) ~= "string" then
		return nil, false
	end
	local kind, prone = string.match(value, "^%d+:(%a+):(%d)$")
	return kind, prone == "1"
end

-- Cette méthode permet de retenir qu'un coup vient d'envoyer un combattant en l'air lorsque le serveur l'applique.
function Downed.newRecord(now: number, launch: Types.Launch): Record
	return {
		kind = Kinds.Tumble,
		at = now,
		freeAt = now + launch.hitlag + launch.hitstun,
		landAt = now + launch.hitlag,
		till = math.huge,
		attack = false,
		prone = false,
		facing = StruckLook.facing(launch.impulse.direction),
	}
end

-- Cette méthode permet de savoir si un corps vu par le serveur a pu glisser d'un bord : pas de sol sous lui d'un côté, à
-- EDGE_TOLERANCE studs près.
local function nearEdge(stage: StageTypes.Stage, x: number, y: number): boolean
	local reach = DownConfig.EDGE_TOLERANCE
	return StageGeometry.heightAbove(stage, x - reach, y + 0.5, 0) > 1
		or StageGeometry.heightAbove(stage, x + reach, y + 0.5, 0) > 1
end

-- Réponses du serveur à une annonce : acceptée ; pas encore vraie pour lui, à rejuger plus tard ; impossible
Downed.Verdicts = table.freeze({ Accepted = "accepted", Waiting = "waiting", Refused = "refused" })
local Verdicts = Downed.Verdicts

-- Cette méthode permet de juger ce qu'un client annonce au sol lorsque le serveur le reçoit, puis à chaque image tant qu'elle
-- attend (`now` ticks ; pieds `x`, `y` vus par le serveur). Le réseau seul ne fait rien perdre : ce qui n'est que vu en retard
-- attend, une sortie trop tôt compte depuis le premier tick permis. Retourne la réponse, ce qu'il faut retenir (nil : plus
-- rien) et le motif. `prone` : sur le ventre, lu en touchant le sol seulement ; ensuite, il ne se retourne pas.
function Downed.judge(
	record: Record?,
	kind: unknown,
	now: number,
	stage: StageTypes.Stage,
	x: number,
	y: number,
	prone: boolean?
): (string, Record?, string?)
	local tolerance = CombatConfig.START_TOLERANCE_TICKS
	if type(kind) ~= "string" or (Kinds :: any)[kind] == nil or kind == Kinds.Tumble or BREAKS[kind] then
		return Verdicts.Refused, nil, "annonce inconnue"
	elseif not record then
		return Verdicts.Refused, nil, "pas mis à terre"
	end
	local at = now
	if kind == Kinds.Crash or TECHS[kind] then
		if record.kind ~= Kinds.Tumble then
			return Verdicts.Refused, nil, "ne culbute pas"
		elseif now < record.landAt - tolerance then
			return Verdicts.Waiting, nil, "encore figé"
		elseif StageGeometry.heightAbove(stage, x, y, DownConfig.SIDE_TOLERANCE) > DownConfig.GROUND_TOLERANCE then
			return Verdicts.Waiting, nil, "loin du sol"
		end
	elseif EXITS[kind] then
		if record.kind ~= Kinds.Crash then
			return Verdicts.Refused, nil, "pas écrasé"
		end
		at = math.max(now, record.at + DownConfig.CRASH_TICKS)
	else
		local free
		if record.kind == Kinds.Tumble then
			free = now >= record.freeAt - tolerance
		elseif record.kind == Kinds.Stand then
			free = now >= record.at + DownConfig.STAND_CANCEL_TICK - tolerance
		else
			free = nearEdge(stage, x, y)
		end
		if not free then
			return Verdicts.Waiting, nil, "pas libre"
		end
		return Verdicts.Accepted, nil, nil
	end
	local ticks = Downed.timing(kind)
	return Verdicts.Accepted,
		{
			kind = kind,
			at = at,
			freeAt = at,
			landAt = at,
			till = if kind == Kinds.Crash
				then at + DownConfig.CRASH_TICKS + DownConfig.LIE_MAX_TICKS + DownConfig.LIE_MARGIN_TICKS
				else at + ticks,
			attack = kind == Kinds.Attack,
			prone = if record.kind == Kinds.Tumble then prone == true else record.prone,
			facing = record.facing,
		},
		nil
end

-- Cette méthode permet de savoir si un combattant mis à terre ne peut encore rien faire d'autre (coup, bouclier, esquive) lorsque
-- le serveur en reçoit l'annonce. Une culbute se quitte d'abord par une annonce.
function Downed.isBusy(record: Record?, now: number): boolean
	return record ~= nil and now < record.till - CombatConfig.START_TOLERANCE_TICKS
end

-- Cette méthode permet de savoir si un combattant est écrasé ou allongé lorsqu'un coup ou une saisie le vise : aussi en attendant
-- le premier tick permis d'une sortie arrivée trop tôt.
local function isDown(record: Record, now: number): boolean
	return if record.kind == Kinds.Crash then now < record.till else EXITS[record.kind] == true and now < record.at
end

-- Cette méthode permet de donner ce qui multiplie les dégâts reçus lorsque le serveur applique un coup : moitié moins pendant
-- l'écrasement et allongé.
function Downed.damageScale(record: Record?, now: number): number
	return if record and isDown(record, now) then DownConfig.DAMAGE_SCALE else 1
end

-- Cette méthode permet de donner la posture que le serveur a lui-même acceptée lorsqu'il juge ce qui touche un combattant : ce
-- qu'un client annonce sans que ce soit accepté n'y change rien.
function Downed.postureOf(record: Record?, now: number): string
	if record and isDown(record, now) then
		return Downed.posture(Kinds.Crash, record.prone)
	end
	return Hitboxes.Postures.Standing
end

-- Cette méthode permet de donner le regard d'un combattant lorsque le serveur juge ce qui le touche : couché, celui que lui a donné le
-- coup, pas celui du corps que son client oriente (`shown`), qui déplacerait sa boîte.
function Downed.facingOf(record: Record?, now: number, shown: number): number
	return if record and isDown(record, now) then record.facing else shown
end

-- Cette méthode permet de savoir si un combattant est allongé, donc insaisissable, lorsqu'une saisie le vise.
function Downed.isLying(record: Record?, now: number): boolean
	return record ~= nil
		and record.kind == Kinds.Crash
		and now >= record.at + DownConfig.CRASH_TICKS
		and now < record.till
end

-- Cette méthode permet de savoir si l'annonce d'un combattant relevé doit s'effacer de son modèle : celui qui arriverait ensuite
-- la rejouerait.
function Downed.isOver(record: Record, now: number): boolean
	return now >= record.till + DownConfig.CLEAR_TICKS
end

return Downed
