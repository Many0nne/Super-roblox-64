-- Sélection du personnage et des bots (issue #161) : un champ par place, le personnage de chacun, et tous ceux du registre en bas. S'ouvre
-- depuis le menu, ou en pleine partie. Contenu : Shared.Menus.SelectionPlaces ; mise en page : Shared.Menus.MenuLayout. Voir
-- docs/interface.md, « Menus ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BotConfig = require(Shared.Bots.BotConfig)
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local MenuConfig = require(Shared.Menus.MenuConfig)
local MenuFlow = require(Shared.Menus.MenuFlow)
local MenuLayout = require(Shared.Menus.MenuLayout)
local SelectionPlaces = require(Shared.Menus.SelectionPlaces)
local ShapeGeometry = require(Shared.ShapeGeometry)

local Figures = require(script.Parent.Figures)
local InterfaceKit = require(script.Parent.Parent.InterfaceKit)
local InterfaceShapes = require(script.Parent.Parent.InterfaceShapes)
local MenuKit = require(script.Parent.MenuKit)
local ScreenTypes = require(script.Parent.ScreenTypes)

local SelectScreen = {}

local TEXTS, Kinds, Prefixes = MenuConfig.TEXTS, SelectionPlaces.Kinds, SelectionPlaces.Prefixes
local Ids = MenuFlow.Ids
local LAYERS =
	{ Fields = 1, Lines = 2, Shapes = 3, Figures = 4, Strip = 5, Names = 6, Bands = 7, Title = 8, Cells = 9, Hits = 10 }
local OUTSIDE = 400
local RAYS_SEED = 31
-- Texte éteint d'une place où aucun bot ne peut venir
local CLOSED_SHADE = 0.45

-- Dessin d'une place : ce qui la décrit (inchangé, elle n'est pas refaite), et ses éléments
type Drawn = { key: string, parts: { Instance } }

-- Cette méthode permet de savoir si un personnage est dessiné à l'encre lorsqu'on choisit son fond et son nom.
local function isInk(character: CharacterTypes.Character?): boolean
	return character ~= nil and character.drawings ~= nil
end

-- Cette méthode permet de dire où en est une place lorsqu'on cherche si elle doit être redessinée.
local function keyOf(place: SelectionPlaces.Place): string
	return string.format("%s|%s", place.kind, place.character or "")
end

