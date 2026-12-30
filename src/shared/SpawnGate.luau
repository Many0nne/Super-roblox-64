-- Qui juge un combattant qui vient d'apparaître, et quand, en fonctions pures (issue #64). Tant que son client n'a pas annoncé
-- qu'il le pilote, le serveur garde le personnage posé sur son point d'apparition : aucune position ne vient du client, il
-- n'y a rien à juger. Dès l'annonce, les limites comptent sans délai. Un client qui n'annonce rien à temps perd une vie :
-- son personnage ne peut pas être éjecté, la partie ne finirait jamais. Voir docs/stage-camera.md, « Apparition ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local SpawnGate = {}

-- Verdict : en attente de son client, en jeu, sorti des limites, ou client trop long à prendre la main. Les deux derniers
-- coûtent une vie
SpawnGate.Verdicts = table.freeze({ Waiting = "Waiting", Playing = "Playing", Out = "Out", Late = "Late" })

local Verdicts = SpawnGate.Verdicts

-- Cette méthode permet de juger un combattant en jeu lorsqu'une image serveur passe. `driven` : son client a annoncé qu'il
-- pilote ce personnage ; `sinceSpawn` : secondes depuis son apparition ; `x`, `y` : position vue par le serveur ; `reborn` : le
-- serveur le tient pour encore sur son socle, qui part du bord même des limites (Shared.Combat.Rebirth).
function SpawnGate.judge(
	stage: Types.Stage,
	x: number,
	y: number,
	sinceSpawn: number,
	driven: boolean,
	reborn: boolean?
): string
	if not driven then
		return if sinceSpawn >= GameConfig.DRIVE_TIMEOUT then Verdicts.Late else Verdicts.Waiting
	end
	if reborn then
		return Verdicts.Playing
	end
	return if StageGeometry.isOutsideBlastZone(stage, x, y) then Verdicts.Out else Verdicts.Playing
end

return SpawnGate
