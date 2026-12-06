-- Mesure de l'inertie d'un combattant en fonctions pures : à partir des états successifs de la simulation, elle
-- relève chaque changement de vitesse horizontale (mise en vitesse, arrêt, demi-tour, contrôle aérien) et chaque
-- passage en l'air (élan à l'appui, au décollage, à l'atterrissage). Sert à la sonde en jeu
-- (Client.Debug.MovementProbe) : les durées sont exactes au tick près, comme celles des tests Lune.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = require(ReplicatedStorage.Shared.Movement)

-- Changement de vitesse horizontale entre deux paliers, au sol ou en l'air. `ticks` : durée du changement ;
-- `distance` : déplacement net pendant ce temps ; `lostTicks` et `slide` : durée et glisse jusqu'à l'annulation de
-- l'élan de départ (arrêt ou demi-tour) ; `cut` : interrompu par un décollage ou un atterrissage alors que la
-- vitesse changeait encore.
export type SpeedChange = {
	kind: "speed",
	grounded: boolean,
	fromVx: number,
	toVx: number,
	ticks: number,
	distance: number,
	lostTicks: number?,
	slide: number?,
	cut: boolean,
}

-- Passage en l'air : vitesse horizontale au tick qui précède la préparation du saut, au dernier tick au sol et à
-- l'atterrissage, et nombre de ticks en l'air.
export type AirTime = {
	kind: "air",
	pressVx: number,
	takeoffVx: number,
	landingVx: number,
	ticks: number,
}

export type Event = SpeedChange | AirTime

type Segment = {
	grounded: boolean,
	rising: boolean,
	fromVx: number,
	toVx: number,
	startX: number,
	endX: number,
	ticks: number,
	quiet: number,
	lostTicks: number?,
	slide: number?,
}

type Flight = {
	pressVx: number,
	takeoffVx: number,
	ticks: number,
}

export type Meter = {
	-- Ticks à vitesse constante qui terminent un changement de vitesse
	quietTicks: number,
	lastX: number?,
	lastVx: number?,
	pressVx: number?,
	segment: Segment?,
	flight: Flight?,
}

local InertiaMeter = {}

-- Cette méthode permet de créer un relevé vide lorsqu'une sonde démarre ; `quietTicks` : ticks à vitesse constante
-- au bout desquels un changement de vitesse est tenu pour terminé.
function InertiaMeter.new(quietTicks: number): Meter
	return { quietTicks = quietTicks }
end

-- Cette méthode permet d'abandonner les relevés en cours lorsque la suite des états est rompue (réapparition,
-- sonde coupée puis relancée).
function InertiaMeter.reset(meter: Meter)
	meter.lastX = nil
	meter.lastVx = nil
	meter.pressVx = nil
	meter.segment = nil
	meter.flight = nil
end

-- Cette méthode permet de clore un changement de vitesse lorsque la vitesse s'est stabilisée, a changé de sens de
-- variation, ou que le combattant a décollé ou atterri (`cut`).
local function close(segment: Segment, cut: boolean): SpeedChange
	return {
		kind = "speed",
		grounded = segment.grounded,
		fromVx = segment.fromVx,
		toVx = segment.toVx,
		ticks = segment.ticks,
		distance = segment.endX - segment.startX,
		lostTicks = segment.lostTicks,
		slide = segment.slide,
		cut = cut,
	}
end

