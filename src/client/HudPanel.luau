-- Bloc d'un combattant au HUD (issue #161) : emblème à sa forme et à sa couleur, une tête par vie, pourcentage en grand, nom, et leurs
-- mouvements. État et événements : Shared.HudState ; mouvements : Shared.HudMotion ; places : Shared.HudConfig. Voir docs/interface.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local HudConfig = require(Shared.HudConfig)
local HudLayout = require(Shared.HudLayout)
local HudMotion = require(Shared.HudMotion)
local HudState = require(Shared.HudState)
local InterfaceConfig = require(Shared.InterfaceConfig)
local PercentFormat = require(Shared.PercentFormat)
local ShapeGeometry = require(Shared.ShapeGeometry)

local InterfaceKit = require(script.Parent.InterfaceKit)
local InterfaceShapes = require(script.Parent.InterfaceShapes)

local HudPanel = {}

local MOTION = HudConfig.Motion
local Statuses = HudState.Statuses

local INK = InterfaceShapes.color(InterfaceConfig.INK)
local WHITE = InterfaceShapes.color(InterfaceConfig.WHITE)
local RED = InterfaceShapes.color(InterfaceConfig.RED)
local YELLOW = InterfaceShapes.color(InterfaceConfig.YELLOW)
local MUTED = InterfaceShapes.color(InterfaceConfig.MUTED)
local HOLLOW = InterfaceShapes.color(InterfaceConfig.HOLLOW)
local DISPLAY_FONT = InterfaceShapes.font(InterfaceConfig.DISPLAY_FONT)
local TEXT_FONT = InterfaceShapes.font(InterfaceConfig.TEXT_FONT)
-- Couleur du contour dans un texte enrichi
local INK_TAG = string.format("#%02X%02X%02X", table.unpack(InterfaceConfig.INK))
-- Emblème d'un éliminé : part de noir dans son contour et dans son numéro
local HOLLOW_OUTLINE, HOLLOW_NUMBER = 0.35, 0.1

-- Ordre de dessin dans un bloc
local LAYERS = { Emblem = 1, Number = 2, Heads = 3, Percent = 4, Tag = 5, Name = 5, FallingHead = 6 }

-- Ce qu'un bloc montre : nom, couleur, état publié par le serveur, personnage joué
export type Content = {
	name: string,
	color: Color3,
	fighter: HudState.Fighter,
	character: CharacterTypes.Character,
}

-- Pastille d'une vie : la tête, et le rond vide qui la remplace
type Head = { full: Frame, ring: UIStroke, empty: Frame }

-- Étiquette au-dessus du pourcentage
type Tag = { frame: Frame, band: InterfaceShapes.Shape, label: TextLabel, x: number, y: number }

export type Panel = {
	frame: Frame,
	style: string,
	content: Content?,
	-- Reconstruits quand la forme du joueur ou son personnage change
	emblem: { outline: InterfaceShapes.Shape, fill: InterfaceShapes.Shape, number: TextLabel, shape: string }?,
	heads: { Head },
	headsOf: CharacterTypes.Character?,
	headRow: Frame,
	percent: { frame: Frame, scale: UIScale, label: TextLabel },
	name: TextLabel?,
	tags: { [string]: Tag },
	eliminated: TextLabel,
	-- Mouvements en cours : heures de départ
	punch: HudMotion.Punch?,
	hitAt: number?,
	count: { from: number, at: number }?,
	flashAt: number?,
	tagAt: number?,
	eliminatedAt: number?,
	falling: { frame: Frame, at: number, x: number, y: number }?,
	-- Dernier texte écrit : le même n'est pas remis en forme
	text: string,
}

-- Cette méthode permet de créer un texte du bloc lorsqu'il est assemblé.
local function createLabel(parent: Instance, textSize: number, font: Font, color: Color3, layer: number): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.FontFace = font
	label.TextSize = textSize
	label.TextColor3 = color
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.ZIndex = layer
	label.Parent = parent
	return label
end

