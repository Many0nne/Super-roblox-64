-- Réglages du HUD de combat (issue #161) : place de chaque élément dans le bloc d'un combattant, couleurs du pourcentage, et mouvements.
-- Dessin : Client.HudPanel. Calculs : Shared.HudLayout, Shared.HudMotion. Voir docs/interface.md.

-- Bloc d'un combattant, en points avant sa mise à l'échelle. Les lettres de Luckiest Guy occupent le haut de leur
-- ligne : `y` compense. Le numéro se place selon la forme de l'emblème (`numbers`)
export type Style = {
	width: number,
	height: number,
	gap: number,
	bottom: number,
	scale: { height: number, min: number, max: number },
	emblem: { x: number, y: number, size: number, outline: number },
	numberSize: number,
	numbers: { [string]: { x: number, y: number } },
	heads: { x: number, y: number, size: number, gap: number, ring: number },
	percent: {
		x: number,
		y: number,
		size: number,
		-- Entière : Roblox refuse une taille à virgule dans un texte enrichi, et montre alors ses balises
		decimalSize: number,
		stroke: number,
		decimalStroke: number,
		digitWidth: number,
		decimalWidth: number,
	},
	name: { x: number, y: number, width: number, height: number, textSize: number, padding: number }?,
	tags: { [string]: { text: string, x: number, y: number, width: number, height: number, textSize: number } },
	eliminated: { x: number, y: number, size: number, stroke: number },
}

-- Ordinateur, console, tablette
local FULL: Style = {
	width = 262,
	height = 102,
	gap = 18,
	bottom = 0,
	-- Échelle : hauteur d'écran à partir de laquelle il est à sa taille, et bornes
	scale = { height = 720, min = 0.85, max = 1 },
	emblem = { x = 8, y = 18, size = 72, outline = 5 },
	numberSize = 36,
	numbers = {
		Disc = { x = 29, y = 61 },
		Diamond = { x = 30, y = 61 },
		Triangle = { x = 37, y = 71 },
		Hexagon = { x = 29, y = 61 },
	},
	heads = { x = 74, y = 0, size = 22, gap = 3, ring = 2 },
	percent = {
		x = 62,
		y = 30,
		size = 68,
		decimalSize = 31,
		stroke = 5.5,
		decimalStroke = 4,
		-- Largeurs moyennes d'un chiffre et de « ,5 % » : elles placent le point autour duquel il grossit
		digitWidth = 38,
		decimalWidth = 54,
	},
	name = { x = 56, y = 80, width = 206, height = 22, textSize = 23, padding = 5 },
	tags = {
		LastLife = { text = "DERNIÈRE VIE", x = 100, y = 1, width = 124, height = 20, textSize = 21 },
		Training = { text = "ENTRAÎNEMENT", x = 72, y = 1, width = 136, height = 20, textSize = 21 },
		Uncounted = { text = "HORS PARTIE", x = 72, y = 1, width = 120, height = 20, textSize = 21 },
	},
	eliminated = { x = 70, y = 41, size = 36, stroke = 4 },
}

-- Téléphone : pas de nom, et les coins du bas restent libres pour les contrôles tactiles (issues #87, #88)
local COMPACT: Style = {
	width = 100,
	height = 48,
	gap = 6,
	bottom = 2,
	scale = { height = 338, min = 1, max = 1.3 },
	emblem = { x = 2, y = 14, size = 32, outline = 2.5 },
	numberSize = 16,
	numbers = {
		Disc = { x = 11, y = 33.5 },
		Diamond = { x = 11, y = 33.5 },
		Triangle = { x = 14, y = 38.5 },
		Hexagon = { x = 11, y = 33.5 },
	},
	heads = { x = 28, y = 1, size = 12, gap = 2, ring = 1.5 },
	percent = {
		x = 23,
		y = 18.5,
		size = 31,
		decimalSize = 13,
		stroke = 2.5,
		decimalStroke = 1.75,
		digitWidth = 17.5,
		decimalWidth = 22,
	},
	tags = {
		LastLife = { text = "DERNIÈRE", x = 41, y = 1, width = 56, height = 12, textSize = 14.5 },
		Training = { text = "ENTRAÎNEMENT", x = 26, y = 1, width = 73, height = 12, textSize = 12.5 },
		Uncounted = { text = "HORS PARTIE", x = 26, y = 1, width = 73, height = 12, textSize = 12.5 },
	},
	eliminated = { x = 27, y = 25, size = 19, stroke = 2.5 },
}

return {
	Styles = { Full = FULL, Compact = COMPACT } :: { [string]: Style },
	-- Petit côté de l'écran sous lequel le HUD prend sa forme de téléphone
	COMPACT_BELOW = 480,
	-- Marge gardée de chaque côté, et nombre de blocs pour lequel la taille est calculée : elle ne saute pas quand quelqu'un arrive
	SIDE_MARGIN = 8,
	SEATS = 4,

	ELIMINATED_TEXT = "ÉLIMINÉ",
	-- Part de la vignette dans sa pastille ronde : au-delà, ses coins en sortent (un arrondi ne découpe pas son contenu)
	HEAD_PORTRAIT = 0.78,
	EMPTY_HEAD_TRANSPARENCY = 0.55,

	-- Couleur du pourcentage (RVB), interpolée entre les paliers. Le haut reste vif : un rouge sombre cerné de noir ne se lit plus
	PERCENT_COLORS = {
		{ percent = 0, color = { 255, 255, 255 } },
		{ percent = 50, color = { 255, 226, 120 } },
		{ percent = 100, color = { 255, 150, 70 } },
		{ percent = 150, color = { 246, 58, 48 } },
		{ percent = 250, color = { 226, 16, 58 } },
	},

	-- Mouvements : durées en secondes, distances en points d'un bloc avant sa mise à l'échelle
	Motion = {
		-- Dégâts : le chiffre grossit puis revient, et tremble. Du petit coup au gros, dégâts reçus d'un coup en points de pourcentage
		HIT_DAMAGE = { min = 2, max = 18 },
		-- Hausse d'un coup à partir de laquelle ce n'est plus un coup, mais un pourcentage donné (panneau des bots, retour d'un bot à
		-- l'entraînement : 50 au moins). Le plus gros coup, un contre, en fait 30
		SET_PERCENT = 45,
		HIT_SCALE = { min = 1.15, max = 1.45 },
		-- Point autour duquel il grossit, en part de sa largeur : surtout vers son emblème, pour ne jamais toucher le voisin de droite
		HIT_PIVOT = 0.75,
		-- Tremblement, en part de la taille des chiffres : 2 à 8 points sur 68
		HIT_SHAKE = { min = 0.03, max = 0.12 },
		HIT_RISE = 0.06,
		HIT_FALL = 0.18,
		SHAKE_FREQUENCY = 22,
		-- Au-dessus de ce pourcentage, il tremble sans arrêt
		DANGER_PERCENT = 120,
		DANGER_SHAKE = 0.015,
		DANGER_PERIOD = 0.5,

		-- Vie perdue : l'emblème blanchit, la tête saute puis tombe, le pourcentage redescend
		FLASH_HOLD = 0.08,
		FLASH_FADE = 0.17,
		HEAD_TIME = 0.4,
		-- Trajet de la tête, en part de la hauteur du bloc : avance, sommet du saut, chute ; et tour (degrés)
		HEAD_DRIFT = 0.16,
		HEAD_RISE = 0.12,
		HEAD_DROP = 1.3,
		HEAD_SPIN = 140,
		COUNT_TIME = 0.25,
		-- Étiquette qui claque depuis la gauche, « ÉLIMINÉ » qui tombe : durée, et départ en part de la hauteur du bloc
		TAG_TIME = 0.12,
		TAG_SLIDE = 0.35,
		ELIMINATED_TIME = 0.2,
		ELIMINATED_DROP = 0.22,

		-- Réglage de Roblox qui réduit les mouvements : tout devient un fondu de cette durée
		REDUCED_FADE = 0.1,
	},
}
