-- Modèle 3D du Livreur de pizza : assets publiés et couleurs. Le squelette vient de Rig.luau (fabriqué). Publier de
-- nouveau les maillages : docs/characters.md, « Brancher un modèle dans le jeu ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Characters.Types)

local SKIN = { 250, 194, 150 }
local RED = { 218, 58, 44 }

local Model: Types.Model3D = {
	rig = require(ReplicatedStorage.Shared.Characters.PizzaCourier.Rig),
	meshes = {
		LowerTorso = "rbxassetid://88823324294029",
		UpperTorso = "rbxassetid://131476395135241",
		Head = "rbxassetid://121039179524343",
		LeftUpperArm = "rbxassetid://133276346705049",
		LeftLowerArm = "rbxassetid://116922349034675",
		LeftHand = "rbxassetid://118334415774699",
		RightUpperArm = "rbxassetid://87670139994630",
		RightLowerArm = "rbxassetid://71770422757712",
		RightHand = "rbxassetid://82422849176530",
		LeftUpperLeg = "rbxassetid://88483617962830",
		LeftLowerLeg = "rbxassetid://91666493941030",
		LeftFoot = "rbxassetid://137799609455309",
		RightUpperLeg = "rbxassetid://90885411577797",
		RightLowerLeg = "rbxassetid://87836648529120",
		RightFoot = "rbxassetid://89247706510745",
		Cap = "rbxassetid://73250062168173",
		Bag = "rbxassetid://100557371788543",
	},
	-- L'import du .glb a tourné les maillages d'un demi-tour (avant vers +Z)
	meshYaw = 180,
	-- Même id que dans Palette.model.json
	texture = "rbxassetid://125455986570889",
	surface = ReplicatedStorage.Shared.Characters.PizzaCourier.Palette,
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
