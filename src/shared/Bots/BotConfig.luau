-- Bots d'entraînement (issue #145) : réseau, limites, réglages proposés à l'écran et niveaux du bot qui se bat. Lu par le serveur
-- (Server.Bots.BotService), l'interface (Client.BotPanel) et la décision des bots (Shared.Bots). Durées en ticks de simulation
-- (1/60 s), distances en studs. Voir docs/bots.md.
local BotConfig = {
	-- Bots au plus : avec le joueur, un combattant par point d'apparition du stage
	MAX_BOTS = 3,

	-- RemoteEvent de ReplicatedStorage : le client demande une action (Actions) et sa valeur
	REMOTE = "TrainingBotRequest",
	Actions = table.freeze({
		-- Ajouter un bot (valeur : personnage ; détail : sa place, sinon la première libre), en changer un (valeur : personnage ; détail : son identifiant), en retirer un (valeur : son
		-- identifiant), les retirer tous
		Add = "add",
		Character = "character",
		Remove = "remove",
		Clear = "clear",
		-- Changer ce que font tous les bots (Behaviors), le niveau d'un bot qui se bat (Levels ; détail : son identifiant), leur
		-- pourcentage (PERCENTS)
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
	PERCENT_ATTRIBUTE = "Percent",
	-- Attribut du Player : vrai tant qu'aucun autre joueur n'est dans la partie. Sinon, ni bouton ni bot
	ALLOWED_ATTRIBUTE = "BotsAllowed",
	-- Compte les retraits dus à l'arrivée d'un autre joueur : chaque changement montre le message
	EVICTED_ATTRIBUTE = "Evicted",
	-- Attributs d'une entrée : nom, personnage, place (1 à 4), niveau
	NAME_ATTRIBUTE = "DisplayName",
	CHARACTER_ATTRIBUTE = "Character",
	SEAT_ATTRIBUTE = "Seat",
	LEVEL_ATTRIBUTE = "Level",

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

	-- Le bot qui se bat, tous niveaux (Shared.Bots.Brain)
	FIGHT = table.freeze({
		-- Ticks sur lesquels il mesure la vitesse des autres, et vitesse (studs/s) au-delà de laquelle c'est une téléportation
		speedTicks = 4,
		speedMax = 150,
		-- Choix de sa cible (studs) : un écart de hauteur compte plus qu'un écart de côté ; il garde la sienne tant qu'une autre n'est pas
		-- plus proche de `loyalty` ; un intouchable, ou quelqu'un hors du stage, passe après les autres
		heightWeight = 1.5,
		loyalty = 6,
		unreachable = 60,
		-- Distances : au contact, où il n'avance plus ; à partir de laquelle il court ; d'où il saute sur sa cible ; d'où il tire ; sous
		-- laquelle il se protège d'avance, recule encore, garde ses distances d'un intouchable, monte ou descend vers elle, se sent serré
		contact = 1.6,
		runFrom = 16,
		leap = table.freeze({ 5, 15 }),
		shot = table.freeze({ 11, 32 }),
		guardFrom = 9,
		backTo = 14,
		keepAway = 9,
		follow = 12,
		crowded = 5,
		-- Écart de hauteur à partir duquel elle est au-dessus ou en dessous, écart permis pour tirer, et vitesse verticale (studs/s) sous
		-- laquelle il la croit posée
		levelGap = 4,
		shotHeight = 2,
		steadySpeed = 6,
		-- Marges avant le vide : en marchant, en courant, avant de sauter, en l'air ; secondes d'avance sur sa place en l'air
		walkMargin = 2.5,
		runMargin = 9,
		leapMargin = 10,
		airMargin = 3,
		airLead = 0.5,
		-- Inclinaisons : marche (sous le seuil qui pousse hors du bord, MovementConfig.STICK.EDGE), coup de côté, demi-tour sur place
		walkTilt = 0.7,
		attackTilt = 0.5,
		turnTilt = 0.3,
		-- Vitesse verticale (studs/s) sous laquelle il prend son second saut, et chances qu'un saut d'approche soit haut
		secondJumpSpeed = 3,
		highLeap = 0.3,
		-- Poids d'un coup : dégâts qui le doublent ; part de ses chances gardée à chaque fois qu'il est parmi les derniers portés, et coups
		-- retenus ; pourcentage à partir duquel il cherche à éjecter, poids des smashes après et avant
		damageUnit = 12,
		repeated = 0.35,
		remembered = 4,
		finishPercent = 70,
		finishWeight = 2.2,
		earlyWeight = 0.45,
		-- Ticks au-delà desquels il ne se fie plus au contact prévu d'un coup qui avance, sur une cible qui ne s'éloigne pas (issue #176)
		trustTicks = 13,
		-- Attaque vue venir : hauteur et marges (studs) où elle le vise, dos toléré ; ticks de bouclier en plus ; avant et après l'arrivée d'un
		-- objet ; chances de contrer plutôt que bloquer ; réserve sous laquelle il ne bloque plus
		threatHeight = 6,
		threatReach = 2.5,
		threatBehind = 1,
		guardExtra = 2,
		shotGuard = table.freeze({ 10, 8 }),
		counterChance = 0.35,
		shieldMin = 12,
		-- Plans : poids de chacun (attendre et reculer × `wander`, se protéger × `guard` du niveau ; sauter de trop près, rarement), durée
		-- (ticks), et durée d'un bouclier levé d'avance
		plans = table.freeze({ approach = 4, leap = 1.2, closeLeap = 0.3, guard = 3, shoot = 1.2, wait = 6, back = 3 }),
		planTicks = table.freeze({ 18, 45 }),
		guardTicks = table.freeze({ 8, 26 }),
		-- Socle de réapparition : attente (ticks) une fois debout, au hasard ; il attend encore si quelqu'un le guette dessous, au plus
		-- jusqu'à `rebirthMax`
		rebirthTicks = table.freeze({ 5, 45 }),
		rebirthMax = 120,
	}),

	-- Rétablissement de tous les bots (Shared.Bots.Footing). Hauteur (studs) sous le bord à laquelle il prend son saut en l'air, puis
	-- son spécial haut : assez tard pour en profiter, assez tôt pour atteindre le rebord. Maladroit, il gaspille le premier et attend
	-- trop pour le second. `techLead` : ticks avant le sol où il presse le bouclier, au plus. Poids de chaque façon de quitter le
	-- rebord et le sol (attaquer, seulement si quelqu'un est tout près)
	FOOTING = table.freeze({
		jumpBelow = 2,
		specialBelow = 5,
		clumsySpecialBelow = 24,
		techLead = 10,
		ledgeExits = table.freeze({ climb = 3, roll = 2, attack = 2 }),
		downExits = table.freeze({ stand = 2, roll = 2, attack = 3 }),
	}),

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
