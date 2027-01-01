-- Règles d'entrée et de sortie de la partie en fonctions pures (issue #161) : au menu, un joueur n'y est pas. Celui qui quitte une partie
-- disputée attend la suivante : revenir ne doit ni rendre de vies, ni sauver d'un KO. Le serveur applique (Server.FighterSpawner).
-- Voir docs/combat.md, « Entrer dans la partie, la quitter ».

-- Où en est un joueur ; `left` : numéro de la partie disputée qu'il a quittée (absent : aucune)
export type Record = { state: string, left: number? }
-- Partie en cours quand on juge : son numéro, si elle est disputée, et les autres joueurs qui y sont
export type Scene = { round: number, contested: boolean, others: number }

local Attendance = {
	States = table.freeze({
		Menu = "Menu",
		-- Il a demandé à jouer, et entrera à la prochaine partie
		Waiting = "Waiting",
		Playing = "Playing",
	}),
}

local States = Attendance.States

-- Cette méthode permet de décrire un joueur lorsqu'il arrive : au menu. `left` : partie qu'il avait quittée en se déconnectant.
function Attendance.new(left: number?): Record
	return { state = States.Menu, left = left }
end

-- Cette méthode permet de savoir si un joueur occupe la partie lorsqu'on compte ceux qui jouent ou vont jouer.
function Attendance.isInside(record: Record?): boolean
	return record ~= nil and record.state ~= States.Menu
end

-- Cette méthode permet de juger un joueur lorsqu'il demande à jouer : tout de suite, ou à la partie suivante s'il a quitté celle-ci et
-- que d'autres la jouent encore. Déjà dedans, rien ne change.
function Attendance.play(record: Record, scene: Scene): Record
	if Attendance.isInside(record) then
		return record
	end
	local waits = record.left == scene.round and scene.others > 0
	return { state = if waits then States.Waiting else States.Playing, left = record.left }
end

-- Cette méthode permet de sortir un joueur de la partie lorsqu'il revient au menu ou se déconnecte : disputée, elle est retenue contre
-- lui.
function Attendance.quit(record: Record, scene: Scene): Record
	local forfeits = record.state == States.Playing and scene.contested
	return { state = States.Menu, left = if forfeits then scene.round else record.left }
end

-- Cette méthode permet de faire entrer ceux qui attendaient lorsqu'une nouvelle partie commence.
function Attendance.restart(record: Record): Record
	return { state = if record.state == States.Waiting then States.Playing else record.state }
end

-- Cette méthode permet de donner sa place (1 à `count`) à un joueur lorsqu'il arrive ou entre dans la partie : la sienne (`own`) si aucun
-- de ceux qui jouent ne l'a, sinon la première libre, d'abord parmi tous les présents. Toutes prises : à tour de rôle, selon `rank`.
function Attendance.seat(
	own: number?,
	playing: { [number]: boolean },
	present: { [number]: boolean },
	count: number,
	rank: number
): number
	if own and not playing[own] then
		return own
	end
	for _, used in { present, playing } do
		for seat = 1, count do
			if not used[seat] and not playing[seat] then
				return seat
			end
		end
	end
	return own or (rank - 1) % count + 1
end

return Attendance
