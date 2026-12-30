-- Bouclier en fonctions pures : coup bloqué (usure, poussée, figement, casse), taille de la bulle, et réserve tenue
-- par le serveur à partir des annonces d'un client (Guard), pour refuser un bouclier abusif. La simulation tick par
-- tick du combattant qui tient son bouclier est dans Shared.Combat.Fighter. Voir docs/combat.md, « Bouclier ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Knockback = require(ReplicatedStorage.Shared.Combat.Knockback)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Stats = Types.ShieldStats

-- Réserve d'un combattant vue par le serveur. Heures en ticks (horloge du serveur × TICK_RATE) : `at` dernière mise
-- à jour, `brokenUntil` fin de l'étourdissement d'une casse, `stunnedUntil` fin d'une éjection reçue.
export type Guard = {
	reserve: number,
	up: boolean,
	at: number,
	brokenUntil: number,
	stunnedUntil: number,
}

local Shield = {}

-- Cette méthode permet de calculer ce que fait un coup qui frappe un bouclier lorsque le serveur le résout : la
-- réserve perd les dégâts du coup et ce qu'il a en plus contre un bouclier (multipliés), le défenseur est poussé du côté
-- opposé à l'attaquant (`side` : côté où il se trouve, 1 vers +X) et figé ; si la réserve tombe à zéro, le bouclier casse et le figement devient
-- l'étourdissement de casse. Ni dégâts ni éjection dans tous les cas.
function Shield.block(hit: Types.Hit, reserve: number, side: number, tuning: Types.Tuning): Types.Block
	local stats = tuning.shield
	local after = reserve - (hit.damage + (hit.shieldDamage or 0)) * stats.damageScale
	local hitlag = Knockback.hitlag(hit.damage, tuning)
	if after <= 0 then
		return { vx = 0, stun = stats.breakStun, hitlag = hitlag, shield = 0, broken = true }
	end
	return {
		vx = side * (stats.pushBase + stats.pushPerDamage * hit.damage),
		stun = math.floor(stats.stunBase + stats.stunPerDamage * hit.damage + 0.5),
		hitlag = hitlag,
		shield = after,
		broken = false,
	}
end

-- Cette méthode permet de donner la part de réserve restante (0 à 1) lorsqu'on dessine la bulle.
function Shield.fraction(reserve: number, stats: Stats): number
	return math.clamp(reserve / stats.max, 0, 1)
end

-- Cette méthode permet de donner le rayon de la bulle (studs) lorsqu'on la dessine : il suit la réserve, du rayon
-- minimal (vide) au rayon maximal (pleine). `least` : rayon sous lequel un personnage dépasserait de sa bulle ; elle va alors
-- de là au rayon maximal. L'affichage seul en dépend, pas les règles.
function Shield.radius(reserve: number, stats: Stats, least: number?): number
	local low = math.max(ShieldConfig.BUBBLE_MIN_RADIUS, least or 0)
	return low + math.max(ShieldConfig.BUBBLE_MAX_RADIUS - low, 0) * Shield.fraction(reserve, stats)
end

-- Cette méthode permet de créer la réserve vue par le serveur lorsqu'un combattant entre en jeu : pleine, baissée.
function Shield.newGuard(stats: Stats, now: number): Guard
	return { reserve = stats.max, up = false, at = now, brokenUntil = -math.huge, stunnedUntil = -math.huge }
end

-- Cette méthode permet de faire avancer la réserve vue par le serveur jusqu'à l'heure `now` (ticks) lorsqu'une
-- annonce ou un coup arrive : elle s'use tant que le bouclier est levé et casse à zéro (il retombe et le combattant
-- est étourdi), reste vide pendant l'étourdissement puis repart à la part prévue, et se recharge baissée. Retourne
-- un nouvel état.
function Shield.advance(guard: Guard, now: number, stats: Stats): Guard
	local g = table.clone(guard)
	local reserve = math.min(g.reserve, stats.max)
	local at = g.at
	if now <= at then
		return g
	end
	-- Étourdissement de casse en cours à `at` : la réserve reste vide jusqu'à sa fin
	if at < g.brokenUntil then
		if now < g.brokenUntil then
			g.reserve = 0
			g.at = now
			return g
		end
		at = g.brokenUntil
		reserve = stats.max * stats.breakRefill
	end
	local elapsed = now - at
	if g.up then
		local spent = stats.holdDrain * elapsed
		if spent >= reserve and stats.holdDrain > 0 then
			-- La réserve s'est vidée en chemin : casse à cette heure-là
			local brokeAt = at + reserve / stats.holdDrain
			g.up = false
			g.reserve = 0
			g.at = brokeAt
			g.brokenUntil = brokeAt + stats.breakStun
			return Shield.advance(g, now, stats)
		end
		reserve -= spent
	else
		reserve = math.min(stats.max, reserve + stats.regen * elapsed)
	end
	g.reserve = reserve
	g.at = now
	return g
end

-- Cette méthode permet de lire l'annonce d'un bouclier écrite sur un modèle ("numéro:genre:valeur") lorsqu'un
-- client dessine le bouclier d'un autre combattant ; retourne le genre (levé ou casse), la valeur et le numéro, ou
-- nil si l'attribut est vide ou mal formé.
function Shield.parseAnnouncement(value: unknown): (string?, number?, string?)
	if typeof(value) ~= "string" then
		return nil, nil, nil
	end
	local stamp, kind, number = string.match(value, "^(%d+):(%a+):(%-?[%d%.]+)$")
	local parsed = tonumber(number)
	if not stamp or not parsed then
		return nil, nil, nil
	end
	return kind, parsed, stamp
end

return Shield
