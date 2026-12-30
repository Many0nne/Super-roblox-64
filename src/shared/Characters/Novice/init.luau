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

-- Premier personnage : polyvalent, valeurs réglées pour ce jeu et le stage de test (plateformes à 12 et 22 studs).
-- Repères : le saut haut seul atteint la plateforme basse, saut haut + saut en l'air atteignent la plus haute.
-- Les valeurs mesurées (hauteurs, durées) sont dans docs/movement.md ; `lune run tools/measure-movement.luau` les recalcule.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Characters.Types)

local Novice: Types.Character = {
	id = "Novice",
	portrait = require(ReplicatedStorage.Shared.Characters.Novice.Portrait),
	movement = {
		-- Proportions relevées sur une référence du genre et ramenées à la taille du rig (2026-12-29) : calculs dans
		-- docs/movement.md, « Réglage du 2026-12-29 »
		walkSpeed = 18.77,
		runSpeed = 34.41,
		walkDeceleration = 70.4,
		groundDeceleration = 281.5,
		-- Un coup ou un bouclier pris en pleine course glisse 2,1 studs
		actionDeceleration = 281.5,
		jumpSquatDeceleration = 281.5,
		-- Déplacement au sol de la référence (issue #117) ; ses valeurs en unités sont dans docs/movement.md
		dashSpeed = 42.23,
		dashHoldTicks = 6,
		dashDeceleration = 131.4,
		dashTicks = 14,
		dashEndTick = 23,
		dashCarry = 0.75,
		dashFirmTicks = 5,
		dashActionTicks = 20,
		turnFlipTick = 6,
		turnTicks = 12,
		turnRunDistance = 2.89,
		turnRunPeak = 14,
		turnRunFlipTick = 17,
		turnRunTicks = 23,
		brakeDeceleration = 88,
		brakeTicks = 24,
		brakeTurnTick = 5,

		airMaxSpeed = 23.46,
		airAcceleration = 93.8,
		airDeceleration = 9.38,
		-- Les sauts ne gardent pas l'élan : la direction tenue leur donne cette vitesse, au sol comme en l'air
		jumpDriftSpeed = 21.9,
		airJumpRelaunchSpeed = 21.9,

		-- Hauteurs : 17,7 studs (haut), 8,6 (court), 14,3 (en l'air)
		gravity = 112.6,
		maxFallSpeed = 34.41,
		fastFallSpeed = 54.74,

		jumpSquatTicks = 3,
		jumpSpeed = 64.12,
		shortHopSpeed = 44.96,
		jumpReleaseSpeed = 15,
		airJumpSpeed = 57.7,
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
	-- couché sur le ventre ou sur le dos, le corps entier, tête devant ou derrière
	hurtboxes = {
		Standing = { front = 1.1, back = 1.1, height = 4.8 },
		Prone = { front = 3.1, back = 2, height = 2.6 },
		Supine = { front = 1.8, back = 3.1, height = 2.7 },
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
