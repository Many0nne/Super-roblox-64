-- Tremblement de l'image en fonctions pures (issue #120) : quelle sortie fait trembler, et de combien la caméra est décalée à un
-- moment donné. Client.CameraController l'ajoute après le cadre, qui n'en sait rien. Voir docs/effects.md, « Tremblement ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local QuakeConfig = require(ReplicatedStorage.Shared.QuakeConfig)
local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)

-- Tremblement en cours : sa force et l'heure (secondes) où il a commencé
export type Shake = { force: number, at: number }

local Quake = {}

-- Cette méthode permet de donner la durée (ticks) d'un tremblement lorsque sa force est connue.
function Quake.duration(force: number): number
	return (#QuakeConfig.CURVES[force] - 1) * QuakeConfig.STEP_TICKS
end

-- Cette méthode permet de lire la courbe d'un tremblement (studs, horizontal puis vertical) lorsqu'il dure depuis `tick` ticks.
function Quake.sample(force: number, tick: number): (number, number)
	local curve = QuakeConfig.CURVES[force]
	local at = tick / QuakeConfig.STEP_TICKS
	local index = math.floor(at) + 1
	local from, to = curve[index], curve[index + 1]
	if tick < 0 or not from or not to then
		return 0, 0
	end
	local share = at - math.floor(at)
	local up, side = from[1] + (to[1] - from[1]) * share, from[2] + (to[2] - from[2]) * share
	return ReferenceScale.length(side), ReferenceScale.length(up)
end

-- Cette méthode permet de lancer un tremblement lorsqu'un évènement le demande ; une force inconnue est ignorée.
function Quake.add(shakes: { Shake }, force: unknown, now: number)
	if type(force) == "number" and QuakeConfig.CURVES[force] then
		table.insert(shakes, { force = force, at = now })
	end
end

-- Cette méthode permet de donner le décalage de la caméra (studs) lorsqu'une image est rendue, à `distance` du plan de combat. Les
-- tremblements ne s'ajoutent pas : le plus fort l'emporte, le dernier à force égale. `shakes` perd ceux qui sont finis.
function Quake.offset(shakes: { Shake }, now: number, distance: number): (number, number)
	local best: Shake? = nil
	for index = #shakes, 1, -1 do
		local shake = shakes[index]
		if (now - shake.at) * MovementConfig.TICK_RATE >= Quake.duration(shake.force) then
			table.remove(shakes, index)
		elseif not best or shake.force > best.force then
			best = shake
		end
	end
	if not best then
		return 0, 0
	end
	local x, y = Quake.sample(best.force, (now - best.at) * MovementConfig.TICK_RATE)
	local scale = math.max(distance / QuakeConfig.FAR_DISTANCE, 1)
	return x * scale, y * scale
end

-- Cette méthode permet de donner la force du tremblement d'une sortie des limites lorsqu'un combattant perd une vie en `x`, `y` ;
-- nil par le haut : dans la référence, il s'éloigne dans le ciel sans secouer l'image.
function Quake.ofExit(stage: StageTypes.Stage, x: number, y: number): number?
	local zone = stage.blastZone
	local above = y >= zone.top and x >= zone.left and x <= zone.right
	return if above then nil else QuakeConfig.Forces.Exit
end

return Quake
