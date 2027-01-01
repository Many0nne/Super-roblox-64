-- Contenu du panneau d'entraînement en fonctions pures (issues #145, #161) : ce que font les bots et leurs dégâts, l'accès à la sélection, la
-- place de chaque bouton, et le déplacement à la manette. Choisir les bots et leur niveau se fait dans la sélection
-- (Shared.Menus.SelectionPlaces). Dessin : Client.BotPanel. Voir docs/bots.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.Bots.BotConfig)
local ShapeGeometry = require(ReplicatedStorage.Shared.ShapeGeometry)

-- État publié : nombre de bots, comportement, pourcentage choisi
export type State = { count: number, behavior: string, percent: number }
-- Bouton : demande qu'il envoie, texte, et s'il montre le réglage en cours. `enabled` faux : éteint, sans effet ; `opens` : il n'envoie
-- rien, il ouvre la sélection
export type Item = {
	action: string,
	value: (string | number)?,
	text: string,
	selected: boolean,
	enabled: boolean,
	opens: boolean?,
}
export type Row = { title: string, items: { Item } }
-- Bouton visé à la manette : ligne et rang
export type Focus = { row: number, item: number }
export type Band = { x: number, y: number, width: number, height: number, size: number }
-- Mise en page, en points avant l'échelle : la bande du panneau, puis pour chaque ligne le milieu du titre et ses boutons
export type Layout = { band: Band, titles: { Band }, items: { { Band } } }

local BotMenu = {
	SELECT_TEXT = "Bots et niveau",
}

local Actions = BotConfig.Actions

-- Mesures : départ des boutons et des titres sur la première ligne, lignes, écart et marges, tailles des textes
local STYLES = {
	Full = {
		start = 172,
		title = 72,
		top = 22,
		height = 48,
		pitch = 62,
		gap = 8,
		margin = 26,
		padding = 10,
		size = 24,
		titleSize = 24,
	},
	Compact = {
		start = 100,
		title = 34,
		top = 6,
		height = 44,
		pitch = 48,
		gap = 3,
		margin = 10,
		padding = 6,
		size = 15,
		titleSize = 14,
	},
}
local LETTER_WIDTH = 0.54
-- Place de la flèche du bouton qui ouvre la sélection, en part de la taille du texte
local ARROW_ROOM = 1.6

-- Cette méthode permet de créer un bouton lorsqu'une ligne est décrite.
local function item(
	action: string,
	value: (string | number)?,
	text: string,
	selected: boolean?,
	enabled: boolean?
): Item
	return { action = action, value = value, text = text, selected = selected == true, enabled = enabled ~= false }
end

-- Cette méthode permet de donner les lignes du panneau lorsqu'il s'affiche ou que l'état change.
function BotMenu.rows(state: State): { Row }
	local behaviors = {}
	for _, id in BotConfig.BEHAVIOR_ORDER do
		table.insert(behaviors, item(Actions.Behavior, id, BotConfig.LABELS[id], id == state.behavior))
	end
	local fights = state.behavior == BotConfig.Behaviors.Fight
	local percents = {}
	for _, percent in BotConfig.PERCENTS do
		-- En vraie partie, le pourcentage se donne une fois, il n'est pas gardé : rien à montrer comme choisi
		local kept = not fights and state.count > 0 and percent == state.percent
		table.insert(percents, item(Actions.Percent, percent, percent .. " %", kept, state.count > 0))
	end
	table.insert(percents, item(Actions.Reset, nil, "Tous à 0 %"))
	local opener = item("", nil, BotMenu.SELECT_TEXT)
	opener.opens = true
	table.insert(percents, opener)
	return { { title = "ACTION", items = behaviors }, { title = "DÉGÂTS", items = percents } }
end

-- Cette méthode permet de placer le panneau et ses boutons lorsqu'il se dessine ; `compact` : forme du téléphone. La bande est aussi large
-- que sa plus longue ligne.
function BotMenu.layout(rows: { Row }, compact: boolean): Layout
	local style = if compact then STYLES.Compact else STYLES.Full
	local slant = ShapeGeometry.lean(style.height)
	local titles, items, right = {}, {}, 0
	for index, row in rows do
		local y = style.top + (index - 1) * style.pitch
		-- Chaque ligne suit le biais de la bande
		local shift = ShapeGeometry.lean(y - style.top)
		local x = style.start - shift
		titles[index] = {
			x = style.title - shift,
			y = y,
			width = style.start - style.title,
			height = style.height,
			size = style.titleSize,
		}
		local line = {}
		for _, entry in row.items do
			local letters = (utf8.len(entry.text) or 0) * LETTER_WIDTH + (if entry.opens then ARROW_ROOM else 0)
			local width = letters * style.size + 2 * slant + 2 * style.padding
			table.insert(line, { x = x, y = y, width = width, height = style.height, size = style.size })
			x += width - slant + style.gap
		end
		items[index] = line
		right = math.max(right, x + slant - style.gap + ShapeGeometry.lean(y))
	end
	local height = 2 * style.top + (#rows - 1) * style.pitch + style.height
	return {
		band = { x = 0, y = 0, width = right + style.margin, height = height, size = 0 },
		titles = titles,
		items = items,
	}
end

-- Cette méthode permet de garder un bouton visé lorsque les lignes changent sous lui : le plus proche qui existe encore.
function BotMenu.clamp(rows: { Row }, focus: Focus): Focus
	local row = math.clamp(focus.row, 1, #rows)
	return { row = row, item = math.clamp(focus.item, 1, #rows[row].items) }
end

-- Cette méthode permet de changer de bouton lorsque la croix de la manette est pressée : de côté, on tourne dans la ligne ; en haut ou
-- en bas, on change de ligne en restant à peu près à la même place.
function BotMenu.move(rows: { Row }, focus: Focus, dx: number, dy: number): Focus
	local at = BotMenu.clamp(rows, focus)
	if dy ~= 0 then
		local row = (at.row - 1 + dy) % #rows + 1
		local from, to = #rows[at.row].items, #rows[row].items
		return { row = row, item = math.clamp(math.floor((at.item - 0.5) / from * to) + 1, 1, to) }
	end
	return { row = at.row, item = (at.item - 1 + dx) % #rows[at.row].items + 1 }
end

return BotMenu
