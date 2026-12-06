-- Premier personnage : polyvalent, valeurs réglées pour ce jeu et le stage de test (plateformes à 12 et 22 studs).
-- Repères : le saut haut seul atteint la plateforme basse, saut haut + saut en l'air atteignent la plus haute.
-- Les valeurs mesurées (hauteurs, durées) sont dans docs/movement.md ; `lune run tools/measure-movement.luau` les recalcule.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Characters.Types)

local Novice: Types.Character = {
	id = "Novice",
	movement = {
		walkSpeed = 10,
		runSpeed = 24,
		-- Inertie au sol : pleine course en 0,20 s, arrêt en 0,20 s (2,2 studs de glisse)
		groundAcceleration = 120,
		groundDeceleration = 120,
		-- Demi-tour en course : l'élan se perd en 0,13 s (1,4 stud de glisse), puis la course repart aussitôt
		turnDeceleration = 180,
		-- Élan d'un saut en course : la préparation du saut ne freine pas, l'air freine doucement (direction
		-- relâchée, on retombe avec 60 % de la vitesse de course)
		jumpSquatDeceleration = 0,

		-- Contrôle en l'air : 40 % de l'accélération au sol, changement de sens complet en 0,80 s
		airMaxSpeed = 19,
		airAcceleration = 48,
		airDeceleration = 10,
		-- Le saut en l'air annule l'élan contraire à la direction tenue, sans rien donner dans l'autre sens
		airJumpRelaunchSpeed = 0,

		-- Gravité modérée : le saut haut dure près d'une seconde. Les vitesses de saut en découlent, pour des
		-- hauteurs de 13,4 (haut), 5,5 (court) et 11,5 studs (en l'air)
		gravity = 120,
		maxFallSpeed = 45,
		fastFallSpeed = 70,

		jumpSquatTicks = 3,
		jumpSpeed = 57.8,
		shortHopSpeed = 37.4,
		jumpReleaseSpeed = 16,
		airJumpSpeed = 53.5,
		airJumps = 1,

		landingTicks = 4,

		-- Rig R15 en blocs vu de profil : 1 stud d'épaisseur, 5,2 studs de haut (mesuré en jeu)
		bodyHalfWidth = 0.5,
		bodyHeight = 5.2,

		weight = 100,
	},
	-- Animations provisoires : pistes R15 par défaut de Roblox (docs/animations.md)
	animationSet = "DefaultR15",

	-- Boîte touchée par les coups : un peu plus large que le corps des collisions (bras et jambes en mouvement)
	hurtbox = { halfWidth = 0.9, height = 5.2 },
	moves = require(ReplicatedStorage.Shared.Characters.Novice.Moves),
	-- Poses provisoires des états de combat (docs/combat.md) : éjecté en l'air, étourdi au sol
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
	},
}

return Novice
