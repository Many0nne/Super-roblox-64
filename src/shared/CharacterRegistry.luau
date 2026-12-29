-- Personnage réellement joué par un combattant : l'attribut que le serveur écrit sur son modèle, sinon le personnage
-- par défaut. Tout module qui a besoin du kit, de la boîte ou des animations d'un combattant passe par ici.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Characters = require(ReplicatedStorage.Shared.Characters)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local CharacterRegistry = {}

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

-- Cette méthode permet de donner l'identifiant du personnage suivant, par ordre alphabétique, lorsque la touche de
-- debug en change ; après le dernier, on revient au premier.
function CharacterRegistry.following(id: string): string
	local ids = {}
	for name in Characters do
		table.insert(ids, name)
	end
	table.sort(ids)
	return ids[(table.find(ids, id) or 0) % #ids + 1]
end

return CharacterRegistry
