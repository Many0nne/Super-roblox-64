-- Noms partagés par les outils de debug (actifs dans Studio seulement) du serveur et du client.
local DebugConfig = {
	-- Mannequin de test : modèle de Workspace cadré par la caméra comme un combattant
	DUMMY_NAME = "TestDummy",
	-- Attribut Vector2 du mannequin : position du centre de son corps dans le plan de combat
	DUMMY_POSITION_ATTRIBUTE = "PlanePosition",
	-- Attribut booléen du mannequin : présent (cadré, visible) ou retiré du jeu
	DUMMY_ENABLED_ATTRIBUTE = "Enabled",
	-- RemoteEvent de ReplicatedStorage : le client demande "move" (x, y), "toggle", "percent" (pourcentage suivant),
	-- "shield" (bouclier tenu ou relâché), "behavior" (comportement suivant), "recovery" (façon de quitter le sol suivante) ou
	-- "nudge" (décalage suivant)
	DUMMY_REMOTE = "DebugDummy",
	-- Attribut nombre du mannequin : l'écrire fixe son pourcentage de dégâts (il reprend la valeur à chaque écriture)
	DUMMY_PERCENT_ATTRIBUTE = "DebugPercent",
	-- Pourcentages que la touche de debug fait défiler sur le mannequin
	DUMMY_PERCENT_STEPS = { 0, 50, 100, 150 },
	-- Attribut booléen du mannequin : vrai, il tient son bouclier (levé dès qu'il le peut)
	DUMMY_SHIELD_ATTRIBUTE = "DebugShield",
	-- Attribut chaîne du mannequin (issue #29) : ce qu'il fait de lui-même, que la touche de debug fait défiler.
	-- Vide : rien. À intervalle régulier, vers le joueur le plus proche : "attack", un Coup d'élan ; "projectile", son
	-- spécial neutre (fusée). "counter" : il joue le personnage DUMMY_COUNTER_CHARACTER et contre sans arrêt. Pour croiser
	-- les attaques (issue #97), il répond à chaque coup au sol du joueur, au moment qu'il faut : "mirror", par le même coup ;
	-- "jab", par un Direct
	DUMMY_BEHAVIOR_ATTRIBUTE = "DebugBehavior",
	DUMMY_BEHAVIORS = { "", "attack", "projectile", "counter", "mirror", "jab" },
	DUMMY_COUNTER_CHARACTER = "Chud",
	-- Attribut chaîne du mannequin (issue #103) : comment il quitte le sol une fois mis à terre. Vide : il se relève seul au bout du
	-- temps prévu. "tech", "techforward", "techback" : il se rattrape, sur place ou en roulant (devant ou derrière lui) ; "stand",
	-- "forward", "back", "attack" : après un court moment allongé, il se relève, roule ou attaque
	DUMMY_RECOVERY_ATTRIBUTE = "DebugRecovery",
	DUMMY_RECOVERIES = { "", "stand", "forward", "back", "attack", "tech", "techforward", "techback" },
	-- Attribut chaîne du mannequin (issue #105) : où il se décale pendant la pause d'un coup reçu.
	-- Vide : nulle part ; vers le haut, vers le bas, vers celui qui le frappe, ou à l'opposé. Il donne un coup sec au tick FIRST
	-- de la pause, puis un tous les PERIOD ticks, comme un joueur qui tapote
	DUMMY_NUDGE_ATTRIBUTE = "DebugNudge",
	DUMMY_NUDGES = { "", "up", "down", "toward", "away" },
	DUMMY_NUDGE_FIRST_TICK = 3,
	DUMMY_NUDGE_PERIOD_TICKS = 8,
	-- Intervalle (ticks) entre deux actions du mannequin
	DUMMY_ACTION_PERIOD_TICKS = 90,
	-- Attribut booléen du mannequin : vrai, il compte dans la partie (3 vies, peut gagner ou être éliminé) ; faux,
	-- il réapparaît sans fin et la partie se joue sans lui (mesures)
	DUMMY_PARTICIPANT_ATTRIBUTE = "Participant",

	-- Attribut booléen de Workspace : vrai, le serveur écrit dans la console chaque coup validé ou refusé et
	-- l'éjection du mannequin, et le client l'éjection du joueur local (distance, durée)
	COMBAT_PROBE_ATTRIBUTE = "CombatProbe",
	-- Attribut booléen de Workspace, côté client : vrai, le client écrit dans la console, à chaque tick où un coup du
	-- joueur local a une zone active, sa position et chaque combattant gardé ou écarté comme cible, avec la raison
	-- (issue #45)
	TARGET_PROBE_ATTRIBUTE = "TargetProbe",
	-- Attribut booléen de Workspace, côté client : vrai, les boîtes des combattants et les zones des coups sont
	-- dessinées (Client.Debug.HitboxDisplay)
	HITBOX_DISPLAY_ATTRIBUTE = "HitboxDisplay",
	-- Attribut booléen de Workspace : vrai, le serveur écrit dans la console le temps que lui prennent les bots d'entraînement, toutes
	-- les 600 images (Server.Bots.BotService)
	BOT_PROBE_ATTRIBUTE = "BotProbe",
	-- RemoteEvent de ReplicatedStorage : le client demande le préréglage suivant d'un groupe de Shared.CombatPresets
	PRESET_REMOTE = "DebugPreset",
	-- RemoteEvent de ReplicatedStorage : le client demande à jouer tout de suite un personnage (clé de Shared.Characters), sans
	-- les règles des boutons (Server.CharacterService)
	CHARACTER_REMOTE = "DebugCharacter",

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
