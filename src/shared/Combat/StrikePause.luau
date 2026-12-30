-- Pause d'un attaquant corrigée par le serveur (issue #105), en fonctions pures. Le client se fige sans attendre, d'après un coup
-- frais ; le serveur seul connaît les dégâts infligés (usure, charge retenue, moitié à terre) et répond à chaque coup par la vraie
-- durée. La pause dure jusqu'à la fin de la plus longue de ses causes. Voir docs/combat.md, « Pause à l'impact ».
local StrikePause = {}

-- Cause de la pause en cours : numéro du coup porté (nil : autre chose, comme un croisement), tick où elle a commencé, durée
type Entry = { number: number?, at: number, hitlag: number }
export type Pause = { Entry }

-- Cette méthode permet de donner le tick où finit la pause d'après ses causes connues.
local function endOf(pause: Pause): number
	local till = -math.huge
	for _, entry in pause do
		till = math.max(till, entry.at + entry.hitlag)
	end
	return till
end

-- Cette méthode permet de retenir une cause de pause au tick `at` : le coup `number`, ou un croisement (nil). `running` : ticks
-- d'arrêt sur image déjà en cours ; à 0 les causes d'avant sont oubliées, sinon ce qu'elles n'expliquent pas est retenu aussi.
function StrikePause.add(pause: Pause, running: number, number: number?, at: number, hitlag: number)
	if running <= 0 then
		table.clear(pause)
	elseif at + running > endOf(pause) then
		table.insert(pause, { number = nil, at = at, hitlag = running })
	end
	table.insert(pause, { number = number, at = at, hitlag = hitlag })
end

-- Cette méthode permet d'appliquer la durée donnée par le serveur au coup `number` : retourne les ticks de pause qui restent au
-- tick `now`, ou nil si ce coup ne fait pas (ou plus) partie de la pause en cours.
function StrikePause.grant(pause: Pause, number: number, hitlag: number, now: number): number?
	for _, entry in pause do
		if entry.number == number then
			entry.hitlag = hitlag
			return math.max(endOf(pause) - now, 0)
		end
	end
	return nil
end

return StrikePause
