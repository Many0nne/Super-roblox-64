-- Réglages de la culbute, de la chute allongée, du relevé et du rattrapage (issue #103), communs à tous les personnages. Règles
-- et durées relevées dans la décompilation publique de Super Smash Bros. (Nintendo 64), distances converties
-- (Shared.ReferenceScale) ; aucun code repris. Le seuil qui met à terre est EjectionConfig.KNOCKDOWN_FORCE. Durées
-- en ticks de simulation (1/60 s), distances en studs, angles en degrés. Voir docs/combat.md, « Mis à terre ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)

-- Distances des roulades : données par leurs animations, elles suivent la taille du modèle. 1 050 et 1 200 unités : 13,7 et 15,6 studs
local DOWN_ROLL = ReferenceScale.animated(1050)
local TECH_ROLL = ReferenceScale.animated(1200)

local DownConfig = {
	-- Sorte de situation, annoncée par le client et écrite sur le modèle : il culbute ; il s'écrase (puis reste allongé) ; il
	-- se relève, roule devant ou derrière lui, attaque ; il se rattrape, sur place ou en roulant ; il n'est plus au sol
	Kinds = table.freeze({
		Tumble = "Tumble",
		Crash = "Crash",
		Stand = "Stand",
		RollForward = "RollForward",
		RollBack = "RollBack",
		Attack = "Attack",
		Tech = "Tech",
		TechForward = "TechForward",
		TechBack = "TechBack",
		Free = "Free",
		-- Bouclier cassé (issue #146) : projeté en l'air, écrasé, relevé. Sans contrôle, intangible d'un bout à l'autre ; jamais annoncé
		-- par le client, c'est le serveur qui en tient le déroulé
		BreakFly = "BreakFly",
		BreakCrash = "BreakCrash",
		BreakStand = "BreakStand",
	}),

	-- Bouclier pressé moins de ce nombre de ticks avant le sol : il se rattrape
	TECH_TICKS = 20,
	-- Écrasement, puis allongé au plus ce temps avant de se relever seul
	CRASH_TICKS = 26,
	LIE_MAX_TICKS = 180,
	-- Dégâts reçus pendant l'écrasement et allongé, multipliés
	DAMAGE_SCALE = 0.5,
	-- Attaque ou spécial pressé pendant l'écrasement : l'attaque de relevé reste demandée ce temps
	ATTACK_BUFFER_TICKS = 60,
	-- Se relever : un saut (ou bas sur une plateforme traversable) peut l'écourter passé ce tick
	STAND_CANCEL_TICK = 22,

	-- Durée, ticks intangibles depuis le début, et déplacement (distance, premier et dernier tick) de chaque façon d'en sortir.
	-- L'attaque de relevé dure ce que dit le kit (emplacement `GetUpAttack`)
	ACTIONS = table.freeze({
		Stand = { ticks = 30, intangible = 22 },
		RollForward = { ticks = 36, intangible = 20, distance = DOWN_ROLL, from = 1, to = 25 },
		RollBack = { ticks = 36, intangible = 20, distance = DOWN_ROLL, from = 1, to = 28 },
		Attack = { ticks = 49, intangible = 24 },
		Tech = { ticks = 26, intangible = 24 },
		TechForward = { ticks = 40, intangible = 20, distance = TECH_ROLL, from = 7, to = 30 },
		TechBack = { ticks = 40, intangible = 20, distance = TECH_ROLL, from = 7, to = 30 },
		-- Le vol dure ce que dure la chute
		BreakFly = { ticks = math.huge, intangible = math.huge },
		BreakCrash = { ticks = 26, intangible = math.huge },
		BreakStand = { ticks = 30, intangible = math.huge },
	}),

	-- Rotation d'un corps qui culbute, comptée depuis l'impact : angle atteint au tick `at`, puis un tour en `turn` ticks. Elle
	-- décide s'il tombe sur le ventre ou sur le dos ; les gestes la suivent (choix, pas une valeur relevée)
	ROTATION = { at = 16, angle = 76, turn = 44 },
	-- Derniers ticks avant le sol pendant lesquels le corps se met à plat
	SETTLE_TICKS = 10,
	-- Envoyé vers le haut, il vrille debout pendant l'étourdissement, puis bascule dans la culbute commune en ce nombre de ticks
	TOPPLE_TICKS = 15,

	-- Ce dont le corps d'un autre joueur, interpolé par le moteur, peut passer sous le bloc où il atterrit (studs ; relevé : 2,1)
	SINK_MAX = 3,

	-- Validation du serveur : hauteur (studs) au-dessus d'un bloc sous laquelle un corps vu par le serveur a pu toucher le sol, à
	-- cette distance de côté près. Il le voit en retard : plus loin, l'annonce attend que le corps y arrive
	GROUND_TOLERANCE = 8,
	SIDE_TOLERANCE = 4,
	-- Distance (studs) au bord en deçà de laquelle un corps écrasé a pu en glisser. Il le voit en retard : plus
	-- loin, l'annonce attend que le corps y arrive
	EDGE_TOLERANCE = 12,
	-- Annonces d'un même combattant gardées en attente au plus, marge (ticks) laissée à un allongé pour annoncer son relevé, et
	-- temps (ticks) après la fin d'un relevé où son annonce est effacée du modèle (son geste se montre en retard ailleurs)
	QUEUE_MAX = 4,
	LIE_MARGIN_TICKS = 60,
	CLEAR_TICKS = 60,

	-- Attribut du modèle, écrit par le serveur pour les autres clients : « numéro:sorte:ventre » (ventre : 1 sur le ventre, 0 sur
	-- le dos), vide sinon
	ATTRIBUTE = "CombatDown",
}

return DownConfig
