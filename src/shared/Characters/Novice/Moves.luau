-- Kit de coups du premier personnage : attaques au sol (dash attack et smashes chargeables compris) et aériennes,
-- spéciaux (issue #29), roulade, saisie et projections (issue #30), attaque de remontée (issue #22). Valeurs conçues pour ce jeu (corps de 5,2 studs) ; rôles
-- et mesures dans docs/combat.md, `lune run tools/measure-ejection.luau` recalcule les éjections.
-- Coups au sol et aériens, attaques en course, de remontée et de relevé, smashes, saisie et projections : durées, dégâts, zones et avance du
-- corps de la référence (issue #128), ne pas les régler un à un ; zones et avance viennent de Characters.ReferenceMoves.
-- Dégâts alignés sur les ordres de grandeur du genre (issue #36). Éjection (`push`) : celle du coup de même rôle du personnage
-- moyen de la référence, dans ses unités (issue #112) ; coups sans équivalent : docs/combat.md, « Paramètres des coups ».
-- Zones : x vers l'avant et y vers le haut depuis les pieds. Les attaques ont leur animation, calée sur leurs durées
-- (MoveAnimations, même dossier) : changer une durée demande de recaler ses poses clés. Les autres coups ont une pose
-- provisoire : rotations en degrés (x positif lève un membre vers l'avant, négatif vers l'arrière).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DefenseAnimations = require(ReplicatedStorage.Shared.Characters.Novice.DefenseAnimations)
local GroundAnimations = require(ReplicatedStorage.Shared.Characters.Novice.GroundAnimations)
local GrabAnimations = require(ReplicatedStorage.Shared.Characters.Novice.GrabAnimations)
local MoveAnimations = require(ReplicatedStorage.Shared.Characters.Novice.MoveAnimations)
local SpecialAnimations = require(ReplicatedStorage.Shared.Characters.Novice.SpecialAnimations)
local ReferenceMoves = require(ReplicatedStorage.Shared.Characters.ReferenceMoves)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Ce qu'inflige le corps d'une cible aux autres combattants pendant la projection arrière qui la fait tourner
local SWUNG_BODY: Types.Hit = { damage = 10, push = { angle = 361, growth = 80, base = 30 }, shieldDamage = 1 }

local Moves: Types.MoveSet = {
	-- Direct : part à la 2e image, faible, fait à peine glisser. Sert à interrompre ; raté, il laisse 14 images. Un pas court, pied arrière planté.
	GroundNeutral = {
		id = "GroundNeutral",
		label = "Direct",
		air = false,
		startup = 1,
		active = 2,
		recovery = 14,
		hit = { damage = 2, push = { angle = 361, growth = 50, base = 8 } },
		hitboxes = ReferenceMoves.hitboxes("Novice.GroundNeutral"),
		animation = MoveAnimations.GroundNeutral,
	},
	-- Coup d'élan : coup de pied haut, fort, qui part à la 9e image et garde la jambe tendue 7 images. Pied d'appui planté : il touche moins loin
	-- que ses poings.
	TiltForward = {
		id = "TiltForward",
		label = "Coup d'élan",
		air = false,
		startup = 8,
		active = 7,
		recovery = 14,
		hit = { damage = 13, push = { angle = 361, growth = 100, base = 6 } },
		hitboxes = ReferenceMoves.hitboxes("Novice.TiltForward"),
		animation = MoveAnimations.TiltForward,
	},
	-- Montant : anti-aérien, balaie de devant lui au-dessus de la tête puis un peu derrière, envoie à la verticale. Il saute sur place.
	TiltUp = {
		id = "TiltUp",
		label = "Montant",
		air = false,
		startup = 4,
		active = 12,
		recovery = 25,
		hit = { damage = 10, push = { angle = 86, growth = 150, base = 0 } },
		hitboxes = ReferenceMoves.hitboxes("Novice.TiltUp"),
		animation = MoveAnimations.TiltUp,
	},
	-- Balayage : accroupi sur un pied planté, l'autre jambe fauche au ras du sol. La cible décolle bas, vers l'avant.
	TiltDown = {
		id = "TiltDown",
		label = "Balayage",
		air = false,
		startup = 7,
		active = 8,
		recovery = 15,
		hit = { damage = 11, push = { angle = 30, growth = 80, base = 25 } },
		hitboxes = ReferenceMoves.hitboxes("Novice.TiltDown"),
		animation = MoveAnimations.TiltDown,
	},
	-- Ruée : la dash attack, lancée en pleine course. Une glissade basse qui traverse 11,7 studs, plus faible après 4 images. Au bouclier,
	-- elle use un point de plus que ses dégâts.
	DashAttack = {
		id = "DashAttack",
		label = "Ruée",
		air = false,
		startup = 7,
		active = 21,
		recovery = 12,
		motion = ReferenceMoves.motion("Novice.DashAttack"),
		hit = { damage = 12, push = { angle = 361, growth = 100, base = 16 }, shieldDamage = 1 },
		hitboxes = ReferenceMoves.hitboxes("Novice.DashAttack", {
			-- Fin de la fenêtre : le coup touche moins fort
			[2] = { damage = 10, push = { angle = 361, growth = 100, base = 10 }, shieldDamage = 1 },
		}),
		animation = MoveAnimations.DashAttack,
	},
	-- Frappe lourde : le smash avant. Préparation lente, deux grands pas, et les poings s'abattent à 9,3 studs : le coup du Novice qui tue le plus tôt
	-- à l'horizontale.
	SmashForward = {
		id = "SmashForward",
		label = "Frappe lourde",
		air = false,
		chargeable = true,
		startup = 15,
		active = 5,
		recovery = 33,
		hit = { damage = 17, push = { angle = 361, growth = 100, base = 30 } },
		hitboxes = ReferenceMoves.hitboxes("Novice.SmashForward"),
		animation = MoveAnimations.SmashForward,
	},
	-- Coup de bélier : le smash haut. Les deux poings passent de derrière à devant par-dessus la tête, il envoie à la verticale. Part vite ;
	-- raté, 44 images d'ouverture.
	SmashUp = {
		id = "SmashUp",
		label = "Coup de bélier",
		air = false,
		chargeable = true,
		startup = 6,
		active = 9,
		recovery = 44,
		hit = { damage = 19, push = { angle = 85, growth = 120, base = 26 } },
		hitboxes = ReferenceMoves.hitboxes("Novice.SmashUp"),
		animation = MoveAnimations.SmashUp,
	},
	-- Grand balayage : le smash bas. En appui sur les mains, les deux jambes frappent devant (8 à 12), puis derrière, un peu moins fort (19 à 22) ;
	-- entre les deux, rien ne touche. La cible part du côté où elle se trouve.
	SmashDown = {
		id = "SmashDown",
		label = "Grand balayage",
		air = false,
		chargeable = true,
		startup = 7,
		active = 15,
		recovery = 27,
		hit = { damage = 16, push = { angle = 60, growth = 100, base = 25 } },
		hitboxes = ReferenceMoves.hitboxes("Novice.SmashDown", {
			[4] = { damage = 14, push = { angle = 60, growth = 100, base = 25 } },
			[5] = { damage = 14, push = { angle = 60, growth = 100, base = 25 } },
		}),
		animation = MoveAnimations.SmashDown,
	},
	-- Toupie : touche tout autour du corps presque tout un saut (34 images), fort les huit premières, plus faible ensuite. Le coup aérien
	-- sûr, qui repousse du côté où se trouve la cible.
	AirNeutral = {
		id = "AirNeutral",
		label = "Toupie",
		air = true,
		startup = 2,
		active = 34,
		recovery = 13,
		landingLag = 14,
		landingWindow = { from = 3, to = 36 },
		hit = { damage = 14, push = { angle = 361, growth = 100, base = 15 } },
		hitboxes = ReferenceMoves.fading(
			"AirNeutral",
			11,
			{ damage = 11, push = { angle = 361, growth = 100, base = 0 } }
		),
		animation = MoveAnimations.AirNeutral,
	},
	-- Fauchée : la jambe loin devant, lente à sortir puis dangereuse 16 images ; forte les quatre premières. Le coup aérien d'approche.
	AirForward = {
		id = "AirForward",
		label = "Fauchée",
		air = true,
		startup = 10,
		active = 16,
		recovery = 13,
		landingLag = 30,
		landingWindow = { from = 11, to = 26 },
		hit = { damage = 16, push = { angle = 361, growth = 100, base = 10 } },
		hitboxes = ReferenceMoves.fading(
			"AirForward",
			15,
			{ damage = 10, push = { angle = 361, growth = 100, base = 0 } }
		),
		animation = MoveAnimations.AirForward,
	},
	-- Ruade : les deux jambes dans le dos, le plus loin des coups aériens derrière lui ; forte les quatre premières images. Elle touche
	-- aussi devant lui, au contact, les deux premières.
	AirBack = {
		id = "AirBack",
		label = "Ruade",
		air = true,
		startup = 9,
		active = 10,
		recovery = 20,
		landingLag = 15,
		landingWindow = { from = 10, to = 19 },
		hit = { damage = 16, push = { angle = 361, growth = 100, base = 10 } },
		hitboxes = ReferenceMoves.fading(
			"AirBack",
			14,
			{ damage = 10, push = { angle = 361, growth = 100, base = 0 } }
		),
		animation = MoveAnimations.AirBack,
	},
	-- Percée : part à la 2e image. Le pied fauche de devant lui à derrière en passant au-dessus, et envoie à la verticale ; plus faible
	-- passé devant. Pour poursuivre une cible soulevée.
	AirUp = {
		id = "AirUp",
		label = "Percée",
		air = true,
		startup = 1,
		active = 10,
		recovery = 28,
		landingLag = 40,
		landingWindow = { from = 2, to = 11 },
		hit = { damage = 12, push = { angle = 80, growth = 120, base = 0 } },
		hitboxes = ReferenceMoves.fading("AirUp", 5, { damage = 9, push = { angle = 70, growth = 120, base = 0 } }),
		animation = MoveAnimations.AirUp,
	},
	-- Talon plongeant : il martèle devant lui et sous ses pieds, huit coups de 3 points, un toutes les trois images. Chacun pousse la
	-- cible vers le bas d'une force fixe, à la vitesse où il tombe : elle l'accompagne, elle n'est pas envoyée sous le stage.
	AirDown = {
		id = "AirDown",
		label = "Talon plongeant",
		air = true,
		startup = 9,
		active = 23,
		recovery = 6,
		landingLag = 35,
		landingWindow = { from = 10, to = 32 },
		hit = { damage = 3, push = { angle = -70, growth = 100, base = 0, fixed = 30 } },
		hitboxes = ReferenceMoves.hitboxes("AirDown"),
		animation = MoveAnimations.AirDown,
	},

	-- Spéciaux (issue #29), thème du Novice : l'équipement des parties classiques de combat à coups de briques
	-- (révision du kit du 2026-12-07 : lance-fusée, gravity coil, bombe à retardement). Touche K, bouton B ; direction
	-- tenue pour choisir. Valeurs du genre (Smash Ultimate pour les comportements et les ordres de grandeur), conçues
	-- pour ce jeu. Mesures : `lune run tools/measure-specials.luau`.
	-- Fusée : tirée à l'épaule, elle file droit devant, lentement (moins vite que la course), et explose au contact
	-- d'un combattant ou du stage, ou en bout de portée (33 studs). Petite zone d'éjection qui ne touche pas le
	-- tireur. Le coup de zonage du kit.
	SpecialNeutral = {
		id = "SpecialNeutral",
		label = "Fusée",
		air = false,
		anywhere = true,
		startup = 14,
		active = 2,
		recovery = 20,
		hitboxes = {},
		projectile = {
			label = "Fusée",
			spawnTick = 15,
			x = 1.8,
			y = 3.4,
			vx = 22,
			vy = 0,
			gravity = 0,
			maxFallSpeed = 0,
			halfWidth = 1,
			halfHeight = 0.35,
			lifetime = 90,
			contact = true,
			explosion = {
				radius = 3.5,
				hit = { damage = 9, push = { angle = 50, growth = 125, base = 10 } },
				visual = { color = { 255, 150, 40 }, duration = 0.35 },
			},
			-- Corps blanc de 2 studs, nez et ailerons bleus, flamme et fumée derrière
			visual = { kind = "Rocket", size = { 2, 0.7, 0.7 }, color = { 240, 240, 240 }, side = 1.25 },
		},
		animation = MoveAnimations.SpecialNeutral,
		prop = "RocketLauncher",
	},
	-- Gravity coil : le ressort tenu à bout de bras, il fait sauter très haut (presque deux sauts en l'air) avec une
	-- frappe légère au départ, puis redescendre en flottant (gravité réduite) jusqu'au sol, au rebord (il s'accroche
	-- dès la descente) ou à un coup reçu, en chute impuissante. Le coup de récupération du kit.
	SpecialUp = {
		id = "SpecialUp",
		label = "Gravity coil",
		air = false,
		anywhere = true,
		startup = 4,
		active = 4,
		recovery = 26,
		landingLag = 12,
		helpless = true,
		prop = "GravityCoil",
		grabsLedge = true,
		motion = {
			-- Ramassé : en l'air la chute s'arrête, l'élan horizontal se perd vers le contrôle léger
			{ from = 1, to = 4, vy = 0, drift = 10, driftAcceleration = 80 },
			-- Saut : 60 studs/s pendant 10 ticks, puis la moitié de cette vitesse reste sous la gravité réduite
			{ from = 5, to = 14, vy = 60, drift = 10, driftAcceleration = 80, carry = 0.5 },
		},
		-- Frappe légère au départ, autour du corps : soulève sans sortir
		hit = { damage = 6, push = { angle = 80, growth = 100, base = 20 } },
		hitboxes = {
			{ shape = "circle", x = 0.4, y = 2.8, radius = 2.3 },
		},
		-- Redescente : gravité × 0,35, chute plafonnée à 13 studs/s, contrôle en l'air × 0,4 : un retour long, sans
		-- excès (distances mesurées dans docs/combat.md, « Attaques spéciales »)
		float = { gravityScale = 0.35, maxFallSpeed = 13, driftScale = 0.4 },
		animation = SpecialAnimations.SpecialUp,
	},
	-- Bombe à retardement : posée devant soi au sol, ou lâchée en l'air (elle tombe et se pose), elle clignote de plus
	-- en plus vite et explose au bout de 2 s, en touchant tout le monde dans sa zone, celui qui l'a posée compris. Une
	-- seule à la fois : tant qu'elle est en jeu, le spécial bas ne part pas.
	SpecialDown = {
		id = "SpecialDown",
		label = "Bombe",
		air = false,
		anywhere = true,
		startup = 8,
		active = 2,
		recovery = 16,
		hitboxes = {},
		projectile = {
			label = "Bombe",
			spawnTick = 9,
			x = 1.4,
			y = 0.8,
			vx = 0,
			vy = 0,
			gravity = 90,
			maxFallSpeed = 50,
			halfWidth = 0.8,
			halfHeight = 0.8,
			lifetime = 120,
			rests = true,
			single = true,
			ignoresClash = true,
			explosion = {
				radius = 4.5,
				hit = { damage = 12, push = { angle = 60, growth = 110, base = 10 } },
				hurtsOwner = true,
				visual = { color = { 255, 120, 30 }, duration = 0.45 },
			},
			-- Boule noire de 1,6 stud, mèche et étincelle sur le dessus, qui clignote en rouge
			visual = { kind = "Bomb", size = { 1.6, 1.6, 1.6 }, color = { 27, 27, 30 } },
		},
		animation = SpecialAnimations.SpecialDown,
		prop = "Bomb",
	},
	-- Prises et esquive (issue #30). Roulade : depuis le bouclier + direction, 9 studs ; intangible pendant la
	-- fenêtre active (la récupération, vulnérable, se punit). Le réglage en vigueur (Shared.DefenseConfig.DODGE)
	-- peut allonger ou raccourcir la fenêtre intangible, la récupération compense.
	DodgeRoll = {
		id = "DodgeRoll",
		label = "Roulade",
		air = false,
		startup = 4,
		active = 14,
		recovery = 12,
		travel = 9,
		hitboxes = {},
		animation = DefenseAnimations.DodgeRoll,
	},
	-- Saisie : une seule image pour attraper, à 5,4 studs, et presque rien à payer si elle ne prend personne. Tient la première cible que
	-- recouvre sa zone à 2 studs devant soi.
	Grab = {
		id = "Grab",
		label = "Saisie",
		air = false,
		startup = 5,
		active = 1,
		recovery = 9,
		holdDistance = 2,
		hitboxes = ReferenceMoves.hitboxes("Grab"),
		animation = GrabAnimations.Grab,
		-- Petit coup du maintien : genou dans le ventre, 1,5 point, toutes les 15 ticks au plus
		pummel = {
			startup = 4,
			active = 1,
			recovery = 10,
			damage = 1.5,
			hitlag = 5,
			animation = GrabAnimations.Pummel,
			pose = {
				RightHip = { 70, 0, 0 },
				RightKnee = { -60, 0, 0 },
				RightShoulder = { 80, 0, 0 },
				LeftShoulder = { 80, 0, 0 },
			},
		},
	},
	-- Projection avant : envoie loin devant, la cible part toujours en culbute, à 45°. Intangible de la 4e image au départ de la cible.
	ThrowForward = {
		id = "ThrowForward",
		label = "Projection avant",
		air = false,
		startup = 13,
		active = 1,
		recovery = 13,
		intangible = { from = 4, to = 13 },
		hit = { damage = 12, push = { angle = 45, growth = 70, base = 80 } },
		hitboxes = {},
		animation = GrabAnimations.ThrowForward,
	},
	-- Projection arrière : il tourne sur lui-même avec la cible et la lance derrière lui, tourné vers elle. Longue ; pendant les tours, le
	-- corps de la cible frappe les autres combattants. Intangible jusqu'à ce qu'il se mette à frapper.
	ThrowBack = {
		id = "ThrowBack",
		label = "Projection arrière",
		air = false,
		startup = 45,
		active = 1,
		recovery = 20,
		intangible = { from = 4, to = 17 },
		hit = { damage = 16, push = { angle = 45, growth = 70, base = 70, back = true } },
		hitboxes = ReferenceMoves.hitboxes("ThrowBack", nil, SWUNG_BODY),
		animation = GrabAnimations.ThrowBack,
	},
	-- Attaque de remontée (issue #22) : donnée à la fin de la remontée lancée par attaque depuis le rebord. En appui sur les mains, les deux
	-- pieds partent devant et vers le haut ; il met à terre sans sortir (force fixe). Intangible jusqu'à sa 2e image de frappe (Shared.LedgeConfig).
	LedgeAttack = {
		id = "LedgeAttack",
		label = "Attaque de remontée",
		air = false,
		steady = true,
		startup = 4,
		active = 6,
		recovery = 28,
		motion = ReferenceMoves.motion("LedgeAttack"),
		hit = { damage = 6, push = { angle = 361, growth = 100, base = 0, fixed = 100 } },
		hitboxes = ReferenceMoves.hitboxes("LedgeAttack"),
		animation = MoveAnimations.LedgeAttack,
	},
	-- Attaque de relevé (issue #103) : allongé, il frappe derrière lui puis devant, comme dans la référence. Intangible au début
	-- (Shared.DownConfig).
	GetUpAttack = {
		id = "GetUpAttack",
		label = "Attaque de relevé",
		air = false,
		steady = true,
		startup = 19,
		active = 7,
		recovery = 23,
		hit = { damage = 6, push = { angle = 361, growth = 100, base = 0, fixed = 90 }, shieldDamage = 1 },
		hitboxes = ReferenceMoves.hitboxes("GetUpAttack"),
		animation = GroundAnimations.GetUpAttack,
	},
}

return Moves
