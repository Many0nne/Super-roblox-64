-- Réglages des attaques spéciales communs à tous les personnages (issue #29). Ce qui est propre à un personnage (le
-- contenu de chaque spécial : déplacement, redescente, objet lancé, explosion) est dans son kit
-- (Characters.<id>.Moves). Référence de genre : Super Smash Bros Ultimate ; on en reprend les comportements et les
-- ordres de grandeur, jamais les valeurs. Durées en ticks de simulation (1/60 s), distances en studs. Voir
-- docs/combat.md, « Attaques spéciales ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)

local SpecialConfig = {
	-- Facteurs de ressenti (Types.SpecialStats), appliqués aux valeurs du kit. Tous à 1 : préréglage A des trois
	-- groupes retenu par l'utilisateur le 2026-12-07 (hauteur du coil, flottement du coil, vitesse de la fusée) ; un
	-- préréglage de debug peut les faire varier (Shared.CombatPresets)
	SPECIAL = {
		upRiseScale = 1,
		floatFallScale = 1,
		neutralSpeedScale = 1,
	},

	-- Chute impuissante (après le spécial haut) : récupération à l'atterrissage, comme celle d'un coup aérien
	HELPLESS_LANDING_TICKS = 10,

	-- Attribut du modèle d'un lanceur, écrit par le serveur quand l'un de ses objets explose
	-- ("numéro:emplacement:x:y") : les autres clients retirent le plus ancien de ce coup qu'ils dessinent et montrent
	-- l'explosion à cet endroit
	EXPLOSION_ATTRIBUTE = "CombatExplosion",
	-- Écrit de même quand une attaque annule l'un de ses objets (issue #97, « numéro:emplacement:âge ») : les autres clients
	-- retirent celui de cet âge, sans explosion
	CANCEL_ATTRIBUTE = "CombatObjectCancelled",
	-- Combattants qu'une explosion annoncée par un client peut toucher au plus (contrôle du serveur)
	EXPLOSION_MAX_TARGETS = 8,
	-- Vitesse de côté (studs/s ; 5 unités par image dans la référence) à partir de laquelle un objet éjecte celui qu'il percute dans
	-- le sens de son vol, et marge (studs) du serveur, qui voit en retard le corps que le lanceur dit percuté
	FLYING_SPEED = ReferenceScale.speed(5),
	CONTACT_TOLERANCE = 2,

	-- Rendu provisoire (client), gravity coil tenu en main : couleur, nombre de spires, rayon, épaisseur du fil,
	-- longueur (studs, le long de la main)
	COIL_COLOR = Color3.fromRGB(120, 80, 255),
	COIL_TURNS = 8,
	COIL_RADIUS = 0.42,
	COIL_THICKNESS = 0.1,
	COIL_LENGTH = 2.2,
	-- Fusée : nez et ailerons, flamme, fumée
	ROCKET_TRIM_COLOR = Color3.fromRGB(13, 105, 172),
	ROCKET_FLAME_COLOR = Color3.fromRGB(255, 150, 40),
	ROCKET_SMOKE_COLOR = Color3.fromRGB(200, 200, 200),
	-- Fusée tirée d'un tube : âge (ticks) auquel ses ailerons commencent et finissent de s'ouvrir, une fois sortie, et ceux
	-- entre lesquels elle passe du côté du lanceur au plan de combat
	ROCKET_FIN_TICKS = { 4, 8 },
	ROCKET_SIDE_TICKS = { 4, 16 },
	-- Truth Nuke : nez
	NUKE_TRIM_COLOR = Color3.fromRGB(245, 205, 48),
	-- Bombe : couleur du clignotement, période au début et à la fin de la minuterie (secondes)
	BOMB_FLASH_COLOR = Color3.fromRGB(255, 40, 40),
	BOMB_BLINK_SLOW = 0.5,
	BOMB_BLINK_FAST = 0.07,
}

return SpecialConfig
