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
	-- Marche : prise en un tick ; un élan plus fort y retombe à ce rythme
	walkDeceleration: number,
	-- Freinage au repos, pendant un demi-tour et un atterrissage
	groundDeceleration: number,
	-- Freinage au sol pendant un coup, un bouclier ou une récupération lancés avec de l'élan
	actionDeceleration: number,
	-- Freinage pendant la préparation du saut ; 0 garde tout l'élan jusqu'au décollage
	jumpSquatDeceleration: number,
	-- Les ticks ci-dessous se comptent dans l'état (1 : le premier). Voir docs/movement.md, « Déplacement au sol ».
	-- Départ de course : vitesse prise d'un coup, tenue dashHoldTicks ticks puis freinée de dashDeceleration ; au tick dashTicks la
	-- course prend le relais si la direction est tenue, sinon il va jusqu'à dashEndTick et garde la part dashCarry de sa vitesse
	dashSpeed: number,
	dashHoldTicks: number,
	dashDeceleration: number,
	dashTicks: number,
	dashEndTick: number,
	dashCarry: number,
	-- Lancé de l'arrêt, il ne se retourne pas avant la fin de ces ticks ; passé dashActionTicks, il n'attaque plus
	dashFirmTicks: number,
	dashActionTicks: number,
	-- Demi-tour : tick où le regard se retourne (un départ peut partir), tick où il est fini
	turnFlipTick: number,
	turnTicks: number,
	-- Demi-tour de course : il glisse de turnRunDistance studs jusqu'à l'image turnRunPeak puis revient ; tick où le regard se
	-- retourne, tick où la course reprend
	turnRunDistance: number,
	turnRunPeak: number,
	turnRunFlipTick: number,
	turnRunTicks: number,
	-- Freinage de course : force, tick où il est fini, dernier tick où il peut devenir un demi-tour de course
	brakeDeceleration: number,
	brakeTicks: number,
	brakeTurnTick: number,

	-- Air : vitesse horizontale que le joueur peut atteindre en l'air, accélération pour y arriver, et freinage
	-- appliqué sans direction ou quand on va plus vite que airMaxSpeed (élan d'un saut en course)
	airMaxSpeed: number,
	airAcceleration: number,
	airDeceleration: number,
	-- Vitesse horizontale donnée d'un coup par le saut en l'air dans la direction tenue (0 : il annule seulement
	-- l'élan contraire)
	airJumpRelaunchSpeed: number,
	-- Vitesse horizontale d'un saut, à direction tenue à fond : elle remplace l'élan au décollage (sans direction, le
	-- saut part droit), et le saut en l'air remplace le sien par airJumpRelaunchSpeed. 0 : les sauts gardent l'élan
	jumpDriftSpeed: number,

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

	-- Durée de l'atterrissage, pendant lequel il ne fait rien : ordinaire, et après une chute rapide
	landingTicks: number,
	fastLandingTicks: number,

	-- Boîte du corps pour les collisions avec le stage : demi-largeur de part et d'autre de x, hauteur depuis les pieds
	bodyHalfWidth: number,
	bodyHeight: number,

	-- Poids : plus il est élevé, moins un coup éjecte loin (Shared.Combat.Ejection)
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

-- Forme d'une vignette (sélection, HUD, barre du haut) : un rectangle posé dans un carré de 100 × 100, y vers le bas ; les suivantes
-- passent devant. Le carré se dessine en 34 pixels environ : une vingtaine de formes au plus, aucun détail sous 4.
export type PortraitShape = {
	-- Centre et taille
	x: number,
	y: number,
	w: number,
	h: number,
	-- Couleur RVB (0-255), ou celle du joueur
	color: { number }?,
	player: boolean?,
	-- Arrondi des coins, en part du petit côté (0,5 : ovale), et rotation en degrés, sens horaire
	round: number?,
	rotation: number?,
}

-- Pose montrée dans les menus, prise dans les gestes du jeu (Shared.Menus.Showcase). Corps articulé : pose clé du coup `track` au tick
-- `at`, tourné de `yaw` degrés depuis la face. Personnage dessiné : image `at` de la piste `track`, `mirrored` s'il regarde à gauche
export type ShowcasePose = { track: string, at: number, yaw: number?, mirrored: boolean? }

-- Corps au repos dans une posture : ses boîtes, les points de ses membres, et ses articulations s'il n'est pas dessiné
export type Stance = {
	body: { hurtbox: CombatTypes.Hurtbox, points: { [string]: { { number } } } },
	joints: { [string]: CFrame }?,
}

export type Character = {
	id: string,
	-- Poses au menu et dans la sélection ; sans elles, debout ou au repos
	showcase: { menu: ShowcasePose, selection: ShowcasePose }?,
	-- Vignette dans la sélection ; sans elle, un buste aux couleurs de l'apparence (CharacterRegistry.portrait)
	portrait: { PortraitShape }?,
	movement: MovementStats,
	-- Apparence du rig
	appearance: Appearance,
	-- Jeu d'animations du personnage (clé du registre `Shared.Animations`)
	animationSet: string,
	-- Personnage dessiné : ses dessins (clé du registre `Shared.Drawings`) remplacent le rig à l'écran, une fois chargés
	drawings: string?,
	-- Corps au repos dans chaque posture (Shared.Combat.Hitboxes.Postures) : une pose, un geste ou un dessin (Shared.Combat.BodyBoxes)
	stances: { [string]: Stance },
	-- Boîtes où il peut être touché dans ces postures, tirées de ces corps (BodyBoxes.hurtboxes), jamais écrites à la main
	hurtboxes: CombatTypes.PostureBoxes,
	-- Kit de coups : un coup par emplacement du moveset (Shared.Combat.Moves.Slots), au moins ceux de Moves.REQUIRED
	moves: CombatTypes.MoveSet,
	-- Poses provisoires des états de combat sans coup (clé : état de Shared.Combat.Fighter.States)
	poses: { [string]: CombatTypes.Pose },
	-- Gestes des mêmes états, en poses clés (Shared.Combat.Gesture) : un état qui en a un ne montre plus sa pose provisoire
	animations: { [string]: CombatTypes.MoveAnimation }?,
}

return {}
