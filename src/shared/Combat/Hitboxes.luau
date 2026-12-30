-- Géométrie des coups en fonctions pures : zone d'un coup placée dans le plan de combat, boîte d'un combattant, et
-- recouvrement entre les deux. Aucun accès à workspace. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Zone placée dans le plan : centre (x, y) en studs, cercle ou boîte.
export type Shape = {
	shape: string,
	x: number,
	y: number,
	radius: number,
	halfWidth: number,
	halfHeight: number,
}

local Hitboxes = {}

-- Postures qui changent la boîte touchée d'un combattant : debout (en l'air et en culbute aussi), couché sur le ventre, couché sur le
-- dos, en garde derrière son bouclier (issue #146). Une posture de plus s'ajoute ici et dans la table des personnages ;
-- Shared.Combat.Downed dit si l'on est couché, le bouclier levé si l'on est en garde
Hitboxes.Postures = table.freeze({
	Standing = "Standing",
	Prone = "Prone",
	Supine = "Supine",
	Guarding = "Guarding",
})

-- Cette méthode permet de placer une zone dans le plan de combat lorsque la position des pieds et le regard de
-- l'attaquant sont connus ; `margin` agrandit la zone de tous les côtés (tolérance du serveur).
function Hitboxes.place(hitbox: Types.Hitbox, x: number, y: number, facing: number, margin: number?): Shape
	local extra = margin or 0
	return {
		shape = hitbox.shape,
		x = x + facing * hitbox.x,
		y = y + hitbox.y,
		radius = (hitbox.radius or 0) + extra,
		halfWidth = (hitbox.halfWidth or 0) + extra,
		halfHeight = (hitbox.halfHeight or 0) + extra,
	}
end

-- Cette méthode permet de donner la boîte d'une posture lorsque son regard (1 ou -1) est connu. Décalée, elle s'inverse avec le
-- regard. Pour viser ou juger un combattant, passer par Shared.Combat.Hurtbox : pendant un coup, sa boîte suit son corps.
function Hitboxes.hurtbox(boxes: Types.PostureBoxes, posture: string?, facing: number?): Types.Hurtbox
	local box = boxes[posture or Hitboxes.Postures.Standing] or boxes[Hitboxes.Postures.Standing]
	local turned = (facing or 1) < 0
	local limbs = nil
	if box.limbs then
		limbs = {}
		for _, limb in box.limbs do
			table.insert(limbs, {
				left = if turned then -limb.front else -limb.back,
				right = if turned then limb.back else limb.front,
				bottom = limb.bottom,
				top = limb.top,
			})
		end
	end
	return {
		left = if turned then -box.front else -box.back,
		right = if turned then box.back else box.front,
		height = box.height,
		bottom = box.bottom,
		limbs = limbs,
	}
end

-- Cette méthode permet de donner le rectangle du corps d'un combattant lorsque la position de ses pieds et sa boîte sont connues :
-- tout ce qui se saisit, et ce qui se touche hors d'un coup.
function Hitboxes.hurtRect(x: number, y: number, hurtbox: Types.Hurtbox): StageTypes.Rect
	return {
		left = x + hurtbox.left,
		right = x + hurtbox.right,
		bottom = y + (hurtbox.bottom or 0),
		top = y + hurtbox.height,
	}
end

-- Cette méthode permet de donner tous les rectangles où un combattant peut être frappé lorsqu'un coup, un objet ou une explosion le
-- vise : son corps d'abord, puis les membres qu'il lance.
function Hitboxes.hurtRects(x: number, y: number, hurtbox: Types.Hurtbox): { StageTypes.Rect }
	local rects = { Hitboxes.hurtRect(x, y, hurtbox) }
	for _, limb in hurtbox.limbs or {} :: { StageTypes.Rect } do
		table.insert(
			rects,
			{ left = x + limb.left, right = x + limb.right, bottom = y + limb.bottom, top = y + limb.top }
		)
	end
	return rects
end

-- Cette méthode permet de savoir si une zone placée recouvre un rectangle lorsqu'on cherche si un coup touche :
-- un cercle touche s'il atteint le point du rectangle le plus proche de son centre, une boîte si elle le chevauche.
function Hitboxes.overlaps(shape: Shape, rect: StageTypes.Rect): boolean
	if shape.shape == "circle" then
		local nearestX = math.clamp(shape.x, rect.left, rect.right)
		local nearestY = math.clamp(shape.y, rect.bottom, rect.top)
		local dx, dy = shape.x - nearestX, shape.y - nearestY
		return dx * dx + dy * dy <= shape.radius * shape.radius
	end
	return shape.x + shape.halfWidth >= rect.left
		and shape.x - shape.halfWidth <= rect.right
		and shape.y + shape.halfHeight >= rect.bottom
		and shape.y - shape.halfHeight <= rect.top
end

-- Cette méthode permet de donner le premier rectangle qu'une zone recouvre lorsqu'on cherche si elle touche un combattant, et où ;
-- nil si elle les manque tous.
function Hitboxes.struck(shape: Shape, rects: { StageTypes.Rect }): StageTypes.Rect?
	for _, rect in rects do
		if Hitboxes.overlaps(shape, rect) then
			return rect
		end
	end
	return nil
end

-- Cette méthode permet de donner le rectangle qui contient une zone placée lorsqu'on la compare à une autre.
function Hitboxes.bounds(shape: Shape): StageTypes.Rect
	local halfWidth = if shape.shape == "circle" then shape.radius else shape.halfWidth
	local halfHeight = if shape.shape == "circle" then shape.radius else shape.halfHeight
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
	if a.shape == "circle" and b.shape == "circle" then
		local dx, dy, reach = a.x - b.x, a.y - b.y, a.radius + b.radius
		return dx * dx + dy * dy <= reach * reach
	elseif a.shape == "circle" then
		return Hitboxes.overlaps(a, Hitboxes.bounds(b))
	end
	return Hitboxes.overlaps(b, Hitboxes.bounds(a))
end

-- Cette méthode permet de donner le milieu du recouvrement de deux rectangles lorsqu'on place l'éclat d'un croisement ;
-- séparés (tolérance du serveur), le milieu de ce qui les sépare.
function Hitboxes.between(a: StageTypes.Rect, b: StageTypes.Rect): (number, number)
	return (math.max(a.left, b.left) + math.min(a.right, b.right)) / 2,
		(math.max(a.bottom, b.bottom) + math.min(a.top, b.top)) / 2
end

return Hitboxes
