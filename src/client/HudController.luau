-- HUD du combat : un bloc par combattant (Client.HudPanel) en bas de l'écran ; entre deux parties, le vainqueur et le compte à
-- rebours. Tout vient de l'état de la partie que le serveur tient dans ReplicatedStorage (CombatConfig.MATCH_FOLDER) : le HUD n'en
-- décide rien. Voir docs/interface.md.
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CameraFraming = require(Shared.CameraFraming)
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local GameConfig = require(Shared.GameConfig)
local HudConfig = require(Shared.HudConfig)
local HudLayout = require(Shared.HudLayout)

local HudPanel = require(script.Parent.HudPanel)

local HudController = {}

local GUI_NAME = "CombatHud"
-- Bandeau de fin de partie
local BANNER_COLOR = Color3.fromRGB(18, 20, 26)
local BANNER_TRANSPARENCY = 0.25
local TEXT_COLOR = Color3.new(1, 1, 1)
local MUTED_COLOR = Color3.fromRGB(150, 154, 165)

-- Rangée des blocs, et repère qui couvre tout l'écran, encoches comprises
local panelRow: Frame? = nil
local fullScreen: ScreenGui? = nil

-- Cette méthode permet de relever l'écran lorsque la caméra se cadre : l'image entière et ce que les panneaux en couvrent. Mesuré
-- à l'écran, car `Camera.ViewportSize` ne compte pas les marges de sécurité d'un téléphone. nil tant que le HUD n'est pas là.
function HudController.screen(): CameraFraming.Screen?
	local row, screen = panelRow, fullScreen
	if not row or not screen then
		return nil
	end
	local size = screen.AbsoluteSize
	local bottom = screen.AbsolutePosition.Y + size.Y
	return { width = size.X, height = size.Y, covered = bottom - row.AbsolutePosition.Y }
end

-- Cette méthode permet de créer un texte du bandeau de fin lorsqu'il est assemblé.
local function createLabel(parent: Instance, size: UDim2, position: UDim2, textSize: number, font: Enum.Font): TextLabel
	local label = Instance.new("TextLabel")
	label.Size = size
	label.Position = position
	label.BackgroundTransparency = 1
	label.TextColor3 = TEXT_COLOR
	label.TextSize = textSize
	label.Font = font
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Parent = parent
	return label
end

-- Cette méthode permet de lire ce qu'un bloc doit montrer lorsque l'entrée d'un combattant change ; `character` : celui qu'il joue.
local function readEntry(entry: Instance, character: CharacterTypes.Character): HudPanel.Content
	local name = entry:GetAttribute(CombatConfig.NAME_ATTRIBUTE)
	local percent = entry:GetAttribute(CombatConfig.PERCENT_ATTRIBUTE)
	local lives = entry:GetAttribute(CombatConfig.LIVES_ATTRIBUTE)
	local color = entry:GetAttribute(CombatConfig.COLOR_ATTRIBUTE)
	local folder = entry.Parent
	return {
		name = if typeof(name) == "string" then name else entry.Name,
		color = if typeof(color) == "Color3" then color else TEXT_COLOR,
		fighter = {
			percent = if typeof(percent) == "number" then percent else 0,
			lives = if typeof(lives) == "number" then lives else 0,
			training = folder ~= nil and folder:GetAttribute(CombatConfig.TRAINING_ATTRIBUTE) == true,
		},
		character = character,
	}
end

-- Cette méthode permet de suivre le personnage joué par chaque combattant lorsqu'un modèle entre en jeu ou en change : `callback` reçoit
-- l'identifiant du combattant et son personnage. Un éliminé n'a plus de modèle : le HUD garde le dernier connu.
local function watchCharacters(callback: (string, CharacterTypes.Character) -> ())
	-- Modèles déjà suivis : un bot perd et reprend son tag à chaque vie, sur le même modèle
	local watched: { [Instance]: boolean } = {}
	-- Cette méthode permet de suivre un modèle lorsqu'il reçoit le tag des combattants.
	local function add(model: Instance)
		-- Cette méthode permet de transmettre le personnage lorsqu'un attribut du modèle arrive ou change.
		local function read()
			local id = model:GetAttribute(CombatConfig.COMBATANT_ATTRIBUTE)
			if typeof(id) == "string" then
				callback(id, CharacterRegistry.of(model))
			end
		end
		if watched[model] then
			read()
			return
		end
		watched[model] = true
		model.Destroying:Connect(function()
			watched[model] = nil
		end)
		model:GetAttributeChangedSignal(CombatConfig.COMBATANT_ATTRIBUTE):Connect(read)
		model:GetAttributeChangedSignal(CombatConfig.CHARACTER_ATTRIBUTE):Connect(read)
		read()
	end
	CollectionService:GetInstanceAddedSignal(GameConfig.FIGHTER_TAG):Connect(add)
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		add(model)
	end
end

