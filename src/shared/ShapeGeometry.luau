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
-- Les deux moitiés d'un triangle se recouvrent d'autant (points) : bord à bord, un trait de fond passerait entre elles
local SEAM = 0.75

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

-- Cette méthode permet de décrire une flèche pleine lorsqu'on montre un sens, centrée sur l'origine : deux moitiés, chacune un grand carré
-- tourné que découpe un cadre droit. `rotation` : 0 vers la droite, puis de 90 en 90 (un cadre qui découpe ne tourne pas).
function ShapeGeometry.arrow(size: number, rotation: number): { Piece }
	local angle = math.rad(rotation)
	local alongX, alongY = math.round(math.cos(angle)), math.round(math.sin(angle))
	local tipX, tipY = alongX * size * 0.4, alongY * size * 0.4
	local side = 2 * size
	local pieces = {}
	for _, half in { -1, 1 } do
		local cornerX = -tipX - alongY * half * size / 2
		local cornerY = -tipY + alongX * half * size / 2
		local edgeX, edgeY = tipX - cornerX, tipY - cornerY
		local length = math.sqrt(edgeX * edgeX + edgeY * edgeY)
		-- Perpendiculaire au bord, tournée vers l'axe de la flèche
		local normalX, normalY = edgeY / length, -edgeX / length
		if normalX * -cornerX + normalY * -cornerY < 0 then
			normalX, normalY = -normalX, -normalY
		end
		table.insert(pieces, {
			x = (cornerX + tipX) / 2 + normalX * side / 2,
			y = (cornerY + tipY) / 2 + normalY * side / 2,
			width = side,
			height = side,
			rotation = math.deg(math.atan2(edgeY, edgeX)),
			clip = {
				x = math.min(cornerX, tipX, -tipX),
				y = math.min(cornerY, tipY, -tipY),
				width = math.max(cornerX, tipX, -tipX) - math.min(cornerX, tipX, -tipX),
				height = math.max(cornerY, tipY, -tipY) - math.min(cornerY, tipY, -tipY),
			},
		})
	end
	return pieces
end

-- Cette méthode permet de décrire un grand champ biaisé lorsqu'on coupe l'écran : bords gauche et droit en haut (`y` = 0), sur `height`
-- points de haut. Il dépasse en haut et en bas de `beyond` : ce qui ne doit pas se voir est caché par autre chose, ou hors de l'écran.
function ShapeGeometry.field(left: number, right: number, height: number, beyond: number): Piece
	local angle = math.rad(InterfaceConfig.SLANT)
	return {
		x = (left + right) / 2 - ShapeGeometry.lean(height) / 2,
		y = height / 2,
		width = (right - left) * math.cos(angle),
		-- Tourné, un champ large perd ses coins : il s'allonge d'autant
		height = (height + 2 * beyond) / math.cos(angle) + (right - left) * math.sin(angle),
		rotation = InterfaceConfig.SLANT,
	}
end

-- Cette méthode permet de garder la part d'un trait qui se voit dans un champ biaisé lorsqu'on le dessine : ses deux bouts, ou nil s'il n'y
-- passe pas. Aucun cadre tourné ne découpe : le calcul s'en charge.
local function inField(
	x1: number,
	y1: number,
	x2: number,
	y2: number,
	left: number,
	right: number,
	height: number
): (number?, number, number, number)
	local slope = ShapeGeometry.lean(1)
	local from, to = 0, 1
	-- Abscisse ramenée en haut de l'écran le long du biais : le champ y devient droit
	local u1, u2 = x1 + y1 * slope, x2 + y2 * slope
	for _, side in { { u1 - left, u2 - left }, { right - u1, right - u2 }, { y1, y2 }, { height - y1, height - y2 } } do
		local before, after = side[1], side[2]
		if before < 0 and after < 0 then
			return nil, 0, 0, 0
		elseif before < 0 then
			from = math.max(from, before / (before - after))
		elseif after < 0 then
			to = math.min(to, before / (before - after))
		end
	end
	if from >= to then
		return nil, 0, 0, 0
	end
	local dx, dy = x2 - x1, y2 - y1
	return x1 + dx * from, y1 + dy * from, x1 + dx * to, y1 + dy * to
end

-- Cette méthode permet de décrire les traits d'encre qui partent d'un point lorsqu'on remplit le champ d'un personnage dessiné : `count`
-- traits, à `radius` au moins du point (`x`, `y`), larges de `width` en moyenne, coupés aux bords du champ. Même graine, mêmes traits.
function ShapeGeometry.rays(
	origin: { x: number, y: number, count: number, radius: number, width: number },
	left: number,
	right: number,
	height: number,
	seed: number
): { Piece }
	local state = seed
	-- Cette méthode permet de tirer un nombre de 0 à 1, toujours dans le même ordre.
	local function draw(): number
		state = state * 16807 % 2147483647
		return state / 2147483647
	end
	local reach = 4 * (height + right - left)
	local pieces = {}
	for index = 0, origin.count - 1 do
		local angle = (index + draw() * 0.5) / origin.count * 2 * math.pi
		local start = origin.radius * (1 + draw() * 0.45)
		local width = origin.width * (0.5 + draw() * 1.5)
		local dx, dy = math.cos(angle), math.sin(angle)
		local x1, y1, x2, y2 = inField(
			origin.x + dx * start,
			origin.y + dy * start,
			origin.x + dx * reach,
			origin.y + dy * reach,
			left,
			right,
			height
		)
		-- Un bout plus court que large ne serait qu'une tache
		if x1 and (x2 - x1) ^ 2 + (y2 - y1) ^ 2 > (3 * width) ^ 2 then
			table.insert(pieces, {
				x = (x1 + x2) / 2,
				y = (y1 + y2) / 2,
				width = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2),
				height = width,
				rotation = math.deg(angle),
			})
		end
	end
	return pieces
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
				x = size / 2 + (if half < 0 then -width / 2 else -SEAM),
				y = top,
				width = width / 2 + SEAM,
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
