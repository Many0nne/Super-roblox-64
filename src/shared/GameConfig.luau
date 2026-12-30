-- Constantes générales du jeu, lues par le serveur et le client.
local GameConfig = {
	-- Le combat se joue dans le plan X/Y : Z est fixe pour tous les combattants.
	PLANE_Z = 0,

	-- Stage chargé au démarrage du serveur (clé du registre `Shared.Stages`)
	DEFAULT_STAGE = "Main",
	-- Dossier de Workspace qui contient les pièces du stage ; son attribut STAGE_ID_ATTRIBUTE donne le stage en cours
	STAGE_FOLDER = "Stage",
	STAGE_ID_ATTRIBUTE = "StageId",
	-- Attribut booléen posé sur les pièces des plateformes traversables
	PASS_THROUGH_ATTRIBUTE = "PassThrough",

	-- Tag CollectionService des modèles de combattants en jeu : la caméra cadre ceux qui le portent
	FIGHTER_TAG = "Fighter",
	-- Attribut du modèle (Vector2, centre du corps) écrit par le serveur quand le combattant perd une vie, avant le retrait du
	-- tag : la caméra garde ce point à l'image, un client ne voyant la sortie qu'avec du retard
	EXIT_ATTRIBUTE = "ExitPoint",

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

	-- Délai (secondes) entre la sortie des limites et le retour sur un socle (45 images dans la référence)
	RESPAWN_DELAY = 0.75,
	-- RemoteEvent de ReplicatedStorage : le client annonce qu'il est prêt à jouer (sans argument), puis, à chaque
	-- apparition, qu'il pilote son personnage (le modèle), et qu'il quitte son socle (le modèle, puis RebirthConfig.LEFT)
	DRIVEN_REMOTE = "FighterDriven",
	-- Temps (secondes) laissé à un client prêt pour prendre la main après une apparition ; passé ce délai, il perd une vie
	-- (Shared.SpawnGate). Large : 20 s relevées sur un poste saturé
	DRIVE_TIMEOUT = 30,
}

return GameConfig
