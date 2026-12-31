-- Format commun des coups : des données simples, lues par la simulation de combat (Shared.Combat.Fighter), la
-- validation du serveur et le rendu provisoire des poses. Ajouter un coup = une table de ce format dans le kit d'un
-- personnage. Durées en ticks de simulation (1 tick = 1/60 s), distances en studs. Voir docs/combat.md.

-- Ce qu'un coup inflige quand il touche.
export type Hit = {
	-- Dégâts ajoutés au pourcentage de la cible
	damage: number,
	-- Éjection, dans les unités de la référence
	push: Push,
	-- Ce qu'il retire à la réserve d'un bouclier en plus de ses dégâts (points, avant le facteur du bouclier), règle de la référence
	shieldDamage: number?,
}

-- Paramètres d'éjection d'un coup (issue #112, Shared.Combat.Ejection), dans les unités de la référence (Shared.EjectionConfig). `angle` : degrés, 0 devant, 90 vers le
-- haut, négatif vers le bas, AUTO_ANGLE pour l'automatique ; `growth` : croissance (100 : entière) ; `base` : part fixe ;
-- `fixed` : force fixe, sans pourcentage ni dégâts (coups multiples, qui gardent la cible devant l'attaquant) ; `back` : projection qui
-- part dans le dos du lanceur (tout autre coup envoie du côté où se trouve la cible)
export type Push = {
	angle: number,
	growth: number,
	base: number,
	fixed: number?,
	back: boolean?,
}

-- Zone qui touche. `x`, `y` : centre par rapport aux pieds de l'attaquant, x vers l'avant (son regard), y vers le haut.
export type Hitbox = {
	-- "cube" (demi-côté `radius` : la zone de la référence), "circle" (rayon `radius`) ou "box" (demi-largeur `halfWidth`, demi-hauteur
	-- `halfHeight`)
	shape: string,
	x: number,
	y: number,
	radius: number?,
	halfWidth: number?,
	halfHeight: number?,
	-- Ticks du coup (1 = premier tick) pendant lesquels elle touche ; par défaut toute la fenêtre active du coup
	from: number?,
	to: number?,
	-- Zone posée sur un membre (issue #164) : lequel (`Arm`, `Leg` : le plus tendu des deux ; `RightArm`..., `Head`, `Trunk`, `Prop` :
	-- l'accessoire d'un dessin), et où (0 la racine, 1 le coude ou le genou, 2 la main ou le pied, par défaut ; accessoire : 0 la prise, 1 le
	-- bout). `path` : son centre à chaque tick, de `from` à `to`, tiré du geste (Shared.Combat.LimbZones) ; `x`, `y` : le premier
	limb: string?,
	at: number?,
	path: { { number } }?,
	-- Remplace `hit` du coup pour cette zone (zone plus forte ou plus faible que les autres)
	hit: Hit?,
	-- Coups multiples (issue #29) : une cible est touchée une fois par groupe (1 par défaut). Des zones de groupes
	-- différents, à des ticks différents, la touchent chacune une fois
	group: number?,
}

-- Segment de déplacement imposé à l'auteur d'un coup (spécial haut, issue #29 ; dash attack, issue #47).
-- Pendant les ticks `from` à `to` du coup, `vy` est la vitesse verticale tenue, sans gravité (un vy positif fait
-- décoller du sol). Horizontalement, `vx` impose une vitesse vers l'avant (le regard), au sol comme en l'air ; sans
-- `vx`, la direction tenue mène la vitesse vers ±`drift` à `driftAcceleration` studs/s² (contrôle léger), en l'air
-- seulement : au sol, un segment sans `vx` qui ne fait pas décoller est ignoré. Au dernier tick du segment, la vitesse
-- verticale devient `vy` × `carry` (0 par défaut : arrêt net), puis la gravité reprend.
export type Motion = {
	from: number,
	to: number,
	vx: number?,
	vy: number?,
	drift: number?,
	driftAcceleration: number?,
	carry: number?,
}

-- Explosion de zone (issue #29, révision du kit : fusée et bombe du Novice ; réutilisable par tout personnage) :
-- cercle de rayon `radius` (studs) centré sur l'objet qui explose. Tout combattant dont la boîte touchée recoupe le
-- cercle prend `hit`, éjecté loin du centre (côté où il se trouve, angle de `hit`) ; le lanceur aussi si
-- `hurtsOwner`. Règles en fonctions pures dans Shared.Combat.Explosion.
export type ExplosionDef = {
	radius: number,
	hit: Hit,
	hurtsOwner: boolean?,
	-- Rendu : couleur de la sphère (RVB 0-255) et durée de l'effet (secondes) ; `drawings` : personnage dessiné
	-- (Shared.Drawings) dont l'explosion remplace la sphère une fois ses dessins chargés
	visual: { color: { number }, duration: number, drawings: string? },
}

-- Objet de combat lancé par un coup et qui lui survit (issue #29 : la fusée et la bombe du Novice). Il vole seul, en
-- fonctions pures (Shared.Combat.Projectile), et finit en touchant le stage, un combattant (`contact`), en sortant des
-- limites ou au bout de sa durée de vie ; il explose alors (`explosion`), sauf hors des limites. Un objet qui se pose
-- (`rests`) reste au sol jusqu'au bout de sa durée de vie (minuterie). Positions en studs par rapport aux pieds du
-- lanceur (x vers son regard), vitesses en studs/s.
export type ProjectileDef = {
	label: string,
	-- Tick du coup où l'objet part, et position de son centre à ce moment
	spawnTick: number,
	x: number,
	y: number,
	-- Vitesse de départ (vers l'avant, vers le haut), gravité (studs/s²) et vitesse de chute maximale
	vx: number,
	vy: number,
	gravity: number,
	maxFallSpeed: number,
	-- Boîte de l'objet (de part et d'autre de son centre) : collisions avec le stage et combattants touchés
	halfWidth: number,
	halfHeight: number,
	-- Durée de vie maximale (ticks) : portée d'un objet qui vole, minuterie d'un objet qui se pose
	lifetime: number,
	-- Vrai : il finit en touchant un combattant (autre que son lanceur)
	contact: boolean?,
	-- Vrai : posé sur le dessus d'un bloc, il y reste (immobile) au lieu de finir
	rests: boolean?,
	-- Vrai : au plus un objet de ce coup en jeu par combattant ; le coup ne part pas tant qu'il y est
	single: boolean?,
	-- Vrai : il ne croise aucune attaque ni aucun objet (bombe, issue #97)
	ignoresClash: boolean?,
	explosion: ExplosionDef,
	-- Rendu provisoire : sorte d'objet (le client sait la dessiner : "Rocket", "Bomb", "Nuke"), taille (studs, x vers l'avant),
	-- couleur principale (RVB 0-255)
	visual: {
		kind: string,
		size: { number },
		color: { number },
		-- Côté droit du lanceur d'où l'objet est dessiné à son départ (studs) : il rejoint ensuite le plan de combat. La
		-- simulation, elle, l'y place dès le départ
		side: number?,
		-- Personnage dessiné (Shared.Drawings) dont la bombe remplace cet objet une fois ses dessins chargés
		drawings: string?,
	},
}

-- Redescente d'un spécial haut (issue #29 : gravity coil) : après son déplacement imposé et pendant la chute
-- impuissante qui suit, gravité et vitesse de chute maximale multipliées (flottement), contrôle horizontal en l'air
-- multiplié (vitesse maximale et accélération).
export type Float = {
	gravityScale: number,
	maxFallSpeed: number,
	driftScale: number,
}

-- Pose provisoire : rotation de chaque articulation du rig, en degrés autour de x, y, z, suivie pour certaines d'un
-- décalage en studs (x, y, z). Les articulations absentes gardent l'animation en cours.
export type Pose = { [string]: { number } }

-- Pose d'un corps entier décrite de profil : degrés et studs par clé, une clé absente vaut 0. Les clés sont celles de
-- Shared.Combat.BodyPose, qui en tire les articulations.
export type BodyPose = { [string]: number }

-- Pose clé d'un geste : atteinte au tick `at` (1 = premier tick du coup, charge non comprise). `ease` règle l'arrivée
-- sur elle depuis la précédente (Shared.Combat.MoveAnimation.EASES, "smooth" par défaut).
export type PoseKey = {
	at: number,
	pose: BodyPose,
	ease: string?,
}

-- Animation d'un coup : une suite de poses clés calées sur ses ticks, jouée par-dessus l'animation de fond.
export type MoveAnimation = {
	-- Jambes de toutes ses poses : "ground" (pieds placés par rapport au sol) ou "air" (angles libres)
	legs: string,
	keys: { PoseKey },
	-- Coup chargeable : poses clés de la charge, `at` en ticks de charge ; le geste part de celle où elle s'arrête
	charge: { PoseKey }?,
	-- Ticks pour quitter ce que le corps faisait avant, et derniers ticks où il rend la main à l'animation de fond
	-- (Shared.Combat.MoveAnimation.ENTER_TICKS et LEAVE_TICKS par défaut). Geste d'un état : ticks que met le corps à le quitter
	-- quand rien ne le remplace (INTERRUPT_TICKS au moins)
	enter: number?,
	leave: number?,
	-- Variantes selon les circonstances (Shared.Combat.MoveAnimation.FLAGS : en l'air, coup reçu fort, de dos...) : la première
	-- dont toutes les conditions sont réunies remplace celle-ci, aux mêmes ticks. Passer de l'une à l'autre est un fondu
	cases: { GestureCase }?,
	-- Geste sans fin (garde levée, maintien, vol) : passé la dernière pose clé, il reprend à ce tick, sur la même image
	loop: number?,
	-- Vrai : le geste s'étire ou se resserre sur la durée réelle de son état
	stretch: boolean?,
	-- Geste de la cible tenue pendant celui-ci (maintien, petit coup, projection), aux mêmes ticks
	victim: MoveAnimation?,
	-- Vrai : tout le corps reste au-dessus du sol, pas seulement les pieds (corps qui culbute, `legs = "air"`)
	whole: boolean?,
	-- Contact de toutes les pièces du corps avec le sol (issue #103) : "clear" : aucune n'y entre (corps qui s'écrase) ; "laid" : en
	-- plus, la plus basse y repose toujours (corps couché, qui roule ou se relève)
	contact: string?,
	-- Vol d'un corps qui vrille debout (issue #103) : la culbute dans laquelle il bascule une fois son étourdissement fini
	fall: MoveAnimation?,
	-- Vrai : poses décrites selon le regard d'avant, quand le combattant s'est retourné au début du geste
	before: boolean?,
}

-- Variante d'une animation : ce qu'il faut réunir pour la jouer, et elle
export type GestureCase = { needs: { string }, animation: MoveAnimation }

-- Petit coup porté par le teneur d'une prise à celui qu'il tient (pummel) : dégâts sans éjection, et un arrêt sur image à lui
-- (`hitlag`, ticks), pour le teneur seul : la référence n'a pas ce coup. Même déroulé qu'un coup : préparation, tick actif (les dégâts), récupération.
export type Pummel = {
	startup: number,
	active: number,
	recovery: number,
	damage: number,
	hitlag: number,
	-- Rendu : une animation (poses clés), ou à défaut une pose provisoire
	animation: MoveAnimation?,
	pose: Pose,
}

-- Ralentissement en l'air d'un contre, pendant sa fenêtre et une seule fois par passage en l'air : gravité multipliée et
-- chute plafonnée (studs/s) en descente seulement, freinage de l'élan horizontal (studs/s²)
export type CounterAir = {
	gravityScale: number,
	maxFallSpeed: number,
	brake: number,
}

-- Contre (issue #75) : frappé pendant la fenêtre active du coup, le combattant n'encaisse rien et riposte. Règles en
-- fonctions pures dans Shared.Combat.Counter.
export type CounterDef = {
	-- Dégâts de la riposte : ceux du coup reçu, multipliés, entre un minimum et un maximum
	damageScale: number,
	minDamage: number,
	maxDamage: number,
	air: CounterAir,
	-- Coup rendu, joué à la place du contre dès la fin de l'arrêt sur image. Les dégâts de son `hit` sont remplacés
	riposte: Move,
}

export type Move = {
	-- Emplacement du kit (Moves.Slots) : c'est aussi la clé du coup dans le kit
	id: string,
	-- Nom affiché dans les outils de debug et la documentation
	label: string,
	-- Vrai : coup aérien (élan gardé, interrompu par l'atterrissage)
	air: boolean,
	-- Préparation (rien ne touche), fenêtre active, récupération. Roulade : la fenêtre active est celle où le
	-- combattant est intangible. Projection : le tick qui suit la préparation projette la cible.
	startup: number,
	active: number,
	recovery: number,
	-- Coups aériens : ticks sans contrôle après un atterrissage pendant le coup, et ticks du coup (premier et dernier)
	-- pendant lesquels se poser les coûte ; en dehors, ou bouclier pressé juste avant le sol
	-- (CombatConfig.SMOOTH_LANDING_TICKS), l'atterrissage est ordinaire (issue #96)
	landingLag: number?,
	landingWindow: { from: number, to: number }?,
	-- Ce que le coup inflige ; absent pour la roulade et la saisie, qui ne frappent pas
	hit: Hit?,
	-- Dans l'ordre de priorité : la première zone qui recouvre la cible décide du coup reçu. Saisie : la zone qui
	-- attrape. Vide pour la roulade. Projection : la cible tenue est lancée sans zone ; celles qu'elle porte sont le corps de cette
	-- cible, qui frappe les autres pendant la préparation (chacune ses ticks et son propre coup).
	hitboxes: { Hitbox },
	-- Projection : premier et dernier tick pendant lesquels rien ne touche son auteur
	intangible: { from: number, to: number }?,
	-- Rendu : une animation (poses clés), ou à défaut une seule pose provisoire tenue pendant la fenêtre active
	animation: MoveAnimation?,
	pose: Pose?,
	-- Roulade : distance parcourue (studs) pendant la préparation et la fenêtre intangible
	travel: number?,
	-- Saisie : distance (studs) entre les pieds du teneur et ceux de la cible tenue, et le petit coup du maintien
	holdDistance: number?,
	pummel: Pummel?,
	-- Vrai : coup chargeable (smash). Une phase de charge, tenue par l'attaque, précède la préparation ; elle
	-- multiplie les dégâts (CombatConfig.SMASH_CHARGE_*). Les ticks des zones (`from`, `to`) se comptent sans elle.
	chargeable: boolean?,
	-- Pose tenue pendant la charge (coup chargeable sans `animation` seulement)
	chargePose: Pose?,
	-- Spéciaux (issue #29). `anywhere` : utilisable au sol comme en l'air ; en l'air il garde l'élan et dérive, au
	-- sol il glisse sur l'élan ; passer de l'un à l'autre ne l'interrompt pas, sauf `landingLag` donné (il s'arrête
	-- alors à l'atterrissage, avec cette récupération)
	anywhere: boolean?,
	-- Déplacement imposé à l'auteur, segment par segment
	motion: { Motion }?,
	-- Vrai : fini en l'air, le combattant tombe sans pouvoir agir jusqu'au sol, à un rebord ou à un coup reçu
	helpless: boolean?,
	-- Vrai : il peut s'accrocher à un rebord pendant la récupération du coup, en descente
	grabsLedge: boolean?,
	-- Objet lancé par le coup (le coup lui-même n'a ni `hit` ni zone)
	projectile: ProjectileDef?,
	-- Redescente flottante après le déplacement imposé et pendant la chute impuissante (spécial haut)
	float: Float?,
	-- Contre : la fenêtre active encaisse au lieu de frapper (le coup lui-même n'a ni `hit` ni zone)
	counter: CounterDef?,
	-- Vrai : annulé par une attaque qui le croise, son auteur se fige sans reculer, et le coup va à son terme (issue #97)
	steady: boolean?,
	-- Rendu provisoire : accessoire tenu pendant le coup et sa chute impuissante, que le client sait dessiner
	-- ("GravityCoil" : Client.SpecialDisplay ; "RocketLauncher" : Shared.Combat.Props)
	prop: string?,
}

-- Impulsion de direction (touche fraîchement pressée, stick donné d'un coup) : de côté (`sign` : 1 vers +X, -1
-- vers -X), vers le haut ou vers le bas. `aim` : elle vient du stick d'attaque (stick droit), qui attaque aussi et
-- dirige le coup sans déplacer le combattant.
export type Tap = {
	kind: string,
	sign: number,
	aim: boolean,
}

-- Direction donnée d'un coup sec (issue #105) : part de chaque axe (-1 à 1 ; les deux comptent en entier dans une diagonale) et
-- ticks depuis que la direction a quitté le centre (1 : ce tick-ci)
export type Nudge = { x: number, y: number, age: number }

-- Kit d'un personnage : un coup par emplacement
export type MoveSet = { [string]: Move }

-- Rectangle où un combattant se touche. `left`, `right`, `bottom`, `top` : ce qui le contient, droit ; `tilt` : son inclinaison autour de son
-- milieu, s'il est penché comme le membre qu'il couvre (axe de sa largeur, demi-tailles)
export type HurtRect = {
	left: number,
	right: number,
	bottom: number,
	top: number,
	tilt: { cos: number, sin: number, halfWidth: number, halfHeight: number }?,
}

-- Là où un combattant peut être touché maintenant, posture, regard et coup en cours compris (Shared.Combat.Hurtbox) : `core`, son tronc et
-- sa tête, les seuls qu'une saisie prend ; `limbs`, ses bras et ses jambes. `left`, `right`, `bottom`, `height` : ce qui contient `core`,
-- depuis ses pieds ; sans `core`, c'est ce rectangle qui se touche
export type Hurtbox = {
	left: number,
	right: number,
	height: number,
	bottom: number?,
	core: { HurtRect }?,
	limbs: { HurtRect }?,
}

-- Boîtes d'un personnage tourné vers +X, par posture (Shared.Combat.Hitboxes.Postures)
export type PostureBoxes = { [string]: Hurtbox }

-- Éjection calculée pour un coup reçu : vitesse (studs/s) dans le plan, ticks d'étourdissement et d'arrêt sur image
export type Launch = {
	vx: number,
	vy: number,
	hitstun: number,
	hitlag: number,
	-- Ce dont la cible tire la direction, selon qu'elle est au sol ; `vx` et `vy` valent pour la situation vue par l'appelant
	impulse: Impulse,
}

-- Force (unités par image), angle du coup (degrés, ou automatique) et côté (1 vers +X) d'une éjection
export type Impulse = { force: number, angle: number, direction: number }

-- Réglages du bouclier (Shared.ShieldConfig.STATS par défaut). Réserve en points, durées en ticks, vitesses en
-- studs/s, usure et recharge par tick.
export type ShieldStats = {
	max: number,
	holdDrain: number,
	regen: number,
	damageScale: number,
	stunBase: number,
	stunPerDamage: number,
	pushBase: number,
	pushPerDamage: number,
	breakStun: number,
	breakRefill: number,
	dropLag: number,
}

-- Coup bloqué par un bouclier, calculé par le serveur : poussée horizontale du défenseur (studs/s), figement
-- (ticks : shield stun, ou étourdissement de casse si `broken`), arrêt sur image, réserve restante
export type Block = {
	vx: number,
	stun: number,
	hitlag: number,
	shield: number,
	broken: boolean,
}

-- Recul après une attaque annulée par une autre (issue #97), calculé par le serveur : pause (ticks), puis ticks sans contrôle
-- (0 : la pause seule) et vitesse de départ (studs/s, signée) ; `slot` : emplacement du coup annulé ; `undo` : il remplace le coup que
-- cette attaque vient de porter, jugé avant l'arrivée du départ adverse (issue #135) ; regard à reprendre, celui de son attaque
export type Rebound = {
	hitlag: number,
	ticks: number,
	vx: number,
	slot: string?,
	undo: number?,
}

-- Réglages des prises (Shared.DefenseConfig.GRAB par défaut). Durées en ticks, vitesses en studs/s.
export type GrabStats = {
	-- Portée de la zone de saisie de chaque personnage, multipliée (vers l'avant et en largeur)
	rangeScale: number,
	-- Durée maximale du maintien : base, ticks ajoutés par point de pourcentage de la cible, plafond
	holdBase: number,
	holdPerPercent: number,
	holdMax: number,
	-- Matraquage de la cible : ticks retirés au maintien par appui compté, écart minimal entre deux appuis comptés
	mashTicks: number,
	mashInterval: number,
	-- Éjection des projections (base et croissance) multipliée
	throwScale: number,
	-- Libération sans projection : poussée qui écarte les deux combattants, ticks sans contrôle
	releaseSpeed: number,
	releaseLag: number,
}

-- Réglages des esquives (Shared.DefenseConfig.DODGE par défaut). Durées en ticks, distances en studs.
export type DodgeStats = {
	-- Fenêtre intangible de la roulade de chaque personnage, multipliée (la récupération compense : durée totale
	-- inchangée)
	rollIntangibleScale: number,
	-- Esquive aérienne : ticks avant l'intangibilité, ticks intangibles, durée totale sur place et dirigée (sans
	-- action jusqu'au bout), distance parcourue dans la direction tenue et en combien de ticks, récupération à
	-- l'atterrissage
	airStartup: number,
	airIntangible: number,
	airDuration: number,
	airDirectedDuration: number,
	airDistance: number,
	airTravel: number,
	-- Esquive dirigée : part de la vitesse du trajet gardée à sa fin (0 : arrêt net, 1 : tout l'élan)
	airCarry: number,
	airLandingLag: number,
}

-- Réglages de l'accroche au rebord (Shared.LedgeConfig.LEDGE par défaut, issue #22). Durées en ticks, distances en
-- studs. Ce sont les valeurs de ressenti que les préréglages font varier ; les règles fixes sont dans LedgeConfig.
export type LedgeStats = {
	-- Détection : écart des pieds à la position d'accroche au plus, vers l'extérieur du stage, au-dessus, en dessous
	reachOut: number,
	reachAbove: number,
	reachBelow: number,
	-- Intangibilité à l'accroche : à la première accroche depuis le sol (ou depuis un coup reçu), puis retirée à
	-- chaque nouvelle accroche sans être repassé par le sol (jamais sous zéro)
	hangIntangible: number,
	hangIntangibleStep: number,
	-- Lâcher forcé au bout de ce nombre de ticks accroché
	hangMax: number,
	-- Remontée : durée, ticks intangibles depuis son début
	climbTicks: number,
	climbIntangible: number,
	-- Roulade de remontée : durée, distance parcourue sur le stage, ticks intangibles
	rollTicks: number,
	rollDistance: number,
	rollIntangible: number,
	-- Attaque de remontée : durée de la remontée avant le coup du kit (`LedgeAttack`), ticks intangibles depuis le
	-- début de la remontée
	attackClimbTicks: number,
	attackIntangible: number,
}

-- Réglages des spéciaux (Shared.SpecialConfig.SPECIAL par défaut, issue #29) : facteurs appliqués aux valeurs du kit
-- de chaque personnage, que les préréglages font varier sans recopier le kit.
export type SpecialStats = {
	-- Spécial haut : vitesse des segments de montée multipliée (la hauteur gagnée suit à peu près son carré)
	upRiseScale: number,
	-- Spécial haut : gravité et vitesse de chute maximale de la redescente flottante multipliées
	floatFallScale: number,
	-- Spécial neutre : vitesse de l'objet lancé multipliée, sa durée de vie divisée d'autant (portée inchangée)
	neutralSpeedScale: number,
}

-- Réglages globaux que les préréglages de debug font varier (CombatConfig.TUNING par défaut)
export type Tuning = {
	hitlagScale: number,
	shield: ShieldStats,
	grab: GrabStats,
	dodge: DodgeStats,
	ledge: LedgeStats,
	special: SpecialStats,
}

return {}
