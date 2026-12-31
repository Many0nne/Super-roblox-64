-- Bots d'entraînement en jeu (issues #145, #161) : le bouton « Bots » à gauche de la barre du haut, et le panneau qu'il ouvre dessous : ce que
-- font les bots, leurs dégâts, et l'accès à la sélection, où on les choisit. Souris, doigt, touche R, et Select tenu à la manette. Il n'envoie
-- que des demandes et montre ce que le serveur publie (Server.Bots.BotService) ; contenu et places : Shared.Bots.BotMenu. Voir docs/bots.md.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Attendance = require(Shared.Attendance)
local AttendanceConfig = require(Shared.AttendanceConfig)
local BotConfig = require(Shared.Bots.BotConfig)
local BotMenu = require(Shared.Bots.BotMenu)
local CharacterTypes = require(Shared.Characters.Types)
local HudConfig = require(Shared.HudConfig)
local InputConfig = require(Shared.InputConfig)
local ShapeGeometry = require(Shared.ShapeGeometry)

local InputReader = require(script.Parent.InputReader)
local InterfaceShapes = require(script.Parent.InterfaceShapes)
local MenuController = require(script.Parent.Menus.MenuController)
local MenuKit = require(script.Parent.Menus.MenuKit)
local SelectButton = require(script.Parent.SelectButton)
local TopbarButton = require(script.Parent.Menus.TopbarButton)

local BotPanel = {}

local GUI_NAME = "BotPanel"
local BLOCKER = "Bots"
-- Sous les bulles des combattants hors de l'image (Client.BubbleDisplay) : le panneau ne les cache jamais
local PANEL_ORDER = -2
-- Écart avec le bord de l'écran et la barre du haut
local SCREEN_GAP = 8
-- Hauteur d'écran à partir de laquelle le panneau est à sa taille, la plus petite échelle, et celle d'un bouton au doigt (44 points)
local FULL_HEIGHT, SMALLEST, SMALLEST_TOUCH = 1080, 0.68, 44 / 48
local BUTTON_TEXT = "BOTS"
local NOTICE = "UN AUTRE JOUEUR ARRIVE : LES BOTS S'EN VONT"
local NOTICE_TIME = 5
local DISABLED_SHADE = 0.45

-- Tête de robot du bouton, dans un carré de 100 (Characters.Types.PortraitShape)
local ROBOT: { CharacterTypes.PortraitShape } = {
	{ x = 50, y = 12, w = 6, h = 16, color = { 92, 98, 114 } },
	{ x = 50, y = 8, w = 14, h = 12, color = { 226, 88, 88 }, round = 0.5 },
	{ x = 50, y = 54, w = 72, h = 62, color = { 92, 98, 114 }, round = 0.2 },
	{ x = 34, y = 47, w = 16, h = 16, color = { 174, 243, 253 }, round = 0.5 },
	{ x = 66, y = 47, w = 16, h = 16, color = { 174, 243, 253 }, round = 0.5 },
	{ x = 50, y = 71, w = 36, h = 7, color = { 27, 27, 30 } },
}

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

-- Cette méthode permet de créer un écran d'interface du panneau lorsque le client démarre.
local function createGui(name: string, playerGui: Instance): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = PANEL_ORDER
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Enabled = false
	gui.Parent = playerGui
	return gui
end

