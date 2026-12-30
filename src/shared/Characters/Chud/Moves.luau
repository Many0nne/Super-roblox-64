-- Kit de coups du Chud (issue #75). Point de départ : les valeurs du premier personnage, sur lesquelles les dessins de ses
-- accessoires sont calés (docs/characters.md) ; ni durées ni dégâts n'ont changé. Ce qui lui est propre : les noms, l'écran
-- et « We're so back » qui ne touchent plus devant lui, et ses trois spéciaux, dont un contre. Rôles et mesures dans
-- docs/combat.md, « Kit du Chud ». Poses provisoires : le modèle dessiné n'est pas publié.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Moves: Types.MoveSet = {
	-- Coup de souris : petit coup sec, le plus rapide du kit. Interrompt et ouvre un enchaînement.
	GroundNeutral = {
		id = "GroundNeutral",
		label = "Coup de souris",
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
	-- Clavier : frappé comme une batte, lent et fort, grande portée. Le coup qui sort du stage à haut pourcentage.
	TiltForward = {
		id = "TiltForward",
		label = "Clavier",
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
	-- Écran : hissé au-dessus de la tête, anti-aérien, envoie à la verticale. Rien devant lui : le dessin va droit vers le
	-- haut, la zone de contact que le Novice y a pendant deux ticks est retirée (issue #75).
	TiltUp = {
		id = "TiltUp",
		label = "Écran",
		air = false,
		startup = 6,
		active = 5,
		recovery = 15,
		hit = { damage = 10, angle = 86, baseKnockback = 31.3, knockbackGrowth = 55.6, hitlag = 5 },
		hitboxes = {
			{ shape = "circle", x = 0.5, y = 6.3, radius = 1.6 },
		},
		pose = {
			RightShoulder = { 175, 0, 0 },
			LeftShoulder = { -25, 0, 0 },
			Waist = { 10, 0, 0 },
			Neck = { 18, 0, 0 },
		},
	},
	-- Fil de souris : fouetté au ras du sol, loin devant, soulève la cible pour la suite.
	TiltDown = {
		id = "TiltDown",
		label = "Fil de souris",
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
	-- Chaise à roulettes : la dash attack. Il s'y jette tête en avant et roule pendant toute la frappe ; longue récupération.
	DashAttack = {
		id = "DashAttack",
		label = "Chaise à roulettes",
		air = false,
		startup = 6,
		active = 6,
		recovery = 22,
		-- Le coup pousse son auteur à la vitesse de course jusqu'à la fin de la frappe, puis il freine (issue #47)
		motion = {
			{ from = 1, to = 12, vx = 34.41 },
		},
		hit = { damage = 12, angle = 55, baseKnockback = 24.2, knockbackGrowth = 34.7, hitlag = 6 },
		hitboxes = {
			{ shape = "circle", x = 1.8, y = 2.8, radius = 1.6 },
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
	-- All in : le smash avant. Toute la pile de jetons poussée devant, le coup qui tue le plus tôt à l'horizontale.
	SmashForward = {
		id = "SmashForward",
		label = "All in",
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
		chargePose = {
			RightShoulder = { -70, 0, 0 },
			LeftShoulder = { -55, 0, 0 },
			Waist = { 18, 30, 0 },
			LeftHip = { 20, 0, 0 },
			RightKnee = { -25, 0, 0 },
		},
	},
	-- We're so back : le smash haut. La courbe verte plantée vers le ciel, envoie à la verticale. Rien devant lui, comme
	-- l'écran : la zone de contact du Novice pendant deux ticks est retirée (issue #75).
	SmashUp = {
		id = "SmashUp",
		label = "We're so back",
		air = false,
		chargeable = true,
		startup = 10,
		active = 5,
		recovery = 28,
		hit = { damage = 18, angle = 88, baseKnockback = 32, knockbackGrowth = 73.4, hitlag = 8 },
		hitboxes = {
			{ shape = "circle", x = 0.3, y = 6.6, radius = 1.9 },
		},
		pose = {
			RightShoulder = { 175, 0, 0 },
			LeftShoulder = { 175, 0, 0 },
			Neck = { 20, 0, 0 },
			Waist = { 8, 0, 0 },
		},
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
	-- It's over : le smash bas. La courbe rouge écrasée devant puis derrière ; la cible part du côté où elle se trouve.
	SmashDown = {
		id = "SmashDown",
		label = "It's over",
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
		chargePose = {
			Root = { 0, 0, 0, 0, -0.8, 0 },
			LeftHip = { 70, 0, 0 },
			LeftKnee = { -100, 0, 0 },
			RightHip = { 20, 0, 40 },
			LeftShoulder = { 30, 0, 0 },
			RightShoulder = { 30, 0, 0 },
		},
	},
	-- Chaise tournante : un tour complet assis en tailleur, touche tout autour longtemps, faible.
	AirNeutral = {
		id = "AirNeutral",
		label = "Chaise tournante",
		air = true,
		startup = 3,
		active = 12,
		recovery = 12,
		landingLag = 14,
		landingWindow = { from = 4, to = 15 },
		hit = { damage = 9, angle = 48, baseKnockback = 14.4, knockbackGrowth = 18.7, hitlag = 3, away = true },
		hitboxes = {
			{ shape = "circle", x = 0, y = 1.9, radius = 2.5 },
		},
		pose = {
			RightShoulder = { 90, 0, 0 },
			LeftShoulder = { -90, 0, 0 },
			RightHip = { -50, 0, 0 },
			LeftHip = { 50, 0, 0 },
		},
	},
	-- Coup de boule : la tête énorme en avant, le coup aérien d'approche.
	AirForward = {
		id = "AirForward",
		label = "Coup de boule",
		air = true,
		startup = 7,
		active = 4,
		recovery = 16,
		landingLag = 30,
		landingWindow = { from = 8, to = 11 },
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
	-- Écran cathodique : envoyé dans son dos, fenêtre courte, le coup aérien le plus fort à l'horizontale.
	AirBack = {
		id = "AirBack",
		label = "Écran cathodique",
		air = true,
		startup = 6,
		active = 3,
		recovery = 17,
		landingLag = 15,
		landingWindow = { from = 7, to = 9 },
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
	-- 29 ans : le gâteau brandi au-dessus de la tête, envoie à la verticale.
	AirUp = {
		id = "AirUp",
		label = "29 ans",
		air = true,
		startup = 5,
		active = 5,
		recovery = 14,
		landingLag = 40,
		landingWindow = { from = 6, to = 10 },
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
	-- Charbon : le bloc lâché sous lui, lent, envoie vers le bas.
	AirDown = {
		id = "AirDown",
		label = "Charbon",
		air = true,
		startup = 12,
		active = 4,
		recovery = 20,
		landingLag = 35,
		landingWindow = { from = 13, to = 16 },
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
	-- Truth Nuke : il écrase le bouton rouge et la bombe file droit devant, lentement, puis explose au contact ou en bout de
	-- portée. Moteur, durées et dégâts de la fusée du Novice ; la boîte suit le dessin de la bombe (2,2 × 1 studs).
	SpecialNeutral = {
		id = "SpecialNeutral",
		label = "Truth Nuke",
		air = false,
		anywhere = true,
		startup = 14,
		active = 2,
		recovery = 20,
		hitboxes = {},
		projectile = {
			label = "Truth Nuke",
			spawnTick = 15,
			x = 1.8,
			y = 3.4,
			vx = 22,
			vy = 0,
			gravity = 0,
			maxFallSpeed = 0,
			halfWidth = 1.1,
			halfHeight = 0.5,
			lifetime = 90,
			contact = true,
			explosion = {
				radius = 3.5,
				hit = { damage = 9, angle = 50, baseKnockback = 20, knockbackGrowth = 38, hitlag = 6, away = true },
				visual = { color = { 255, 214, 90 }, duration = 0.5, drawings = "Chud" },
			},
			visual = { kind = "Nuke", size = { 2.2, 1, 1 }, color = { 60, 66, 58 }, drawings = "Chud" },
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
	-- Chuddha : en tailleur, il s'élève d'un coup puis redescend en flottant, en chute impuissante. Moteur et valeurs du
	-- gravity coil du Novice.
	SpecialUp = {
		id = "SpecialUp",
		label = "Chuddha",
		air = false,
		anywhere = true,
		startup = 4,
		active = 4,
		recovery = 26,
		landingLag = 12,
		helpless = true,
		grabsLedge = true,
		motion = {
			{ from = 1, to = 4, vy = 0, drift = 10, driftAcceleration = 80 },
			{ from = 5, to = 14, vy = 60, drift = 10, driftAcceleration = 80, carry = 0.5 },
		},
		hit = { damage = 6, angle = 80, baseKnockback = 34, knockbackGrowth = 30, hitlag = 4 },
		hitboxes = {
			{ shape = "circle", x = 0.4, y = 2.8, radius = 2.3 },
		},
		float = { gravityScale = 0.35, maxFallSpeed = 13, driftScale = 0.4 },
		-- En tailleur, mains sur les genoux
		pose = {
			LeftHip = { 85, 0, -30 },
			RightHip = { 85, 0, 30 },
			LeftKnee = { -115, 0, 0 },
			RightKnee = { -115, 0, 0 },
			LeftShoulder = { 30, 0, -10 },
			RightShoulder = { 30, 0, 10 },
			LeftElbow = { 25, 0, 0 },
			RightElbow = { 25, 0, 0 },
		},
	},
	-- Nothing ever happens : le contre (issue #75). Il croise les bras ; frappé dans la fenêtre, il n'encaisse rien et rend le
	-- coup d'une pichenette. Raté, il laisse 14 ticks d'ouverture. Durées calées sur les dessins CounterStance et CounterHit.
	-- Mesures : `lune run tools/measure-counter.luau`.
	SpecialDown = {
		id = "SpecialDown",
		label = "Nothing ever happens",
		air = false,
		anywhere = true,
		startup = 5,
		active = 24,
		recovery = 14,
		hitboxes = {},
		counter = {
			damageScale = 1.3,
			minDamage = 8,
			maxDamage = 30,
			-- En l'air : de 34,4 à 10 studs/s de chute au plus, un saut en pleine dérive arrêté en 0,24 s
			air = { gravityScale = 0.35, maxFallSpeed = 10, brake = 90 },
			riposte = {
				id = "SpecialDown",
				label = "Pichenette",
				air = false,
				anywhere = true,
				startup = 4,
				active = 4,
				recovery = 18,
				-- Dégâts remplacés par ceux du coup rendu ; éjection surtout horizontale
				hit = { damage = 8, angle = 32, baseKnockback = 24, knockbackGrowth = 42, hitlag = 8 },
				-- La main géante va de 0,8 à 4,1 studs devant lui ; la zone part du corps, pour un attaquant au contact
				hitboxes = {
					{ shape = "box", x = 2.1, y = 2.9, halfWidth = 2.1, halfHeight = 1.9 },
				},
				pose = {
					RightShoulder = { 95, 0, 0 },
					RightElbow = { 5, 0, 0 },
					LeftShoulder = { 55, 0, 40 },
					LeftElbow = { 85, 0, 0 },
					Waist = { -4, 0, 0 },
				},
			},
		},
		-- Bras croisés, planté
		pose = {
			LeftShoulder = { 60, 0, 40 },
			RightShoulder = { 60, 0, -40 },
			LeftElbow = { 85, 0, 0 },
			RightElbow = { 85, 0, 0 },
			Neck = { -6, 0, 0 },
		},
	},
	-- Roulade : depuis le bouclier + direction, intangible pendant la fenêtre active.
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
	-- Canne à pêche : la saisie. L'hameçon part à courte portée ; longue récupération s'il ne prend rien.
	Grab = {
		id = "Grab",
		label = "Canne à pêche",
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
	-- Lancer de canne : la projection avant, pour placer.
	ThrowForward = {
		id = "ThrowForward",
		label = "Lancer de canne",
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
	-- Grand lancer : la projection arrière, par-dessus la tête, celle qui sort du stage.
	ThrowBack = {
		id = "ThrowBack",
		label = "Grand lancer",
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
	-- Clavier rasant : l'attaque de remontée, à genoux, repousse vers le bord sans sortir.
	LedgeAttack = {
		id = "LedgeAttack",
		label = "Clavier rasant",
		air = false,
		steady = true,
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
	-- Clavier au sol : l'attaque de relevé (issue #103), mêmes valeurs que le Novice ; dessin provisoire, celui de la remontée.
	GetUpAttack = {
		id = "GetUpAttack",
		label = "Clavier au sol",
		air = false,
		steady = true,
		startup = 20,
		active = 7,
		recovery = 23,
		hit = {
			damage = 6,
			angle = 44,
			baseKnockback = 0,
			knockbackGrowth = 0,
			setKnockback = 64.4,
			hitlag = 5,
			away = true,
		},
		hitboxes = {
			{ shape = "box", x = 1.8, y = 1.1, halfWidth = 2.1, halfHeight = 1.1, from = 21, to = 22 },
			{ shape = "box", x = -1.8, y = 1.1, halfWidth = 2.1, halfHeight = 1.1, from = 26, to = 27 },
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
