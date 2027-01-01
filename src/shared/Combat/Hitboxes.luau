-- Géométrie des coups en fonctions pures : zone d'un coup placée dans le plan de combat, boîte d'un combattant, et
-- recouvrement entre les deux. Aucun accès à workspace. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Zone placée dans le plan : centre (x, y) en studs, cube, cercle ou boîte. Un cube (la zone de la référence) est un carré tourné comme ce
-- qu'il touche : il atteint une boîte penchée si son centre en est à moins de `radius` sur chacun de ses deux axes. `margin` : ce qu'on lui
-- tolère de plus, arrondi autour de lui, pour ne pas s'étirer dans ses coins.
export type Shape = {
	shape: string,
	x: number,
	y: number,
	radius: number,
	halfWidth: number,
	halfHeight: number,
	margin: number?,
}

type Rect = StageTypes.Rect
type HurtRect = Types.HurtRect

local Hitboxes = {}

Hitboxes.CUBE, Hitboxes.CIRCLE, Hitboxes.BOX = "cube", "circle", "box"

-- Postures qui changent les boîtes touchées d'un combattant : debout, en l'air (culbute comprise), couché sur le ventre, couché sur le
-- dos, en garde derrière son bouclier, figé par un coup qu'il vient de bloquer (issue #146). Une posture de plus s'ajoute ici et dans la table des personnages ;
-- Shared.Combat.Hurtbox.posture dit laquelle est en cours
Hitboxes.Postures = table.freeze({
	Standing = "Standing",
	Airborne = "Airborne",
	Prone = "Prone",
	Supine = "Supine",
	Guarding = "Guarding",
	Blocking = "Blocking",
})

