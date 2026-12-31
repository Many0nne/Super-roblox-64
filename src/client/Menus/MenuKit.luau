-- Pièces communes aux écrans du menu (issue #161) : textes cernés, en volume ou à l'encre, bandes, champs biaisés, rappels de boutons, zones
-- qui reçoivent la souris ou le doigt, et entrées animées. Style : docs/interface.md. Réglages : Shared.Menus.MenuConfig.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CommandSheet = require(Shared.Menus.CommandSheet)
local FocusMap = require(Shared.Menus.FocusMap)
local GameConfig = require(Shared.GameConfig)
local InterfaceConfig = require(Shared.InterfaceConfig)
local MenuConfig = require(Shared.Menus.MenuConfig)
local MenuLayout = require(Shared.Menus.MenuLayout)
local ShapeGeometry = require(Shared.ShapeGeometry)

local InterfaceShapes = require(script.Parent.Parent.InterfaceShapes)

local MenuKit = {
	INK = InterfaceShapes.color(InterfaceConfig.INK),
	WHITE = InterfaceShapes.color(InterfaceConfig.WHITE),
	RED = InterfaceShapes.color(InterfaceConfig.RED),
	YELLOW = InterfaceShapes.color(InterfaceConfig.YELLOW),
	MUTED = InterfaceShapes.color(InterfaceConfig.MUTED),
	DARK_RED = InterfaceShapes.color(MenuConfig.DARK_RED),
	SECONDARY = InterfaceShapes.color(MenuConfig.SECONDARY),
	NOTE = InterfaceShapes.color(MenuConfig.NOTE),
	-- Rotation des titres (degrés)
	TITLE_TILT = -4,
}

local DISPLAY_FONT = InterfaceShapes.font(InterfaceConfig.DISPLAY_FONT)
local TEXT_FONT = InterfaceShapes.font(InterfaceConfig.TEXT_FONT)
-- À lettres égales, Titillium Web se règle plus haut qu'une taille de maquette ; Luckiest Guy occupe le haut de sa ligne
local TEXT_FACTOR = 1.52
local DISPLAY_DROP = 0.13
-- Roblox plafonne la taille d'un texte : au-delà, il est agrandi
local LARGEST_TEXT = 100
-- Un champ biaisé dépasse d'autant de l'écran, en haut et en bas
local BEYOND = 60
local MOTION = MenuConfig.Motion
-- Vrai pendant qu'un écran est refait sur place
local still = false

-- Ce qu'il faut pour écrire un texte : `x`, `y` : son bord (ou son milieu, selon `align`) et le milieu de sa hauteur ; `stroke` : contour
export type TextOptions = {
	text: string,
	size: number,
	x: number,
	y: number,
	color: Color3,
	display: boolean?,
	align: Enum.TextXAlignment?,
	stroke: number?,
	strokeColor: Color3?,
	width: number?,
	layer: number?,
}
-- Bande affichée : ses pièces, pour la repeindre quand elle est sélectionnée
export type Band = {
	frame: Frame,
	outline: InterfaceShapes.Shape,
	fill: InterfaceShapes.Shape,
	label: TextLabel?,
	paint: (Color3, Color3, Color3) -> (),
}

-- Cette méthode permet de donner la couleur d'une place (1 à 4) lorsqu'on dessine son joueur.
function MenuKit.seatColor(seat: number): Color3
	local colors = GameConfig.PLAYER_COLORS
	return InterfaceShapes.color(colors[(seat - 1) % #colors + 1])
end

-- Cette méthode permet de donner la forme d'une place lorsqu'on dessine son joueur.
function MenuKit.seatShape(seat: number): string
	local shapes = InterfaceConfig.PLAYER_SHAPES
	return shapes[(seat - 1) % #shapes + 1]
end

-- Cette méthode permet d'assombrir une couleur lorsqu'elle sert de fond ou d'épaisseur ; `share` : part de noir.
function MenuKit.shade(color: Color3, share: number): Color3
	return color:Lerp(Color3.new(0, 0, 0), share)
end

-- Cette méthode permet de créer un cadre invisible lorsqu'un écran range ce qu'il empile.
function MenuKit.layer(parent: Instance, zIndex: number, name: string?): Frame
	local frame = InterfaceShapes.holder(parent, 0, 0, 0, 0)
	frame.ZIndex = zIndex
	frame.Name = name or "Layer"
	return frame
end

-- Cette méthode permet d'écrire un texte lorsqu'un écran est assemblé.
function MenuKit.text(parent: Instance, options: TextOptions): TextLabel
	local label = Instance.new("TextLabel")
	local size = if options.display then options.size else options.size * TEXT_FACTOR
	local align = options.align or Enum.TextXAlignment.Left
	label.BackgroundTransparency = 1
	label.FontFace = if options.display then DISPLAY_FONT else TEXT_FONT
	-- Tout ce qui suit est dans l'échelle du texte agrandi
	local grown = math.max(size / LARGEST_TEXT, 1)
	label.TextSize = size / grown
	label.TextColor3 = options.color
	label.Text = options.text
	label.TextXAlignment = align
	label.AnchorPoint = Vector2.new(
		if align == Enum.TextXAlignment.Left then 0 elseif align == Enum.TextXAlignment.Right then 1 else 0.5,
		0.5
	)
	label.Position =
		UDim2.fromOffset(options.x, options.y + (if options.display then DISPLAY_DROP * options.size else 0))
	label.Size = UDim2.fromOffset((options.width or 10) / grown, size * 1.4 / grown)
	label.TextTruncate = if options.width then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None
	label.ZIndex = options.layer or 1
	if options.stroke then
		local stroke = Instance.new("UIStroke")
		stroke.Color = options.strokeColor or MenuKit.INK
		stroke.Thickness = options.stroke / grown
		stroke.Parent = label
	end
	if grown > 1 then
		local scale = Instance.new("UIScale")
		scale.Scale = grown
		scale.Parent = label
	end
	label.Parent = parent
	return label
end

-- Cette méthode permet de créer le cadre penché d'un titre lorsqu'il est assemblé : il tourne autour du point (`x`, `y`).
local function tilted(parent: Instance, x: number, y: number, layer: number?): Frame
	local frame = InterfaceShapes.holder(parent, x, y, 0, 0)
	frame.Rotation = MenuKit.TITLE_TILT
	frame.ZIndex = layer or 1
	frame.Name = "Title"
	return frame
end

-- Cette méthode permet d'écrire un titre penché, cerné, avec son ombre portée lorsqu'un écran est assemblé ; `y` : milieu de sa hauteur.
function MenuKit.title(parent: Instance, options: TextOptions, tilt: boolean?): Frame
	local frame = tilted(parent, options.x, options.y, options.layer)
	if tilt == false then
		frame.Rotation = 0
	end
	local size = options.size
	local base = table.clone(options)
	base.x, base.y, base.stroke, base.display = size * 0.07, size * 0.08, size * 0.1, true
	base.color, base.layer = MenuKit.INK, 1
	MenuKit.text(frame, base)
	base = table.clone(base)
	base.x, base.y, base.color, base.layer = 0, 0, options.color, 2
	MenuKit.text(frame, base)
	return frame
end

-- Cette méthode permet d'écrire le nom d'un personnage lorsqu'il occupe une place : en volume (`dark` : teinte de son épaisseur), ou à
-- l'encre pour un personnage dessiné (`dark` absent). `x`, `y` : bas gauche.
function MenuKit.fighterName(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	size: number,
	dark: Color3?,
	layer: number
)
	local frame = tilted(parent, x, y, layer)
	-- Cette méthode permet d'ajouter une épaisseur au nom lorsqu'il est assemblé.
	local function add(offset: number, color: Color3, stroke: number, strokeColor: Color3, order: number)
		MenuKit.text(frame, {
			text = name,
			size = size,
			x = offset,
			y = offset - size / 2,
			color = color,
			display = true,
			stroke = stroke,
			strokeColor = strokeColor,
			layer = order,
		})
	end
	if dark then
		add(0.05 * size, MenuKit.INK, 0.1 * size, MenuKit.INK, 1)
		for index, share in { 0.08, 0.06, 0.04, 0.02 } do
			add(share * size, dark, 0.025 * size, dark, 1 + index)
		end
		add(0, MenuKit.WHITE, 0.025 * size, dark, 6)
	else
		add(0, MenuKit.INK, 0.12 * size, MenuKit.INK, 1)
		add(0, MenuKit.INK, 0.06 * size, MenuKit.WHITE, 2)
	end
end

-- Cette méthode permet de dessiner une bande et son texte lorsqu'un écran est assemblé. `outline` : épaisseur de son contour ; `padding` :
-- marge du texte après le biais.
function MenuKit.band(
	parent: Instance,
	place: MenuLayout.Band,
	text: string,
	options: { display: boolean?, outline: number, padding: number, center: boolean?, layer: number? }
): Band
	local frame = InterfaceShapes.holder(parent, place.x, place.y, place.width, place.height)
	frame.ZIndex = options.layer or 1
	frame.Name = "Band"
	local outline = InterfaceShapes.band(frame, 0, 0, place.width, place.height, MenuKit.INK, options.outline)
	local fill = InterfaceShapes.band(frame, 0, 0, place.width, place.height, MenuKit.INK)
	fill.frame.ZIndex = 2
	local slant = ShapeGeometry.lean(place.height)
	local label = MenuKit.text(frame, {
		text = text,
		size = place.size,
		x = if options.center then place.width / 2 else slant + options.padding,
		y = place.height / 2,
		color = MenuKit.WHITE,
		display = options.display,
		align = if options.center then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left,
		width = if options.center then place.width - slant else place.width - 1.5 * slant - options.padding,
		layer = 3,
	})
	return {
		frame = frame,
		outline = outline,
		fill = fill,
		label = label,
		-- Fond, texte, contour
		paint = function(background, color, edge)
			InterfaceShapes.paint(fill, background)
			InterfaceShapes.paint(outline, edge)
			label.TextColor3 = color
		end,
	}
end

-- Cette méthode permet de dessiner une flèche pleine lorsqu'une bande se fait défiler ou qu'une touche en est une. `x`, `y` : son
-- milieu ; `rotation` : 0 vers la droite.
function MenuKit.arrow(
	parent: Instance,
	x: number,
	y: number,
	size: number,
	rotation: number,
	color: Color3,
	layer: number?
): Frame
	local frame = InterfaceShapes.holder(parent, x, y, 0, 0)
	frame.ZIndex = layer or 3
	frame.Name = "Arrow"
	InterfaceShapes.pieces(frame, ShapeGeometry.arrow(size, rotation), color)
	return frame
end

-- Cette méthode permet de dessiner un grand champ biaisé lorsqu'un écran se coupe en deux ; `left`, `right` : ses bords en haut.
function MenuKit.field(
	parent: Instance,
	left: number,
	right: number,
	height: number,
	color: Color3,
	layer: number
): Frame
	local shape = InterfaceShapes.pieces(parent, { ShapeGeometry.field(left, right, height, BEYOND) }, color)
	shape.frame.ZIndex = layer
	shape.frame.Name = "Field"
	return shape.frame
end

-- Cette méthode permet de dessiner la forme d'un joueur en volume derrière son personnage lorsqu'un écran est assemblé.
function MenuKit.solid(parent: Instance, seat: number, place: MenuLayout.Shape, depth: number, layer: number): Frame
	local color, name = MenuKit.seatColor(seat), MenuKit.seatShape(seat)
	local dark = MenuKit.shade(color, depth)
	local frame = InterfaceShapes.holder(parent, place.x, place.y, 0, 0)
	frame.ZIndex = layer
	frame.Name = "Shape"
	-- Cette méthode permet d'empiler une épaisseur lorsqu'on dessine la forme.
	local function add(offset: number, fill: Color3, grow: number, order: number)
		InterfaceShapes.emblem(frame, name, offset, offset, place.size, fill, grow).frame.ZIndex = order
	end
	if place.depth > 0 then
		add(place.depth, MenuKit.INK, place.outline, 1)
		add(place.depth, dark, 0, 2)
		add(place.depth / 2, dark, 0, 3)
	end
	add(0, MenuKit.INK, place.outline, 4)
	add(0, color, 0, 5)
	return frame
end

-- Cette méthode permet de dessiner une touche de clavier ou un bouton de manette lorsqu'une aide ou une ligne de commandes le montre. Rend sa
-- largeur. `y` : milieu de sa hauteur.
function MenuKit.keyCap(
	parent: Instance,
	part: CommandSheet.Part,
	x: number,
	y: number,
	size: number,
	textSize: number
): number
	local isKey = part.kind == CommandSheet.Kinds.Key
	local code = part.code
	local letters = utf8.len(part.text) or 0
	local width = if letters <= 1 then size else math.max(size, letters * textSize * 0.56 + size * 0.5)
	local edge = math.max(size * 0.075, 1)
	local color = if isKey
		then MenuKit.WHITE
		else InterfaceShapes.color(code and MenuConfig.PAD_COLORS[code.Name] or MenuConfig.EMPTY_EDGE)

	-- Cette méthode permet de poser un des deux cadres arrondis de la touche lorsqu'elle est dessinée.
	local function box(inset: number, drop: number, fill: Color3, layer: number): Frame
		local frame =
			InterfaceShapes.holder(parent, x + inset, y - size / 2 + inset, width - 2 * inset, size - 2 * inset + drop)
		frame.BackgroundTransparency = 0
		frame.BackgroundColor3 = fill
		frame.ZIndex = layer
		local corner = Instance.new("UICorner")
		corner.CornerRadius = if isKey then UDim.new(0.14, 0) else UDim.new(0.5, 0)
		corner.Parent = frame
		return frame
	end
	box(0, if isKey then size * 0.1 else 0, MenuKit.INK, 1)
	box(edge, 0, color, 2)
	local turn = if code then CommandSheet.ARROWS[code.Name] else nil
	if turn then
		MenuKit.arrow(parent, x + width / 2, y, size * 0.36, turn, MenuKit.INK, 3)
		return width
	end
	-- Manette d'une autre marque : son propre dessin de bouton
	local image = ""
	if code and not isKey and MenuConfig.PAD_COLORS[code.Name] then
		local known = UserInputService:GetStringForKeyCode(code)
		image = if known == ""
				or string.find(known, code.Name, 1, true)
				or #known == 1
			then ""
			else UserInputService:GetImageForKeyCode(code)
	end
	if image ~= "" then
		local icon = Instance.new("ImageLabel")
		icon.BackgroundTransparency = 1
		icon.Image = image
		icon.Position = UDim2.fromOffset(x, y - size / 2)
		icon.Size = UDim2.fromOffset(size, size)
		icon.ZIndex = 4
		icon.Parent = parent
		return width
	end
	MenuKit.text(parent, {
		text = part.text,
		size = textSize,
		x = x + width / 2,
		y = y,
		color = if isKey then MenuKit.INK else MenuKit.WHITE,
		align = Enum.TextXAlignment.Center,
		layer = 3,
	})
	return width
end

-- Rappel d'un bouton : ce qu'il fait, sa touche et son bouton de manette, et le bouton qu'il active quand on clique dessus
export type Hint = { text: string, key: Enum.KeyCode, pad: Enum.KeyCode, id: string }

-- Cette méthode permet d'afficher les rappels de boutons lorsqu'un écran s'affiche ou que le joueur change d'appareil ; rien au doigt. Rend
-- les zones à cliquer.
function MenuKit.hints(parent: Instance, place: MenuLayout.Text, hints: { Hint }, device: string): { FocusMap.Item }
	local items = {}
	if device == "Touch" then
		return items
	end
	local x = place.x
	for _, hint in hints do
		local isPad = device == "Gamepad"
		local code = if isPad then hint.pad else hint.key
		local part = {
			kind = if isPad then CommandSheet.Kinds.Pad else CommandSheet.Kinds.Key,
			code = code,
			text = CommandSheet.nameOf(code),
		}
		local size = place.size * 1.7
		local from = x
		x += MenuKit.keyCap(parent, part, x, place.y, size, place.size * 0.86) + place.size * 0.4
		MenuKit.text(parent, { text = hint.text, size = place.size, x = x, y = place.y, color = MenuKit.INK })
		x += (utf8.len(hint.text) or 0) * place.size * 0.6
		table.insert(items, { id = hint.id, x = from, y = place.y - size / 2, width = x - from, height = size })
		x += place.size * 1.1
	end
	return items
end

-- Cette méthode permet de poser une zone invisible qui reçoit la souris ou le doigt lorsqu'un bouton est dessiné. Jamais sélectionnable par
-- Roblox : la sélection est celle de l'écran.
function MenuKit.hit(
	parent: Instance,
	item: FocusMap.Item,
	layer: number,
	onActivated: (string) -> (),
	onHover: ((string) -> ())?
)
	local button = Instance.new("TextButton")
	button.Name = item.id
	button.Text = ""
	button.AutoButtonColor = false
	button.Selectable = false
	button.BackgroundTransparency = 1
	button.Position = UDim2.fromOffset(item.x, item.y)
	button.Size = UDim2.fromOffset(item.width, item.height)
	button.ZIndex = layer
	button.Activated:Connect(function()
		onActivated(item.id)
	end)
	if onHover then
		button.MouseEnter:Connect(function()
			if UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
				onHover(item.id)
			end
		end)
	end
	button.Parent = parent
end

-- Cette méthode permet de couper les entrées animées lorsqu'un écran déjà ouvert est refait sur place (fenêtre qui change).
function MenuKit.setStill(value: boolean)
	still = value
end

-- Cette méthode permet de faire entrer un élément lorsqu'un écran s'ouvre : il part décalé (`dx`, `dy`) et rejoint sa place. Rien si le
-- joueur demande moins de mouvements.
function MenuKit.enter(
	instance: GuiObject,
	dx: number,
	dy: number,
	delay: number,
	duration: number,
	style: Enum.EasingStyle
)
	if still or GuiService.ReducedMotionEnabled then
		return
	end
	local final = instance.Position
	instance.Position = final + UDim2.fromOffset(dx, dy)
	if delay > 0 then
		-- Caché jusqu'à son tour
		instance.Visible = false
		task.delay(delay, function()
			instance.Visible = true
		end)
	end
	local info = TweenInfo.new(duration, style, Enum.EasingDirection.Out, 0, false, delay)
	TweenService:Create(instance, info, { Position = final }):Play()
end

-- Cette méthode permet de faire glisser un champ le long du biais lorsqu'un écran s'ouvre ; `from` : -1 depuis le haut, 1 depuis le bas.
function MenuKit.enterField(instance: GuiObject, height: number, from: number)
	MenuKit.enter(
		instance,
		-from * ShapeGeometry.lean(height),
		from * height,
		0,
		MOTION.FIELD_TIME,
		Enum.EasingStyle.Quint
	)
end

-- Cette méthode permet de faire claquer une bande lorsqu'un écran s'ouvre ; `index` : son rang, `side` : le côté d'où elle vient.
function MenuKit.enterBand(instance: GuiObject, height: number, index: number, side: number)
	local delay = MOTION.BAND_DELAY + (index - 1) * MOTION.BAND_STAGGER
	MenuKit.enter(instance, side * MOTION.BAND_SLIDE * height, 0, delay, MOTION.BAND_TIME, Enum.EasingStyle.Quad)
end

-- Cette méthode permet de faire arriver un personnage de côté lorsqu'un écran s'ouvre ; il dépasse un peu sa place. `waited` : temps déjà
-- passé à attendre son modèle.
function MenuKit.enterFigure(instance: GuiObject, height: number, index: number, side: number, waited: number?)
	local delay = math.max(MOTION.FIGURE_DELAY + (index - 1) * MOTION.FIGURE_STAGGER - (waited or 0), 0)
	MenuKit.enter(instance, side * MOTION.FIGURE_SLIDE * height, 0, delay, MOTION.FIGURE_TIME, Enum.EasingStyle.Back)
end

return MenuKit