-- Cette méthode permet d'afficher le bouton et son panneau lorsque le client démarre, puis de les tenir à jour : état publié par le
-- serveur, place libre à l'écran, type de commandes utilisé.
function BotPanel.start()
	local player = Players.LocalPlayer
	local folder = ReplicatedStorage:WaitForChild(BotConfig.FOLDER)
	local remote = ReplicatedStorage:WaitForChild(BotConfig.REMOTE) :: RemoteEvent
	local playerGui = player:WaitForChild("PlayerGui")

	local screen = createGui(GUI_NAME, playerGui)
	local notice = createGui(GUI_NAME .. "Notice", playerGui)

	-- Panneau ouvert, et ouvert par le bouton Select : il se parcourt alors à la manette, même si Roblox croit encore le joueur au
	-- clavier (PreferredInput ne change pas au premier bouton pressé)
	local open, openedByPad = false, false
	-- Il a eu des bots en jeu : le message de leur départ le concerne, pas celui qui arrive
	local hosted = false
	local focus: BotMenu.Focus = { row = 1, item = 1 }
	local rows: { BotMenu.Row } = {}
	local padInput = Instance.new("InputContext")
	local draw: () -> ()
	local toggle: TopbarButton.Button

	-- Cette méthode permet de savoir si le joueur peut ouvrir le panneau : en jeu, seul, sans écran ouvert.
	local function isAvailable(): boolean
		return player:GetAttribute(BotConfig.ALLOWED_ATTRIBUTE) == true
			and player:GetAttribute(AttendanceConfig.STATE_ATTRIBUTE) == Attendance.States.Playing
			and not MenuController.isOpen()
	end

	-- Cette méthode permet de savoir si le panneau se parcourt à la manette à cet instant.
	local function usesGamepad(): boolean
		return UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
	end

	-- Cette méthode permet d'ouvrir ou de fermer le panneau lorsqu'on le demande ; `byPad` : par le bouton de la manette.
	local function setOpen(value: boolean, byPad: boolean?)
		if open ~= value and isAvailable() then
			open, openedByPad = value, value and byPad == true
			focus = { row = 1, item = 1 }
			draw()
		end
	end

	-- Cette méthode permet d'exécuter un bouton lorsqu'il est activé : envoyer sa demande, ou ouvrir la sélection.
	local function send(item: BotMenu.Item)
		if item.opens then
			MenuController.openSelection(openedByPad or usesGamepad())
		elseif item.enabled then
			remote:FireServer(item.action, item.value)
		end
	end

	-- Cette méthode permet de dessiner un bouton du panneau lorsque ses lignes changent.
	local function drawItem(parent: Instance, item: BotMenu.Item, place: BotMenu.Band, focused: boolean)
		local band = MenuKit.band(parent, place, item.text, { outline = 5, padding = 0, center = true })
		local background = if item.opens
			then MenuKit.SECONDARY
			elseif item.selected then MenuKit.YELLOW
			else MenuKit.WHITE
		local color = if item.opens then MenuKit.WHITE else MenuKit.INK
		if not item.enabled then
			background = MenuKit.shade(background, DISABLED_SHADE)
		end
		band.outline.frame.Visible = focused
		band.paint(background, color, MenuKit.RED)
		band.frame.Name = item.text
		band.frame.ZIndex = if focused then 3 else 2
		if item.opens then
			local size = place.size * 0.75
			local label = band.label :: TextLabel
			label.Position -= UDim2.fromOffset(size * 0.8, 0)
			local x = place.width - ShapeGeometry.lean(place.height) - size * 0.9
			MenuKit.arrow(band.frame, x, place.height / 2, size, 0, MenuKit.YELLOW, 4)
		end
		-- Du milieu d'un biais au milieu de l'autre : deux boutons voisins ne se recouvrent pas
		local slant = ShapeGeometry.lean(place.height)
		local zone =
			{ id = item.text, x = place.x + slant / 2, y = place.y, width = place.width - slant, height = place.height }
		MenuKit.hit(parent, zone, 5, function()
			send(item)
		end)
	end

	-- Cette méthode permet de donner l'échelle du panneau lorsqu'il se dessine : sa taille sur un grand écran, moins sur un petit.
	local function scaleFor(width: number, compact: boolean): number
		local area = screen.AbsoluteSize
		local room = (area.X - 2 * SCREEN_GAP) / width
		if compact then
			return math.min(room, 1.3)
		end
		local least = if UserInputService.PreferredInput == Enum.PreferredInput.Touch then SMALLEST_TOUCH else SMALLEST
		return math.min(math.clamp(area.Y / FULL_HEIGHT, least, 1), room)
	end

	-- Cette méthode permet de dessiner le panneau lorsqu'il est ouvert.
	local function drawPanel(pad: boolean)
		local area = screen.AbsoluteSize
		local compact = math.min(area.X, area.Y) < HudConfig.COMPACT_BELOW
		rows = BotMenu.rows({
			count = folder:GetAttribute(BotConfig.COUNT_ATTRIBUTE) or 0,
			behavior = folder:GetAttribute(BotConfig.BEHAVIOR_ATTRIBUTE) or BotConfig.DEFAULT_BEHAVIOR,
			percent = folder:GetAttribute(BotConfig.PERCENT_ATTRIBUTE) or 0,
		})
		focus = BotMenu.clamp(rows, focus)
		local layout = BotMenu.layout(rows, compact)
		local scale = scaleFor(layout.band.width, compact)
		-- Sous son bouton, sans sortir de l'écran
		local left = if compact then SCREEN_GAP / 2 else toggle.gui.AbsolutePosition.X - screen.AbsolutePosition.X - 30
		left = math.clamp(
			left,
			SCREEN_GAP / 2,
			math.max(area.X - layout.band.width * scale - SCREEN_GAP / 2, SCREEN_GAP / 2)
		)
		local panel = InterfaceShapes.holder(
			screen,
			left,
			if compact then 0 else SCREEN_GAP,
			layout.band.width,
			layout.band.height
		)
		panel.Name = "Panel"
		panel.Active = true
		local uiScale = Instance.new("UIScale")
		uiScale.Scale = scale
		uiScale.Parent = panel
		InterfaceShapes.band(panel, 0, 0, layout.band.width, layout.band.height, MenuKit.INK)
		for index, row in rows do
			local title = layout.titles[index]
			MenuKit.text(panel, {
				text = row.title,
				size = title.size,
				x = title.x,
				y = title.y + title.height / 2,
				color = MenuKit.YELLOW,
				layer = 2,
			})
			for rank, item in row.items do
				drawItem(panel, item, layout.items[index][rank], pad and focus.row == index and focus.item == rank)
			end
		end
		if pad and not compact then
			local hints = {
				{ text = "CHOISIR", key = Enum.KeyCode.Return, pad = Enum.KeyCode.ButtonA, id = "" },
				{ text = "FERMER", key = Enum.KeyCode.Backspace, pad = Enum.KeyCode.ButtonB, id = "" },
			}
			MenuKit.hints(panel, { x = 0, y = layout.band.height + 38, size = 26 }, hints, "Gamepad")
		end
	end

	-- Cette méthode permet de redessiner le bouton et le panneau lorsque l'état, la place ou la commande change.
	draw = function()
		local available = isAvailable()
		-- Plus seul, ou au menu : fermé pour de bon, il ne se rouvre pas de lui-même en plein combat
		open, openedByPad = open and available, openedByPad and available
		local count = folder:GetAttribute(BotConfig.COUNT_ATTRIBUTE) or 0
		local playing = player:GetAttribute(AttendanceConfig.STATE_ATTRIBUTE) == Attendance.States.Playing
		local allowed = player:GetAttribute(BotConfig.ALLOWED_ATTRIBUTE) == true
		if not playing or (allowed and count == 0) then
			-- Il est parti, ou les a retirés lui-même
			hosted = false
		elseif allowed then
			hosted = true
		end
		local pad = open and (openedByPad or usesGamepad())
		local keyboard = UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
		TopbarButton.update(toggle, {
			shown = available,
			shapes = ROBOT,
			color = MenuKit.WHITE,
			key = if keyboard then UserInputService:GetStringForKeyCode(InputConfig.BOT_PANEL_KEY) else "",
			open = open,
		})
		padInput.Enabled = pad
		InputReader.setBlocked(pad, BLOCKER)
		screen.Enabled = open
		screen:ClearAllChildren()
		if open then
			drawPanel(pad)
		end
	end

	-- Cette méthode permet de changer de bouton visé lorsque la croix de la manette est pressée.
	local function step(dx: number, dy: number): () -> ()
		return function()
			focus = BotMenu.move(rows, focus, dx, dy)
			draw()
		end
	end

	-- Cette méthode permet de dire que les bots s'en vont lorsqu'un autre joueur entre dans la partie.
	local function drawNotice()
		notice:ClearAllChildren()
		local size, height = 18, 34
		local width = (utf8.len(NOTICE) or 0) * size * 0.58 + 50
		local scale = math.min((notice.AbsoluteSize.X - 2 * SCREEN_GAP) / width, 1)
		local place = {
			x = (notice.AbsoluteSize.X - width * scale) / 2,
			y = SCREEN_GAP,
			width = width * scale,
			height = height,
			size = size * scale,
		}
		local band = MenuKit.band(notice, place, NOTICE, { outline = 0, padding = 0, center = true })
		band.paint(MenuKit.INK, MenuKit.YELLOW, MenuKit.INK)
		notice.Enabled = true
		task.delay(NOTICE_TIME, function()
			notice.Enabled = false
		end)
	end

	toggle = TopbarButton.create(playerGui, "Bots", BUTTON_TEXT, 0, function()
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

	folder.AttributeChanged:Connect(function(attribute)
		if attribute == BotConfig.EVICTED_ATTRIBUTE and hosted then
			hosted = false
			drawNotice()
		end
		draw()
	end)
	player:GetAttributeChangedSignal(BotConfig.ALLOWED_ATTRIBUTE):Connect(function()
		draw()
	end)
	player:GetAttributeChangedSignal(AttendanceConfig.STATE_ATTRIBUTE):Connect(function()
		draw()
	end)
	MenuController.onChanged(function()
		draw()
	end)
	screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		draw()
	end)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		draw()
	end)
	draw()
end

return BotPanel
