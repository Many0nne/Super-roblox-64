-- Livreur de pizza : modèle 3D original et trois animations à lui (repos, course, smash avant). Le reste est provisoire
-- et vient du Novice : stats, kit, poses et autres pistes (issue #61). Voir docs/characters.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Novice = require(ReplicatedStorage.Shared.Characters.Novice)
local Types = require(ReplicatedStorage.Shared.Characters.Types)

local PizzaCourier: Types.Character = {
	id = "PizzaCourier",
	movement = Novice.movement,
	model = require(ReplicatedStorage.Shared.Characters.PizzaCourier.Model),
	animationSet = "PizzaCourier",
	hurtbox = Novice.hurtbox,
	moves = Novice.moves,
	poses = Novice.poses,
}

return PizzaCourier
