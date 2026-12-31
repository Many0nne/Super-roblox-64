-- État d'un combattant au HUD et ce qui vient de lui arriver, en fonctions pures, d'après l'état de la partie que publie le serveur
-- (CombatConfig.MATCH_FOLDER). Dessin : Client.HudPanel. Voir docs/interface.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local HudConfig = require(ReplicatedStorage.Shared.HudConfig)

export type Fighter = { percent: number, lives: number, training: boolean }

-- Ce qui a changé : dégâts reçus (points de pourcentage), pourcentage qui redescend, rang de la vie perdue, passage à la dernière vie,
-- élimination
export type Events = { damage: number?, dropped: boolean, lostLife: number?, lastLife: boolean, eliminated: boolean }

local HudState = {
	Statuses = table.freeze({
		Playing = "Playing",
		LastLife = "LastLife",
		Eliminated = "Eliminated",
		-- Sans vies comptées : entraînement, ou combattant hors partie (mannequin de mesure)
		Training = "Training",
		Uncounted = "Uncounted",
	}),
}

local Statuses = HudState.Statuses

-- Cette méthode permet de donner l'état d'un combattant lorsqu'il s'affiche : des vies négatives ne se comptent pas.
function HudState.status(fighter: Fighter): string
	if fighter.lives < 0 then
		return if fighter.training then Statuses.Training else Statuses.Uncounted
	elseif fighter.lives == 0 then
		return Statuses.Eliminated
	end
	return if fighter.lives == 1 then Statuses.LastLife else Statuses.Playing
end

-- Cette méthode permet de savoir ce qui vient d'arriver à un combattant lorsque son entrée change ; rien à sa première apparition
-- (`before` absent), ni quand une partie recommence ou que l'entraînement s'arrête.
function HudState.events(before: Fighter?, after: Fighter): Events
	local events: Events = { dropped = false, lastLife = false, eliminated = false }
	if not before then
		return events
	end
	local change = after.percent - before.percent
	local isHit = change > 0 and change < HudConfig.Motion.SET_PERCENT
	events.damage = if isHit and after.lives ~= 0 then change else nil
	events.dropped = change < 0
	if after.lives >= 0 and before.lives > after.lives then
		events.lostLife = before.lives
		events.lastLife = after.lives == 1
		events.eliminated = after.lives == 0
	end
	return events
end

return HudState
