-- Règles du contre en fonctions pures (issue #75), partagées par la simulation du combattant, le serveur, le rendu et
-- l'outil de mesure : dégâts rendus, fenêtre vue par le serveur, côté de la riposte, ralentissement en l'air, annonce
-- faite aux autres clients. Un contre se décrit en données dans le kit (Types.CounterDef, champ `counter` d'un spécial) :
-- un autre personnage en a un sans toucher à ce module. Aucun accès à workspace. Voir docs/combat.md, « Contre ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Stats = CharacterTypes.MovementStats

local Counter = {}

-- Suffixe de l'annonce du coup en cours (CombatConfig.MOVE_ATTRIBUTE) quand un contre a pris : la riposte part
Counter.RIPOSTE_SUFFIX = "Riposte"

-- Fenêtre d'un contre vue par le serveur (heures en ticks, bornes comprises), et le modèle qui l'a ouverte : un
-- combattant réapparu entre-temps ne contre plus rien
export type Window = {
	from: number,
	to: number,
	slot: string,
	model: any,
}

-- Cette méthode permet de calculer les dégâts de la riposte lorsqu'un contre encaisse un coup de `damage` points :
-- multipliés, puis ramenés entre le minimum et le maximum du contre.
function Counter.returned(damage: number, def: Types.CounterDef): number
	return math.clamp(damage * def.damageScale, def.minDamage, def.maxDamage)
end

-- Cette méthode permet de donner ce qu'inflige une riposte lorsqu'elle touche : son coup, avec les dégâts rendus ;
-- l'éjection en découle par la formule commune (Shared.Combat.Knockback).
function Counter.riposteHit(hit: Types.Hit, damage: number): Types.Hit
	local returned = table.clone(hit)
	returned.damage = damage
	return returned
end

-- Cette méthode permet de donner la riposte d'un coup lorsqu'il est joué après un contre réussi ; nil si le coup n'est
-- pas un contre.
function Counter.riposteOf(move: Types.Move?): Types.Move?
	return move and move.counter and move.counter.riposte
end

-- Kits où un emplacement est remplacé par sa riposte, par kit et emplacement
local riposteKits: { [Types.MoveSet]: { [string]: Types.MoveSet } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de donner le kit à consulter lorsque le serveur juge ce que fait un combattant après son dernier
-- coup : pendant une riposte (`riposting`), l'emplacement du contre a la durée et les zones de la riposte.
function Counter.kitDuring(moves: Types.MoveSet, slot: string?, riposting: boolean): Types.MoveSet
	local riposte = if slot and riposting then Counter.riposteOf(moves[slot]) else nil
	if not slot or not riposte then
		return moves
	end
	local bySlot = riposteKits[moves]
	if not bySlot then
		bySlot = {}
		riposteKits[moves] = bySlot
	end
	local cached = bySlot[slot]
	if not cached then
		cached = table.clone(moves)
		cached[slot] = riposte
		bySlot[slot] = cached
	end
	return cached
end

-- Cette méthode permet de donner la fenêtre d'un contre vue par le serveur lorsqu'il en accepte le départ : ses ticks
-- actifs, comptés depuis `from` (ticks), l'annonce ou la fin possible du coup précédent si elle est plus tardive
-- (HitValidation.counterEarliest).
function Counter.window(from: number, slot: string, move: Types.Move, model: any): Window
	local start = from + move.startup
	return { from = start, to = start + move.active, slot = slot, model = model }
end

-- Cette méthode permet de savoir si un contre encaisse un coup à l'heure `now` (ticks) lorsque le serveur l'applique :
-- dans sa fenêtre, et toujours avec le même modèle.
function Counter.isOpen(window: Window?, now: number, model: any): boolean
	return window ~= nil and window.model == model and now >= window.from and now <= window.to
end

-- Cette méthode permet de donner les ticks pendant lesquels une riposte est intangible lorsqu'un contre prend : l'arrêt
-- sur image, puis sa préparation et sa fenêtre active. La suite d'un coup multiple ne l'interrompt donc pas ; sa
-- récupération se punit.
function Counter.riposteIntangible(riposte: Types.Move, hitlag: number): number
	return hitlag + riposte.startup + riposte.active
end

-- Cette méthode permet de donner le regard de la riposte lorsqu'un contre prend : vers l'attaquant ; pile à sa hauteur,
-- le regard ne change pas.
function Counter.facing(x: number, attackerX: number, facing: number): number
	if attackerX > x then
		return 1
	elseif attackerX < x then
		return -1
	end
	return facing
end

-- Stats de la fenêtre d'un contre en l'air, en descente et en montée, par stats du personnage et réglages du contre
type AirStats = { falling: Stats, rising: Stats }
local airCache: { [Stats]: { [Types.CounterAir]: AirStats } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de donner les stats de mouvement d'un combattant qui contre en l'air : l'élan horizontal se perd vite et la
-- chute est ralentie, sauf s'il monte. `vy`, `pushY` : sa vitesse et la poussée d'une éjection, c'est leur somme qui compte.
function Counter.airStats(base: Stats, air: Types.CounterAir, vy: number, pushY: number): Stats
	local byAir = airCache[base]
	if not byAir then
		byAir = setmetatable({}, { __mode = "k" }) :: any
		airCache[base] = byAir
	end
	local cached = byAir[air]
	if not cached then
		local braked = table.clone(base)
		braked.airDeceleration = air.brake
		local slowed = table.clone(braked)
		slowed.gravity = base.gravity * air.gravityScale
		slowed.maxFallSpeed = math.min(base.maxFallSpeed, air.maxFallSpeed)
		cached = { falling = slowed, rising = braked }
		byAir[air] = cached
	end
	if vy + pushY > 0 then
		return cached.rising
	elseif pushY > 0 then
		-- Sinon, sa chute ralentie, la poussée vers le haut l'emporterait et il remonterait
		local lifted = table.clone(cached.falling)
		lifted.maxFallSpeed += pushY
		return lifted
	end
	return cached.falling
end

-- Cette méthode permet d'écrire l'annonce d'une riposte lorsqu'un contre prend : emplacement, suffixe et arrêt sur image,
-- à la suite du numéro d'annonce (« numéro:emplacement:Riposte:ticks »).
function Counter.announcement(slot: string, hitlag: number): string
	return string.format("%s:%s:%d", slot, Counter.RIPOSTE_SUFFIX, hitlag)
end

-- Cette méthode permet de lire le suffixe d'un coup annoncé par le serveur lorsqu'un client le joue : arrêt sur image de
-- la riposte (ticks), ou nil si ce n'en est pas une.
function Counter.parseSuffix(suffix: string?): number?
	local ticks = string.match(suffix or "", "^" .. Counter.RIPOSTE_SUFFIX .. ":(%d+)$")
	return tonumber(ticks)
end

-- Cette méthode permet de situer le coup annoncé d'un autre combattant lorsqu'un client le vise ou le dessine, `ticks`
-- ticks après l'annonce : contre-t-il, et est-il intangible (riposte en cours).
function Counter.remoteStatus(moves: Types.MoveSet, slot: string?, suffix: string?, ticks: number): (boolean, boolean)
	local move = if slot then moves[slot] else nil
	if not move or not move.counter then
		return false, false
	end
	local hitlag = Counter.parseSuffix(suffix)
	if hitlag then
		return false, ticks < Counter.riposteIntangible(move.counter.riposte, hitlag)
	end
	return Moves.phase(move, math.floor(ticks) + 1) == Moves.Phases.Active, false
end

return Counter
