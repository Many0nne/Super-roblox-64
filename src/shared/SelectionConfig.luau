-- Choix du personnage pendant la partie (issue #83) : réseau et délais, lus par le serveur (Server.CharacterService,
-- Server.FighterSpawner) et par les boutons (Client.CharacterPicker). Règles : Shared.CharacterChoice.
local SelectionConfig = {
	-- RemoteEvent de ReplicatedStorage : le client demande un personnage (clé de Shared.Characters) ; demander celui qu'il
	-- joue annule sa demande en attente
	REMOTE = "CharacterChoice",
	-- Attributs du Player, écrits par le serveur : personnage joué, personnage demandé qui attend (absent sinon), et vrai si cette
	-- demande est retenue pour la prochaine apparition (absent si elle s'appliquera dès que possible)
	PLAYED_ATTRIBUTE = "CharacterPlayed",
	REQUESTED_ATTRIBUTE = "CharacterRequested",
	HELD_ATTRIBUTE = "CharacterHeld",

	-- Temps de jeu minimal (secondes) entre une apparition et un changement immédiat : pendant qu'un personnage se charge, on ne
	-- peut pas le toucher. Une demande faite plus tôt attend ce délai, puis elle est jugée
	MIN_TIME_IN_PLAY = 1.5,
	-- Durée (secondes) passée au ras d'un bloc pour compter comme posé : le sommet d'un saut qui frôle une plateforme n'y suffit pas
	GROUND_SETTLE = 0.1,
}

return SelectionConfig
