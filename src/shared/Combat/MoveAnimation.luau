-- Lecture des animations de coups (Types.MoveAnimation) : quelle pose montrer à un tick donné d'un coup, avec quel poids sur
-- l'animation de fond, et comment passer sans saut d'une image à la suivante quand le corps change d'occupation. Fonctions
-- pures : la pose dépend du seul tick du coup, l'arrêt sur image et la charge la figent ou la mènent donc sans rien de
-- plus. Voir docs/combat.md, « Animations des coups ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyPose = require(ReplicatedStorage.Shared.Combat.BodyPose)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local MoveAnimation = {}

-- Entrée et sortie par défaut (ticks) d'une animation de coup, et sortie d'un coup interrompu (atterrissage, coup reçu)
MoveAnimation.ENTER_TICKS = 3
MoveAnimation.LEAVE_TICKS = 6
MoveAnimation.INTERRUPT_TICKS = 5

-- Arrivée sur une pose clé depuis la précédente. `over` la dépasse un peu avant de s'y poser.
local EASES: { [string]: (number) -> number } = {
	linear = function(a)
		return a
	end,
	smooth = function(a)
		return a * a * (3 - 2 * a)
	end,
	out = function(a)
		return 1 - (1 - a) * (1 - a)
	end,
	["in"] = function(a)
		return a * a
	end,
	over = function(a)
		local b = a - 1
		return 1 + 2.7 * b * b * b + 1.7 * b * b
	end,
}
MoveAnimation.EASES = table.freeze(EASES)

-- Circonstances qui choisissent une variante (Types.MoveAnimation.cases) : en l'air ; coup reçu fort, reçu dans le dos, reçu
-- vers le haut ; coup commencé en se retournant ; au sol, sur le ventre, et roulade vers l'arrière
MoveAnimation.FLAGS = table.freeze({
	air = true,
	heavy = true,
	behind = true,
	upward = true,
	turned = true,
	prone = true,
	backward = true,
})

-- Cette méthode permet de lire une suite de poses clés à un tick donné lorsqu'on déroule un geste ; avant la première et
-- après la dernière, la pose tient. `first` : pose d'où part le geste au tick 0 (celle de la charge), s'il y en a une.
local function read(keys: { Types.PoseKey }, tick: number, first: Types.BodyPose?): Types.BodyPose
	local previousAt, previous = 0, first or keys[1].pose
	if not first then
		previousAt = keys[1].at
	end
	for _, key in keys do
		if tick < key.at then
			if key.at <= previousAt then
				return key.pose
			end
			local alpha = math.max((tick - previousAt) / (key.at - previousAt), 0)
			return BodyPose.blend(previous, key.pose, EASES[key.ease or "smooth"](alpha))
		end
		previousAt, previous = key.at, key.pose
	end
	return previous
end

