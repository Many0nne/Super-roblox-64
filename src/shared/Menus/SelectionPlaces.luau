-- Contenu de la sélection en fonctions pures (issue #161) : qui occupe chaque place, ce qu'elle dit, et la demande qu'envoie chacun de ses
-- boutons. Les personnages viennent du registre. Mise en page : Shared.Menus.MenuLayout. Voir docs/interface.md, « Menus ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.Bots.BotConfig)
local CharacterChoice = require(ReplicatedStorage.Shared.CharacterChoice)
local CharacterRegistry = require(ReplicatedStorage.Shared.CharacterRegistry)
local MenuConfig = require(ReplicatedStorage.Shared.Menus.MenuConfig)

-- Joueur local : `requested` : personnage demandé qui attend ; `delay` : ce qu'il attend (CharacterChoice.Delays), nil si c'est un
-- instant ; `inside` : il est dans la partie ; `waiting` : il attend la suivante
export type Me = {
	seat: number,
	name: string,
	character: string,
	requested: string?,
	delay: string?,
	inside: boolean,
	waiting: boolean,
}
export type Player = { seat: number, name: string, character: string }
export type Bot = { id: string, seat: number, name: string, character: string, level: string }
-- `allowed` : le joueur a droit aux bots ; `fights` : ils se battent, leur niveau compte
export type Scene = { me: Me, players: { Player }, bots: { Bot }, allowed: boolean, fights: boolean, seats: number }

-- Place affichée. `status` : ce qu'elle dit sous le nom ; `level` : niveau à choisir (bot qui se bat)
export type Place = {
	kind: string,
	seat: number,
	name: string?,
	character: string?,
	status: string?,
	level: string?,
	bot: string?,
}
-- Demande : personnage pour soi (`bot` faux), ou action sur les bots (BotConfig.Actions)
export type Request = { bot: boolean, action: string?, value: string?, detail: (string | number)? }

local SelectionPlaces = {
	Kinds = table.freeze({
		Me = "Me",
		Player = "Player",
		Bot = "Bot",
		-- Libre : un bot peut s'y mettre ; fermée : pas de bot tant qu'un autre joueur est là
		Free = "Free",
		Closed = "Closed",
	}),
	-- Boutons : ce préfixe, puis la place, le bot ou le personnage
	Prefixes = table.freeze({
		Add = "add:",
		Character = "character:",
		Level = "level:",
		EasierLevel = "easier:",
		Remove = "remove:",
		Pick = "pick:",
	}),
}

local Kinds, Prefixes, TEXTS = SelectionPlaces.Kinds, SelectionPlaces.Prefixes, MenuConfig.TEXTS

-- Cette méthode permet de dire où en est le joueur local lorsque sa place s'affiche : prêt, en jeu, ou ce qu'attend son changement.
local function statusOf(me: Me): string
	if me.waiting then
		return TEXTS.NextMatch
	elseif not me.inside then
		return TEXTS.Ready
	elseif not me.requested then
		return TEXTS.Fighting
	elseif me.delay == CharacterChoice.Delays.NextLife then
		return TEXTS.NextLife
	end
	return if me.delay == CharacterChoice.Delays.NextMatch then TEXTS.NextMatch else TEXTS.Soon
end

-- Cette méthode permet de donner le personnage montré du joueur local lorsqu'il en a demandé un autre : celui-là.
function SelectionPlaces.chosen(me: Me): string
	return me.requested or me.character
end

-- Cette méthode permet de donner l'occupant de chaque place lorsque la sélection s'affiche ou que l'état change.
function SelectionPlaces.places(scene: Scene): { Place }
	local places: { Place } = {}
	for seat = 1, scene.seats do
		places[seat] = { kind = if scene.allowed then Kinds.Free else Kinds.Closed, seat = seat }
	end
	if scene.allowed then
		for _, bot in scene.bots do
			places[bot.seat] = {
				kind = Kinds.Bot,
				seat = bot.seat,
				name = bot.name,
				character = bot.character,
				level = if scene.fights then bot.level else nil,
				bot = bot.id,
			}
		end
	end
	for _, player in scene.players do
		places[player.seat] = {
			kind = Kinds.Player,
			seat = player.seat,
			name = player.name,
			character = player.character,
			status = TEXTS.Fighting,
		}
	end
	local me = scene.me
	places[me.seat] = {
		kind = Kinds.Me,
		seat = me.seat,
		name = me.name,
		character = SelectionPlaces.chosen(me),
		status = statusOf(me),
	}
	return places
end

-- Cette méthode permet de lire l'identifiant d'un bouton lorsqu'il est activé : son préfixe, puis ce qui le suit ; nil s'il n'en a pas.
local function parse(id: string): (string?, string)
	for _, prefix in Prefixes do
		if string.sub(id, 1, #prefix) == prefix then
			return prefix, string.sub(id, #prefix + 1)
		end
	end
	return nil, ""
end

-- Cette méthode permet de trouver un bot lorsqu'un de ses boutons est activé.
local function findBot(scene: Scene, id: string): Bot?
	for _, bot in scene.bots do
		if bot.id == id then
			return bot
		end
	end
	return nil
end

-- Cette méthode permet de donner la valeur qui suit (`step` : 1 ou -1) dans une liste lorsqu'on la fait défiler.
local function neighbour(values: { string }, current: string, step: number): string
	return values[((table.find(values, current) or 1) - 1 + step) % #values + 1]
end

-- Cette méthode permet de donner la demande d'un bouton de la sélection lorsqu'il est activé ; nil si ce n'est pas l'un des siens ou
-- qu'il n'y a rien à demander.
function SelectionPlaces.request(id: string, scene: Scene): Request?
	local prefix, value = parse(id)
	if prefix == Prefixes.Pick then
		local wanted = CharacterChoice.clicked(value, scene.me.character, scene.me.requested)
		return if wanted then { bot = false, value = wanted } else nil
	elseif prefix == Prefixes.Add then
		-- Un autre que le dernier venu : deux personnages différents d'abord
		local last = scene.bots[#scene.bots]
		local after = if last then last.character else SelectionPlaces.chosen(scene.me)
		local following = CharacterRegistry.following(after)
		return { bot = true, action = BotConfig.Actions.Add, value = following, detail = tonumber(value) }
	end
	local bot = findBot(scene, value)
	if not bot then
		return nil
	elseif prefix == Prefixes.Remove then
		return { bot = true, action = BotConfig.Actions.Remove, value = bot.id }
	elseif prefix == Prefixes.Character then
		local following = CharacterRegistry.following(bot.character)
		return { bot = true, action = BotConfig.Actions.Character, value = following, detail = bot.id }
	end
	local step = if prefix == Prefixes.EasierLevel then -1 else 1
	local level = neighbour(BotConfig.LEVEL_ORDER, bot.level, step)
	return { bot = true, action = BotConfig.Actions.Level, value = level, detail = bot.id }
end

return SelectionPlaces