-- Cette méthode permet de créer une bande biaisée et son texte lorsqu'un bloc est assemblé.
local function createBand(
	parent: Instance,
	place: { x: number, y: number, width: number, height: number, textSize: number },
	padding: number,
	background: Color3,
	color: Color3,
	layer: number
): (Frame, InterfaceShapes.Shape, TextLabel)
	local frame = InterfaceShapes.holder(parent, place.x, place.y, place.width, place.height)
	frame.ZIndex = layer
	local band = InterfaceShapes.band(frame, 0, 0, place.width, place.height, background)
	local lean = ShapeGeometry.lean(place.height)
	local label = createLabel(frame, place.textSize, TEXT_FONT, color, 2)
	-- Plus haut que la bande : un texte à l'étroit en hauteur serait coupé
	label.AnchorPoint = Vector2.new(0, 0.5)
	label.Position = UDim2.fromOffset(lean + padding, place.height / 2)
	label.Size = UDim2.fromOffset(place.width - 2 * lean - 2 * padding, place.textSize * 1.6)
	label.TextTruncate = Enum.TextTruncate.AtEnd
	return frame, band, label
end

-- Cette méthode permet de créer le rond d'une vie lorsque la rangée est assemblée.
local function createDisc(parent: Instance, x: number, size: number, ring: number): (Frame, UIStroke)
	local disc = Instance.new("Frame")
	disc.BorderSizePixel = 0
	disc.Position = UDim2.fromOffset(x + ring, ring)
	disc.Size = UDim2.fromOffset(size - 2 * ring, size - 2 * ring)
	InterfaceKit.round(disc, 0.5, 0)
	local stroke = Instance.new("UIStroke")
	stroke.Color = INK
	stroke.Thickness = ring
	stroke.Parent = disc
	disc.Parent = parent
	return disc, stroke
end

-- Cette méthode permet de dessiner une tête par vie lorsque le personnage du combattant est connu ou change.
local function buildHeads(panel: Panel, character: CharacterTypes.Character, color: Color3)
	panel.headRow:ClearAllChildren()
	table.clear(panel.heads)
	panel.headsOf = character
	local place = HudConfig.Styles[panel.style].heads
	for index = 1, CombatConfig.LIVES do
		local x = (index - 1) * (place.size + place.gap)
		local empty = createDisc(panel.headRow, x, place.size, place.ring)
		empty.BackgroundColor3 = INK
		empty.BackgroundTransparency = HudConfig.EMPTY_HEAD_TRANSPARENCY
		local full, ring = createDisc(panel.headRow, x, place.size, place.ring)
		full.BackgroundColor3 = WHITE
		local portrait, playerParts = InterfaceKit.portrait(full, character)
		portrait.BackgroundTransparency = 1
		portrait.Position = UDim2.fromScale(0.5, 0.5)
		local share = HudConfig.HEAD_PORTRAIT * place.size / (place.size - 2 * place.ring)
		portrait.Size = UDim2.fromScale(share, share)
		for _, part in playerParts do
			part.BackgroundColor3 = color
		end
		table.insert(panel.heads, { full = full, ring = ring, empty = empty })
	end
end

-- Cette méthode permet de dessiner l'emblème d'un combattant lorsque sa place est connue ou change : sa forme, et son numéro s'il en
-- a un.
local function buildEmblem(panel: Panel, shape: string, seat: number?)
	local old = panel.emblem
	if old then
		old.outline.frame:Destroy()
		old.fill.frame:Destroy()
		old.number:Destroy()
	end
	local style = HudConfig.Styles[panel.style]
	local place = style.emblem
	local outline = InterfaceShapes.emblem(panel.frame, shape, place.x, place.y, place.size, INK, place.outline)
	local fill = InterfaceShapes.emblem(panel.frame, shape, place.x, place.y, place.size, WHITE)
	outline.frame.ZIndex = LAYERS.Emblem
	fill.frame.ZIndex = LAYERS.Emblem
	local number = createLabel(panel.frame, style.numberSize, DISPLAY_FONT, INK, LAYERS.Number)
	local at = style.numbers[shape]
	number.AnchorPoint = Vector2.new(0.5, 0.5)
	number.Position = UDim2.fromOffset(at.x, at.y)
	number.Size = UDim2.fromOffset(style.numberSize, style.numberSize * 1.2)
	number.TextXAlignment = Enum.TextXAlignment.Center
	number.Text = if seat then tostring(seat) else ""
	panel.emblem = { outline = outline, fill = fill, number = number, shape = shape }
