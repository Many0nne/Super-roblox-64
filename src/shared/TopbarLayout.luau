-- Place des boutons du jeu dans la barre du haut de Roblox, en fonctions pures : « Bots » à gauche (Client.BotPanel), « Changer » à
-- droite (Client.Menus.ChangeButton). Les deux modules lisent ici la même mise en page et ne se recouvrent jamais.
local TopbarLayout = {
	-- Hauteur visée (celle des boutons de Roblox), marges, et écart gardé entre les deux boutons
	BUTTON_HEIGHT = 44,
	BAR_MARGIN = 4,
	EDGE_MARGIN = 10,
	BUTTON_GAP = 16,
	-- Largeurs, de pointe à pointe : avec le nom, et vignette seule
	BOTS_WIDTH = 146,
	CHANGE_WIDTH = 190,
	SMALL_WIDTH = 58,
	-- Largeur libre à partir de laquelle les noms s'affichent : pas sur un téléphone, où ils cacheraient le combat
	NAMED_FROM = 640,
}

-- Mise en page : hauteur, largeur de chaque bouton, et s'ils portent leur nom
export type Layout = { height: number, bots: number, change: number, named: boolean }

-- Cette méthode permet de tenir dans la barre lorsque sa place libre change (`width`, `height`) : avec les noms s'ils tiennent, sinon les
-- vignettes seules.
function TopbarLayout.fit(width: number, height: number): Layout
	local L = TopbarLayout
	local side = math.max(math.floor(math.min(L.BUTTON_HEIGHT, height - 2 * L.BAR_MARGIN)), 1)
	local free = width - 2 * L.EDGE_MARGIN - L.BUTTON_GAP
	if width >= L.NAMED_FROM then
		return { height = side, bots = L.BOTS_WIDTH, change = L.CHANGE_WIDTH, named = true }
	end
	local small = math.max(math.floor(math.min(L.SMALL_WIDTH, free / 2)), 1)
	return { height = side, bots = small, change = small, named = false }
end

return TopbarLayout
