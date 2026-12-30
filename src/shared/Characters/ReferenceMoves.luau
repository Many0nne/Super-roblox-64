-- Zones et avance du corps des coups au sol et aériens, des smashes et des prises, tirées de la référence (issue #128) : GroundMoves.json les
-- porte dans ses unités, écrit par tools/reference/fit_hitboxes.py. Au sol, chaque personnage a les siennes (`Novice.TiltDown`,
-- `Chud.TiltDown`, issue #144) ; coups aériens, saisie, projection et attaques de remontée et de relevé sont communs (`AirUp`, `Grab`).
-- Voir docs/combat.md, « Zones tirées de la référence » et « Chacun son modèle ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GroundMoves = require(ReplicatedStorage.Shared.Characters.GroundMoves)
local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Zone d'un coup : premier et dernier tick, centre depuis les pieds, rayon (unités) ; `body` : zone du corps ou du passage du membre, pas
-- celle du membre qui frappe (seuls les contrôles des dessins la lisent) ; `group` : rang du coup, pour un coup multiple
type Zone = { from: number, to: number, x: number, y: number, radius: number, body: boolean?, group: number? }
type Source = { zones: { Zone }, advance: { number }? }

local SOURCES = (GroundMoves :: any) :: { [string]: Source }

local ReferenceMoves = {}

-- Cette méthode permet de donner les zones d'un coup, dans l'ordre de priorité, lorsqu'on écrit un kit. `hits` : ce qu'inflige une zone
-- plus faible que le coup, par numéro de zone ; `all` : ce qu'inflige chaque zone d'une projection, à part de ce que prend la cible lancée.
function ReferenceMoves.hitboxes(slot: string, hits: { [number]: Types.Hit }?, all: Types.Hit?): { Types.Hitbox }
	local hitboxes = {}
	for index, zone in SOURCES[slot].zones do
		table.insert(hitboxes, {
			shape = "circle",
			x = ReferenceScale.length(zone.x),
			y = ReferenceScale.length(zone.y),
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
