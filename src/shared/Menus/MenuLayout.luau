-- Mise en page des écrans du menu, en fonctions pures (issue #161) : place et taille de chaque élément selon l'écran, en points d'un dessin
-- de 1920 × 1080 (ordinateur, tablette) ou de 705 × 338 (téléphone), mis à l'échelle ensuite. Les colonnes s'étirent, rien ne se déforme.
-- Dessin : Client.Menus. Voir docs/interface.md, « Menus ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterRegistry = require(ReplicatedStorage.Shared.CharacterRegistry)
local FocusMap = require(ReplicatedStorage.Shared.Menus.FocusMap)
local HudConfig = require(ReplicatedStorage.Shared.HudConfig)
local MenuConfig = require(ReplicatedStorage.Shared.Menus.MenuConfig)
local MenuFlow = require(ReplicatedStorage.Shared.Menus.MenuFlow)
local SelectionPlaces = require(ReplicatedStorage.Shared.Menus.SelectionPlaces)
local ShapeGeometry = require(ReplicatedStorage.Shared.ShapeGeometry)

local lean = ShapeGeometry.lean
local Kinds, Prefixes, TEXTS = SelectionPlaces.Kinds, SelectionPlaces.Prefixes, MenuConfig.TEXTS
local Ids = MenuFlow.Ids

-- Écran : forme, échelle, taille en points du dessin, coin haut gauche de la zone sûre (points de l'écran), et côté minimal d'un bouton
-- (points du dessin ; 0 : pas d'écran tactile)
export type Canvas = {
	compact: boolean,
	scale: number,
	width: number,
	height: number,
	left: number,
	top: number,
	touch: number,
	-- Largeur prise par les boutons de Roblox en haut à gauche
	corner: number,
}
export type Rect = { x: number, y: number, width: number, height: number }
-- Bande de texte : rectangle de pointe à pointe, et taille du texte
export type Band = { x: number, y: number, width: number, height: number, size: number }
-- Forme d'un joueur : coin haut gauche, côté, contour, épaisseur du volume
export type Shape = { x: number, y: number, size: number, outline: number, depth: number }
-- Personnage : milieu et bas de son dessin, points par stud, décalage de son ombre
export type Figure = { x: number, y: number, stud: number, shadow: number }
export type Text = { x: number, y: number, size: number }

local MenuLayout = {
	-- Côté minimal d'un bouton au doigt, en points de l'écran
	TOUCH_SIZE = 44,
	-- Bouton « Retour » de l'écran des commandes
	BACK = "Back",
	-- Boutons de Roblox, en haut à gauche de la zone sûre (points de l'écran) : rien d'utile dessous. Largeur tant qu'elle n'est pas mesurée :
	-- menu, discussion et micro
	ROBLOX_BUTTONS = { width = 215, height = 56 },
}

-- Largeur moyenne d'une lettre, en part de la taille d'une maquette
local LETTER_WIDTH = 0.56
local DISPLAY_LETTER_WIDTH = 0.6

-- Cette méthode permet de choisir la forme et l'échelle des écrans lorsque la fenêtre change. `safe` : place hors encoches ; `corner` : largeur des
-- boutons de Roblox (points de l'écran).
function MenuLayout.canvas(safe: Rect, touch: boolean, corner: number?): Canvas
	local compact = math.min(safe.width, safe.height) < HudConfig.COMPACT_BELOW
	local width, height = if compact then 705 else 1920, if compact then 338 else 1080
	local scale = math.max(math.min(safe.width / width, safe.height / height), 0.05)
	return {
		compact = compact,
		scale = scale,
		width = safe.width / scale,
		height = safe.height / scale,
		left = safe.x,
		top = safe.y,
		touch = if touch then MenuLayout.TOUCH_SIZE / scale else 0,
		corner = (corner or MenuLayout.ROBLOX_BUTTONS.width) / scale,
	}
end

-- Cette méthode permet de réduire un texte lorsqu'il ne tient pas dans `room` points.
local function fitted(text: string, size: number, room: number, letter: number?): number
	return math.min(size, room / (math.max(utf8.len(text) or 1, 1) * (letter or LETTER_WIDTH)))
end

-- Cette méthode permet de donner la largeur d'une bande lorsqu'elle entoure son texte.
local function around(text: string, size: number, height: number, padding: number): number
	return (utf8.len(text) or 0) * size * LETTER_WIDTH + 2 * lean(height) + 2 * padding
end

-- Cette méthode permet de donner le rectangle qui reçoit le doigt ou la souris lorsqu'une bande est un bouton : au moins le côté minimal,
-- centré sur elle.
local function hit(id: string, band: Rect, touch: number): FocusMap.Item
	local width, height = math.max(band.width, touch), math.max(band.height, touch)
	return {
		id = id,
		x = band.x + (band.width - width) / 2,
		y = band.y + (band.height - height) / 2,
		width = width,
		height = height,
	}
end

-- Bouton du menu : son identifiant, son texte, sa bande, et la petite ligne qui dit pourquoi il est éteint
export type Choice = { id: string, text: string, band: Band, selected: boolean, enabled: boolean, reason: number? }
export type Menu = {
	-- Bord droit du champ rouge et bord gauche du champ jaune, en haut de l'écran, et épaisseur des séparations
	left: number,
	right: number,
	line: number,
	shapes: { Shape },
	figures: { Figure },
	rays: { x: number, y: number, count: number, radius: number, width: number },
	-- Bord droit et bas du titre, taille
	title: Text,
	choices: { Choice },
	cursor: Rect,
	note: Band,
	hints: Text,
	items: { FocusMap.Item },
}

-- Cette méthode permet de placer le menu lorsqu'il s'affiche ou que la sélection change ; `trainable` : l'entraînement est ouvert.
function MenuLayout.menu(canvas: Canvas, selected: string?, trainable: boolean): Menu
	local compact = canvas.compact
	local extraX = canvas.width - (if compact then 705 else 1920)
	local down = (canvas.height - (if compact then 338 else 1080)) / 2
	local middle = extraX / 2
	-- Une ligne qui passe en (x, 0) du dessin passe en haut de l'écran un peu plus à droite
	local shift = lean(down)
	local slots = if compact then { 106, 200, 260 } else { 440, 660, 794 }
	local big, small = if compact then 58 else 128, if compact then 48 else 104
	local ids = { Ids.Combat, Ids.Training, Ids.Commands }
	local texts = { TEXTS.Combat, TEXTS.Training, TEXTS.Commands }
	local choices: { Choice }, items, cursor = {}, {}, nil :: Rect?
	for index, id in ids do
		local isSelected = id == selected
		local enabled = id ~= Ids.Training or trainable
		local height = if isSelected then big else small
		local first = index == 1
		-- Chaque bouton grandit autour de son milieu : rien ne bouge sous la souris
		local center = slots[index] + (if first then big else small) / 2
		local y = center - height / 2
		local corner = if compact then 392 - lean(y + height - 164) else 1296 - lean(y + height - 568)
		local width = if compact then (if isSelected then 300 else 276) else (if isSelected then 604 else 560)
		local size = if compact then (if isSelected then 36 else 27) else (if isSelected then 84 else 60)
		if id == Ids.Training then
			size = fitted(
				TEXTS.Training,
				size,
				width - 2.6 * lean(height) - (if compact then 24 else 56),
				DISPLAY_LETTER_WIDTH
			)
		end
		local band = { x = corner + extraX, y = y + down, width = width, height = height, size = size }
		choices[index] = {
			id = id,
			text = texts[index],
			band = band,
			selected = isSelected,
			enabled = enabled,
			reason = if enabled then nil elseif compact then 13 else 27,
		}
		items[index] = hit(id, band, canvas.touch)
		if isSelected then
			local side = if compact then 34 else 78
			cursor = {
				x = band.x + lean(height) / 2 - side * 0.7,
				y = band.y + (height - side) / 2,
				width = side * 0.8,
				height = side,
			}
		end
	end
	return {
		left = (if compact then 250 else 790) + middle + shift,
		right = (if compact then 430 else 1370) + extraX + shift,
		line = if compact then 9 else 26,
		shapes = if compact
			then {
				{ x = 8 + middle / 2, y = 96 + down, size = 160, outline = 4, depth = 10 },
				{ x = 204 + middle * 1.5, y = 110 + down, size = 150, outline = 4, depth = 10 },
			}
			else {
				{ x = 44 + middle / 2, y = 270 + down, size = 530, outline = 12, depth = 34 },
				{ x = 684 + middle * 1.5, y = 300 + down, size = 480, outline = 12, depth = 30 },
			},
		figures = if compact
			then {
				{ x = 100 + middle / 2, y = 320 + down, stud = 38.9, shadow = 6 },
				{ x = 294 + middle * 1.5, y = 318 + down, stud = 34.5, shadow = 4 },
			}
			else {
				{ x = 340 + middle / 2, y = 1016 + down, stud = 130.8, shadow = 16 },
				{ x = 976 + middle * 1.5, y = 1010 + down, stud = 115.6, shadow = 12 },
			},
		rays = if compact
			then { x = 285 + middle * 1.5, y = 150 + down, count = 34, radius = 95, width = 3 }
			else { x = 905 + middle * 1.5, y = 470 + down, count = 46, radius = 330, width = 7 },
		title = if compact
			then { x = canvas.width - 18, y = 14 + down, size = 41 }
			else { x = canvas.width - 56, y = 42 + down, size = 128 },
		choices = choices,
		cursor = cursor or { x = 0, y = 0, width = 0, height = 0 },
		note = if compact
			then { x = 396 + extraX, y = 168 + down, width = 230, height = 26, size = 17 }
			else { x = 1272 + extraX, y = 578 + down, width = 470, height = 56, size = 36 },
		hints = if compact
			then { x = 384 + extraX, y = 325 + down, size = 12 }
			else { x = 1130 + extraX, y = 1015 + down, size = 26 },
		items = items,
	}
end

-- Place d'un joueur dans la sélection : son champ (`left` : son bord gauche en haut de l'écran), sa forme, et ses bandes
export type PlaceLayout = {
	left: number,
	shape: Shape,
	figure: Figure,
	-- Nom du personnage, absent au téléphone
	title: Text?,
	name: Band?,
	status: Band?,
	level: Band?,
	remove: Band?,
	add: Band?,
	plus: Text?,
}
export type Cell = { id: string, character: string, band: Band, portrait: number }
export type Badge = { width: number, height: number, size: number, step: number, drop: number }
export type Selection = {
	-- Hauteur des champs, épaisseur des séparations, largeur d'une place
	top: number,
	line: number,
	column: number,
	places: { PlaceLayout },
	-- Bande des personnages, ses cases vides, puis une case par personnage
	strip: Rect,
	empty: { Rect },
	cells: { Cell },
	-- Écart entre deux cases, et marque « J1 » d'une place sous la sienne
	pitch: number,
	badge: Badge,
	title: Text,
	play: Band,
	menu: Band,
	hints: Text?,
	items: { FocusMap.Item },
	-- Zones qui activent aussi un bouton : la figure d'un bot, la moitié gauche de son niveau
	extras: { FocusMap.Item },
}

-- Cette méthode permet de placer ce que contient une place de la sélection : `left`, bord gauche du champ en haut de l'écran.
local function layoutPlace(
	canvas: Canvas,
	place: SelectionPlaces.Place,
	left: number,
	column: number,
	top: number
): PlaceLayout
	local compact, touch = canvas.compact, canvas.touch
	local occupied = place.kind ~= Kinds.Free and place.kind ~= Kinds.Closed
	-- Un personnage dessiné est à plat : sa forme aussi, et il occupe toute la hauteur
	local character = CharacterRegistry.find(place.character)
	local ink = character ~= nil and character.drawings ~= nil
	local down = (top - (if compact then 236 else 770)) / 2
	-- Milieu du champ à mi-hauteur : la forme et le personnage y sont
	local middle = left + column / 2 - lean(top) / 2
	local result: PlaceLayout = {
		left = left,
		shape = if occupied
			then (if compact
				then { x = middle - 60, y = 50 + down, size = 118, outline = 3.5, depth = if ink then 0 else 8 }
				else { x = middle - 210, y = 95 + down, size = 418, outline = 11, depth = if ink then 0 else 26 })
			else (if compact
				then { x = middle - 38, y = 58 + down, size = 84, outline = 4, depth = 0 }
				else {
					x = left + column / 2 - lean(300 + down) - 140,
					y = 170 + down,
					size = 280,
					outline = 9,
					depth = 0,
				}),
		figure = if compact
			then { x = middle, y = (if ink then 236 else 244) + down, stud = if ink then 38.3 else 33.5, shadow = 5 }
			else {
				x = middle + 14,
				y = (if ink then 772 else 740) + down,
				stud = if ink then 136.5 else 107.3,
				shadow = 14,
			},
	}
	local center = result.shape.x + result.shape.size / 2
	if place.kind == Kinds.Free or place.kind == Kinds.Closed then
		local isTriangle = place.seat == 3
		result.plus = {
			x = center,
			y = result.shape.y + result.shape.size * (if isTriangle then 0.64 else 0.5),
			size = if compact then 58 else 190,
		}
		local width, height = if compact then 136 else 364, math.max(if compact then 44 else 60, touch)
		local y = (if compact then 168 else 540) + down
		local at = left + column / 2 - lean(y + height / 2)
		local size = if compact then 22 else 36
		result.add = { x = at - width / 2, y = y, width = width, height = height, size = size }
		return result
	end
	local barHeight = if compact then 24 else 58
	local low = if compact then 44 else math.max(58, touch)
	local between = if compact then 2 else 14
	local barY =
		math.min((if compact then 164 else 618) + down, top - low - between - barHeight - (if compact then 2 else 8))
	local lowY = barY + barHeight + between
	-- Cette méthode permet de donner le bord gauche d'une bande lorsqu'on la pose : elle suit le biais du champ (`bottom` : son bas).
	local function edge(bottom: number): number
		return math.max(left - lean(bottom) + (if compact then 5 else 34), if compact then 8 else 20)
	end
	local barX = edge(barY + barHeight)
	local barWidth = if compact then 146 else 400
	result.name = { x = barX, y = barY, width = barWidth, height = barHeight, size = if compact then 16 else 36 }
	if not compact then
		result.title = { x = barX + 40, y = barY - 6, size = fitted(place.character or "", 116, column - 70, 0.55) }
	end
	local lowX = edge(lowY + low)
	if place.bot then
		local side = math.max(if compact then 44 else 58, touch) + lean(low)
		local size = if compact then 15 else 34
		local levelWidth = if compact then 116 else 292
		if place.level then
			result.level = { x = lowX, y = lowY, width = levelWidth, height = low, size = size }
		end
		local removeX = if place.level then lowX + levelWidth - lean(low) + (if compact then 3 else 8) else lowX
		result.remove = { x = removeX, y = lowY, width = side, height = low, size = if compact then 24 else 44 }
	elseif place.status then
		local room = column - 2 * lean(low) - (if compact then 16 else 40)
		local size = fitted(place.status, if compact then 18 else 34, room)
		local width = around(place.status, size, low, if compact then 6 else 14)
		result.status = { x = lowX, y = lowY, width = width, height = low, size = size }
	end
	return result
end

-- Cette méthode permet de placer la sélection lorsqu'elle s'affiche ou que ses places changent. `characters` : ceux du registre.
function MenuLayout.selection(canvas: Canvas, places: { SelectionPlaces.Place }, characters: { string }): Selection
	local compact, touch = canvas.compact, canvas.touch
	local width, height = canvas.width, canvas.height
	local top = height - (if compact then 102 else 310)
	local slope = lean(top)
	local first = if compact then slope * 0.913 else slope * 0.8
	local column = (width - (if compact then 24 else 130) + slope - first) / #places
	local items: { FocusMap.Item }, extras: { FocusMap.Item } = {}, {}
	local placed = {}
	for index, place in places do
		local layout = layoutPlace(canvas, place, first + (index - 1) * column, column, top)
		placed[index] = layout
		local bot, name = place.bot, layout.name
		if layout.add and place.kind == Kinds.Free then
			local id = Prefixes.Add .. index
			table.insert(items, hit(id, layout.add, touch))
			-- La forme vide s'active aussi
			local shape = layout.shape
			local reach = { x = shape.x, y = shape.y, width = shape.size, height = layout.add.y - shape.y }
			table.insert(extras, hit(id, reach, 0))
		elseif bot and name then
			local id = Prefixes.Character .. bot
			local above = layout.shape.y
			table.insert(items, hit(id, name, 0))
			table.insert(
				extras,
				{ id = id, x = name.x, y = above, width = name.width, height = name.y + name.height - above }
			)
			local level = layout.level
			if level then
				table.insert(items, hit(Prefixes.Level .. bot, level, touch))
				local half = hit(Prefixes.EasierLevel .. bot, level, touch)
				half.width *= 0.4
				table.insert(extras, half)
			end
			if layout.remove then
				local remove = hit(Prefixes.Remove .. bot, layout.remove, touch)
				remove.undoes = true
				table.insert(items, remove)
			end
		end
	end

	-- Personnages, en bas : la bande va jusqu'aux boutons
	local playWidth, playHeight = if compact then 120 else 290, if compact then 60 else 112
	local menuWidth = if compact then 104 else 220
	local play: Band = {
		x = width - (if compact then 127 else 320),
		y = top + (if compact then 22 else 60),
		width = playWidth,
		height = playHeight,
		size = if compact then 26 else 62,
	}
	local menu: Band = if compact
		then {
			x = play.x - menuWidth + lean(playHeight) - 14,
			y = play.y,
			width = menuWidth,
			height = playHeight,
			size = 21,
		}
		else {
			x = play.x - lean(playHeight + 18),
			y = play.y + playHeight + 18,
			width = menuWidth,
			height = math.max(72, touch),
			size = 38,
		}
	local strip: Rect = if compact
		then { x = 12, y = top + 14, width = menu.x - 12, height = 76 }
		else { x = 70, y = top + 36, width = play.x - 100, height = 150 }
	local cellWidth, cellHeight = if compact then 70 else 172, if compact then 68 else 160
	local start, room = strip.x + (if compact then 18 else 34), strip.width - (if compact then 40 else 90)
	local pitch = math.min(if compact then 48 else 124, (room - lean(cellHeight)) / #characters)
	local cells = {}
	for index, id in characters do
		local band = {
			x = start + (index - 1) * pitch,
			y = top + (if compact then 14 else 26),
			width = math.min(cellWidth, pitch + lean(cellHeight)),
			height = cellHeight,
			size = 0,
		}
		cells[index] = {
			id = Prefixes.Pick .. id,
			character = id,
			band = band,
			portrait = math.min(if compact then 44 else 106, pitch * 0.9),
		}
		-- Deux cases voisines se recouvrent aux pointes : chacune reçoit sa largeur au milieu
		table.insert(items, {
			id = Prefixes.Pick .. id,
			x = band.x + band.width / 2 - pitch / 2,
			y = band.y,
			width = pitch,
			height = cellHeight,
		})
	end
	table.insert(items, hit(Ids.Play, play, touch))
	local leave = hit(Ids.Menu, menu, touch)
	leave.guarded = true
	table.insert(items, leave)

	local empty = {}
	local emptyWidth, emptyHeight = if compact then 52 else 150, if compact then 52 else 118
	local x = start + #characters * pitch - (if compact then 1 else 5)
	while x + emptyWidth <= strip.x + strip.width - (if compact then 6 else 14) do
		table.insert(
			empty,
			{ x = x, y = strip.y + (if compact then 12 else 16), width = emptyWidth, height = emptyHeight }
		)
		x += if compact then 42.5 else 117.5
	end

	return {
		top = top,
		line = if compact then 7 else 18,
		column = column,
		places = placed,
		strip = strip,
		empty = empty,
		cells = cells,
		pitch = pitch,
		badge = if compact
			then { width = 32, height = 18, size = 12.5, step = 26, drop = 7 }
			else { width = 74, height = 40, size = 26, step = 62, drop = 14 },
		title = if compact then { x = width - 14, y = 16, size = 25 } else { x = width - 44, y = 26, size = 60 },
		play = play,
		menu = menu,
		hints = if compact then nil else { x = 150, y = top + 268, size = 26 },
		items = items,
		extras = extras,
	}
end

-- Cette méthode permet de donner la taille des marques sous un personnage lorsque `count` places l'ont choisi : elles restent sous sa case.
function MenuLayout.badge(layout: Selection, count: number): Badge
	local badge = layout.badge
	local step = math.min(badge.step, (layout.pitch - (if badge.width > 50 then 6 else 2)) / math.max(count, 1))
	local width = math.min(badge.width, step + lean(badge.height))
	return {
		width = width,
		height = badge.height,
		size = math.min(badge.size, (width - lean(badge.height)) * 0.75),
		step = step,
		drop = badge.drop,
	}
end

export type Commands = {
	-- Bord droit du champ rouge en haut de l'écran, épaisseur de la séparation
	left: number,
	line: number,
	-- Titre : coin haut gauche
	title: Text,
	figure: Figure?,
	headers: { Band },
	-- Bande du nom de chaque commande, et taille de ses touches
	rows: { Band },
	columns: { number },
	key: { size: number, text: number, gap: number },
	-- Trait sous chaque ligne : début et fin
	rule: { from: number, to: number },
	note: Text,
	back: Band,
	items: { FocusMap.Item },
}

-- Cette méthode permet de placer l'écran des commandes lorsqu'il s'affiche ; `count` : lignes.
function MenuLayout.commands(canvas: Canvas, count: number): Commands
	local compact = canvas.compact
	local extraX = canvas.width - (if compact then 705 else 1920)
	local down = (canvas.height - (if compact then 338 else 1080)) / 2
	local pitch = if compact then 23.5 else 72
	local rowHeight = if compact then 20 else 54
	local firstY = (if compact then 58 else 178) + down
	local rows = {}
	for index = 1, count do
		local offset = (index - 1) * pitch
		rows[index] = {
			x = (if compact then 122 else 300) - lean(offset) * 0.62,
			y = firstY + offset,
			width = if compact then 148 else 370,
			height = rowHeight,
			size = if compact then 14 else 36,
		}
	end
	local columns = if compact then { 300, 492 + extraX / 2 } else { 742, 1262 + extraX / 2 }
	local headerY = firstY - (if compact then 25 else 82)
	-- Jamais sous les boutons de Roblox, qui ne changent pas de taille avec l'écran
	local titleX = math.max(if compact then 0 else 146, canvas.corner + 10)
	-- Au téléphone, le titre déborde sur le jaune, jusqu'à « Retour »
	local titleRoom = (if compact then canvas.width - 130 else 622 + lean(down)) - titleX
	local titleSize = fitted(TEXTS.Commands, if compact then 25 else 84, titleRoom, 0.63)
	local backHeight = math.max(if compact then 40 else 58, canvas.touch)
	local back: Band = {
		x = canvas.width - (if compact then 118 else 300),
		y = if compact then 4 else canvas.height - backHeight - 30,
		width = if compact then 112 else 270,
		height = backHeight,
		size = if compact then 17 else 32,
	}
	return {
		left = (if compact then 300 else 640) + lean(down),
		line = if compact then 9 else 26,
		title = { x = titleX, y = (if compact then 2 else 34 + down), size = titleSize },
		figure = if compact then nil else { x = 146, y = 506 + down, stud = 53.7, shadow = 7 },
		headers = {
			{
				x = columns[1],
				y = headerY,
				width = if compact then 116 else 440,
				height = if compact then 20 else 64,
				size = if compact then 15 else 48,
			},
			{
				x = columns[2],
				y = headerY,
				width = if compact then 88 else 560,
				height = if compact then 20 else 64,
				size = if compact then 15 else 48,
			},
		},
		rows = rows,
		columns = columns,
		key = if compact then { size = 18, text = 11, gap = 4 } else { size = 48, text = 25, gap = 9 },
		rule = { from = if compact then 272 else 660, to = canvas.width - (if compact then 8 else 40) },
		note = { x = columns[1], y = canvas.height - (if compact then 12 else 58), size = if compact then 11 else 26 },
		back = back,
		items = { hit(MenuLayout.BACK, back, canvas.touch) },
	}
end

-- Cette méthode permet de donner les personnages proposés lorsque la sélection s'affiche : tous ceux du registre.
function MenuLayout.characters(): { string }
	return CharacterRegistry.ids()
end

return MenuLayout
