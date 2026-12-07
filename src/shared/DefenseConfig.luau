-- Réglages des prises et des esquives communs à tous les personnages (issue #30). Ce qui est propre à un personnage
-- (zone et temps de la saisie, petit coup du maintien, projections, roulade) est dans son kit
-- (Characters.<id>.Moves) ; ici, les règles du moteur et les facteurs que les préréglages de debug font varier.
-- Durées en ticks de simulation (1/60 s), distances en studs, vitesses en studs/s. Voir docs/combat.md, « Prises »
-- et « Esquives ».
local DefenseConfig = {
	-- Réglages en place (Types.GrabStats) : préréglage A des prises, à comparer en jeu avec B et C
	-- (Shared.CombatPresets) avant d'être retenu
	GRAB = {
		-- Portée de la zone de saisie du kit, telle quelle
		rangeScale = 1,
		-- Maintien : 1 s à 0 %, 3 s à 100 %, au plus 5 s
		holdBase = 60,
		holdPerPercent = 1.2,
		holdMax = 300,
		-- Matraquage : chaque appui compté retire 6 ticks, au plus un appui compté tous les 4 ticks (15 par seconde)
		mashTicks = 6,
		mashInterval = 4,
		-- Projections telles que dans le kit
		throwScale = 1,
		-- Libération : les deux combattants s'écartent à 14 studs/s et restent 14 ticks sans contrôle
		releaseSpeed = 14,
		releaseLag = 14,
	},

	-- Réglages en place (Types.DodgeStats) : préréglage A des esquives
	DODGE = {
		-- Fenêtre intangible de la roulade telle que dans le kit
		rollIntangibleScale = 1,
		-- Esquive aérienne : intangible du 4e au 27e tick, 42 ticks en tout (0,7 s) puis chute impuissante ; 7 studs
		-- parcourus en 12 ticks dans la direction tenue ; 10 ticks de récupération à l'atterrissage
		airStartup = 3,
		airIntangible = 24,
		airDuration = 42,
		airDistance = 7,
		airTravel = 12,
		airLandingLag = 10,
	},

	-- Le teneur attend la confirmation du serveur au plus ce nombre de ticks, puis lâche (saisie ratée)
	HOLD_CONFIRM_TICKS = 30,
	-- Au-delà de la durée de maintien donnée par le serveur, teneur et cible se libèrent d'eux-mêmes après ce nombre
	-- de ticks : c'est le serveur qui libère, cette marge évite seulement de rester bloqué si son message se perd
	HOLD_SAFETY_TICKS = 60,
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
	-- maintien et pour une esquive aérienne, qui ne sont pas des emplacements du kit
	PUMMEL_MOVE = "Pummel",
	AIR_DODGE_MOVE = "AirDodge",
}

return DefenseConfig
