-- Vignette du Chud (format Characters.Types.PortraitShape) : sa tête de face (docs/characters.md, tête B), réduite à la calotte,
-- aux sourcils, aux lunettes et à la bouche tombante.
local WHITE = { 255, 255, 255 }
local INK = { 17, 17, 19 }

return {
	{ x = 50, y = 93, w = 60, h = 14, player = true, round = 0.3 },
	-- Oreilles, puis visage cerné de noir
	{ x = 17, y = 47, w = 12, h = 22, color = INK, round = 0.4, rotation = -14 },
	{ x = 83, y = 47, w = 12, h = 22, color = INK, round = 0.4, rotation = 14 },
	{ x = 50, y = 48, w = 68, h = 84, color = INK, round = 0.42 },
	{ x = 50, y = 54, w = 57, h = 62, color = WHITE, round = 0.42 },
	{ x = 50, y = 40, w = 52, h = 26, color = WHITE, round = 0.2 },
	-- Lunettes et yeux fermés
	{ x = 35, y = 51, w = 25, h = 18, color = INK, round = 0.1 },
	{ x = 65, y = 51, w = 25, h = 18, color = INK, round = 0.1 },
	{ x = 50, y = 48, w = 10, h = 5, color = INK },
	{ x = 35, y = 52, w = 16, h = 9, color = WHITE },
	{ x = 65, y = 52, w = 16, h = 9, color = WHITE },
	{ x = 36, y = 52, w = 11, h = 4, color = INK },
	{ x = 64, y = 52, w = 11, h = 4, color = INK },
	-- Sourcils qui plongent vers le nez
	{ x = 34, y = 37, w = 27, h = 8, color = INK, round = 0.4, rotation = 17 },
	{ x = 66, y = 37, w = 27, h = 8, color = INK, round = 0.4, rotation = -17 },
	-- Bouche tombante
	{ x = 50, y = 73, w = 16, h = 5, color = INK, round = 0.5 },
	{ x = 39, y = 75, w = 12, h = 5, color = INK, round = 0.5, rotation = -32 },
	{ x = 61, y = 75, w = 12, h = 5, color = INK, round = 0.5, rotation = 32 },
}
