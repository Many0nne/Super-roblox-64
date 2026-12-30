-- Réglages du déplacement communs à tous les personnages (les stats propres à chacun sont dans Shared.Characters).
local TICK_RATE = 60

local MovementConfig = {
	-- Pas fixe de la simulation : ticks par seconde, et durée d'un tick
	TICK_RATE = TICK_RATE,
	TICK_DURATION = 1 / TICK_RATE,
	-- Ticks simulés au plus par image : au-delà (image très longue, fenêtre figée) le retard est abandonné
	MAX_TICKS_PER_FRAME = 5,

	-- Un appui sur saut reste valable ce nombre de ticks : appuyé juste avant d'atterrir, le saut part à l'atterrissage
	JUMP_BUFFER_TICKS = 5,
	-- Seuils du stick au sol (0 à 1), ceux de la référence sur 80 : départ, course, demi-tour de course, demi-tour, marche, et
	-- pousser assez fort vers le vide pour tomber du bord. Un coup sec atteint le seuil du départ moins de TAP_TICKS ticks après
	-- avoir passé celui du demi-tour
	STICK = table.freeze({
		DASH = 56 / 80,
		RUN = 50 / 80,
		TURN_RUN = 30 / 80,
		TURN = 20 / 80,
		WALK = 8 / 80,
		EDGE = 60 / 80,
		TAP_TICKS = 3,
	}),
	-- Clavier : une direction relâchée depuis au plus ce nombre de ticks vaut encore pour le départ d'un demi-tour. Un stick
	-- passe d'un bord à l'autre sans blanc, deux doigts en laissent un (Shared.KeyDirection)
	KEY_LINGER_TICKS = 3,

	-- Durée (secondes) du pivot affiché, et ticks d'avance qu'il prend sur le regard de la simulation, qui change en un tick
	TURN_TIME = 0.08,
	TURN_LEAD_TICKS = 2,

	-- Attributs du modèle du personnage. Écrits par le client qui le simule (non répliqués) : état nommé et sens du
	-- regard (1 vers +X, -1 vers -X), pour les animations
	STATE_ATTRIBUTE = "MoveState",
	FACING_ATTRIBUTE = "Facing",
	-- Écrit par le serveur à l'apparition : Vector3 (x des pieds, y des pieds, sens du regard)
	SPAWN_ATTRIBUTE = "SpawnPoint",
	-- Écrit par le serveur à l'apparition : hauteur (studs) du centre du HumanoidRootPart au-dessus des pieds
	ROOT_HEIGHT_ATTRIBUTE = "RootHeight",

	-- Groupe de collision des combattants : ils ne touchent ni le stage ni les autres combattants pour le moteur
	-- physique de Roblox, les collisions sont calculées par la simulation
	COLLISION_GROUP = "Fighters",
}

return MovementConfig
