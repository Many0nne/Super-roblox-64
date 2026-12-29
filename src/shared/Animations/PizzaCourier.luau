-- Jeu d'animations du Livreur de pizza : repos, course et smash avant à lui (tools/blender/courier_anims.py), le reste
-- provisoirement au Novice (pistes en rotations, qui vont à tout squelette R15). Voir docs/animations.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Novice = require(ReplicatedStorage.Shared.Animations.Novice)
local Types = require(ReplicatedStorage.Shared.Animations.Types)

local clips: { [string]: Types.Clip } = table.clone(Novice.clips)
-- Garde du Novice, fond des poses provisoires des coups : elles ne tournent que quelques articulations et sont réglées
-- par-dessus elle (les bras très pliés du repos du Livreur les déformeraient)
clips.Guard = Novice.clips.Idle
clips.Idle = { id = "rbxassetid://122253793296911" }
-- Pied gauche posé au début du cycle, comme la marche du Novice
clips.Run = { id = "rbxassetid://109365648022435", groundSpeed = 24, cycle = "Stride" }
clips.SmashForwardCharge = { id = "rbxassetid://78309155457754" }
clips.SmashForward = { id = "rbxassetid://81302530825120" }

local states: { [string]: Types.StateAnimation } = table.clone(Novice.states)
for name, entry in Novice.states do
	if entry.clip == "Idle" and name ~= "Idle" then
		local copy = table.clone(entry)
		copy.clip = "Guard"
		states[name] = copy
	end
end

local PizzaCourier: Types.AnimationSet = {
	fade = Novice.fade,
	minRate = Novice.minRate,
	maxRate = Novice.maxRate,
	clips = clips,
	states = states,
	moves = {
		-- La frappe part de la pose de charge et finit sur la première image du repos : fondus courts
		SmashForward = {
			clip = "SmashForward",
			ticks = 48,
			fade = 0.05,
			release = 0.05,
			charge = "SmashForwardCharge",
			chargeFade = 0.08,
		},
	},
}

return PizzaCourier
