-- Quand jouer un effet visuel, en fonctions pures : effets de déplacement déduits de deux états successifs de la
-- simulation (même règle pour le joueur local et pour le mannequin du serveur), force et point d'un coup, bord de
-- l'écran d'une perte de vie, contrôle des annonces d'un client. La simulation, elle, ignore tout des effets.
-- Voir docs/effects.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local EffectsConfig = require(ReplicatedStorage.Shared.EffectsConfig)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Movement = require(ReplicatedStorage.Shared.Movement)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Kinds = EffectsConfig.Kinds
local States = Fighter.States

-- Effet de déplacement : sorte (EffectsConfig.Kinds), point au niveau des pieds, sens (1 ou -1), force de 0 à 1
export type Motion = {
	kind: string,
	x: number,
	y: number,
	direction: number,
	strength: number,
}

-- Débit d'annonces d'un joueur : réserve restante et heure (secondes) du dernier relevé
export type Bucket = { tokens: number, at: number }

local EffectEvents = {}

-- Cette méthode permet de ramener une valeur entre deux bornes à une force de 0 à 1 lorsqu'un effet en dépend.
local function ratio(value: number, low: number, high: number): number
	return math.clamp((value - low) / (high - low), 0, 1)
end

-- Cette méthode permet de savoir si un combattant freine à contresens de la direction tenue (demi-tour) lorsqu'un
-- tick est comparé au précédent.
local function isTurning(state: Fighter.State): boolean
	return state.name == States.Skid and state.direction ~= 0 and state.body.vx * state.direction < 0
end

-- Cette méthode permet de savoir si un combattant vient de toucher le sol pour de bon lorsqu'un tick se termine : pas
-- quand une remontée du rebord ou une prise l'y pose. Un rebond d'éjection compte aussi (il repart vers le haut).
local function hasLanded(previous: Fighter.State, current: Fighter.State): boolean
	if previous.body.grounded or previous.ledgePlatform ~= nil or previous.held or current.held then
		return false
	end
	local bounced = previous.hitstun > 0
		and previous.hitlag == 0
		and previous.body.vy < 0
		and current.body.vy > 0
		and not current.body.grounded
	return current.body.grounded or bounced
end

-- Cette méthode permet de déduire les effets de déplacement d'un tick lorsque l'état d'avant et d'après sont connus :
-- départ de course, freinage, demi-tour, réception, saut en l'air. Rien pendant un arrêt sur image.
function EffectEvents.motion(
	previous: Fighter.State,
	current: Fighter.State,
	stats: CharacterTypes.MovementStats
): { Motion }
	local events: { Motion } = {}
	if current.hitlag > 0 then
		return events
	end
	local before, after = previous.body, current.body

	-- Cette méthode permet d'ajouter un effet aux pieds du combattant lorsqu'une transition le demande.
	local function add(kind: string, direction: number, strength: number)
		table.insert(events, {
			kind = kind,
			x = after.x,
			y = after.y,
			direction = if direction < 0 then -1 else 1,
			strength = strength,
		})
	end

	if hasLanded(previous, current) then
		local _, vy = Movement.velocity(before)
		local strength = ratio(-vy, EffectsConfig.LAND_MIN_SPEED, EffectsConfig.LAND_MAX_SPEED)
		add(Kinds.Land, after.vx, strength)
	end
	-- Départ de course : premier tick du départ instantané, ou entrée en course d'un personnage qui n'en a pas. Se
	-- recevoir en pleine course n'est pas un départ
	local dashes = after.dash == 1 and before.dash ~= 1
	local accelerates = current.name == States.Run
		and (previous.name == States.Idle or previous.name == States.Walk or previous.name == States.Land)
		and stats.dashSpeed == 0
		and math.abs(before.vx) <= stats.walkSpeed
	if after.grounded and (dashes or accelerates) then
		add(Kinds.RunStart, after.facing, 1)
	end
	if isTurning(current) and not isTurning(previous) then
		add(Kinds.Turn, after.vx, 1)
	elseif current.name == States.Skid and previous.name ~= States.Skid then
		add(Kinds.Brake, after.vx, 1)
	end
	if not after.grounded and current.name == States.AirJump and after.airJumpsLeft < before.airJumpsLeft then
		add(Kinds.AirJump, if after.vx ~= 0 then after.vx else after.facing, 1)
	end
	return events
end

-- Cette méthode permet de calculer la force d'un éclat (0 à 1) lorsque la vitesse d'éjection est connue.
function EffectEvents.strikeStrength(speed: number): number
	return ratio(speed, EffectsConfig.STRIKE_MIN_SPEED, EffectsConfig.STRIKE_MAX_SPEED)
end

-- Cette méthode permet de donner la taille de l'éclat de deux attaques qui se croisent (issue #97) lorsque les dégâts annulés
-- sont connus : 1 à CLASH_DAMAGE points, elle grandit plus vite au-dessus qu'elle ne rétrécit en dessous.
function EffectEvents.clashScale(damage: number): number
	local gap = damage - EffectsConfig.CLASH_DAMAGE
	return 1 + gap * (if gap < 0 then EffectsConfig.CLASH_SCALE_BELOW else EffectsConfig.CLASH_SCALE_ABOVE)
