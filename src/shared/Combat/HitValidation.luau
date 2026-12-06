-- Validation par le serveur de ce qu'annonce un client, en fonctions pures : le coup existe et peut s'enchaîner,
-- le coup porté tombe dans la fenêtre active de sa zone, la cible est à portée plausible. Le déplacement restant
-- simulé par les clients (issue #7), ces contrôles sont larges : ils écartent l'impossible, pas le douteux.
-- Voir docs/combat.md, « Réseau ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local HitValidation = {}

-- Motifs de refus (écrits dans la console du serveur en debug)
HitValidation.Reasons = table.freeze({
	UnknownMove = "coup inconnu",
	TooEarly = "coup précédent pas terminé",
	NoMove = "aucun coup en cours",
	UnknownHitbox = "zone inconnue",
	OutOfWindow = "hors de la fenêtre active",
	OutOfRange = "cible hors de portée",
})
local Reasons = HitValidation.Reasons

-- Cette méthode permet de décider si un coup annoncé peut commencer lorsque le serveur reçoit "start" : il doit
-- exister dans le kit, et le coup précédent (son emplacement, les ticks écoulés depuis son départ) doit avoir pu
-- se terminer. Retourne vrai, ou faux et le motif.
function HitValidation.checkStart(
	moves: Types.MoveSet,
	moveId: unknown,
	previousId: string?,
	elapsedTicks: number
): (boolean, string?)
	if typeof(moveId) ~= "string" or not moves[moveId] then
		return false, Reasons.UnknownMove
	end
	local previous = if previousId then moves[previousId] else nil
	if previous and elapsedTicks < Moves.minimumInterval(previous) - CombatConfig.START_TOLERANCE_TICKS then
		return false, Reasons.TooEarly
	end
	return true, nil
end

-- Cette méthode permet de décider si un coup porté est plausible lorsque le serveur reçoit "hit". `elapsedTicks` :
-- ticks écoulés depuis le départ du coup, arrêts sur image accordés déduits ; `attackerX`, `attackerY`, `targetX`,
-- `targetY` : pieds vus par le serveur. Le regard de l'attaquant n'étant pas connu du serveur, la zone est essayée
-- des deux côtés, agrandie de la marge de portée. Retourne vrai, ou faux et le motif.
function HitValidation.checkHit(
	move: Types.Move?,
	hitboxIndex: unknown,
	elapsedTicks: number,
	attackerX: number,
	attackerY: number,
	targetX: number,
	targetY: number,
	hurtbox: Types.Hurtbox
): (boolean, string?)
	if not move then
		return false, Reasons.NoMove
	end
	local hitbox = if typeof(hitboxIndex) == "number" then move.hitboxes[hitboxIndex] else nil
	if not hitbox then
		return false, Reasons.UnknownHitbox
	end
	local from, to = Moves.window(move, hitbox)
	local tolerance = CombatConfig.WINDOW_TOLERANCE_TICKS
	if elapsedTicks < from - tolerance or elapsedTicks > to + tolerance then
		return false, Reasons.OutOfWindow
	end
	local rect = Hitboxes.hurtRect(targetX, targetY, hurtbox)
	for _, facing in { 1, -1 } do
		local shape = Hitboxes.place(hitbox, attackerX, attackerY, facing, CombatConfig.RANGE_TOLERANCE)
		if Hitboxes.overlaps(shape, rect) then
			return true, nil
		end
	end
	return false, Reasons.OutOfRange
end

return HitValidation
