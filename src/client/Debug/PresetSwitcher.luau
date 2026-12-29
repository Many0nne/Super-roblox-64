-- Préréglages à comparer en jeu (Studio seulement) : chaque groupe a sa touche, qui passe au préréglage suivant, et
-- son préréglage en cours reste affiché en haut de l'écran. Deux sortes de groupes :
-- - mouvement (Shared.MovementPresets) : stats du personnage local, appliquées à chaud ; l'attribut de Workspace
--   est écrit côté client ;
-- - combat (Shared.CombatPresets) : réglages globaux résolus par le serveur ; la touche le lui demande, et
--   l'attribut de Workspace, écrit par le serveur, vaut pour tous ;
-- - effets visuels (EffectsConfig.STYLES) : style de la poussière affichée par ce client.
-- Un groupe de moins de deux préréglages reste éteint. Voir docs/movement.md et docs/combat.md.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Characters = require(Shared.Characters)
local CombatPresets = require(Shared.CombatPresets)
local DebugConfig = require(Shared.DebugConfig)
local EffectsConfig = require(Shared.EffectsConfig)
local GameConfig = require(Shared.GameConfig)
local MovementPresets = require(Shared.MovementPresets)

local EffectsController = require(script.Parent.Parent.EffectsController)
local MovementController = require(script.Parent.Parent.MovementController)

local PresetSwitcher = {}

