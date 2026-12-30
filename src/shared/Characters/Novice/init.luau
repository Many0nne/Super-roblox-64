-- Pose provisoire du bouclier : accroupi, avant-bras croisés devant le visage. Aussi jouée quand il est figé par
-- un coup bloqué.
local SHIELD_POSE = {
	Waist = { 12, 0, 0 },
	Neck = { -10, 0, 0 },
	LeftShoulder = { 80, 0, 25 },
	RightShoulder = { 80, 0, -25 },
	LeftElbow = { 70, 0, 0 },
	RightElbow = { 70, 0, 0 },
	LeftHip = { 25, 0, 0 },
	RightHip = { -10, 0, 0 },
	LeftKnee = { -35, 0, 0 },
	RightKnee = { -20, 0, 0 },
}

-- Premier personnage : polyvalent, déplacements du personnage moyen de la référence, dans ses unités (Shared.ReferenceScale).
-- Repères : le saut haut seul atteint les plateformes basses du stage, saut haut + saut en l'air atteignent la plus haute.
-- Les valeurs mesurées (hauteurs, durées) sont dans docs/movement.md ; `lune run tools/measure-movement.luau` les recalcule.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)
local Types = require(ReplicatedStorage.Shared.Characters.Types)

local acceleration, animated, speed = ReferenceScale.acceleration, ReferenceScale.animated, ReferenceScale.speed
local length = ReferenceScale.length

