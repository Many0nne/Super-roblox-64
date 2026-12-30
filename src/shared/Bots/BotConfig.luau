-- Bots d'entraînement (issue #145) : réseau, limites, réglages proposés à l'écran et niveaux du bot qui se bat. Lu par le serveur
-- (Server.Bots.BotService), l'interface (Client.BotPanel) et la décision des bots (Shared.Bots). Durées en ticks de simulation
-- (1/60 s), distances en studs. Voir docs/bots.md.
local BotConfig = {
	-- Bots au plus : avec le joueur, un combattant par point d'apparition du stage
	MAX_BOTS = 3,

	-- RemoteEvent de ReplicatedStorage : le client demande une action (Actions) et sa valeur
	REMOTE = "TrainingBotRequest",
	Actions = table.freeze({
		-- Ajouter un bot (valeur : personnage), en retirer un (valeur : son identifiant), les retirer tous
		Add = "add",
		Remove = "remove",
		Clear = "clear",
		-- Changer ce que font tous les bots (Behaviors), le niveau de ceux qui se battent (Levels), leur pourcentage (PERCENTS)
		Behavior = "behavior",
		Level = "level",
		Percent = "percent",
		-- Remettre tous les pourcentages à zéro, celui du joueur compris
		Reset = "reset",
	}),
	-- Demandes acceptées d'affilée, puis par seconde : au-delà, elles sont ignorées
	REQUEST_BURST = 12,
	REQUESTS_PER_SECOND = 6,

	-- Dossier de ReplicatedStorage tenu par le serveur : réglages en cours en attributs, une entrée par bot (son identifiant)
	FOLDER = "TrainingBots",
	COUNT_ATTRIBUTE = "Count",
	BEHAVIOR_ATTRIBUTE = "Behavior",
	LEVEL_ATTRIBUTE = "Level",
	PERCENT_ATTRIBUTE = "Percent",
	-- Vrai tant que le joueur est seul sur le serveur : sinon, ni bouton ni bot
	AVAILABLE_ATTRIBUTE = "Available",
	-- Compte les retraits dus à l'arrivée d'un autre joueur : chaque changement montre le message
	EVICTED_ATTRIBUTE = "Evicted",
	-- Attributs d'une entrée : personnage, couleur
	CHARACTER_ATTRIBUTE = "Character",
	COLOR_ATTRIBUTE = "Color",

	-- Identifiant de combattant d'un bot : ce préfixe suivi de son point d'apparition ; rang au HUD, après les joueurs
	ID_PREFIX = "Bot",
	HUD_ORDER = 500,

	-- Ce que font les bots, d'après le mode entraînement de la référence, dans l'ordre du menu ; « se bat » lance une vraie partie
	Behaviors = table.freeze({
		Idle = "Idle",
		Walk = "Walk",
		Jump = "Jump",
		Attack = "Attack",
		Shield = "Shield",
		Fight = "Fight",
	}),
	BEHAVIOR_ORDER = table.freeze({ "Idle", "Walk", "Jump", "Attack", "Shield", "Fight" }),
	DEFAULT_BEHAVIOR = "Idle",
	-- Pourcentages proposés
	PERCENTS = table.freeze({ 0, 50, 100, 150 }),

	Levels = table.freeze({ Easy = "Easy", Medium = "Medium", Hard = "Hard" }),
	LEVEL_ORDER = table.freeze({ "Easy", "Medium", "Hard" }),
	DEFAULT_LEVEL = "Medium",

	-- Textes de l'écran
	LABELS = table.freeze({
		Idle = "Immobile",
		Walk = "Marche",
		Jump = "Saute",
		Attack = "Attaque",
		Shield = "Se protège",
		Fight = "Se bat",
		Easy = "Facile",
		Medium = "Moyen",
		Hard = "Difficile",
	}),

	-- Comportements d'entraînement : intervalle entre deux sauts et entre deux attaques ; inclinaison de la marche ; distance du
	-- joueur sous laquelle « se protège » lève le bouclier, et réserve sous laquelle il le baisse puis au-dessus de laquelle il le
	-- relève (il ne se casse pas tout seul)
	JUMP_PERIOD = 75,
	ATTACK_PERIOD = 75,
	WALK_TILT = 0.6,
	GUARD_DISTANCE = 10,
	GUARD_LOW = 12,
	GUARD_HIGH = 30,

	-- Niveaux de « se bat ». `reaction` : retard avec lequel il voit les autres ; `pause` : attente entre deux attaques (au moins, au
	-- plus) ; `aim` : erreur sur la place de sa cible (studs) ; `guard` : part des attaques vues qu'il bloque ; `comeback` : part des
	-- sorties du stage où il revient sans se tromper ; `tech` : part des chutes où il se rattrape ; `down` : attente avant de se
	-- relever ou de quitter le rebord ; `wander` : part de ses choix où il hésite au lieu d'avancer ; `eager` : chance de saisir une
	-- occasion de frapper, à chaque tick
	LEVELS = table.freeze({
		Easy = {
			reaction = 28,
			pause = { 45, 90 },
			aim = 2.5,
			guard = 0.1,
			comeback = 0.55,
			tech = 0,
			down = 50,
			wander = 0.45,
			eager = 0.12,
		},
		Medium = {
			reaction = 18,
			pause = { 16, 42 },
			aim = 1.2,
			guard = 0.4,
			comeback = 0.85,
			tech = 0.3,
			down = 22,
			wander = 0.22,
			eager = 0.25,
		},
		Hard = {
			reaction = 12,
			pause = { 2, 14 },
			aim = 0.3,
			guard = 0.75,
			comeback = 1,
			tech = 0.75,
			down = 6,
			wander = 0.08,
			eager = 0.5,
		},
	}),
}

return BotConfig
