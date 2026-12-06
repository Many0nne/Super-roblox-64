-- Noms partagés par les outils de debug (actifs dans Studio seulement) du serveur et du client.
local DebugConfig = {
	-- Mannequin de test : modèle de Workspace cadré par la caméra comme un combattant
	DUMMY_NAME = "TestDummy",
	-- Attribut Vector2 du mannequin : position du centre de son corps dans le plan de combat
	DUMMY_POSITION_ATTRIBUTE = "PlanePosition",
	-- Attribut booléen du mannequin : présent (cadré, visible) ou retiré du jeu
	DUMMY_ENABLED_ATTRIBUTE = "Enabled",
	-- RemoteEvent de ReplicatedStorage : le client demande "move" (x, y) ou "toggle"
	DUMMY_REMOTE = "DebugDummy",

	-- Attribut booléen de Workspace : vrai, le client écrit dans la console les mesures du mouvement affiché
	-- (Client.Debug.MovementProbe)
	MOVEMENT_PROBE_ATTRIBUTE = "MovementProbe",
	-- Attribut booléen de Workspace : vrai, le client écrit dans la console le glissement des pieds en marche et en
	-- course (Client.Debug.AnimationProbe)
	ANIMATION_PROBE_ATTRIBUTE = "AnimationProbe",
	-- Ticks à vitesse constante au bout desquels la sonde de mouvement tient un changement de vitesse pour terminé
	INERTIA_QUIET_TICKS = 12,

	-- Attribut chaîne de Workspace : lettre du préréglage de mouvement appliqué au personnage local
	-- (Client.Debug.PresetSwitcher, valeurs dans Shared.MovementPresets). L'écrire côté client change de préréglage ;
	-- le serveur ne le connaît pas (la touche l'écrit chez le client, rien ne remonte).
	MOVEMENT_PRESET_ATTRIBUTE = "MovementPreset",
}

return DebugConfig
