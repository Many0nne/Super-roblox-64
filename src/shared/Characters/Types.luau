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
	-- Freinage au sol pendant un coup, un bouclier ou une récupération lancés avec de l'élan
	actionDeceleration: number,
	-- Freinage sans direction pendant la préparation du saut : groundDeceleration freine comme en course, 0 garde
	-- tout l'élan jusqu'au décollage
	jumpSquatDeceleration: number,
	-- Départ de course : vitesse prise d'un coup depuis l'arrêt ou la marche (0 : pas de départ, la course accélère),
	-- tenue dashHoldTicks ticks puis freinée de dashDeceleration ; au tick dashTicks, la course prend le relais
	dashSpeed: number,
	dashHoldTicks: number,
	dashTicks: number,
	dashDeceleration: number,
	-- Freinage d'un départ de course relâché avant sa fin (appui bref), jusqu'à l'arrêt ou une nouvelle direction ;
	-- 0 ou absent : le freinage de la course lâchée
	dashReleaseDeceleration: number?,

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

-- Forme d'une vignette (Client.CharacterPicker) : un rectangle posé dans un carré de 100 × 100, y vers le bas ; les suivantes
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

export type Character = {
	id: string,
	-- Vignette sur le bouton de choix ; sans elle, un buste aux couleurs de l'apparence (CharacterRegistry.portrait)
	portrait: { PortraitShape }?,
	movement: MovementStats,
	-- Apparence du rig
	appearance: Appearance,
	-- Jeu d'animations du personnage (clé du registre `Shared.Animations`)
	animationSet: string,
	-- Personnage dessiné : ses dessins (clé du registre `Shared.Drawings`) remplacent le rig à l'écran, une fois chargés
	drawings: string?,
	-- Boîte dans laquelle le personnage peut être touché
	hurtbox: CombatTypes.Hurtbox,
	-- Kit de coups : un coup par emplacement du moveset (Shared.Combat.Moves.Slots), au moins ceux de Moves.REQUIRED
	moves: CombatTypes.MoveSet,
	-- Poses provisoires des états de combat sans coup (clé : état de Shared.Combat.Fighter.States)
	poses: { [string]: CombatTypes.Pose },
	-- Gestes des mêmes états, en poses clés (Shared.Combat.Gesture) : un état qui en a un ne montre plus sa pose provisoire
	animations: { [string]: CombatTypes.MoveAnimation }?,
}

return {}
