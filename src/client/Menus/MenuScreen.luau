-- Menu à l'arrivée (issue #161) : le champ rouge du premier personnage, en volume, celui du second, à l'encre, puis les choix sur fond jaune.
-- Mise en page : Shared.Menus.MenuLayout. Voir docs/interface.md, « Menus ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local MenuConfig = require(Shared.Menus.MenuConfig)
local MenuFlow = require(Shared.Menus.MenuFlow)
local MenuLayout = require(Shared.Menus.MenuLayout)
local ShapeGeometry = require(Shared.ShapeGeometry)

local Figures = require(script.Parent.Figures)
local InterfaceShapes = require(script.Parent.Parent.InterfaceShapes)
local MenuKit = require(script.Parent.MenuKit)
local ScreenTypes = require(script.Parent.ScreenTypes)

local MenuScreen = {}

local TEXTS, COVER = MenuConfig.TEXTS, MenuConfig.COVER
local LAYERS = { Fields = 1, Shapes = 3, Figures = 4, Title = 5, Choices = 6, Hints = 7, Hits = 8 }
local RAYS_SEED = 77
-- Écran large de deux points au moins de plus que lui : un champ va jusqu'au bord
local OUTSIDE = 400

-- Cette méthode permet de dire combien de joueurs sont en jeu lorsque le menu s'affiche.
local function crowdText(count: number, seats: number): string
	if count == 0 then
		return "Personne en jeu"
	end
	return string.format("%d joueur%s sur %d en jeu", count, if count > 1 then "s" else "", seats)
end

-- Cette méthode permet de dessiner les champs du menu et leurs séparations lorsqu'il s'ouvre.
local function buildFields(root: Frame, canvas: ScreenTypes.Canvas, layout: MenuLayout.Menu)
	local width, height = canvas.width, canvas.height
	local fields = MenuKit.layer(root, LAYERS.Fields, "Fields")
	local red = MenuKit.layer(fields, 1)
	MenuKit.field(red, -OUTSIDE, layout.left, height, MenuKit.RED, 1)
	-- Pan sombre en bas du rouge : son bord monte vers la droite
	local slope = ShapeGeometry.lean(1)
	local rightX = layout.left - 0.52 * height * slope
	local edgeX, edgeY = rightX, -0.18 * height
	local length = math.sqrt(edgeX * edgeX + edgeY * edgeY)
	local depth = 2 * height
	InterfaceShapes.pieces(red, {
		{
			x = rightX / 2 - edgeY / length * depth / 2,
			y = 0.61 * height + edgeX / length * depth / 2,
			width = length * 1.6,
			height = depth,
			rotation = math.deg(math.atan2(edgeY, edgeX)),
		},
	}, MenuKit.DARK_RED).frame.ZIndex =
		2

	local white = MenuKit.layer(fields, 2)
	MenuKit.field(white, layout.left, layout.right, height, MenuKit.WHITE, 1)
	local rays = ShapeGeometry.rays(layout.rays, layout.left, layout.right, height, RAYS_SEED)
	InterfaceShapes.pieces(white, rays, MenuKit.INK).frame.ZIndex = 2
	MenuKit.field(white, layout.left, layout.left + layout.line, height, MenuKit.INK, 3)

	local yellow = MenuKit.layer(fields, 3)
	MenuKit.field(yellow, layout.right, width + ShapeGeometry.lean(height) + OUTSIDE, height, MenuKit.YELLOW, 1)
	MenuKit.field(yellow, layout.right - layout.line, layout.right, height, MenuKit.INK, 2)
	return { red, white, yellow }
end

