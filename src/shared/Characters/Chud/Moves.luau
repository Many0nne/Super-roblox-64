-- Kit de coups du Chud (issue #75). Il frappe avec des objets, plus lent et plus fort que le Novice : ses coups au sol et ses smashes ont les
-- durées, dégâts et zones des personnages de la référence qui frappent comme lui (issue #144, docs/combat.md, « Chacun son modèle »), ne
-- pas les régler un à un. Coups aériens, prises, rebord et relevé : ceux du premier personnage. Rôles et mesures dans docs/combat.md, « Kit du
-- Chud ». Poses en blocs : vues le temps de charger ses dessins (docs/characters.md).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceMoves = require(ReplicatedStorage.Shared.Characters.ReferenceMoves)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Ce qu'inflige le corps d'une cible aux autres combattants pendant la projection arrière qui la fait tourner
local SWUNG_BODY: Types.Hit = { damage = 10, push = { angle = 361, growth = 80, base = 30 }, shieldDamage = 1 }

local Moves: Types.MoveSet = {
	-- Coup de souris : la souris fouettée au bout du bras, de haut en bas. Plus lent que le Direct, plus fort.
	GroundNeutral = {
		id = "GroundNeutral",
		label = "Coup de souris",
		air = false,
		startup = 5,
		active = 4,
		recovery = 14,
		hit = { damage = 5, push = { angle = 361, growth = 50, base = 8 } },
		hitboxes = ReferenceMoves.hitboxes("Chud.GroundNeutral"),
		pose = {
			RightShoulder = { 95, 0, 0 },
			LeftShoulder = { -30, 0, 0 },
			Waist = { -5, -20, 0 },
		},
	},
	-- Clavier : levé derrière l'épaule, abattu devant lui jusqu'au sol, à deux mains. Lent, très fort. Pieds plantés.
	TiltForward = {
		id = "TiltForward",
		label = "Clavier",
		air = false,
		startup = 14,
		active = 6,
		recovery = 19,
		hit = { damage = 18, push = { angle = 361, growth = 100, base = 0 } },
		hitboxes = ReferenceMoves.hitboxes("Chud.TiltForward"),
		pose = {
			RightShoulder = { 100, 0, 0 },
			LeftShoulder = { 100, 0, 0 },
			Waist = { -22, 0, 0 },
			LeftHip = { 35, 0, 0 },
			LeftKnee = { -35, 0, 0 },
			RightHip = { -30, 0, 0 },
		},
	},
	-- Écran : hissé au-dessus de la tête et tenu, anti-aérien large et faible, qui soulève toujours à peu près autant.
	TiltUp = {
		id = "TiltUp",
		label = "Écran",
		air = false,
		startup = 4,
		active = 15,
		recovery = 15,
		hit = { damage = 7, push = { angle = 100, growth = 40, base = 80 } },
		hitboxes = ReferenceMoves.hitboxes("Chud.TiltUp"),
		pose = {
			RightShoulder = { 175, 0, 0 },
			LeftShoulder = { -25, 0, 0 },
			Waist = { 10, 0, 0 },
			Neck = { 18, 0, 0 },
		},
	},
	-- Fil de souris : fouetté au ras du sol, il s'allonge jusqu'à 8 studs, puis revient. Lui ne bouge pas. Soulève la cible devant lui.
	TiltDown = {
		id = "TiltDown",
		label = "Fil de souris",
		air = false,
		startup = 11,
		active = 8,
		recovery = 20,
		hit = { damage = 12, push = { angle = 80, growth = 85, base = 30 } },
		hitboxes = ReferenceMoves.hitboxes("Chud.TiltDown"),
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
	-- Chaise à roulettes : la dash attack. Il s'y jette tête en avant et traverse 15 studs, puis elle le verse et il finit sur le visage :
	-- raté, 38 images d'ouverture.
	DashAttack = {
		id = "DashAttack",
		label = "Chaise à roulettes",
		air = false,
		startup = 4,
		active = 15,
		recovery = 38,
		motion = ReferenceMoves.motion("Chud.DashAttack"),
		hit = { damage = 12, push = { angle = 361, growth = 70, base = 40 } },
		hitboxes = ReferenceMoves.hitboxes("Chud.DashAttack"),
		pose = {
			Waist = { -25, 0, 0 },
			LeftShoulder = { 70, 0, 0 },
			RightShoulder = { -40, 0, 0 },
			LeftHip = { 45, 0, 0 },
			LeftKnee = { -30, 0, 0 },
			RightHip = { -35, 0, 0 },
		},
	},
	-- All in : le smash avant. Toute la pile de jetons poussée devant lui, à bout de bras, d'un pas court. Part plus vite que la Frappe lourde,
	-- porte moins loin.
	SmashForward = {
		id = "SmashForward",
		label = "All in",
		air = false,
		chargeable = true,
		startup = 11,
		active = 4,
		recovery = 26,
		hit = { damage = 18, push = { angle = 361, growth = 100, base = 15 } },
		hitboxes = ReferenceMoves.hitboxes("Chud.SmashForward"),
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
	-- We're so back : le smash haut. La courbe verte plantée droit vers le ciel, au-dessus de lui seulement. Lent, étroit, le plus fort du kit.
	SmashUp = {
		id = "SmashUp",
		label = "We're so back",
		air = false,
		chargeable = true,
		startup = 15,
		active = 3,
		recovery = 41,
		hit = { damage = 21, push = { angle = 90, growth = 100, base = 40 }, shieldDamage = 4 },
		hitboxes = ReferenceMoves.hitboxes("Chud.SmashUp"),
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
	-- It's over : le smash bas. La courbe rouge écrasée loin devant (9 à 13), puis derrière (21 à 23) ; la cible part du côté où elle se trouve.
	SmashDown = {
		id = "SmashDown",
		label = "It's over",
		air = false,
		chargeable = true,
		startup = 8,
		active = 15,
		recovery = 26,
		hit = { damage = 16, push = { angle = 40, growth = 100, base = 35 } },
		hitboxes = ReferenceMoves.hitboxes("Chud.SmashDown"),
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
	-- Chaise tournante : il tourne assis en tailleur, touche tout autour presque tout un saut, plus faible après huit images.
	AirNeutral = {
		id = "AirNeutral",
		label = "Chaise tournante",
		air = true,
		startup = 2,
		active = 34,
		recovery = 13,
		landingLag = 14,
		landingWindow = { from = 3, to = 36 },
		hit = { damage = 14, push = { angle = 361, growth = 100, base = 15 } },
		hitboxes = ReferenceMoves.fading(
			"Chud.AirNeutral",
			11,
			{ damage = 11, push = { angle = 361, growth = 100, base = 0 } }
		),
		pose = {
			RightShoulder = { 90, 0, 0 },
			LeftShoulder = { -90, 0, 0 },
			RightHip = { -50, 0, 0 },
			LeftHip = { 50, 0, 0 },
		},
	},
	-- Coup de boule : la tête énorme en avant, dangereuse 16 images. Le coup aérien d'approche.
	AirForward = {
		id = "AirForward",
		label = "Coup de boule",
		air = true,
		startup = 10,
		active = 16,
		recovery = 13,
		landingLag = 30,
		landingWindow = { from = 11, to = 26 },
		hit = { damage = 16, push = { angle = 361, growth = 100, base = 10 } },
		hitboxes = ReferenceMoves.fading(
			"Chud.AirForward",
			15,
			{ damage = 10, push = { angle = 361, growth = 100, base = 0 } }
		),
		pose = {
			RightHip = { 62, 0, 0 },
			LeftHip = { -25, 0, 0 },
			LeftKnee = { -45, 0, 0 },
			Waist = { 15, 0, 0 },
			RightShoulder = { -45, 0, 0 },
			LeftShoulder = { -45, 0, 0 },
		},
	},
	-- Écran cathodique : envoyé dans son dos, fort les quatre premières images.
	AirBack = {
		id = "AirBack",
		label = "Écran cathodique",
		air = true,
		startup = 9,
		active = 10,
		recovery = 20,
		landingLag = 15,
		landingWindow = { from = 10, to = 19 },
		hit = { damage = 16, push = { angle = 361, growth = 100, base = 10 } },
		hitboxes = ReferenceMoves.fading(
			"Chud.AirBack",
			14,
			{ damage = 10, push = { angle = 361, growth = 100, base = 0 } }
		),
		pose = {
			RightHip = { -68, 0, 0 },
			LeftHip = { -52, 0, 0 },
			Waist = { -30, 0, 0 },
			RightShoulder = { 60, 0, 0 },
			LeftShoulder = { 60, 0, 0 },
		},
	},
	-- 29 ans : le gâteau brandi au-dessus de la tête, part à la 2e image, envoie à la verticale.
	AirUp = {
		id = "AirUp",
		label = "29 ans",
		air = true,
		startup = 1,
		active = 10,
		recovery = 28,
		landingLag = 40,
		landingWindow = { from = 2, to = 11 },
		hit = { damage = 12, push = { angle = 80, growth = 120, base = 0 } },
		hitboxes = ReferenceMoves.fading(
			"Chud.AirUp",
			5,
			{ damage = 9, push = { angle = 70, growth = 120, base = 0 } }
		),
		pose = {
			RightShoulder = { 170, 0, 0 },
			LeftShoulder = { 170, 0, 0 },
			Neck = { 18, 0, 0 },
			RightHip = { -15, 0, 0 },
			LeftHip = { -15, 0, 0 },
		},
	},
	-- Charbon : le bloc martelé sous lui, huit coups de 3 points qui accompagnent la cible vers le bas.
	AirDown = {
		id = "AirDown",
		label = "Charbon",
		air = true,
		startup = 9,
		active = 23,
		recovery = 6,
		landingLag = 35,
		landingWindow = { from = 10, to = 32 },
		hit = { damage = 3, push = { angle = -70, growth = 100, base = 0, fixed = 30 } },
		hitboxes = ReferenceMoves.hitboxes("Chud.AirDown"),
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
				hit = { damage = 9, push = { angle = 50, growth = 125, base = 10 } },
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
		hit = { damage = 6, push = { angle = 80, growth = 100, base = 20 } },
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
			-- En l'air : de 30,7 à 10 studs/s de chute au plus, un saut en pleine dérive arrêté en 0,22 s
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
				hit = { damage = 8, push = { angle = 32, growth = 100, base = 20 } },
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
	-- Canne à pêche : la saisie. L'hameçon part à 5,4 studs, une seule image ; ratée, elle ne coûte presque rien.
	Grab = {
		id = "Grab",
		label = "Canne à pêche",
		air = false,
		startup = 5,
		active = 1,
		recovery = 9,
		holdDistance = 2,
		hitboxes = ReferenceMoves.hitboxes("Chud.Grab"),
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
			hitlag = 5,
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
		startup = 13,
		active = 1,
		recovery = 13,
		intangible = { from = 4, to = 13 },
		hit = { damage = 12, push = { angle = 45, growth = 70, base = 80 } },
		hitboxes = {},
		pose = {
			RightShoulder = { 120, 0, 0 },
			LeftShoulder = { 120, 0, 0 },
			Waist = { -25, 0, 0 },
			LeftHip = { 30, 0, 0 },
			RightHip = { -25, 0, 0 },
		},
	},
	-- Grand lancer : la projection arrière. Il fait tournoyer sa prise au bout de la canne, devant et derrière lui, puis la lance dans son dos.
	ThrowBack = {
		id = "ThrowBack",
		label = "Grand lancer",
		air = false,
		startup = 45,
		active = 1,
		recovery = 20,
		intangible = { from = 4, to = 17 },
		hit = { damage = 16, push = { angle = 45, growth = 70, base = 70, back = true } },
		hitboxes = ReferenceMoves.hitboxes("ThrowBack", nil, SWUNG_BODY),
		pose = {
			Waist = { 15, 120, 0 },
			RightShoulder = { 140, 0, 0 },
			LeftShoulder = { 140, 0, 0 },
			Neck = { -15, 0, 0 },
		},
	},
	-- Clavier rasant : l'attaque de remontée, à genoux, met à terre sans sortir.
	LedgeAttack = {
		id = "LedgeAttack",
		label = "Clavier rasant",
		air = false,
		steady = true,
		startup = 4,
		active = 6,
		recovery = 28,
		hit = { damage = 6, push = { angle = 361, growth = 100, base = 0, fixed = 100 } },
		hitboxes = ReferenceMoves.hitboxes("Chud.LedgeAttack"),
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
	-- Clavier au sol : l'attaque de relevé (issue #103), derrière lui puis devant. Sa piste reprend des dessins
	-- existants : à genoux, clavier armé, puis le coup de batte, d'abord en miroir (docs/characters.md).
	GetUpAttack = {
		id = "GetUpAttack",
		label = "Clavier au sol",
		air = false,
		steady = true,
		startup = 19,
		active = 7,
		recovery = 23,
		hit = { damage = 6, push = { angle = 361, growth = 100, base = 0, fixed = 90 }, shieldDamage = 1 },
		hitboxes = ReferenceMoves.hitboxes("Chud.GetUpAttack"),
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
