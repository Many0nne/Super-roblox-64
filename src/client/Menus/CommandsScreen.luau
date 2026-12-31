-- Écran des commandes (issue #161) : une ligne par action, ses touches au clavier et ses boutons à la manette (Shared.Menus.CommandSheet).
-- Mise en page : Shared.Menus.MenuLayout. Voir docs/interface.md, « Menus ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CommandSheet = require(Shared.Menus.CommandSheet)
local MenuConfig = require(Shared.Menus.MenuConfig)
local MenuLayout = require(Shared.Menus.MenuLayout)
local ShapeGeometry = require(Shared.ShapeGeometry)

local Figures = require(script.Parent.Figures)
local InterfaceShapes = require(script.Parent.Parent.InterfaceShapes)
local MenuKit = require(script.Parent.MenuKit)
local ScreenTypes = require(script.Parent.ScreenTypes)

local CommandsScreen = {}

local TEXTS = MenuConfig.TEXTS
local OUTSIDE = 400
local RULE_TRANSPARENCY = 0.78

-- Cette méthode permet d'écrire les touches d'une action à la suite lorsqu'une ligne est assemblée.
local function drawParts(
	parent: Instance,
	parts: { CommandSheet.Part },
	x: number,
	y: number,
	key: { size: number, text: number, gap: number }
)
	for _, part in parts do
		if part.kind == CommandSheet.Kinds.Text then
			MenuKit.text(parent, { text = part.text, size = key.text, x = x, y = y, color = MenuKit.NOTE, layer = 3 })
			x += (utf8.len(part.text) or 0) * key.text * 0.45 + key.gap
		else
			x += MenuKit.keyCap(parent, part, x, y, key.size, key.text) + key.gap
		end
	end
end

-- Cette méthode permet d'ouvrir l'écran des commandes lorsque le joueur le demande au menu.
function CommandsScreen.open(
	root: Frame,
	canvas: ScreenTypes.Canvas,
	handlers: ScreenTypes.Handlers,
	first: ScreenTypes.View
): ScreenTypes.Screen
	local width, height, compact = canvas.width, canvas.height, canvas.compact
	local rows = CommandSheet.rows()
	local layout = MenuLayout.commands(canvas, #rows)

	local yellow = MenuKit.layer(root, 1)
	MenuKit.field(yellow, -OUTSIDE, width + ShapeGeometry.lean(height) + OUTSIDE, height, MenuKit.YELLOW, 1)
	MenuKit.enterField(yellow, height, 1)
	local red = MenuKit.layer(root, 2)
	MenuKit.field(red, -OUTSIDE, layout.left, height, MenuKit.RED, 1)
	MenuKit.field(red, layout.left, layout.left + layout.line, height, MenuKit.INK, 2)
	MenuKit.enterField(red, height, -1)

	if layout.figure then
		local character = CharacterRegistry.find(MenuConfig.COVER.middle) :: CharacterTypes.Character
		local seat = if MenuConfig.COVER.seats[1] == first.seat
			then MenuConfig.COVER.seats[2]
			else MenuConfig.COVER.seats[1]
		local figures = MenuKit.layer(root, 3)
		Figures.create(figures, character, true, MenuKit.seatColor(seat), layout.figure, function(holder, waited)
			MenuKit.enterFigure(holder, height, 1, -1, waited)
		end)
	end
	local content = MenuKit.layer(root, 4)
	MenuKit.title(content, {
		text = TEXTS.Commands,
		size = layout.title.size,
		x = layout.title.x,
		y = layout.title.y + layout.title.size * 0.6,
		color = MenuKit.WHITE,
	}, not compact)
	for index, title in { TEXTS.Keyboard, TEXTS.Gamepad } do
		local band = MenuKit.band(content, layout.headers[index], title, {
			display = true,
			outline = 0,
			padding = if compact then 6 else 18,
		})
		band.paint(MenuKit.INK, MenuKit.WHITE, MenuKit.INK)
		MenuKit.enterBand(band.frame, height, index, 1)
	end
	for index, row in rows do
		local place = layout.rows[index]
		local middle = place.y + place.height / 2
		local rule = InterfaceShapes.holder(
			content,
			layout.rule.from,
			place.y + place.height + (if compact then 1 else 7),
			layout.rule.to - layout.rule.from,
			if compact then 1 else 3
		)
		rule.BackgroundColor3 = MenuKit.INK
		rule.BackgroundTransparency = RULE_TRANSPARENCY
		local band = MenuKit.band(content, place, row.title, {
			display = true,
			outline = if compact then 2.5 else 6,
			padding = if compact then 5 else 14,
			layer = 2,
		})
		band.paint(MenuKit.WHITE, MenuKit.INK, MenuKit.INK)
		MenuKit.enterBand(band.frame, height, index, -1)
		drawParts(content, row.keyboard, layout.columns[1], middle, layout.key)
		drawParts(content, row.gamepad, layout.columns[2], middle, layout.key)
	end
	MenuKit.text(content, {
		text = CommandSheet.alternates(),
		size = layout.note.size,
		x = layout.note.x,
		y = layout.note.y,
		color = MenuKit.NOTE,
	})

	local back = MenuKit.layer(root, 5)
	-- Cette méthode permet de dessiner « Retour » lorsque l'écran s'ouvre ou que le joueur change d'appareil : un bouton au doigt, sinon le
	-- rappel de sa touche.
	local function drawBack(view: ScreenTypes.View)
		back:ClearAllChildren()
		if view.device == "Touch" then
			local band =
				MenuKit.band(back, layout.back, TEXTS.Back, { display = true, outline = 0, padding = 0, center = true })
			band.paint(MenuKit.INK, MenuKit.WHITE, MenuKit.INK)
			MenuKit.hit(back, layout.items[1], 4, handlers.activate)
			return
		end
		local hint = {
			text = TEXTS.Back,
			key = MenuConfig.KEYS.Back[1],
			pad = MenuConfig.BUTTONS.Back[1],
			id = MenuLayout.BACK,
		}
		local size = if compact then 12 else 26
		-- Calé à droite : la touche du clavier est plus large que le bouton de la manette
		local span = size * (if view.device == "Gamepad" then 6.4 else 12)
		local place =
			{ x = width - span - (if compact then 8 else 30), y = layout.back.y + layout.back.height / 2, size = size }
		for _, item in MenuKit.hints(back, place, { hint }, view.device) do
			MenuKit.hit(back, item, 4, handlers.activate)
		end
	end
	drawBack(first)

	local device = first.device
	return {
		items = function()
			return layout.items
		end,
		update = function(view)
			if view.device ~= device then
				device = view.device
				drawBack(view)
			end
		end,
	}
end

return CommandsScreen
