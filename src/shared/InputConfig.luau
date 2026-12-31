-- Touches du jeu, clavier et manette (cf. docs/gameplay.md). Lues par Client.InputReader.
-- Clavier : Q et A couvrent AZERTY et QWERTY pour la gauche, Z et W pour le saut.
local InputConfig = {
	KEYBOARD = {
		left = { Enum.KeyCode.Q, Enum.KeyCode.A, Enum.KeyCode.Left },
		right = { Enum.KeyCode.D, Enum.KeyCode.Right },
		jump = { Enum.KeyCode.Space, Enum.KeyCode.Z, Enum.KeyCode.W, Enum.KeyCode.Up },
		down = { Enum.KeyCode.S, Enum.KeyCode.Down },
		-- Haut, pour les coups vers le haut : les touches de saut qui sont aussi des directions (pas Espace)
		up = { Enum.KeyCode.Z, Enum.KeyCode.W, Enum.KeyCode.Up },
		-- Tenue : la direction fait marcher au lieu de courir, et une touche de direction pressée ne compte pas
		-- comme une impulsion (direction + attaque donne le tilt, jamais le smash)
		walk = { Enum.KeyCode.LeftShift },
		attack = { Enum.KeyCode.J },
		-- Bouclier, tenu ; pressé en l'air : esquive aérienne
		shield = { Enum.KeyCode.L },
		-- Saisie (bouclier + attaque la donne aussi) : M, à droite de L en AZERTY, et ; à la même place en QWERTY.
		-- Pas I ni O : la caméra par défaut de Roblox s'en sert pour zoomer et les capte (docs/combat.md, pièges)
		grab = { Enum.KeyCode.M, Enum.KeyCode.Semicolon },
		-- Spécial (issue #29) : direction tenue pour choisir (haut, bas, sinon neutre)
		special = { Enum.KeyCode.K },
	},

	-- Manette : le stick gauche dose marche et course, la croix fait courir ; le stick droit attaque dans sa
	-- direction (smash au sol, tenu il charge ; coup aérien dirigé en l'air), sans déplacer le personnage
	GAMEPAD = {
		left = { Enum.KeyCode.DPadLeft },
		right = { Enum.KeyCode.DPadRight },
		down = { Enum.KeyCode.DPadDown },
		up = { Enum.KeyCode.DPadUp },
		jump = { Enum.KeyCode.ButtonA, Enum.KeyCode.ButtonY },
		attack = { Enum.KeyCode.ButtonX },
		special = { Enum.KeyCode.ButtonB },
		shield = { Enum.KeyCode.ButtonR1, Enum.KeyCode.ButtonL1 },
		grab = { Enum.KeyCode.ButtonR2, Enum.KeyCode.ButtonL2 },
	},
	-- Manette : appui bref, la sélection (Client.Menus.MenuController) ; tenu, le panneau des bots (Client.BotPanel). Le seul bouton,
	-- avec les clics des sticks, que le combat n'utilise pas ; ceux-là partent tout seuls en donnant un smash
	GAMEPAD_SELECT = Enum.KeyCode.ButtonSelect,
	-- Clavier : ouvrir et fermer le panneau des bots. Libre au combat, et dans les outils de debug de Studio (docs/bots.md)
	BOT_PANEL_KEY = Enum.KeyCode.R,
	-- Clavier : ouvrir et fermer la sélection du personnage en jeu
	SELECTION_KEY = Enum.KeyCode.C,

	-- Stick gauche : inclinaison (0 à 1) sous laquelle il est tenu pour relâché, et vers le bas ou vers le haut à partir
	-- de laquelle « bas » ou « haut » est appuyé. Au-delà, l'inclinaison dose la marche ; départ, course et demi-tours ont
	-- leurs seuils dans MovementConfig.STICK
	STICK_DEADZONE = 0.25,
	STICK_DOWN_THRESHOLD = 0.6,
	STICK_UP_THRESHOLD = 0.6,
	-- Impulsion du stick gauche (smash, issue #28) : passé de la zone morte à au moins STICK_FLICK_THRESHOLD en au
	-- plus STICK_FLICK_TICKS lectures. Plus lent, c'est une inclinaison ordinaire (tilt, marche, course)
	STICK_FLICK_THRESHOLD = 0.8,
	STICK_FLICK_TICKS = 3,
	-- Coup sec du stick gauche qui décale une cible pendant son arrêt sur image (issue #105) : longueur (0 à 1) à dépasser, et
	-- ticks au plus depuis qu'un axe a quitté la zone morte. Valeurs de la référence : 53 sur 80, moins de 4 images
	STICK_NUDGE_THRESHOLD = 53 / 80,
	STICK_NUDGE_TICKS = 3,
	-- Stick droit : sorti de la zone morte au-delà de ce seuil, il attaque ; tenu au-delà de la zone morte, il charge
	AIM_STICK_THRESHOLD = 0.6,
}

return InputConfig