-- Cette méthode permet de donner la pose d'un coup à un tick donné (charge comprise) lorsqu'une image est rendue : pendant
-- la charge, celle de sa durée ; ensuite le geste, qui part de la pose où la charge s'est arrêtée. `charge` : ticks de
-- charge faits. Un tick fractionnaire (combattant distant) tombe entre deux images.
function MoveAnimation.sample(
	animation: Types.MoveAnimation,
	tick: number,
	charge: number?,
	charging: boolean?
): Types.BodyPose
	local held = charge or 0
	local chargeKeys = animation.charge
	if chargeKeys and charging then
		return read(chargeKeys, tick)
	end
	local own = tick - held
	local start = animation.loop
	if start then
		-- Passé sa dernière pose clé, le geste reprend au tick `loop`
		local last = animation.keys[#animation.keys].at
		if own > last then
			own = start + (own - start) % (last - start)
		end
	end
	return read(animation.keys, own, if chargeKeys and held > 0 then read(chargeKeys, held) else nil)
end

-- Cette méthode permet de choisir la variante d'un geste lorsque les circonstances sont connues : la première dont toutes les
-- conditions sont réunies, sinon le geste lui-même.
function MoveAnimation.pick(animation: Types.MoveAnimation, flags: { [string]: boolean }): Types.MoveAnimation
	local cases: { Types.GestureCase } = animation.cases or {}
	for _, case in cases do
		local met = true
		for _, need in case.needs do
			met = met and flags[need] == true
		end
		if met then
			return case.animation
		end
	end
	return animation
end

-- Cette méthode permet de donner le tick à lire dans un geste lorsqu'il s'étire sur la durée réelle de son état.
function MoveAnimation.tickIn(animation: Types.MoveAnimation, tick: number, duration: number?): number
	if animation.stretch and duration and duration > 0 then
		return tick * animation.keys[#animation.keys].at / duration
	end
	return tick
end

-- Cette méthode permet de donner le poids de l'animation d'un coup sur celle de fond à un tick donné (charge comprise) : le
-- coup tient tout le corps, puis le rend à l'animation de fond pendant ses derniers ticks. `duration` : Moves.duration.
function MoveAnimation.weight(animation: Types.MoveAnimation, tick: number, duration: number): number
	local leave = animation.leave or MoveAnimation.LEAVE_TICKS
	return EASES.smooth(math.clamp((duration - tick) / leave, 0, 1))
end

-- Ce qu'un pied peut dépasser sous le sol sans que cela se voie (studs)
local SOLE_MARGIN = 0.05

-- Cette méthode permet de donner la hauteur au-dessus du sol à laquelle une image sera affichée lorsque le combattant tombe :
-- le moteur dessine des articulations calculées avant que la position avance. `height` : hauteur actuelle ; `vy` : vitesse
-- verticale (studs/s) ; `dt` : temps entre deux images dessinées (secondes).
function MoveAnimation.clearanceAhead(height: number, vy: number, dt: number): number
	return math.max(height + math.min(vy, 0) * dt, 0)
end

-- Cette méthode permet de relever le corps lorsqu'un coup aérien descend sous les pieds (talon tendu) près du sol : le pied
-- se pose sur le dessus du bloc au lieu d'y entrer. `clearance` : hauteur du combattant au-dessus du sol. Loin du sol, les
-- transformations sont rendues telles quelles. `whole` : la tête et les mains comptent aussi (corps qui culbute).
function MoveAnimation.aboveGround(
	joints: { [string]: CFrame },
	clearance: number,
	whole: boolean?
): { [string]: CFrame }
	local lowest = if whole then BodyPose.lowest(joints) else BodyPose.lowestFoot(joints)
	local lift = -SOLE_MARGIN - clearance - lowest
	if lift <= 0 then
		return joints
	end
	local raised = table.clone(joints)
	raised.Root = CFrame.new(0, lift, 0) * (joints.Root or CFrame.new())
	return raised
end

-- Façons de toucher le sol de tout le corps (Types.MoveAnimation.contact)
MoveAnimation.Contacts = table.freeze({ Clear = "clear", Laid = "laid" })
-- Hauteur au-dessus du sol en dessous de laquelle un corps couché y est posé
local LAID_HEIGHT = 0.3

-- Cette méthode permet de poser tout un corps sur le sol lorsqu'il s'écrase, est couché ou roule : aucune pièce n'y entre, et
-- couché (`laid`), la plus basse y touche. `clearance` : hauteur du combattant au-dessus du sol ; `rise` : ce dont il en décolle
-- dans ce geste (rebond d'un corps qui s'écrase).
function MoveAnimation.onGround(
	joints: { [string]: CFrame },
	clearance: number,
	contact: string,
	rise: number?
): { [string]: CFrame }
	local lift = (rise or 0) - clearance - BodyPose.lowestBody(joints)
	if lift <= 0 and (contact ~= MoveAnimation.Contacts.Laid or clearance > LAID_HEIGHT) then
		return joints
	end
	local placed = table.clone(joints)
	placed.Root = CFrame.new(0, lift, 0) * (joints.Root or CFrame.new())
	return placed
end

-- Fondu entre deux occupations du corps : les dernières transformations affichées, ce qui les a produites, et le fondu en
-- cours (ce qu'il quitte, temps écoulé et durée en ticks)
export type Fade = {
	source: unknown,
	shown: { [string]: CFrame },
	from: { [string]: CFrame }?,
	elapsed: number,
	length: number,
}

-- Cette méthode permet de créer le fondu d'un combattant lorsqu'on le pose pour la première fois.
function MoveAnimation.newFade(): Fade
	return { source = nil, shown = {}, from = nil, elapsed = 0, length = 1 }
end

-- Cette méthode permet de lisser l'image d'un combattant lorsqu'il change d'occupation : dès que `source` change (nil :
-- aucune animation de coup), le corps part de sa dernière image et rejoint `target` en `length` ticks. `target` : les
-- transformations voulues, toutes articulations comprises ; `ticks` : temps écoulé depuis l'image précédente.
function MoveAnimation.fade(
	fade: Fade,
	source: unknown,
	target: { [string]: CFrame },
	length: number,
	ticks: number
): { [string]: CFrame }
	if source ~= fade.source then
		fade.source = source
		fade.from = if next(fade.shown) ~= nil then fade.shown else nil
		fade.elapsed = 0
		fade.length = math.max(length, 1e-3)
	end
	local from = fade.from
	local result = target
	if from then
		fade.elapsed += ticks
		local alpha = fade.elapsed / fade.length
		if alpha >= 1 then
			fade.from = nil
		else
			result = {}
			for joint, transform in target do
				local start = from[joint]
				result[joint] = if start then start:Lerp(transform, EASES.smooth(alpha)) else transform
			end
		end
	end
	fade.shown = result
	return result
end

return MoveAnimation
