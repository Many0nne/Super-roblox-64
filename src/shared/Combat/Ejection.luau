-- Éjection en fonctions pures, aux règles de la référence (issue #112) : force d'un coup, étourdissement, direction, et usure de
-- la poussée, une vitesse à part qui s'ajoute à celle du personnage (Movement.State.pushX, pushY). Valeurs dans
-- Shared.EjectionConfig. Voir docs/combat.md, « Dégâts et éjection ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local EjectionConfig = require(ReplicatedStorage.Shared.EjectionConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Ejection = {}

-- Studs/s pour une unité par image
local SPEED = ReferenceScale.speed(1)

-- Cette méthode permet de calculer la force d'un coup (unités par image) lorsqu'il touche : `percent` est celui de la cible après
-- le coup. Le poids ne multiplie que la part en pourcentage. Une force fixe ne dépend ni du pourcentage ni des dégâts.
function Ejection.force(hit: Types.Hit, percent: number, weight: number): number
	local push, law = hit.push, EjectionConfig.FORCE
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

-- Cette méthode permet de savoir si une éjection met à terre lorsqu'elle est appliquée. Le même seuil choisit le geste d'un gros
-- coup.
function Ejection.knocksDown(impulse: Types.Impulse): boolean
	return impulse.force >= EjectionConfig.KNOCKDOWN_FORCE
end

-- Cette méthode permet de savoir si un coup fait rebondir sa cible lorsqu'elle est au sol : il l'y envoie assez fort pour la mettre à
-- terre.
function Ejection.bounces(impulse: Types.Impulse, grounded: boolean): boolean
	local angle = math.rad(Ejection.angle(impulse.angle, impulse.force, grounded))
	return grounded
		and Ejection.knocksDown(impulse)
		and math.sin(angle) < -math.sin(math.rad(EjectionConfig.REFLECT_BELOW))
end

-- Cette méthode permet de donner la vitesse de départ (studs/s) d'une éjection lorsque l'on sait si la cible est au sol : un coup
-- vers le bas y rebondit s'il la met à terre, et la fait glisser sinon.
function Ejection.aim(impulse: Types.Impulse, grounded: boolean): (number, number)
	local angle = math.rad(Ejection.angle(impulse.angle, impulse.force, grounded))
	local speed = impulse.force * SPEED
	local vx, vy = impulse.direction * math.cos(angle) * speed, math.sin(angle) * speed
	if not grounded then
		return vx, vy
	elseif not Ejection.knocksDown(impulse) then
		return vx, math.max(vy, 0)
	elseif Ejection.bounces(impulse, grounded) then
		vy = -vy * EjectionConfig.REFLECT
	end
	return vx, vy
end

-- Cette méthode permet de décrire une éjection lorsqu'un coup touche, ou que le serveur l'annonce au client de la cible. Sa
-- direction vaut pour une cible `grounded` ou non ; Fighter.applyHit la reprend d'après ce qu'il sait.
function Ejection.launch(impulse: Types.Impulse, grounded: boolean, hitlag: number): Types.Launch
	local vx, vy = Ejection.aim(impulse, grounded)
	return { vx = vx, vy = vy, hitstun = Ejection.hitstun(impulse.force), hitlag = hitlag, impulse = impulse }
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

return Ejection
