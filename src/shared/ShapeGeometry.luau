-- Formes de l'interface décrites en rectangles, en fonctions pures : bande biaisée, disque, losange, triangle, hexagone. Roblox ne
-- dessine que des rectangles, mais un cadre droit peut découper un contenu tourné (StarterGui.ClipsDescendantsSupportsRotation, activé
-- par default.project.json) : aucune image à publier. Dessin : Client.InterfaceShapes. Voir docs/interface.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InterfaceConfig = require(ReplicatedStorage.Shared.InterfaceConfig)

-- Rectangle, en points depuis le coin haut gauche de la forme : centre, taille, rotation (degrés), arrondi (part du petit côté).
-- `clip` : cadre droit (coin haut gauche, taille) hors duquel il ne se voit pas
export type Piece = {
	x: number,
	y: number,
	width: number,
	height: number,
	rotation: number,
	round: number?,
	clip: { x: number, y: number, width: number, height: number }?,
}

local ShapeGeometry = {}

-- Triangle : hauteur et haut dans une forme de côté 1 ; il est un peu moins haut que large
local TRIANGLE_TOP, TRIANGLE_HEIGHT = 0.04, 0.88
-- Rayon du cercle inscrit d'un triangle de côté 1 (deux fois l'aire sur le périmètre), et hauteur de son centre
local TRIANGLE_RADIUS = TRIANGLE_HEIGHT / (1 + 2 * math.sqrt(0.25 + TRIANGLE_HEIGHT ^ 2))
local TRIANGLE_CENTER = TRIANGLE_TOP + TRIANGLE_HEIGHT - TRIANGLE_RADIUS
-- Demi-hauteur d'un hexagone de largeur 1
local HEXAGON_HALF = math.sqrt(3) / 4

-- Cette méthode permet de savoir de combien une bande de cette hauteur se décale entre son bas et son haut.
function ShapeGeometry.lean(height: number): number
	return height * math.tan(math.rad(InterfaceConfig.SLANT))
end

-- Cette méthode permet de décrire une bande biaisée lorsqu'on dessine un bouton ou une étiquette. `width` va d'une pointe à l'autre ;
-- `grow` : la même, élargie de ce nombre de points tout autour (son contour, dessiné derrière).
function ShapeGeometry.band(width: number, height: number, grow: number?): { Piece }
	local edge = grow or 0
	local angle = math.rad(InterfaceConfig.SLANT)
	local top = width - ShapeGeometry.lean(height) + 2 * edge / math.cos(angle)
	local tall = height + 2 * edge
	local wide = top + ShapeGeometry.lean(tall)
	return {
		{
			x = width / 2,
			y = height / 2,
			width = top * math.cos(angle),
			-- Assez long pour que ses bouts sortent du cadre qui le découpe
			height = 2 * (tall + wide),
			rotation = InterfaceConfig.SLANT,
			clip = { x = (width - wide) / 2, y = -edge, width = wide, height = tall },
		},
	}
end

-- Un dessin par forme : côté, élargissement
local EMBLEMS: { [string]: (number, number) -> { Piece } } = {}

-- Cette méthode permet de décrire un disque lorsque le joueur 1 est dessiné.
function EMBLEMS.Disc(size, grow)
	local side = size + 2 * grow
	return { { x = size / 2, y = size / 2, width = side, height = side, rotation = 0, round = 0.5 } }
end

-- Cette méthode permet de décrire un losange lorsque le joueur 2 est dessiné : un carré tourné.
function EMBLEMS.Diamond(size, grow)
	local side = size / math.sqrt(2) + 2 * grow
	return { { x = size / 2, y = size / 2, width = side, height = side, rotation = 45 } }
end

-- Cette méthode permet de décrire un triangle lorsque le joueur 3 est dessiné : deux moitiés, chacune un grand carré tourné dont un bord
-- suit le côté du triangle.
function EMBLEMS.Triangle(size, grow)
	local ratio = 1 + grow / (TRIANGLE_RADIUS * size)
	local width, height = size * ratio, TRIANGLE_HEIGHT * size * ratio
	local top = TRIANGLE_CENTER * size - (TRIANGLE_CENTER - TRIANGLE_TOP) * size * ratio
	local slope = math.atan2(width / 2, height)
	local side = 2 * (width + height)
	local pieces = {}
	for _, half in { -1, 1 } do
		table.insert(pieces, {
			x = size / 2 - half * math.cos(slope) * side / 2,
			y = top + math.sin(slope) * side / 2,
			width = side,
			height = side,
			rotation = -half * math.deg(slope),
			clip = {
				x = size / 2 + (if half < 0 then -width / 2 else 0),
				y = top,
				width = width / 2,
				height = height,
			},
		})
	end
	return pieces
end

-- Cette méthode permet de décrire un hexagone lorsque le joueur 4 est dessiné : trois rectangles croisés, chacun d'un côté à celui d'en
-- face.
function EMBLEMS.Hexagon(size, grow)
	local width = size + grow / HEXAGON_HALF
	local pieces = {}
	for _, rotation in { 0, 60, 120 } do
		table.insert(pieces, {
			x = size / 2,
			y = size / 2,
			width = width / 2,
			height = 2 * HEXAGON_HALF * width,
			rotation = rotation,
		})
	end
	return pieces
end

-- Cette méthode permet de décrire la forme d'un joueur lorsqu'on dessine son emblème : nom (InterfaceConfig.PLAYER_SHAPES), côté du
-- carré qui la contient, et `grow` pour son contour.
function ShapeGeometry.emblem(shape: string, size: number, grow: number?): { Piece }
	local draw = EMBLEMS[shape] or EMBLEMS[InterfaceConfig.DEFAULT_SHAPE]
	return draw(size, grow or 0)
end

return ShapeGeometry
