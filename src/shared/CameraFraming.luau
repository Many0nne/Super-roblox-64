-- Cadrage de la caméra de combat en fonctions pures : des combattants vers un cadre (centre et demi-hauteur visibles
-- dans le plan), puis lissé. Aucun accès à workspace. Règles et pièges : docs/stage-camera.md, « Caméra ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Stages.Types)

-- Point du plan de combat.
export type Point = { x: number, y: number }

-- Combattant à cadrer : centre de son corps, sens de son regard (1 vers +X, -1 vers -X), s'il ne fait rien depuis un moment, et ce
-- qui multiplie ses marges (1 par défaut)
export type Subject = { x: number, y: number, facing: number, resting: boolean, scale: number? }

-- Tranche du plan visible à l'écran : centre et demi-hauteur ; la demi-largeur vaut halfHeight × ratio d'écran.
export type Frame = { x: number, y: number, halfHeight: number }

-- Cadre courant, sa vitesse de variation (par seconde), et demi-hauteur visée une fois le resserrement retardé
export type State = { frame: Frame, velocity: Frame, heldHalfHeight: number }

-- Sous-ensemble de CameraConfig lu par le cadrage.
export type Config = {
	MIN_FRAME_HEIGHT: number,
	MAX_FRAME_HEIGHT: number,
	MARGIN_AHEAD: number,
	MARGIN_BEHIND: number,
	MARGIN_VERTICAL: number,
	MARGIN_BY_COUNT: { number },
	REST_MARGIN_SCALE: number,
	LOWERING_SHARE: number,
	LOWERING_FROM: number,
	LOWERING_TO: number,
	EMPTY_FRAME_HEIGHT: number,
	SMOOTH_TIME: number,
	ZOOM_IN_DELAY: number,
	HEAD: number,
	FEET: number,
	HUD_HEAD_ROOM: number,
}

-- Écran relevé en points : taille de l'image entière (marges de sécurité comprises), et hauteur que couvrent les panneaux de
-- vies depuis le bas
export type Screen = { width: number, height: number, covered: number }

local CameraFraming = {}

-- Cette méthode permet de donner le ratio de l'image et la part basse que couvrent les panneaux lorsque la caméra se cadre.
-- Sans écran relevé (HUD pas encore là), le ratio vient de la zone sûre (`safeWidth`, `safeHeight`).
function CameraFraming.view(screen: Screen?, safeWidth: number, safeHeight: number): (number, number)
	if not screen or screen.width <= 0 or screen.height <= 0 then
		return safeWidth / safeHeight, 0
	end
	return screen.width / screen.height, math.clamp(screen.covered / screen.height, 0, 1)
end

-- Cette méthode permet de donner la part de sa hauteur dont le centre du cadre descend lorsque l'étendue à montrer grandit.
local function loweringShare(halfExtent: number, config: Config): number
	local progress = (halfExtent - config.LOWERING_FROM) / (config.LOWERING_TO - config.LOWERING_FROM)
	return math.clamp(progress, 0, 1) * config.LOWERING_SHARE
end

