-- Changement de personnage à la demande d'un client (Studio seulement) : la demande est vérifiée, puis le joueur
-- réapparaît avec le personnage choisi, sans perdre de vie (FighterSpawner.setCharacter).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterRegistry = require(ReplicatedStorage.Shared.CharacterRegistry)
local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)

local FighterSpawner = require(script.Parent.Parent.FighterSpawner)

local CharacterService = {}

-- Cette méthode permet d'écouter les demandes des clients lorsque le serveur démarre dans Studio : un identifiant
-- inconnu ou d'un autre type est ignoré.
function CharacterService.start(stage: StageTypes.Stage)
	local remote = Instance.new("RemoteEvent")
	remote.Name = DebugConfig.CHARACTER_REMOTE
	remote.OnServerEvent:Connect(function(player: Player, id: unknown)
		local character = CharacterRegistry.find(id)
		if character and FighterSpawner.setCharacter(player, character, stage) then
			print(string.format("[personnage] %s joue %s", player.Name, character.id))
		end
	end)
	remote.Parent = ReplicatedStorage
end

return CharacterService
