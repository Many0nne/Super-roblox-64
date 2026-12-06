-- Préréglages de mouvement à comparer en jeu (Studio seulement) : une touche passe au préréglage suivant, appliqué à
-- chaud au personnage local, et son nom reste affiché en haut de l'écran. Les préréglages sont des données
-- (Shared.MovementPresets) ; le préréglage en cours est l'attribut DebugConfig.MOVEMENT_PRESET_ATTRIBUTE de
-- Workspace, que l'on peut aussi écrire à la main ou par le MCP.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Characters = require(Shared.Characters)
local DebugConfig = require(Shared.DebugConfig)
local GameConfig = require(Shared.GameConfig)
local MovementPresets = require(Shared.MovementPresets)

local MovementController = require(script.Parent.Parent.MovementController)

local PresetSwitcher = {}

-- Touches qui passent au préréglage suivant : clavier et manette
local NEXT_KEYS = { Enum.KeyCode.P, Enum.KeyCode.ButtonSelect }
local NEXT_KEY_HINT = "P ou Select : préréglage suivant"

local GUI_NAME = "MovementPresets"
local TEXT_SIZE = 20
local MARGIN = 12
local PADDING = 10
local BACKGROUND_TRANSPARENCY = 0.35

-- Cette méthode permet de créer le bandeau qui affiche le préréglage en cours lorsque l'outil démarre : un texte
-- centré en haut de l'écran, qui survit aux réapparitions.
local function createLabel(): TextLabel
	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false

	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, MARGIN)
	label.AutomaticSize = Enum.AutomaticSize.XY
	label.BackgroundColor3 = Color3.new(0, 0, 0)
	label.BackgroundTransparency = BACKGROUND_TRANSPARENCY
	label.BorderSizePixel = 0
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextSize = TEXT_SIZE
	label.Font = Enum.Font.GothamMedium
	label.RichText = true
	label.Parent = gui

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, PADDING)
	padding.PaddingRight = UDim.new(0, PADDING)
	padding.PaddingTop = UDim.new(0, PADDING)
	padding.PaddingBottom = UDim.new(0, PADDING)
	padding.Parent = label

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return label
end

-- Cette méthode permet de brancher l'outil lorsque le client démarre dans Studio : elle applique le préréglage de
-- départ, puis suit la touche et l'attribut de Workspace. Avec moins de deux préréglages, elle ne fait rien.
function PresetSwitcher.start()
	if #MovementPresets.presets < 2 then
		return
	end
	local attribute = DebugConfig.MOVEMENT_PRESET_ATTRIBUTE
	local base = Characters[GameConfig.DEFAULT_CHARACTER].movement
	local label = createLabel()

	-- Cette méthode permet d'appliquer le préréglage nommé par l'attribut lorsqu'il change ; une lettre inconnue
	-- ramène au préréglage de départ.
	local function apply()
		local id = Workspace:GetAttribute(attribute)
		local preset = if typeof(id) == "string" then MovementPresets.find(id) else nil
		if not preset then
			Workspace:SetAttribute(attribute, MovementPresets.default)
			return
		end
		MovementController.setStatsOverride(MovementPresets.apply(base, preset))
		label.Text = string.format(
			"<b>Préréglage %s</b> · %s\n%s\n<i>%s</i>",
			preset.id,
			MovementPresets.title,
			preset.label,
			NEXT_KEY_HINT
		)
		print(string.format("[préréglage] %s : %s", preset.id, preset.label))
	end

	Workspace:GetAttributeChangedSignal(attribute):Connect(apply)
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or not table.find(NEXT_KEYS, input.KeyCode) then
			return
		end
		local current = Workspace:GetAttribute(attribute)
		Workspace:SetAttribute(
			attribute,
			MovementPresets.following(if typeof(current) == "string" then current else nil)
		)
	end)
	apply()
end

return PresetSwitcher
