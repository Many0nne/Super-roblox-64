-- Règles des bots d'entraînement en fonctions pures (issue #145) : ce que le serveur accepte d'un client, combien de demandes, où
-- apparaît un bot et quelle partie se joue. Voir docs/bots.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.Bots.BotConfig)
local CharacterRegistry = require(ReplicatedStorage.Shared.CharacterRegistry)

-- Demandes encore permises à un joueur, et heure (secondes) de la dernière mise à jour
export type Allowance = { left: number, at: number }
-- Ce que le serveur sait au moment de juger : joueurs présents (en chargement compris), bots en jeu, bots en cours de création
export type Situation = { players: number, bots: number, loading: number }

local BotRules = {}

local Actions, Behaviors = BotConfig.Actions, BotConfig.Behaviors

-- Partie qui se joue : seul sans bot, entraînement (personne ne perd de vie), ou vraie partie contre des bots qui se battent
BotRules.Modes = table.freeze({ Solo = "Solo", Training = "Training", Match = "Match" })
local Modes = BotRules.Modes

-- Cette méthode permet de savoir si une demande a un sens lorsqu'elle arrive d'un client, qui peut envoyer n'importe quoi : action
-- connue, valeur du bon type et parmi celles proposées.
function BotRules.isValid(action: unknown, value: unknown): boolean
	if action == Actions.Add then
		return CharacterRegistry.find(value) ~= nil
	elseif action == Actions.Remove then
		return type(value) == "string"
	elseif action == Actions.Behavior then
		return table.find(BotConfig.BEHAVIOR_ORDER, value :: any) ~= nil
	elseif action == Actions.Level then
		return table.find(BotConfig.LEVEL_ORDER, value :: any) ~= nil
	elseif action == Actions.Percent then
		return table.find(BotConfig.PERCENTS, value :: any) ~= nil
	end
	return action == Actions.Clear or action == Actions.Reset
end

-- Cette méthode permet de savoir si une demande sensée est permise lorsque le serveur la juge : le joueur est seul, et un bot de plus
-- ne dépasse pas la limite, ceux en cours de création compris.
function BotRules.isAllowed(action: string, situation: Situation): boolean
	if situation.players ~= 1 then
		return false
	end
	return action ~= Actions.Add or situation.bots + situation.loading < BotConfig.MAX_BOTS
end

-- Cette méthode permet de compter une demande lorsqu'elle arrive (`now` en secondes) : retourne ce qui reste permis au joueur, et vrai
-- si celle-ci passe. Le droit se recharge avec le temps, sans dépasser REQUEST_BURST.
function BotRules.spend(allowance: Allowance?, now: number): (Allowance, boolean)
	local left = BotConfig.REQUEST_BURST
	if allowance then
		left = math.min(allowance.left + (now - allowance.at) * BotConfig.REQUESTS_PER_SECOND, left)
	end
	local passes = left >= 1
	return { left = if passes then left - 1 else left, at = now }, passes
end

-- Cette méthode permet de donner le premier point d'apparition libre lorsqu'un bot est créé (`used` : ceux du joueur et des autres
-- bots) ; nil s'ils sont tous pris.
function BotRules.freeSlot(used: { [number]: boolean }, count: number): number?
	for slot = 1, count do
		if not used[slot] then
			return slot
		end
	end
	return nil
end

-- Cette méthode permet de donner la partie qui se joue lorsque le nombre de bots ou leur comportement change.
function BotRules.modeOf(count: number, behavior: string): string
	if count == 0 then
		return Modes.Solo
	end
	return if behavior == Behaviors.Fight then Modes.Match else Modes.Training
end

-- Cette méthode permet de nommer un bot lorsqu'il entre en jeu : son personnage, avec un numéro si un autre porte déjà ce nom.
function BotRules.nameOf(characterId: string, taken: { [string]: boolean }): string
	local base = "Bot " .. characterId
	local name, number = base, 1
	while taken[name] do
		number += 1
		name = base .. " " .. number
	end
	return name
end

return BotRules
