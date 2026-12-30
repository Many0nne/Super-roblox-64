-- Coup sec de direction qui décale une cible pendant son arrêt sur image (issue #105), en fonctions pures : lecture des touches
-- et du stick. Règle relevée dans la référence ; le déplacement est dans Shared.Movement.displace, la distance dans
-- CombatConfig.PAUSE. Aucun accès à workspace. Voir docs/combat.md, « Pause à l'impact ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InputConfig = require(ReplicatedStorage.Shared.InputConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Nudge = {}

-- Âge d'un axe au centre, ou dont le geste a déjà servi : il ne donne plus rien avant d'y revenir
local SPENT = math.huge

-- Suivi du stick : ticks depuis que chaque axe a quitté la zone morte (SPENT : rien à en tirer) et son côté (0 : au centre)
export type Stick = { ageX: number, ageY: number, sideX: number, sideY: number }

-- Cette méthode permet de créer le suivi d'un stick au centre lorsque la lecture commence.
function Nudge.newStick(): Stick
	return { ageX = SPENT, ageY = SPENT, sideX = 0, sideY = 0 }
end

-- Cette méthode permet de lire un coup sec au clavier ou à la croix lorsqu'une direction vient d'être pressée (`tapX`, `tapY` : -1,
-- 0 ou 1) : l'autre axe compte s'il est tenu (`heldX`, `heldY`), ce qui donne les diagonales. Nil sans nouvel appui.
function Nudge.fromKeys(tapX: number, tapY: number, heldX: number, heldY: number): Types.Nudge?
	if tapX == 0 and tapY == 0 then
		return nil
	end
	return { x = if tapX ~= 0 then tapX else heldX, y = if tapY ~= 0 then tapY else heldY, age = 1 }
end

-- Cette méthode permet de suivre un axe du stick lorsqu'il est lu : retourne son âge hors de la zone morte et son côté.
local function follow(value: number, age: number, side: number): (number, number)
	local now = if math.abs(value) < InputConfig.STICK_DEADZONE then 0 else math.sign(value)
	if now == 0 then
		return SPENT, 0
	end
	return if now ~= side then 1 else age + 1, now
end

-- Cette méthode permet de lire un coup sec du stick (`x`, `y` de -1 à 1) à chaque tick : assez incliné, et l'un de ses axes sorti
-- de la zone morte depuis peu. Le geste sert une fois : il faut revenir au centre. Met à jour `stick`.
function Nudge.fromStick(stick: Stick, x: number, y: number): Types.Nudge?
	stick.ageX, stick.sideX = follow(x, stick.ageX, stick.sideX)
	stick.ageY, stick.sideY = follow(y, stick.ageY, stick.sideY)
	local age = math.min(stick.ageX, stick.ageY)
	if age > InputConfig.STICK_NUDGE_TICKS or x * x + y * y < InputConfig.STICK_NUDGE_THRESHOLD ^ 2 then
		return nil
	end
	stick.ageX, stick.ageY = SPENT, SPENT
	return { x = x, y = y, age = age }
end

return Nudge
