-- Bouton Select de la manette, le seul que le combat laisse libre : appui bref, personnage suivant (Client.CharacterPicker) ; tenu,
-- panneau des bots (Client.BotPanel). Voir docs/combat.md, « Choix du personnage », et docs/bots.md.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InputConfig = require(ReplicatedStorage:WaitForChild("Shared").InputConfig)

local SelectButton = {}

-- Durée (secondes) à partir de laquelle il est tenu
local HOLD_TIME = 0.4

local onBrief: (() -> ())? = nil
local onHold: (() -> ())? = nil
local bound = false

-- Cette méthode permet de brancher le bouton lorsqu'un premier module s'en sert. La navigation de Roblox dans l'interface, que Select
-- ouvre d'habitude, est coupée : elle ferait servir la croix et R2 à l'interface en plein combat.
local function bind()
	if bound then
		return
	end
	bound = true
	GuiService.GuiNavigationEnabled = false
	GuiService.AutoSelectGuiEnabled = false

	local context = Instance.new("InputContext")
	context.Name = "SelectButtonInput"
	local action = Instance.new("InputAction")
	action.Name = "Select"
	action.Type = Enum.InputActionType.Bool
	action.Parent = context
	local binding = Instance.new("InputBinding")
	binding.KeyCode = InputConfig.GAMEPAD_SELECT
	binding.Parent = action

	-- Appui en cours : son numéro, et s'il a déjà compté comme tenu
	local press, held = 0, false
	action.Pressed:Connect(function()
		press += 1
		held = false
		local current = press
		task.delay(HOLD_TIME, function()
			if press == current and action:GetState() == true and onHold then
				held = true
				onHold()
			end
		end)
	end)
	action.Released:Connect(function()
		press += 1
		if not held and onBrief then
			onBrief()
		end
	end)
	context.Parent = ReplicatedStorage
end

-- Cette méthode permet de réagir à un appui bref lorsque le client démarre.
function SelectButton.onBrief(callback: () -> ())
	onBrief = callback
	bind()
end

-- Cette méthode permet de réagir au bouton tenu lorsque le client démarre.
function SelectButton.onHold(callback: () -> ())
	onHold = callback
	bind()
end

return SelectButton
