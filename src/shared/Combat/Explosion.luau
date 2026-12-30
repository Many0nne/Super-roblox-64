-- Explosion de zone en fonctions pures (issue #29, révision du kit : fusée et bombe du Novice), réutilisable par tout
-- personnage : un cercle centré sur l'objet qui explose touche chaque combattant dont la boîte le recoupe, et l'éjecte
-- loin du centre. Partagée par le client du lanceur (qui cherche les cibles), le serveur (qui les juge avec sa marge
-- de portée), les tests et l'outil de mesure. Aucun accès à workspace. Voir docs/combat.md, « Attaques spéciales ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Projectile = require(ReplicatedStorage.Shared.Combat.Projectile)
local SpecialConfig = require(ReplicatedStorage.Shared.SpecialConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Rect = StageTypes.Rect

local Explosion = {}

-- Combattant que l'explosion peut toucher : identifiant libre et boîte touchée dans le plan.
export type Candidate = {
	id: any,
	rect: Rect,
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

-- Cette méthode permet de donner le côté vers lequel un objet qui explose (`p`) éjecte un combattant (pieds en `targetX`, boîte
-- `rect`) lorsqu'il le touche : celui de son vol s'il l'a percuté en vol, sinon loin du centre (règle de la référence). `margin` : retard
-- du corps vu par le serveur.
function Explosion.sideOf(p: Projectile.State, targetX: number, rect: Rect, margin: number?): number
	local flying = math.abs(p.vx) >= SpecialConfig.FLYING_SPEED
	local onFighter = p.ended == nil or p.ended == Projectile.Ends.Hit
	if p.def.contact and flying and onFighter and Projectile.overlaps(Projectile.rect(p, margin), rect) then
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
		if allowed and Explosion.touches(x, y, def.radius, candidate.rect, margin) then
			table.insert(hit, candidate.id)
		end
	end
	return hit
end

return Explosion
