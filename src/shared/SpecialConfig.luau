-- Réglages des attaques spéciales communs à tous les personnages (issue #29). Ce qui est propre à un personnage (le
-- contenu de chaque spécial : déplacement, objet lancé, contre) est dans son kit (Characters.<id>.Moves). Référence de
-- genre : Super Smash Bros Ultimate ; on en reprend les comportements et les ordres de grandeur, jamais les valeurs.
-- Durées en ticks de simulation (1/60 s), distances en studs. Voir docs/combat.md, « Attaques spéciales ».
local SpecialConfig = {
	-- Facteurs de ressenti (Types.SpecialStats), appliqués aux valeurs du kit ; les préréglages de debug les font
	-- varier (Shared.CombatPresets)
	SPECIAL = {
		upRiseScale = 1,
		counterWindowScale = 1,
	},

	-- Chute impuissante (après le spécial haut) : récupération à l'atterrissage, comme celle d'un coup aérien
	HELPLESS_LANDING_TICKS = 10,

	-- Serveur : retard toléré (ticks) entre la fin de la fenêtre du contre qu'il a calculée et un coup qui l'atteint,
	-- pour la latence (l'annonce du contre et celle du coup arrivent toutes deux en retard)
	COUNTER_TOLERANCE_TICKS = 6,

	-- Ce qu'écrit le serveur dans l'attribut du coup en cours (CombatConfig.MOVE_ATTRIBUTE) quand un contre riposte :
	-- les autres clients jouent la pose de la riposte et ne visent pas un combattant intangible
	RIPOSTE_MOVE = "Riposte",
	-- Attribut du modèle d'un lanceur, écrit par le serveur ("numéro") quand l'un de ses objets touche : les autres
	-- clients retirent le plus ancien qu'ils dessinent
	PROJECTILE_HIT_ATTRIBUTE = "CombatProjectileHit",

	-- Rendu provisoire (client) : bulle du contre, façon bulle d'apparition de Roblox (matière ForceField)
	COUNTER_BUBBLE_COLOR = Color3.fromRGB(80, 160, 255),
	COUNTER_BUBBLE_RADIUS = 3.4,
	-- Voile bleu à l'intérieur de la bulle (transparence à pleine bulle) : vue de profil, la matière ForceField seule
	-- ne montre qu'un contour à peine visible (relevé en jeu)
	COUNTER_GLOW_TRANSPARENCY = 0.7,
	-- Ressort du spécial haut, sous les pieds : spires (nombre, rayon, épaisseur), hauteur comprimée et détendue
	SPRING_COLOR = Color3.fromRGB(150, 156, 168),
	SPRING_COILS = 5,
	SPRING_RADIUS = 0.8,
	SPRING_THICKNESS = 0.18,
	SPRING_COMPRESSED = 0.9,
	SPRING_EXTENDED = 2.6,
}

return SpecialConfig
