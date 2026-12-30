-- Stage de combat : un sol principal plein, deux plateformes basses et une haute au centre, traversables. Ce sont les dimensions
-- d'un stage de la référence, en unités (Shared.ReferenceScale) ; blocs unis, propres à ce jeu. Relevé : docs/stage-camera.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local length = ReferenceScale.length

-- Dessus des plateformes : les deux basses, à trois unités près, et la haute
local LEFT_TOP, RIGHT_TOP, HIGH_TOP = 904, 907, 1542
-- Épaisseur des plateformes (studs) : là-bas, de simples lignes
local THICKNESS = 1.5

-- Cette méthode permet de convertir un rectangle donné en unités lorsqu'une zone du stage est décrite.
local function area(left: number, right: number, bottom: number, top: number): Types.Rect
	return { left = length(left), right = length(right), bottom = length(bottom), top = length(top) }
end

-- Cette méthode permet de décrire une plateforme traversable lorsque ses bords et son dessus sont donnés en unités.
local function platform(name: string, left: number, right: number, top: number): Types.Platform
	local rect = area(left, right, top, top)
	rect.bottom = rect.top - THICKNESS
	return { name = name, rect = rect, passThrough = true }
end

local MainStage: Types.Stage = {
	id = "Main",
	platforms = {
		-- Flancs droits : là-bas ils rentrent jusqu'à ±1 972 en bas, la simulation ne connaît que des rectangles
		{ name = "Sol", rect = area(-2318, 2318, -1072, 0), passThrough = false },
		platform("PlateformeGauche", -1841, -951, LEFT_TOP),
		platform("PlateformeDroite", 951, 1892, RIGHT_TOP),
		platform("PlateformeHaute", -570, 570, HIGH_TOP),
	},
	blastZone = area(-9000, 9000, -3500, 8300),
	cameraBounds = area(-3900, 3900, -2000, 4000),
	-- Dans l'ordre d'arrivée : au centre du sol, puis sur les plateformes de gauche, du haut et de droite. Chacun regarde vers celui
	-- qu'il a le plus près ; à deux, le premier est tourné vers la gauche et le second vers lui
	spawnPoints = {
		{ x = 0, y = 0, facing = -1 },
		{ x = length(-1397), y = length(LEFT_TOP), facing = 1 },
		{ x = length(1), y = length(HIGH_TOP), facing = -1 },
		{ x = length(1421), y = length(RIGHT_TOP), facing = -1 },
	},
	-- Au-dessus de la plateforme haute, dans la zone que suit la caméra
	rebirthPoint = { x = 0, y = length(2526) },
	visual = {
		depth = 12,
		-- Juste sous les pieds et leur ombre : plus avancée, la face avant cache un combattant suspendu au rebord (#90)
		front = 1.5,
		solidColor = { 92, 104, 128 },
		passThroughColor = { 214, 160, 84 },
	},
}

return MainStage