-- Cette méthode permet de relever un tick de la simulation (état avant, état après) ; elle retourne les mesures
-- qui se terminent à ce tick, le plus souvent aucune.
function InertiaMeter.push(meter: Meter, previous: Movement.State, current: Movement.State): { Event }
	local events: { Event } = {}
	-- L'état d'avant n'est pas celui du tick précédent : autre personnage ou relevé interrompu
	if meter.lastX ~= previous.x or meter.lastVx ~= previous.vx then
		InertiaMeter.reset(meter)
	end
	meter.lastX, meter.lastVx = current.x, current.vx

	-- Passage en l'air
	if current.name == Movement.States.JumpSquat and previous.name ~= Movement.States.JumpSquat then
		meter.pressVx = previous.vx
	end
	if previous.grounded and not current.grounded then
		meter.flight = { pressVx = meter.pressVx or previous.vx, takeoffVx = previous.vx, ticks = 0 }
		meter.pressVx = nil
	end
	local flight = meter.flight
	if flight then
		if current.grounded then
			local air: AirTime = {
				kind = "air",
				pressVx = flight.pressVx,
				takeoffVx = flight.takeoffVx,
				landingVx = current.vx,
				ticks = flight.ticks,
			}
			table.insert(events, air)
			meter.flight = nil
		else
			flight.ticks += 1
		end
	end

	-- Changement de vitesse : il se termine au décollage, à l'atterrissage, ou quand la vitesse repart dans l'autre sens
	-- Un tick qui commence ou finit en l'air compte en l'air : sa vitesse y a été calculée (décollage, atterrissage)
	local delta = current.vx - previous.vx
	local grounded = previous.grounded and current.grounded
	local segment = meter.segment
	if segment and segment.grounded ~= grounded then
		-- Coupé seulement si la vitesse changeait encore : un changement déjà stabilisé est une mesure complète
		table.insert(events, close(segment, segment.quiet == 0))
		segment = nil
	elseif segment and delta ~= 0 and (delta > 0) ~= segment.rising then
		table.insert(events, close(segment, false))
		segment = nil
	end
	if not segment and delta ~= 0 then
		segment = {
			grounded = grounded,
			rising = delta > 0,
			fromVx = previous.vx,
			toVx = previous.vx,
			startX = previous.x,
			endX = previous.x,
			ticks = 0,
			quiet = 0,
		}
	end
	if segment then
		if delta ~= 0 then
			-- Les ticks à vitesse constante déjà passés (palier plus court que quietTicks) font partie du changement
			segment.ticks += segment.quiet + 1
			segment.quiet = 0
			segment.toVx = current.vx
			segment.endX = current.x
			if segment.lostTicks == nil and segment.fromVx ~= 0 and current.vx * segment.fromVx <= 0 then
				segment.lostTicks = segment.ticks
				segment.slide = current.x - segment.startX
			end
		else
			segment.quiet += 1
			if segment.quiet >= meter.quietTicks then
				table.insert(events, close(segment, false))
				segment = nil
			end
		end
	end
	meter.segment = segment
	return events
end

-- Cette méthode permet d'exprimer une vitesse en pourcentage d'une vitesse de référence non nulle lorsqu'une
-- mesure donne la part d'élan gardée ; un résultat nul est rendu sans signe.
local function percent(value: number, reference: number): number
	local ratio = value / reference * 100
	return if ratio == 0 then 0 else ratio
end

-- Cette méthode permet d'écrire une mesure en une ligne lisible lorsque la sonde l'envoie dans la console ;
-- `tickDuration` convertit les ticks en secondes.
function InertiaMeter.describe(event: Event, tickDuration: number): string
	if event.kind == "air" then
		local line = string.format(
			"en l'air %.2f s : %+.1f studs/s à l'appui, %+.1f au décollage",
			event.ticks * tickDuration,
			event.pressVx,
			event.takeoffVx
		)
		if event.pressVx ~= 0 then
			return string.format(
				"%s (%.0f %%), %+.1f à l'atterrissage (%.0f %%)",
				line,
				percent(event.takeoffVx, event.pressVx),
				event.landingVx,
				percent(event.landingVx, event.pressVx)
			)
		end
		return string.format("%s, %+.1f à l'atterrissage", line, event.landingVx)
	end

	local line = string.format(
		"%s : %+.1f -> %+.1f studs/s en %.2f s, déplacement %+.1f studs",
		if event.grounded then "sol" else "air",
		event.fromVx,
		event.toVx,
		event.ticks * tickDuration,
		event.distance
	)
	local lostTicks, slide = event.lostTicks, event.slide
	if lostTicks and slide and lostTicks < event.ticks then
		line ..= string.format(" (élan perdu en %.2f s, %+.1f studs de glisse)", lostTicks * tickDuration, slide)
	end
	if event.cut then
		line ..= if event.grounded then ", coupé par le décollage" else ", coupé par l'atterrissage"
	end
	return line
end

return InertiaMeter
