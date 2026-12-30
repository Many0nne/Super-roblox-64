-- Relevé d'une éjection en fonctions pures (sonde et outil de mesure) : à partir du coup reçu, suit le combattant
-- tick par tick jusqu'au repos ou à la sortie des limites, et rend la distance parcourue. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Relevé terminé. `distance` : plus grand éloignement du point d'impact (studs) ; `dx`, `dy` : plus grands
-- écarts horizontal et vertical ; `restX`, `restY` : écart final ; `ko` : sorti des limites ; `ticks` : durée
-- depuis l'impact ; `speed`, `angle` (degrés, 0 vers +X), `hitstun` : éjection reçue.
export type Record = {
	label: string,
	speed: number,
	angle: number,
	hitstun: number,
	distance: number,
	dx: number,
	dy: number,
	restX: number,
	restY: number,
	ticks: number,
	ko: boolean,
}

export type Meter = {
	record: Record?,
	startX: number,
	startY: number,
}

local EjectionMeter = {}

-- Vitesse horizontale (studs/s) sous laquelle un combattant posé est tenu pour arrêté
local REST_SPEED = 0.05
-- Ticks au bout desquels un relevé est clos même sans repos (combattant qui reprend la main en l'air et ne se pose pas)
local MAX_TICKS = 900

-- Cette méthode permet de créer un relevé vide lorsque la sonde démarre.
function EjectionMeter.new(): Meter
	return { record = nil, startX = 0, startY = 0 }
end

-- Cette méthode permet d'ouvrir un relevé lorsqu'un combattant reçoit un coup ; `label` dit quel coup et à quel
-- pourcentage. Un relevé en cours est abandonné : c'est le dernier coup reçu qui est mesuré.
function EjectionMeter.begin(meter: Meter, x: number, y: number, launch: Types.Launch, label: string)
	meter.startX = x
	meter.startY = y
	meter.record = {
		label = label,
		speed = math.sqrt(launch.vx * launch.vx + launch.vy * launch.vy),
		angle = math.deg(math.atan2(launch.vy, launch.vx)),
		hitstun = launch.hitstun,
		distance = 0,
		dx = 0,
		dy = 0,
		restX = 0,
		restY = 0,
		ticks = 0,
		ko = false,
	}
end

-- Cette méthode permet de suivre un combattant éjecté lorsqu'un tick vient d'être simulé ; `outside` : il est sorti
-- des limites du stage. Retourne le relevé quand il se termine (repos au sol, sortie des limites), nil sinon.
function EjectionMeter.push(meter: Meter, state: Fighter.State, outside: boolean): Record?
	local record = meter.record
	if not record then
		return nil
	end
	local body = state.body
	local dx, dy = body.x - meter.startX, body.y - meter.startY
	record.ticks += 1
	record.restX, record.restY = dx, dy
	record.dx = math.max(record.dx, math.abs(dx))
	record.dy = math.max(record.dy, math.abs(dy))
	record.distance = math.max(record.distance, math.sqrt(dx * dx + dy * dy))
	record.ko = outside
	local settled = state.hitlag == 0
		and state.pending == nil
		and state.hitstun == 0
		and body.grounded
		and math.abs(body.vx) <= REST_SPEED
		and body.pushX == 0
	if outside or settled or record.ticks >= MAX_TICKS then
		meter.record = nil
		return record
	end
	return nil
end

-- Cette méthode permet d'écrire un relevé en une ligne lorsque la sonde l'envoie dans la console.
function EjectionMeter.describe(record: Record, tickDuration: number): string
	return string.format(
		"%s : %.1f studs/s à %.0f°, étourdi %d ticks, éloignement max %.1f studs (dx %.1f, dy %.1f), %s en %.2f s",
		record.label,
		record.speed,
		record.angle,
		record.hitstun,
		record.distance,
		record.dx,
		record.dy,
		if record.ko then "sorti des limites" else string.format("repos à %+.1f studs", record.restX),
		record.ticks * tickDuration
	)
end

return EjectionMeter