end

-- Cette méthode permet de créer le bloc d'un combattant lorsqu'il entre dans la partie ; `style` : clé de HudConfig.Styles.
function HudPanel.create(parent: Instance, style: string): Panel
	local places = HudConfig.Styles[style]
	local frame = InterfaceShapes.holder(parent, 0, 0, places.width, places.height)

	local headRow = InterfaceShapes.holder(frame, places.heads.x, places.heads.y, 0, 0)
	headRow.ZIndex = LAYERS.Heads

	-- Le chiffre grossit autour de l'ancre de son cadre
	local percentFrame = InterfaceShapes.holder(frame, 0, 0, 0, places.percent.size)
	percentFrame.AnchorPoint = Vector2.new(MOTION.HIT_PIVOT, 0.5)
	percentFrame.ZIndex = LAYERS.Percent
	local scale = Instance.new("UIScale")
	scale.Parent = percentFrame
	local percent = createLabel(percentFrame, places.percent.size, DISPLAY_FONT, WHITE, 1)
	percent.RichText = true
	percent.Size = UDim2.fromScale(1, 1)

	local name: TextLabel? = nil
	if places.name then
		local _, _, label = createBand(frame, places.name, places.name.padding, INK, WHITE, LAYERS.Name)
		name = label
	end

	local tags = {}
	for status, place in places.tags do
		local last = status == Statuses.LastLife
		local tagFrame, band, label =
			createBand(frame, place, 0, if last then RED else INK, if last then WHITE else YELLOW, LAYERS.Tag)
		label.Text = place.text
		label.TextXAlignment = Enum.TextXAlignment.Center
		tagFrame.Visible = false
		tags[status] = { frame = tagFrame, band = band, label = label, x = place.x, y = place.y }
	end

	local eliminated = createLabel(frame, places.eliminated.size, DISPLAY_FONT, MUTED, LAYERS.Percent)
	eliminated.Text = HudConfig.ELIMINATED_TEXT
	eliminated.Size = UDim2.fromOffset(places.width - places.eliminated.x, places.eliminated.size)
	eliminated.Position = UDim2.fromOffset(places.eliminated.x, places.eliminated.y)
	eliminated.Visible = false
	local stroke = Instance.new("UIStroke")
	stroke.Color = INK
	stroke.Thickness = places.eliminated.stroke
	stroke.Parent = eliminated

	return {
		frame = frame,
		style = style,
		heads = {},
		headRow = headRow,
		percent = { frame = percentFrame, scale = scale, label = percent },
		name = name,
		tags = tags,
		eliminated = eliminated,
		text = "",
	}
end

-- Cette méthode permet de lancer la chute d'une tête lorsqu'une vie est perdue : une copie, l'originale laisse sa place au rond vide.
local function dropHead(panel: Panel, index: number, now: number)
	local head = panel.heads[index]
	if not head then
		return
	end
	local old = panel.falling
	if old then
		old.frame:Destroy()
	end
	local place = HudConfig.Styles[panel.style].heads
	local copy = head.full:Clone()
	copy.Visible = true
	copy.AnchorPoint = Vector2.new(0.5, 0.5)
	copy.ZIndex = LAYERS.FallingHead
	local x = place.x + (index - 1) * (place.size + place.gap) + place.size / 2
	local y = place.y + place.size / 2
	copy.Position = UDim2.fromOffset(x, y)
	copy.Parent = panel.frame
	panel.falling = { frame = copy, at = now, x = x, y = y }
end

