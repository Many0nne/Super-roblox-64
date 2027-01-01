-- Portée des coups lue dans les kits, en fonctions pures (issue #145) : où et quand un coup frappe, et s'il toucherait un corps qui
-- bouge. Rien n'est écrit en dur : un kit qui change, ou un personnage de plus, change ce que font les bots. Voir docs/bots.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatTypes = require(ReplicatedStorage.Shared.Combat.Types)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)

-- Zone d'un coup à un tick : placée depuis les pieds au départ du coup, tourné vers +X, avance du corps comprise ; `reach` : le plus loin
-- qu'elle touche depuis son centre
type Zone = { at: number, shape: Hitboxes.Shape, reach: number }

-- Cible visée : ses boîtes depuis ses pieds, le rectangle droit qui les contient toutes, et où seront ses pieds dans tant de ticks
export type Target = {
	rects: { CombatTypes.HurtRect },
	left: number,
	right: number,
	bottom: number,
	top: number,
	at: (number) -> (number, number),
}

-- Coup vu par un bot : ses zones, le plus loin qu'il touche devant et derrière, son dernier tick actif et l'avance du corps
export type Strike = { zones: { Zone }, front: number, back: number, last: number, advance: number }

-- Corps qui bouge : pieds et vitesse (studs/s)
export type Body = { x: number, y: number, vx: number, vy: number }

local Reach = {}

local DT = MovementConfig.TICK_DURATION
-- Déplacement (studs) d'une zone au-delà duquel un bot la regarde de nouveau
local SWEEP_STEP = 0.75
-- Distance du centre d'un carré à son coin, pour un demi-côté de 1 (arrondie au-dessus)
local CORNER = 1.4143

local cache: { [CombatTypes.Move]: Strike } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet d'ajouter à un coup la zone qu'il place à un tick, avance du corps comprise, lorsque sa portée est lue.
local function sweep(strike: Strike, move: CombatTypes.Move, hitbox: CombatTypes.Hitbox, tick: number)
	local shape = Hitboxes.place(hitbox, Moves.advance(move, tick), 0, 1, 0, tick)
	local bounds = Hitboxes.bounds(shape)
	-- Un cube se tourne comme ce qu'il touche : il va jusqu'à son coin
	local reach = math.max(bounds.right - bounds.left, bounds.top - bounds.bottom) / 2 * CORNER
	table.insert(strike.zones, { at = tick, shape = shape, reach = reach })
	strike.front = math.max(strike.front, bounds.right)
	strike.back = math.max(strike.back, -bounds.left)
end

-- Cette méthode permet de lire où et quand un coup frappe lorsqu'un bot l'envisage ou le voit venir ; calculé une fois par coup.
function Reach.of(move: CombatTypes.Move): Strike
	local known = cache[move]
	if known then
		return known
	end
	local strike: Strike = { zones = {}, front = 0, back = 0, last = move.startup + move.active, advance = 0 }
	strike.advance = Moves.advance(move, Moves.duration(move))
	local moving = strike.advance ~= 0
	for _, hitbox in move.hitboxes do
		local from, to = Moves.window(move, hitbox)
		local lastX, lastY = math.huge, math.huge
		-- Le plus en avant où la zone a été lue, et où elle est allée sans être relue
		local read, farthest, farthestTick = -math.huge, -math.huge, from
		for tick = from, if hitbox.path or moving then to else from do
			-- Une zone est relue chaque fois qu'elle s'est assez déplacée, portée par son membre ou par le corps qui avance : elle balaie
			local x, y = Hitboxes.center(hitbox, tick)
			x += Moves.advance(move, tick)
			if math.abs(x - lastX) + math.abs(y - lastY) < SWEEP_STEP then
				if x > farthest then
					farthest, farthestTick = x, tick
				end
				continue
			end
			lastX, lastY = x, y
			read = math.max(read, x)
			sweep(strike, move, hitbox, tick)
		end
		-- Une avance qui ralentit finit par petits pas : sa portée se lit au bout
		if moving and farthest > read then
			sweep(strike, move, hitbox, farthestTick)
		end
	end
	-- Dans l'ordre du temps : le premier contact trouvé est le premier qui arrive
	table.sort(strike.zones, function(a, b)
		return a.at < b.at
	end)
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

-- Cette méthode permet de placer une cible une seule fois lorsqu'un bot compare plusieurs coups contre elle ; `at` : où seront ses pieds.
function Reach.target(hurtbox: CombatTypes.Hurtbox, at: (number) -> (number, number)): Target
	local rects = Hitboxes.hurtRects(0, 0, hurtbox)
	local target: Target =
		{ rects = rects, left = math.huge, right = -math.huge, bottom = math.huge, top = -math.huge, at = at }
	for _, rect in rects do
		target.left, target.right = math.min(target.left, rect.left), math.max(target.right, rect.right)
		target.bottom, target.top = math.min(target.bottom, rect.bottom), math.max(target.top, rect.top)
	end
	return target
end

-- Cette méthode permet de savoir à quel tick un coup toucherait lorsqu'un bot l'envisage, nil s'il ne toucherait pas. `mine` : où il sera au tick donné. Même règle que pour un
-- coup porté (Hitboxes.struck), vue depuis les pieds de la cible ; une zone trop loin de tout son corps est écartée sans regarder ses boîtes.
function Reach.hits(strike: Strike, facing: number, mine: (number) -> (number, number), target: Target): number?
	for _, zone in strike.zones do
		local x, y = mine(zone.at)
		local targetX, targetY = target.at(zone.at)
		local shape, reach = zone.shape, zone.reach
		x, y = x + facing * shape.x - targetX, y + shape.y - targetY
		if
			x + reach < target.left
			or x - reach > target.right
			or y + reach < target.bottom
			or y - reach > target.top
		then
			continue
		end
		local placed = table.clone(shape)
		placed.x, placed.y = x, y
		if Hitboxes.struck(placed, target.rects) then
			return zone.at
		end
	end
	return nil
end

return Reach
