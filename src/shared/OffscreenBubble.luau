-- Bulle d'un combattant sorti de l'image, en fonctions pures : qui en a une, où elle se pose, sa taille et le sens de sa flèche,
-- d'après le cadre de Shared.CameraFraming. Affichage : Client.BubbleDisplay. Voir docs/stage-camera.md, « Bulle d'un
-- combattant hors de l'image ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CameraFraming = require(ReplicatedStorage.Shared.CameraFraming)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

-- Image entière en points, et rectangle où une bulle peut se poser (zone sûre, moins l'interface), depuis son coin haut gauche
export type Screen = {
	width: number,
	height: number,
	free: { left: number, right: number, top: number, bottom: number },
}

-- Bulle à dessiner : centre en points depuis le coin haut gauche de l'image, points de l'écran pour un point de la référence
-- (taille comprise), et sens de la flèche (radians, 0 vers la droite, positif vers le bas)
export type Bubble = { x: number, y: number, unit: number, angle: number }

-- Ce qu'on retient d'un combattant : hors de l'image, déjà entré en scène, et depuis quand il est dans les limites
type Track = { out: boolean, entered: boolean, insideSince: number? }
export type Memory = { [any]: Track }

-- Sous-ensemble de BubbleConfig lu ici
export type Config = {
	BODY: number,
	INWARD: number,
	RETURN: number,
	AIM: number,
	LENS: number,
	MAX_SIZE: number,
	IMAGE_HEIGHT: number,
	ROOM: number,
	SIDE_GAP: number,
	WINDOW: number,
	ENTRY_DELAY: number,
}

local OffscreenBubble = {}

-- Cette méthode permet de dire si un combattant est entièrement sorti de l'image lorsqu'on connaît ses pieds et le cadre.
-- `wasOut` : il l'était déjà, il doit alors rentrer d'un peu plus pour ne plus l'être.
function OffscreenBubble.isOut(
	feet: CameraFraming.Point,
	frame: CameraFraming.Frame,
	aspect: number,
	wasOut: boolean,
	config: Config
): boolean
	local x, y = feet.x - frame.x, feet.y + config.BODY - frame.y
	local distance = math.sqrt(x * x + y * y)
	if distance <= config.INWARD then
		return false
	end
	local share = 1 - config.INWARD / distance
	local slack = if wasOut then config.RETURN else 0
	return math.abs(x) * share > frame.halfHeight * aspect - slack or math.abs(y) * share > frame.halfHeight - slack
end

-- Cette méthode permet de donner la taille de la bulle lorsque le cadre est connu : plus petite quand la caméra recule, et
-- réduite s'il le faut pour tenir dans la place libre.
function OffscreenBubble.size(frame: CameraFraming.Frame, screen: Screen, config: Config): number
	local seen = config.LENS / frame.halfHeight * config.IMAGE_HEIGHT / 2
	local free = screen.free
	local room = math.min(free.right - free.left, free.bottom - free.top) / (screen.height / config.IMAGE_HEIGHT)
	return math.max(math.min(seen / config.WINDOW, config.MAX_SIZE, room / (2 * config.ROOM)), 0)
end

-- Cette méthode permet de poser la bulle lorsqu'un combattant est hors de l'image : sur la ligne qui va du centre de l'image vers
-- lui, contre le bord, puis ramenée dans la place libre. La flèche part de la bulle et vise le combattant.
function OffscreenBubble.place(
	feet: CameraFraming.Point,
	frame: CameraFraming.Frame,
	screen: Screen,
	config: Config
): Bubble
	local pointsPerStud = screen.height / (2 * frame.halfHeight)
	local targetX = (feet.x - frame.x) * pointsPerStud
	local targetY = -(feet.y + config.AIM - frame.y) * pointsPerStud

	local point = screen.height / config.IMAGE_HEIGHT
	local unit = point * OffscreenBubble.size(frame, screen, config)
	local room = config.ROOM * unit
	local reachX = math.max(screen.width / 2 - room - config.SIDE_GAP * point, 0)
	local reachY = math.max(screen.height / 2 - room, 0)
	-- Une division par zéro donne l'infini : l'autre bord décide
	local share = math.min(reachX / math.abs(targetX), reachY / math.abs(targetY), 1)

	local free = screen.free
	local centerX, centerY = screen.width / 2, screen.height / 2
	local x = math.clamp(centerX + targetX * share, free.left + room, math.max(free.right - room, free.left + room))
	local y = math.clamp(centerY + targetY * share, free.top + room, math.max(free.bottom - room, free.top + room))
	return { x = x, y = y, unit = unit, angle = math.atan2(centerY + targetY - y, centerX + targetX - x) }
end

-- Cette méthode permet de savoir si un combattant est entré en scène lorsqu'on le relève : vu dans l'image, ou resté un moment
-- dans les limites. D'ici là, il n'a pas de bulle.
local function hasEntered(
	track: Track,
	feet: CameraFraming.Point,
	limits: Types.Rect,
	now: number,
	delay: number
): boolean
	if track.entered or not track.out then
		return true
	end
	if feet.x < limits.left or feet.x > limits.right or feet.y < limits.bottom or feet.y > limits.top then
		track.insideSince = nil
		return false
	end
	local since = track.insideSince or now
	track.insideSince = since
	return now - since >= delay
end

-- Cette méthode permet de donner les bulles à dessiner lorsqu'une image est rendue, par combattant présent (`feet` : ses pieds).
-- Un combattant absent du relevé (hors limites, éliminé) est oublié. `memory` est mise à jour.
function OffscreenBubble.update(
	memory: Memory,
	fighters: { [any]: CameraFraming.Point },
	frame: CameraFraming.Frame,
	screen: Screen,
	limits: Types.Rect,
	now: number,
	config: Config
): { [any]: Bubble }
	local bubbles = {}
	for key in memory do
		if not fighters[key] then
			memory[key] = nil
		end
	end
	for key, feet in fighters do
		local track: Track = memory[key] or { out = false, entered = false, insideSince = nil }
		memory[key] = track
		track.out = OffscreenBubble.isOut(feet, frame, screen.width / screen.height, track.out, config)
		track.entered = hasEntered(track, feet, limits, now, config.ENTRY_DELAY)
		if track.out and track.entered then
			bubbles[key] = OffscreenBubble.place(feet, frame, screen, config)
		end
	end
	return bubbles
end

return OffscreenBubble
