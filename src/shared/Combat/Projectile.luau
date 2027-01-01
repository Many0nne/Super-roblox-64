-- Objets de combat qui survivent au coup qui les lance (issue #29 : la fusée et la bombe du Novice), en fonctions
-- pures : départ, vol tick par tick (gravité, collisions avec le stage, pose au sol), combattant touché au contact, fin
-- et explosion, et trajet rejoué par le serveur pour juger une explosion annoncée. Un objet se décrit en données dans
-- le kit (Types.ProjectileDef) : un nouveau personnage en lance un sans toucher à ce module. Aucun accès à workspace.
-- Voir docs/combat.md, « Attaques spéciales ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Rect = StageTypes.Rect
type Stage = StageTypes.Stage

local Projectile = {}

-- Raisons de la fin d'un objet
Projectile.Ends = table.freeze({
	Ground = "ground",
	Wall = "wall",
	Lifetime = "lifetime",
	BlastZone = "blast",
	Hit = "hit",
})

-- Tolérance de contact avec le dessus d'un bloc (studs), comme pour le déplacement
local EPSILON = 1e-6

-- Objet en jeu : sa définition, son centre, sa vitesse (studs/s), le regard du lanceur au départ, son âge (ticks,
-- 0 au départ) ; `resting` : posé sur un bloc ; `ended` : raison de sa fin (nil tant qu'il est en jeu).
export type State = {
	def: Types.ProjectileDef,
	x: number,
	y: number,
	vx: number,
	vy: number,
	facing: number,
	age: number,
	resting: boolean,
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
		resting = false,
		ended = nil,
	}
end

-- Cette méthode permet de donner la boîte d'un objet dans le plan lorsqu'on cherche ce qu'il touche ; `margin`
-- l'agrandit.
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

-- Cette méthode permet de savoir si deux rectangles du plan se recouvrent lorsqu'un objet rencontre un bloc, un
-- combattant ou un autre objet.
function Projectile.overlaps(a: Rect, b: Rect): boolean
	return a.left < b.right and a.right > b.left and a.bottom < b.top and a.top > b.bottom
end
local overlaps = Projectile.overlaps

-- Cette méthode permet de retrouver un objet annulé par le serveur lorsqu'un client le retire : le rang de celui de ce coup dont
-- l'âge est le plus proche ; nil s'ils en sont tous trop loin (il a déjà fini ici, une autre fusée vole encore).
function Projectile.nearestAge(objects: { { p: State, slot: string } }, slot: string, age: number): number?
	local best, gap = nil, math.huge
	local clash = CombatConfig.CLASH
	for index, entry in objects do
		local lead = entry.p.age - age
		local distance = math.abs(lead)
		local plausible = lead >= -clash.objectAgeBehind and lead < clash.objectAgeAhead
		if entry.slot == slot and plausible and distance < gap then
			best, gap = index, distance
		end
	end
	return best
end

-- Cette méthode permet de savoir si un objet finit au contact d'un combattant (boîte `rect`, penchée ou non) lorsqu'il est en jeu :
-- seulement un objet de contact, jamais une fois fini.
function Projectile.touches(p: State, rect: Types.HurtRect): boolean
	return p.ended == nil and p.def.contact == true and Hitboxes.meets(Projectile.rect(p), rect)
end

-- Cette méthode permet de savoir si un objet finit au contact d'un combattant lorsqu'une de ses boîtes (Hitboxes.hurtRects) est sur son
-- trajet, ou sa bulle (`bubble`).
function Projectile.meets(p: State, rects: { Types.HurtRect }, bubble: Hitboxes.Shape?): boolean
	if bubble and p.def.contact and not p.ended and Hitboxes.overlaps(bubble, Projectile.rect(p) :: any) then
		return true
	end
	for _, rect in rects do
		if Projectile.touches(p, rect) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de finir un objet lorsqu'il touche un combattant : retourne un nouvel état.
function Projectile.finish(p: State, reason: string): State
	local s = table.clone(p)
	s.ended = reason
	return s
end

-- Cette méthode permet de savoir si un objet fini explose lorsqu'on le retire : toujours, sauf sorti des limites.
function Projectile.explodes(p: State): boolean
	return p.ended ~= nil and p.ended ~= Projectile.Ends.BlastZone
end

-- Cette méthode permet d'avancer un objet d'un tick lorsqu'il est en jeu : gravité, déplacement, puis le stage. Sur
-- le dessus d'un bloc (plateforme traversable comprise), un objet qui se pose s'y arrête et attend, un autre finit
-- (« au sol ») ; contre le côté ou le dessous d'un bloc plein, un objet qui se pose s'arrête de glisser, un autre
-- finit (« mur »). Il finit aussi hors des limites d'éjection ou au bout de sa durée de vie. Retourne un nouvel état.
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
	local xBefore = s.x
	s.x += s.vx * dt
	s.y += s.vy * dt
	s.resting = false
	for _, platform in stage.platforms do
		local box = Projectile.rect(s)
		local rect = platform.rect
		local across = box.right > rect.left and box.left < rect.right
		if across and s.vy <= 0 and bottomBefore >= rect.top - EPSILON and box.bottom <= rect.top then
			s.y = rect.top + def.halfHeight
			if not def.rests then
				s.ended = Projectile.Ends.Ground
				return s
			end
			-- Posé : immobile sur le dessus
			s.vx = 0
			s.vy = 0
			s.resting = true
		elseif not platform.passThrough and overlaps(box, rect) then
			if not def.rests then
				s.ended = Projectile.Ends.Wall
				return s
			end
			-- Contre un mur : il ne glisse plus, il continue de tomber
			s.x = xBefore
			s.vx = 0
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

-- Cette méthode permet de rejouer le trajet d'un objet parti des pieds `feetX`, `feetY` (regard `facing`) jusqu'à
-- l'âge `age` lorsque le serveur juge une explosion annoncée par le lanceur : retourne l'objet à cet âge, ou à sa fin
-- s'il a fini avant (stage, limites, durée de vie). Les combattants n'y sont pas : un objet de contact a pu finir plus
-- tôt sur l'un d'eux, jamais plus tard que ce trajet.
function Projectile.replay(
	def: Types.ProjectileDef,
	feetX: number,
	feetY: number,
	facing: number,
	stage: Stage,
	age: number
): State
	local p = Projectile.spawn(def, feetX, feetY, facing)
	while p.age < age and not p.ended do
		p = Projectile.step(p, stage)
	end
	return p
end

return Projectile