-- Touches du groupe de mouvement, et touche de chaque groupe de combat (identifiant du groupe -> touche)
local MOVEMENT_KEYS = { Enum.KeyCode.P, Enum.KeyCode.ButtonSelect }
local MOVEMENT_KEY_HINT = "P ou Select"
-- Touche du style de la poussière
local EFFECTS_KEY = Enum.KeyCode.N
-- Aucune touche tant qu'aucun groupe n'est déclaré dans Shared.CombatPresets. Choisir des lettres qui ne se lisent
-- pas comme un chiffre et qu'aucun autre outil n'utilise (voir les pièges de docs/combat.md) : V et B ont servi et
-- sont libres (la touche B du clavier n'est pas le bouton B de la manette, qui lance le spécial) ; N sert ci-dessus
local COMBAT_KEYS: { [string]: Enum.KeyCode } = {}

local GUI_NAME = "DebugPresets"
local TEXT_SIZE = 16
local MARGIN = 12
local PADDING = 8
local BACKGROUND_TRANSPARENCY = 0.35

-- Groupe affiché : ce que l'on compare, la touche à rappeler, ses touches, et de quoi lire le préréglage en cours
-- (lettre et phrase) et passer au suivant.
type Entry = {
	title: string,
	hint: string,
	keys: { Enum.KeyCode },
	attribute: string,
	describe: () -> (string, string),
	advance: () -> (),
}

-- Cette méthode permet de créer le bandeau qui affiche les préréglages en cours lorsque l'outil démarre : un texte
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

-- Cette méthode permet de décrire le groupe de mouvement lorsque l'outil démarre : son préréglage remplace les
-- stats du personnage local, à chaud. Retourne nil s'il n'y a rien à comparer.
local function movementEntry(): Entry?
	if #MovementPresets.presets < 2 then
		return nil
	end
	local attribute = DebugConfig.MOVEMENT_PRESET_ATTRIBUTE
	local base = Characters[GameConfig.DEFAULT_CHARACTER].movement

	-- Cette méthode permet d'appliquer le préréglage nommé par l'attribut lorsqu'il change ; une lettre inconnue
	-- ramène au préréglage de départ.
	local function current(): MovementPresets.Preset
		local id = Workspace:GetAttribute(attribute)
		local preset = if typeof(id) == "string" then MovementPresets.find(id) else nil
		if not preset then
			Workspace:SetAttribute(attribute, MovementPresets.default)
			preset = MovementPresets.find(MovementPresets.default) :: MovementPresets.Preset
		end
		return preset
	end

	return {
		title = MovementPresets.title,
		hint = MOVEMENT_KEY_HINT,
		keys = MOVEMENT_KEYS,
		attribute = attribute,
		describe = function()
			local preset = current()
			MovementController.setStatsOverride(MovementPresets.apply(base, preset))
			return preset.id, preset.label
		end,
		advance = function()
			local id = Workspace:GetAttribute(attribute)
			Workspace:SetAttribute(attribute, MovementPresets.following(if typeof(id) == "string" then id else nil))
		end,
	}
end

-- Cette méthode permet de décrire les styles de poussière lorsque l'outil démarre : la touche passe au suivant, pour
-- ce client seulement. Retourne nil s'il n'y a rien à comparer.
local function effectsEntry(): Entry?
	local styles = EffectsConfig.STYLES
	if #styles < 2 then
		return nil
	end
	local attribute = DebugConfig.EFFECTS_STYLE_ATTRIBUTE

	-- Cette méthode permet de trouver le rang du style en cours ; une lettre inconnue ramène au premier.
	local function current(): number
		local id = Workspace:GetAttribute(attribute)
		for index, style in styles do
			if style.id == id then
				return index
			end
		end
		return 1
	end

	return {
		title = "Poussière",
		hint = EFFECTS_KEY.Name,
		keys = { EFFECTS_KEY },
		attribute = attribute,
		describe = function()
			local style = styles[current()]
			EffectsController.setStyle(style)
			return style.id, style.label
		end,
		advance = function()
			Workspace:SetAttribute(attribute, styles[current() % #styles + 1].id)
		end,
	}
end

-- Cette méthode permet de décrire un groupe de combat lorsque l'outil démarre : sa touche demande au serveur le
-- préréglage suivant, et l'attribut que le serveur écrit donne celui en cours.
local function combatEntry(group: CombatPresets.Group, remote: RemoteEvent): Entry?
	local key = COMBAT_KEYS[group.id]
	if not key or #group.presets < 2 then
		return nil
	end
	return {
		title = group.title,
		hint = key.Name,
		keys = { key },
		attribute = group.attribute,
		describe = function()
			local preset = CombatPresets.find(group, Workspace:GetAttribute(group.attribute))
				or CombatPresets.find(group, group.default) :: CombatPresets.Preset
			return preset.id, preset.label
		end,
		advance = function()
			remote:FireServer(group.id)
		end,
	}
end

-- Cette méthode permet de brancher l'outil lorsque le client démarre dans Studio : elle affiche le préréglage en
-- cours de chaque groupe actif, puis suit les touches et les attributs de Workspace. Sans groupe actif, elle ne
-- fait rien.
function PresetSwitcher.start()
	local remote = ReplicatedStorage:WaitForChild(DebugConfig.PRESET_REMOTE) :: RemoteEvent
	local entries: { Entry } = {}
	local movement = movementEntry()
	if movement then
		table.insert(entries, movement)
	end
	local effects = effectsEntry()
	if effects then
		table.insert(entries, effects)
	end
	for _, group in CombatPresets.groups do
		local entry = combatEntry(group, remote)
		if entry then
			table.insert(entries, entry)
		end
	end
	if #entries == 0 then
		return
	end
	local label = createLabel()

	-- Cette méthode permet de réécrire le bandeau lorsqu'un préréglage change : une ligne par groupe.
	local function refresh(changed: Entry?)
		local lines = {}
		for _, entry in entries do
			local id, text = entry.describe()
			table.insert(
				lines,
				string.format("<b>%s : %s</b> · %s  <i>(touche %s)</i>", entry.title, id, text, entry.hint)
			)
			if entry == changed then
				print(string.format("[préréglage] %s : %s, %s", entry.title, id, text))
			end
		end
		label.Text = table.concat(lines, "\n")
	end

	for _, entry in entries do
		Workspace:GetAttributeChangedSignal(entry.attribute):Connect(function()
			refresh(entry)
		end)
	end
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then
			return
		end
		for _, entry in entries do
			if table.find(entry.keys, input.KeyCode) then
				entry.advance()
			end
		end
	end)
	refresh(nil)
end

return PresetSwitcher
