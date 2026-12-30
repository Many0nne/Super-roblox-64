-- Portée des coups lue dans les kits, en fonctions pures (issue #145) : où et quand un coup frappe, et s'il toucherait un corps qui
-- bouge. Rien n'est écrit en dur : un kit qui change, ou un personnage de plus, change ce que font les bots. Voir docs/bots.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatTypes = require(ReplicatedStorage.Shared.Combat.Types)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)

-- Zone d'un coup : rectangle qui la contient depuis les pieds au départ du coup (x vers le regard, avance du corps comprise), et tick
-- où elle s'ouvre
type Zone = { at: number, left: number, right: number, bottom: number, top: number }

-- Coup vu par un bot : ses zones, le plus loin qu'il touche devant et derrière, son dernier tick actif et l'avance du corps
export type Strike = { zones: { Zone }, front: number, back: number, last: number, advance: number }

-- Corps qui bouge : pieds et vitesse (studs/s)
export type Body = { x: number, y: number, vx: number, vy: number }

local Reach = {}

local DT = MovementConfig.TICK_DURATION

local cache: { [CombatTypes.Move]: Strike } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de lire où et quand un coup frappe lorsqu'un bot l'envisage ou le voit venir ; calculé une fois par coup.
function Reach.of(move: CombatTypes.Move): Strike
	local known = cache[move]
	if known then
		return known
	end
	local strike: Strike = { zones = {}, front = 0, back = 0, last = move.startup + move.active, advance = 0 }
	strike.advance = Moves.advance(move, Moves.duration(move))
	for _, hitbox in move.hitboxes do
		local at = Moves.window(move, hitbox)
		local halfWidth = hitbox.halfWidth or hitbox.radius or 0
		local halfHeight = hitbox.halfHeight or hitbox.radius or 0
		local x = hitbox.x + Moves.advance(move, at)
		table.insert(strike.zones, {
			at = at,
			left = x - halfWidth,
			right = x + halfWidth,
			bottom = hitbox.y - halfHeight,
			top = hitbox.y + halfHeight,
		})
		strike.front = math.max(strike.front, x + halfWidth)
		strike.back = math.max(strike.back, halfWidth - x)
	end
	cache[move] = strike
	return strike
end

-- Cette méthode permet de prévoir la place d'un corps dans `ticks` ticks lorsqu'un bot vise : tout droit, et tiré par `gravity`
-- (studs/s²) s'il est en l'air, sans dépasser la chute maximale.
function Reach.ahead(body: Body, ticks: number, gravity: number, maxFall: number): (number, number)
	local seconds = ticks * DT
	local vy = body.vy
	if gravity > 0 then
		vy = math.max(vy - gravity * seconds / 2, -maxFall)
	end
	return body.x + body.vx * seconds, body.y + vy * seconds
end

-- Cette méthode permet de savoir si un coup toucherait lorsqu'un bot l'envisage. `mine` : où il sera au tick donné ; `box` : le
-- rectangle de la cible à ce tick, dans le plan.
function Reach.hits(
	strike: Strike,
	facing: number,
	mine: (number) -> (number, number),
	box: (number) -> StageTypes.Rect
): boolean
	for _, zone in strike.zones do
		local x, y = mine(zone.at)
		local target = box(zone.at)
		local left = if facing > 0 then x + zone.left else x - zone.right
		local right = if facing > 0 then x + zone.right else x - zone.left
		if left < target.right and right > target.left then
			if y + zone.bottom < target.top and y + zone.top > target.bottom then
				return true
			end
		end
	end
	return false
end

return Reach
