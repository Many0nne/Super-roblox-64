-- Direction artistique de l'interface (issue #161), « Plein cadre » : couleurs, polices, angle des biais et forme de chaque joueur.
-- Lu par tout ce qui se dessine à l'écran. Couleurs RVB (0-255). Voir docs/interface.md.
local InterfaceConfig = {
	INK = { 11, 11, 15 },
	WHITE = { 255, 255, 255 },
	RED = { 232, 32, 42 },
	YELLOW = { 255, 207, 26 },
	-- Texte éteint et fond d'une forme vidée (combattant éliminé)
	MUTED = { 174, 178, 189 },
	HOLLOW = { 30, 31, 39 },

	-- Tous les biais ont le même angle avec la verticale (degrés), haut vers la droite
	SLANT = 18,

	-- Polices : famille et graisse (Enum.FontWeight). `TextSize` de Roblox compte la hauteur de ligne : pour une même taille de
	-- lettres, Titillium Web se règle 1,52 fois plus haut qu'une taille de maquette, Luckiest Guy à l'identique
	DISPLAY_FONT = { family = "rbxasset://fonts/families/LuckiestGuy.json", weight = "Regular" },
	TEXT_FONT = { family = "rbxasset://fonts/families/TitilliumWeb.json", weight = "Heavy" },

	-- Forme de chaque joueur, dans l'ordre de GameConfig.PLAYER_COLORS : il se reconnaît aussi sans la couleur
	PLAYER_SHAPES = { "Disc", "Diamond", "Triangle", "Hexagon" },
	-- Combattant sans place de joueur (mannequin de mesure)
	DEFAULT_SHAPE = "Disc",
}

return InterfaceConfig
