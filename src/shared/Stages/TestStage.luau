-- Stage de test : un sol principal plein et deux plateformes traversables à des hauteurs différentes, décalées
-- (une large et basse à gauche, une courte et haute à droite). Dimensions pour 4 combattants R15 (≈ 4 × 5,5 studs).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Stages.Types)

local TestStage: Types.Stage = {
	id = "Test",
	platforms = {
		{ name = "Sol", rect = { left = -40, right = 40, bottom = -10, top = 0 }, passThrough = false },
		{ name = "PlateformeBasse", rect = { left = -30, right = -8, bottom = 10.5, top = 12 }, passThrough = true },
		{ name = "PlateformeHaute", rect = { left = 10, right = 26, bottom = 20.5, top = 22 }, passThrough = true },
	},
	blastZone = { left = -100, right = 100, bottom = -55, top = 95 },
	cameraBounds = { left = -70, right = 70, bottom = -25, top = 55 },
	-- Les deux premiers points sont au centre, les deux suivants vers les bords : à 2 joueurs on démarre face à face
	spawnPoints = {
		{ x = -10, y = 0, facing = 1 },
		{ x = 10, y = 0, facing = -1 },
		{ x = -30, y = 0, facing = 1 },
		{ x = 30, y = 0, facing = -1 },
	},
	visual = {
		depth = 12,
		-- Juste sous les pieds et leur ombre : plus avancée, la face avant cache un combattant suspendu au rebord (#90)
		front = 1.5,
		solidColor = { 92, 104, 128 },
		passThroughColor = { 214, 160, 84 },
	},
}

return TestStage
