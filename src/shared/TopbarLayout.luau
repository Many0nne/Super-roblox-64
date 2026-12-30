-- Place des boutons du jeu dans la barre du haut de Roblox, en fonctions pures : « Bots » à gauche (Client.BotPanel), un bouton par
-- personnage à droite (Client.CharacterPicker). Les deux modules lisent ici la même mise en page et ne se recouvrent jamais.
local TopbarLayout = {
	-- Hauteur visée (celle des boutons de Roblox), marge gardée dans la barre, écarts, et largeur des noms à côté des vignettes
	BUTTON_HEIGHT = 44,
	BAR_MARGIN = 4,
	EDGE_MARGIN = 12,
	BUTTON_GAP = 8,
	NAME_WIDTH = 62,
	BOTS_NAME_WIDTH = 66,
}

-- Mise en page : hauteur des boutons, noms des personnages affichés, nom du bouton « Bots » affiché
export type Layout = { height: number, named: boolean, botsNamed: boolean }

-- Cette méthode permet de tenir dans la barre lorsque sa place libre change (`width`, `height`) : noms compris s'ils tiennent, sinon
-- les vignettes seules, sinon des vignettes plus petites. `count` : personnages ; `extra` : largeur prise par le rappel de la manette.
function TopbarLayout.fit(width: number, height: number, count: number, extra: number): Layout
	local L = TopbarLayout
	local side = math.min(L.BUTTON_HEIGHT, height - 2 * L.BAR_MARGIN)
	-- Un écart entre chaque bouton, celui des bots compris
	local free = width - 2 * L.EDGE_MARGIN - extra - L.BUTTON_GAP * count
	local named = free >= (count + 1) * side + count * L.NAME_WIDTH
	local botsNamed = free >= (count + 1) * side + count * L.NAME_WIDTH + L.BOTS_NAME_WIDTH
	if not named then
		side = math.min(side, free / (count + 1))
	end
	return { height = math.max(math.floor(side), 1), named = named, botsNamed = botsNamed }
end

return TopbarLayout
