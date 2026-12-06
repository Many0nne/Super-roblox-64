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

-- Cette méthode permet de donner le rectangle dans lequel un combattant peut être touché lorsque la position de
-- ses pieds est connue.
function Hitboxes.hurtRect(x: number, y: number, hurtbox: Types.Hurtbox): StageTypes.Rect
	return {
		left = x - hurtbox.halfWidth,
		right = x + hurtbox.halfWidth,
		bottom = y,
		top = y + hurtbox.height,
	}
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

return Hitboxes