-- Cette méthode permet de mettre à jour un bloc lorsque l'état d'un combattant change, et de lancer les mouvements de ce qui vient de lui
-- arriver. `reduced` : le joueur demande moins de mouvements.
function HudPanel.update(panel: Panel, content: Content, now: number, reduced: boolean)
	local before = panel.content
	local fighter = content.fighter
	local events = HudState.events(if before then before.fighter else nil, fighter)
	local status = HudState.status(fighter)

	local rgb = content.color
	local seat = HudLayout.seat(rgb.R * 255, rgb.G * 255, rgb.B * 255)
	local shape = if seat then InterfaceConfig.PLAYER_SHAPES[seat] else InterfaceConfig.DEFAULT_SHAPE
	local recolored = not before or before.color ~= content.color
	if recolored then
		buildEmblem(panel, shape, seat)
	end
	if recolored or panel.headsOf ~= content.character then
		buildHeads(panel, content.character, content.color)
	end

	if events.damage then
		panel.hitAt = now
		panel.count = nil
		panel.punch = if reduced then nil else HudMotion.hit(panel.punch, events.damage, now)
	elseif events.dropped then
		-- Repart de ce qui est montré : une seconde baisse pendant la première ne fait pas sauter le chiffre
		local shown = (before :: Content).fighter.percent
		local count = panel.count
		if count then
			shown = HudMotion.count(count.from, shown, count.at, now)
		end
		panel.count = if reduced then nil else { from = shown, at = now }
		panel.hitAt = if reduced then now else nil
		panel.punch = nil
	end
	if events.lostLife then
		panel.flashAt = now
		if not reduced then
			dropHead(panel, events.lostLife, now)
		end
	end
	panel.tagAt = if events.lastLife then now elseif status == Statuses.LastLife then panel.tagAt else nil
	panel.eliminatedAt = if events.eliminated
		then now
		elseif status == Statuses.Eliminated then panel.eliminatedAt
		else nil

	panel.content = content
	local out = status == Statuses.Eliminated
	local last = status == Statuses.LastLife
	local counted = fighter.lives > 0
	for index, head in panel.heads do
		head.full.Visible = counted and index <= fighter.lives
		-- À la dernière vie, l'étiquette prend la place des vies perdues
		head.empty.Visible = counted and not last and index > fighter.lives
		head.ring.Color = if last then RED else INK
	end
	for key, tag in panel.tags do
		tag.frame.Visible = key == status
	end
	panel.percent.frame.Visible = not out
	panel.eliminated.Visible = out
	local name = panel.name
	if name then
		name.Text = content.name
		name.TextColor3 = if out then MUTED else WHITE
	end
	HudPanel.step(panel, now, reduced)
end

-- Cette méthode permet de peindre l'emblème lorsqu'une image est rendue : couleur du joueur, éclair blanc d'une vie perdue, ou vidé.
local function stepEmblem(panel: Panel, content: Content, now: number, reduced: boolean)
	local emblem = panel.emblem
	if not emblem then
		return
	end
	local out = content.fighter.lives == 0
	local white = 0
	local flashAt = panel.flashAt
	if flashAt then
		white = HudMotion.flash(flashAt, now, reduced)
		if white <= 0 then
			panel.flashAt = nil
		end
	end
	InterfaceShapes.paint(emblem.fill, (if out then HOLLOW else content.color):Lerp(WHITE, white))
	InterfaceShapes.paint(emblem.outline, if out then content.color:Lerp(INK, HOLLOW_OUTLINE) else INK)
	emblem.number.TextColor3 = if out then content.color:Lerp(INK, HOLLOW_NUMBER) else INK
end

-- Cette méthode permet de placer et d'écrire le pourcentage lorsqu'une image est rendue.
local function stepPercent(panel: Panel, content: Content, now: number, reduced: boolean)
	local place = HudConfig.Styles[panel.style].percent
	local actual = content.fighter.percent
	local shown = actual
	local count = panel.count
	if count then
		shown = HudMotion.count(count.from, actual, count.at, now)
		if now >= count.at + MOTION.COUNT_TIME then
			shown = actual
			panel.count = nil
		end
	end

	local whole, decimal = PercentFormat.split(shown)
	local text = string.format(
		'<stroke color="%s" thickness="%g">%d</stroke><stroke color="%s" thickness="%g"><font size="%g">,%d %%</font></stroke>',
		INK_TAG,
		place.stroke,
		whole,
		INK_TAG,
		place.decimalStroke,
		place.decimalSize,
		decimal
	)
	if text ~= panel.text then
		panel.text = text
		panel.percent.label.Text = text
	end

	local color = InterfaceShapes.color(HudMotion.color(shown))
	local hitAt = panel.hitAt
	if reduced and hitAt then
		-- Moins de mouvements : le chiffre passe du blanc à sa couleur, rien ne bouge
		color = WHITE:Lerp(color, HudMotion.progress(hitAt, MOTION.REDUCED_FADE, now))
	end
	if not hitAt or now >= hitAt + MOTION.REDUCED_FADE then
		panel.hitAt = nil
	end
	panel.percent.label.TextColor3 = color

	if HudMotion.rested(panel.punch, now) then
		panel.punch = nil
	end
	local x, y = 0, 0
	if not reduced then
		x, y = HudMotion.offset(panel.punch, actual, now)
	end
	local width = HudLayout.percentWidth(panel.style, whole)
	panel.percent.frame.Size = UDim2.fromOffset(width, place.size)
	panel.percent.frame.Position =
		UDim2.fromOffset(place.x + width * MOTION.HIT_PIVOT + x * place.size, place.y + place.size / 2 + y * place.size)
	panel.percent.scale.Scale = HudMotion.scale(panel.punch, now)
