-- Kit de coups du premier personnage : attaques au sol (dash attack et smashes chargeables compris) et aériennes,
-- spéciaux (issue #29), roulade, saisie et projections (issue #30), attaque de remontée (issue #22). Valeurs conçues pour ce jeu (corps de 5,2 studs, course à 24 studs/s, stage de test) ; rôles
-- et mesures dans docs/combat.md, `lune run tools/measure-combat.luau` recalcule les distances d'éjection.
-- Dégâts alignés sur les ordres de grandeur du genre (issue #36) ; base et croissance de l'éjection recalculées
-- pour le terme en dégâts de la formule, de sorte qu'un coup non chargé sorte au même pourcentage qu'avant.
-- Zones : x vers l'avant et y vers le haut depuis les pieds. Poses : rotations en degrés (x positif lève un membre
-- vers l'avant, négatif vers l'arrière), provisoires en attendant les animations originales.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Moves: Types.MoveSet = {
	-- Direct : le plus rapide du kit, faible, soulève à peine. Sert à interrompre et à ouvrir un enchaînement.
	GroundNeutral = {
		id = "GroundNeutral",
		label = "Direct",
		air = false,
		startup = 3,
		active = 3,
		recovery = 9,
		hit = { damage = 3, angle = 68, baseKnockback = 15.8, knockbackGrowth = 5.9, hitlag = 3 },
		hitboxes = {
			{ shape = "circle", x = 1.9, y = 3.6, radius = 1.2 },
		},
		pose = {
			RightShoulder = { 95, 0, 0 },
			LeftShoulder = { -30, 0, 0 },
			Waist = { -5, -20, 0 },
		},
	},
	-- Coup d'élan : lent et fort, grande portée devant. Le coup qui sort du stage à haut pourcentage.
	TiltForward = {
		id = "TiltForward",
		label = "Coup d'élan",
		air = false,
		startup = 14,
		active = 4,
		recovery = 22,
		hit = { damage = 13, angle = 38, baseKnockback = 24.7, knockbackGrowth = 41.7, hitlag = 8 },
		hitboxes = {
			{ shape = "circle", x = 2.9, y = 3.1, radius = 1.6 },
			{ shape = "circle", x = 1.2, y = 3.1, radius = 1.2 },
		},
		pose = {
			RightShoulder = { 100, 0, 0 },
			LeftShoulder = { 100, 0, 0 },
			Waist = { -22, 0, 0 },
			LeftHip = { 35, 0, 0 },
			LeftKnee = { -35, 0, 0 },
			RightHip = { -30, 0, 0 },
		},
	},
	-- Montant : anti-aérien, couvre le dessus de la tête, envoie à la verticale.
	TiltUp = {
		id = "TiltUp",
		label = "Montant",
		air = false,
		startup = 6,
		active = 5,
		recovery = 15,
		hit = { damage = 10, angle = 86, baseKnockback = 31.3, knockbackGrowth = 55.6, hitlag = 5 },
		hitboxes = {
			{ shape = "circle", x = 0.5, y = 6.3, radius = 1.6 },
			-- Le bras part de devant : il touche aussi un adversaire au contact pendant les deux premiers ticks
			{ shape = "circle", x = 1.4, y = 4.4, radius = 1.1, from = 7, to = 8 },
		},
		pose = {
			RightShoulder = { 175, 0, 0 },
			LeftShoulder = { -25, 0, 0 },
			Waist = { 10, 0, 0 },
			Neck = { 18, 0, 0 },
		},
	},
	-- Balayage : touche au ras du sol, loin devant, et soulève la cible juste au-dessus de soi pour la suite.
	TiltDown = {
		id = "TiltDown",
		label = "Balayage",
		air = false,
		startup = 5,
		active = 4,
		recovery = 14,
		hit = { damage = 10, angle = 76, baseKnockback = 25.8, knockbackGrowth = 16.7, hitlag = 4 },
		hitboxes = {
			{ shape = "box", x = 2.1, y = 0.8, halfWidth = 2.1, halfHeight = 0.8 },
		},
		pose = {
			Root = { 0, 0, 0, 0, -1, 0 },
			Waist = { -25, 0, 0 },
			LeftHip = { 75, 0, 0 },
			LeftKnee = { -110, 0, 0 },
			RightHip = { 85, 0, 0 },
			LeftShoulder = { -40, 0, 0 },
			RightShoulder = { -40, 0, 0 },
		},
	},
	-- Ruée : la dash attack, lancée en pleine course. Épaule en avant, le combattant glisse sur son élan pendant le
	-- coup ; plus faible que le Coup d'élan, longue récupération si elle est esquivée.
	DashAttack = {
		id = "DashAttack",
		label = "Ruée",
		air = false,
		startup = 6,
		active = 6,
		recovery = 22,
		hit = { damage = 12, angle = 55, baseKnockback = 24.2, knockbackGrowth = 34.7, hitlag = 6 },
		hitboxes = {
			{ shape = "circle", x = 1.8, y = 2.8, radius = 1.6 },
			-- Fin de la fenêtre : il ne reste que l'élan, le coup touche moins fort
			{
				shape = "circle",
				x = 1.6,
				y = 2.8,
				radius = 1.4,
				from = 10,
				to = 12,
				hit = { damage = 9, angle = 60, baseKnockback = 20.7, knockbackGrowth = 26.1, hitlag = 4 },
			},
		},
		pose = {
			Waist = { -25, 0, 0 },
			LeftShoulder = { 70, 0, 0 },
			RightShoulder = { -40, 0, 0 },
			LeftHip = { 45, 0, 0 },
			LeftKnee = { -30, 0, 0 },
			RightHip = { -35, 0, 0 },
		},
	},
	-- Frappe lourde : le smash avant. Préparation lente, grande portée, le coup qui tue le plus tôt à l'horizontale.
	SmashForward = {
		id = "SmashForward",
		label = "Frappe lourde",
		air = false,
		chargeable = true,
		startup = 15,
		active = 3,
		recovery = 30,
		hit = { damage = 17, angle = 38, baseKnockback = 24.7, knockbackGrowth = 51.1, hitlag = 10 },
		hitboxes = {
			{ shape = "circle", x = 3.2, y = 3.0, radius = 1.7 },
			{ shape = "circle", x = 1.4, y = 3.0, radius = 1.3 },
		},
		pose = {
			RightShoulder = { 100, 0, 0 },
			LeftShoulder = { 100, 0, 0 },
			Waist = { -28, 0, 0 },
			LeftHip = { 45, 0, 0 },
			LeftKnee = { -40, 0, 0 },
			RightHip = { -35, 0, 0 },
		},
		-- Charge : bras armés en arrière, buste tourné, poids sur la jambe arrière
		chargePose = {
			RightShoulder = { -70, 0, 0 },
			LeftShoulder = { -55, 0, 0 },
			Waist = { 18, 30, 0 },
			LeftHip = { 20, 0, 0 },
			RightKnee = { -25, 0, 0 },
		},
	},
	-- Coup de bélier : le smash haut. Les deux bras jaillissent au-dessus de la tête, envoie à la verticale.
	SmashUp = {
		id = "SmashUp",
		label = "Coup de bélier",
		air = false,
		chargeable = true,
		startup = 10,
		active = 5,
		recovery = 28,
		hit = { damage = 18, angle = 88, baseKnockback = 32, knockbackGrowth = 73.4, hitlag = 8 },
		hitboxes = {
			{ shape = "circle", x = 0.3, y = 6.6, radius = 1.9 },
			-- Les bras partent de devant : ils prennent aussi un adversaire au contact au début de la fenêtre
			{ shape = "circle", x = 1.5, y = 4.0, radius = 1.3, from = 11, to = 12 },
		},
		pose = {
			RightShoulder = { 175, 0, 0 },
			LeftShoulder = { 175, 0, 0 },
			Neck = { 20, 0, 0 },
			Waist = { 8, 0, 0 },
		},
		-- Charge : accroupi, bras serrés le long du corps
		chargePose = {
			Waist = { 20, 0, 0 },
			LeftHip = { 45, 0, 0 },
			RightHip = { 45, 0, 0 },
			LeftKnee = { -60, 0, 0 },
			RightKnee = { -60, 0, 0 },
			LeftShoulder = { -20, 0, 0 },
			RightShoulder = { -20, 0, 0 },
		},
	},
	-- Grand balayage : le smash bas. Touche au ras du sol des deux côtés, devant puis derrière ; la cible part du
	-- côté où elle se trouve, à l'horizontale basse.
	SmashDown = {
		id = "SmashDown",
		label = "Grand balayage",
		air = false,
		chargeable = true,
		startup = 8,
		active = 8,
		recovery = 28,
		hit = { damage = 16, angle = 28, baseKnockback = 22.5, knockbackGrowth = 44.3, hitlag = 8, away = true },
		hitboxes = {
			{ shape = "box", x = 2.0, y = 0.8, halfWidth = 2.0, halfHeight = 0.8, from = 9, to = 12 },
			{ shape = "box", x = -2.0, y = 0.8, halfWidth = 2.0, halfHeight = 0.8, from = 13, to = 16 },
		},
		pose = {
			Root = { 0, 0, 0, 0, -1, 0 },
			Waist = { -20, 0, 0 },
			LeftHip = { 80, 0, 0 },
			LeftKnee = { -110, 0, 0 },
			RightHip = { 85, 0, 0 },
			LeftShoulder = { -50, 0, 30 },
			RightShoulder = { -50, 0, -30 },
		},
		-- Charge : accroupi, une jambe tendue de côté, prêt à pivoter
		chargePose = {
			Root = { 0, 0, 0, 0, -0.8, 0 },
			LeftHip = { 70, 0, 0 },
			LeftKnee = { -100, 0, 0 },
			RightHip = { 20, 0, 40 },
			LeftShoulder = { 30, 0, 0 },
			RightShoulder = { 30, 0, 0 },
		},
	},
	-- Toupie : touche tout autour du corps pendant longtemps, faible. Le coup aérien sûr, qui repousse du côté
	-- où se trouve la cible.
	AirNeutral = {
		id = "AirNeutral",
		label = "Toupie",
		air = true,
		startup = 3,
		active = 12,
		recovery = 12,
		landingLag = 6,
		hit = { damage = 9, angle = 48, baseKnockback = 14.4, knockbackGrowth = 18.7, hitlag = 3, away = true },
		hitboxes = {
			-- Les zones des coups aériens horizontaux descendent sous les pieds : lancés pendant un saut court
			-- (sommet à 5,5 studs), ils atteignent encore une cible debout au sol (5,2 studs)
			{ shape = "circle", x = 0, y = 1.9, radius = 2.5 },
		},
		pose = {
			RightShoulder = { 90, 0, 0 },
			LeftShoulder = { -90, 0, 0 },
			RightHip = { -50, 0, 0 },
			LeftHip = { 50, 0, 0 },
		},
	},
	-- Fauchée : jambe tendue devant et vers le bas, bonne portée, éjection moyenne. Le coup aérien d'approche.
	AirForward = {
		id = "AirForward",
		label = "Fauchée",
		air = true,
		startup = 7,
		active = 4,
		recovery = 16,
		landingLag = 9,
		hit = { damage = 12, angle = 40, baseKnockback = 17.9, knockbackGrowth = 32.8, hitlag = 5 },
		hitboxes = {
			{ shape = "circle", x = 2.4, y = 1.1, radius = 1.8 },
		},
		pose = {
			RightHip = { 62, 0, 0 },
			LeftHip = { -25, 0, 0 },
			LeftKnee = { -45, 0, 0 },
			Waist = { 15, 0, 0 },
			RightShoulder = { -45, 0, 0 },
			LeftShoulder = { -45, 0, 0 },
		},
	},
	-- Ruade : les deux jambes dans le dos, fenêtre courte, le coup aérien le plus fort à l'horizontale.
	AirBack = {
		id = "AirBack",
		label = "Ruade",
		air = true,
		startup = 6,
		active = 3,
		recovery = 17,
		landingLag = 10,
		hit = { damage = 14, angle = 142, baseKnockback = 18.1, knockbackGrowth = 39.6, hitlag = 6 },
		hitboxes = {
			{ shape = "circle", x = -2.4, y = 1.2, radius = 1.7 },
		},
		pose = {
			RightHip = { -68, 0, 0 },
			LeftHip = { -52, 0, 0 },
			Waist = { -30, 0, 0 },
			RightShoulder = { 60, 0, 0 },
			LeftShoulder = { 60, 0, 0 },
		},
	},
	-- Percée : bras au-dessus de la tête, envoie à la verticale. Pour poursuivre une cible soulevée ou l'achever
	-- près du plafond.
	AirUp = {
		id = "AirUp",
		label = "Percée",
		air = true,
		startup = 5,
		active = 5,
		recovery = 14,
		landingLag = 7,
		hit = { damage = 11, angle = 84, baseKnockback = 21.8, knockbackGrowth = 46, hitlag = 4 },
		hitboxes = {
			{ shape = "circle", x = 0.3, y = 6.1, radius = 1.6 },
		},
		pose = {
			RightShoulder = { 170, 0, 0 },
			LeftShoulder = { 170, 0, 0 },
			Neck = { 18, 0, 0 },
			RightHip = { -15, 0, 0 },
			LeftHip = { -15, 0, 0 },
		},
	},
	-- Talon plongeant : lent, touche sous les pieds et envoie vers le bas. Risqué ; fatal sur une cible hors du
	-- stage, et fait rebondir une cible au sol.
	AirDown = {
		id = "AirDown",
		label = "Talon plongeant",
		air = true,
		startup = 12,
		active = 4,
		recovery = 20,
		landingLag = 14,
		hit = { damage = 15, angle = 282, baseKnockback = 12.5, knockbackGrowth = 39.3, hitlag = 7 },
		hitboxes = {
			{ shape = "circle", x = 0.3, y = -0.4, radius = 1.5 },
		},
		pose = {
			RightHip = { 20, 0, 0 },
			LeftHip = { 20, 0, 0 },
			RightKnee = { -10, 0, 0 },
			LeftKnee = { -10, 0, 0 },
			RightShoulder = { 150, 0, 0 },
			LeftShoulder = { 150, 0, 0 },
			Waist = { 8, 0, 0 },
		},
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
				hit = { damage = 9, angle = 50, baseKnockback = 20, knockbackGrowth = 38, hitlag = 6, away = true },
				visual = { color = { 255, 150, 40 }, duration = 0.35 },
			},
			-- Corps blanc de 2 studs, nez et ailerons bleus, flamme et fumée derrière
			visual = { kind = "Rocket", size = { 2, 0.7, 0.7 }, color = { 240, 240, 240 } },
		},
		pose = {
			RightShoulder = { 90, 0, 0 },
			RightElbow = { 10, 0, 0 },
			LeftShoulder = { 75, 0, 20 },
			LeftElbow = { 35, 0, 0 },
			Waist = { -10, 0, 0 },
			LeftHip = { 20, 0, 0 },
			RightHip = { -15, 0, 0 },
		},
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
		hit = { damage = 6, angle = 80, baseKnockback = 34, knockbackGrowth = 30, hitlag = 4 },
		hitboxes = {
			{ shape = "circle", x = 0.4, y = 2.8, radius = 2.3 },
		},
		-- Redescente : gravité × 0,35, chute plafonnée à 13 studs/s, contrôle en l'air × 0,4 (retour long, sans excès :
		-- saut + coil ramènent de 45 studs du bord, contre 22,8 au saut seul)
		float = { gravityScale = 0.35, maxFallSpeed = 13, driftScale = 0.4 },
		pose = {
			RightShoulder = { 175, 0, -5 },
			RightElbow = { 5, 0, 0 },
			LeftShoulder = { -25, 0, 10 },
			Waist = { -8, 0, 0 },
			Neck = { 15, 0, 0 },
			LeftHip = { 10, 0, 0 },
			RightHip = { 10, 0, 0 },
		},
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
			explosion = {
				radius = 4.5,
				hit = { damage = 12, angle = 60, baseKnockback = 24, knockbackGrowth = 44, hitlag = 8, away = true },
				hurtsOwner = true,
				visual = { color = { 255, 120, 30 }, duration = 0.45 },
			},
			-- Boule noire de 1,6 stud, mèche et étincelle sur le dessus, qui clignote en rouge
			visual = { kind = "Bomb", size = { 1.6, 1.6, 1.6 }, color = { 27, 27, 30 } },
		},
		pose = {
			Waist = { 30, 0, 0 },
			Neck = { -15, 0, 0 },
			RightShoulder = { 55, 0, 0 },
			RightElbow = { 20, 0, 0 },
			LeftShoulder = { 15, 0, 15 },
			LeftHip = { 45, 0, 0 },
			RightHip = { 35, 0, 0 },
			LeftKnee = { -60, 0, 0 },
			RightKnee = { -70, 0, 0 },
		},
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
		pose = {
			Waist = { 45, 0, 0 },
			Neck = { 30, 0, 0 },
			LeftShoulder = { 60, 0, 0 },
			RightShoulder = { 60, 0, 0 },
			LeftHip = { 80, 0, 0 },
			RightHip = { 80, 0, 0 },
			LeftKnee = { -100, 0, 0 },
			RightKnee = { -100, 0, 0 },
		},
	},
	-- Saisie : rapide, courte (moins loin que le Direct), longue récupération si elle ne prend rien. Attrape la
	-- première cible que recouvre sa zone, la tient à 2 studs devant soi.
	Grab = {
		id = "Grab",
		label = "Saisie",
		air = false,
		startup = 6,
		active = 2,
		recovery = 28,
		holdDistance = 2,
		hitboxes = {
			{ shape = "box", x = 1.7, y = 2.8, halfWidth = 1, halfHeight = 1.8 },
		},
		pose = {
			RightShoulder = { 90, 0, 0 },
			LeftShoulder = { 90, 0, 0 },
			Waist = { -12, 0, 0 },
		},
		-- Petit coup du maintien : genou dans le ventre, 1,5 point, toutes les 15 ticks au plus
		pummel = {
			startup = 4,
			active = 1,
			recovery = 10,
			damage = 1.5,
			hitlag = 3,
			pose = {
				RightHip = { 70, 0, 0 },
				RightKnee = { -60, 0, 0 },
				RightShoulder = { 80, 0, 0 },
				LeftShoulder = { 80, 0, 0 },
			},
		},
	},
	-- Projection avant : envoie loin devant, plutôt pour placer que pour sortir (la cible part à 42°).
	ThrowForward = {
		id = "ThrowForward",
		label = "Projection avant",
		air = false,
		startup = 10,
		active = 1,
		recovery = 18,
		hit = { damage = 9, angle = 42, baseKnockback = 30, knockbackGrowth = 30, hitlag = 4 },
		hitboxes = {},
		pose = {
			RightShoulder = { 120, 0, 0 },
			LeftShoulder = { 120, 0, 0 },
			Waist = { -25, 0, 0 },
			LeftHip = { 30, 0, 0 },
			RightHip = { -25, 0, 0 },
		},
	},
	-- Projection arrière : le teneur pivote et lance la cible derrière lui, la projection qui sort du stage.
	ThrowBack = {
		id = "ThrowBack",
		label = "Projection arrière",
		air = false,
		startup = 12,
		active = 1,
		recovery = 20,
		hit = { damage = 11, angle = 140, baseKnockback = 26, knockbackGrowth = 38, hitlag = 5 },
		hitboxes = {},
		pose = {
			Waist = { 15, 120, 0 },
			RightShoulder = { 140, 0, 0 },
			LeftShoulder = { 140, 0, 0 },
			Neck = { -15, 0, 0 },
		},
	},
	-- Attaque de remontée (issue #22) : donnée à la fin de la remontée lancée par attaque depuis le rebord. Balayage
	-- rasant devant soi, qui repousse vers le bord sans sortir (ordre de grandeur du genre : une dizaine de dégâts,
	-- éjection faible) ; la remontée qui la précède est intangible (Shared.LedgeConfig).
	LedgeAttack = {
		id = "LedgeAttack",
		label = "Attaque de remontée",
		air = false,
		startup = 4,
		active = 4,
		recovery = 22,
		hit = { damage = 9, angle = 35, baseKnockback = 24, knockbackGrowth = 22, hitlag = 5 },
		hitboxes = {
			{ shape = "box", x = 1.8, y = 1.1, halfWidth = 2.1, halfHeight = 1.1 },
		},
		pose = {
			Root = { 0, 0, 0, 0, -0.6, 0 },
			Waist = { -20, 0, 0 },
			RightHip = { 95, 0, 0 },
			RightKnee = { -10, 0, 0 },
			LeftHip = { -15, 0, 0 },
			LeftKnee = { -60, 0, 0 },
			LeftShoulder = { -40, 0, 0 },
			RightShoulder = { -40, 0, 0 },
		},
	},
}

return Moves
