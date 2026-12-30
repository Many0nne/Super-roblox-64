-- HUD minimal du combat : pour chaque combattant, son nom, son pourcentage de dégâts et ses vies ; entre deux
-- parties, le vainqueur et le compte à rebours. Tout vient de l'état de la partie que le serveur tient dans
-- ReplicatedStorage (CombatConfig.MATCH_FOLDER) : le HUD n'en décide rien. Voir docs/combat.md.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CameraFraming = require(Shared.CameraFraming)
local CombatConfig = require(Shared.CombatConfig)
local PercentFormat = require(Shared.PercentFormat)

local HudController = {}

local GUI_NAME = "CombatHud"
local PANEL_SIZE = UDim2.fromOffset(150, 84)
local PANEL_GAP = 14
local BOTTOM_MARGIN = 18
local PANEL_COLOR = Color3.fromRGB(18, 20, 26)
local PANEL_TRANSPARENCY = 0.25
local ELIMINATED_TRANSPARENCY = 0.65
local TEXT_COLOR = Color3.new(1, 1, 1)
local MUTED_COLOR = Color3.fromRGB(150, 154, 165)
local DECIMAL_TEXT_SIZE = 20 -- taille de la décimale et du « % », à côté des 32 de la partie entière
local LIFE_SYMBOL = "●"
local LOST_LIFE_SYMBOL = "○"

-- Couleur du pourcentage : blanc à 0 %, jaune, orange, puis rouge sombre quand la sortie des limites approche
local PERCENT_COLORS = {
	{ percent = 0, color = Color3.fromRGB(255, 255, 255) },
	{ percent = 50, color = Color3.fromRGB(255, 226, 120) },
	{ percent = 100, color = Color3.fromRGB(255, 150, 70) },
	{ percent = 150, color = Color3.fromRGB(240, 70, 60) },
	{ percent = 250, color = Color3.fromRGB(150, 30, 40) },
}

-- Panneau d'un combattant
type Panel = {
	frame: Frame,
	accent: Frame,
	name: TextLabel,
	percent: TextLabel,
	lives: TextLabel,
}

-- Rangée des panneaux, et repère qui couvre tout l'écran, encoches comprises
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

