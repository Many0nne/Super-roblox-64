-- Réglages de l'accroche au rebord, communs à tous les personnages (issue #22). Ce qui est propre à un personnage
-- (le coup de l'attaque de remontée) est dans son kit (Characters.<id>.Moves, emplacement `LedgeAttack`). Référence
-- de genre : Super Smash Bros Ultimate ; on en reprend les comportements et les ordres de grandeur, jamais les
-- valeurs. Durées en ticks de simulation (1/60 s), distances en studs, vitesses en studs/s. Voir docs/combat.md,
-- « Accroche au rebord ».
local LedgeConfig = {
	-- Valeurs de ressenti (Types.LedgeStats) en place : préréglage A, « équilibré ». Les préréglages B et C
	-- (Shared.CombatPresets, groupe « ledge ») les font varier le temps que l'utilisateur choisisse.
	LEDGE = {
		-- Détection : pieds à au plus 2,5 studs de la position d'accroche vers l'extérieur, 2,5 au-dessus, 3,5 en
		-- dessous
		reachOut = 2.5,
		reachAbove = 2.5,
		reachBelow = 3.5,
		-- Intangible 1 s à la première accroche, puis 0,67 s, 0,33 s, puis plus du tout tant qu'il n'a pas touché le
		-- sol (ou reçu un coup)
		hangIntangible = 60,
		hangIntangibleStep = 20,
		-- Lâcher forcé après 5 s accroché
		hangMax = 300,
		-- Remontée en 0,5 s, intangible 0,4 s
		climbTicks = 30,
		climbIntangible = 24,
		-- Roulade de remontée : 8 studs vers l'intérieur en 0,77 s, intangible 0,6 s
		rollTicks = 46,
		rollDistance = 8,
		rollIntangible = 36,
		-- Attaque de remontée : 0,33 s de remontée puis le coup du kit, intangible les 24 premiers ticks
		attackClimbTicks = 20,
		attackIntangible = 24,
	},

	-- Position d'accroche : le corps pend contre le côté du bloc, la tête dépasse du dessus de cette hauteur
	-- (mains posées sur le rebord)
	HANG_HEAD_ABOVE = 0.6,
	-- Ticks après l'accroche avant de pouvoir agir (le temps de s'accrocher)
	CATCH_TICKS = 6,
	-- Ticks pendant lesquels on ne peut pas se raccrocher après avoir lâché (lâcher, saut, lâcher forcé)
	REGRAB_TICKS = 30,
	-- Fin de la remontée (et début de l'attaque) : pieds sur le dessus du bloc, à cette distance du bord
	STAND_INSET = 1.2,
	-- Part de la remontée passée à monter le long du bord (le reste : avancer sur le stage) ; idem pour la roulade
	CLIMB_RISE_SHARE = 0.6,
	ROLL_RISE_SHARE = 0.3,
	-- Saut depuis le rebord : ticks pour se hisser jusqu'au niveau du dessus avant l'impulsion (saut haut du
	-- personnage, saut en l'air gardé), ticks intangibles depuis le début
	JUMP_TICKS = 6,
	JUMP_INTANGIBLE = 12,
	-- Éjecté du rebord par un arrivant (un seul combattant par rebord) : vitesse vers l'extérieur et vers le haut,
	-- ticks sans contrôle, puis ticks de plus avant de pouvoir se raccrocher. Ni intangible ni protégé
	TRUMP_SPEED_OUT = 14,
	TRUMP_SPEED_UP = 12,
	TRUMP_LAG = 30,
	TRUMP_REGRAB_TICKS = 30,

	-- Validation du serveur : écart toléré (studs) entre les pieds vus par le serveur et la position d'accroche
	-- annoncée (réplication), délai toléré (ticks) entre l'annonce d'une attaque de remontée et le départ de son
	-- coup, hauteur (studs) sous laquelle des pieds sont tenus pour posés sur un bloc (remise à zéro du compte
	-- d'accroches)
	GRAB_TOLERANCE = 6,
	ATTACK_TOLERANCE_TICKS = 20,
	GROUND_TOLERANCE = 0.1,

	-- Attribut du modèle d'un combattant, écrit par le serveur pour les autres clients : "numéro:sorte:ticks" (sorte
	-- de LedgeConfig.Kinds, ticks intangibles comptés depuis l'annonce), vide sinon
	ATTRIBUTE = "CombatLedge",
	-- Ce qu'annonce le client (message "ledge") : accroche, puis la façon dont il quitte le rebord
	Kinds = table.freeze({
		Hang = "Hang",
		Climb = "Climb",
		Roll = "Roll",
		Attack = "Attack",
		Jump = "Jump",
		Drop = "Drop",
	}),
}

return LedgeConfig
