-- Mouvement des blocs d'un effet visuel en fonctions pures : tirage des blocs d'un effet à partir de ses couches
-- (Shared.EffectsConfig), puis position, rotation et taille d'un bloc à un âge donné. Rien n'est créé ici : le client
-- (Client.EffectsController) habille des pièces avec le résultat. Voir docs/effects.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EffectsConfig = require(ReplicatedStorage.Shared.EffectsConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)

-- Où et comment jouer un effet. `direction` : 1 ou -1, retourne l'effet vers -X ; `angle` : axe de l'effet en
-- radians (direction d'une éjection), à la place de `direction` ; `strength` : force de 0 à 1 ; `scale` : facteur sur
-- toutes les distances ; `color` : couleur des couches teintées.
export type Placement = {
	x: number,
	y: number,
	z: number,
	direction: number?,
	angle: number?,
	strength: number?,
	scale: number?,
	color: Color3?,
}

-- Bloc en vol : tout ce qu'il faut pour le placer à n'importe quel âge
export type Particle = {
	x: number,
	y: number,
	z: number,
	vx: number,
	vy: number,
	drag: number?,
	gravity: number,
	floor: number?,
	size: number,
	length: number,
	frame: boolean,
	frameStart: number,
	thin: boolean,
	duration: number,
	grow: number,
	hold: number,
	birth: number,
	roll: number,
	tilt: number,
	spin: number,
	color: Color3,
	neon: boolean,
	shape: string,
}

-- Bloc placé : centre, roulis (autour de l'axe de la caméra) et bascule en radians, longueur et épaisseur
export type Pose = {
	x: number,
	y: number,
	z: number,
	roll: number,
	tilt: number,
	length: number,
	thickness: number,
}

local EffectMotion = {}

local DEFAULT_GROW = 0.12
local DEFAULT_HOLD = 0.3
local DEFAULT_BIRTH = 0.85

-- Cette méthode permet de tirer une valeur dans un intervalle lorsqu'un bloc est lancé ; 0 sans intervalle.
local function pick(range: EffectsConfig.Range?, rng: () -> number): number
	if not range then
		return 0
	end
	return range[1] + (range[2] - range[1]) * rng()
end

-- Cette méthode permet de compter les blocs d'une couche lorsqu'un effet de force donnée est joué : au moins un.
local function countOf(layer: EffectsConfig.Layer, strength: number, style: EffectsConfig.Style?): number
	local count = layer.count + (layer.countGain or 0) * strength
	if style and layer.soft then
		count *= style.count
	end
	return math.max(math.floor(count + 0.5), 1)
end

-- Cette méthode permet de lancer un bloc d'une couche lorsqu'un effet est joué : `angle` (radians, avant rotation de
-- l'effet) est sa direction, `side` vaut -1 pour la moitié arrière d'une couche doublée.
local function launch(
	layer: EffectsConfig.Layer,
	at: Placement,
	style: EffectsConfig.Style?,
	angle: number,
	side: number,
	rng: () -> number
): Particle
	local strength, scale = at.strength or 0, at.scale or 1
	local soft = if layer.soft then style else nil
	local size = (pick(layer.size, rng) + (layer.sizeGain or 0) * strength) * scale * (if soft then soft.size else 1)
	local speed = (pick(layer.speed, rng) + (layer.speedGain or 0) * strength) * scale
	local duration = pick(layer.duration, rng) + (layer.durationGain or 0) * strength
	local facing = layer.facing or "tumble"
	-- Une étoile ou un cadre part du bord de son centre : le décalage suit la direction de chaque bloc
	local radial = facing == "along" or facing == "frame"
	local forward, up = pick(layer.x, rng) * scale, pick(layer.y, rng) * scale
	local offsetX = if radial then math.cos(angle) * forward else forward
	local offsetY = if radial then math.sin(angle) * forward + up else up
	local velocityX, velocityY = math.cos(angle) * speed, math.sin(angle) * speed
	offsetX *= side
	velocityX *= side

	-- Axe de l'effet : tourné vers l'éjection, ou simplement retourné vers -X
	if at.angle and not layer.fixed then
		local cos, sin = math.cos(at.angle), math.sin(at.angle)
		offsetX, offsetY = offsetX * cos - offsetY * sin, offsetX * sin + offsetY * cos
		velocityX, velocityY = velocityX * cos - velocityY * sin, velocityX * sin + velocityY * cos
	elseif at.direction and at.direction < 0 then
		offsetX, velocityX = -offsetX, -velocityX
	end

	local roll, tilt = 0, 0
	local spin = math.rad(layer.spin or 0)
	if facing == "tumble" then
		roll, tilt = rng() * math.pi * 2, rng() * math.pi * 2
		if rng() < 0.5 then
			spin = -spin
		end
	elseif facing == "diamond" then
		roll = math.pi / 4
	elseif facing == "along" then
		roll = math.atan2(velocityY, velocityX)
	elseif facing == "frame" then
		roll = math.atan2(velocityY, velocityX) + math.pi / 2
	elseif velocityX < 0 then
		-- À plat : les deux moitiés d'une couche doublée tournent en sens opposés
		spin = -spin
	end

	local strong = strength >= EffectsConfig.STRONG_STRENGTH and layer.strongColors
	local colors = strong or layer.colors
	local color = colors[math.min(math.floor(rng() * #colors) + 1, #colors)]
	if layer.tinted and at.color then
		color = at.color
	end
	return {
		x = at.x + offsetX,
		y = at.y + offsetY,
		z = at.z + pick(layer.z, rng),
		vx = velocityX,
		vy = velocityY,
		drag = layer.drag,
		gravity = (layer.gravity or 0) * scale,
		floor = if layer.floor then at.y else nil,
		size = size,
		length = size * (if layer.stretch then pick(layer.stretch, rng) else 1),
		frame = facing == "frame",
		frameStart = forward,
		thin = layer.thin == true,
		duration = duration * (if soft then soft.duration else 1),
		grow = layer.grow or DEFAULT_GROW,
		hold = layer.hold or DEFAULT_HOLD,
		birth = layer.birth or DEFAULT_BIRTH,
		roll = roll,
		tilt = tilt,
		spin = spin,
		color = color,
		neon = layer.neon == true,
		shape = if soft then soft.shape else "Block",
	}
end

-- Cette méthode permet de tirer tous les blocs d'un effet lorsqu'il est joué au point `at`, dans le style donné ;
-- `rng` rend un nombre de 0 à 1 (tirage fixé dans les tests).
function EffectMotion.build(
	layers: { EffectsConfig.Layer },
	at: Placement,
	style: EffectsConfig.Style?,
	rng: () -> number
): { Particle }
	local particles = {}
	local strength = at.strength or 0
	for _, layer in layers do
		if strength < (layer.minStrength or 0) then
			continue
		end
		local count = countOf(layer, strength, style)
		local from, to = math.rad(layer.angle[1]), math.rad(layer.angle[2])
		for index = 1, count do
			local fraction = if layer.even then (index - 1) / count else rng()
			-- Éventail régulier : centré sur l'intervalle, sauf un tour complet dont les deux bouts se confondent
			if layer.even and to - from < math.pi * 2 - 1e-6 then
				fraction = (index - 0.5) / count
			end
			local angle = from + (to - from) * fraction
			table.insert(particles, launch(layer, at, style, angle, 1, rng))
			if layer.mirrored then
				table.insert(particles, launch(layer, at, style, angle, -1, rng))
			end
		end
	end
	return particles
end

-- Cette méthode permet de calculer la taille relative d'un bloc (0 à 1) lorsque la part écoulée de sa durée est
-- connue : il est presque plein dès la première image, tient, puis rétrécit jusqu'à rien.
function EffectMotion.envelope(p: Particle, fraction: number): number
	if fraction < p.grow then
		return p.birth + (1 - p.birth) * fraction / p.grow
	elseif fraction <= p.hold then
		return 1
	end
	local rest = (fraction - p.hold) / (1 - p.hold)
	return math.max(1 - rest * rest, 0)
end

-- Cette méthode permet de placer un bloc à l'âge `age` (secondes) lorsqu'une image est rendue ; nil une fois sa
-- durée écoulée.
function EffectMotion.sample(p: Particle, age: number): Pose?
	if age >= p.duration then
		return nil
	end
	local t = math.max(age, 0)
	-- Distance parcourue par unité de vitesse : l'élan se perd en exponentielle quand la couche freine
	local travel = if p.drag then p.drag * (1 - math.exp(-t / p.drag)) else t
	local scale = EffectMotion.envelope(p, t / p.duration)
	local thickness = p.size * scale
	local length = if p.thin then p.length else p.length * scale
	if p.frame then
		-- Côté d'un cadre : assez long pour rejoindre ses voisins à la distance où il en est
		length = 2 * (p.frameStart + math.sqrt(p.vx * p.vx + p.vy * p.vy) * travel) + thickness
	end
	local y = p.y + p.vy * travel - 0.5 * p.gravity * t * t
	if p.floor then
		y = math.max(y, p.floor + thickness / 2)
	end
	return {
		x = p.x + p.vx * travel,
		y = y,
		z = p.z,
		roll = p.roll + p.spin * t,
		tilt = p.tilt,
		length = length,
		thickness = thickness,
	}
end

-- Cette méthode permet de garder un bloc au même endroit de l'écran lorsque la caméra bouge pendant l'effet (perte de
-- vie : elle se resserre aussitôt sur les survivants) : du cadre visible au départ (`from`) au cadre en cours (`to`).
function EffectMotion.reframe(pose: Pose, from: StageTypes.Rect, to: StageTypes.Rect): Pose
	local ratio = (to.top - to.bottom) / (from.top - from.bottom)
	return {
		x = to.left + (pose.x - from.left) * ratio,
		y = to.bottom + (pose.y - from.bottom) * ratio,
		z = pose.z,
		roll = pose.roll,
		tilt = pose.tilt,
		length = pose.length * ratio,
		thickness = pose.thickness * ratio,
	}
end

return EffectMotion