-- Cette méthode permet d'afficher le HUD lorsque le client démarre : une rangée de blocs en bas de l'écran, tenue à jour à chaque
-- changement de l'état de la partie, et le bandeau de fin de partie.
function HudController.start()
	local folder = ReplicatedStorage:WaitForChild(CombatConfig.MATCH_FOLDER)

	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	-- Chaque bloc range ses propres calques, sans se mêler à ceux du voisin
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local row = Instance.new("Frame")
	row.Name = "Row"
	row.AnchorPoint = Vector2.new(0.5, 1)
	row.BackgroundTransparency = 1
	row.Parent = gui
	local rowScale = Instance.new("UIScale")
	rowScale.Parent = row

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row

	local banner = Instance.new("Frame")
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.fromScale(0.5, 0.38)
	banner.Size = UDim2.fromOffset(460, 110)
	banner.BackgroundColor3 = BANNER_COLOR
	banner.BackgroundTransparency = BANNER_TRANSPARENCY
	banner.BorderSizePixel = 0
	banner.Visible = false
	banner.Parent = gui
	local bannerCorner = Instance.new("UICorner")
	bannerCorner.CornerRadius = UDim.new(0, 10)
	bannerCorner.Parent = banner
	local title = createLabel(banner, UDim2.new(1, -24, 0, 50), UDim2.fromOffset(12, 14), 38, Enum.Font.GothamBold)
	local countdown =
		createLabel(banner, UDim2.new(1, -24, 0, 24), UDim2.fromOffset(12, 70), 18, Enum.Font.GothamMedium)
	countdown.TextColor3 = MUTED_COLOR

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	gui.Parent = playerGui

	local screen = Instance.new("ScreenGui")
	screen.Name = GUI_NAME .. "Screen"
	screen.ResetOnSpawn = false
	screen.ScreenInsets = Enum.ScreenInsets.None
	screen.Parent = playerGui
	panelRow, fullScreen = row, screen

	local panels: { [Instance]: HudPanel.Panel } = {}
	-- Gardé quand une entrée part : le serveur peut la recréer sans toucher au modèle, qui n'annoncerait rien
	local characters: { [string]: CharacterTypes.Character } = {}
	local shape: HudLayout.Layout? = nil

	-- Cette méthode permet de mettre un bloc à jour lorsque l'entrée ou le personnage de son combattant change.
	local function refresh(entry: Instance)
		local panel = panels[entry]
		if not panel then
			return
		end
		local order = entry:GetAttribute(CombatConfig.ORDER_ATTRIBUTE)
		panel.frame.LayoutOrder = if typeof(order) == "number" then order else 0
		local character = characters[entry.Name] or CharacterRegistry.of(entry)
		HudPanel.update(panel, readEntry(entry, character), os.clock(), GuiService.ReducedMotionEnabled)
	end

	-- Cette méthode permet de donner au HUD la taille de l'écran lorsqu'elle change ou qu'un combattant arrive ; passer de l'ordinateur au
	-- téléphone refait les blocs.
	local function fit()
		local size = gui.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 then
			return
		end
		local count = 0
		for _ in panels do
			count += 1
		end
		local fitted = HudLayout.fit(size.X, size.Y, count)
		local old = shape
		shape = fitted
		local style = HudConfig.Styles[fitted.style]
		rowScale.Scale = fitted.scale
		row.Position = UDim2.new(0.5, 0, 1, -style.bottom * fitted.scale)
		row.Size = UDim2.new(1, 0, 0, style.height)
		layout.Padding = UDim.new(0, style.gap)
		if old and old.style ~= fitted.style then
			for entry, panel in panels do
				panel.frame:Destroy()
				panels[entry] = HudPanel.create(row, fitted.style)
				refresh(entry)
			end
		end
	end

	-- Cette méthode permet de suivre un combattant lorsque son entrée apparaît dans l'état de la partie.
	local function addEntry(entry: Instance)
		if panels[entry] then
			return
		end
		panels[entry] = HudPanel.create(row, if shape then shape.style else "Full")
		fit()
		refresh(entry)
		entry.AttributeChanged:Connect(function()
			refresh(entry)
		end)
	end

	-- Cette méthode permet de mettre à jour le bandeau de fin lorsque la phase de la partie change : vainqueur, ou
	-- simple fin de partie quand personne ne reste en jeu.
	local function updateBanner()
		local ended = folder:GetAttribute(CombatConfig.PHASE_ATTRIBUTE) == CombatConfig.PHASE_ENDED
		banner.Visible = ended
		if ended then
			local winner = folder:GetAttribute(CombatConfig.WINNER_ATTRIBUTE)
			title.Text = if typeof(winner) == "string" and winner ~= ""
				then winner .. " gagne !"
				else "Partie terminée"
		end
	end

	folder.ChildAdded:Connect(addEntry)
	folder.ChildRemoved:Connect(function(entry)
		local panel = panels[entry]
		if panel then
			panels[entry] = nil
			panel.frame:Destroy()
			fit()
		end
	end)
	fit()
	for _, entry in folder:GetChildren() do
		addEntry(entry)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	watchCharacters(function(id, character)
		characters[id] = character
		local entry = folder:FindFirstChild(id)
		if entry then
			refresh(entry)
		end
	end)
	folder.AttributeChanged:Connect(updateBanner)
	-- Peut arriver après l'entrée du premier bot : les blocs diraient encore « hors partie »
	folder:GetAttributeChangedSignal(CombatConfig.TRAINING_ATTRIBUTE):Connect(function()
		for entry in panels do
			refresh(entry)
		end
	end)
	updateBanner()

	RunService.Heartbeat:Connect(function()
		local now, reduced = os.clock(), GuiService.ReducedMotionEnabled
		for _, panel in panels do
			if HudPanel.isMoving(panel, reduced) then
				HudPanel.step(panel, now, reduced)
			end
		end
		if not banner.Visible then
			return
		end
		local restartAt = folder:GetAttribute(CombatConfig.RESTART_AT_ATTRIBUTE)
		local remaining = if typeof(restartAt) == "number" then restartAt - Workspace:GetServerTimeNow() else 0
		countdown.Text = string.format("Nouvelle partie dans %d s", math.max(math.ceil(remaining), 0))
	end)
end

return HudController
