-- Registre des personnages, indexé par identifiant. Ajouter un personnage : un module dans ce dossier, une ligne ici.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Characters.Types)

local Characters: { [string]: Types.Character } = {
	Novice = require(ReplicatedStorage.Shared.Characters.Novice),
	PizzaCourier = require(ReplicatedStorage.Shared.Characters.PizzaCourier),
}

return Characters
