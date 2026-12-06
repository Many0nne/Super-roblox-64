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
		-- Tenue : la direction fait marcher au lieu de courir
		walk = { Enum.KeyCode.LeftShift },
		attack = { Enum.KeyCode.J },
		-- Bouclier, tenu
		shield = { Enum.KeyCode.L },
		-- Réservée à la suite du combat : lue, sans effet pour l'instant
		special = { Enum.KeyCode.K },
	},

	-- Manette : le stick gauche dose marche et course, la croix fait courir
	GAMEPAD = {
		left = { Enum.KeyCode.DPadLeft },
		right = { Enum.KeyCode.DPadRight },
		down = { Enum.KeyCode.DPadDown },
		up = { Enum.KeyCode.DPadUp },
		jump = { Enum.KeyCode.ButtonA, Enum.KeyCode.ButtonY },
		attack = { Enum.KeyCode.ButtonX },
		special = { Enum.KeyCode.ButtonB },
		shield = { Enum.KeyCode.ButtonR1, Enum.KeyCode.ButtonL1 },
	},

	-- Stick gauche : inclinaison (0 à 1) sous laquelle il est tenu pour relâché, à partir de laquelle on court
	-- (entre les deux on marche, d'autant plus vite qu'il est incliné), et vers le bas ou vers le haut à partir de
	-- laquelle « bas » ou « haut » est appuyé
	STICK_DEADZONE = 0.25,
	-- Part de la vitesse de marche (0 à 1) donnée dès la sortie de la zone morte
	STICK_WALK_MIN = 0.2,
	STICK_RUN_THRESHOLD = 0.8,
	STICK_DOWN_THRESHOLD = 0.6,
	STICK_UP_THRESHOLD = 0.6,
}

return InputConfig
