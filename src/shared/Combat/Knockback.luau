-- Ce qu'inflige un coup, en fonctions pures : pourcentage de la cible, arrêt sur image, et éjection calculée d'après les données
-- du coup. Les règles de l'éjection sont dans Shared.Combat.Ejection. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Ejection = require(ReplicatedStorage.Shared.Combat.Ejection)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Hit = Types.Hit
type Tuning = Types.Tuning

local Knockback = {}

-- Cette méthode permet de calculer le pourcentage d'une cible lorsqu'elle reçoit un coup : les dégâts s'ajoutent,
-- jusqu'au plafond.
function Knockback.percentAfter(percent: number, hit: Hit): number
	return math.min(percent + hit.damage, CombatConfig.MAX_PERCENT)
end

-- Cette méthode permet de calculer l'arrêt sur image (ticks) d'un coup lorsqu'il touche, pour l'attaquant comme
-- pour la cible, d'après les dégâts `damage` vraiment infligés (issue #105).
function Knockback.hitlag(damage: number, tuning: Tuning): number
	local rule = CombatConfig.PAUSE
	local ticks = math.floor(rule.base + rule.perDamage * damage + 1e-6)
	return math.floor(ticks * tuning.hitlagScale + 0.5)
end

-- Cette méthode permet de calculer l'éjection d'une cible lorsqu'un coup la touche. `percent` : pourcentage de la
-- cible après le coup ; `side` : côté des pieds de la cible par rapport à ceux de l'attaquant (1 vers +X, -1 vers -X), où elle part
-- quels que soient le regard de l'attaquant et l'endroit touché (règle de la référence) ; `facing` : regard du lanceur, pour une
-- projection arrière ; `grounded` : la cible est vue au sol (en l'air par défaut).
function Knockback.launch(
	hit: Hit,
	percent: number,
	weight: number,
	facing: number,
	side: number,
	tuning: Tuning,
	grounded: boolean?
): Types.Launch
	local push = hit.push
	local impulse = {
		force = Ejection.force(hit, percent, weight),
		angle = push.angle,
		direction = if push.back then -facing else side,
	}
	return Ejection.launch(impulse, grounded == true, Knockback.hitlag(hit.damage, tuning))
end

return Knockback
