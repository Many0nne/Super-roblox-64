-- Bouton « Changer », à droite de la barre du haut de Roblox (issue #161) : il ouvre la sélection en pleine partie. Sa vignette est le
-- personnage du joueur, à sa couleur. Place : Shared.TopbarLayout, partagée avec le bouton des bots (Client.BotPanel).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterTypes = require(Shared.Characters.Types)
local InputConfig = require(Shared.InputConfig)
local MenuConfig = require(Shared.Menus.MenuConfig)

local TopbarButton = require(script.Parent.TopbarButton)

local ChangeButton = {}

local button: TopbarButton.Button? = nil

-- Cette méthode permet de créer le bouton lorsque le client démarre, caché d'abord.
function ChangeButton.start(playerGui: Instance, onActivated: () -> ())
	button = TopbarButton.create(playerGui, "Change", MenuConfig.TEXTS.Change, 1, onActivated)
end

-- Cette méthode permet de tenir le bouton à jour lorsque l'écran, l'appareil ou le personnage change ; `shown` : le joueur est en jeu, sans
-- écran ouvert.
function ChangeButton.update(shown: boolean, character: CharacterTypes.Character, color: Color3, device: string)
	if not button then
		return
	end
	local hint = if device == "Keyboard" then UserInputService:GetStringForKeyCode(InputConfig.SELECTION_KEY) else ""
	TopbarButton.update(button, {
		shown = shown,
		character = character,
		color = color,
		key = hint,
		pad = if device == "Gamepad" then InputConfig.GAMEPAD_SELECT else nil,
		open = false,
	})
end

return ChangeButton
