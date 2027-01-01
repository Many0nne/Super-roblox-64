-- Corps en blocs montrés dans les menus (issue #161) : un modèle par personnage, habillé comme en jeu, dans ReplicatedStorage. Chaque client
-- le copie, le peint et le met en pose (Client.Menus.Figures). Un personnage dessiné a aussi le sien : il se montre le temps que ses
-- maillages chargent.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Characters = require(ReplicatedStorage.Shared.Characters)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local FigureConfig = require(ReplicatedStorage.Shared.Menus.FigureConfig)
local Showcase = require(ReplicatedStorage.Shared.Menus.Showcase)

local RigBuilder = require(script.Parent.RigBuilder)

local FigureService = {}

-- Cette méthode permet de créer le corps d'un personnage lorsque le serveur démarre. Il demande le réseau : quelques essais, puis il manque.
local function build(id: string, character: CharacterTypes.Character, folder: Folder)
	for _ = 1, FigureConfig.LOAD_TRIES do
		local ok, model = pcall(function()
			return Players:CreateHumanoidModelFromDescriptionAsync(
				RigBuilder.description(character.appearance),
				Enum.HumanoidRigType.R15
			)
		end)
		if ok then
			RigBuilder.dress(model, character.appearance, Color3.new(1, 1, 1))
			model.Name = id
			for _, descendant in model:GetDescendants() do
				if descendant:IsA("LuaSourceContainer") then
					descendant:Destroy()
				end
			end
			model:SetAttribute(FigureConfig.SIZE_ATTRIBUTE, Showcase.pieceCount(model))
			model.Parent = folder
			return
		end
		warn(string.format("[menus] corps de %s non chargé : %s", id, tostring(model)))
		task.wait(FigureConfig.LOAD_RETRY_DELAY)
	end
end

-- Cette méthode permet de préparer les corps de tous les personnages lorsque le serveur démarre, sans l'attendre.
function FigureService.start()
	local folder = Instance.new("Folder")
	folder.Name = FigureConfig.FOLDER
	folder.Parent = ReplicatedStorage
	for id, character in Characters do
		task.spawn(build, id, character, folder)
	end
end

return FigureService
