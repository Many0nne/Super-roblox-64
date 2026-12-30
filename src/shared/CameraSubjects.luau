-- Qui la caméra cadre, en fonctions pures : d'un relevé des combattants présents vers les sujets de Shared.CameraFraming.
-- Retient depuis quand chacun ne fait rien, et garde un instant le point de sortie d'un combattant éjecté.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CameraFraming = require(ReplicatedStorage.Shared.CameraFraming)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

-- Combattant vu à une image : centre de son corps, sens de son regard, et s'il est occupé (coup, garde, rebord, au sol…)
export type Sighting = { x: number, y: number, facing: number, busy: boolean }

-- Dernier relevé d'un combattant, et le point qu'il n'a pas quitté depuis `restSince`
type Track = { last: Sighting, seenAt: number, restX: number, restY: number, restSince: number }

export type Memory = { [any]: Track }

-- Sous-ensemble de CameraConfig lu ici
export type Config = { REST_DELAY: number, REST_TOLERANCE: number, EXIT_HOLD: number }

local CameraSubjects = {}

-- Cette méthode permet de savoir si un point est hors du rectangle où la caméra suit les combattants.
local function isOutside(sighting: Sighting, bounds: Types.Rect): boolean
	return sighting.x < bounds.left
		or sighting.x > bounds.right
		or sighting.y < bounds.bottom
		or sighting.y > bounds.top
end

-- Cette méthode permet de donner les sujets à cadrer lorsqu'une image est rendue : les combattants présents (`sightings`, par
-- modèle), et ceux qui viennent de disparaître hors de `bounds`, donc éjectés. `memory` est mise à jour.
function CameraSubjects.update(
	memory: Memory,
	sightings: { [any]: Sighting },
	bounds: Types.Rect,
	now: number,
	config: Config
): { CameraFraming.Subject }
	local subjects = {}
	for key, sighting in sightings do
		local track = memory[key]
		local moved = not track
			or math.abs(sighting.x - track.restX) > config.REST_TOLERANCE
			or math.abs(sighting.y - track.restY) > config.REST_TOLERANCE
		if moved or sighting.busy then
			track = { last = sighting, seenAt = now, restX = sighting.x, restY = sighting.y, restSince = now }
			memory[key] = track
		else
			track.last, track.seenAt = sighting, now
		end
		table.insert(subjects, {
			x = sighting.x,
			y = sighting.y,
			facing = sighting.facing,
			resting = now - track.restSince >= config.REST_DELAY,
		})
	end
	for key, track in memory do
		if not sightings[key] then
			local last = track.last
			if isOutside(last, bounds) and now - track.seenAt < config.EXIT_HOLD then
				table.insert(subjects, { x = last.x, y = last.y, facing = last.facing, resting = false })
			else
				memory[key] = nil
			end
		end
	end
	return subjects
end

return CameraSubjects
