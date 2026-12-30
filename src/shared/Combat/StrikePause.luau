-- Pause d'un attaquant corrigée par le serveur (issue #105), en fonctions pures. Le client se fige sans attendre, d'après un coup
-- frais ; le serveur seul connaît l'usure et la moitié encaissée à terre, et répond pour chaque coup dont la pause est plus courte.
-- La pause dure jusqu'à la fin du plus long de ses coups. Voir docs/combat.md, « Pause à l'impact ».
local StrikePause = {}

-- Coup porté pendant la pause en cours : cible, groupe de zones, tick où il a touché, durée de son arrêt sur image
type Entry = { id: any, group: number, at: number, hitlag: number }
export type Pause = { Entry }

-- Cette méthode permet de retenir un coup lorsqu'il vient de toucher. `running` faux : aucune pause en cours, les coups d'avant
-- sont oubliés.
function StrikePause.add(pause: Pause, running: boolean, id: any, group: number, at: number, hitlag: number)
	if not running then
		table.clear(pause)
	end
	table.insert(pause, { id = id, group = group, at = at, hitlag = hitlag })
end

-- Cette méthode permet d'appliquer la durée donnée par le serveur à un coup de la pause en cours : retourne les ticks qui restent
-- au tick `now`, ou nil si ce coup n'en fait pas (ou plus) partie.
function StrikePause.grant(pause: Pause, id: unknown, group: unknown, hitlag: number, now: number): number?
	local found, till = false, 0
	for _, entry in pause do
		if entry.id == id and entry.group == group then
			entry.hitlag = hitlag
			found = true
		end
		till = math.max(till, entry.at + entry.hitlag)
	end
	return if found then math.max(till - now, 0) else nil
end

return StrikePause
