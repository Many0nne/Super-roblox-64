-- Bots d'entraînement à l'écran (issue #145) : le bouton « Bots » à gauche de la barre du haut, et le panneau qu'il ouvre dessous, en
-- haut à gauche. Souris, doigt, touche R, et Select tenu à la manette. Il n'envoie que des demandes et montre ce que le serveur publie
-- (Server.Bots.BotService) ; le contenu des lignes est dans Shared.Bots.BotMenu. Voir docs/bots.md.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BotConfig = require(Shared.Bots.BotConfig)
local BotMenu = require(Shared.Bots.BotMenu)
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local InputConfig = require(Shared.InputConfig)
local TopbarLayout = require(Shared.TopbarLayout)

local InputReader = require(script.Parent.InputReader)
local InterfaceKit = require(script.Parent.InterfaceKit)
local SelectButton = require(script.Parent.SelectButton)

local BotPanel = {}

local GUI_NAME = "BotPanel"
-- Sous les bulles des combattants hors de l'image (Client.BubbleDisplay) : le panneau ne les cache jamais
local PANEL_ORDER = -2
-- Panneau, en points avant sa mise à l'échelle : largeur, marges, hauteur et écart des lignes, largeur des titres
local PANEL_WIDTH = 500
local PADDING = 8
local ROW_HEIGHT = 34
local ROW_GAP = 5
local ITEM_GAP = 5
local TITLE_WIDTH = 52
-- Écart avec le bord de l'écran et la barre du haut, et hauteur gardée en bas pour les panneaux de vies
local SCREEN_GAP = 8
local HUD_HEIGHT = 110
local HINT_SIZE = 26
-- Réglage en cours : bleu du premier joueur
local SELECTED_COLOR = Color3.fromRGB(74, 144, 226)
local DISABLED_TRANSPARENCY = 0.6
local NOTICE = "Un autre joueur arrive : les bots s'en vont"
local NOTICE_TIME = 5

-- Tête de robot du bouton, dans un carré de 100 (Characters.Types.PortraitShape)
local ROBOT: { CharacterTypes.PortraitShape } = {
	{ x = 50, y = 12, w = 6, h = 16, color = { 92, 98, 114 } },
	{ x = 50, y = 8, w = 14, h = 12, color = { 226, 88, 88 }, round = 0.5 },
	{ x = 50, y = 54, w = 72, h = 62, color = { 92, 98, 114 }, round = 0.2 },
	{ x = 34, y = 47, w = 16, h = 16, color = { 174, 243, 253 }, round = 0.5 },
	{ x = 66, y = 47, w = 16, h = 16, color = { 174, 243, 253 }, round = 0.5 },
	{ x = 50, y = 71, w = 36, h = 7, color = { 27, 27, 30 } },
}

-- Cette méthode permet de créer un texte du panneau ou de la barre lorsqu'il est assemblé.
local function createLabel(parent: Instance, text: string, size: number, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = size
	label.TextColor3 = color
	label.Text = text
	label.Parent = parent
	return label
end

-- Cette méthode permet de ranger les enfants d'un cadre en ligne ou en colonne lorsqu'il est créé.
local function createList(parent: Instance, direction: Enum.FillDirection, gap: number)
	local list = Instance.new("UIListLayout")
	list.FillDirection = direction
	list.VerticalAlignment = if direction == Enum.FillDirection.Horizontal
		then Enum.VerticalAlignment.Center
		else Enum.VerticalAlignment.Top
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, gap)
	list.Parent = parent
end

-- Cette méthode permet de créer un InputAction à un bouton lorsque le panneau branche ses commandes.
local function bindKey(context: InputContext, name: string, keyCode: Enum.KeyCode, callback: () -> ())
	local action = Instance.new("InputAction")
	action.Name = name
	action.Type = Enum.InputActionType.Bool
	action.Parent = context
	local binding = Instance.new("InputBinding")
	binding.KeyCode = keyCode
	binding.Parent = action
	action.Pressed:Connect(callback)
end

-- Cette méthode permet d'afficher le bouton et son panneau lorsque le client démarre, puis de les tenir à jour : état publié par le
-- serveur, place libre à l'écran, type de commandes utilisé.
function BotPanel.start()
	local folder = ReplicatedStorage:WaitForChild(BotConfig.FOLDER)
	local remote = ReplicatedStorage:WaitForChild(BotConfig.REMOTE) :: RemoteEvent
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local characters = CharacterRegistry.ids()

	-- Bouton de la barre du haut
	local bar = Instance.new("ScreenGui")
	bar.Name = GUI_NAME .. "Button"
	bar.ResetOnSpawn = false
	bar.ScreenInsets = Enum.ScreenInsets.TopbarSafeInsets
	local toggle, toggleStroke = InterfaceKit.button(bar, "Bots", 1, 8)
	toggle.AnchorPoint = Vector2.new(0, 0.5)
	toggle.Position = UDim2.new(0, TopbarLayout.EDGE_MARGIN, 0.5, 0)
	toggleStroke.Color = InterfaceKit.TEXT_COLOR
	toggleStroke.Thickness = 2
	local robot = InterfaceKit.shape(toggle, UDim2.new(), UDim2.new(), InterfaceKit.PORTRAIT_COLOR, 0.18)
	for index, shape in ROBOT do
		local color = shape.color :: { number }
		local part = InterfaceKit.shape(
			robot,
			UDim2.fromScale(shape.w / 100, shape.h / 100),
			UDim2.fromScale(shape.x / 100, shape.y / 100),
			Color3.fromRGB(color[1], color[2], color[3]),
			shape.round
		)
		part.ZIndex = index
	end
	local toggleLabel = createLabel(toggle, "Bots", 14, InterfaceKit.TEXT_COLOR)
	toggleLabel.TextXAlignment = Enum.TextXAlignment.Left
	-- Rappel de la commande : la touche au clavier, Select tenu à la manette
	local keyHint = createLabel(toggle, "", 12, InterfaceKit.MUTED_COLOR)
	keyHint.AnchorPoint = Vector2.new(1, 0)
	keyHint.Position = UDim2.new(1, -8, 0, 0)
	keyHint.Size = UDim2.new(0, 14, 1, 0)

	-- Panneau
	local screen = Instance.new("ScreenGui")
	screen.Name = GUI_NAME
	screen.ResetOnSpawn = false
	screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	screen.DisplayOrder = PANEL_ORDER
	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Position = UDim2.fromOffset(SCREEN_GAP, SCREEN_GAP)
	panel.Size = UDim2.fromOffset(PANEL_WIDTH, 0)
	panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.BackgroundColor3 = InterfaceKit.PANEL_COLOR
	panel.BackgroundTransparency = InterfaceKit.PANEL_TRANSPARENCY
	panel.BorderSizePixel = 0
	panel.Active = true
	panel.Visible = false
	InterfaceKit.round(panel, 0, 8)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop, padding.PaddingBottom = UDim.new(0, PADDING), UDim.new(0, PADDING)
	padding.PaddingLeft, padding.PaddingRight = UDim.new(0, PADDING), UDim.new(0, PADDING)
	padding.Parent = panel
	createList(panel, Enum.FillDirection.Vertical, ROW_GAP)
	local scale = Instance.new("UIScale")
	scale.Parent = panel
	panel.Parent = screen

	-- Message du départ des bots, sous la barre du haut
	local notice = createLabel(screen, NOTICE, 14, InterfaceKit.TEXT_COLOR)
	notice.Name = "Notice"
	notice.AnchorPoint = Vector2.new(0.5, 0)
	notice.Position = UDim2.new(0.5, 0, 0, SCREEN_GAP)
	notice.Size = UDim2.fromOffset(0, 30)
	notice.AutomaticSize = Enum.AutomaticSize.X
	notice.BackgroundColor3 = InterfaceKit.PANEL_COLOR
	notice.BackgroundTransparency = InterfaceKit.PANEL_TRANSPARENCY
	notice.Visible = false
	InterfaceKit.round(notice, 0, 8)
	local noticePadding = Instance.new("UIPadding")
	noticePadding.PaddingLeft, noticePadding.PaddingRight = UDim.new(0, 12), UDim.new(0, 12)
	noticePadding.Parent = notice

	-- Panneau ouvert, et ouvert par le bouton Select : il se parcourt alors à la manette, même si Roblox croit encore le joueur au
	-- clavier (PreferredInput ne change pas au premier bouton pressé)
	local open, openedByPad = false, false
	-- Il a demandé quelque chose ici : le message du départ des bots le concerne, pas celui qui arrive (son jeu lui montre un instant
	-- l'état d'avant son arrivée)
	local hosted = false
	local focus: BotMenu.Focus = { row = 1, item = 1 }
	local rows: { BotMenu.Row } = {}
	local padInput = Instance.new("InputContext")

	-- Cette méthode permet de lire l'état publié par le serveur lorsqu'on redessine le panneau.
	local function readState(): BotMenu.State
		local bots = {}
		for _, entry in folder:GetChildren() do
			local character = entry:GetAttribute(BotConfig.CHARACTER_ATTRIBUTE)
			if typeof(character) == "string" then
				table.insert(bots, { id = entry.Name, character = character })
			end
		end
		table.sort(bots, function(first, second)
			return first.id < second.id
		end)
		return {
			bots = bots,
			behavior = folder:GetAttribute(BotConfig.BEHAVIOR_ATTRIBUTE) or BotConfig.DEFAULT_BEHAVIOR,
			level = folder:GetAttribute(BotConfig.LEVEL_ATTRIBUTE) or BotConfig.DEFAULT_LEVEL,
			percent = folder:GetAttribute(BotConfig.PERCENT_ATTRIBUTE) or 0,
		}
	end

	-- Cette méthode permet de savoir si le panneau se parcourt à la manette à cet instant.
	local function usesGamepad(): boolean
		return UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
	end

	-- Cette méthode permet d'envoyer la demande d'un bouton lorsqu'il est activé.
	local function send(item: BotMenu.Item)
		if item.enabled then
			hosted = true
			remote:FireServer(item.action, item.value)
		end
	end

	-- Cette méthode permet de dessiner un bouton du panneau lorsque ses lignes changent.
	local function drawItem(parent: Instance, item: BotMenu.Item, order: number, focused: boolean)
		local button, stroke = InterfaceKit.button(parent, item.text, order, 6)
		local base = if item.selected then SELECTED_COLOR else InterfaceKit.HOVER_COLOR
		button.BackgroundColor3 = base
		button.BackgroundTransparency = if item.enabled then 0 else DISABLED_TRANSPARENCY
		button.Font = Enum.Font.GothamMedium
		button.TextSize = 14
		button.TextColor3 = if item.enabled then InterfaceKit.TEXT_COLOR else InterfaceKit.MUTED_COLOR
		stroke.Enabled = focused
		stroke.Color = InterfaceKit.TEXT_COLOR
		stroke.Thickness = 2
		local character = CharacterRegistry.find(item.portrait)
		if character then
			-- Bot en jeu : sa vignette à sa couleur, et la croix qui le retire
			button.Size = UDim2.new(0, 52, 1, 0)
			local portrait, playerParts = InterfaceKit.portrait(button, character)
			portrait.Size = UDim2.fromOffset(26, 26)
			portrait.Position = UDim2.new(0, 17, 0.5, 0)
			local entry = folder:FindFirstChild(item.value :: string)
			local color = entry and entry:GetAttribute(BotConfig.COLOR_ATTRIBUTE)
			for _, part in playerParts do
				part.BackgroundColor3 = if typeof(color) == "Color3" then color else InterfaceKit.TEXT_COLOR
			end
			local cross = createLabel(button, item.text, 18, InterfaceKit.TEXT_COLOR)
			cross.Position = UDim2.fromOffset(32, 0)
			cross.Size = UDim2.new(0, 18, 1, 0)
		else
			button.Text = item.text
			button.Size = UDim2.fromScale(0, 1)
			button.AutomaticSize = Enum.AutomaticSize.X
			local inner = Instance.new("UIPadding")
			inner.PaddingLeft, inner.PaddingRight = UDim.new(0, 9), UDim.new(0, 9)
			inner.Parent = button
		end
		button.MouseEnter:Connect(function()
			if item.enabled and UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse then
				button.BackgroundColor3 = base:Lerp(InterfaceKit.TEXT_COLOR, 0.18)
			end
		end)
		button.MouseLeave:Connect(function()
			button.BackgroundColor3 = base
		end)
		button.Activated:Connect(function()
			send(item)
		end)
	end

	-- Cette méthode permet de redessiner le bouton et le panneau lorsque l'état, la place ou la commande change.
	local function draw()
		local available = folder:GetAttribute(BotConfig.AVAILABLE_ATTRIBUTE) == true
		bar.Enabled = available
		-- Plus seul : fermé pour de bon, il ne se rouvre pas de lui-même en plein combat
		open, openedByPad = open and available, openedByPad and available
		local shown = open
		panel.Visible = shown
		toggle.BackgroundColor3 = if shown then InterfaceKit.HOVER_COLOR else InterfaceKit.PANEL_COLOR
		toggle.BackgroundTransparency = if shown then 0 else InterfaceKit.PANEL_TRANSPARENCY
		toggleStroke.Enabled = shown
		local pad = shown and (openedByPad or usesGamepad())
		padInput.Enabled = pad
		InputReader.setBlocked(pad)
		for _, child in panel:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		if not shown then
			return
		end
		rows = BotMenu.rows(readState(), characters)
		focus = BotMenu.clamp(rows, focus)
		for index, row in rows do
			local line = Instance.new("Frame")
			line.Name = row.title
			line.BackgroundTransparency = 1
			line.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
			line.LayoutOrder = index
			createList(line, Enum.FillDirection.Horizontal, ITEM_GAP)
			local title = createLabel(line, row.title, 13, InterfaceKit.MUTED_COLOR)
			title.Size = UDim2.new(0, TITLE_WIDTH, 1, 0)
			title.TextXAlignment = Enum.TextXAlignment.Left
			title.LayoutOrder = 0
			for rank, item in row.items do
				drawItem(line, item, rank, pad and focus.row == index and focus.item == rank)
			end
			line.Parent = panel
		end
	end

	-- Cette méthode permet de tenir à l'écran lorsque sa taille change : le bouton dans la barre, le panneau entre elle et les vies.
	local function fit()
		local space = bar.AbsoluteSize
		local gamepad = usesGamepad()
		local layout =
			TopbarLayout.fit(space.X, space.Y, #characters, if gamepad then HINT_SIZE + TopbarLayout.BUTTON_GAP else 0)
		local side = layout.height
		toggle.Size = UDim2.fromOffset(side + (if layout.botsNamed then TopbarLayout.BOTS_NAME_WIDTH else 0), side)
		robot.Size = UDim2.fromOffset(side - 2 * InterfaceKit.PORTRAIT_INSET, side - 2 * InterfaceKit.PORTRAIT_INSET)
		robot.Position = UDim2.new(0, side / 2, 0.5, 0)
		toggleLabel.Visible = layout.botsNamed
		toggleLabel.Position = UDim2.fromOffset(side + 3, 0)
		toggleLabel.Size = UDim2.new(0, TopbarLayout.BOTS_NAME_WIDTH, 1, 0)
		keyHint.Visible = layout.botsNamed and UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
		keyHint.Text = UserInputService:GetStringForKeyCode(InputConfig.BOT_PANEL_KEY)
		local area = screen.AbsoluteSize
		local tallest = 4 * ROW_HEIGHT + 3 * ROW_GAP + 2 * PADDING
		scale.Scale = math.clamp(
			math.min((area.X - 2 * SCREEN_GAP) / PANEL_WIDTH, (area.Y - HUD_HEIGHT - 2 * SCREEN_GAP) / tallest),
			0.4,
			1
		)
	end

	-- Cette méthode permet d'ouvrir ou de fermer le panneau lorsqu'on le demande ; `byPad` : par le bouton de la manette.
	local function setOpen(value: boolean, byPad: boolean?)
		if open ~= value and folder:GetAttribute(BotConfig.AVAILABLE_ATTRIBUTE) == true then
			open, openedByPad = value, value and byPad == true
			focus = { row = 1, item = 1 }
			draw()
		end
	end

	-- Cette méthode permet de changer de bouton visé lorsque la croix de la manette est pressée.
	local function step(dx: number, dy: number): () -> ()
		return function()
			focus = BotMenu.move(rows, focus, dx, dy)
			draw()
		end
	end

	toggle.Activated:Connect(function()
		setOpen(not open)
	end)
	SelectButton.onHold(function()
		setOpen(not open, true)
	end)
	local keyInput = Instance.new("InputContext")
	keyInput.Name = "BotPanelKey"
	bindKey(keyInput, "Toggle", InputConfig.BOT_PANEL_KEY, function()
		if not UserInputService:GetFocusedTextBox() then
			setOpen(not open)
		end
	end)
	keyInput.Parent = ReplicatedStorage

	padInput.Name = "BotPanelGamepad"
	padInput.Enabled = false
	bindKey(padInput, "Up", Enum.KeyCode.DPadUp, step(0, -1))
	bindKey(padInput, "Down", Enum.KeyCode.DPadDown, step(0, 1))
	bindKey(padInput, "Left", Enum.KeyCode.DPadLeft, step(-1, 0))
	bindKey(padInput, "Right", Enum.KeyCode.DPadRight, step(1, 0))
	bindKey(padInput, "Activate", Enum.KeyCode.ButtonA, function()
		local row = rows[focus.row]
		if row and row.items[focus.item] then
			send(row.items[focus.item])
		end
	end)
	bindKey(padInput, "Close", Enum.KeyCode.ButtonB, function()
		setOpen(false)
	end)
	padInput.Parent = ReplicatedStorage

	-- Un clic ou un toucher ailleurs ferme le panneau ; ceux qu'il reçoit sont déjà traités par l'interface
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		local kind = input.UserInputType
		if not gameProcessed and (kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch) then
			setOpen(false)
		end
	end)

	folder.ChildAdded:Connect(draw)
	folder.ChildRemoved:Connect(draw)
	folder.AttributeChanged:Connect(function(attribute)
		draw()
		if attribute == BotConfig.EVICTED_ATTRIBUTE and hosted then
			notice.Visible = true
			task.delay(NOTICE_TIME, function()
				notice.Visible = false
			end)
		end
	end)
	bar:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		fit()
		draw()
	end)
	bar.Parent = playerGui
	screen.Parent = playerGui
	fit()
	draw()
end

return BotPanel
