-- Personnage réellement joué par un combattant : l'attribut que le serveur écrit sur son modèle, sinon le personnage
-- par défaut. Tout module qui a besoin du kit, de la boîte ou des animations d'un combattant passe par ici.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Characters = require(ReplicatedStorage.Shared.Characters)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local CharacterRegistry = {}

-- Yeux de la vignette par défaut
local EYE_COLOR = { 27, 27, 30 }

-- Cette méthode permet de trouver un personnage par son identifiant lorsqu'il vient d'un attribut ou d'un client ; nil
-- pour une valeur d'un autre type ou inconnue.
function CharacterRegistry.find(id: unknown): CharacterTypes.Character?
	return if type(id) == "string" then Characters[id] else nil
end

-- Cette méthode permet de donner le personnage d'un modèle de combattant lorsqu'on l'anime, le dessine ou le vise.
function CharacterRegistry.of(model: Instance): CharacterTypes.Character
	return CharacterRegistry.find(model:GetAttribute(CombatConfig.CHARACTER_ATTRIBUTE))
		or Characters[GameConfig.DEFAULT_CHARACTER]
end

-- Cette méthode permet de donner les identifiants des personnages lorsqu'on les propose au joueur : celui par défaut, puis les
-- autres par ordre alphabétique.
function CharacterRegistry.ids(): { string }
	local ids = {}
	for id in Characters do
		table.insert(ids, id)
	end
	table.sort(ids, function(first, second)
		local default = GameConfig.DEFAULT_CHARACTER
		if (first == default) ~= (second == default) then
			return first == default
		end
		return first < second
	end)
	return ids
end

-- Cette méthode permet de donner l'identifiant du personnage suivant lorsque la touche de debug en change ; après le dernier,
-- on revient au premier.
function CharacterRegistry.following(id: string): string
	local ids = CharacterRegistry.ids()
	return ids[(table.find(ids, id) or 0) % #ids + 1]
end

-- Cette méthode permet de donner la vignette d'un personnage lorsqu'on le propose : la sienne, sinon un buste en blocs aux
-- couleurs de son apparence.
function CharacterRegistry.portrait(character: CharacterTypes.Character): { CharacterTypes.PortraitShape }
	return character.portrait
		or {
			{ x = 50, y = 90, w = 70, h = 20, player = true },
			{ x = 50, y = 45, w = 54, h = 58, color = character.appearance.skinColor, round = 0.15 },
			{ x = 38, y = 42, w = 8, h = 14, color = EYE_COLOR, round = 0.5 },
			{ x = 62, y = 42, w = 8, h = 14, color = EYE_COLOR, round = 0.5 },
		}
end

return CharacterRegistry
