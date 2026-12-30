-- Réglages du combat communs à tous les personnages (les coups propres à chacun sont dans Shared.Characters).
-- Durées en ticks de simulation (1/60 s) sauf mention contraire, vitesses en studs/s. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DefenseConfig = require(ReplicatedStorage.Shared.DefenseConfig)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)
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
	-- Attaque aérienne : bas pressé pendant ses derniers ticks lance la chute rapide dès qu'elle finit, plus tôt il ne compte pas
	-- (dans la référence, l'appui vaut 4 images)
	FAST_FALL_BUFFER_TICKS = 3,

	-- Smash (issue #28) : une impulsion de direction (touche fraîchement pressée, stick donné d'un coup, stick
	-- droit) et l'attaque dans la même courte fenêtre donnent le smash de cette direction au sol ; sinon c'est un
	-- tilt. Décision de l'utilisateur du 2026-12-06 : pas de bouton d'attaque forte dédié. Impulsion puis attaque :
	-- jusqu'à SMASH_INPUT_WINDOW_TICKS ticks d'écart (impulsion comprise) ; attaque puis impulsion : jusqu'à
	-- SMASH_LATE_TICKS ticks, tant que le Direct qu'elle a lancé n'a rien touché. C'est cette fenêtre qu'on
	-- élargit si les smashes sont ratés, qu'on resserre s'ils sortent par accident en se mettant à courir.
	SMASH_INPUT_WINDOW_TICKS = 4,
	SMASH_LATE_TICKS = 2,
	-- Charge d'un smash, tenue par l'attaque : pleine en 60 ticks (1 s), dégâts × 1,4 au bout (linéaire entre les
	-- deux), et le coup part tout seul quand elle est pleine. Valeurs du genre, validées par l'utilisateur le
	-- 2026-12-06. Le facteur ne touche que les dégâts : l'éjection en découle (Shared.Combat.Ejection).
	SMASH_CHARGE_MAX_TICKS = 60,
	SMASH_CHARGE_MAX_DAMAGE_SCALE = 1.4,

	-- Poids auquel l'éjection de la référence s'applique telle quelle ; ses autres valeurs sont dans Shared.EjectionConfig
	WEIGHT_REFERENCE = 100,
	-- Attaques qui se croisent (issue #97), valeurs de la référence (Shared.ReferenceScale) : une attaque est annulée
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
		reboundSpeedPerTick = ReferenceScale.speed(2),
		windowTolerance = 3,
		rangeTolerance = 0.5,
		-- Départ arrivé après un coup déjà reçu (issue #135) : retard (ticks) mis au plus sur le compte d'une connexion plus lente que
		-- celle de l'adversaire, d'après leurs pings
		lateCredit = 6,
		-- Il doit avoir appuyé avant d'être touché, à ce nombre de ticks près (irrégularité du réseau) : sinon le coup reste acquis
		lateTolerance = 1,
		-- Vol (ticks) que le client de la cible annule encore quand le serveur reprend le coup : la reprise a pu voyager plus
		-- lentement que l'éjection
		undoFlightTicks = 6,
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
	-- direction : 168 unités stick à fond, 1,95 stud. Retenu le 2026-12-30 pour la fidélité au moteur de la référence ; ressenti
	-- non confirmé par l'utilisateur
	PAUSE = {
		base = 5,
		perDamage = 1 / 3,
		nudgeDistance = ReferenceScale.length(168),
	},

	-- Réglages globaux en place ; les préréglages de debug (Shared.CombatPresets) peuvent en proposer des variantes.
	-- Arrêt sur image × 1 : la durée de la référence (PAUSE). Bouclier : réglages de Shared.ShieldConfig. Prises et esquives :
	-- réglages de Shared.DefenseConfig. Accroche au rebord : réglages de Shared.LedgeConfig. Spéciaux : facteurs de
	-- Shared.SpecialConfig
	TUNING = {
		hitlagScale = 1,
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
	-- Coup multiple : jusqu'à cette marge (studs), un coup refusé a pu toucher à l'écran de son auteur, qui s'est figé ; le serveur compte
	-- alors sa pause
	REFUSED_RANGE_TOLERANCE = 16,
	-- Un coup qui avance vite laisse le corps vu par le serveur loin derrière (8 à 11 studs pendant une Ruée, mesuré en Studio sans
	-- latence ajoutée) : il ajoute la part de l'avance qu'il n'a pas encore vue (HitValidation.unseenAdvance). Retard (ticks) au-delà
	-- duquel elle ne s'explique plus, et déplacement (studs) sous lequel il est tenu pour immobile
	MOTION_LAG_TICKS = 18,
	MOTION_SEEN_MIN = 0.5,
	-- Vitesse d'un corps vue par le serveur : mesurée sur ce nombre de ticks, il reçoit les places par paliers de 3 à 6 ticks
	SEEN_SPEED_TICKS = 5,
	-- Ticks en arrière auxquels un attaquant a pu voir la boîte de sa cible : il la voit en retard, puis son annonce voyage
	SEEN_PAST_TICKS = { 4, 8, 12 },
	-- Hauteur (studs) au-dessus du sol à partir de laquelle un client montre un autre combattant en l'air
	AIRBORNE_HEIGHT = 0.25,
	START_TOLERANCE_TICKS = 6,
	-- Charge d'un smash : le serveur la mesure lui-même (de "start" à "charge") et retient la plus petite de la
	-- charge annoncée et de la sienne augmentée de cette marge (ticks), pour absorber l'irrégularité du réseau
	CHARGE_TOLERANCE_TICKS = 6,

	-- Attributs du modèle d'un combattant, écrits par le serveur (répliqués) : personnage joué (clé de
	-- Shared.Characters), coup en cours ("numéro:emplacement", vide sinon ; "numéro:emplacement:Charge" pendant la
	-- charge d'un smash, réécrit sans suffixe quand le coup part ; "numéro:emplacement:Riposte:ticks" quand un contre a
	-- pris, avec son arrêt sur image) et étourdissement en cours ("numéro:ticks:regard", Shared.Combat.StruckLook), pour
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
	-- Ce que le serveur annonce d'un autre combattant devance le corps que le réseau livre. Étourdissement fini, ticks laissés à son départ
	-- (son geste reste sur l'impact d'ici là, donc peu) et à son demi-tour (rien ne se voit attendre : à 390 ms de ping, il arrive 0,6 s
	-- après l'annonce)
	BODY_LATE_TICKS = 12,
	TURN_LATE_TICKS = 30,
	-- Ce qui prouve que le corps livré est celui d'après le coup : part du regard (1 : tout à fait de profil), et vitesse (studs/s) dos
	-- à ce regard
	TURNED_LOOK = 0.99,
	PUSHED_SPEED = 1,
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
	-- Attribut du dossier, absent hors entraînement : vrai, personne ne perd de vie et la partie ne finit pas (issue #145)
	TRAINING_ATTRIBUTE = "Training",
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