-- Cette méthode permet de donner le centre d'une zone depuis les pieds, vers le regard, à un tick du coup : elle suit
-- un membre (`path`), ou reste fixe. Hors de sa fenêtre (tolérance du serveur) ou sans tick, le bout le plus proche.
function Hitboxes.center(hitbox: Types.Hitbox, tick: number?): (number, number)
	local path = hitbox.path
	if not path then
		return hitbox.x, hitbox.y
	end
	local index = math.floor((tick or 0) - (hitbox.from or 1) + 1)
	local point = path[math.clamp(index, 1, #path)]
	return point[1], point[2]
end

-- Cette méthode permet de placer une zone dans le plan de combat lorsque la position des pieds et le regard de
-- l'attaquant sont connus ; `margin` agrandit la zone de tous les côtés (tolérance du serveur) ; `tick` : celui du coup.
function Hitboxes.place(
	hitbox: Types.Hitbox,
	x: number,
	y: number,
	facing: number,
	margin: number?,
	tick: number?
): Shape
	local extra = margin or 0
	local dx, dy = Hitboxes.center(hitbox, tick)
	local cube = hitbox.shape == Hitboxes.CUBE
	return {
		shape = hitbox.shape,
		x = x + facing * dx,
		y = y + dy,
		radius = (hitbox.radius or 0) + (if cube then 0 else extra),
		margin = if cube then extra else nil,
		halfWidth = (hitbox.halfWidth or 0) + extra,
		halfHeight = (hitbox.halfHeight or 0) + extra,
	}
end

-- Cette méthode permet de retourner un rectangle vers -X lorsque le combattant regarde de ce côté.
local function flipped(rect: HurtRect): HurtRect
	local tilt = rect.tilt
	return {
		left = -rect.right,
		right = -rect.left,
		bottom = rect.bottom,
		top = rect.top,
		tilt = if tilt
			then { cos = tilt.cos, sin = -tilt.sin, halfWidth = tilt.halfWidth, halfHeight = tilt.halfHeight }
			else nil,
	}
end

-- Boîtes déjà retournées : les mêmes servent à chaque tick
local mirrors: { [Types.Hurtbox]: Types.Hurtbox } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de tourner les boîtes d'un combattant vers son regard (1 ou -1) lorsqu'elles sont décrites vers +X. Le résultat est
-- partagé d'un tick à l'autre : ne pas le modifier.
function Hitboxes.turned(hurtbox: Types.Hurtbox, facing: number): Types.Hurtbox
	if facing >= 0 then
		return hurtbox
	end
	local known = mirrors[hurtbox]
	if known then
		return known
	end
	-- Cette méthode permet de retourner une liste de rectangles lorsqu'il y en a une.
	local function all(rects: { HurtRect }?): { HurtRect }?
		if not rects then
			return nil
		end
		local result = {}
		for _, rect in rects do
			table.insert(result, flipped(rect))
		end
		return result
	end
	local mirror: Types.Hurtbox = {
		left = -hurtbox.right,
		right = -hurtbox.left,
		bottom = hurtbox.bottom,
		height = hurtbox.height,
		core = all(hurtbox.core),
		limbs = all(hurtbox.limbs),
	}
	mirrors[hurtbox] = mirror
	return mirror
end

-- Cette méthode permet de donner les boîtes d'une posture lorsque le regard (1 ou -1) est connu. Pour viser ou juger un combattant, passer
-- par Shared.Combat.Hurtbox : pendant un coup, elles suivent son corps.
function Hitboxes.hurtbox(boxes: Types.PostureBoxes, posture: string?, facing: number?): Types.Hurtbox
	local box = boxes[posture or Hitboxes.Postures.Standing] or boxes[Hitboxes.Postures.Standing]
	return Hitboxes.turned(box, facing or 1)
end

-- Cette méthode permet de donner le rectangle droit qui contient le tronc et la tête d'un combattant lorsque la position de ses pieds et
-- ses boîtes sont connues.
function Hitboxes.hurtRect(x: number, y: number, hurtbox: Types.Hurtbox): HurtRect
	return {
		left = x + hurtbox.left,
		right = x + hurtbox.right,
		bottom = y + (hurtbox.bottom or 0),
		top = y + hurtbox.height,
	}
end

-- Cette méthode permet d'ajouter des rectangles placés à une liste lorsque la position des pieds est connue.
local function placeAll(into: { HurtRect }, rects: { HurtRect }?, x: number, y: number)
	for _, rect in rects or {} :: { HurtRect } do
		table.insert(into, {
			left = x + rect.left,
			right = x + rect.right,
			bottom = y + rect.bottom,
			top = y + rect.top,
			tilt = rect.tilt,
		})
	end
end

-- Cette méthode permet de donner les rectangles où un combattant peut être saisi lorsqu'une prise le vise : son tronc et sa tête.
function Hitboxes.grabRects(x: number, y: number, hurtbox: Types.Hurtbox): { HurtRect }
	if not hurtbox.core then
		return { Hitboxes.hurtRect(x, y, hurtbox) }
	end
	local rects = {}
	placeAll(rects, hurtbox.core, x, y)
	return rects
end

-- Cette méthode permet de donner tous les rectangles où un combattant peut être frappé lorsqu'un coup, un objet ou une explosion le
-- vise : son tronc et sa tête d'abord, puis ses bras et ses jambes.
function Hitboxes.hurtRects(x: number, y: number, hurtbox: Types.Hurtbox): { HurtRect }
	local rects = Hitboxes.grabRects(x, y, hurtbox)
	placeAll(rects, hurtbox.limbs, x, y)
	return rects
end

-- Cette méthode permet de donner la place d'un point dans le repère d'un rectangle, depuis son milieu, et ses demi-tailles, lorsqu'il est
-- penché ou non.
local function within(rect: HurtRect, x: number, y: number): (number, number, number, number)
	local dx, dy = x - (rect.left + rect.right) / 2, y - (rect.bottom + rect.top) / 2
	local tilt = rect.tilt
	if not tilt then
		return dx, dy, (rect.right - rect.left) / 2, (rect.top - rect.bottom) / 2
	end
	return dx * tilt.cos + dy * tilt.sin, dy * tilt.cos - dx * tilt.sin, tilt.halfWidth, tilt.halfHeight
end

-- Cette méthode permet de donner le point d'un rectangle le plus proche d'un autre lorsqu'on y pose un éclat ; lui-même s'il est dedans.
function Hitboxes.nearest(rect: HurtRect, x: number, y: number): (number, number)
	local u, v, halfWidth, halfHeight = within(rect, x, y)
	u, v = math.clamp(u, -halfWidth, halfWidth), math.clamp(v, -halfHeight, halfHeight)
	local tilt = rect.tilt
	local cos, sin = if tilt then tilt.cos else 1, if tilt then tilt.sin else 0
	return (rect.left + rect.right) / 2 + u * cos - v * sin, (rect.bottom + rect.top) / 2 + u * sin + v * cos
end

-- Cette méthode permet de savoir si deux rectangles se chevauchent lorsque le premier est droit et le second penché ou non.
function Hitboxes.meets(straight: Rect, rect: HurtRect): boolean
	if
		straight.right < rect.left
		or straight.left > rect.right
		or straight.top < rect.bottom
		or straight.bottom > rect.top
	then
		return false
	end
	local tilt = rect.tilt
	if not tilt then
		return true
	end
	local halfWidth, halfHeight = (straight.right - straight.left) / 2, (straight.top - straight.bottom) / 2
	local u, v = within(rect, (straight.left + straight.right) / 2, (straight.bottom + straight.top) / 2)
	local cos, sin = math.abs(tilt.cos), math.abs(tilt.sin)
	return math.abs(u) <= tilt.halfWidth + halfWidth * cos + halfHeight * sin
		and math.abs(v) <= tilt.halfHeight + halfWidth * sin + halfHeight * cos
end

-- Cette méthode permet de savoir si une zone placée recouvre un rectangle lorsqu'on cherche si un coup touche : un cube s'il l'atteint sur
-- ses deux axes, un cercle s'il atteint son point le plus proche, une boîte si elle le chevauche.
function Hitboxes.overlaps(shape: Shape, rect: HurtRect): boolean
	if shape.shape == Hitboxes.BOX then
		return Hitboxes.meets(Hitboxes.bounds(shape), rect)
	end
	local u, v, halfWidth, halfHeight = within(rect, shape.x, shape.y)
	local du, dv = math.max(math.abs(u) - halfWidth, 0), math.max(math.abs(v) - halfHeight, 0)
	if shape.shape == Hitboxes.CUBE then
		du, dv = math.max(du - shape.radius, 0), math.max(dv - shape.radius, 0)
		local margin = shape.margin or 0
		return du * du + dv * dv <= margin * margin
	end
	return du * du + dv * dv <= shape.radius * shape.radius
end

-- Cette méthode permet de donner le premier rectangle qu'une zone recouvre lorsqu'on cherche si elle touche un combattant, et où ;
-- nil si elle les manque tous.
function Hitboxes.struck(shape: Shape, rects: { HurtRect }): HurtRect?
	for _, rect in rects do
		if Hitboxes.overlaps(shape, rect) then
			return rect
		end
	end
	return nil
end

-- Cette méthode permet de donner le rectangle qui contient une zone placée lorsqu'on la compare à une autre.
function Hitboxes.bounds(shape: Shape): HurtRect
	local reach = shape.radius + (shape.margin or 0)
	local halfWidth = if shape.shape == Hitboxes.BOX then shape.halfWidth else reach
	local halfHeight = if shape.shape == Hitboxes.BOX then shape.halfHeight else reach
	return {
		left = shape.x - halfWidth,
		right = shape.x + halfWidth,
		bottom = shape.y - halfHeight,
		top = shape.y + halfHeight,
	}
end

-- Cette méthode permet de savoir si deux zones placées se touchent lorsque deux attaques se croisent (issue #97), quelles
-- que soient leurs formes.
function Hitboxes.crosses(a: Shape, b: Shape): boolean
	if a.shape == Hitboxes.CIRCLE and b.shape == Hitboxes.CIRCLE then
		local dx, dy, reach = a.x - b.x, a.y - b.y, a.radius + b.radius
		return dx * dx + dy * dy <= reach * reach
	elseif a.shape == Hitboxes.CIRCLE then
		return Hitboxes.overlaps(a, Hitboxes.bounds(b))
	end
	return Hitboxes.overlaps(b, Hitboxes.bounds(a))
end

-- Cette méthode permet de donner le milieu du recouvrement de deux rectangles lorsqu'on place l'éclat d'un croisement ;
-- séparés (tolérance du serveur), le milieu de ce qui les sépare.
function Hitboxes.between(a: Rect, b: Rect): (number, number)
	return (math.max(a.left, b.left) + math.min(a.right, b.right)) / 2,
		(math.max(a.bottom, b.bottom) + math.min(a.top, b.top)) / 2
end

return Hitboxes
