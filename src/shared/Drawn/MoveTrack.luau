-- Piste d'un coup chez un personnage dessiné, en fonctions pures : quel dessin montre un coup à un tick. Lue par l'affichage
-- (Shared.Drawn.Choice) et par la boîte touchée (Shared.Combat.Hurtbox), qui suit ce dessin. Voir docs/characters.md, « Du modèle
-- au jeu ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Drawings.Types)

local MoveTrack = {}

-- Piste de charge d'un smash : son nom suivi de ce suffixe
local CHARGE_SUFFIX = "Charge"
-- Coup du kit -> piste, quand elle porte un autre nom ; le contre qui a pris joue sa riposte
local ALIASES = { DodgeRoll = "Roll", SpecialDown = "CounterStance" }
local RIPOSTE_TRACK = "CounterHit"

-- Dessin d'un corps allongé, sur le ventre (vrai) ou sur le dos : une image de sa culbute, descendue de `drop` studs pour toucher le sol. Lu
-- par l'affichage (Shared.Drawn.Choice) et par ses boîtes touchées (Shared.Combat.BodyBoxes)
MoveTrack.LYING = table.freeze({
	[false] = { track = "Tumble", frame = 5, drop = 0.95 },
	[true] = { track = "Tumble", frame = 17, drop = 1.5 },
})

-- Cette méthode permet de trouver la suite d'images (de, à) d'une piste qui contient une image donnée ; nil sinon.
function MoveTrack.spanAt(spans: { { number } }?, frame: number): { number }?
	for _, span in spans or {} :: { { number } } do
		if frame >= span[1] and frame <= span[2] then
			return span
		end
	end
	return nil
end

-- Cette méthode permet de donner la piste d'un coup, son image à ce tick et si elle se montre en miroir, lorsqu'il en a une ; nil
-- sinon. `tick` : sans la charge (1 : le premier) ; `charge` : ticks de charge faits, lus tant qu'elle dure (`charging`).
function MoveTrack.at(
	set: Types.Set,
	moveId: string,
	tick: number,
	charge: number,
	charging: boolean,
	riposting: boolean
): (string?, number, boolean)
	local name = if riposting then RIPOSTE_TRACK else ALIASES[moveId] or moveId
	if charging and set.tracks[name .. CHARGE_SUFFIX] then
		name ..= CHARGE_SUFFIX
		return name, math.clamp(charge, 1, #set.tracks[name].frames), false
	end
	local track = set.tracks[name]
	if not track then
		return nil, 1, false
	end
	return name, math.clamp(tick, 1, #track.frames), MoveTrack.spanAt(track.mirrored, tick) ~= nil
end

return MoveTrack
