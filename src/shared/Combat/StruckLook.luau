-- Regard d'un combattant frappé, en fonctions pures (issue #130) : il se tourne vers ce qui le frappe, donc dos à son éjection, en un
-- tick. Règle partagée par la simulation, le serveur et les autres clients ; pour ces derniers, suivi d'un corps répliqué qui se
-- tourne en retard. Voir docs/combat.md, « Regard d'un combattant frappé ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)

local StruckLook = {}

-- Ce qu'un client retient du regard d'un autre combattant frappé : annonce lue, regard annoncé (nil : rien à montrer), heure (ticks) et
-- durée de l'étourdissement, ce qui était annoncé d'autre à ce moment-là ; `arrived` : le réseau a livré ce regard sur un corps déjà poussé, donc d'après le coup
export type Follow = {
	stamp: unknown,
	facing: number?,
	at: number,
	ticks: number,
	others: { [string]: unknown },
	arrived: boolean,
}

-- Cette méthode permet de donner le regard d'un combattant lorsqu'un coup l'éjecte vers `direction` (1 : +X) : à l'opposé.
function StruckLook.facing(direction: number): number
	return if direction < 0 then 1 else -1
end

-- Cette méthode permet d'écrire l'étourdissement d'un combattant lorsque le serveur l'annonce : sa durée (ticks) et son regard,
-- ensemble pour qu'un client ne voie jamais l'un sans l'autre.
function StruckLook.announcement(ticks: number, facing: number): string
	return string.format("%d:%d", ticks, facing)
end

-- Cette méthode permet de lire cette annonce (« numéro:ticks:regard ») lorsqu'un client la reçoit : ticks (0 : aucun), regard.
function StruckLook.parse(value: unknown): (number, number?)
	if type(value) ~= "string" then
		return 0, nil
	end
	local ticks, facing = string.match(value, "^%d+:(%d+):?(-?%d*)$")
	return tonumber(ticks) or 0, tonumber(facing)
end

-- Cette méthode permet de commencer à suivre un combattant lorsqu'un client le voit : ce qui était déjà annoncé ne se rejoue pas.
function StruckLook.newFollow(stamp: unknown): Follow
	return { stamp = stamp, facing = nil, at = 0, ticks = 0, others = {}, arrived = false }
end

-- Cette méthode permet de donner le regard à montrer d'un combattant répliqué lorsqu'une image est rendue ; nil : celui que livre le
-- réseau. Annoncé, il se montre aussitôt, et tient jusqu'à la fin de l'étourdissement ou une autre annonce (`others`), puis jusqu'à ce
-- que le réseau l'ait livré. `now` en ticks ; `look` : regard livré (-1 à 1) ; `delivered` : il vient bien du réseau ;
-- `vx` : vitesse de côté livrée avec lui (studs/s).
function StruckLook.follow(
	follow: Follow,
	stamp: unknown,
	others: { [string]: unknown },
	now: number,
	look: number,
	delivered: boolean,
	vx: number
): number?
	if stamp ~= follow.stamp then
		follow.stamp = stamp
		follow.ticks, follow.facing = StruckLook.parse(stamp)
		follow.at, follow.others, follow.arrived = now, others, false
	end
	local facing = follow.facing
	if not facing then
		return nil
	end
	if delivered then
		-- Un regard d'avant le coup peut déjà être le bon, puis changer : seul compte celui d'un corps qui part dos à son regard
		local pushed = vx * facing < -CombatConfig.PUSHED_SPEED
		follow.arrived = look * facing > CombatConfig.TURNED_LOOK and (pushed or follow.arrived)
	end
	local elapsed = now - follow.at
	local free = elapsed >= follow.ticks
	for name, value in others do
		-- La fin d'un coup interrompu par celui-ci s'annonce après lui : une annonce vide ne le libère pas
		free = free or (value ~= nil and value ~= "" and value ~= follow.others[name])
	end
	if (free and follow.arrived) or elapsed >= follow.ticks + CombatConfig.TURN_LATE_TICKS then
		follow.facing = nil
	end
	return follow.facing
end

return StruckLook
