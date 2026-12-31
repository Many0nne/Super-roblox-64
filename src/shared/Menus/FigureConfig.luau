-- Réglages des personnages montrés dans les menus (issue #161) : corps préparés par le serveur (Server.FigureService), caméra et éclairage
-- de leur vue (Client.Menus.Figures). Distances en studs.
return {
	-- Dossier de ReplicatedStorage : un corps par personnage, à son identifiant
	FOLDER = "MenuFigures",
	-- Attribut de chaque corps : nombre de ses pièces, attaches et articulations, pour savoir quand il est arrivé en entier chez un client. Pas
	-- tous ses descendants : Roblox en garde (Camera, Status) qu'il n'envoie pas
	SIZE_ATTRIBUTE = "PieceCount",
	COUNTED = table.freeze({
		"BasePart",
		"Attachment",
		"AnimationConstraint",
		"JointInstance",
		"Clothing",
		"Decal",
		"DataModelMesh",
	}),
	LOAD_TRIES = 3,
	LOAD_RETRY_DELAY = 2,

	-- Corps en blocs : distance de la caméra, sa hauteur au-dessus de ce qu'elle vise (degrés)
	RIG_DISTANCE = 19,
	RIG_PITCH = 4,
	-- Personnage dessiné, plat : vu de très loin, sans perspective
	DRAWN_DISTANCE = 200,
	-- Éclairage : franc et de face, l'ombre à droite
	AMBIENT = { 178, 178, 184 },
	LIGHT = { 150, 150, 146 },
	LIGHT_DIRECTION = { 0.45, -0.75, -1 },
	-- Marge gardée autour du personnage dans sa vue
	MARGIN = 0.15,
}
