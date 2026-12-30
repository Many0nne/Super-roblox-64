-- Dégâts et éjection en fonctions pures : pourcentage après un coup, vitesse et direction de l'éjection selon le
-- pourcentage et le poids de la cible, étourdissement, arrêt sur image, et stats du vol d'éjection. Formule conçue
-- pour ce jeu (personnage de 5,2 studs, course à 24 studs/s, limites du stage de test). Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Hit = Types.Hit
type Tuning = Types.Tuning
type Stats = CharacterTypes.MovementStats

local Knockback = {}

-- Stats du vol d'éjection et de la reprise de contrôle déjà calculées, par table de stats de personnage
local tumbleCache: { [Stats]: Stats } = setmetatable({}, { __mode = "k" }) :: any
local recoveryCache: { [Stats]: Stats } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de calculer le pourcentage d'une cible lorsqu'elle reçoit un coup : les dégâts s'ajoutent,
-- jusqu'au plafond.
function Knockback.percentAfter(percent: number, hit: Hit): number
	return math.min(percent + hit.damage, CombatConfig.MAX_PERCENT)
end

-- Cette méthode permet de calculer ce que le poids change à l'éjection lorsqu'une cible est touchée : 1 au poids
-- de référence, moins pour un personnage lourd, plus pour un léger.
function Knockback.weightFactor(weight: number): number
	return (CombatConfig.WEIGHT_REFERENCE / weight) ^ CombatConfig.WEIGHT_EXPONENT
end

-- Cette méthode permet de calculer la vitesse d'éjection (studs/s) lorsqu'un coup touche : elle croît avec le
-- pourcentage de la cible après le coup et avec les dégâts du coup (seuls et croisés avec ce pourcentage), et
-- décroît avec le poids de la cible. Un coup à éjection fixe (`setKnockback`, coups multiples) donne toujours la même.
function Knockback.speed(hit: Hit, percent: number, weight: number, tuning: Tuning): number
	if hit.setKnockback then
		return hit.setKnockback
	end
	local damage = hit.damage
	local growth = hit.knockbackGrowth * (1 + CombatConfig.KNOCKBACK_DAMAGE_GROWTH * damage)
	local raw = hit.baseKnockback + CombatConfig.KNOCKBACK_DAMAGE_SPEED * damage + growth * percent / 100
	return raw * Knockback.weightFactor(weight) * tuning.knockbackScale
end

-- Cette méthode permet de calculer la durée de l'étourdissement (ticks) lorsqu'une éjection est connue : une base,
-- une part proportionnelle à la vitesse, et le supplément propre au coup.
function Knockback.hitstun(hit: Hit, speed: number): number
	local ticks = CombatConfig.HITSTUN_BASE_TICKS + speed * CombatConfig.HITSTUN_TICKS_PER_SPEED + (hit.stun or 0)
	return math.floor(ticks + 0.5)
end

-- Cette méthode permet de calculer l'arrêt sur image (ticks) d'un coup lorsqu'il touche, pour l'attaquant comme
-- pour la cible : celui du coup, ou selon ses dégâts si les réglages en vigueur le demandent (issue #105).
function Knockback.hitlag(hit: { damage: number, hitlag: number }, tuning: Tuning): number
	local rule = CombatConfig.PAUSE
	local ticks = if tuning.hitlagByDamage
		then math.floor(rule.base + rule.perDamage * hit.damage + 1e-6)
		else hit.hitlag
	return math.floor(ticks * tuning.hitlagScale + 0.5)
end

-- Cette méthode permet de calculer l'arrêt sur image (ticks) d'une projection lorsqu'elle part : aucun quand il suit les dégâts,
-- la référence n'en donne pas.
function Knockback.throwHitlag(hit: Hit, tuning: Tuning): number
	return if tuning.hitlagByDamage then 0 else Knockback.hitlag(hit, tuning)
end

-- Cette méthode permet de calculer l'éjection d'une cible lorsqu'un coup la touche. `percent` : pourcentage de la
-- cible après le coup ; `facing` : regard de l'attaquant ; `side` : côté où se trouve la cible (1 vers +X, -1 vers
-- -X), utilisé par les coups qui éjectent à l'opposé de l'attaquant.
function Knockback.launch(
	hit: Hit,
	percent: number,
	weight: number,
	facing: number,
	side: number,
	tuning: Tuning
): Types.Launch
	local speed = Knockback.speed(hit, percent, weight, tuning)
	local angle = math.rad(hit.angle)
	local direction = if hit.away then side else facing
	return {
		vx = direction * math.cos(angle) * speed,
		vy = math.sin(angle) * speed,
		hitstun = Knockback.hitstun(hit, speed),
		hitlag = Knockback.hitlag(hit, tuning),
	}
