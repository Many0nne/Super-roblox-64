-- Règles de la partie en fonctions pures : vies de chaque combattant, élimination, fin de partie et vainqueur.
-- Chaque fonction retourne une nouvelle partie sans modifier celle qu'elle reçoit. Voir docs/combat.md.

-- Partie en cours. `lives` : vies restantes par combattant (identifiant libre) ; `order` : ordre d'arrivée.
export type Match = {
	startingLives: number,
	lives: { [string]: number },
	order: { string },
}

-- Issue d'une partie terminée : identifiant du vainqueur, ou nil si personne ne reste en jeu.
export type Outcome = {
	winner: string?,
}

local Match = {}

-- Cette méthode permet de copier une partie lorsqu'une règle va la modifier : l'originale reste intacte.
local function copy(match: Match): Match
	return {
		startingLives = match.startingLives,
		lives = table.clone(match.lives),
		order = table.clone(match.order),
	}
end

-- Cette méthode permet de créer une partie vide lorsque le serveur démarre ; `startingLives` : vies de chacun.
function Match.new(startingLives: number): Match
	return { startingLives = startingLives, lives = {}, order = {} }
end

-- Cette méthode permet de faire entrer un combattant dans la partie lorsqu'il rejoint le jeu : il reçoit toutes
-- ses vies, même en cours de partie. Déjà présent, rien ne change.
function Match.join(match: Match, id: string): Match
	if match.lives[id] ~= nil then
		return match
	end
	local updated = copy(match)
	updated.lives[id] = match.startingLives
	table.insert(updated.order, id)
	return updated
end

-- Cette méthode permet de retirer un combattant de la partie lorsqu'il quitte le jeu.
function Match.leave(match: Match, id: string): Match
	if match.lives[id] == nil then
		return match
	end
	local updated = copy(match)
	updated.lives[id] = nil
	table.remove(updated.order, table.find(updated.order, id) :: number)
	return updated
end

-- Cette méthode permet de retirer une vie à un combattant lorsqu'il sort des limites ; à zéro il est éliminé.
-- Sans effet sur un combattant inconnu ou déjà éliminé.
function Match.loseLife(match: Match, id: string): Match
	local lives = match.lives[id]
	if lives == nil or lives <= 0 then
		return match
	end
	local updated = copy(match)
	updated.lives[id] = lives - 1
	return updated
end

-- Cette méthode permet de connaître les vies restantes d'un combattant ; 0 s'il est éliminé ou inconnu.
function Match.livesOf(match: Match, id: string): number
	return match.lives[id] or 0
end

-- Cette méthode permet de savoir si un combattant est encore en jeu (au moins une vie) lorsqu'on décide de le
-- faire réapparaître ou d'accepter un coup.
function Match.isAlive(match: Match, id: string): boolean
	return Match.livesOf(match, id) > 0
end

-- Cette méthode permet de savoir si la partie est finie, et qui la gagne : à plusieurs, dès qu'il reste au plus un
-- combattant en jeu (le dernier gagne) ; seul, quand il n'a plus de vie (pas de vainqueur). Retourne nil tant que
-- la partie continue.
function Match.outcome(match: Match): Outcome?
	local alive = {}
	for _, id in match.order do
		if Match.isAlive(match, id) then
			table.insert(alive, id)
		end
	end
	local total = #match.order
	if total == 0 then
		return nil
	elseif total == 1 then
		return if #alive == 0 then { winner = nil } else nil
	elseif #alive <= 1 then
		return { winner = alive[1] }
	end
	return nil
end

-- Cette méthode permet de désigner celui qui gagne par abandon lorsque quelqu'un vient de quitter une partie disputée : le seul qui reste,
-- s'il a encore une vie. Nil si la partie continue à plusieurs.
function Match.forfeited(match: Match): Outcome?
	local last = match.order[1]
	return if #match.order == 1 and Match.isAlive(match, last) then { winner = last } else nil
end

-- Cette méthode permet de relancer une partie lorsque la précédente est finie : tous les combattants présents
-- retrouvent toutes leurs vies.
function Match.restart(match: Match): Match
	local updated = copy(match)
	for _, id in updated.order do
		updated.lives[id] = match.startingLives
	end
	return updated
end

return Match
