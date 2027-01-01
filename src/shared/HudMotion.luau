-- Mouvements du HUD de combat, en fonctions pures de l'heure (secondes) : rien ne s'accumule d'une image à l'autre, le chiffre revient
-- toujours exactement à sa place. Réglages : Shared.HudConfig.Motion. Voir docs/interface.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HudConfig = require(ReplicatedStorage.Shared.HudConfig)

local MOTION = HudConfig.Motion

-- Grossissement en cours : début, échelle de départ, sommet, et tremblement (part de la taille des chiffres)
export type Punch = { at: number, from: number, peak: number, shake: number }

local HudMotion = {}

-- Cette méthode permet de passer d'une valeur à une autre lorsqu'un mouvement avance (`alpha` de 0 à 1).
local function mix(from: number, to: number, alpha: number): number
	return from + (to - from) * alpha
end

-- Cette méthode permet de savoir où en est un mouvement commencé à `at` : de 0 à 1.
function HudMotion.progress(at: number, duration: number, now: number): number
	return math.clamp((now - at) / duration, 0, 1)
end

-- Cette méthode permet d'arriver en douceur lorsqu'un mouvement se termine : vite, puis de plus en plus lentement.
function HudMotion.settle(alpha: number): number
	return 1 - (1 - alpha) ^ 3
end

-- Cette méthode permet de donner la couleur (RVB, 0-255) d'un pourcentage lorsqu'il s'affiche : interpolée entre les paliers.
function HudMotion.color(percent: number): { number }
	local steps = HudConfig.PERCENT_COLORS
	for index = 2, #steps do
		local low, high = steps[index - 1], steps[index]
		if percent <= high.percent then
			local alpha = HudMotion.progress(low.percent, high.percent - low.percent, percent)
			return {
				mix(low.color[1], high.color[1], alpha),
				mix(low.color[2], high.color[2], alpha),
				mix(low.color[3], high.color[3], alpha),
			}
		end
	end
	return table.clone(steps[#steps].color)
end

-- Cette méthode permet de donner la force d'un coup (0 à 1) lorsque le chiffre réagit : selon les dégâts reçus d'un coup.
function HudMotion.strength(damage: number): number
	local range = MOTION.HIT_DAMAGE
	return HudMotion.progress(range.min, range.max - range.min, damage)
end

-- Cette méthode permet de donner l'échelle du chiffre lorsqu'une image est rendue ; 1 au repos.
function HudMotion.scale(punch: Punch?, now: number): number
	if not punch then
		return 1
	end
	if now < punch.at + MOTION.HIT_RISE then
		return mix(punch.from, punch.peak, HudMotion.settle(HudMotion.progress(punch.at, MOTION.HIT_RISE, now)))
	end
	return mix(punch.peak, 1, HudMotion.settle(HudMotion.progress(punch.at + MOTION.HIT_RISE, MOTION.HIT_FALL, now)))
end

-- Cette méthode permet de donner l'ampleur du tremblement qui reste lorsqu'une image est rendue : il s'éteint avec le grossissement.
local function shakeLeft(punch: Punch?, now: number): number
	return if punch then punch.shake * (1 - HudMotion.progress(punch.at, MOTION.HIT_RISE + MOTION.HIT_FALL, now)) else 0
end

-- Cette méthode permet de faire réagir le chiffre lorsqu'un coup est reçu. Pris pendant le précédent, il repart de l'échelle du moment sans
-- jamais dépasser le sommet d'un gros coup : des coups rapprochés ne le font pas grossir sans fin.
function HudMotion.hit(punch: Punch?, damage: number, now: number): Punch
	local strength = HudMotion.strength(damage)
	local current = HudMotion.scale(punch, now)
	return {
		at = now,
		from = current,
		peak = math.max(mix(MOTION.HIT_SCALE.min, MOTION.HIT_SCALE.max, strength), current),
		shake = math.max(mix(MOTION.HIT_SHAKE.min, MOTION.HIT_SHAKE.max, strength), shakeLeft(punch, now)),
	}
end

-- Cette méthode permet de savoir si le grossissement est fini lorsqu'on veut cesser de le dessiner.
function HudMotion.rested(punch: Punch?, now: number): boolean
	return not punch or now >= punch.at + MOTION.HIT_RISE + MOTION.HIT_FALL
end

-- Cette méthode permet de décaler le chiffre lorsqu'une image est rendue (part de la taille des chiffres) : tremblement du dernier coup,
-- et celui, continu, d'un combattant en danger.
function HudMotion.offset(punch: Punch?, percent: number, now: number): (number, number)
	local x, y = 0, 0
	local left = shakeLeft(punch, now)
	if punch and left > 0 then
		local phase = (now - punch.at) * MOTION.SHAKE_FREQUENCY * 2 * math.pi
		x, y = left * math.cos(phase), left * math.sin(phase * 0.7)
	end
	if percent > MOTION.DANGER_PERCENT then
		local phase = now / MOTION.DANGER_PERIOD * 2 * math.pi
		x += MOTION.DANGER_SHAKE * math.sin(phase)
		y += MOTION.DANGER_SHAKE * math.sin(2 * phase)
	end
	return x, y
end

-- Cette méthode permet de donner le pourcentage montré lorsqu'il redescend après une vie perdue ou une remise à zéro.
function HudMotion.count(from: number, to: number, at: number, now: number): number
	return mix(from, to, HudMotion.settle(HudMotion.progress(at, MOTION.COUNT_TIME, now)))
end

-- Cette méthode permet de donner la part de blanc de l'emblème lorsqu'une vie vient d'être perdue. `reduced` : un simple fondu.
function HudMotion.flash(at: number, now: number, reduced: boolean): number
	if reduced then
		return 1 - HudMotion.progress(at, MOTION.REDUCED_FADE, now)
	end
	return 1 - HudMotion.progress(at + MOTION.FLASH_HOLD, MOTION.FLASH_FADE, now)
end

-- Cette méthode permet de placer la tête d'une vie perdue lorsqu'elle saute : avance et descente (part de la hauteur du bloc), tour
-- (degrés). Elle monte un peu, puis tombe hors du HUD.
function HudMotion.fallingHead(at: number, now: number): (number, number, number)
	local alpha = HudMotion.progress(at, MOTION.HEAD_TIME, now)
	-- Parabole qui passe par 0 au départ, -HEAD_RISE à son sommet et HEAD_DROP à la fin
	local root = math.sqrt(MOTION.HEAD_RISE)
	local speed = root + math.sqrt(MOTION.HEAD_RISE + MOTION.HEAD_DROP)
	local fall = (speed * alpha - root) ^ 2 - MOTION.HEAD_RISE
	return MOTION.HEAD_DRIFT * alpha, fall, MOTION.HEAD_SPIN * alpha
end

return HudMotion
