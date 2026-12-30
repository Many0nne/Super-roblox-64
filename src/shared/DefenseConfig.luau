-- Réglages des prises et des esquives communs à tous les personnages (issue #30). Ce qui est propre à un personnage
-- (zone et temps de la saisie, petit coup du maintien, projections, roulade) est dans son kit
-- (Characters.<id>.Moves) ; ici, les règles du moteur, et des facteurs (à 1) qui modulent les valeurs du kit le temps
-- d'une comparaison en jeu. Référence de genre : Super Smash Bros, Ultimate pour le moderne ; on en reprend les
-- comportements et les ordres de grandeur, jamais les valeurs d'un personnage.
-- Durées en ticks de simulation (1/60 s), distances en studs, vitesses en studs/s. Voir docs/combat.md, « Prises »
-- et « Esquives ».
local DefenseConfig = {
	-- Réglages retenus (Types.GrabStats), choix de l'utilisateur du 2026-12-07 sur préréglages comparés en jeu :
	-- préréglage A, sauf le maintien, pris au préréglage B (celui de la référence est plus long à bas pourcentage)
	GRAB = {
		-- Portée de la zone de saisie du kit, telle quelle
		rangeScale = 1,
		-- Maintien : 1,5 s à 0 %, 4,5 s à 100 %, au plus 7 s
		holdBase = 90,
		holdPerPercent = 1.8,
		holdMax = 420,
		-- Matraquage : chaque appui compté retire 6 ticks, au plus un appui compté tous les 4 ticks (15 par seconde)
		mashTicks = 6,
		mashInterval = 4,
		-- Projections telles que dans le kit
		throwScale = 1,
		-- Libération : les deux combattants s'écartent à 14 studs/s et restent 14 ticks sans contrôle
		releaseSpeed = 14,
		releaseLag = 14,
	},

	-- Réglages retenus (Types.DodgeStats) : préréglage A des esquives, choix de l'utilisateur du 2026-12-07. Esquive
	-- aérienne façon Ultimate, même date : pas de chute impuissante, une par passage en l'air, fin plus longue
	-- dirigée que sur place, trajectoire maîtrisée (élan et dérive conservés, pas d'arrêt sec)
	DODGE = {
		-- Fenêtre intangible de la roulade telle que dans le kit
		rollIntangibleScale = 1,
		-- Esquive aérienne : intangible du 4e au 27e tick ; sur place 42 ticks en tout (0,7 s), dirigée 66 (1,1 s),
		-- sans pouvoir agir jusqu'au bout (la dérive reste), puis la main revient ; dirigée, 7 studs parcourus en
		-- 12 ticks (35 studs/s) dans la direction tenue, puis 35 % de cette vitesse gardée (12 studs/s, sous la
		-- vitesse en l'air de 19 : la dérive prend le relais sans à-coup) ; 10 ticks de récupération si elle touche
		-- le sol
		airStartup = 3,
		airIntangible = 24,
		airDuration = 42,
		airDirectedDuration = 66,
		airDistance = 7,
		airTravel = 12,
		airCarry = 0.35,
		airLandingLag = 10,
	},

	-- Saisie : images que met le teneur à tirer sa cible à lui, celle où il l'attrape comprise ; il projette ou frappe ensuite (8e image de
	-- la saisie, comme dans la référence)
	PULL_TICKS = 2,
	-- Le teneur attend la confirmation du serveur au plus ce nombre de ticks, puis lâche (saisie ratée)
	HOLD_CONFIRM_TICKS = 30,
	-- Au-delà de la durée de maintien donnée par le serveur, teneur et cible se libèrent d'eux-mêmes après ce nombre
	-- de ticks : c'est le serveur qui libère, cette marge évite seulement de rester bloqué si son message se perd
	HOLD_SAFETY_TICKS = 60,
	-- Ce que la cible attend en plus : la plus longue projection avant qu'elle parte (46 images), et les pauses des tiers que son corps frappe
	HELD_THROW_TICKS = 80,
	-- Roulade : bouclier pressé au plus à ce tick d'un départ de course lancé de l'arrêt, il roule devant lui
	DASH_ROLL_TICKS = 3,
	-- Esquive aérienne : direction du stick sous laquelle un axe compte pour nul
	AIR_DODGE_DEADZONE = 0.3,

	-- Validation du serveur : marge de portée (studs) et avance ou retard (ticks) tolérés pour une saisie, plus
	-- serrés que pour un coup (une saisie abusive coûte plus cher : maintien, puis projection) ; appuis de
	-- matraquage comptés d'avance sur la cadence permise (irrégularité du réseau) ; avance tolérée (ticks) sur
	-- l'écart entre deux petits coups du maintien
	GRAB_RANGE_TOLERANCE = 3,
	GRAB_WINDOW_TOLERANCE_TICKS = 8,
	MASH_BURST = 2,
	PUMMEL_TOLERANCE_TICKS = 3,

	-- Attribut du modèle d'un combattant, écrit par le serveur pour les autres clients : "numéro:Hold" (il tient
	-- quelqu'un), "numéro:Held" (il est tenu), vide sinon
	GRAB_ATTRIBUTE = "CombatGrab",
	KIND_HOLD = "Hold",
	KIND_HELD = "Held",
	-- Ce qu'écrit le serveur dans l'attribut du coup en cours (CombatConfig.MOVE_ATTRIBUTE) pour un petit coup du
	-- maintien et pour une esquive aérienne (sur place ou dirigée), qui ne sont pas des emplacements du kit
	PUMMEL_MOVE = "Pummel",
	AIR_DODGE_MOVE = "AirDodge",
	AIR_DODGE_DIRECTED_MOVE = "AirDodgeDirected",
}

return DefenseConfig
