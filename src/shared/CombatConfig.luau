-- Réglages du combat communs à tous les personnages (les coups propres à chacun sont dans Shared.Characters).
-- Durées en ticks de simulation (1/60 s) sauf mention contraire, vitesses en studs/s. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DefenseConfig = require(ReplicatedStorage.Shared.DefenseConfig)
local EjectionConfig = require(ReplicatedStorage.Shared.EjectionConfig)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local SpecialConfig = require(ReplicatedStorage.Shared.SpecialConfig)

local CombatConfig = {
	-- Partie : vies par combattant, invulnérabilité à la réapparition (secondes), délai avant la partie suivante
	-- (secondes), plafond du pourcentage
	LIVES = 3,
	RESPAWN_INVULNERABILITY = 2,
	MATCH_RESTART_DELAY = 5,
	MAX_PERCENT = 999,

	-- Un appui sur attaque reste valable ce nombre de ticks : fait en fin de récupération, d'étourdissement ou
	-- pendant la préparation d'un saut, le coup part dès que possible
	ATTACK_BUFFER_TICKS = 6,

	-- Atterrir pendant qu'un coup aérien touche coûte sa récupération, sauf si le bouclier a été pressé au plus ce
	-- nombre de ticks avant le sol (0 : au même tick). Valeur de Super Smash Bros. (Nintendo 64), choix de
	-- l'utilisateur du 2026-12-30 (issue #96)
	SMOOTH_LANDING_TICKS = 10,

	-- Smash (issue #28) : une impulsion de direction (touche fraîchement pressée, stick donné d'un coup, stick
	-- droit) et l'attaque dans la même courte fenêtre donnent le smash de cette direction au sol ; sinon c'est un
	-- tilt. Décision de l'utilisateur du 2026-12-06 : pas de bouton d'attaque forte dédié. Impulsion puis attaque :
	-- jusqu'à SMASH_INPUT_WINDOW_TICKS ticks d'écart (impulsion comprise) ; attaque puis impulsion : jusqu'à
	-- SMASH_LATE_TICKS ticks, tant que le Direct qu'elle a lancé est encore en préparation. C'est cette fenêtre qu'on
	-- élargit si les smashes sont ratés, qu'on resserre s'ils sortent par accident en se mettant à courir.
	SMASH_INPUT_WINDOW_TICKS = 4,
	SMASH_LATE_TICKS = 2,
	-- Charge d'un smash, tenue par l'attaque : pleine en 60 ticks (1 s), dégâts × 1,4 au bout (linéaire entre les
	-- deux), et le coup part tout seul quand elle est pleine. Valeurs du genre, validées par l'utilisateur le
	-- 2026-12-06. Le facteur ne touche que les dégâts : l'éjection en découle par la formule (Shared.Combat.Knockback).
	SMASH_CHARGE_MAX_TICKS = 60,
	SMASH_CHARGE_MAX_DAMAGE_SCALE = 1.4,

	-- Éjection. La vitesse vaut
	--   (base + KNOCKBACK_DAMAGE_SPEED × dégâts
	--     + croissance × pourcentage × (1 + KNOCKBACK_DAMAGE_GROWTH × dégâts) / 100)
	--   × facteur de poids × knockbackScale
	-- avec `pourcentage` celui de la cible après le coup et facteur de poids = (WEIGHT_REFERENCE / poids) ^
	-- WEIGHT_EXPONENT (1 au poids de référence).
	WEIGHT_REFERENCE = 100,
	WEIGHT_EXPONENT = 0.6,
	-- Terme en dégâts du coup (issue #36), comme dans le genre : un coup plus fort éjecte plus vite à pourcentage
	-- égal (studs/s par point de dégâts), et d'autant plus que la cible est abîmée (croissance majorée de 0,8 % par
	-- point de dégâts). C'est ce qui fait sentir la charge d'un smash, qui ne multiplie que les dégâts. Les deux
	-- valeurs sont réglées pour qu'une charge pleine fasse sortir ~20 points plus tôt chacun des trois smashes
	-- (objectif de l'utilisateur du 2026-12-07) ; base et croissance des coups ont été recalculées pour que, sans
	-- charge, l'éjection reste celle d'avant. Changer ces valeurs demande de re-régler tous les kits.
	KNOCKBACK_DAMAGE_SPEED = 0.75,
	KNOCKBACK_DAMAGE_GROWTH = 0.008,
	-- Étourdissement : une base, plus une part proportionnelle à la vitesse d'éjection
	HITSTUN_BASE_TICKS = 8,
	HITSTUN_TICKS_PER_SPEED = 0.42,
	-- Vitesse d'éjection (studs/s, au départ) à partir de laquelle un coup envoie en l'air et met à terre, et se montre comme un
	-- gros coup (issue #103) : quatrième niveau de la référence, 60 unités par image, converti (docs/movement.md)
	KNOCKDOWN_SPEED = 46.9,
	-- Vol pendant l'étourdissement : part de la gravité du personnage, frottement horizontal (studs/s²), influence de
	-- la direction tenue (studs/s² ajoutés au frottement quand on tient contre l'élan) et vitesse de dérive (studs/s)
	-- que la direction tenue peut donner à un combattant éjecté à la verticale
	-- 0,799 × 112,6 = 90 studs/s² : la gravité de vol d'avant le réglage du 2026-12-29, les éjections n'ont pas changé
	TUMBLE_GRAVITY_SCALE = 0.799,
	-- Vitesse de chute maximale pendant l'étourdissement : au-dessus de celle du personnage, sinon un coup vers le
	-- bas n'enverrait pas plus vite qu'une chute ordinaire
	TUMBLE_MAX_FALL_SPEED = 110,
	-- Contrôle repris en tombant plus vite que sa chute maximale (éjection vers le bas, issue #24) : l'excès se perd
	-- à ce rythme (studs/s²) au lieu d'être coupé en un tick
	FALL_EXCESS_DECAY = 180,
	TUMBLE_DRAG = 40,
	TUMBLE_CONTROL = 14,
	TUMBLE_DRIFT_SPEED = 8,
	-- Sol touché étourdi par un coup trop faible pour mettre à terre : au-dessus de cette vitesse de chute on rebondit (part de la vitesse
	-- verticale rendue, part de la vitesse horizontale gardée), en dessous on se pose et on finit l'étourdissement au sol
	BOUNCE_MIN_SPEED = 30,
	BOUNCE_RESTITUTION = 0.55,
	BOUNCE_FRICTION = 0.8,
	-- Attaques qui se croisent (issue #97), valeurs de la référence converties (docs/movement.md) : une attaque est annulée
	-- si ses dégâts moins `threshold` sont sous ceux de l'autre. Son auteur se fige hitlagBase + hitlagPerDamage × dégâts
	-- ticks (partie entière), puis recule pendant reboundBase + reboundPerDamage × dégâts ticks (arrondi au-dessus), parti à
	-- reboundSpeedPerTick studs/s par tick de cette durée. Serveur : une attaque est active, l'autre à windowTolerance ticks
	-- près, et leurs zones se touchent à rangeTolerance studs près ; bien plus serré que pour un coup porté, sinon un Direct
	-- croiserait pendant 27 ticks
	CLASH = {
		threshold = 10,
		hitlagBase = 5,
		hitlagPerDamage = 1 / 3,
		reboundBase = 4,
		reboundPerDamage = 1.62,
		reboundSpeedPerTick = 1.564,
		windowTolerance = 3,
		rangeTolerance = 0.5,
		-- Ticks cherchés au plus par image du serveur quand elle dure
		maxStepsPerFrame = 12,
		-- Âge (ticks) de l'objet qu'un client retire, comparé à celui que le serveur annule : un peu moins (irrégularité du
		-- réseau) ou un aller-retour de plus chez son lanceur. L'intervalle ne dépasse pas les 36 ticks entre deux fusées, pour ne
		-- jamais retirer la suivante
		objectAgeBehind = 6,
		objectAgeAhead = 30,
	},

	-- Usure des coups (issue #104), valeurs de Super Smash Bros. (Nintendo 64) : facteur des dégâts selon le rang où l'on
	-- retrouve le même coup parmi les derniers portés (le plus récent d'abord), et nombre de coups retenus. Un de plus que de
	-- rangs : le coup en cours, déjà entré dans la file, n'en prend pas
	STALING = {
		factors = { 0.75, 0.82, 0.89, 0.96 },
		length = 5,
	},

	-- Pause à l'impact (issue #105), règle de Super Smash Bros. (Nintendo 64) : l'attaquant et la cible se figent base + perDamage ×
	-- dégâts infligés (ticks, partie entière). Pendant la sienne, la cible se décale de nudgeDistance studs par coup sec de
	-- direction : 168 unités stick à fond, à l'échelle de 399 unités pour 5,2 studs (à revoir avec les autres, issue #113). Retenu
	-- le 2026-12-30 pour la fidélité au moteur de la référence ; ressenti non confirmé par l'utilisateur
	PAUSE = {
		base = 5,
		perDamage = 1 / 3,
		nudgeDistance = 2.19,
	},

	-- Coup vers le bas reçu au sol : la cible repart vers le haut avec cette part de la vitesse verticale
	GROUND_REFLECT = 0.7,

	-- Réglages globaux en place ; les préréglages de debug (Shared.CombatPresets) peuvent en proposer des variantes.
	-- Force d'éjection × 0,8 : choix de l'utilisateur du 2026-12-06, pour que les vies durent tant que le retour
	-- vers le stage est court (pas encore d'accroche au rebord)
	-- Arrêt sur image × 1 : la durée de la référence (PAUSE). Bouclier : réglages de Shared.ShieldConfig. Prises et esquives :
	-- réglages de Shared.DefenseConfig. Accroche au rebord : réglages de Shared.LedgeConfig. Spéciaux : facteurs de
	-- Shared.SpecialConfig
	TUNING = {
		knockbackScale = 0.8,
		hitlagScale = 1,
		ejection = EjectionConfig.Rules.Current,
		shield = ShieldConfig.STATS,
		grab = DefenseConfig.GRAB,
		dodge = DefenseConfig.DODGE,
		ledge = LedgeConfig.LEDGE,
		special = SpecialConfig.SPECIAL,
	},

	-- Spéciaux (issue #29) : un appui sur la touche spéciale reste valable ce nombre de ticks, comme l'attaque ; haut
	-- ou bas pressé au plus SPECIAL_LATE_TICKS ticks après la touche change le spécial neutre lancé en spécial haut ou
	-- bas (au clavier, haut est aussi le saut : les deux touches pressées presque ensemble, dans les deux ordres)
	SPECIAL_BUFFER_TICKS = 6,
	SPECIAL_LATE_TICKS = 2,

	-- Réseau. RemoteEvent de ReplicatedStorage : le client annonce "start" (coup, regard), "charge" (fin de la
	-- charge d'un smash, ticks chargés), "end" (coup interrompu, récupération d'atterrissage due), "recovered" (le bord a écourté cette récupération), "hit" (cible, zone), "shield" (bouclier levé,
	-- baissé ou cassé), "grab" (cible attrapée, zone), "pummel" (petit coup du maintien), "mash" (appui de
	-- matraquage du combattant tenu) et "airdodge" (esquive aérienne, direction) ; le serveur envoie "launch"
	-- (éjection à appliquer) ou "block" (coup bloqué) au client de la cible, "hold" (saisie confirmée, durée du
	-- maintien) ou "grabRefused" (saisie refusée) au teneur, "held" (tenu : position, regard, durée) à la cible, et
	-- "release" (prise finie sans projection : poussée, ticks sans contrôle) aux deux. Rebord (issue #22) : le client
	-- annonce "ledge" (accroche, puis la façon dont il le quitte, avec le bloc et le côté), le serveur envoie
	-- "ledgeRefused" à celui qui s'est accroché à un rebord déjà tenu (les deux annonces s'étant croisées). Spéciaux
	-- (issue #29) : le client annonce "explode" (l'un de ses objets explose : emplacement du coup, âge de l'objet,
	-- combattants touchés)
	REMOTE = "Combat",
	ACTION_START = "start",
	ACTION_CHARGE = "charge",
	ACTION_END = "end",
	ACTION_RECOVERED = "recovered",
	ACTION_HIT = "hit",
	ACTION_SHIELD = "shield",
	ACTION_GRAB = "grab",
	ACTION_PUMMEL = "pummel",
	ACTION_MASH = "mash",
	ACTION_AIR_DODGE = "airdodge",
	ACTION_LAUNCH = "launch",
	-- Issue #105 : le serveur envoie "pause" à l'attaquant pour chaque coup porté (numéro donné par le
	-- client avec "hit", ticks) : lui seul connaît l'usure, la charge retenue et la moitié encaissée à terre
	ACTION_PAUSE = "pause",
	ACTION_BLOCK = "block",
	ACTION_HOLD = "hold",
	ACTION_GRAB_REFUSED = "grabRefused",
	ACTION_HELD = "held",
	ACTION_RELEASE = "release",
	ACTION_LEDGE = "ledge",
	ACTION_LEDGE_REFUSED = "ledgeRefused",
	-- Au sol (issue #103) : le client annonce "down" (sorte de DownConfig.Kinds, vrai sur le ventre) quand il s'écrase, se rattrape,
	-- se relève, roule, attaque, ou quitte sa culbute ou le sol autrement
	ACTION_DOWN = "down",
	ACTION_EXPLODE = "explode",
	-- Chute impuissante (issue #48) : le client annonce "helpless" (vrai à l'entrée, faux à la sortie : sol), le serveur
	-- l'écrit dans l'attribut HELPLESS_ATTRIBUTE du modèle (booléen) et l'efface au rebord, sur un coup reçu, à la mort
	-- et à la réapparition ; les autres clients en jouent la pose
	ACTION_HELPLESS = "helpless",
	-- Contre (issue #75) : le serveur envoie "counter" au combattant dont le contre a encaissé un coup (emplacement, regard,
	-- dégâts à rendre, arrêt sur image). Le client n'annonce rien : c'est le serveur qui juge et qui lance la riposte
	ACTION_COUNTER = "counter",
	HELPLESS_ATTRIBUTE = "CombatHelpless",
	-- Attaques qui se croisent (issue #97) : le serveur envoie "rebound" à celui dont l'attaque est annulée (modèle de
	-- l'adversaire ou nil, pause, ticks de recul, vitesse, coup annulé ; 0 tick : la pause seule) et l'écrit sur son modèle
	-- (« numéro:pause:ticks ») ; "objectCancelled" au lanceur dont l'objet est annulé (emplacement, âge en ticks)
	ACTION_REBOUND = "rebound",
	ACTION_OBJECT_CANCELLED = "objectCancelled",
	REBOUND_ATTRIBUTE = "CombatRebound",
	-- Ce qu'annonce "shield"
	SHIELD_UP = "up",
	SHIELD_DOWN = "down",
	SHIELD_BREAK = "break",
	-- Validation du serveur : avance ou retard toléré (ticks) entre son horloge et la fenêtre active du coup, marge
	-- (studs) ajoutée aux zones pour juger la portée, et avance tolérée (ticks) pour enchaîner un coup sur le précédent
	WINDOW_TOLERANCE_TICKS = 12,
	RANGE_TOLERANCE = 8,
	START_TOLERANCE_TICKS = 6,
	-- Charge d'un smash : le serveur la mesure lui-même (de "start" à "charge") et retient la plus petite de la
	-- charge annoncée et de la sienne augmentée de cette marge (ticks), pour absorber l'irrégularité du réseau
	CHARGE_TOLERANCE_TICKS = 6,

	-- Attributs du modèle d'un combattant, écrits par le serveur (répliqués) : personnage joué (clé de
	-- Shared.Characters), coup en cours ("numéro:emplacement", vide sinon ; "numéro:emplacement:Charge" pendant la
	-- charge d'un smash, réécrit sans suffixe quand le coup part ; "numéro:emplacement:Riposte:ticks" quand un contre a
	-- pris, avec son arrêt sur image) et étourdissement en cours ("numéro:ticks"), pour
	-- que chaque client joue les poses des autres combattants
	CHARACTER_ATTRIBUTE = "CharacterId",
	-- Écrit par le serveur aussi : identifiant du combattant, nom de son entrée dans l'état de la partie
	COMBATANT_ATTRIBUTE = "CombatantId",
	MOVE_ATTRIBUTE = "CombatMove",
	MOVE_CHARGE_SUFFIX = "Charge",
	STUN_ATTRIBUTE = "CombatStun",
	-- Arrêt sur image d'un coup porté ou reçu, vu par le serveur (« numéro:ticks ») : les autres clients figent aussi le
	-- dessin d'un personnage dessiné (Shared.Drawn.Remote)
	FREEZE_ATTRIBUTE = "CombatFreeze",
	-- Récupération due par un coup que l'atterrissage vient d'interrompre (« numéro:ticks »), écrite avant la fin du
	-- coup ; un atterrissage ordinaire n'écrit rien, une récupération écourtée au bord écrit 0. Les autres clients ne peuvent pas la deviner : elle dépend du tick
	-- exact et de l'appui sur le bouclier (issue #96)
	LANDING_ATTRIBUTE = "CombatLanding",
	-- Cette annonce devance le corps affiché : sa récupération se montre à partir du sol, attendu au plus ce nombre de ticks
	LANDING_WAIT_TICKS = 15,
	-- Nom du ForceField posé sur un combattant invulnérable (réapparition)
	SPAWN_SHIELD_NAME = "SpawnShield",

	-- État de la partie : dossier de ReplicatedStorage tenu par le serveur, une entrée par combattant
	MATCH_FOLDER = "MatchState",
	-- Attributs du dossier : phase ("Playing" ou "Ended"), nom du vainqueur (vide : aucun), heure serveur
	-- (Workspace:GetServerTimeNow) de la prochaine partie
	PHASE_ATTRIBUTE = "Phase",
	PHASE_PLAYING = "Playing",
	PHASE_ENDED = "Ended",
	WINNER_ATTRIBUTE = "Winner",
	RESTART_AT_ATTRIBUTE = "RestartAt",
	-- Identifiant de combattant d'un joueur, et nom de son entrée : ce préfixe suivi de son UserId
	PLAYER_ID_PREFIX = "Player",
	-- Attributs d'une entrée : nom affiché, pourcentage, vies restantes, couleur du combattant (Color3), ordre d'arrivée
	NAME_ATTRIBUTE = "DisplayName",
	PERCENT_ATTRIBUTE = "Percent",
	LIVES_ATTRIBUTE = "Lives",
	COLOR_ATTRIBUTE = "Color",
	ORDER_ATTRIBUTE = "Order",

	-- Articulations du rig R15 qu'une pose peut tourner
	JOINTS = {
		"Root",
		"Waist",
		"Neck",
		"LeftShoulder",
		"LeftElbow",
		"LeftWrist",
		"RightShoulder",
		"RightElbow",
		"RightWrist",
		"LeftHip",
		"LeftKnee",
		"LeftAnkle",
		"RightHip",
		"RightKnee",
		"RightAnkle",
	},
}

return CombatConfig
