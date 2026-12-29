-- Réglages du bouclier, communs à tous les personnages. Réserve en points, durées en ticks de simulation (1/60 s),
-- vitesses en studs/s. Voir docs/combat.md, « Bouclier ».
local ShieldConfig = {
	-- Réglages en place (Types.ShieldStats) : le préréglage « équilibré », choix de l'utilisateur du 2026-12-06 parmi
	-- trois (généreux et fragile sont décrits dans docs/combat.md)
	STATS = {
		-- Réserve pleine
		max = 50,
		-- Usure par tick tant que le bouclier est levé (figement compris) : 50 points durent 7 s
		holdDrain = 0.12,
		-- Recharge par tick bouclier baissé : de 0 à plein en 10,4 s
		regen = 0.08,
		-- Points de réserve retirés par point de dégâts d'un coup bloqué
		damageScale = 1.2,
		-- Figement du défenseur après l'arrêt sur image (shield stun) : base + part par point de dégâts du coup
		stunBase = 2,
		stunPerDamage = 0.5,
		-- Poussée du défenseur, à l'opposé de l'attaquant : base + part par point de dégâts (studs/s, freinée par le sol)
		pushBase = 5,
		pushPerDamage = 1.1,
		-- Étourdissement quand la réserve tombe à zéro, puis part de la réserve rendue
		breakStun = 150,
		breakRefill = 0.5,
		-- Baisse du bouclier : ticks sans protection ni action après le relâchement
		dropLag = 8,
	},

	-- Rendu provisoire : bulle centrée sur le corps (part de la hauteur de la boîte touchée), rayon de la réserve
	-- vide à la réserve pleine (studs), transparence, couleurs de la réserve pleine et vide
	BUBBLE_CENTER = 0.5,
	BUBBLE_MIN_RADIUS = 1.3,
	BUBBLE_MAX_RADIUS = 3.3,
	-- Place laissée autour d'un personnage dessiné dans sa plus petite bulle
	BUBBLE_MARGIN = 0.1,
	BUBBLE_TRANSPARENCY = 0.6,
	-- Transparence pendant le figement d'un coup bloqué : la bulle s'éclaire à l'impact
	BUBBLE_HIT_TRANSPARENCY = 0.3,
	BUBBLE_FULL_COLOR = Color3.fromRGB(90, 170, 255),
	BUBBLE_EMPTY_COLOR = Color3.fromRGB(255, 70, 70),
	-- Repère d'étourdissement après une casse : boule au-dessus de la tête (studs au-dessus de la boîte touchée)
	BREAK_MARK_HEIGHT = 1.2,
	BREAK_MARK_SIZE = 0.8,
	BREAK_MARK_COLOR = Color3.fromRGB(255, 220, 60),

	-- Attribut du modèle d'un combattant, écrit par le serveur pour les autres clients :
	-- "numéro:up:réserve" (bouclier levé, réserve à l'annonce), "numéro:break:ticks" (casse), vide sinon
	ATTRIBUTE = "CombatShield",
	KIND_UP = "up",
	KIND_BREAK = "break",
}

return ShieldConfig