end

-- Cette méthode permet d'orienter l'éclat d'un coup (angle en radians, force) lorsque l'éjection est connue : dans
-- son sens (rebond compris si la cible est au sol), ou à l'opposé de l'attaquant s'il est bloqué ou n'éjecte pas.
function EffectEvents.strikeAim(
	vx: number,
	vy: number,
	side: number,
	blocked: boolean,
	grounded: boolean
): (number, number)
	if grounded and vy < 0 and not blocked then
		vy = -vy * CombatConfig.GROUND_REFLECT
	end
	local speed = math.sqrt(vx * vx + vy * vy)
	local away = if side > 0 then 0 else math.pi
	return if blocked or speed == 0 then away else math.atan2(vy, vx), EffectEvents.strikeStrength(speed)
end

-- Cette méthode permet de calculer la force d'une traînée (0 à 1) lorsqu'un combattant éjecté vole à `speed` ; nil
-- s'il ne va pas assez vite pour en laisser une.
function EffectEvents.trailStrength(speed: number): number?
	if speed < EffectsConfig.TRAIL_MIN_SPEED then
		return nil
	end
	return ratio(speed, EffectsConfig.TRAIL_MIN_SPEED, EffectsConfig.TRAIL_MAX_SPEED)
end

-- Cette méthode permet de trouver où un coup touche, par rapport aux pieds de la cible, lorsqu'on place l'éclat : milieu
-- du recouvrement zone et boîte, ou sans zone (`shape` nil) bord tourné vers l'attaquant (`side` : côté de la cible).
function EffectEvents.contact(
	shape: Hitboxes.Shape?,
	x: number,
	y: number,
	hurtbox: Types.Hurtbox,
	side: number
): (number, number)
	if not shape then
		return -side * hurtbox.halfWidth, hurtbox.height * EffectsConfig.STRIKE_DEFAULT_HEIGHT
	end
	local rect = Hitboxes.hurtRect(x, y, hurtbox)
	local halfWidth = if shape.shape == "circle" then shape.radius else shape.halfWidth
	local halfHeight = if shape.shape == "circle" then shape.radius else shape.halfHeight
	-- Bornes ramenées dans la boîte : la portée tolérée par le serveur peut laisser un écart entre les deux
	local left = math.clamp(shape.x - halfWidth, rect.left, rect.right)
	local right = math.clamp(shape.x + halfWidth, rect.left, rect.right)
	local bottom = math.clamp(shape.y - halfHeight, rect.bottom, rect.top)
	local top = math.clamp(shape.y + halfHeight, rect.bottom, rect.top)
	return (left + right) / 2 - x, (bottom + top) / 2 - y
end

-- Cette méthode permet de placer l'effet d'une perte de vie lorsque le combattant est sorti hors champ : le point du
-- cadre visible (`view`) le plus proche de sa sortie, et l'angle (radians) qui va de là vers le centre du cadre.
function EffectEvents.knockOutPoint(view: StageTypes.Rect, x: number, y: number): (number, number, number)
	local margin = EffectsConfig.KNOCK_OUT_MARGIN
	local px = math.clamp(x, view.left + margin, view.right - margin)
	local py = math.clamp(y, view.bottom + margin, view.top - margin)
	local cx, cy = (view.left + view.right) / 2, (view.bottom + view.top) / 2
	return px, py, math.atan2(cy - py, cx - px)
end

-- Cette méthode permet de savoir si une valeur reçue du réseau est un nombre fini lorsqu'une annonce est contrôlée.
local function isFinite(value: unknown): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- Cette méthode permet de contrôler un effet annoncé par un client lorsque le serveur va le relayer (types, sorte,
-- distance aux pieds du combattant, `fromX` et `fromY`) ; retourne l'effet remis en forme, ou nil.
function EffectEvents.checkMotion(
	kind: unknown,
	x: unknown,
	y: unknown,
	direction: unknown,
	strength: unknown,
	fromX: number,
	fromY: number
): Motion?
	if type(kind) ~= "string" or (Kinds :: { [string]: string })[kind] == nil then
		return nil
	elseif not (isFinite(x) and isFinite(y) and isFinite(direction) and isFinite(strength)) then
		return nil
	end
	local dx, dy = (x :: number) - fromX, (y :: number) - fromY
	-- Écrit ainsi, une position du combattant inconnue (infinie) refuse aussi
	if not (dx * dx + dy * dy <= EffectsConfig.MOTION_MAX_DISTANCE ^ 2) then
		return nil
	end
	return {
		kind = kind,
		x = x :: number,
		y = y :: number,
		direction = if (direction :: number) < 0 then -1 else 1,
		strength = math.clamp(strength :: number, 0, 1),
	}
end

-- Cette méthode permet de limiter le débit des annonces d'un joueur lorsqu'il en envoie une à l'heure `now`
-- (secondes) : retourne vrai et la décompte s'il lui en reste.
function EffectEvents.take(bucket: Bucket, now: number): boolean
	local refill = math.max(now - bucket.at, 0) * EffectsConfig.MOTION_RATE
	bucket.tokens = math.min(bucket.tokens + refill, EffectsConfig.MOTION_BURST)
	bucket.at = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

return EffectEvents
