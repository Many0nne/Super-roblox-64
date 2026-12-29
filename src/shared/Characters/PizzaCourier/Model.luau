-- Modèle 3D du Livreur de pizza : assets publiés et couleurs. Le squelette vient de Rig.luau (fabriqué). Publier de
-- nouveau les maillages : docs/characters.md, « Brancher un modèle dans le jeu ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Characters.Types)

local SKIN = { 250, 194, 150 }
local RED = { 218, 58, 44 }

local Model: Types.Model3D = {
	rig = require(ReplicatedStorage.Shared.Characters.PizzaCourier.Rig),
	meshes = {},
	texture = "",
	playerColorParts = { "Cap", "UpperTorso", "LeftUpperArm", "RightUpperArm" },
	fallbackColors = {
		LowerTorso = { 52, 58, 84 },
		Head = SKIN,
		LeftLowerArm = SKIN,
		RightLowerArm = SKIN,
		LeftHand = SKIN,
		RightHand = SKIN,
		LeftUpperLeg = { 52, 58, 84 },
		RightUpperLeg = { 52, 58, 84 },
		LeftLowerLeg = { 252, 243, 222 },
		RightLowerLeg = { 252, 243, 222 },
		LeftFoot = RED,
		RightFoot = RED,
		Bag = RED,
	},
}

return Model
