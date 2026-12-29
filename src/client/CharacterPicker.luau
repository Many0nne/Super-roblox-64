-- Boutons de choix du personnage (issue #83), un par personnage du registre, dans la place libre de la barre du haut de Roblox :
-- ni le combat, ni les vies, ni les contrôles tactiles n'y passent. Souris, doigt, et bouton Select de la manette. Ils ne
-- décident rien : ils envoient une demande et montrent ce que le serveur publie (Server.CharacterService). Voir
-- docs/combat.md, « Choix du personnage ».
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterChoice = require(Shared.CharacterChoice)
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local GameConfig = require(Shared.GameConfig)
local InputConfig = require(Shared.InputConfig)
local SelectionConfig = require(Shared.SelectionConfig)

local CharacterPicker = {}

local GUI_NAME = "CharacterPicker"
local INPUT_CONTEXT_NAME = "CharacterPickerInput"
-- Bouton : hauteur visée (celle des boutons de Roblox), marge gardée dans la barre, largeur du nom ; sans place pour les noms,
-- il ne reste que les vignettes
local BUTTON_HEIGHT = 44
local BAR_MARGIN = 4
local NAME_WIDTH = 62
local BUTTON_GAP = 8
local EDGE_MARGIN = 12
local PORTRAIT_INSET = 5
local BADGE_SIZE = 16
local HINT_SIZE = 26

local PANEL_COLOR = Color3.fromRGB(18, 20, 26)
local PANEL_TRANSPARENCY = 0.25
local HOVER_COLOR = Color3.fromRGB(52, 57, 72)
local TEXT_COLOR = Color3.new(1, 1, 1)
local MUTED_COLOR = Color3.fromRGB(150, 154, 165)
local PORTRAIT_COLOR = Color3.fromRGB(196, 204, 218)
-- Voile posé sur la vignette d'un personnage ni joué ni demandé
local VEIL_TRANSPARENCY = 0.5
-- Part de la couleur du joueur dans le fond du personnage joué
local PLAYED_TINT = 0.45
-- Battement du liseré d'une demande qui attend
local PULSE = TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local PULSE_TRANSPARENCY = 0.75
-- Un second clic aussi proche (double clic, tape nerveuse) n'annule pas la demande que le premier vient de faire
local DOUBLE_CLICK_TIME = 0.35
-- Explication d'une demande retenue, montrée quelques secondes sous son bouton : à une taille lisible, elle ne tient pas dedans
local CAPTIONS = {
	[CharacterChoice.Delays.NextLife] = "Prochaine vie",
	[CharacterChoice.Delays.NextMatch] = "Prochaine partie",
}
local CAPTION_TEXT_SIZE = 13
local CAPTION_HEIGHT = 22
local CAPTION_GAP = 6
local CAPTION_TIME = 4

type Button = {
	id: string,
	frame: TextButton,
	stroke: UIStroke,
	portrait: Frame,
	playerParts: { Frame },
	veil: Frame,
	label: TextLabel,
	clock: Frame,
	pulse: Tween,
	hovered: boolean,
}

-- Cette méthode permet de créer un rectangle uni lorsqu'on dessine un bouton ou une vignette ; `round` : arrondi, en part du
-- petit côté.
local function createShape(parent: Instance, size: UDim2, position: UDim2, color: Color3, round: number?): Frame
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Size = size
	frame.Position = position
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.Parent = parent
	if round then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(round, 0)
		corner.Parent = frame
	end
	return frame
end

-- Cette méthode permet de dessiner la vignette d'un personnage lorsque son bouton est créé ; retourne le carré et les formes à
-- la couleur du joueur.
local function createPortrait(parent: Instance, character: CharacterTypes.Character): (Frame, { Frame })
	local square = createShape(parent, UDim2.new(), UDim2.new(), PORTRAIT_COLOR, 0.18)
	square.Name = "Portrait"
	local playerParts = {}
	for index, shape in CharacterRegistry.portrait(character) do
		local color = if shape.color then Color3.fromRGB(shape.color[1], shape.color[2], shape.color[3]) else TEXT_COLOR
		local part = createShape(
			square,
			UDim2.fromScale(shape.w / 100, shape.h / 100),
			UDim2.fromScale(shape.x / 100, shape.y / 100),
			color,
			shape.round
		)
		part.Rotation = shape.rotation or 0
		part.ZIndex = index
		if shape.player then
			table.insert(playerParts, part)
		end
	end
	return square, playerParts
end

-- Cette méthode permet de dessiner la petite horloge lorsqu'un bouton est créé : elle marque une demande qui attend.
local function createClock(parent: Instance): Frame
	local clock = createShape(parent, UDim2.fromOffset(BADGE_SIZE, BADGE_SIZE), UDim2.fromScale(1, 1), TEXT_COLOR, 0.5)
	clock.Name = "Clock"
	clock.ZIndex = 100
	local stroke = Instance.new("UIStroke")
	stroke.Color = PANEL_COLOR
	stroke.Thickness = 2
	stroke.Parent = clock
	-- Aiguilles : midi et trois heures
	createShape(clock, UDim2.fromOffset(2, 7), UDim2.new(0.5, 0, 0.5, -2), PANEL_COLOR).ZIndex = 101
	createShape(clock, UDim2.fromOffset(6, 2), UDim2.new(0.5, 2, 0.5, 1), PANEL_COLOR).ZIndex = 101
	return clock
end

-- Cette méthode permet de créer le bouton d'un personnage lorsque le client démarre. Jamais sélectionnable : ni A, ni Entrée,
-- ni Espace ne peuvent l'activer pendant le combat.
local function createButton(parent: Instance, id: string, order: number): Button
	local character = CharacterRegistry.find(id) :: CharacterTypes.Character
	local frame = Instance.new("TextButton")
	frame.Name = id
	frame.Text = ""
	frame.AutoButtonColor = false
	frame.Selectable = false
	frame.BorderSizePixel = 0
	frame.LayoutOrder = order
	frame.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame

	local portrait, playerParts = createPortrait(frame, character)
	local veil = createShape(portrait, UDim2.fromScale(1, 1), UDim2.fromScale(0.5, 0.5), PANEL_COLOR, 0.18)
	veil.BackgroundTransparency = VEIL_TRANSPARENCY
	veil.ZIndex = 99

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Text = id
	label.Parent = frame

	return {
		id = id,
		frame = frame,
		stroke = stroke,
		portrait = portrait,
		playerParts = playerParts,
		veil = veil,
		label = label,
		clock = createClock(portrait),
		pulse = TweenService:Create(stroke, PULSE, { Transparency = PULSE_TRANSPARENCY }),
		hovered = false,
	}
end

-- Cette méthode permet de créer l'explication d'une demande retenue lorsque le client démarre ; elle s'accroche sous le bouton
-- concerné, alignée à droite pour ne jamais sortir de l'écran.
local function createCaption(): TextLabel
	local caption = Instance.new("TextLabel")
	caption.Name = "Caption"
	caption.AnchorPoint = Vector2.new(1, 0)
	caption.Position = UDim2.new(1, 0, 1, CAPTION_GAP)
	caption.Size = UDim2.fromOffset(0, CAPTION_HEIGHT)
	caption.AutomaticSize = Enum.AutomaticSize.X
	caption.BackgroundColor3 = PANEL_COLOR
	caption.BackgroundTransparency = PANEL_TRANSPARENCY
	caption.BorderSizePixel = 0
	caption.Font = Enum.Font.GothamMedium
	caption.TextColor3 = TEXT_COLOR
	caption.TextSize = CAPTION_TEXT_SIZE
	caption.Visible = false

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = caption

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = caption
	return caption
end

-- Cette méthode permet de placer le contenu d'un bouton lorsque la place dans la barre change : vignette, et nom s'il tient.
local function resizeButton(button: Button, height: number, named: boolean)
	local side = height - 2 * PORTRAIT_INSET
	button.frame.Size = UDim2.fromOffset(height + (if named then NAME_WIDTH else 0), height)
	button.portrait.Size = UDim2.fromOffset(side, side)
	button.portrait.Position = UDim2.new(0, height / 2, 0.5, 0)
	button.label.Visible = named
	button.label.Position = UDim2.fromOffset(height + 3, 0)
	button.label.Size = UDim2.new(0, NAME_WIDTH - 6, 1, 0)
end

-- Cette méthode permet de montrer l'état d'un bouton lorsqu'il change. Joué : fond et liseré à la couleur du joueur. Demandé :
-- liseré blanc qui bat et horloge. Disponible : éteint, sans liseré.
local function paint(button: Button, state: string, playerColor: Color3)
	local States = CharacterChoice.States
	local played, requested = state == States.Played, state == States.Requested
	local base = if button.hovered and not played then HOVER_COLOR else PANEL_COLOR
	button.frame.BackgroundColor3 = if played then base:Lerp(playerColor, PLAYED_TINT) else base
	button.frame.BackgroundTransparency = if played then 0 else PANEL_TRANSPARENCY
	button.label.TextColor3 = if played or requested or button.hovered then TEXT_COLOR else MUTED_COLOR
	button.veil.Visible = not (played or requested)
	button.clock.Visible = requested
	button.stroke.Enabled = played or requested
	button.stroke.Color = if played then playerColor else TEXT_COLOR
	button.stroke.Thickness = if played then 3 else 2
	for _, part in button.playerParts do
		part.BackgroundColor3 = playerColor
	end
	if not requested or GuiService.ReducedMotionEnabled then
		button.pulse:Cancel()
		button.stroke.Transparency = 0
	elseif button.pulse.PlaybackState ~= Enum.PlaybackState.Playing then
		button.stroke.Transparency = 0
		button.pulse:Play()
	end
end

-- Cette méthode permet de brancher le bouton de la manette lorsque le client démarre. La navigation de Roblox dans l'interface,
-- que Select ouvre d'habitude, est coupée : elle ferait servir la croix et R2 à l'interface en plein combat.
local function bindGamepad(callback: () -> ())
	GuiService.GuiNavigationEnabled = false
	GuiService.AutoSelectGuiEnabled = false

	local context = Instance.new("InputContext")
	context.Name = INPUT_CONTEXT_NAME
	local action = Instance.new("InputAction")
	action.Name = "NextCharacter"
	action.Type = Enum.InputActionType.Bool
	action.Parent = context
	local binding = Instance.new("InputBinding")
	binding.KeyCode = InputConfig.GAMEPAD_NEXT_CHARACTER
	binding.Parent = action
	action.Pressed:Connect(callback)
	context.Parent = ReplicatedStorage
end

-- Cette méthode permet de suivre la partie du joueur local lorsqu'il y entre : `callback` reçoit son entrée (couleur, vies) à
-- chaque changement, et si la partie est finie.
local function watchMatch(callback: (Instance?, boolean) -> ())
	local folder = ReplicatedStorage:WaitForChild(CombatConfig.MATCH_FOLDER)
	local name = CombatConfig.PLAYER_ID_PREFIX .. Players.LocalPlayer.UserId
	-- Cette méthode permet de transmettre l'état lorsqu'il vient de changer.
	local function read()
		local ended = folder:GetAttribute(CombatConfig.PHASE_ATTRIBUTE) == CombatConfig.PHASE_ENDED
		callback(folder:FindFirstChild(name), ended)
	end
	-- Cette méthode permet de suivre une entrée lorsqu'elle apparaît, si c'est celle du joueur local.
	local function add(entry: Instance)
		if entry.Name == name then
			entry:GetAttributeChangedSignal(CombatConfig.LIVES_ATTRIBUTE):Connect(read)
			read()
		end
	end
	folder.ChildAdded:Connect(add)
	folder:GetAttributeChangedSignal(CombatConfig.PHASE_ATTRIBUTE):Connect(read)
	for _, entry in folder:GetChildren() do
		add(entry)
	end
end

-- Cette méthode permet d'afficher les boutons lorsque le client démarre, puis de les tenir à jour : état publié par le serveur,
-- place libre dans la barre, type de commandes utilisé.
function CharacterPicker.start()
	local player = Players.LocalPlayer
	local remote = ReplicatedStorage:WaitForChild(SelectionConfig.REMOTE) :: RemoteEvent
	local ids = CharacterRegistry.ids()

	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.TopbarSafeInsets
	gui.Enabled = false

	local row = Instance.new("Frame")
	row.Name = "Row"
	row.AnchorPoint = Vector2.new(1, 0.5)
	row.Position = UDim2.new(1, -EDGE_MARGIN, 0.5, 0)
	row.Size = UDim2.fromScale(1, 1)
	row.BackgroundTransparency = 1
	row.Parent = gui

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, BUTTON_GAP)
	layout.Parent = row

	-- Rappel du bouton de la manette, seulement quand elle sert
	local hint = Instance.new("ImageLabel")
	hint.Name = "GamepadHint"
	hint.BackgroundTransparency = 1
	hint.Size = UDim2.fromOffset(HINT_SIZE, HINT_SIZE)
	hint.LayoutOrder = 0
	hint.Parent = row

	local buttons: { Button } = {}
	for index, id in ids do
		buttons[index] = createButton(row, id, index)
	end

	local playerColor = TEXT_COLOR
	local requestedAt = 0
	local lives, ended = CombatConfig.LIVES, false
	local caption = createCaption()
	-- Demande et texte déjà expliqués (vide : aucun)
	local explained = ""

	-- Cette méthode permet de lire l'état publié par le serveur : personnage joué (nil tant qu'il n'a rien écrit), demandé.
	local function published(): (string?, string?)
		return player:GetAttribute(SelectionConfig.PLAYED_ATTRIBUTE) :: string?,
			player:GetAttribute(SelectionConfig.REQUESTED_ATTRIBUTE) :: string?
	end

	-- Cette méthode permet d'expliquer une demande retenue lorsqu'elle vient de l'être, ou que ce qu'elle attend a changé : un
	-- court texte sous son bouton. Une demande qui s'appliquera dans un instant n'a pas besoin d'explication.
	local function explain(requested: string?)
		local held = requested ~= nil and player:GetAttribute(SelectionConfig.HELD_ATTRIBUTE) == true
		local model = player.Character
		local inPlay = model ~= nil and CollectionService:HasTag(model, GameConfig.FIGHTER_TAG)
		local text = if held then CAPTIONS[CharacterChoice.delayOf(lives, inPlay, ended)] else ""
		local key = if held then requested .. text else ""
		if key == explained then
			return
		end
		explained = key
		caption.Visible = held
		if not held then
			return
		end
		caption.Text = text
		for _, button in buttons do
			if button.id == requested then
				caption.Parent = button.frame
			end
		end
		task.delay(CAPTION_TIME, function()
			if explained == key then
				caption.Visible = false
			end
		end)
	end

	-- Cette méthode permet de redessiner les boutons lorsque l'état, la couleur ou le survol change.
	local function refresh()
		local played, requested = published()
		gui.Enabled = played ~= nil
		if played then
			for _, button in buttons do
				paint(button, CharacterChoice.stateOf(button.id, played, requested), playerColor)
			end
			explain(requested)
		end
	end

	-- Cette méthode permet de tenir dans la barre lorsque sa place libre change : noms compris s'ils tiennent, sinon les
	-- vignettes seules, sinon des vignettes plus petites.
	local function fit()
		local space = gui.AbsoluteSize
		local hintWidth = if hint.Visible then HINT_SIZE + BUTTON_GAP else 0
		local free = space.X - 2 * EDGE_MARGIN - hintWidth - BUTTON_GAP * (#buttons - 1)
		local height = math.min(BUTTON_HEIGHT, space.Y - 2 * BAR_MARGIN)
		local named = free >= #buttons * (height + NAME_WIDTH)
		if not named then
			height = math.min(height, free / #buttons)
		end
		for _, button in buttons do
			resizeButton(button, math.max(math.floor(height), 1), named)
		end
	end

	-- Cette méthode permet de montrer le bouton de la manette lorsque le joueur la prend en main.
	local function updateHint()
		hint.Visible = UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
		hint.Image = if hint.Visible
			then UserInputService:GetImageForKeyCode(InputConfig.GAMEPAD_NEXT_CHARACTER)
			else ""
		fit()
	end

	for _, button in buttons do
		button.frame.Activated:Connect(function()
			local played, requested = published()
			if not played or (button.id == requested and os.clock() - requestedAt < DOUBLE_CLICK_TIME) then
				return
			end
			local id = CharacterChoice.clicked(button.id, played, requested)
			if id then
				requestedAt = os.clock()
				remote:FireServer(id)
			end
		end)
		button.frame.MouseEnter:Connect(function()
			button.hovered = UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
			refresh()
		end)
		button.frame.MouseLeave:Connect(function()
			button.hovered = false
			refresh()
		end)
	end
	bindGamepad(function()
		local played, requested = published()
		if played then
			remote:FireServer(CharacterChoice.following(ids, played, requested))
		end
	end)

	player:GetAttributeChangedSignal(SelectionConfig.PLAYED_ATTRIBUTE):Connect(refresh)
	player:GetAttributeChangedSignal(SelectionConfig.REQUESTED_ATTRIBUTE):Connect(refresh)
	player:GetAttributeChangedSignal(SelectionConfig.HELD_ATTRIBUTE):Connect(refresh)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(updateHint)
	gui.Parent = player:WaitForChild("PlayerGui")
	updateHint()
	refresh()
	watchMatch(function(entry, isEnded)
		local color = if entry then entry:GetAttribute(CombatConfig.COLOR_ATTRIBUTE) else nil
		local remaining = if entry then entry:GetAttribute(CombatConfig.LIVES_ATTRIBUTE) else nil
		playerColor = if typeof(color) == "Color3" then color else playerColor
		lives = if typeof(remaining) == "number" then remaining else lives
		ended = isEnded
		refresh()
	end)
end

return CharacterPicker