-- Cette méthode permet d'ouvrir la sélection lorsque le joueur la demande, au menu ou en jeu.
function SelectScreen.open(
	root: Frame,
	canvas: ScreenTypes.Canvas,
	handlers: ScreenTypes.Handlers,
	first: ScreenTypes.View
): ScreenTypes.Screen
	local compact, width, height = canvas.compact, canvas.width, canvas.height
	local characters = MenuLayout.characters()
	local layers: { [string]: Frame } = {}
	for name, order in LAYERS do
		layers[name] = MenuKit.layer(root, order, name)
	end
	local view = first
	local places = SelectionPlaces.places(view.scene)
	local layout = MenuLayout.selection(canvas, places, characters)
	local drawn: { Drawn } = {}
	local opened = false

	-- Fond du bas, et séparations
	local strip = MenuKit.layer(layers.Strip, 1)
	for index, color in { MenuKit.INK, MenuKit.YELLOW } do
		local line = if index == 1 then 0 elseif compact then 4 else 12
		local frame = InterfaceShapes.holder(
			strip,
			-OUTSIDE,
			layout.top + line,
			width + 2 * OUTSIDE,
			height - layout.top + OUTSIDE
		)
		frame.BackgroundTransparency = 0
		frame.BackgroundColor3 = color
		frame.ZIndex = index
	end
	local rack = MenuKit.layer(strip, 3)
	InterfaceShapes.band(rack, layout.strip.x, layout.strip.y, layout.strip.width, layout.strip.height, MenuKit.INK)
	for _, cell in layout.empty do
		local edge = if compact then 3 else 7
		InterfaceShapes.band(
			rack,
			cell.x,
			cell.y,
			cell.width,
			cell.height,
			InterfaceShapes.color(MenuConfig.EMPTY_EDGE)
		).frame.ZIndex =
			2
		InterfaceShapes.band(
			rack,
			cell.x + edge,
			cell.y + edge * 0.86,
			cell.width - 2 * edge,
			cell.height - 1.7 * edge,
			InterfaceShapes.color(MenuConfig.EMPTY_CELL)
		).frame.ZIndex =
			3
	end
	MenuKit.enter(strip, 0, height - layout.top, 0, MenuConfig.Motion.FIELD_TIME, Enum.EasingStyle.Quint)
	for index = 2, #layout.places do
		local left = layout.places[index].left
		local line =
			MenuKit.field(layers.Lines, left - layout.line / 2, left + layout.line / 2, layout.top, MenuKit.INK, 1)
		MenuKit.enterField(line, layout.top, if index % 2 == 0 then 1 else -1)
	end
	local title = MenuKit.layer(layers.Title, 1)
	MenuKit.title(title, {
		text = TEXTS.Choose,
		size = layout.title.size,
		x = layout.title.x,
		y = layout.title.y + layout.title.size * 0.5,
		color = MenuKit.WHITE,
		align = Enum.TextXAlignment.Right,
	}, false)
	MenuKit.enterBand(title, height, 1, 1)

	-- Cette méthode permet de dessiner le champ, la forme et le personnage d'une place lorsque son occupant change.
	local function drawPlace(index: number, place: SelectionPlaces.Place)
		local old = drawn[index]
		local key = keyOf(place)
		if old and old.key == key then
			return
		end
		for _, part in if old then old.parts else {} do
			part:Destroy()
		end
		local parts: { Instance } = {}
		drawn[index] = { key = key, parts = parts }
		local spot = layout.places[index]
		local color = MenuKit.seatColor(place.seat)
		local character = CharacterRegistry.find(place.character)
		local ink = isInk(character)
		local right = spot.left + layout.column
		local field = MenuKit.layer(layers.Fields, index)
		table.insert(parts, field)
		local shade = if character then MenuConfig.SEAT_SHADE else MenuConfig.FREE_SHADE
		MenuKit.field(
			field,
			if index == 1 then -OUTSIDE else spot.left,
			if index == #layout.places then width + ShapeGeometry.lean(layout.top) + OUTSIDE else right,
			layout.top,
			if ink then MenuKit.WHITE else MenuKit.shade(color, shade),
			1
		)
		if ink then
			local shape = spot.shape
			local origin = {
				x = shape.x + shape.size / 2,
				y = shape.y + shape.size / 2,
				count = if compact then 32 else 40,
				radius = shape.size * 0.62,
				width = if compact then 2.5 else 6,
			}
			local from = if index == 1 then spot.left - ShapeGeometry.lean(layout.top) else spot.left
			local rays = ShapeGeometry.rays(origin, from, right, layout.top, RAYS_SEED + index)
			InterfaceShapes.pieces(field, rays, MenuKit.INK).frame.ZIndex = 2
		end
		if not opened then
			MenuKit.enterField(field, layout.top, if index % 2 == 0 then 1 else -1)
		end
		if not character then
			-- Place libre : sa forme vide
			local shape = spot.shape
			local frame = InterfaceShapes.holder(layers.Shapes, shape.x, shape.y, 0, 0)
			local edge = if place.kind == Kinds.Free then color else MenuKit.shade(color, CLOSED_SHADE)
			local name = MenuKit.seatShape(place.seat)
			InterfaceShapes.emblem(frame, name, 0, 0, shape.size, edge, shape.outline)
			local inside =
				InterfaceShapes.emblem(frame, name, 0, 0, shape.size, MenuKit.shade(color, shade), -shape.outline)
			inside.frame.ZIndex = 2
			table.insert(parts, frame)
			return
		end
		local solid = MenuKit.solid(layers.Shapes, place.seat, spot.shape, MenuConfig.SEAT_DEPTH, index)
		-- Au premier affichage, chacun son tour ; ensuite, le nouveau venu arrive aussitôt
		local side, entering = if index <= 2 then -1 else 1, not opened
		local figure = Figures.create(layers.Figures, character, false, color, spot.figure, function(holder, waited)
			if entering then
				MenuKit.enterFigure(holder, height, index, side, waited)
			else
				MenuKit.enter(holder, -0.12 * height, 0, 0, MenuConfig.Motion.FIGURE_TIME, Enum.EasingStyle.Back)
			end
		end)
		figure.ZIndex = index
		table.insert(parts, solid)
		table.insert(parts, figure)
		if entering then
			MenuKit.enterFigure(solid, height, index, side)
		end
		if spot.title then
			local names = MenuKit.layer(layers.Names, index)
			local dark = if ink then nil else MenuKit.shade(color, MenuConfig.NAME_DEPTH)
			MenuKit.fighterName(names, string.upper(character.id), spot.title.x, spot.title.y, spot.title.size, dark, 1)
			table.insert(parts, names)
		end
	end

	-- Cette méthode permet de peindre un bouton lorsqu'il est dessiné : blanc cerné de rouge s'il est sélectionné.
	local function paint(band: MenuKit.Band, id: string, background: Color3, color: Color3, edge: Color3)
		if view.showFocus and view.focus == id then
			band.paint(MenuKit.WHITE, MenuKit.INK, MenuKit.RED)
			band.outline.frame.Visible = true
			band.frame.ZIndex += 10
		else
			band.paint(background, color, edge)
		end
	end

	-- Cette méthode permet de dessiner les bandes d'une place lorsque son état ou la sélection change.
	local function drawBands(index: number, place: SelectionPlaces.Place)
		local spot = layout.places[index]
		local parent = layers.Bands
		local color = MenuKit.seatColor(place.seat)
		local focusEdge = if compact then 3 else 6
		local add, name, status = spot.add, spot.name, spot.status
		if add then
			local free = place.kind == Kinds.Free
			if spot.plus and free then
				MenuKit.text(parent, {
					text = "+",
					size = spot.plus.size,
					x = spot.plus.x,
					y = spot.plus.y,
					color = MenuKit.WHITE,
					display = true,
					align = Enum.TextXAlignment.Center,
				})
			end
			local text = if free
				then (if compact then TEXTS.AddBotShort else TEXTS.AddBot)
				else (if compact then TEXTS.BotsAloneShort else TEXTS.BotsAlone)
			local place2 = table.clone(add)
			if not free then
				place2.size *= if compact then 0.68 else 0.72
			end
			local band = MenuKit.band(parent, place2, text, { outline = focusEdge, padding = 0, center = true })
			if free then
				band.outline.frame.Visible = false
				paint(band, Prefixes.Add .. index, color, MenuKit.INK, MenuKit.INK)
			else
				band.paint(MenuKit.INK, MenuKit.MUTED, MenuKit.INK)
			end
			return
		end
		local bot = place.bot
		if name then
			local text = string.format("J%d  %s", place.seat, place.name or "")
			local band = MenuKit.band(
				parent,
				name,
				text,
				{ outline = if compact then 2.5 else 6, padding = if compact then 4 else 12 }
			)
			paint(band, Prefixes.Character .. (bot or ""), color, MenuKit.INK, MenuKit.INK)
			if bot then
				local size = name.height * 0.42
				local slant = ShapeGeometry.lean(name.height)
				MenuKit.arrow(band.frame, name.width - slant - size * 0.6, name.height / 2, size, 0, MenuKit.INK, 4);
				(band.label :: TextLabel).Size -= UDim2.fromOffset(size, 0)
			end
		end
		if status and place.status then
			local band =
				MenuKit.band(parent, status, place.status, { outline = 0, padding = if compact then 6 else 14 })
			local waits = place.status ~= TEXTS.Ready and place.status ~= TEXTS.Fighting
			band.paint(MenuKit.INK, if waits then MenuKit.YELLOW else MenuKit.WHITE, MenuKit.INK)
		end
		local level = spot.level
		if level and place.level and bot then
			local text = string.upper(BotConfig.LABELS[place.level])
			local band = MenuKit.band(parent, level, text, { outline = focusEdge, padding = 0, center = true })
			band.outline.frame.Visible = false
			paint(band, Prefixes.Level .. bot, MenuKit.INK, MenuKit.WHITE, MenuKit.INK)
			local slant, size = ShapeGeometry.lean(level.height), if compact then 13 else 26
			local tint = if view.showFocus and view.focus == Prefixes.Level .. bot then MenuKit.RED else MenuKit.YELLOW
			MenuKit.arrow(band.frame, slant + size * 0.7, level.height / 2, size, 180, tint, 4)
			MenuKit.arrow(band.frame, level.width - slant - size * 0.7, level.height / 2, size, 0, tint, 4)
		end
		if spot.remove and bot then
			local band = MenuKit.band(parent, spot.remove, "×", { outline = focusEdge, padding = 0, center = true })
			band.outline.frame.Visible = false
			paint(band, Prefixes.Remove .. bot, MenuKit.INK, MenuKit.WHITE, MenuKit.INK)
		end
	end

	-- Cette méthode permet de dessiner les personnages proposés lorsque leurs joueurs ou la sélection changent : la case du joueur local est à sa
	-- couleur, et chaque place marque la sienne.
	local function drawCells()
		local chosen = SelectionPlaces.chosen(view.scene.me)
		for index, cell in layout.cells do
			local mine = cell.character == chosen
			local focused = view.showFocus and view.focus == cell.id
			local place = cell.band
			local holder =
				MenuKit.layer(layers.Cells, if focused then 60 elseif mine then 50 else 40 - index, cell.character)
			local edge = if focused then MenuKit.RED elseif mine then MenuKit.WHITE else MenuKit.INK
			local color = MenuKit.seatColor(view.seat)
			InterfaceShapes.band(holder, place.x, place.y, place.width, place.height, edge, if compact then 4 else 8)
			InterfaceShapes.band(
				holder,
				place.x,
				place.y,
				place.width,
				place.height,
				if mine then color else MenuKit.WHITE
			).frame.ZIndex =
				2
			local character = CharacterRegistry.find(cell.character) :: CharacterTypes.Character
			local portrait, playerParts = InterfaceKit.portrait(holder, character)
			portrait.BackgroundTransparency = 1
			portrait.ZIndex = 3
			portrait.Size = UDim2.fromOffset(cell.portrait, cell.portrait)
			portrait.Position = UDim2.fromOffset(place.x + place.width / 2, place.y + place.height * 0.52)
			-- Les marques des places qui l'ont choisi
			local wearers = 0
			for _, other in places do
				wearers += if other.character == cell.character then 1 else 0
			end
			local badge, count = MenuLayout.badge(layout, wearers), 0
			for _, other in places do
				if other.character == cell.character then
					local spot = {
						x = place.x + (if compact then 4 else 18) + count * badge.step,
						y = place.y + place.height - badge.drop,
						width = badge.width,
						height = badge.height,
						size = badge.size,
					}
					count += 1
					local band = MenuKit.band(holder, spot, "J" .. other.seat, {
						outline = if compact then 2 else 5,
						padding = 0,
						center = true,
						layer = 3 + count,
					})
					band.paint(MenuKit.seatColor(other.seat), MenuKit.INK, MenuKit.INK)
				end
			end
			-- La couleur de ses vêtements : celle de qui l'a choisi
			local wearer = if mine then color else MenuKit.MUTED
			for _, other in places do
				if not mine and other.character == cell.character then
					wearer = MenuKit.seatColor(other.seat)
				end
			end
			for _, part in playerParts do
				part.BackgroundColor3 = if mine then MenuKit.shade(wearer, 0.25) else wearer
			end
		end
	end

	-- Cette méthode permet de tout mettre à jour lorsque l'état ou la sélection change : seules les places dont l'occupant change refont leur
	-- personnage.
	local function draw()
		places = SelectionPlaces.places(view.scene)
		layout = MenuLayout.selection(canvas, places, characters)
		layers.Bands:ClearAllChildren()
		layers.Cells:ClearAllChildren()
		for index, place in places do
			drawPlace(index, place)
			drawBands(index, place)
		end
		drawCells()
		local focusEdge = if compact then 4 else 8
		local play = MenuKit.band(layers.Cells, layout.play, TEXTS.Play, {
			display = true,
			outline = focusEdge,
			padding = 0,
			center = true,
			layer = 70,
		})
		paint(play, Ids.Play, MenuKit.INK, MenuKit.WHITE, MenuKit.INK)
		local menu = MenuKit.band(layers.Cells, layout.menu, TEXTS.Menu, {
			display = true,
			outline = focusEdge,
			padding = 0,
			center = true,
			layer = 65,
		})
		menu.outline.frame.Visible = false
		paint(menu, Ids.Menu, MenuKit.SECONDARY, MenuKit.WHITE, MenuKit.SECONDARY)
		if not opened then
			for _, layer in { layers.Bands, layers.Cells } do
				for index, child in layer:GetChildren() do
					MenuKit.enterBand(child :: GuiObject, height, math.min(index, 8), -1)
				end
			end
		end
		opened = true
	end

	-- Cette méthode permet de refaire les zones et les rappels lorsque les boutons ou l'appareil changent.
	local function wire()
		layers.Hits:ClearAllChildren()
		-- Les zones de plus sous les boutons, sauf la moitié d'un niveau
		for _, item in layout.extras do
			local isHalf = string.sub(item.id, 1, #Prefixes.EasierLevel) == Prefixes.EasierLevel
			MenuKit.hit(
				layers.Hits,
				item,
				if isHalf then 3 else 1,
				handlers.activate,
				if isHalf then nil else handlers.focus
			)
		end
		for _, item in layout.items do
			MenuKit.hit(layers.Hits, item, 2, handlers.activate, handlers.focus)
		end
		if layout.hints then
			local hints = {
				{
					text = TEXTS.Confirm,
					key = MenuConfig.KEYS.Confirm[1],
					pad = MenuConfig.BUTTONS.Confirm[1],
					id = Ids.Play,
				},
				{
					text = TEXTS.Back,
					key = MenuConfig.KEYS.Back[1],
					pad = MenuConfig.BUTTONS.Back[1],
					id = MenuLayout.BACK,
				},
			}
			local holder = MenuKit.layer(layers.Hits, 1)
			for index, item in MenuKit.hints(holder, layout.hints, hints, view.device) do
				if index == 2 then
					MenuKit.hit(layers.Hits, item, 2, handlers.activate)
				end
			end
		end
	end
	draw()
	wire()

	-- Cette méthode permet de résumer les boutons lorsqu'on cherche s'il faut refaire les zones.
	local function signature(): string
		local ids = {}
		for _, item in layout.items do
			table.insert(ids, item.id)
		end
		return table.concat(ids, ",") .. view.device
	end
	local wired = signature()

	return {
		items = function()
			return layout.items
		end,
		update = function(following)
			view = following
			draw()
			local now = signature()
			if now ~= wired then
				wired = now
				wire()
			end
		end,
	}
end

return SelectScreen