-- Cette méthode permet de donner la couleur d'un pourcentage lorsqu'il est affiché : interpolée entre les paliers.
local function percentColor(percent: number): Color3
	for index = 2, #PERCENT_COLORS do
		local low, high = PERCENT_COLORS[index - 1], PERCENT_COLORS[index]
		if percent <= high.percent then
			return low.color:Lerp(high.color, math.clamp((percent - low.percent) / (high.percent - low.percent), 0, 1))
		end
	end
	return PERCENT_COLORS[#PERCENT_COLORS].color
end

-- Cette méthode permet de mettre en forme un pourcentage lorsqu'il s'affiche : partie entière en grand, puis la
-- décimale (toujours présente, virgule française) et le « % » en plus petit sur la même ligne de base (RichText).
local function formatPercent(percent: number): string
	local whole, decimal = PercentFormat.split(percent)
	return string.format('%d<font size="%d">,%d %%</font>', whole, DECIMAL_TEXT_SIZE, decimal)
end

-- Cette méthode permet de créer un texte du HUD lorsqu'un panneau ou le bandeau de fin est assemblé.
local function createLabel(
	parent: Instance,
	size: UDim2,
	position: UDim2,
	textSize: number,
	font: Enum.Font,
	richText: boolean?
): TextLabel
	local label = Instance.new("TextLabel")
	label.RichText = richText == true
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

-- Cette méthode permet de créer le panneau d'un combattant lorsqu'il entre dans la partie : une bande à sa
-- couleur, son nom, son pourcentage en grand et ses vies.
local function createPanel(parent: Instance): Panel
	local frame = Instance.new("Frame")
	frame.Size = PANEL_SIZE
	frame.BackgroundColor3 = PANEL_COLOR
	frame.BackgroundTransparency = PANEL_TRANSPARENCY
	frame.BorderSizePixel = 0
	frame.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame

	local accent = Instance.new("Frame")
	accent.Size = UDim2.new(1, -16, 0, 4)
	accent.Position = UDim2.fromOffset(8, 6)
	accent.BorderSizePixel = 0
	accent.Parent = frame

	return {
		frame = frame,
		accent = accent,
		name = createLabel(frame, UDim2.new(1, -16, 0, 16), UDim2.fromOffset(8, 13), 13, Enum.Font.GothamMedium),
		percent = createLabel(frame, UDim2.new(1, -16, 0, 34), UDim2.fromOffset(8, 28), 32, Enum.Font.GothamBold, true),
		lives = createLabel(frame, UDim2.new(1, -16, 0, 18), UDim2.fromOffset(8, 62), 15, Enum.Font.GothamMedium),
	}
end

-- Cette méthode permet de mettre à jour le panneau d'un combattant lorsque son entrée change : pourcentage coloré,
-- vies restantes, et aspect éteint une fois éliminé.
local function updatePanel(panel: Panel, entry: Instance)
	local name = entry:GetAttribute(CombatConfig.NAME_ATTRIBUTE)
	local percent = entry:GetAttribute(CombatConfig.PERCENT_ATTRIBUTE)
	local lives = entry:GetAttribute(CombatConfig.LIVES_ATTRIBUTE)
	local color = entry:GetAttribute(CombatConfig.COLOR_ATTRIBUTE)
	local order = entry:GetAttribute(CombatConfig.ORDER_ATTRIBUTE)
	local remaining = if typeof(lives) == "number" then lives else 0
	-- Vies négatives : combattant hors partie (mannequin de mesure, entraînement), qui réapparaît sans fin
	local endless = remaining < 0
	local eliminated = remaining == 0

	panel.frame.LayoutOrder = if typeof(order) == "number" then order else 0
	panel.frame.BackgroundTransparency = if eliminated then ELIMINATED_TRANSPARENCY else PANEL_TRANSPARENCY
	panel.accent.BackgroundColor3 = if typeof(color) == "Color3" then color else TEXT_COLOR
	panel.accent.BackgroundTransparency = if eliminated then 0.6 else 0
	panel.name.Text = if typeof(name) == "string" then name else entry.Name
	panel.name.TextColor3 = if eliminated then MUTED_COLOR else TEXT_COLOR

	local value = if typeof(percent) == "number" then percent else 0
	panel.percent.Text = if eliminated then "—" else formatPercent(value)
	panel.percent.TextColor3 = if eliminated then MUTED_COLOR else percentColor(value)

	if eliminated then
		panel.lives.Text = "Éliminé"
		panel.lives.TextColor3 = MUTED_COLOR
	elseif endless then
		local parent = entry.Parent
		local training = parent ~= nil and parent:GetAttribute(CombatConfig.TRAINING_ATTRIBUTE) == true
		panel.lives.Text = if training then "entraînement" else "hors partie"
		panel.lives.TextColor3 = MUTED_COLOR
	else
		local lost = math.max(CombatConfig.LIVES - remaining, 0)
		panel.lives.Text = string.rep(LIFE_SYMBOL .. " ", remaining) .. string.rep(LOST_LIFE_SYMBOL .. " ", lost)
		panel.lives.TextColor3 = TEXT_COLOR
	end
end

-- Cette méthode permet d'afficher le HUD lorsque le client démarre : une rangée de panneaux en bas de l'écran, tenue
-- à jour à chaque changement de l'état de la partie, et le bandeau de fin de partie.
function HudController.start()
	local folder = ReplicatedStorage:WaitForChild(CombatConfig.MATCH_FOLDER)

	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true

	local row = Instance.new("Frame")
	row.AnchorPoint = Vector2.new(0.5, 1)
	row.Position = UDim2.new(0.5, 0, 1, -BOTTOM_MARGIN)
	row.Size = UDim2.new(1, 0, 0, PANEL_SIZE.Y.Offset)
	row.BackgroundTransparency = 1
	row.Parent = gui

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, PANEL_GAP)
	layout.Parent = row

	local banner = Instance.new("Frame")
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.fromScale(0.5, 0.38)
	banner.Size = UDim2.fromOffset(460, 110)
	banner.BackgroundColor3 = PANEL_COLOR
	banner.BackgroundTransparency = PANEL_TRANSPARENCY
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

	local panels: { [Instance]: Panel } = {}

	-- Cette méthode permet de suivre un combattant lorsque son entrée apparaît dans l'état de la partie.
	local function addEntry(entry: Instance)
		local panel = createPanel(row)
		panels[entry] = panel
		updatePanel(panel, entry)
		entry.AttributeChanged:Connect(function()
			updatePanel(panel, entry)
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
		end
	end)
	for _, entry in folder:GetChildren() do
		addEntry(entry)
	end
	folder.AttributeChanged:Connect(updateBanner)
	-- Peut arriver après l'entrée du premier bot : les panneaux diraient encore « hors partie »
	folder:GetAttributeChangedSignal(CombatConfig.TRAINING_ATTRIBUTE):Connect(function()
		for entry, panel in panels do
			updatePanel(panel, entry)
		end
	end)
	updateBanner()

	RunService.Heartbeat:Connect(function()
		if not banner.Visible then
			return
		end
		local restartAt = folder:GetAttribute(CombatConfig.RESTART_AT_ATTRIBUTE)
		local remaining = if typeof(restartAt) == "number" then restartAt - Workspace:GetServerTimeNow() else 0
		countdown.Text = string.format("Nouvelle partie dans %d s", math.max(math.ceil(remaining), 0))
	end)
end

return HudController
