-- Règles des attaques spéciales en fonctions pures (issue #29), partagées par la simulation du combattant, la
-- validation du serveur et l'outil de mesure : fenêtre du contre et force de sa riposte, vitesse de montée du spécial
-- haut selon le réglage en vigueur. Aucun accès à workspace. Voir docs/combat.md, « Attaques spéciales ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Special = {}

-- Cette méthode permet de donner la fenêtre du contre (premier et dernier tick du coup, bornes comprises) lorsqu'on
-- sait s'il prend un coup : la fenêtre active du coup multipliée par le réglage en vigueur, arrondie au tick, bornée
-- par la durée du coup (qui, elle, ne change pas).
function Special.counterWindow(move: Types.Move, stats: Types.SpecialStats): (number, number)
	local length = math.max(math.floor(move.active * stats.counterWindowScale + 0.5), 1)
	local last = math.min(move.startup + length, move.startup + move.active + move.recovery)
	return move.startup + 1, last
end

-- Cette méthode permet de calculer ce qu'inflige une riposte lorsqu'un contre prend un coup de `received` dégâts :
-- l'éjection de la riposte, avec des dégâts égaux à ceux du coup reçu multipliés, au moins le plancher.
function Special.riposteHit(counter: Types.Counter, received: number): Types.Hit
	local hit = table.clone(counter.hit)
	hit.damage = math.max(received * counter.multiplier, counter.minDamage)
	return hit
end

-- Cette méthode permet de donner la durée totale d'une riposte (ticks) lorsqu'on la déroule ou qu'on la pose.
function Special.riposteDuration(counter: Types.Counter): number
	return counter.startup + counter.active + counter.recovery
end

-- Cette méthode permet de donner la vitesse verticale d'un segment de déplacement imposé lorsque son auteur avance :
-- celle du coup, multipliée par le réglage de hauteur pour les segments qui montent du spécial haut.
function Special.motionVy(slot: string, segment: Types.Motion, stats: Types.SpecialStats): number?
	local vy = segment.vy
	if vy and vy > 0 and slot == Moves.Slots.SpecialUp then
		return vy * stats.upRiseScale
	end
	return vy
end

return Special
