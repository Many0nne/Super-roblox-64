-- Chud (issue #75) : deuxième personnage, son kit et son contre « Nothing ever happens ». Il se déplace comme le Novice
-- pour l'instant (mêmes stats, même table) et en garde les poses d'états. Ses dessins (`drawings`, docs/characters.md)
-- remplacent le rig à l'écran ; l'apparence et les poses en blocs ne se voient que le temps de les charger. Voir
-- docs/combat.md, « Kit du Chud ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Novice = require(ReplicatedStorage.Shared.Characters.Novice)
local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)
local Types = require(ReplicatedStorage.Shared.Characters.Types)

local length = ReferenceScale.length

local moves = require(ReplicatedStorage.Shared.Characters.Chud.Moves)

-- Il redescend de Chuddha en tailleur, comme il monte
local poses = table.clone(Novice.poses)
poses.Helpless = moves.SpecialUp.pose

-- En garde, il est bien plus bas que le Novice, la tête en avant : tronc, visage, puis chaque jambe, tirés de son dessin et rognés pour
-- sortir de la bulle sous les mêmes réserves (visage 30 points, jambes 41 et 32). Seul le tronc se saisit : sa portée ne change pas
local hurtboxes = table.clone(Novice.hurtboxes)
hurtboxes.Guarding = {
	front = length(113),
	back = length(86),
	bottom = length(89),
	height = length(311),
	limbs = {
		{ front = length(194), back = length(-86), bottom = length(89), top = length(311) },
		{ front = length(8), back = length(71), bottom = 0, top = length(118) },
		{ front = length(46), back = length(-8), bottom = length(6), top = length(98) },
	},
}

local Chud: Types.Character = {
	id = "Chud",
	portrait = require(ReplicatedStorage.Shared.Characters.Chud.Portrait),
	movement = Novice.movement,
	-- Noir et blanc, sans cheveux ni accessoire du catalogue : on le distingue du Novice au premier coup d'œil
	appearance = {
		skinColor = { 242, 243, 243 },
		legColor = { 27, 27, 30 },
		playerColorParts = { "UpperTorso", "LeftUpperArm", "RightUpperArm" },
	},
	-- Le rig, caché, joue toujours ces pistes : elles disent aux autres joueurs comment il se déplace (Shared.Drawn.Remote)
	animationSet = "Novice",
	drawings = "Chud",
	-- Dessin au repos : 5,22 studs de haut, 2,4 de large, nez compris
	hurtboxes = hurtboxes,
	moves = moves,
	poses = poses,
}

return Chud
