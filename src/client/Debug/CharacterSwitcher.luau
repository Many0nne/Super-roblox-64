-- Touche de debug du personnage joué (Studio seulement) : C passe au personnage suivant de Shared.Characters. Le serveur
-- vérifie la demande et fait réapparaître le joueur, sans lui prendre de vie (Server.Debug.CharacterService).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local DebugConfig = require(Shared.DebugConfig)

local CharacterSwitcher = {}

local SWITCH_KEY = Enum.KeyCode.C

-- Cette méthode permet de brancher la touche lorsque le client démarre dans Studio.
function CharacterSwitcher.start()
	local remote = ReplicatedStorage:WaitForChild(DebugConfig.CHARACTER_REMOTE) :: RemoteEvent
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		local model = Players.LocalPlayer.Character
		if not gameProcessed and input.KeyCode == SWITCH_KEY and model then
			remote:FireServer(CharacterRegistry.following(CharacterRegistry.of(model).id))
		end
	end)
end

return CharacterSwitcher
