-- Contenu du panneau d'entraînement en fonctions pures (issue #145) : les lignes de boutons selon l'état publié par le serveur, et le
-- déplacement à la manette d'un bouton à l'autre. Dessin : Client.BotPanel. Voir docs/bots.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.Bots.BotConfig)

-- État publié : bots en jeu (identifiant et personnage), comportement, niveau, pourcentage choisi
export type State = {
	bots: { { id: string, character: string } },
	behavior: string,
	level: string,
	percent: number,
}
-- Bouton : demande qu'il envoie, texte, et s'il montre le réglage en cours. `portrait` : personnage dessiné à la place du texte ;
-- `enabled` faux : éteint, sans effet
export type Item = {
	action: string,
	value: (string | number)?,
	text: string,
	portrait: string?,
	selected: boolean,
	enabled: boolean,
}
export type Row = { title: string, items: { Item } }
-- Bouton visé à la manette : ligne et rang
export type Focus = { row: number, item: number }

local BotMenu = {}

local Actions = BotConfig.Actions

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

-- Cette méthode permet de donner les lignes du panneau lorsqu'il s'affiche ou que l'état change. `characters` : personnages proposés.
-- Le niveau ne se montre que pour des bots qui se battent.
function BotMenu.rows(state: State, characters: { string }): { Row }
	local count = #state.bots
	local first = {}
	for _, id in characters do
		table.insert(first, item(Actions.Add, id, "+ " .. id, false, count < BotConfig.MAX_BOTS))
	end
	for _, bot in state.bots do
		local present = item(Actions.Remove, bot.id, "×")
		present.portrait = bot.character
		table.insert(first, present)
	end
	if count > 0 then
		table.insert(first, item(Actions.Clear, nil, "Retirer tout"))
	end
	local rows: { Row } = { { title = "Bots", items = first } }

	local behaviors = {}
	for _, id in BotConfig.BEHAVIOR_ORDER do
		table.insert(behaviors, item(Actions.Behavior, id, BotConfig.LABELS[id], id == state.behavior))
	end
	table.insert(rows, { title = "Action", items = behaviors })

	local fights = state.behavior == BotConfig.Behaviors.Fight
	if fights then
		local levels = {}
		for _, id in BotConfig.LEVEL_ORDER do
			table.insert(levels, item(Actions.Level, id, BotConfig.LABELS[id], id == state.level))
		end
		table.insert(rows, { title = "Niveau", items = levels })
	end

	local percents = {}
	for _, percent in BotConfig.PERCENTS do
		-- En vraie partie, le pourcentage se donne une fois, il n'est pas gardé : rien à montrer comme choisi
		local kept = not fights and count > 0 and percent == state.percent
		table.insert(percents, item(Actions.Percent, percent, percent .. " %", kept, count > 0))
	end
	table.insert(percents, item(Actions.Reset, nil, "Tous à 0 %"))
	table.insert(rows, { title = "Dégâts", items = percents })
	return rows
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
