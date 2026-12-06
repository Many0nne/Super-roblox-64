-- Cadrage de la caméra de combat en fonctions pures : des positions de combattants vers un cadre (centre et
-- demi-hauteur visibles dans le plan), borné par le cadre du stage, puis lissé. Aucun accès à workspace.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Stages.Types)

-- Point du plan de combat (centre du corps d'un combattant).
export type Point = { x: number, y: number }

-- Tranche du plan visible à l'écran : centre et demi-hauteur ; la demi-largeur vaut halfHeight × ratio d'écran.
export type Frame = { x: number, y: number, halfHeight: number }

-- Cadre courant et sa vitesse de variation (par seconde), conservés d'une image à l'autre pour le lissage.
export type State = { frame: Frame, velocity: Frame }

-- Sous-ensemble de CameraConfig lu par le cadrage.
export type Config = {
	MIN_FRAME_HEIGHT: number,
	MAX_FRAME_HEIGHT: number,
	MARGIN_X: number,
	MARGIN_TOP: number,
	MARGIN_BOTTOM: number,
	SMOOTH_TIME: number,
}

local CameraFraming = {}

-- Écart (studs) sous lequel une correction par les bornes du stage est tenue pour un arrondi de calcul
local BOUND_EPSILON = 1e-6

-- Cette méthode permet de donner les demi-hauteurs minimale et maximale du cadre lorsque le ratio d'écran et
-- le cadre du stage sont connus ; le cadre du stage l'emporte sur le zoom minimal s'il est plus petit.
function CameraFraming.halfHeightLimits(bounds: Types.Rect, aspect: number, config: Config): (number, number)
	local maxHalf = math.min(
		config.MAX_FRAME_HEIGHT / 2,
		(bounds.top - bounds.bottom) / 2,
		(bounds.right - bounds.left) / (2 * aspect)
	)
	local minHalf = math.min(config.MIN_FRAME_HEIGHT / 2, maxHalf)
	return minHalf, maxHalf
end

-- Cette méthode permet de ramener un cadre dans les bornes (zoom, puis centre) lorsqu'il a été calculé ou lissé,
-- pour que l'écran ne montre jamais au-delà du cadre du stage.
function CameraFraming.constrain(frame: Frame, bounds: Types.Rect, aspect: number, config: Config): Frame
	local minHalf, maxHalf = CameraFraming.halfHeightLimits(bounds, aspect, config)
	local halfHeight = math.clamp(frame.halfHeight, minHalf, maxHalf)
	local halfWidth = halfHeight * aspect
	return {
		-- math.max d'abord : si le cadre remplit exactement les bornes, les deux limites se rejoignent au centre
		x = math.min(math.max(frame.x, bounds.left + halfWidth), bounds.right - halfWidth),
		y = math.min(math.max(frame.y, bounds.bottom + halfHeight), bounds.top - halfHeight),
		halfHeight = halfHeight,
	}
end

-- Cette méthode permet de calculer le cadre visé (boîte englobante des combattants + marges, bornée par le stage)
-- lorsque des combattants sont présents ; sans combattant elle retourne nil et l'appelant garde le cadre courant.
function CameraFraming.computeTarget(points: { Point }, bounds: Types.Rect, aspect: number, config: Config): Frame?
	if #points == 0 then
		return nil
	end

	local left, right, bottom, top = math.huge, -math.huge, math.huge, -math.huge
	for _, point in points do
		-- Un combattant éjecté au-delà du cadre du stage ne tire pas la caméra plus loin que ce cadre
		local x = math.clamp(point.x, bounds.left, bounds.right)
		local y = math.clamp(point.y, bounds.bottom, bounds.top)
		left, right = math.min(left, x), math.max(right, x)
		bottom, top = math.min(bottom, y), math.max(top, y)
	end
	left -= config.MARGIN_X
	right += config.MARGIN_X
	bottom -= config.MARGIN_BOTTOM
	top += config.MARGIN_TOP

	-- La plus grande des deux contraintes (hauteur, ou largeur ramenée au ratio d'écran) fixe le zoom
	local halfHeight = math.max((top - bottom) / 2, (right - left) / (2 * aspect))
	return CameraFraming.constrain({
		x = (left + right) / 2,
		y = (bottom + top) / 2,
		halfHeight = halfHeight,
	}, bounds, aspect, config)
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
	return { frame = frame, velocity = { x = 0, y = 0, halfHeight = 0 } }
end

-- Cette méthode permet d'avancer le cadre lissé d'un pas de temps vers la cible lorsqu'une image est rendue ;
-- le résultat est rebordé par le stage, et la vitesse d'un axe réellement arrêté par une borne est remise à zéro.
function CameraFraming.step(
	state: State,
	target: Frame,
	dt: number,
	bounds: Types.Rect,
	aspect: number,
	config: Config
): State
	local frame, velocity = state.frame, state.velocity
	-- Même ressort sur les trois axes : le cadre lissé est alors une moyenne pondérée des cadres visés passés, tous
	-- dans le cadre du stage, donc il y reste de lui-même. La borne ci-dessous n'est plus qu'un garde-fou
	-- (changement de ratio d'écran, arrondis) et ne freine pas le mouvement.
	local smoothTime = config.SMOOTH_TIME
	local x, vx = springStep(frame.x, velocity.x, target.x, smoothTime, dt)
	local y, vy = springStep(frame.y, velocity.y, target.y, smoothTime, dt)
	local halfHeight, vh = springStep(frame.halfHeight, velocity.halfHeight, target.halfHeight, smoothTime, dt)

	local constrained = CameraFraming.constrain({ x = x, y = y, halfHeight = halfHeight }, bounds, aspect, config)
	return {
		frame = constrained,
		velocity = {
			-- Tolérance : un cadre qui longe exactement une borne la franchit d'un arrondi à chaque image ;
			-- annuler sa vitesse pour si peu hacherait le mouvement
			x = if math.abs(constrained.x - x) < BOUND_EPSILON then vx else 0,
			y = if math.abs(constrained.y - y) < BOUND_EPSILON then vy else 0,
			halfHeight = if math.abs(constrained.halfHeight - halfHeight) < BOUND_EPSILON then vh else 0,
		},
	}
end

-- Cette méthode permet de convertir une demi-hauteur de cadre en distance entre la caméra et le plan de combat
-- lorsque le champ de vision vertical (en degrés) est connu.
function CameraFraming.distance(halfHeight: number, fieldOfView: number): number
	return halfHeight / math.tan(math.rad(fieldOfView) / 2)
end

return CameraFraming
