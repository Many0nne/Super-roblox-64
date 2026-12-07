-- Registre des jeux d'animations, indexé par nom ; un personnage désigne le sien par `animationSet`.
-- Ajouter un jeu : un module dans ce dossier, une ligne ici.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Animations.Types)

local Animations: { [string]: Types.AnimationSet } = {
	DefaultR15 = require(ReplicatedStorage.Shared.Animations.DefaultR15),
	Novice = require(ReplicatedStorage.Shared.Animations.Novice),
}

return Animations
