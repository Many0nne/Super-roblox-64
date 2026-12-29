-- Constantes générales du jeu, lues par le serveur et le client.
local GameConfig = {
	-- Le combat se joue dans le plan X/Y : Z est fixe pour tous les combattants.
	PLANE_Z = 0,

	-- Stage chargé au démarrage du serveur (clé du registre `Shared.Stages`)
	DEFAULT_STAGE = "Test",
	-- Dossier de Workspace qui contient les pièces du stage ; son attribut STAGE_ID_ATTRIBUTE donne le stage en cours
	STAGE_FOLDER = "Stage",
	STAGE_ID_ATTRIBUTE = "StageId",
	-- Attribut booléen posé sur les pièces des plateformes traversables
	PASS_THROUGH_ATTRIBUTE = "PassThrough",

	-- Tag CollectionService des modèles de combattants en jeu : la caméra cadre ceux qui le portent
	FIGHTER_TAG = "Fighter",

	-- Personnage joué tant qu'on n'en a pas choisi un autre (clé du registre `Shared.Characters`)
	DEFAULT_CHARACTER = "Novice",
	-- Échelles du rig commun à tous les joueurs (HumanoidDescription) : proportions classiques du R15 en blocs
	RIG_SCALES = {
		height = 1,
		width = 1,
		depth = 1,
		head = 1,
		bodyType = 0,
		proportion = 0,
	},
	-- Couleur RVB (0-255) du rig de chaque joueur, par point d'apparition : le rig est le même pour tous, seule la
	-- couleur les distingue
	PLAYER_COLORS = {
		{ 74, 144, 226 },
		{ 240, 180, 60 },
		{ 96, 190, 110 },
		{ 170, 110, 220 },
	},

	-- Délai (secondes) entre la sortie des limites (ou la mort) et la réapparition
	RESPAWN_DELAY = 1,
	-- Délai (secondes) après une apparition pendant lequel le serveur ne contrôle pas les limites : le client renvoie
	-- encore quelques images la position où Roblox a chargé le personnage, au-dessus des limites
	SPAWN_GRACE = 1,
}

return GameConfig