local Novice: Types.Character = {
	id = "Novice",
	portrait = require(ReplicatedStorage.Shared.Characters.Novice.Portrait),
	movement = {
		-- Valeurs de la référence, en unités et en images ; en studs dans docs/movement.md, « Valeurs du premier personnage »
		walkSpeed = speed(24),
		runSpeed = speed(44),
		walkDeceleration = acceleration(1.5),
		groundDeceleration = acceleration(6),
		-- Un coup ou un bouclier pris en pleine course glisse 1,9 stud
		actionDeceleration = acceleration(6),
		jumpSquatDeceleration = acceleration(6),
		-- Déplacement au sol (issue #117)
		dashSpeed = speed(54),
		dashHoldTicks = 6,
		dashDeceleration = acceleration(2.8),
		dashTicks = 14,
		dashEndTick = 23,
		dashCarry = 0.75,
		dashFirmTicks = 5,
		dashActionTicks = 20,
		turnFlipTick = 6,
		turnTicks = 12,
		-- Distance donnée par l'animation : elle suit la taille du modèle
		turnRunDistance = animated(198),
		turnRunPeak = 14,
		turnRunFlipTick = 17,
		turnRunTicks = 23,
		brakeDeceleration = acceleration(1.875),
		brakeTicks = 24,
		brakeTurnTick = 5,

		airMaxSpeed = speed(30),
		airAcceleration = acceleration(2),
		airDeceleration = acceleration(0.2),
		-- Les sauts ne gardent pas l'élan : la direction tenue leur donne cette vitesse, au sol comme en l'air
		jumpDriftSpeed = speed(28),
		airJumpRelaunchSpeed = speed(28),

		-- Hauteurs : 1 360 unités (haut), 660 (court), 1 098 (en l'air), soit 15,8, 7,7 et 12,8 studs
		gravity = acceleration(2.4),
		maxFallSpeed = speed(44),
		fastFallSpeed = speed(70),

		jumpSquatTicks = 3,
		jumpSpeed = speed(82),
		shortHopSpeed = speed(57.5),
		-- Propre à ce jeu : l'élan d'un peu moins d'un stud laissé à un saut relâché tard
		jumpReleaseSpeed = speed(19.2),
		airJumpSpeed = speed(73.8),
		airJumps = 1,

		landingTicks = 4,
		fastLandingTicks = 8,

		-- Rig R15 en blocs vu de profil : 1 stud d'épaisseur, 5,2 studs de haut (mesuré en jeu)
		bodyHalfWidth = 0.5,
		bodyHeight = 5.2,

		weight = 100,
	},
	-- « Bacon hair » classique : l'avatar par défaut d'un nouveau compte, corps en blocs. Seul le haut (t-shirt) prend
	-- la couleur du joueur ; peau, cheveux et pantalon sont communs à tous.
	appearance = {
		-- Pal Hair (« Cheveux de pote »), la coiffure dite bacon hair
		hairAccessory = "63690008",
		-- Jean noir, pantalon classique de Roblox
		pants = 382537569,
		skinColor = { 234, 184, 146 },
		legColor = { 60, 62, 70 },
		-- T-shirt à manches longues : torse et bras, mains nues (des blocs d'un stud d'épaisseur cachent l'avant-bras
		-- dans le haut du bras dès que le coude plie : une manche courte se lirait mal)
		playerColorParts = { "UpperTorso", "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm" },
		-- Smile (visage 144075659), le visage classique : son image
		classicFace = "rbxassetid://144080495",
	},
	-- Animations originales des déplacements (docs/animations.md)
	animationSet = "Novice",

	-- Boîtes touchées par les coups, relevées sur la référence (docs/combat.md, « Boîte touchée ») : debout, tronc et tête ;
	-- couché sur le ventre ou sur le dos, le corps entier, tête devant ou derrière. Unités relevées à l'écran : la taille du
	-- modèle y est déjà (`length`, pas `animated`). En garde : tronc et tête, puis chaque jambe. Rognées pour que leur coin le plus loin du
	-- centre de la bulle soit à la distance relevée : elles en dépassent donc sous les mêmes réserves (41 et 35 points, 30 pour la tête)
	hurtboxes = {
		Standing = { front = length(95), back = length(95), height = length(412) },
		Prone = { front = length(268), back = length(168), height = length(225) },
		Supine = { front = length(151), back = length(264), height = length(233) },
		Guarding = {
			front = length(113),
			back = length(55),
			bottom = length(89),
			height = length(406),
			limbs = {
				{ front = length(21), back = length(71), bottom = 0, top = length(159) },
				{ front = length(105), back = length(-13), bottom = length(6), top = length(161) },
			},
		},
	},
	moves = require(ReplicatedStorage.Shared.Characters.Novice.Moves),
	-- Gestes des états de combat (docs/combat.md, « Gestes des états »)
	animations = require(ReplicatedStorage.Shared.Characters.Novice.StateAnimations),
	-- Poses provisoires des mêmes états : le Chud en part, le Novice ne les montre plus que pour un état sans geste.
	-- Éjecté en l'air, étourdi au sol, bouclier levé (et
	-- figé par un coup bloqué), étourdi après une casse du bouclier
	poses = {
		Tumble = {
			Waist = { 20, 0, 0 },
			Neck = { -20, 0, 0 },
			LeftShoulder = { 140, 0, 0 },
			RightShoulder = { -110, 0, 0 },
			LeftHip = { 55, 0, 0 },
			RightHip = { -40, 0, 0 },
			RightKnee = { -50, 0, 0 },
		},
		Stunned = {
			Waist = { 18, 0, 0 },
			Neck = { -15, 0, 0 },
			LeftShoulder = { -35, 0, 0 },
			RightShoulder = { -35, 0, 0 },
		},
		Shield = SHIELD_POSE,
		ShieldStun = SHIELD_POSE,
		-- Sonné : buste penché sur le côté, tête tombante, bras ballants, genoux fléchis
		ShieldBreak = {
			Waist = { 10, 0, 18 },
			Neck = { 30, 0, -20 },
			LeftShoulder = { -10, 0, -20 },
			RightShoulder = { -10, 0, 20 },
			LeftKnee = { -25, 0, 0 },
			RightKnee = { -25, 0, 0 },
		},
		-- Prises (issue #30) : il tient (bras tendus devant lui), il est tenu (recroquevillé, bras ballants), libéré
		-- (recule, bras ouverts)
		Hold = {
			RightShoulder = { 80, 0, 0 },
			LeftShoulder = { 80, 0, 0 },
			RightElbow = { 20, 0, 0 },
			LeftElbow = { 20, 0, 0 },
			Waist = { -8, 0, 0 },
		},
		Held = {
			Waist = { 25, 0, 0 },
			Neck = { 25, 0, 0 },
			LeftShoulder = { 20, 0, -30 },
			RightShoulder = { 20, 0, 30 },
			LeftKnee = { -20, 0, 0 },
			RightKnee = { -20, 0, 0 },
		},
		-- Pendu à un hameçon par la poitrine (Client.HookedPrey, qui bascule aussi son bassin) : tête et bras en arrière, jambes
		-- qui pendent sans toucher le sol
		Hooked = {
			Neck = { 25, 0, 0 },
			LeftShoulder = { -30, 0, -8 },
			RightShoulder = { -45, 0, 8 },
			LeftHip = { 48, 0, 0 },
			RightHip = { 30, 0, 0 },
			LeftKnee = { -85, 0, 0 },
			RightKnee = { -80, 0, 0 },
		},
		GrabRelease = {
			Waist = { -15, 0, 0 },
			LeftShoulder = { 40, 0, -40 },
			RightShoulder = { 40, 0, 40 },
		},
		-- Repoussé par une attaque qui a croisé la sienne (issue #97) : buste rejeté, bras ouverts
		Rebound = {
			Waist = { -15, 0, 0 },
			LeftShoulder = { 40, 0, -40 },
			RightShoulder = { 40, 0, 40 },
		},
		-- Esquive aérienne (groupé, bras croisés), récupération à l'atterrissage (accroupi)
		AirDodge = {
			Waist = { 30, 0, 0 },
			LeftShoulder = { 70, 0, 30 },
			RightShoulder = { 70, 0, -30 },
			LeftHip = { 70, 0, 0 },
			RightHip = { 70, 0, 0 },
			LeftKnee = { -90, 0, 0 },
			RightKnee = { -90, 0, 0 },
		},
		DodgeLand = {
			Waist = { 20, 0, 0 },
			LeftHip = { 40, 0, 0 },
			RightHip = { 40, 0, 0 },
			LeftKnee = { -50, 0, 0 },
			RightKnee = { -50, 0, 0 },
		},
		-- Rebord (issue #22) : accroché (bras tendus au-dessus de la tête, jambes pendantes), remontée (genou sur le
		-- rebord, buste penché), roulade de remontée (groupé), saut depuis le rebord (ramassé avant l'impulsion)
		LedgeHang = {
			LeftShoulder = { 170, 0, 8 },
			RightShoulder = { 170, 0, -8 },
			LeftElbow = { 10, 0, 0 },
			RightElbow = { 10, 0, 0 },
			LeftHip = { 12, 0, 0 },
			RightHip = { -8, 0, 0 },
			LeftKnee = { -20, 0, 0 },
		},
		LedgeClimb = {
			Waist = { 30, 0, 0 },
			RightHip = { 95, 0, 0 },
			RightKnee = { -95, 0, 0 },
			LeftHip = { 10, 0, 0 },
			LeftShoulder = { 70, 0, 0 },
			RightShoulder = { 70, 0, 0 },
		},
		LedgeRoll = {
			Waist = { 35, 0, 0 },
			Neck = { 20, 0, 0 },
			LeftShoulder = { 60, 0, 25 },
			RightShoulder = { 60, 0, -25 },
			LeftHip = { 90, 0, 0 },
			RightHip = { 90, 0, 0 },
			LeftKnee = { -100, 0, 0 },
			RightKnee = { -100, 0, 0 },
		},
		LedgeJump = {
			Waist = { 20, 0, 0 },
			LeftShoulder = { 150, 0, 0 },
			RightShoulder = { 150, 0, 0 },
			LeftHip = { 60, 0, 0 },
			RightHip = { 60, 0, 0 },
			LeftKnee = { -80, 0, 0 },
			RightKnee = { -80, 0, 0 },
		},
		-- Chute impuissante après le gravity coil (issue #29) : bras en l'air (le coil reste dans la main droite),
		-- corps relâché, jambes ballantes
		Helpless = {
			Waist = { -10, 0, 0 },
			Neck = { -20, 0, 0 },
			LeftShoulder = { 165, 0, 25 },
			RightShoulder = { 165, 0, -25 },
			LeftElbow = { 25, 0, 0 },
			RightElbow = { 25, 0, 0 },
			LeftHip = { 15, 0, 0 },
			RightHip = { -10, 0, 0 },
			RightKnee = { -35, 0, 0 },
		},
	},
}

return Novice
