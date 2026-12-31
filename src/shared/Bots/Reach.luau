-- Portée des coups lue dans les kits, en fonctions pures (issue #145) : où et quand un coup frappe, et s'il toucherait un corps qui
-- bouge. Rien n'est écrit en dur : un kit qui change, ou un personnage de plus, change ce que font les bots. Voir docs/bots.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatTypes = require(ReplicatedStorage.Shared.Combat.Types)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)

-- Zone d'un coup à un tick : placée depuis les pieds au départ du coup, tourné vers +X, avance du corps comprise
type Zone = { at: number, shape: Hitboxes.Shape }

-- Coup vu par un bot : ses zones, le plus loin qu'il touche devant et derrière, son dernier tick actif et l'avance du corps
export type Strike = { zones: { Zone }, front: number, back: number, last: number, advance: number }

-- Corps qui bouge : pieds et vitesse (studs/s)
export type Body = { x: number, y: number, vx: number, vy: number }

local Reach = {}

local DT = MovementConfig.TICK_DURATION
-- Déplacement (studs) d'une zone au-delà duquel un bot la regarde de nouveau
local SWEEP_STEP = 0.75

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
		local from, to = Moves.window(move, hitbox)
		local lastX, lastY = math.huge, math.huge
		for tick = from, if hitbox.path then to else from do
			-- Une zone qui suit son membre est relue chaque fois qu'elle s'est assez déplacée : elle balaie
			local x, y = Hitboxes.center(hitbox, tick)
			if math.abs(x - lastX) + math.abs(y - lastY) < SWEEP_STEP then
				continue
			end
			lastX, lastY = x, y
			local shape = Hitboxes.place(hitbox, Moves.advance(move, tick), 0, 1, 0, tick)
			table.insert(strike.zones, { at = tick, shape = shape })
			local bounds = Hitboxes.bounds(shape)
			strike.front = math.max(strike.front, bounds.right)
			strike.back = math.max(strike.back, -bounds.left)
		end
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

-- Cette méthode permet de savoir si un coup toucherait lorsqu'un bot l'envisage. `mine` : où il sera au tick donné ; `boxes` : les boîtes de
-- la cible à ce tick, dans le plan. Même règle que pour un coup porté (Hitboxes.struck).
function Reach.hits(
	strike: Strike,
	facing: number,
	mine: (number) -> (number, number),
	boxes: (number) -> { CombatTypes.HurtRect }
): boolean
	for _, zone in strike.zones do
		local x, y = mine(zone.at)
		local placed = table.clone(zone.shape)
		placed.x, placed.y = x + facing * placed.x, y + placed.y
		if Hitboxes.struck(placed, boxes(zone.at)) then
			return true
		end
	end
	return false
end

return Reach
