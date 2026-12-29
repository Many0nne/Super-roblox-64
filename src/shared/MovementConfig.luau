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
	-- Saut arrière : un combattant garde son regard en l'air et ne se retourne qu'au sol (décision du 2026-12-29). Un
	-- demi-tour fait depuis au plus ce nombre de ticks est annulé quand un saut se prépare : arrière et saut pressés
	-- presque ensemble donnent un saut arrière. À élargir s'il est raté, à resserrer s'il sort par accident
	BACK_JUMP_TURN_TICKS = 4,

	-- Durée (secondes) du demi-tour affiché ; la simulation, elle, change de sens en un tick
	TURN_TIME = 0.08,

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
