-- Chud (issue #75) : deuxième personnage, son kit et son contre « Nothing ever happens ». Il se déplace comme le Novice
-- pour l'instant (mêmes stats, même table) et en garde les poses d'états. Ses dessins (`drawings`, docs/characters.md)
-- remplacent le rig à l'écran ; l'apparence et les poses en blocs ne se voient que le temps de les charger. Voir
-- docs/combat.md, « Kit du Chud ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyBoxes = require(ReplicatedStorage.Shared.Combat.BodyBoxes)
local LimbZones = require(ReplicatedStorage.Shared.Combat.LimbZones)
local Drawings = require(ReplicatedStorage.Shared.Drawings)
local Novice = require(ReplicatedStorage.Shared.Characters.Novice)
local Types = require(ReplicatedStorage.Shared.Characters.Types)

local moves = require(ReplicatedStorage.Shared.Characters.Chud.Moves)

-- Il redescend de Chuddha en tailleur, comme il monte
local poses = table.clone(Novice.poses)
poses.Helpless = moves.SpecialUp.pose

-- Corps au repos, tirés de ses dessins
local stances = BodyBoxes.drawn(Drawings.Chud)

local Chud: Types.Character = {
	id = "Chud",
	portrait = require(ReplicatedStorage.Shared.Characters.Chud.Portrait),
	-- Clavier levé (incliné avant), puis bras croisés (son contre)
	showcase = {
		menu = { track = "TiltForward", at = 1, mirrored = true },
		selection = { track = "CounterStance", at = 6 },
	},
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
	stances = stances,
	hurtboxes = BodyBoxes.hurtboxes(stances),
	moves = moves,
	poses = poses,
}

-- Zones de frappe posées sur ses membres et ses accessoires
return LimbZones.settle(Chud)
