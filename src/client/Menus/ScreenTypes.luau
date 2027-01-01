-- Types communs aux écrans du menu (Client.Menus) : ce que Client.Menus.MenuController leur donne, et ce qu'ils lui rendent.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FocusMap = require(Shared.Menus.FocusMap)
local MenuLayout = require(Shared.Menus.MenuLayout)
local SelectionPlaces = require(Shared.Menus.SelectionPlaces)

export type Canvas = MenuLayout.Canvas

-- État montré : bouton sélectionné et s'il se voit (pas au doigt), appareil (« Keyboard », « Gamepad », « Touch »), place du joueur, joueurs
-- en jeu, places de la partie, entraînement ouvert, joueur dans la partie, et contenu de la sélection
export type View = {
	focus: string?,
	showFocus: boolean,
	device: string,
	seat: number,
	crowd: number,
	seats: number,
	trainable: boolean,
	inside: boolean,
	scene: SelectionPlaces.Scene,
}
-- Ce qu'un écran signale : un bouton activé, un bouton survolé
export type Handlers = { activate: (string) -> (), focus: (string) -> () }
-- Écran ouvert : ses boutons en ce moment, et sa mise à jour
export type Screen = { items: () -> { FocusMap.Item }, update: (View) -> () }

return {}
