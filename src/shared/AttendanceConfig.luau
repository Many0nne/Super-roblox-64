-- Présence d'un joueur dans la partie (issue #161) : réseau, lu par le serveur (Server.FighterSpawner) et par les menus
-- (Client.Menus). Règles : Shared.Attendance. Voir docs/combat.md, « Entrer dans la partie, la quitter ».
local AttendanceConfig = {
	-- RemoteEvent de ReplicatedStorage : le client demande à jouer (Actions.Play, puis une intention) ou à revenir au menu
	REMOTE = "MatchAttendance",
	Actions = table.freeze({ Play = "play", Leave = "leave" }),
	-- Ce que le joueur a choisi au menu : combattre, ou s'entraîner (personne ne perd de vie, tant qu'il est seul)
	Intents = table.freeze({ Combat = "Combat", Training = "Training" }),

	-- Attributs du Player, écrits par le serveur une fois son jeu chargé : où il en est (Shared.Attendance.States), et sa place (1 à 4),
	-- qui donne sa couleur et sa forme
	STATE_ATTRIBUTE = "Attendance",
	SEAT_ATTRIBUTE = "Seat",
}

return AttendanceConfig
