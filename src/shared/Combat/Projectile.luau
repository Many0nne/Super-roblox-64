-- Objets de combat qui survivent au coup qui les lance (issue #29 : la brique du Novice), en fonctions pures : départ,
-- vol tick par tick (gravité, collisions avec le stage), cible touchée, et trajet rejoué par le serveur pour juger un
-- coup annoncé. Un objet se décrit en données dans le kit (Types.ProjectileDef) : un nouveau personnage en lance un
-- sans toucher à ce module. Aucun accès à workspace. Voir docs/combat.md, « Attaques spéciales ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Rect = StageTypes.Rect
type Stage = StageTypes.Stage

local Projectile = {}

-- Raisons de la disparition d'un objet
Projectile.Ends = table.freeze({
	Ground = "ground",
	Wall = "wall",
	Lifetime = "lifetime",
	BlastZone = "blast",
	Hit = "hit",
})

-- Tolérance de contact avec le dessus d'un bloc (studs), comme pour le déplacement
local EPSILON = 1e-6

-- Objet en vol : sa définition, son centre, sa vitesse (studs/s), le regard du lanceur au départ, son âge (ticks,
-- 0 au départ) ; `ended` : raison de sa disparition (nil tant qu'il vole).
export type State = {
	def: Types.ProjectileDef,
	x: number,
	y: number,
	vx: number,
	vy: number,
	facing: number,
	age: number,
	ended: string?,
}

-- Cette méthode permet de créer un objet lorsqu'il part : placé devant le lanceur (pieds en `feetX`, `feetY`,
-- regard `facing`), avec sa vitesse de départ dans le sens du regard.
function Projectile.spawn(def: Types.ProjectileDef, feetX: number, feetY: number, facing: number): State
	local sign = if facing < 0 then -1 else 1
	return {
		def = def,
		x = feetX + sign * def.x,
		y = feetY + def.y,
		vx = sign * def.vx,
		vy = def.vy,
		facing = sign,
		age = 0,
		ended = nil,
	}
end

-- Cette méthode permet de donner la boîte d'un objet dans le plan lorsqu'on cherche ce qu'il touche ; `margin`
-- l'agrandit (marge de portée du serveur).
function Projectile.rect(p: State, margin: number?): Rect
	local extra = margin or 0
	local def = p.def
	return {
		left = p.x - def.halfWidth - extra,
		right = p.x + def.halfWidth + extra,
		bottom = p.y - def.halfHeight - extra,
		top = p.y + def.halfHeight + extra,
	}
end

-- Cette méthode permet de savoir si deux rectangles du plan se recouvrent lorsqu'un objet rencontre un bloc ou une
-- cible.
local function overlaps(a: Rect, b: Rect): boolean
	return a.left < b.right and a.right > b.left and a.bottom < b.top and a.top > b.bottom
end

-- Cette méthode permet de savoir si un objet touche une cible (boîte `rect`) lorsqu'il vole ; jamais une fois
-- disparu.
function Projectile.touches(p: State, rect: Rect, margin: number?): boolean
	return p.ended == nil and overlaps(Projectile.rect(p, margin), rect)
end

-- Cette méthode permet de faire disparaître un objet lorsqu'il touche une cible (ou qu'un bouclier l'arrête) :
-- retourne un nouvel état.
function Projectile.finish(p: State, reason: string): State
	local s = table.clone(p)
	s.ended = reason
	return s
end

-- Cette méthode permet d'avancer un objet d'un tick lorsqu'il vole : gravité, déplacement, puis disparition s'il
-- touche le stage (dessus d'un bloc, plateforme traversable comprise : « au sol » ; côté ou dessous d'un bloc plein :
-- « mur »), sort des limites d'éjection ou atteint sa durée de vie. Retourne un nouvel état.
function Projectile.step(p: State, stage: Stage): State
	if p.ended then
		return p
	end
	local dt = MovementConfig.TICK_DURATION
	local def = p.def
	local s = table.clone(p)
	s.age += 1
	s.vy = math.max(s.vy - def.gravity * dt, -def.maxFallSpeed)
	local bottomBefore = s.y - def.halfHeight
	s.x += s.vx * dt
	s.y += s.vy * dt
	local box = Projectile.rect(s)
	for _, platform in stage.platforms do
		local rect = platform.rect
		local across = box.right > rect.left and box.left < rect.right
		if across and s.vy <= 0 and bottomBefore >= rect.top - EPSILON and box.bottom <= rect.top then
			-- Posé sur le dessus : il s'arrête au contact
			s.y = rect.top + def.halfHeight
			s.ended = Projectile.Ends.Ground
			return s
		elseif not platform.passThrough and overlaps(box, rect) then
			s.ended = Projectile.Ends.Wall
			return s
		end
	end
	local zone = stage.blastZone
	if s.x < zone.left or s.x > zone.right or s.y < zone.bottom or s.y > zone.top then
		s.ended = Projectile.Ends.BlastZone
	elseif s.age >= def.lifetime then
		s.ended = Projectile.Ends.Lifetime
	end
	return s
end

-- Cette méthode permet de savoir si un objet parti des pieds `feetX`, `feetY` (regard `facing`) a pu toucher une
-- cible (`rect`) à un âge compris entre `fromAge` et `toAge` (ticks) lorsque le serveur juge un coup annoncé par le
-- lanceur : le trajet est rejoué depuis le départ, la boîte agrandie de `margin`.
function Projectile.reaches(
	def: Types.ProjectileDef,
	feetX: number,
	feetY: number,
	facing: number,
	stage: Stage,
	fromAge: number,
	toAge: number,
	rect: Rect,
	margin: number
): boolean
	local p = Projectile.spawn(def, feetX, feetY, facing)
	while p.age <= toAge do
		if p.age >= fromAge and Projectile.touches(p, rect, margin) then
			return true
		end
		if p.ended then
			return false
		end
		p = Projectile.step(p, stage)
	end
	return false
end

return Projectile
