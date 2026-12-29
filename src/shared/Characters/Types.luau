-- Format commun des personnages : des données simples, lues par la simulation de mouvement (Shared.Movement) et de
-- combat (Shared.Combat). Ajouter un personnage = une table de ce format, enregistrée dans Shared.Characters.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatTypes = require(ReplicatedStorage.Shared.Combat.Types)

-- Stats de mouvement. Distances en studs, vitesses en studs/s, accélérations en studs/s², durées en ticks de
-- simulation (1 tick = 1/60 s, cf. MovementConfig.TICK_RATE).
export type MovementStats = {
	-- Sol
	walkSpeed: number,
	runSpeed: number,
	-- Accélération vers la vitesse visée, freinage sans direction, freinage en demi-tour (direction opposée)
	groundAcceleration: number,
	groundDeceleration: number,
	turnDeceleration: number,
	-- Freinage sans direction pendant la préparation du saut : groundDeceleration freine comme en course, 0 garde
	-- tout l'élan jusqu'au décollage
	jumpSquatDeceleration: number,

	-- Air : vitesse horizontale que le joueur peut atteindre en l'air, accélération pour y arriver, et freinage
	-- appliqué sans direction ou quand on va plus vite que airMaxSpeed (élan d'un saut en course)
	airMaxSpeed: number,
	airAcceleration: number,
	airDeceleration: number,
	-- Vitesse horizontale donnée d'un coup par le saut en l'air dans la direction tenue (0 : il annule seulement
	-- l'élan contraire)
	airJumpRelaunchSpeed: number,

	-- Chute
	gravity: number,
	maxFallSpeed: number,
	fastFallSpeed: number,

	-- Sauts : délai d'impulsion au sol, vitesse du saut haut (touche tenue), vitesse du saut court (touche
	-- relâchée, c'est aussi la vitesse gardée quand on relâche pendant la montée), saut en l'air
	jumpSquatTicks: number,
	jumpSpeed: number,
	shortHopSpeed: number,
	-- Vitesse de montée gardée au moins quand la touche est relâchée tard pendant un saut haut
	jumpReleaseSpeed: number,
	airJumpSpeed: number,
	-- Nombre de sauts en l'air, rechargés à l'atterrissage
	airJumps: number,

	-- Durée de l'état « atterrissage » (sans blocage : il sert aux animations)
	landingTicks: number,

	-- Boîte du corps pour les collisions avec le stage : demi-largeur de part et d'autre de x, hauteur depuis les pieds
	bodyHalfWidth: number,
	bodyHeight: number,

	-- Poids : plus il est élevé, moins un coup éjecte loin (Shared.Combat.Knockback)
	weight: number,
}

-- Apparence du rig (Server.FighterSpawner) : le corps en blocs et ses échelles sont communs, le personnage choisit
-- ses accessoires, ses vêtements et ses couleurs. Couleurs en RVB (0-255).
export type Appearance = {
	-- Accessoire de cheveux du catalogue (HumanoidDescription.HairAccessory : ids séparés par des virgules)
	hairAccessory: string?,
	-- Pantalon classique du catalogue (HumanoidDescription.Pants), commun à tous les joueurs
	pants: number?,
	-- Peau : tête, bras, haut du torse sous la couleur du joueur
	skinColor: { number },
	-- Jambes et bas du torse, sous le pantalon
	legColor: { number },
	-- Pièces peintes à la couleur du joueur (GameConfig.PLAYER_COLORS) : seul ce qui distingue les joueurs
	playerColorParts: { string },
	-- Image d'un visage classique (décalque) : la tête est alors une tête classique arrondie portant ce visage, la
	-- tête dynamique du rig, qui ignore les visages classiques, devient invisible
	classicFace: string?,
}

-- Squelette d'un modèle 3D, écrit par son script de fabrication (tools/blender) : pièces et articulations, un parent
-- avant ses enfants. Studs, repère de Roblox, pose au repos.
export type ModelRig = {
	-- Hauteur du centre du HumanoidRootPart au-dessus des pieds
	rootHeight: number,
	parts: {
		{
			name: string,
			joint: string,
			parent: string,
			-- Articulation depuis celle de la pièce parente (depuis le centre du HumanoidRootPart pour la première)
			offset: { number },
			-- Centre de la pièce depuis son articulation
			center: { number },
			size: { number },
		}
	},
	-- Profil de la semelle, depuis la cheville : avance et hauteur de chaque point (Shared.FootPlant)
	sole: { { number } },
}

-- Modèle 3D original d'un personnage (Server.CharacterModel), à la place du R15 en blocs habillé.
export type Model3D = {
	rig: ModelRig,
	-- Asset du maillage de chaque pièce, et texture commune
	meshes: { [string]: string },
	texture: string,
	-- SurfaceAppearance de cette texture (Palette.model.json du personnage), en superposition : la couleur de la pièce se
	-- voit sous les zones transparentes. Un script ne peut pas la créer : elle est synchronisée par Rojo, puis clonée
	surface: SurfaceAppearance,
	-- Rotation (degrés, autour de la verticale) qui remet les maillages importés face à -Z
	meshYaw: number,
	-- Pièces à la couleur du joueur : elle se voit là où la texture est transparente
	playerColorParts: { string },
	-- Couleur (RVB 0-255) de chaque pièce quand son maillage ne se charge pas : elle est alors un bloc
	fallbackColors: { [string]: { number } },
}

export type Character = {
	id: string,
	movement: MovementStats,
	-- Apparence du rig : le R15 en blocs habillé (`appearance`), ou un modèle 3D original (`model`) ; l'un des deux
	appearance: Appearance?,
	model: Model3D?,
	-- Jeu d'animations du personnage (clé du registre `Shared.Animations`)
	animationSet: string,
	-- Boîte dans laquelle le personnage peut être touché
	hurtbox: CombatTypes.Hurtbox,
	-- Kit de coups : un coup par emplacement du moveset (Shared.Combat.Moves.Slots), au moins ceux de Moves.REQUIRED
	moves: CombatTypes.MoveSet,
	-- Poses provisoires des états de combat sans coup (clé : état de Shared.Combat.Fighter.States)
	poses: { [string]: CombatTypes.Pose },
}

return {}
