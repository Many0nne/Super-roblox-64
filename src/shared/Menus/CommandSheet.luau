-- Écran des commandes en fonctions pures (issue #161) : une ligne par action, avec ses touches lues dans Shared.InputConfig. Changer une
-- touche là-bas la change ici. Dessin : Client.Menus.CommandsScreen.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InputConfig = require(ReplicatedStorage.Shared.InputConfig)

-- Morceau d'une ligne : une touche, un bouton de la manette, ou des mots
export type Part = { kind: string, code: Enum.KeyCode?, text: string }
export type Row = { title: string, keyboard: { Part }, gamepad: { Part } }

local CommandSheet = {
	Kinds = table.freeze({ Key = "Key", Pad = "Pad", Text = "Text" }),
}

local Kinds = CommandSheet.Kinds
local KEYS, BUTTONS = InputConfig.KEYBOARD, InputConfig.GAMEPAD

-- Flèches : dessinées, aucune des polices ne les a
CommandSheet.ARROWS = table.freeze({ Left = 180, Right = 0, Up = 270, Down = 90 })
local NAMES = {
	Space = "Espace",
	LeftShift = "Maj",
	Semicolon = ";",
	Return = "Entrée",
	Backspace = "Retour arr.",
	ButtonA = "A",
	ButtonB = "B",
	ButtonX = "X",
	ButtonY = "Y",
	ButtonL1 = "L1",
	ButtonR1 = "R1",
	ButtonL2 = "L2",
	ButtonR2 = "R2",
	ButtonSelect = "Select",
}

-- Cette méthode permet de nommer une touche ou un bouton lorsqu'on l'affiche ; vide pour une flèche, qui se dessine.
function CommandSheet.nameOf(code: Enum.KeyCode): string
	return if CommandSheet.ARROWS[code.Name] then "" else NAMES[code.Name] or code.Name
end

-- Cette méthode permet de montrer une touche ou un bouton lorsqu'une ligne est décrite.
local function press(kind: string, code: Enum.KeyCode): Part
	return { kind = kind, code = code, text = CommandSheet.nameOf(code) }
end

-- Cette méthode permet d'écrire des mots entre les touches lorsqu'une ligne est décrite ; `pad` : dans la forme d'un bouton (stick, croix).
local function words(text: string, pad: boolean?): Part
	return { kind = if pad then Kinds.Pad else Kinds.Text, text = text }
end

-- Cette méthode permet de garder les touches utiles d'une action lorsqu'elle en a plusieurs : pas les lettres d'un autre clavier
-- (CommandSheet.alternates les donne).
local function keys(list: { Enum.KeyCode }): { Part }
	local parts, letters = {}, 0
	for _, code in list do
		local isLetter = #CommandSheet.nameOf(code) == 1
		letters += if isLetter then 1 else 0
		if not isLetter or letters == 1 then
			table.insert(parts, press(Kinds.Key, code))
		end
	end
	return parts
end

-- Cette méthode permet de montrer tous les boutons d'une action à la manette lorsqu'une ligne est décrite.
local function pads(list: { Enum.KeyCode }): { Part }
	local parts = {}
	for _, code in list do
		table.insert(parts, press(Kinds.Pad, code))
	end
	return parts
end

-- Cette méthode permet de mettre bout à bout des morceaux lorsqu'une ligne en réunit plusieurs.
local function join(...: { Part }): { Part }
	local parts = {}
	for _, list in { ... } do
		table.move(list, 1, #list, #parts + 1, parts)
	end
	return parts
end

-- Cette méthode permet de donner les lignes de l'écran lorsqu'il s'affiche.
function CommandSheet.rows(): { Row }
	-- Lettres puis flèches : « Q D ◄ ► »
	local left, right = keys(KEYS.left), keys(KEYS.right)
	local move = { left[1], right[1], left[2], right[2] }
	return {
		{ title = "SE DÉPLACER", keyboard = move, gamepad = { words("Stick gauche", true), words("Croix", true) } },
		{
			title = "MARCHER",
			keyboard = join(keys(KEYS.walk), { words("tenue") }),
			gamepad = { words("Stick gauche", true), words("à peine incliné") },
		},
		{ title = "SAUTER", keyboard = keys(KEYS.jump), gamepad = pads(BUTTONS.jump) },
		{
			title = "DESCENDRE",
			keyboard = keys(KEYS.down),
			gamepad = { words("Stick gauche", true), words("vers le bas") },
		},
		{ title = "ATTAQUER", keyboard = keys(KEYS.attack), gamepad = pads(BUTTONS.attack) },
		{
			title = "COUP FORT",
			keyboard = join({ words("direction tapée +") }, keys(KEYS.attack)),
			gamepad = join({ words("Stick droit", true), words("ou direction tapée +") }, pads(BUTTONS.attack)),
		},
		{
			title = "SPÉCIAL",
			keyboard = join(keys(KEYS.special), { words("+ haut ou bas") }),
			gamepad = join(pads(BUTTONS.special), { words("+ haut ou bas") }),
		},
		{
			title = "BOUCLIER",
			keyboard = join(keys(KEYS.shield), { words("en l’air : esquive") }),
			gamepad = join(pads(BUTTONS.shield), { words("en l’air : esquive") }),
		},
		{
			title = "SAISIR",
			keyboard = join(keys(KEYS.grab), { words("ou") }, keys(KEYS.shield), { words("+") }, keys(KEYS.attack)),
			gamepad = pads(BUTTONS.grab),
		},
		{
			title = "PERSONNAGE",
			keyboard = { press(Kinds.Key, InputConfig.SELECTION_KEY) },
			gamepad = { press(Kinds.Pad, InputConfig.GAMEPAD_SELECT) },
		},
		{
			title = "BOTS",
			keyboard = { press(Kinds.Key, InputConfig.BOT_PANEL_KEY) },
			gamepad = { press(Kinds.Pad, InputConfig.GAMEPAD_SELECT), words("tenu") },
		},
	}
end

-- Cette méthode permet de donner les lettres à remplacer sur un clavier QWERTY lorsqu'une action a deux lettres.
function CommandSheet.alternates(): string
	local pairsFound = {}
	for _, name in { "left", "jump", "grab" } do
		local letters = {}
		for _, code in KEYS[name] do
			if #CommandSheet.nameOf(code) == 1 then
				table.insert(letters, CommandSheet.nameOf(code))
			end
		end
		if letters[2] then
			table.insert(pairsFound, letters[2] .. " pour " .. letters[1])
		end
	end
	return "Clavier QWERTY : " .. table.concat(pairsFound, ", ")
end

return CommandSheet
