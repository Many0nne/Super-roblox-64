-- Éjection aux règles de la référence en fonctions pures (issue #112) : force d'un coup, étourdissement, direction, et usure de
-- la poussée. Contrairement à l'éjection en place (Shared.Combat.Knockback), la poussée est une vitesse à part, qui s'ajoute à
-- celle du personnage (Movement.State.pushX, pushY). Valeurs dans Shared.EjectionConfig. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local EjectionConfig = require(ReplicatedStorage.Shared.EjectionConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Ejection = {}

-- Studs/s pour une unité par image
local SPEED = EjectionConfig.STUDS_PER_UNIT * MovementConfig.TICK_RATE

-- Cette méthode permet de savoir si les éjections suivent la référence lorsqu'un coup est résolu.
function Ejection.isReference(tuning: Types.Tuning): boolean
	return tuning.ejection == EjectionConfig.Rules.Reference
end

-- Cette méthode permet de calculer la force d'un coup (unités par image) lorsqu'il touche : `percent` est celui de la cible après
-- le coup. Le poids ne multiplie que la part en pourcentage. Une force fixe ne dépend ni du pourcentage ni des dégâts.
function Ejection.force(hit: Types.Hit, percent: number, weight: number): number
	local push, law = hit.push :: Types.Push, EjectionConfig.FORCE
	local part = if push.fixed
		then 1 + law.fixedDamage * push.fixed * law.cross
		else percent * law.percent + percent * hit.damage * law.cross
	local scaled = part * (CombatConfig.WEIGHT_REFERENCE / weight) * law.scale + law.constant
	return math.min(scaled * push.growth / 100 + push.base, law.max)
end

-- Cette méthode permet de calculer l'étourdissement (ticks) lorsque la force d'un coup est connue.
function Ejection.hitstun(force: number): number
	return math.max(math.floor(force / EjectionConfig.FORCE_PER_STUN_TICK), 1)
end

-- Cette méthode permet de donner l'angle de départ (degrés) lorsqu'un coup de cette force touche : le sien, ou l'automatique, qui
-- dépend de la situation de la cible (`grounded`).
function Ejection.angle(angle: number, force: number, grounded: boolean): number
	local auto = EjectionConfig.AUTO
	if angle ~= EjectionConfig.AUTO_ANGLE then
		return angle
	elseif not grounded then
		return auto.air
	elseif force < auto.threshold then
		return 0
	end
	return math.min((force - auto.threshold) / auto.ramp * auto.high + auto.low, auto.high)
end

-- Cette méthode permet de savoir si une éjection de la référence met à terre lorsqu'elle est appliquée.
function Ejection.knocksDown(impulse: Types.Impulse): boolean
	return impulse.force >= EjectionConfig.KNOCKDOWN_FORCE
end

-- Cette méthode permet de donner la vitesse de départ (studs/s) d'une éjection lorsque l'on sait si la cible est au sol : un coup
-- vers le bas qui la mettrait à terre la renvoie vers le haut. Au sol, trop faible pour la soulever, il la fait glisser : sa
-- vitesse verticale est nulle.
function Ejection.aim(impulse: Types.Impulse, grounded: boolean): (number, number)
	local angle = math.rad(Ejection.angle(impulse.angle, impulse.force, grounded))
	local speed = impulse.force * SPEED
	local vx, vy = impulse.direction * math.cos(angle) * speed, math.sin(angle) * speed
	if not grounded then
		return vx, vy
	elseif not Ejection.knocksDown(impulse) then
		return vx, math.max(vy, 0)
	elseif vy < -math.sin(math.rad(EjectionConfig.REFLECT_BELOW)) * speed then
		vy = -vy * EjectionConfig.REFLECT
	end
	return vx, vy
end

-- Cette méthode permet de calculer l'éjection d'une cible lorsqu'un coup la touche, comme Knockback.launch. La direction donnée
-- vaut pour la cible vue par l'appelant (`grounded`) ; sa simulation la recalcule d'après `impulse`.
function Ejection.launch(
	hit: Types.Hit,
	percent: number,
	weight: number,
	facing: number,
	side: number,
	hitlag: number,
	grounded: boolean
): Types.Launch
	local push = hit.push :: Types.Push
	local force = Ejection.force(hit, percent, weight)
	local impulse = {
		force = force,
		angle = push.angle,
		direction = if hit.away then side elseif push.back then -facing else facing,
	}
	local vx, vy = Ejection.aim(impulse, grounded)
	return { vx = vx, vy = vy, hitstun = Ejection.hitstun(force), hitlag = hitlag, impulse = impulse }
end

-- Cette méthode permet d'user la poussée d'un tick lorsqu'elle déplace un combattant : elle perd toujours autant le long de sa
-- propre direction, jusqu'à zéro. Au sol il n'en reste que la part horizontale, freinée par le sol.
function Ejection.wear(x: number, y: number, grounded: boolean): (number, number)
	if grounded then
		local loss = EjectionConfig.GROUND_WEAR * SPEED
		return if math.abs(x) > loss then x - math.sign(x) * loss else 0, 0
	end
	local loss = EjectionConfig.AIR_WEAR * SPEED
	local speed = math.sqrt(x * x + y * y)
	if speed <= loss then
		return 0, 0
	end
	local kept = 1 - loss / speed
	return x * kept, y * kept
end

-- Cette méthode permet de donner l'accélération (studs/s²) d'un étourdi qui retombe lorsqu'on prévoit son atterrissage : il tombe
-- déjà à sa vitesse maximale, seule la poussée vers le haut qui s'use le fait encore accélérer (angle automatique).
function Ejection.stunnedGravity(): number
	local rise = math.sin(math.rad(EjectionConfig.AUTO.air))
	return EjectionConfig.AIR_WEAR * SPEED * MovementConfig.TICK_RATE * rise
end

-- Cette méthode permet de donner ce qui reste de la poussée lorsqu'un combattant touche le sol : sa part horizontale, plafonnée.
function Ejection.landed(x: number): number
	local most = EjectionConfig.GROUND_MAX * SPEED
	return math.clamp(x, -most, most)
end

-- Cette méthode permet de lire l'éjection de la référence reçue du serveur lorsqu'un message arrive ; nil si elle n'en porte pas,
-- ou pas une valable.
function Ejection.parse(value: unknown): Types.Impulse?
	if type(value) ~= "table" then
		return nil
	end
	local force, angle, direction = (value :: any).force, (value :: any).angle, (value :: any).direction
	if type(force) ~= "number" or type(angle) ~= "number" or type(direction) ~= "number" then
		return nil
	end
	return { force = force, angle = angle, direction = direction }
end

return Ejection