-- Cette méthode permet de calculer le cadre visé lorsque les combattants sont relevés : la plus forte contrainte (hauteur ou
-- largeur) fixe le zoom, et `bounds` borne le suivi. `hudShare` : part basse de l'écran que couvrent les panneaux de vies.
function CameraFraming.computeTarget(
	subjects: { Subject },
	bounds: Types.Rect,
	aspect: number,
	config: Config,
	hudShare: number?
): Frame
	if #subjects == 0 then
		return { x = 0, y = 0, halfHeight = config.EMPTY_FRAME_HEIGHT / 2 }
	end

	local countScale = config.MARGIN_BY_COUNT[math.min(#subjects, #config.MARGIN_BY_COUNT)]
	local left, right, bottom, top = math.huge, -math.huge, math.huge, -math.huge
	local lowest, highest = math.huge, -math.huge
	for _, subject in subjects do
		local x = math.clamp(subject.x, bounds.left, bounds.right)
		local y = math.clamp(subject.y, bounds.bottom, bounds.top)
		local scale = if subject.resting then countScale * config.REST_MARGIN_SCALE else countScale
		scale *= subject.scale or 1
		local ahead, behind = config.MARGIN_AHEAD * scale, config.MARGIN_BEHIND * scale
		left = math.min(left, x - (if subject.facing < 0 then ahead else behind))
		right = math.max(right, x + (if subject.facing < 0 then behind else ahead))
		bottom = math.min(bottom, y - config.MARGIN_VERTICAL * scale)
		top = math.max(top, y + config.MARGIN_VERTICAL * scale)
		lowest, highest = math.min(lowest, y), math.max(highest, y)
	end

	local halfWidth, halfExtentY = (right - left) / 2, (top - bottom) / 2
	-- Place entre les panneaux de vies et le haut de l'écran : sur un écran bas, elle peut demander un cadre un peu plus large
	local clearShare = 1 - (hudShare or 0)
	local clearHalf = (highest + config.HUD_HEAD_ROOM - (lowest - config.FEET)) / (2 * clearShare)
	local halfHeight = math.clamp(
		math.max(halfExtentY, halfWidth / aspect, clearHalf),
		config.MIN_FRAME_HEIGHT / 2,
		config.MAX_FRAME_HEIGHT / 2
	)

	local y = (bottom + top) / 2 * (1 - loweringShare(math.max(halfWidth, halfExtentY), config))
	-- Le cadre descend encore si les panneaux couvrent les pieds du plus bas, et ne descend jamais sous la tête du plus haut
	y = math.min(y, lowest - config.FEET + halfHeight * (2 * clearShare - 1))
	y = math.max(y, highest + config.HEAD - halfHeight)

	return { x = (left + right) / 2, y = y, halfHeight = halfHeight }
end

-- Cette méthode permet d'avancer une valeur vers sa cible avec un ressort amorti critique (solution exacte, stable
-- quel que soit dt) lorsque l'on lisse sans dépassement ni à-coup ; retourne la valeur et sa vitesse.
local function springStep(
	current: number,
	velocity: number,
	target: number,
	smoothTime: number,
	dt: number
): (number, number)
	if smoothTime <= 0 then
		return target, 0
	end
	local omega = 2 / smoothTime
	local offset = current - target
	local drift = velocity + omega * offset
	local decay = math.exp(-omega * dt)
	return target + (offset + drift * dt) * decay, (velocity - omega * drift * dt) * decay
end

-- Cette méthode permet de créer l'état de lissage à partir d'un cadre lorsque la caméra démarre : elle se place
-- directement sur ce cadre, sans animation.
function CameraFraming.newState(frame: Frame): State
	return { frame = frame, velocity = { x = 0, y = 0, halfHeight = 0 }, heldHalfHeight = frame.halfHeight }
end

-- Cette méthode permet d'avancer le cadre lissé d'un pas de temps vers la cible lorsqu'une image est rendue : même ressort
-- sur les trois axes, le resserrement étant d'abord retardé sur la cible.
function CameraFraming.step(state: State, target: Frame, dt: number, config: Config): State
	local held = target.halfHeight
	if state.heldHalfHeight > held and config.ZOOM_IN_DELAY > 0 then
		held += (state.heldHalfHeight - held) * math.exp(-dt / config.ZOOM_IN_DELAY)
	end

	local frame, velocity, smoothTime = state.frame, state.velocity, config.SMOOTH_TIME
	local x, vx = springStep(frame.x, velocity.x, target.x, smoothTime, dt)
	local y, vy = springStep(frame.y, velocity.y, target.y, smoothTime, dt)
	local halfHeight, vh = springStep(frame.halfHeight, velocity.halfHeight, held, smoothTime, dt)
	return {
		frame = { x = x, y = y, halfHeight = halfHeight },
		velocity = { x = vx, y = vy, halfHeight = vh },
		heldHalfHeight = held,
	}
end

-- Cette méthode permet de convertir une demi-hauteur de cadre en distance entre la caméra et le plan de combat
-- lorsque le champ de vision vertical (en degrés) est connu.
function CameraFraming.distance(halfHeight: number, fieldOfView: number): number
	return halfHeight / math.tan(math.rad(fieldOfView) / 2)
end

return CameraFraming
