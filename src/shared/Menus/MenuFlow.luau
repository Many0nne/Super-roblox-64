-- Enchaînement des écrans, en fonctions pures (issue #161) : menu, sélection, commandes, jeu. Rend l'écran suivant et ce qu'il faut demander
-- au serveur, qui seul décide de l'entrée dans la partie (Shared.Attendance). Voir docs/interface.md, « Menus ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AttendanceConfig = require(ReplicatedStorage.Shared.AttendanceConfig)
local MenuConfig = require(ReplicatedStorage.Shared.Menus.MenuConfig)

-- Écran ouvert (nil : le jeu), ce que le joueur a choisi au menu, et bouton sélectionné
export type State = { screen: string?, intent: string, focus: string? }
-- Ce que le client sait : si le joueur est dans la partie (ou l'attend), et si l'entraînement lui est ouvert (personne d'autre n'y est)
export type Scene = { inside: boolean, trainable: boolean }
-- Demande au serveur : jouer (avec l'intention), ou quitter la partie
export type Request = { action: string, intent: string? }

local MenuFlow = {
	-- Boutons du menu et de la sélection ; les autres viennent de Shared.Menus.SelectionPlaces
	Ids = table.freeze({
		Combat = "Combat",
		Training = "Training",
		Commands = "Commands",
		Play = "Play",
		Menu = "Menu",
	}),
}

local Screens, Intents, Ids = MenuConfig.Screens, AttendanceConfig.Intents, MenuFlow.Ids

-- Cette méthode permet d'ouvrir le menu lorsque le joueur arrive : « Combat » est sélectionné.
function MenuFlow.new(): State
	return { screen = Screens.Menu, intent = Intents.Combat, focus = Ids.Combat }
end

-- Cette méthode permet de revenir au menu lorsqu'on quitte un écran : le bouton par lequel on y était entré est sélectionné.
local function toMenu(state: State, focus: string): State
	return { screen = Screens.Menu, intent = state.intent, focus = focus }
end

-- Cette méthode permet de fermer les écrans lorsque le joueur retourne en jeu.
local function toGame(state: State): State
	return { screen = nil, intent = state.intent, focus = nil }
end

-- Cette méthode permet de changer d'écran lorsqu'un bouton est activé. Rend l'état suivant, et la demande à envoyer s'il y en a une.
function MenuFlow.activate(state: State, id: string, scene: Scene): (State, Request?)
	if state.screen == Screens.Menu then
		if id == Ids.Commands then
			return { screen = Screens.Commands, intent = state.intent, focus = nil }, nil
		elseif id == Ids.Combat or (id == Ids.Training and scene.trainable) then
			local intent = if id == Ids.Combat then Intents.Combat else Intents.Training
			return { screen = Screens.Select, intent = intent, focus = Ids.Play }, nil
		end
	elseif state.screen == Screens.Select then
		if id == Ids.Play then
			local request = { action = AttendanceConfig.Actions.Play, intent = state.intent }
			return toGame(state), if scene.inside then nil else request
		elseif id == Ids.Menu then
			local request = { action = AttendanceConfig.Actions.Leave }
			return toMenu(state, state.intent), if scene.inside then request else nil
		end
	end
	return state, nil
end

-- Cette méthode permet de savoir si « Retour » fait quelque chose lorsqu'on affiche son rappel.
function MenuFlow.canGoBack(state: State): boolean
	return state.screen == Screens.Select or state.screen == Screens.Commands
end

-- Cette méthode permet de revenir en arrière lorsque le bouton « Retour » est pressé : au jeu si le joueur y est, sinon au menu.
function MenuFlow.back(state: State, scene: Scene): State
	if state.screen == Screens.Commands then
		return toMenu(state, Ids.Commands)
	elseif state.screen == Screens.Select then
		return if scene.inside then toGame(state) else toMenu(state, state.intent)
	end
	return state
end

-- Cette méthode permet d'ouvrir la sélection en jeu, ou de la refermer, lorsque « Changer » est pressé. Au menu, elle ne fait rien.
function MenuFlow.toggle(state: State, scene: Scene): State
	if not scene.inside then
		return state
	elseif not state.screen then
		return { screen = Screens.Select, intent = state.intent, focus = nil }
	end
	return if state.screen == Screens.Select then toGame(state) else state
end

return MenuFlow