-- Cette méthode permet d'ouvrir le menu lorsque le joueur arrive ou revient.
function MenuScreen.open(
	root: Frame,
	canvas: ScreenTypes.Canvas,
	handlers: ScreenTypes.Handlers,
	first: ScreenTypes.View
): ScreenTypes.Screen
	local height = canvas.height
	local layout = MenuLayout.menu(canvas, first.focus, first.trainable)
	for index, field in buildFields(root, canvas, layout) do
		MenuKit.enterField(field, height, if index == 2 then 1 else -1)
	end

	-- Le premier personnage à la place du joueur, le second à une autre
	local seats = { first.seat, if COVER.seats[1] == first.seat then COVER.seats[2] else COVER.seats[1] }
	local shapes, figures = MenuKit.layer(root, LAYERS.Shapes), MenuKit.layer(root, LAYERS.Figures)
	for index, id in { COVER.left, COVER.middle } do
		local shape = MenuKit.solid(shapes, seats[index], layout.shapes[index], MenuConfig.COVER_DEPTH, 2 - index + 1)
		MenuKit.enterFigure(shape, height, index, if index == 1 then -1 else 1)
		local character = CharacterRegistry.find(id) :: CharacterTypes.Character
		local color = MenuKit.seatColor(seats[index])
		local figure = Figures.create(figures, character, true, color, layout.figures[index], function(holder, waited)
			MenuKit.enterFigure(holder, height, index, if index == 1 then -1 else 1, waited)
		end)
		figure.ZIndex = 3 - index
	end

	local title = MenuKit.layer(root, LAYERS.Title)
	for index, line in MenuConfig.TITLE do
		MenuKit.title(title, {
			text = line,
			size = layout.title.size,
			-- Les lignes suivent la pente du titre
			x = layout.title.x + (index - 1) * layout.title.size * 0.06,
			y = layout.title.y + (index - 0.5) * layout.title.size * 0.92,
			color = if index == 1 then MenuKit.WHITE else MenuKit.RED,
			align = Enum.TextXAlignment.Right,
		})
	end
	MenuKit.enterBand(title, height, 1, 1)

	local choices = MenuKit.layer(root, LAYERS.Choices)
	local hints = MenuKit.layer(root, LAYERS.Hints)
	local hits = MenuKit.layer(root, LAYERS.Hits)
	local view, opened = first, false
	local items = layout.items

	-- Cette méthode permet de redessiner les choix lorsque la sélection ou l'état change.
	local function draw(moved: boolean)
		local now = MenuLayout.menu(canvas, view.focus, view.trainable)
		items = now.items
		choices:ClearAllChildren()
		for index, choice in now.choices do
			-- Au doigt aussi, le choix d'office se voit ; seule la flèche manque
			local lit = choice.selected
			local band = MenuKit.band(choices, choice.band, choice.text, {
				display = true,
				outline = if canvas.compact then 5 else 10,
				padding = if canvas.compact then 12 else 28,
			})
			local color = if lit then MenuKit.INK elseif choice.enabled then MenuKit.WHITE else MenuKit.MUTED
			band.paint(if lit then MenuKit.WHITE else MenuKit.INK, color, MenuKit.INK)
			local label = band.label :: TextLabel
			if choice.reason then
				label.Position -= UDim2.fromOffset(0, choice.band.height * 0.17)
				label.TextSize *= 0.8
				MenuKit.text(band.frame, {
					text = TEXTS.AloneOnly,
					size = choice.reason,
					x = ShapeGeometry.lean(choice.band.height) + (if canvas.compact then 8 else 20),
					y = choice.band.height * 0.75,
					color = MenuKit.YELLOW,
					layer = 4,
				})
			end
			if not opened then
				MenuKit.enterBand(band.frame, height, index + 1, 1)
			elseif moved and choice.selected and not GuiService.ReducedMotionEnabled then
				-- La bande s'élargit depuis sa taille d'avant
				local scale = Instance.new("UIScale")
				scale.Scale = 0.93
				scale.Parent = band.frame
				TweenService:Create(scale, TweenInfo.new(MenuConfig.Motion.FOCUS_TIME), { Scale = 1 }):Play()
			end
		end
		if view.showFocus and view.focus then
			local cursor = now.cursor
			local x, y = cursor.x + cursor.width / 2, cursor.y + cursor.height / 2
			local arrow = MenuKit.layer(choices, 5, "Cursor")
			MenuKit.arrow(arrow, x - cursor.width * 0.02, y, cursor.height * 1.42, 0, MenuKit.INK, 1)
			MenuKit.arrow(arrow, x - cursor.width * 0.06, y, cursor.height * 0.9, 0, MenuKit.RED, 2)
			if moved then
				MenuKit.enter(arrow, -cursor.width / 2, 0, 0, MenuConfig.Motion.FOCUS_TIME, Enum.EasingStyle.Back)
			end
		end
		local note = MenuKit.band(choices, now.note, crowdText(view.crowd, view.seats), {
			outline = 0,
			padding = if canvas.compact then 7 else 14,
			layer = 0,
		})
		note.paint(MenuKit.RED, MenuKit.WHITE, MenuKit.RED)
		opened = true
	end

	-- Cette méthode permet de refaire les zones et les rappels lorsque l'état ou l'appareil change.
	local function wire()
		hits:ClearAllChildren()
		hints:ClearAllChildren()
		for _, item in items do
			MenuKit.hit(hits, item, 1, handlers.activate, handlers.focus)
		end
		local confirm = {
			text = TEXTS.Confirm,
			key = MenuConfig.KEYS.Confirm[1],
			pad = MenuConfig.BUTTONS.Confirm[1],
			id = view.focus or MenuFlow.Ids.Combat,
		}
		if not canvas.compact then
			for _, item in MenuKit.hints(hints, layout.hints, { confirm }, view.device) do
				MenuKit.hit(hits, item, 1, function()
					handlers.activate(view.focus or MenuFlow.Ids.Combat)
				end)
			end
		end
	end
	draw(false)
	wire()

	return {
		items = function()
			return items
		end,
		update = function(following)
			local moved = following.focus ~= view.focus
			local rewired = following.device ~= view.device
				or following.trainable ~= view.trainable
				or following.showFocus ~= view.showFocus
			local crowded = following.crowd ~= view.crowd
			view = following
			if moved or rewired or crowded then
				draw(moved)
			end
			if rewired then
				wire()
			end
		end,
	}
end

return MenuScreen
