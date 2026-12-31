-- Zones et avance du corps des coups au sol et aériens, des smashes et des prises, tirées de la référence (issue #128) : GroundMoves.json les
-- porte dans ses unités, écrit par tools/reference/fit_hitboxes.py. Chaque personnage a les siennes (`Novice.TiltDown`, `Chud.AirUp`) : une zone a la
-- taille et les images de la référence, et se pose sur le membre ou l'accessoire qui frappe dans son geste (issue #164). Seul le corps lancé d'une
-- projection arrière reste une zone fixe, commune (`ThrowBack`). Voir docs/combat.md, « Zones posées sur les membres » et « Chacun son modèle ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GroundMoves = require(ReplicatedStorage.Shared.Characters.GroundMoves)
local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Zone d'un coup : premier et dernier tick, demi-côté (unités), membre et place sur ce membre (Types.Hitbox), ou centre fixe depuis les pieds et
-- rayon ; `group` : rang du coup, pour un coup multiple
type Zone = {
	from: number,
	to: number,
	radius: number,
	limb: string?,
	at: number?,
	x: number?,
	y: number?,
	group: number?,
}
type Source = { zones: { Zone }, advance: { number }? }

local SOURCES = (GroundMoves :: any) :: { [string]: Source }

local ReferenceMoves = {}

-- Cette méthode permet de donner les zones d'un coup, dans l'ordre de priorité, lorsqu'on écrit un kit. `hits` : ce qu'inflige une zone
-- plus faible que le coup, par numéro de zone ; `all` : ce qu'inflige chaque zone d'une projection, à part de ce que prend la cible lancée.
function ReferenceMoves.hitboxes(slot: string, hits: { [number]: Types.Hit }?, all: Types.Hit?): { Types.Hitbox }
	local hitboxes = {}
	for index, zone in SOURCES[slot].zones do
		table.insert(hitboxes, {
			-- Une zone de la référence est un cube ; sa place sur le membre est posée par Shared.Combat.LimbZones
			shape = if zone.limb then "cube" else "circle",
			limb = zone.limb,
			at = zone.at,
			x = ReferenceScale.length(zone.x or 0),
			y = ReferenceScale.length(zone.y or 0),
			radius = ReferenceScale.length(zone.radius),
			from = zone.from,
			to = zone.to,
			group = zone.group,
			hit = if hits then hits[index] else all,
		})
	end
	return hitboxes
end

-- Cette méthode permet de donner les zones d'un coup qui faiblit lorsqu'on écrit un kit : celles qui s'ouvrent au tick `from` ou après
-- n'infligent que `hit`. Toutes restent du même groupe : la partie faible ne retouche pas une cible déjà touchée.
function ReferenceMoves.fading(slot: string, from: number, hit: Types.Hit): { Types.Hitbox }
	local hits = {}
	for index, zone in SOURCES[slot].zones do
		if zone.from >= from then
			hits[index] = hit
		end
	end
	return ReferenceMoves.hitboxes(slot, hits)
end

-- Cette méthode permet de donner le déplacement imposé par un coup lorsque la piste de la référence fait avancer le corps : un segment par
-- tick, à la vitesse qui mène à la place suivante. Le corps suit la piste seule, comme là-bas : l'élan d'avant ne compte plus.
function ReferenceMoves.motion(slot: string): { Types.Motion }
	local motion = {}
	local before = 0
	for tick, advance in SOURCES[slot].advance or {} do
		table.insert(motion, { from = tick, to = tick, vx = ReferenceScale.speed(advance - before) })
		before = advance
	end
	return motion
end

return ReferenceMoves
