-- Réapparition sur un socle qui descend, en fonctions pures (issue #124) : trajet, moment montré, place parmi plusieurs, et ce que
-- le serveur accorde de protection. La simulation tick par tick est dans Shared.Combat.Fighter, les valeurs dans
-- Shared.RebirthConfig. Voir docs/stage-camera.md, « Réapparition ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Downed = require(ReplicatedStorage.Shared.Combat.Downed)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local RebirthConfig = require(ReplicatedStorage.Shared.RebirthConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)

type Stage = StageTypes.Stage

-- Ce que le serveur retient d'un combattant sur son socle (heures en secondes). `x` : colonne du socle ; `drivenAt` : son client l'a
-- pris en main ; `protectedUntil` : fin de sa protection ; `left` : il a quitté le socle
export type Guard = { x: number, drivenAt: number?, protectedUntil: number, left: boolean }

local Rebirth = {}

-- États nommés (Fighter.States) : couché pendant la descente, il se relève, debout et libre d'agir
Rebirth.States = table.freeze({
	RebirthDown = "RebirthDown",
	RebirthStand = "RebirthStand",
	RebirthWait = "RebirthWait",
})
local States = Rebirth.States

-- Cette méthode permet de donner la hauteur du socle (celle des pieds) lorsqu'il descend depuis `tick` ticks : vite en haut des
-- limites, puis de plus en plus doucement jusqu'au point de retour.
function Rebirth.height(stage: Stage, tick: number): number
	local top, bottom = stage.blastZone.top, stage.rebirthPoint.y
	local left = math.max(1 - tick / RebirthConfig.DESCENT_TICKS, 0)
	return bottom + (top - bottom) * left * left
end

-- Cette méthode permet de donner l'état d'un combattant sur son socle lorsqu'il y est depuis `tick` ticks.
function Rebirth.stateAt(tick: number): string
	return if tick <= RebirthConfig.RISE_TICK
		then States.RebirthDown
		elseif tick <= RebirthConfig.READY_TICK then States.RebirthStand
		else States.RebirthWait
end

-- Cette méthode permet de donner ce que montre un combattant sur son socle lorsqu'on le dessine : l'état au sol dont il emprunte le
-- geste (allongé, puis relevé), son tick et sa durée. Nil une fois debout : il est au repos.
function Rebirth.shown(tick: number): (string?, number, number?)
	if tick <= RebirthConfig.RISE_TICK then
		return Downed.States.Downed, tick + 1, nil
	elseif tick <= RebirthConfig.READY_TICK then
		return Downed.States.GetUp, math.max(tick - RebirthConfig.RISE_TICK, 1), DownConfig.ACTIONS.Stand.ticks
	end
	return nil, 0, nil
end

-- Cette méthode permet de donner le premier rang libre lorsqu'un combattant réapparaît pendant que d'autres sont sur leur socle.
function Rebirth.freeRank(taken: { [number]: boolean }): number
	local rank = 1
	while taken[rank] do
		rank += 1
	end
	return rank
end

-- Cette méthode permet de donner la colonne du socle de ce rang lorsqu'il apparaît ; au-delà du dernier écart, on reprend au premier.
function Rebirth.column(stage: Stage, rank: number): number
	local offsets = RebirthConfig.OFFSETS
	return stage.rebirthPoint.x + offsets[(rank - 1) % #offsets + 1]
end

-- Cette méthode permet de protéger un combattant lorsque le serveur vient de le poser sur son socle, client pas encore prêt.
function Rebirth.newGuard(x: number, now: number): Guard
	return { x = x, drivenAt = nil, protectedUntil = now + RebirthConfig.DRIVE_GRACE, left = false }
end

-- Temps (secondes) depuis la prise en main au bout duquel le client doit avoir quitté son socle, et celui où le serveur y met fin
local OVERDUE = RebirthConfig.MAX_TICKS / MovementConfig.TICK_RATE + RebirthConfig.NETWORK_MARGIN
local OVER = OVERDUE + RebirthConfig.EVICTION_GRACE

-- Cette méthode permet de faire partir le temps du socle lorsque son client le prend en main : sa protection couvre tout ce temps.
-- Pris en main après DRIVE_GRACE, il n'en regagne pas.
function Rebirth.drive(guard: Guard, now: number)
	if guard.drivenAt then
		return
	end
	guard.drivenAt = now
	if now < guard.protectedUntil then
		guard.protectedUntil = now + OVER
	end
end

-- Cette méthode permet de noter qu'un combattant a quitté son socle : encore protégé, il le reste RESPAWN_INVULNERABILITY secondes.
function Rebirth.leave(guard: Guard, now: number)
	if guard.left then
		return
	end
	guard.left = true
	if now < guard.protectedUntil then
		guard.protectedUntil = now + CombatConfig.RESPAWN_INVULNERABILITY
	end
end

-- Cette méthode permet de savoir si un combattant est vu sur le trajet de son socle (`x`, `y` : ses pieds) lorsqu'une image serveur
-- passe, à STRAY_TOLERANCE près.
function Rebirth.onPath(guard: Guard, stage: Stage, x: number, y: number): boolean
	local tolerance = RebirthConfig.STRAY_TOLERANCE
	return math.abs(x - guard.x) <= tolerance
		and y >= stage.rebirthPoint.y - tolerance
		and y <= stage.blastZone.top + tolerance
end

-- Cette méthode permet de savoir si un combattant aurait dû quitter son socle lorsqu'une image serveur passe : appareil lent ou figé,
-- qui compte les ticks moins vite que le serveur. Son client en est prévenu.
function Rebirth.isOverdue(guard: Guard, now: number): boolean
	return guard.drivenAt ~= nil and now >= guard.drivenAt + OVERDUE
end

-- Cette méthode permet de savoir si le serveur met fin au socle lorsque son client, prévenu, ne l'a toujours pas quitté.
function Rebirth.isOver(guard: Guard, now: number): boolean
	return guard.drivenAt ~= nil and now >= guard.drivenAt + OVER
end

return Rebirth
