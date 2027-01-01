-- Réglages des écrans du menu (issue #161) : textes, couleurs, touches, durées, et ce que montre le menu. Mise en page :
-- Shared.Menus.MenuLayout. Dessin : Client.Menus. Voir docs/interface.md, « Menus ».
local KeyCode = Enum.KeyCode

local MenuConfig = {
	-- Titre du jeu, provisoire : le seul endroit où le changer
	TITLE = table.freeze({ "SUPER", "ROBLOX64" }),

	Screens = table.freeze({ Menu = "Menu", Select = "Select", Commands = "Commands" }),
	-- Personnages du menu, à gauche (en volume) et au milieu (à l'encre), et place dont le second prend la couleur : celle du joueur
	-- pour le premier
	COVER = table.freeze({ left = "Novice", middle = "Chud", seats = table.freeze({ 3, 1 }) }),

	-- Couleurs propres aux menus (RVB) ; les autres sont dans Shared.InterfaceConfig
	DARK_RED = { 179, 18, 28 },
	SECONDARY = { 51, 51, 63 },
	EMPTY_CELL = { 23, 23, 30 },
	EMPTY_EDGE = { 43, 43, 53 },
	NOTE = { 51, 51, 63 },
	-- Part de noir : fond d'une place occupée, d'une place libre, épaisseur d'une forme et de son nom, au menu puis dans la sélection
	SEAT_SHADE = 0.42,
	FREE_SHADE = 0.72,
	COVER_DEPTH = 0.5,
	SEAT_DEPTH = 0.68,
	NAME_DEPTH = 0.55,
	-- Boutons de la manette, par lettre
	PAD_COLORS = table.freeze({
		ButtonA = { 47, 158, 68 },
		ButtonB = { 232, 32, 42 },
		ButtonX = { 45, 111, 208 },
		ButtonY = { 217, 165, 20 },
	}),

	TEXTS = table.freeze({
		Combat = "COMBAT",
		Training = "ENTRAÎNEMENT",
		Commands = "COMMANDES",
		AloneOnly = "quand tu joues seul",
		Choose = "CHOISIS TON COMBATTANT",
		Play = "JOUER",
		Menu = "MENU",
		Change = "CHANGER",
		AddBot = "AJOUTER UN BOT",
		AddBotShort = "+ BOT",
		BotsAlone = "BOTS : SEULEMENT SEUL",
		BotsAloneShort = "BOTS : SEUL",
		Free = "LIBRE",
		Ready = "PRÊT",
		Fighting = "EN JEU",
		Soon = "DANS UN INSTANT",
		NextLife = "PROCHAINE VIE",
		NextMatch = "PROCHAINE PARTIE",
		Waiting = "TU ENTRES À LA PROCHAINE PARTIE",
		Confirm = "VALIDER",
		Back = "RETOUR",
		Keyboard = "CLAVIER",
		Gamepad = "MANETTE",
	}),

	-- Touches des écrans. Échap est à Roblox. La touche qui ouvre la sélection la referme (InputConfig.SELECTION_KEY)
	KEYS = table.freeze({
		Up = { KeyCode.Up, KeyCode.Z, KeyCode.W },
		Down = { KeyCode.Down, KeyCode.S },
		Left = { KeyCode.Left, KeyCode.Q, KeyCode.A },
		Right = { KeyCode.Right, KeyCode.D },
		Confirm = { KeyCode.Return, KeyCode.KeypadEnter, KeyCode.Space },
		Back = { KeyCode.Backspace },
	}),
	BUTTONS = table.freeze({
		Up = { KeyCode.DPadUp },
		Down = { KeyCode.DPadDown },
		Left = { KeyCode.DPadLeft },
		Right = { KeyCode.DPadRight },
		Confirm = { KeyCode.ButtonA },
		Back = { KeyCode.ButtonB },
	}),
	-- Stick gauche : inclinaison qui déplace la sélection, celle sous laquelle il est relâché, et répétition (secondes) tant qu'il est tenu
	STICK = table.freeze({ press = 0.6, release = 0.35, delay = 0.4, period = 0.14 }),
	-- Au-dessus des commandes par défaut de Roblox : un écran ouvert garde ses touches pour lui
	INPUT_PRIORITY = 3000,

	-- Mouvements (secondes). Réglage de Roblox qui réduit les mouvements : un seul fondu de REDUCED_FADE
	Motion = table.freeze({
		FIELD_TIME = 0.25,
		FIGURE_DELAY = 0.18,
		FIGURE_TIME = 0.2,
		FIGURE_STAGGER = 0.05,
		BAND_DELAY = 0.3,
		BAND_TIME = 0.12,
		BAND_STAGGER = 0.04,
		-- Changement de sélection : la bande s'élargit, la flèche saute
		FOCUS_TIME = 0.1,
		-- Trajets, en part de la hauteur de l'écran
		FIGURE_SLIDE = 0.35,
		BAND_SLIDE = 0.12,
		REDUCED_FADE = 0.1,
	}),
}

return MenuConfig
