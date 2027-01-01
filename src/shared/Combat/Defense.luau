-- Prises et esquives en fonctions pures (issue #30) : zone de saisie à la portée en vigueur, durée maximale du
-- maintien, position de la cible tenue, projection, fenêtres intangibles de la roulade et de l'esquive aérienne,
-- et maintien tenu par le serveur (Hold : début, matraquage compté, fin). La simulation tick par tick des deux
-- combattants est dans Shared.Combat.Fighter : chacun avance seul, le teneur dans l'état « tient », la cible dans
-- l'état « tenu », figée là où le serveur l'a placée. Voir docs/combat.md, « Prises » et « Esquives ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DefenseConfig = require(ReplicatedStorage.Shared.DefenseConfig)
local Staleness = require(ReplicatedStorage.Shared.Combat.Staleness)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Maintien vu par le serveur. Heures en ticks (horloge du serveur × TICK_RATE) : `startedAt` début, `limit` durée
-- maximale (ticks), `mashes` appuis de matraquage comptés, `mashed` ticks qu'ils ont retirés, `lastPummel`
-- heure du dernier petit coup, `throwSlot` et `throwAt` projection annoncée et heure où elle part, `throwUse`
-- son exécution (usure), `throwWindow` l'intangibilité qu'elle donne au teneur (heures). `facing` :
-- regard du teneur ; la cible est devant lui.
export type Hold = {
	holderId: string,
	targetId: string,
	facing: number,
	startedAt: number,
	limit: number,
	mashes: number,
	mashed: number,
	lastPummel: number,
	throwSlot: string?,
	throwAt: number?,
	throwUse: Staleness.Use?,
	throwWindow: { from: number, to: number }?,
}

local Defense = {}

-- Cette méthode permet de donner la zone de saisie d'un personnage à la portée en vigueur lorsqu'on cherche une
-- cible ou que le serveur valide une saisie : avancée et élargie de `rangeScale`, hauteur inchangée.
function Defense.grabHitbox(hitbox: Types.Hitbox, rangeScale: number): Types.Hitbox
	if rangeScale == 1 then
		return hitbox
	end
	local scaled = table.clone(hitbox)
	scaled.x = hitbox.x * rangeScale
	if hitbox.path then
		-- Portée par le bras, elle va plus loin devant lui, à la même hauteur
		local path = {}
		for index, point in hitbox.path do
			path[index] = { point[1] * rangeScale, point[2] }
		end
		scaled.path = path
	end
	if hitbox.radius then
		scaled.radius = hitbox.radius * rangeScale
	end
	if hitbox.halfWidth then
		scaled.halfWidth = hitbox.halfWidth * rangeScale
	end
	return scaled
end

-- Cette méthode permet de calculer la durée maximale d'un maintien (ticks) lorsqu'une saisie réussit : une base,
-- plus une part par point de pourcentage de la cible, jusqu'au plafond.
function Defense.holdLimit(percent: number, stats: Types.GrabStats): number
	local ticks = stats.holdBase + stats.holdPerPercent * math.max(percent, 0)
	return math.floor(math.min(ticks, stats.holdMax) + 0.5)
end

-- Cette méthode permet de placer la cible tenue lorsqu'une saisie réussit : ses pieds devant ceux du teneur, à la
-- distance de maintien de son personnage, à la même hauteur.
function Defense.anchor(holderX: number, holderY: number, facing: number, distance: number): (number, number)
	return holderX + facing * distance, holderY
end

-- Cette méthode permet de donner ce qu'inflige une projection lorsqu'elle part : le coup du kit, éjection (base
-- et croissance) multipliée par le réglage en vigueur, dégâts inchangés.
function Defense.throwHit(hit: Types.Hit, stats: Types.GrabStats): Types.Hit
	if stats.throwScale == 1 then
		return hit
	end
	local scaled = table.clone(hit)
	scaled.push = table.clone(hit.push)
	scaled.push.base = hit.push.base * stats.throwScale
	scaled.push.growth = hit.push.growth * stats.throwScale
	return scaled
end

-- Cette méthode permet de donner les phases d'une roulade au réglage en vigueur lorsqu'on la déroule : préparation,
-- ticks intangibles (ceux du kit multipliés, au moins 1), récupération qui compense pour garder la durée totale.
function Defense.rollPhases(move: Types.Move, stats: Types.DodgeStats): (number, number, number)
	local intangible = math.max(math.floor(move.active * stats.rollIntangibleScale + 0.5), 1)
	local recovery = math.max(move.recovery + move.active - intangible, 0)
	return move.startup, intangible, recovery
end

-- Cette méthode permet de donner la fenêtre intangible (premier et dernier tick, 1 = premier tick de l'esquive)
-- d'une roulade (`move` : la roulade du kit), d'une projection qui en a une, ou d'une esquive aérienne (`move` nil) lorsqu'on la
-- simule ou que le serveur juge un coup reçu.
function Defense.intangibleWindow(move: Types.Move?, stats: Types.DodgeStats): (number, number)
	if move and move.intangible then
		return move.intangible.from, move.intangible.to
	elseif move then
		local startup, intangible = Defense.rollPhases(move, stats)
		return startup + 1, startup + intangible
	end
	return stats.airStartup + 1, stats.airStartup + stats.airIntangible
end

-- Cette méthode permet de donner la durée totale (ticks) d'une esquive aérienne lorsqu'on la déroule : plus longue
-- dirigée (direction `x`, `y` non nulle) que sur place, comme dans les épisodes modernes du genre.
function Defense.airDodgeDuration(x: number, y: number, stats: Types.DodgeStats): number
	return if x ~= 0 or y ~= 0 then stats.airDirectedDuration else stats.airDuration
end

-- Cette méthode permet de donner la direction d'une esquive aérienne lorsqu'elle part : celle tenue (stick ou
-- touches, huit directions), d'une longueur 1 ; 0, 0 sans direction (esquive sur place).
function Defense.airDodgeDirection(moveX: number, up: boolean, down: boolean): (number, number)
	local deadzone = DefenseConfig.AIR_DODGE_DEADZONE
	local x = if moveX >= deadzone then 1 elseif moveX <= -deadzone then -1 else 0
	local y = if up and not down then 1 elseif down and not up then -1 else 0
	if x ~= 0 and y ~= 0 then
		local length = math.sqrt(2)
		return x / length, y / length
	end
	return x, y
end

-- Cette méthode permet de créer le maintien vu par le serveur lorsqu'il accepte une saisie : `now` heure (ticks),
-- `limit` durée maximale calculée avec le pourcentage de la cible.
function Defense.newHold(holderId: string, targetId: string, facing: number, now: number, limit: number): Hold
	return {
		holderId = holderId,
		targetId = targetId,
		facing = facing,
		startedAt = now,
		limit = limit,
		mashes = 0,
		mashed = 0,
		lastPummel = -math.huge,
		throwSlot = nil,
		throwAt = nil,
	}
end

-- Cette méthode permet de compter un appui de matraquage de la cible lorsque le serveur le reçoit : il écourte le
-- maintien de `mashTicks`, tant que les appuis comptés ne dépassent pas la cadence permise depuis le début du
-- maintien (un tous les `mashInterval` ticks, plus MASH_BURST d'avance). Juger la cadence moyenne plutôt que
-- l'écart entre deux appuis absorbe l'irrégularité du réseau ; un client qui matraque plus vite ne gagne rien de
-- plus. Retourne vrai si l'appui est compté.
function Defense.mash(hold: Hold, now: number, stats: Types.GrabStats): boolean
	local allowed = math.floor((now - hold.startedAt) / stats.mashInterval) + DefenseConfig.MASH_BURST
	if hold.mashes >= allowed then
		return false
	end
	hold.mashes += 1
	hold.mashed += stats.mashTicks
	return true
end

-- Cette méthode permet de donner l'heure (ticks) où le maintien prend fin de lui-même lorsque le serveur le
-- surveille : début, plus la durée maximale, moins ce que le matraquage a retiré.
function Defense.releaseAt(hold: Hold): number
	return hold.startedAt + hold.limit - hold.mashed
end

-- Cette méthode permet de savoir si un maintien est fini lorsque le serveur le surveille : son heure de fin est
-- passée et aucune projection n'est en route (une projection annoncée à temps part quand même).
function Defense.isOver(hold: Hold, now: number): boolean
	return hold.throwAt == nil and now >= Defense.releaseAt(hold)
end

return Defense
