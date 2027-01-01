-- Écrans du menu (issue #161) : le menu à l'arrivée, la sélection (aussi en pleine partie : « Changer », C, Select bref) et les commandes. Il
-- lit l'état que publie le serveur, enchaîne les écrans (Shared.Menus.MenuFlow), et prend souris, doigt, clavier et manette tant qu'un écran
-- est ouvert : le combat ne reçoit alors plus rien. Les demandes partent au serveur, qui décide. Voir docs/interface.md, « Menus ».
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Attendance = require(Shared.Attendance)
local AttendanceConfig = require(Shared.AttendanceConfig)
local BotConfig = require(Shared.Bots.BotConfig)
local CharacterChoice = require(Shared.CharacterChoice)
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local FocusMap = require(Shared.Menus.FocusMap)
local GameConfig = require(Shared.GameConfig)
local InputConfig = require(Shared.InputConfig)
local MenuConfig = require(Shared.Menus.MenuConfig)
local MenuFlow = require(Shared.Menus.MenuFlow)
local MenuLayout = require(Shared.Menus.MenuLayout)
local SelectionConfig = require(Shared.SelectionConfig)
local SelectionPlaces = require(Shared.Menus.SelectionPlaces)

local ChangeButton = require(script.Parent.ChangeButton)
local CommandsScreen = require(script.Parent.CommandsScreen)
local InputReader = require(script.Parent.Parent.InputReader)
local MenuKit = require(script.Parent.MenuKit)
local MenuScreen = require(script.Parent.MenuScreen)
local ScreenTypes = require(script.Parent.ScreenTypes)
local SelectButton = require(script.Parent.Parent.SelectButton)
local SelectScreen = require(script.Parent.SelectScreen)

local MenuController = {}

local GUI_NAME = "Menus"
-- Devant le HUD, les bulles et le panneau des bots
local DISPLAY_ORDER = 10
local BLOCKER = "Menus"
-- Un second clic aussi proche (double clic, tape nerveuse) n'annule pas la demande que le premier vient de faire
local DOUBLE_CLICK_TIME = 0.35
local Screens = MenuConfig.Screens
local OPENERS = {
	[Screens.Menu] = MenuScreen.open,
	[Screens.Select] = SelectScreen.open,
	[Screens.Commands] = CommandsScreen.open,
}
-- Ce que Roblox affiche par-dessus les écrans, caché tant qu'il y en a un
local COVERING = { Enum.CoreGuiType.PlayerList, Enum.CoreGuiType.Chat }

local flow: MenuFlow.State = MenuFlow.new()
local listeners: { () -> () } = {}
local openSelection: ((boolean) -> ())? = nil

-- Cette méthode permet de savoir si un écran est ouvert lorsqu'un autre module veut les touches ou la place.
function MenuController.isOpen(): boolean
	return flow.screen ~= nil
end

-- Cette méthode permet de suivre l'ouverture et la fermeture des écrans lorsqu'un module se cache derrière eux.
function MenuController.onChanged(callback: () -> ())
	table.insert(listeners, callback)
end

-- Cette méthode permet d'ouvrir la sélection depuis un autre panneau lorsqu'il y mène ; `byPad` : à la manette.
function MenuController.openSelection(byPad: boolean)
	if openSelection then
		openSelection(byPad)
	end
end

-- Cette méthode permet de lire l'entrée du joueur local dans la partie lorsqu'on dit ce qu'attend un changement de personnage.
local function delayFor(player: Player): string?
	if player:GetAttribute(SelectionConfig.HELD_ATTRIBUTE) ~= true then
		return nil
	end
	local match = ReplicatedStorage:FindFirstChild(CombatConfig.MATCH_FOLDER)
	local entry = match and match:FindFirstChild(CombatConfig.PLAYER_ID_PREFIX .. player.UserId)
	local lives = entry and entry:GetAttribute(CombatConfig.LIVES_ATTRIBUTE)
	local ended = match ~= nil and match:GetAttribute(CombatConfig.PHASE_ATTRIBUTE) == CombatConfig.PHASE_ENDED
	local model = player.Character
	local inPlay = model ~= nil and CollectionService:HasTag(model, GameConfig.FIGHTER_TAG)
	return CharacterChoice.delayOf(if typeof(lives) == "number" then lives else CombatConfig.LIVES, inPlay, ended)
end

-- Cette méthode permet de lire un attribut texte lorsqu'il a pu ne pas encore arriver.
local function textOf(instance: Instance, name: string, default: string): string
	local value = instance:GetAttribute(name)
	return if typeof(value) == "string" then value else default
end

-- Cette méthode permet de lire la place d'un joueur ou d'un bot lorsqu'on le range dans la sélection.
local function seatOf(instance: Instance, name: string): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then math.clamp(value, 1, #GameConfig.PLAYER_COLORS) else 1
end

-- Cette méthode permet de lire les bots choisis lorsqu'on affiche la sélection.
local function readBots(folder: Instance?): { SelectionPlaces.Bot }
	local bots = {}
	local entries: { Instance } = if folder then folder:GetChildren() else {}
	for _, entry in entries do
		table.insert(bots, {
			id = entry.Name,
			seat = seatOf(entry, BotConfig.SEAT_ATTRIBUTE),
			name = textOf(entry, BotConfig.NAME_ATTRIBUTE, entry.Name),
			character = textOf(entry, BotConfig.CHARACTER_ATTRIBUTE, GameConfig.DEFAULT_CHARACTER),
			level = textOf(entry, BotConfig.LEVEL_ATTRIBUTE, BotConfig.DEFAULT_LEVEL),
		})
	end
	table.sort(bots, function(first, second)
		return first.seat < second.seat
	end)
	return bots
end

-- Cette méthode permet de créer une action et ses touches lorsqu'on branche les commandes d'un écran.
local function bind(context: InputContext, name: string, keys: { Enum.KeyCode }, callback: () -> ())
	local action = Instance.new("InputAction")
	action.Name = name
	action.Type = Enum.InputActionType.Bool
	action.Parent = context
	for _, key in keys do
		local binding = Instance.new("InputBinding")
		binding.KeyCode = key
		binding.Parent = action
	end
	action.Pressed:Connect(callback)
end

-- Cette méthode permet de cacher ce que Roblox pose sur l'image tant qu'un écran est ouvert, puis de le rendre comme il était.
local function newCover(): (boolean) -> ()
	local before: { [Enum.CoreGuiType]: boolean } = {}
	local covered = false
	return function(value: boolean)
		if value == covered then
			return
		end
		covered = value
		for _, kind in COVERING do
			if value then
				before[kind] = StarterGui:GetCoreGuiEnabled(kind)
				StarterGui:SetCoreGuiEnabled(kind, false)
			elseif before[kind] then
				StarterGui:SetCoreGuiEnabled(kind, true)
			end
		end
	end
end

-- Cette méthode permet d'ouvrir le menu lorsque le client démarre, puis de tenir les écrans à jour.
function MenuController.start()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.DisplayOrder = DISPLAY_ORDER
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	local safe = Instance.new("ScreenGui")
	safe.Name = GUI_NAME .. "Safe"
	safe.ResetOnSpawn = false
	safe.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	safe.Parent = playerGui
	-- Message de celui qui attend la prochaine partie
	local notice = Instance.new("ScreenGui")
	notice.Name = GUI_NAME .. "Notice"
	notice.ResetOnSpawn = false
	notice.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	notice.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	notice.Enabled = false
	notice.Parent = playerGui

	local screen: ScreenTypes.Screen? = nil
	local shownScreen: string? = nil
	local canvas: ScreenTypes.Canvas? = nil
	local cover = newCover()
	-- Dernière commande venue de la manette : ses rappels s'affichent, même si Roblox croit encore le joueur au clavier
	local usesPad = false
	-- Demande envoyée dont le serveur n'a pas encore publié l'effet
	local asked: string? = nil
	local picked, pickedAt = "", 0
	-- Place du joueur sur l'écran ouvert
	local shownSeat = 0
	local input = Instance.new("InputContext")
	local botFolder: Instance? = nil
	local remotes: { [string]: RemoteEvent } = {}
	local render: () -> ()

	-- Cette méthode permet de donner l'appareil dont se sert le joueur lorsqu'on affiche les rappels.
	local function device(): string
		local preferred = UserInputService.PreferredInput
		if usesPad or preferred == Enum.PreferredInput.Gamepad then
			return "Gamepad"
		end
		return if preferred == Enum.PreferredInput.Touch then "Touch" else "Keyboard"
	end

	-- Cette méthode permet de savoir si le joueur est dans la partie (ou l'attend), demande en route comprise.
	local function isInside(): boolean
		if asked then
			return asked == AttendanceConfig.Actions.Play
		end
		local state = player:GetAttribute(AttendanceConfig.STATE_ATTRIBUTE)
		return state ~= nil and state ~= Attendance.States.Menu
	end

	-- Cette méthode permet de réunir ce que montrent les écrans lorsque l'état publié change.
	local function readView(): ScreenTypes.View
		local inside = isInside()
		local seats = #GameConfig.PLAYER_COLORS
		local players: { SelectionPlaces.Player }, crowd = {}, 0
		for _, other in Players:GetPlayers() do
			if other:GetAttribute(AttendanceConfig.STATE_ATTRIBUTE) == Attendance.States.Playing then
				crowd += 1
				if other ~= player then
					table.insert(players, {
						seat = seatOf(other, AttendanceConfig.SEAT_ATTRIBUTE),
						name = other.DisplayName,
						character = textOf(other, SelectionConfig.PLAYED_ATTRIBUTE, GameConfig.DEFAULT_CHARACTER),
					})
				end
			end
		end
		local seat = seatOf(player, AttendanceConfig.SEAT_ATTRIBUTE)
		local allowed = player:GetAttribute(BotConfig.ALLOWED_ATTRIBUTE) ~= false
		local behavior = if botFolder then botFolder:GetAttribute(BotConfig.BEHAVIOR_ATTRIBUTE) else nil
		local fights = if inside
			then behavior == BotConfig.Behaviors.Fight
			else flow.intent == AttendanceConfig.Intents.Combat
		local current = device()
		return {
			focus = flow.focus,
			showFocus = current ~= "Touch",
			device = current,
			seat = seat,
			crowd = crowd,
			seats = seats,
			trainable = allowed,
			inside = inside,
			scene = {
				me = {
					seat = seat,
					name = player.DisplayName,
					character = textOf(player, SelectionConfig.PLAYED_ATTRIBUTE, GameConfig.DEFAULT_CHARACTER),
					requested = player:GetAttribute(SelectionConfig.REQUESTED_ATTRIBUTE) :: string?,
					delay = delayFor(player),
					inside = inside,
					waiting = player:GetAttribute(AttendanceConfig.STATE_ATTRIBUTE) == Attendance.States.Waiting,
				},
				players = players,
				bots = readBots(botFolder),
				allowed = allowed,
				fights = fights,
				seats = seats,
			},
		}
	end

	-- Cette méthode permet de changer l'état des écrans lorsqu'une commande l'a demandé, et d'envoyer la demande qui va avec.
	local function follow(following: MenuFlow.State, request: MenuFlow.Request?)
		flow = following
		if request then
			asked = request.action
			local remote = remotes[AttendanceConfig.REMOTE]
			if remote then
				remote:FireServer(request.action, request.intent)
			end
		end
		render()
	end

	-- Cette méthode permet de décrire la situation du joueur lorsqu'une commande change d'écran.
	local function scene(): MenuFlow.Scene
		return { inside = isInside(), trainable = player:GetAttribute(BotConfig.ALLOWED_ATTRIBUTE) ~= false }
	end

	-- Cette méthode permet d'exécuter un bouton lorsqu'il est activé, par n'importe quel appareil.
	local function activate(id: string)
		if id == MenuLayout.BACK then
			follow(MenuFlow.back(flow, scene()))
			return
		end
		local request = if flow.screen == Screens.Select then SelectionPlaces.request(id, readView().scene) else nil
		if not request then
			follow(MenuFlow.activate(flow, id, scene()))
			return
		end
		flow.focus = if FocusMap.find((screen :: ScreenTypes.Screen).items(), id) then id else flow.focus
		usesPad = usesPad and UserInputService.PreferredInput ~= Enum.PreferredInput.Touch
		if request.bot then
			local remote = remotes[BotConfig.REMOTE]
			if remote then
				remote:FireServer(request.action, request.value, request.detail)
			end
		elseif id ~= picked or os.clock() - pickedAt >= DOUBLE_CLICK_TIME then
			picked, pickedAt = id, os.clock()
			local remote = remotes[SelectionConfig.REMOTE]
			if remote then
				remote:FireServer(request.value)
			end
		end
		render()
	end

	-- Cette méthode permet de sélectionner un bouton lorsque la souris passe dessus.
	local function hover(id: string)
		if flow.focus ~= id then
			usesPad = false
			flow.focus = id
			render()
		end
	end

	-- Cette méthode permet de déplacer la sélection lorsqu'une direction est demandée.
	local function step(dx: number, dy: number, byPad: boolean)
		usesPad = byPad
		if screen then
			flow.focus = FocusMap.move(screen.items(), flow.focus, dx, dy)
			render()
		end
	end

	-- Cette méthode permet de mesurer l'écran lorsqu'on ouvre un écran ou que la fenêtre change.
	local function measure(): ScreenTypes.Canvas?
		local size, corner = safe.AbsoluteSize, safe.AbsolutePosition - gui.AbsolutePosition
		if size.X <= 0 or size.Y <= 0 then
			return nil
		end
		local rect = { x = corner.X, y = corner.Y, width = size.X, height = size.Y }
		-- Ce que Roblox laisse dans sa barre commence après ses boutons
		local taken = math.max(GuiService.TopbarInset.Min.X, 0)
		return MenuLayout.canvas(rect, UserInputService.PreferredInput == Enum.PreferredInput.Touch, taken)
	end

	-- Cette méthode permet de construire l'écran demandé lorsqu'il change, ou que la fenêtre change de taille (alors sans mouvement).
	local function build(name: string, area: ScreenTypes.Canvas, view: ScreenTypes.View)
		gui:ClearAllChildren()
		local backdrop = Instance.new("Frame")
		backdrop.Name = "Backdrop"
		backdrop.BackgroundColor3 = MenuKit.INK
		backdrop.BorderSizePixel = 0
		backdrop.Size = UDim2.fromScale(1, 1)
		-- Un clic à côté des boutons ne va pas au jeu
		backdrop.Active = true
		backdrop.Parent = gui
		local root = Instance.new("Frame")
		root.Name = name
		root.BackgroundTransparency = 1
		root.BorderSizePixel = 0
		root.Position = UDim2.fromOffset(area.left, area.top)
		root.Size = UDim2.fromOffset(area.width, area.height)
		root.ZIndex = 2
		local scale = Instance.new("UIScale")
		scale.Scale = area.scale
		scale.Parent = root
		root.Parent = gui
		MenuKit.setStill(name == shownScreen)
		screen = OPENERS[name](root, area, { activate = activate, focus = hover }, view)
		MenuKit.setStill(false)
		if GuiService.ReducedMotionEnabled and name ~= shownScreen then
			local veil = backdrop:Clone()
			veil.Name = "Veil"
			veil.Active = false
			veil.ZIndex = 3
			veil.Parent = gui
			local info = TweenInfo.new(MenuConfig.Motion.REDUCED_FADE, Enum.EasingStyle.Linear)
			TweenService:Create(veil, info, { BackgroundTransparency = 1 }):Play()
		end
	end

	-- Cette méthode permet d'afficher le message de celui qui attend lorsque le serveur l'a mis en attente.
	local function drawNotice(waiting: boolean)
		if notice.Enabled == waiting then
			return
		end
		notice.Enabled = waiting
		notice:ClearAllChildren()
		if waiting then
			local text = MenuConfig.TEXTS.Waiting
			local size, height = 18, 34
			local width = (utf8.len(text) or 0) * size * 0.58 + 50
			local place =
				{ x = (notice.AbsoluteSize.X - width) / 2, y = 10, width = width, height = height, size = size }
			local band = MenuKit.band(notice, place, text, { outline = 0, padding = 0, center = true })
			band.paint(MenuKit.INK, MenuKit.YELLOW, MenuKit.INK)
		end
	end

	-- Cette méthode permet de mettre l'écran, le bouton et les commandes en accord avec l'état lorsqu'il change.
	render = function()
		local view = readView()
		local name = flow.screen
		local area = canvas
		if name and area then
			-- Sa place est arrivée après l'ouverture, ou a changé : tout est à sa couleur
			if name ~= shownScreen or not screen or view.seat ~= shownSeat then
				if not flow.focus and name == Screens.Select then
					flow.focus = SelectionPlaces.Prefixes.Pick .. SelectionPlaces.chosen(view.scene.me)
				end
				view.focus = flow.focus
				shownSeat = view.seat
				build(name, area, view)
			end
			local current = screen :: ScreenTypes.Screen
			local before = FocusMap.find(current.items(), flow.focus)
			if name == shownScreen then
				current.update(view)
			end
			local kept = FocusMap.keep(current.items(), before, flow.focus, nil)
			if kept ~= flow.focus then
				flow.focus = kept
				view.focus = kept
				current.update(view)
			end
		elseif not name and screen then
			gui:ClearAllChildren()
			screen = nil
		end
		local changed = shownScreen ~= name
		shownScreen = name
		gui.Enabled = name ~= nil
		input.Enabled = name ~= nil
		if changed then
			InputReader.setBlocked(name ~= nil, BLOCKER)
			cover(name ~= nil)
			for _, callback in listeners do
				callback()
			end
		end
		drawNotice(name == nil and view.scene.me.waiting)
		local character = CharacterRegistry.find(SelectionPlaces.chosen(view.scene.me)) :: CharacterTypes.Character
		ChangeButton.update(name == nil and view.inside, character, MenuKit.seatColor(view.seat), view.device)
	end

	-- Cette méthode permet de refaire l'écran ouvert lorsque la fenêtre ou l'appareil change sa mise en page.
	local function fit()
		local before = canvas
		local now = measure()
		canvas = now
		if not now then
			return
		end
		local same = before ~= nil
		for key, value in now :: any do
			-- Les boutons de Roblox changent de largeur avec l'appareil : seul le titre des commandes en dépend
			local matters = key ~= "corner" or flow.screen == Screens.Commands
			same = same and (not matters or (before :: any)[key] == value)
		end
		if not same then
			screen = nil
			render()
		end
	end

	-- Cette méthode permet d'ouvrir ou de refermer la sélection lorsque « Changer » est demandé.
	local function toggle(byPad: boolean)
		usesPad = byPad
		follow(MenuFlow.toggle(flow, scene()))
	end
	openSelection = function(byPad: boolean)
		if not flow.screen then
			toggle(byPad)
		end
	end

	input.Name = "MenuInput"
	input.Priority = MenuConfig.INPUT_PRIORITY
	input.Sink = true
	input.Enabled = false
	for index, list in { MenuConfig.KEYS, MenuConfig.BUTTONS } do
		local byPad = index == 2
		local prefix = if byPad then "Pad" else "Key"
		for name, direction in { Up = { 0, -1 }, Down = { 0, 1 }, Left = { -1, 0 }, Right = { 1, 0 } } do
			bind(input, prefix .. name, list[name], function()
				step(direction[1], direction[2], byPad)
			end)
		end
		bind(input, prefix .. "Confirm", list.Confirm, function()
			usesPad = byPad
			if flow.focus then
				activate(flow.focus)
			end
		end)
		bind(input, prefix .. "Back", list.Back, function()
			usesPad = byPad
			follow(MenuFlow.back(flow, scene()))
		end)
	end
	local stick = Instance.new("InputAction")
	stick.Name = "Stick"
	stick.Type = Enum.InputActionType.Direction2D
	stick.Parent = input
	local stickBinding = Instance.new("InputBinding")
	stickBinding.KeyCode = Enum.KeyCode.Thumbstick1
	stickBinding.Parent = stick
	input.Parent = ReplicatedStorage

	-- Stick tenu : la sélection avance d'un bouton, puis se répète
	local held, nextStep = false, 0
	RunService.Heartbeat:Connect(function()
		if not flow.screen then
			-- Déjà penché à l'ouverture (le joueur courait) : il doit d'abord revenir au centre
			held, nextStep = true, math.huge
			return
		end
		local value = stick:GetState() :: Vector2
		local size = math.max(math.abs(value.X), math.abs(value.Y))
		local STICK = MenuConfig.STICK
		if size < (if held then STICK.release else STICK.press) then
			held = false
		elseif not held or os.clock() >= nextStep then
			nextStep = os.clock() + (if held then STICK.period else STICK.delay)
			held = true
			if math.abs(value.X) > math.abs(value.Y) then
				step(math.sign(value.X), 0, true)
			else
				step(0, -math.sign(value.Y), true)
			end
		end
	end)

	local keyInput = Instance.new("InputContext")
	keyInput.Name = "SelectionKey"
	bind(keyInput, "Toggle", { InputConfig.SELECTION_KEY }, function()
		if not UserInputService:GetFocusedTextBox() then
			toggle(false)
		end
	end)
	keyInput.Parent = ReplicatedStorage
	SelectButton.onBrief(function()
		toggle(true)
	end)
	ChangeButton.start(playerGui, function()
		toggle(false)
	end)

	gui.Parent = playerGui
	fit()
	safe:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	safe:GetPropertyChangedSignal("AbsolutePosition"):Connect(fit)
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(fit)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		usesPad = false
		fit()
		render()
	end)

	-- Cette méthode permet de tout relire lorsque l'état publié change : une seule fois par image, le serveur en change plusieurs à la suite.
	local pending = false
	local function refresh()
		if not pending then
			pending = true
			task.defer(function()
				pending = false
				render()
			end)
		end
	end
	-- Cette méthode permet de suivre un joueur lorsqu'il arrive.
	local function watch(other: Player)
		other.AttributeChanged:Connect(function(name)
			if other == player and name == AttendanceConfig.STATE_ATTRIBUTE and asked then
				local inside = player:GetAttribute(name) ~= Attendance.States.Menu
				if inside == (asked == AttendanceConfig.Actions.Play) then
					asked = nil
				end
			end
			refresh()
		end)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(refresh)
	for _, other in Players:GetPlayers() do
		watch(other)
	end

	-- Le menu est déjà là : ce que publie le serveur peut arriver après
	for _, name in { AttendanceConfig.REMOTE, SelectionConfig.REMOTE, BotConfig.REMOTE } do
		task.spawn(function()
			local remote = ReplicatedStorage:WaitForChild(name) :: RemoteEvent
			remotes[name] = remote
			-- « Jouer » pressé avant
			if name == AttendanceConfig.REMOTE and asked == AttendanceConfig.Actions.Play then
				remote:FireServer(asked, flow.intent)
			end
		end)
	end
	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild(BotConfig.FOLDER)
		botFolder = folder
		folder.AttributeChanged:Connect(refresh)
		-- Cette méthode permet de suivre un bot lorsqu'il est choisi.
		local function add(entry: Instance)
			entry.AttributeChanged:Connect(refresh)
			refresh()
		end
		folder.ChildAdded:Connect(add)
		folder.ChildRemoved:Connect(refresh)
		for _, entry in folder:GetChildren() do
			add(entry)
		end
	end)
	task.spawn(function()
		local match = ReplicatedStorage:WaitForChild(CombatConfig.MATCH_FOLDER)
		match:GetAttributeChangedSignal(CombatConfig.PHASE_ATTRIBUTE):Connect(refresh)
		-- Cette méthode permet de suivre les vies du joueur local lorsqu'il entre dans la partie : elles disent ce qu'attend un changement.
		local function add(entry: Instance)
			if entry.Name == CombatConfig.PLAYER_ID_PREFIX .. player.UserId then
				entry:GetAttributeChangedSignal(CombatConfig.LIVES_ATTRIBUTE):Connect(refresh)
			end
		end
		match.ChildAdded:Connect(add)
		for _, entry in match:GetChildren() do
			add(entry)
		end
	end)
end

return MenuController
