-- Réglages du bouclier, communs à tous les personnages : règles et valeurs de Super Smash Bros. (Nintendo 64), relevées dans sa
-- décompilation publique (issue #146), aucun code repris. Réserve en points, durées en ticks de simulation (1/60 s), vitesses en
-- studs/s, longueurs en studs. Voir docs/combat.md, « Bouclier ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)

local ShieldConfig = {
	-- Réglages en place (Types.ShieldStats)
	STATS = {
		-- Réserve pleine ; un coup bloqué en retire ses dégâts, plus ce qu'il a en plus contre un bouclier
		max = 55,
		-- Tenu, il perd un point tous les tant de ticks (compte repris à chaque levée, suspendu pendant un figement) : 880 ticks en tout
		drainTicks = 16,
		-- Baissé, il en regagne un tous les tant de ticks
		regenTicks = 10,
		-- Figement après un coup bloqué, une fois la pause commune finie : base + part par point de dégâts, arrondi au-dessus
		stunBase = 4,
		stunPerDamage = 1.62,
		-- Recul du défenseur : vitesse de départ par tick de figement, freinée par le sol (le recul des attaques croisées)
		pushPerTick = ReferenceScale.speed(2),
		-- Levé, il ne commence pas à se baisser avant ce nombre de ticks ; relâché tout de suite, la bulle protège quand même jusqu'au
		-- tick `coverTicks`, pendant la baisse
		entryTicks = 3,
		coverTicks = 8,
		-- Baisse : ticks sans action après le relâchement
		dropLag = 11,
		-- Cassé : réserve rendue, vitesse vers le haut
		breakReserve = 30,
		breakSpeed = ReferenceScale.speed(70),
		-- Sonné, une fois relevé : base moins le pourcentage (jamais sous zéro), plus un minimum. Chaque appui en retire mashTicks
		dizzyBase = 400,
		dizzyMin = 90,
		mashTicks = 4,
	},

	-- Bulle : rayon plein, part qui ne dépend pas de la réserve et part qui en dépend, centre devant les pieds et au-dessus d'eux
	BUBBLE = {
		radius = ReferenceScale.animated(260),
		fixed = 0.35,
		scaled = 0.65,
		forward = ReferenceScale.animated(30),
		height = ReferenceScale.animated(195),
	},

	-- Serveur. Réserve vidée en le tenant : ticks laissés au client pour annoncer qu'il l'a lâché ou cassé avant que le serveur ne le
	-- casse lui-même ; écart de réserve (points) au-delà duquel une casse annoncée n'est pas crue pour l'intangibilité
	EMPTY_GRACE_TICKS = 6,
	BREAK_TOLERANCE = 3,
	-- Près des seuils, le doute profite au bouclier : un coup ne le perce que si aucune de ses zones ne touche la bulle agrandie de tant
	PIERCE_MARGIN = 0.1,
	-- Place de l'attaquant annoncée avec son coup : écart cru de part et d'autre de ce que voit le serveur (studs), de côté, en hauteur, et
	-- en hauteur pour un coup au sol
	SEEN_SLACK_X = 2.5,
	SEEN_SLACK_Y = 5,
	SEEN_SLACK_GROUND = 0.5,
	-- Appuis comptés contre l'étourdissement de casse : un tous les tant de ticks en moyenne, et tant d'avance au plus
	MASH_MIN_TICKS = 2,
	MASH_BURST = 6,

	-- Rendu : transparence, couleurs de la réserve pleine et vide
	BUBBLE_TRANSPARENCY = 0.6,
	-- Transparence pendant le figement d'un coup bloqué : la bulle s'éclaire à l'impact
	BUBBLE_HIT_TRANSPARENCY = 0.3,
	BUBBLE_FULL_COLOR = Color3.fromRGB(90, 170, 255),
	BUBBLE_EMPTY_COLOR = Color3.fromRGB(255, 70, 70),
	-- Repère de celui qui est sonné après une casse : boule au-dessus de la tête (studs au-dessus du corps)
	BREAK_MARK_HEIGHT = 1.2,
	BREAK_MARK_SIZE = 0.8,
	BREAK_MARK_COLOR = Color3.fromRGB(255, 220, 60),

	-- Attribut du modèle d'un combattant, écrit par le serveur pour les autres clients : "numéro:up:réserve:figement" (bouclier levé ;
	-- réserve moins la part du prochain point déjà usée ; ticks pendant lesquels elle ne s'use pas), "numéro:break:fin:sonné" (casse :
	-- ticks jusqu'à la fin, et jusqu'au moment où il est relevé, sonné et de nouveau vulnérable), vide sinon
	ATTRIBUTE = "CombatShield",
	KIND_UP = "up",
	KIND_BREAK = "break",
}

return ShieldConfig