end

-- Cette méthode permet de faire entrer l'étiquette de la dernière vie et le mot « ÉLIMINÉ » lorsqu'ils viennent d'apparaître.
local function stepEntrances(panel: Panel, now: number, reduced: boolean)
	local places = HudConfig.Styles[panel.style]
	local tag, tagAt = panel.tags[Statuses.LastLife], panel.tagAt
	local left = if tagAt
		then 1 - HudMotion.settle(
			HudMotion.progress(tagAt, if reduced then MOTION.REDUCED_FADE else MOTION.TAG_TIME, now)
		)
		else 0
	local slide = if reduced then 0 else left * MOTION.TAG_SLIDE * places.height
	tag.frame.Position = UDim2.fromOffset(tag.x - slide, tag.y)
	InterfaceShapes.fade(tag.band, if reduced then left else 0)
	tag.label.TextTransparency = if reduced then left else 0
	if left <= 0 then
		panel.tagAt = nil
	end

	local eliminatedAt = panel.eliminatedAt
	local above = if eliminatedAt
		then 1 - HudMotion.settle(
			HudMotion.progress(eliminatedAt, if reduced then MOTION.REDUCED_FADE else MOTION.ELIMINATED_TIME, now)
		)
		else 0
	local drop = if reduced then 0 else above * MOTION.ELIMINATED_DROP * places.height
	panel.eliminated.Position = UDim2.fromOffset(places.eliminated.x, places.eliminated.y - drop)
	panel.eliminated.TextTransparency = if reduced then above else 0
	if above <= 0 then
		panel.eliminatedAt = nil
	end
end

-- Cette méthode permet de faire tomber la tête d'une vie perdue lorsqu'une image est rendue, puis de la retirer.
local function stepFalling(panel: Panel, now: number)
	local falling = panel.falling
	if not falling then
		return
	end
	if now >= falling.at + MOTION.HEAD_TIME then
		falling.frame:Destroy()
		panel.falling = nil
		return
	end
	local height = HudConfig.Styles[panel.style].height
	local x, y, spin = HudMotion.fallingHead(falling.at, now)
	falling.frame.Position = UDim2.fromOffset(falling.x + x * height, falling.y + y * height)
	falling.frame.Rotation = spin
end

-- Cette méthode permet de savoir si un bloc bouge lorsqu'une image est rendue : au repos, il n'est pas redessiné.
function HudPanel.isMoving(panel: Panel, reduced: boolean): boolean
	local content = panel.content
	if not content then
		return false
	end
	if
		panel.punch
		or panel.hitAt
		or panel.count
		or panel.flashAt
		or panel.tagAt
		or panel.eliminatedAt
		or panel.falling
	then
		return true
	end
	local fighter = content.fighter
	return not reduced and fighter.lives ~= 0 and fighter.percent > MOTION.DANGER_PERCENT
end

-- Cette méthode permet de faire avancer les mouvements d'un bloc lorsqu'une image est rendue.
function HudPanel.step(panel: Panel, now: number, reduced: boolean)
	local content = panel.content
	if not content then
		return
	end
	stepEmblem(panel, content, now, reduced)
	stepPercent(panel, content, now, reduced)
	stepEntrances(panel, now, reduced)
	stepFalling(panel, now)
end

return HudPanel
