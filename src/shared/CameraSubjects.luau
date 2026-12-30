-- Qui la caméra cadre, en fonctions pures : d'un relevé des combattants présents vers les sujets de Shared.CameraFraming.
-- Retient depuis quand chacun ne fait rien, le point de sortie d'un éjecté, et la place de celui qu'on remplace.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CameraFraming = require(ReplicatedStorage.Shared.CameraFraming)

-- Combattant vu à une image : centre de son corps, sens de son regard, s'il est occupé (coup, garde, rebord, au sol…), et ce qui
-- multiplie ses marges (sur son socle de réapparition)
export type Sighting = { x: number, y: number, facing: number, busy: boolean, scale: number? }

-- Ce que le serveur dit d'un combattant qui n'est plus en jeu : son point de sortie (nil : pas éjecté), et s'il a quitté la partie
export type Absence = { exit: CameraFraming.Point?, left: boolean }

-- Combattant suivi : dernier sujet cadré, heure où il a été vu, et point qu'il n'a pas quitté depuis `restSince`
type Track = { subject: CameraFraming.Subject, seenAt: number, restX: number, restY: number, restSince: number }

-- Combattants suivis, et derniers sujets cadrés avec leur heure
export type Memory = { tracks: { [any]: Track }, shown: { CameraFraming.Subject }, shownAt: number }

-- Sous-ensemble de CameraConfig lu ici
export type Config = { REST_DELAY: number, REST_TOLERANCE: number, EXIT_HOLD: number, ABSENCE_HOLD: number }

local CameraSubjects = {}

-- Cette méthode permet de créer la mémoire du suivi lorsque la caméra démarre : personne n'a encore été cadré.
function CameraSubjects.newMemory(): Memory
	return { tracks = {}, shown = {}, shownAt = -math.huge }
end

-- Cette méthode permet de suivre un combattant présent lorsqu'une image est rendue : il est au repos s'il n'a ni bougé ni agi
-- depuis REST_DELAY secondes.
local function follow(track: Track?, sighting: Sighting, now: number, config: Config): Track
	local restX, restY, restSince = sighting.x, sighting.y, now
	if
		track
		and not sighting.busy
		and math.abs(sighting.x - track.restX) <= config.REST_TOLERANCE
		and math.abs(sighting.y - track.restY) <= config.REST_TOLERANCE
	then
		restX, restY, restSince = track.restX, track.restY, track.restSince
	end
	local subject = {
		x = sighting.x,
		y = sighting.y,
		facing = sighting.facing,
		resting = now - restSince >= config.REST_DELAY,
		scale = sighting.scale,
	}
	return { subject = subject, seenAt = now, restX = restX, restY = restY, restSince = restSince }
end

-- Cette méthode permet de donner ce qui reste à cadrer d'un combattant absent : son point de sortie s'il est éjecté, sa place
-- s'il est remplacé (changement de personnage, chargement) ; nil une fois le délai passé ou s'il a quitté la partie.
local function linger(track: Track, absence: Absence?, now: number, config: Config): CameraFraming.Subject?
	local exit = absence and absence.exit
	local elapsed = now - track.seenAt
	if exit then
		return if elapsed < config.EXIT_HOLD
			then { x = exit.x, y = exit.y, facing = track.subject.facing, resting = false }
			else nil
	end
	local left = absence ~= nil and absence.left
	return if not left and elapsed < config.ABSENCE_HOLD then track.subject else nil
end

-- Cette méthode permet de donner les sujets à cadrer lorsqu'une image est rendue : les présents (`sightings`), puis les absents
-- que l'on garde (`absences`). Sans personne, les derniers cadrés restent un moment. `memory` est mise à jour.
function CameraSubjects.update(
	memory: Memory,
	sightings: { [any]: Sighting },
	absences: { [any]: Absence },
	now: number,
	config: Config
): { CameraFraming.Subject }
	local tracks = memory.tracks
	local subjects = {}
	for key, sighting in sightings do
		local track = follow(tracks[key], sighting, now, config)
		tracks[key] = track
		table.insert(subjects, track.subject)
	end
	for key, track in tracks do
		if not sightings[key] then
			local subject = linger(track, absences[key], now, config)
			if subject then
				table.insert(subjects, subject)
				-- À son retour, son repos repart de zéro, même au même endroit
				track.restX = math.huge
			else
				tracks[key] = nil
			end
		end
	end
	if #subjects > 0 then
		memory.shown, memory.shownAt = subjects, now
	elseif now - memory.shownAt >= config.ABSENCE_HOLD then
		memory.shown = {}
	end
	return memory.shown
end

return CameraSubjects
