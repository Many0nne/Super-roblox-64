-- Chud (issue #75) : deuxième personnage, son kit et son contre « Nothing ever happens ». Il se déplace comme le Novice
-- pour l'instant (mêmes stats, même table) et en garde les poses d'états. Son apparence est provisoire : le modèle dessiné
-- (docs/characters.md) n'est pas publié, le rig en blocs commun le remplace. Voir docs/combat.md, « Kit du Chud ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Novice = require(ReplicatedStorage.Shared.Characters.Novice)
local Types = require(ReplicatedStorage.Shared.Characters.Types)

local moves = require(ReplicatedStorage.Shared.Characters.Chud.Moves)

-- Il redescend de Chuddha en tailleur, comme il monte
local poses = table.clone(Novice.poses)
poses.Helpless = moves.SpecialUp.pose

local Chud: Types.Character = {
	id = "Chud",
	movement = Novice.movement,
	-- Noir et blanc, sans cheveux ni accessoire du catalogue : on le distingue du Novice au premier coup d'œil
	appearance = {
		skinColor = { 242, 243, 243 },
		legColor = { 27, 27, 30 },
		playerColorParts = { "UpperTorso", "LeftUpperArm", "RightUpperArm" },
	},
	animationSet = "Novice",
	-- Dessin au repos : 5,22 studs de haut, 2,4 de large, nez compris ; la boîte s'arrête au corps et au crâne
	hurtbox = { halfWidth = 0.9, height = 5.2 },
	moves = moves,
	poses = poses,
}

return Chud