end

-- Cette méthode permet de donner les stats de mouvement d'un combattant éjecté lorsque son vol est simulé : la
-- simulation du déplacement est rejouée avec une gravité allégée, un frottement horizontal propre à l'éjection et
-- une influence légère de la direction tenue. Les collisions avec le stage restent celles du déplacement.
function Knockback.tumbleStats(stats: Stats): Stats
	local cached = tumbleCache[stats]
	if cached then
		return cached
	end
	local tumble = table.clone(stats)
	tumble.gravity = stats.gravity * CombatConfig.TUMBLE_GRAVITY_SCALE
	tumble.maxFallSpeed = math.max(stats.maxFallSpeed, CombatConfig.TUMBLE_MAX_FALL_SPEED)
	-- Sans direction, ou direction tenue dans le sens de l'élan : le frottement seul. Direction tenue contre
	-- l'élan : frottement plus influence. À l'arrêt, la direction donne au plus la vitesse de dérive.
	tumble.airMaxSpeed = CombatConfig.TUMBLE_DRIFT_SPEED
	tumble.airDeceleration = CombatConfig.TUMBLE_DRAG
	tumble.airAcceleration = CombatConfig.TUMBLE_DRAG + CombatConfig.TUMBLE_CONTROL
	tumbleCache[stats] = tumble
	return tumble
end

-- Cette méthode permet de donner les stats de mouvement d'un combattant qui a repris le contrôle mais vole encore
-- sur l'élan d'une éjection (plus vite que sa vitesse en l'air) : cet élan continue de se perdre au rythme de
-- l'éjection, et tenir la direction opposée le freine franchement. Le reste du déplacement est inchangé.
function Knockback.recoveryStats(stats: Stats): Stats
	local cached = recoveryCache[stats]
	if cached then
		return cached
	end
	local recovery = table.clone(stats)
	recovery.airDeceleration = CombatConfig.TUMBLE_DRAG
	recovery.airAcceleration = stats.airAcceleration + CombatConfig.TUMBLE_DRAG
	recoveryCache[stats] = recovery
	return recovery
end

-- Cette méthode permet de donner les stats d'un combattant qui a repris le contrôle mais tombe encore à `fallSpeed`
-- (studs/s), plus vite que sa chute maximale, sur l'élan d'une éjection : pour ce tick, la chute est plafonnée à
-- cette vitesse moins FALL_EXCESS_DECAY × durée d'un tick, si bien que l'excès se perd en douceur.
function Knockback.excessFallStats(stats: Stats, fallSpeed: number): Stats
	local cap = math.max(stats.maxFallSpeed, fallSpeed - CombatConfig.FALL_EXCESS_DECAY * MovementConfig.TICK_DURATION)
	if cap <= stats.maxFallSpeed then
		return stats
	end
	local excess = table.clone(stats)
	excess.maxFallSpeed = cap
	-- La chute rapide ne ralentit pas un combattant qui tombe déjà plus vite qu'elle
	excess.fastFallSpeed = math.max(stats.fastFallSpeed, cap)
	return excess
end

return Knockback
