-- Format commun des coups : des données simples, lues par la simulation de combat (Shared.Combat.Fighter), la
-- validation du serveur et le rendu provisoire des poses. Ajouter un coup = une table de ce format dans le kit d'un
-- personnage. Durées en ticks de simulation (1 tick = 1/60 s), distances en studs. Voir docs/combat.md.

-- Ce qu'un coup inflige quand il touche.
export type Hit = {
	-- Dégâts ajoutés au pourcentage de la cible
	damage: number,
	-- Angle d'éjection en degrés, par rapport au regard de l'attaquant : 0 droit devant, 90 vers le haut,
	-- 180 derrière lui, 270 vers le bas
	angle: number,
	-- Part fixe de la vitesse d'éjection (studs/s), avant le terme en dégâts (Shared.Combat.Knockback.speed)
	baseKnockback: number,
	-- Vitesse d'éjection ajoutée (studs/s) par tranche de 100 % de la cible (dégâts du coup compris), avant la
	-- majoration par les dégâts du coup (CombatConfig.KNOCKBACK_DAMAGE_GROWTH)
	knockbackGrowth: number,
	-- Arrêt sur image (ticks) à l'impact, pour l'attaquant comme pour la cible
	hitlag: number,
	-- Ticks d'étourdissement ajoutés à ceux que donne la force de l'éjection (0 par défaut)
	stun: number?,
	-- Vrai : la cible part du côté où elle se trouve par rapport à l'attaquant, plutôt que selon son regard
	-- (coup qui frappe tout autour)
	away: boolean?,
}

-- Zone qui touche. `x`, `y` : centre par rapport aux pieds de l'attaquant, x vers l'avant (son regard), y vers le haut.
export type Hitbox = {
	-- "circle" (rayon `radius`) ou "box" (demi-largeur `halfWidth`, demi-hauteur `halfHeight`)
	shape: string,
	x: number,
	y: number,
	radius: number?,
	halfWidth: number?,
	halfHeight: number?,
	-- Ticks du coup (1 = premier tick) pendant lesquels elle touche ; par défaut toute la fenêtre active du coup
	from: number?,
	to: number?,
	-- Remplace `hit` du coup pour cette zone (zone plus forte ou plus faible que les autres)
	hit: Hit?,
}

-- Pose provisoire : rotation de chaque articulation du rig, en degrés autour de x, y, z, suivie pour certaines d'un
-- décalage en studs (x, y, z). Les articulations absentes gardent l'animation en cours.
export type Pose = { [string]: { number } }

-- Petit coup porté par le teneur d'une prise à celui qu'il tient (pummel) : dégâts sans éjection, arrêt sur image
-- pour les deux. Même déroulé qu'un coup : préparation, tick actif (les dégâts), récupération.
export type Pummel = {
	startup: number,
	active: number,
	recovery: number,
	damage: number,
	hitlag: number,
	pose: Pose,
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
	-- Coups aériens : ticks sans contrôle après un atterrissage pendant le coup
	landingLag: number?,
	-- Ce que le coup inflige ; absent pour la roulade et la saisie, qui ne frappent pas
	hit: Hit?,
	-- Dans l'ordre de priorité : la première zone qui recouvre la cible décide du coup reçu. Saisie : la zone qui
	-- attrape. Vide pour la roulade et les projections (la cible tenue est projetée sans zone).
	hitboxes: { Hitbox },
	pose: Pose,
	-- Roulade : distance parcourue (studs) pendant la préparation et la fenêtre intangible
	travel: number?,
	-- Saisie : distance (studs) entre les pieds du teneur et ceux de la cible tenue, et le petit coup du maintien
	holdDistance: number?,
	pummel: Pummel?,
	-- Vrai : coup chargeable (smash). Une phase de charge, tenue par l'attaque, précède la préparation ; elle
	-- multiplie les dégâts (CombatConfig.SMASH_CHARGE_*). Les ticks des zones (`from`, `to`) se comptent sans elle.
	chargeable: boolean?,
	-- Pose tenue pendant la charge (coup chargeable seulement)
	chargePose: Pose?,
}

-- Impulsion de direction (touche fraîchement pressée, stick donné d'un coup) : de côté (`sign` : 1 vers +X, -1
-- vers -X), vers le haut ou vers le bas. `aim` : elle vient du stick d'attaque (stick droit), qui attaque aussi et
-- dirige le coup sans déplacer le combattant.
export type Tap = {
	kind: string,
	sign: number,
	aim: boolean,
}

-- Kit d'un personnage : un coup par emplacement
export type MoveSet = { [string]: Move }

-- Boîte dans laquelle un combattant peut être touché : demi-largeur de part et d'autre de x, hauteur depuis les pieds
export type Hurtbox = {
	halfWidth: number,
	height: number,
}

-- Éjection calculée pour un coup reçu : vitesse (studs/s) dans le plan, ticks d'étourdissement et d'arrêt sur image
export type Launch = {
	vx: number,
	vy: number,
	hitstun: number,
	hitlag: number,
}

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
	-- Éjection des projections (part fixe et croissance) multipliée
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

-- Réglages globaux que les préréglages de debug font varier (CombatConfig.TUNING par défaut)
export type Tuning = {
	knockbackScale: number,
	hitlagScale: number,
	shield: ShieldStats,
	grab: GrabStats,
	dodge: DodgeStats,
	ledge: LedgeStats,
}

return {}
