-- Explosion de zone en fonctions pures (issue #29, révision du kit : fusée et bombe du Novice), réutilisable par tout
-- personnage : un cercle centré sur l'objet qui explose touche chaque combattant dont la boîte le recoupe, et l'éjecte
-- loin du centre. Partagée par le client du lanceur (qui cherche les cibles), le serveur (qui les juge avec sa marge
-- de portée), les tests et l'outil de mesure. Aucun accès à workspace. Voir docs/combat.md, « Attaques spéciales ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Projectile = require(ReplicatedStorage.Shared.Combat.Projectile)
local SpecialConfig = require(ReplicatedStorage.Shared.SpecialConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Rect = StageTypes.Rect

local Explosion = {}

-- Combattant que l'explosion peut toucher : identifiant libre, rectangles où il se touche (Hitboxes.hurtRects), et son bouclier levé
-- (Shield.bubble).
export type Candidate = {
	id: any,
	rects: { Rect },
	bubble: Hitboxes.Shape?,
}

-- Cette méthode permet de savoir si une explosion centrée en `x`, `y` (rayon `radius`, agrandi de `margin`) touche
-- une boîte lorsqu'on cherche ses cibles : le point de la boîte le plus proche du centre est dans le cercle.
function Explosion.touches(x: number, y: number, radius: number, rect: Rect, margin: number?): boolean
	local reach = radius + (margin or 0)
	local nearestX = math.clamp(x, rect.left, rect.right)
	local nearestY = math.clamp(y, rect.bottom, rect.top)
	local dx, dy = x - nearestX, y - nearestY
	return dx * dx + dy * dy <= reach * reach
end

-- Cette méthode permet de savoir si une explosion touche un combattant lorsqu'un de ses rectangles, corps ou membre, est dedans, ou sa
-- bulle : si elle l'arrête ou non se juge ensuite (Shield.pierces).
function Explosion.reaches(
	x: number,
	y: number,
	radius: number,
	rects: { Rect },
	margin: number?,
	bubble: Hitboxes.Shape?
): boolean
	if bubble then
		local reach = radius + bubble.radius + (margin or 0)
		if (x - bubble.x) ^ 2 + (y - bubble.y) ^ 2 <= reach * reach then
			return true
		end
	end
	for _, rect in rects do
		if Explosion.touches(x, y, radius, rect, margin) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de donner le côté vers lequel une explosion centrée en `x` éjecte un combattant dont le centre
-- est en `targetX` lorsqu'il est touché : loin du centre ; pile au centre, dans le sens `facing` de l'objet.
function Explosion.side(x: number, targetX: number, facing: number): number
	if targetX > x then
		return 1
	elseif targetX < x then
		return -1
	end
	return if facing < 0 then -1 else 1
end

-- Cette méthode permet de donner le côté vers lequel un objet qui explose (`p`) éjecte un combattant (pieds en `targetX`) lorsqu'il le
-- touche : dans le sens de son vol pour celui qu'il a percuté (`struck`, un seul), loin du centre pour les autres (règle de la référence).
function Explosion.sideOf(p: Projectile.State, targetX: number, struck: boolean): number
	if struck and p.def.contact and math.abs(p.vx) >= SpecialConfig.FLYING_SPEED then
		return if p.vx < 0 then -1 else 1
	end
	return Explosion.side(p.x, targetX, p.facing)
end

-- Cette méthode permet de lister les combattants que touche une explosion (`def`, centrée en `x`, `y`) lorsqu'un
-- objet explose : ceux dont la boîte recoupe le cercle (agrandi de `margin`), le lanceur (`ownerId`) seulement si
-- l'explosion touche aussi son lanceur. Retourne leurs identifiants, dans l'ordre des candidats.
function Explosion.targets(
	def: Types.ExplosionDef,
	x: number,
	y: number,
	candidates: { Candidate },
	ownerId: any,
	margin: number?
): { any }
	local hit = {}
	for _, candidate in candidates do
		local allowed = candidate.id ~= ownerId or def.hurtsOwner == true
		if allowed and Explosion.reaches(x, y, def.radius, candidate.rects, margin, candidate.bubble) then
			table.insert(hit, candidate.id)
		end
	end
	return hit
end

return Explosion
