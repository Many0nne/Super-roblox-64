-- Vignette du Novice (format Characters.Types.PortraitShape) : mèches brunes, sourire, t-shirt à la couleur du joueur.
local SKIN = { 234, 184, 146 }
local HAIR = { 124, 74, 42 }
local HAIR_LIGHT = { 158, 98, 58 }
local INK = { 27, 27, 30 }

return {
	{ x = 50, y = 89, w = 74, h = 22, player = true, round = 0.3 },
	-- Cheveux derrière la tête, puis la tête
	{ x = 50, y = 38, w = 70, h = 58, color = HAIR, round = 0.35 },
	{ x = 50, y = 53, w = 52, h = 56, color = SKIN, round = 0.3 },
	-- Mèches par-dessus le front
	{ x = 50, y = 19, w = 64, h = 22, color = HAIR, round = 0.45 },
	{ x = 31, y = 32, w = 14, h = 30, color = HAIR_LIGHT, round = 0.5, rotation = 18 },
	{ x = 50, y = 29, w = 14, h = 26, color = HAIR_LIGHT, round = 0.5, rotation = 8 },
	{ x = 69, y = 32, w = 14, h = 30, color = HAIR_LIGHT, round = 0.5, rotation = -18 },
	-- Yeux et sourire
	{ x = 40, y = 54, w = 8, h = 13, color = INK, round = 0.5 },
	{ x = 60, y = 54, w = 8, h = 13, color = INK, round = 0.5 },
	{ x = 50, y = 71, w = 20, h = 5, color = INK, round = 0.5 },
	{ x = 39, y = 69, w = 9, h = 5, color = INK, round = 0.5, rotation = 35 },
	{ x = 61, y = 69, w = 9, h = 5, color = INK, round = 0.5, rotation = -35 },
}
