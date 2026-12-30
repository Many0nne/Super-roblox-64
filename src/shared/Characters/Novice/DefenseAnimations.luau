-- Gestes de défense du premier personnage : bouclier, roulades, esquive aérienne et réceptions. Les roulades sont dans son kit
-- (Moves), le reste dans ses gestes d'états (StateAnimations). Format, clés des poses et principes : voir ces deux modules.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Stances = require(ReplicatedStorage.Shared.Characters.Novice.Stances)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Pose = Types.BodyPose

local GUARD, FALL, REBOUND = Stances.GUARD, Stances.FALL, Stances.REBOUND
local BALL, RISING, STANDING = Stances.BALL, Stances.RISING, Stances.STANDING
local with = Stances.with

-- Bouclier : ramassé derrière ses avant-bras croisés, tout tient dans la bulle
local SHIELD: Pose = {
	px = -0.05,
	py = -0.52,
	hip = 12,
	hipy = -6,
	lean = 28,
	twist = -10,
	look = -10,
	looky = 0,
	la = 70,
	lz = -16,
	lel = 82,
	ra = 58,
	rz = -14,
	rel = 92,
	lf = 0.55,
	rf = -0.72,
	rp = -30,
}
-- Coup bloqué : les bras encaissent, le corps recule derrière eux
local BRACED: Pose = with(SHIELD, {
	px = -0.42,
	py = -0.58,
	hip = 2,
	lean = 10,
	look = -22,
	la = 82,
	lel = 98,
	ra = 72,
	rel = 106,
	lf = 0.5,
	lp = 8,
	rf = -0.95,
	rp = -36,
})

-- Attaque annulée : le choc le renverse en arrière, jambe avant tendue sur le talon, un bras jeté derrière lui ; puis il se
-- tasse, poings devant, pour encaisser la glisse
local JOLTED: Pose = with(GUARD, {
	px = -0.3,
	py = -0.38,
	hip = -6,
	lean = -20,
	twist = -16,
	look = 10,
	la = 34,
	lz = 10,
	lel = 96,
	ra = -66,
	rz = 24,
	rel = 26,
	lf = 1.05,
	lh = 0.1,
	lp = 24,
	rf = -0.5,
	rp = -20,
})
local HUNCHED: Pose = with(GUARD, {
	px = -0.12,
	py = -0.78,
	hip = 14,
	lean = 26,
	twist = -14,
	look = -14,
	la = 58,
	lel = 70,
	ra = 12,
	rel = 98,
	lf = 0.78,
	rf = -0.82,
	rp = -30,
})

-- Casse : soulevé bras en croix, retombé, puis sonné debout, la tête qui tourne
local SHATTERED: Pose = {
	py = 1.15,
	hip = -14,
	lean = -34,
	look = 46,
	la = 128,
	lz = 48,
	lel = 14,
	ra = 112,
	rz = 54,
	rel = 14,
	lf = 0.55,
	lh = 0.95,
	lp = -20,
	rf = -0.45,
	rh = 1.2,
	rp = -60,
}
local DIZZY: Pose = {
	py = -0.36,
	hip = 6,
	lean = 14,
	look = -34,
	la = 14,
	lz = 12,
	lel = 14,
	ra = 4,
	rz = 12,
	rel = 16,
	lf = 0.5,
	rf = -0.5,
	rp = -30,
}

-- Le bouclier, jambes libres : d'où part une roulade
local CROUCHED: Pose = with(SHIELD, { lt = 56, lk = 70, lp = -6, rt = 8, rk = 60, rp = -40 })
for _, key in { "lf", "rf" } do
	CROUCHED[key] = nil
end
-- Esquive aérienne : il se ramasse de profil et pivote sur lui-même, puis se rouvre quand il redevient vulnérable
local TWIST: Pose = {
	hip = 4,
	lean = 22,
	look = -22,
	la = 72,
	lz = -30,
	lel = 78,
	ra = 58,
	rz = -30,
	rel = 88,
	lt = 74,
	lk = 104,
	lp = -30,
	rt = 58,
	rk = 112,
	rp = -40,
}

-- Réception : les jambes plient, une main touche presque le sol
local CROUCH_LAND: Pose = {
	px = 0.1,
	py = -0.76,
	hip = 20,
	hipy = -6,
	lean = 48,
	twist = -14,
	look = -20,
	la = 46,
	lz = 14,
	lel = 20,
	ra = -44,
	rz = 20,
	rel = 24,
	lf = 0.7,
	rf = -1.42,
	rp = -62,
}

local DefenseAnimations: { [string]: Types.MoveAnimation } = {
	Shield = {
		legs = "ground",
		enter = 4,
		loop = 1,
		keys = {
			{ at = 1, pose = SHIELD },
			{ at = 31, pose = with(SHIELD, { py = -0.56, lean = 31, la = 72, ra = 60 }) },
			{ at = 61, pose = SHIELD },
		},
	},
	ShieldStun = {
		legs = "ground",
		enter = 1,
		keys = {
			{ at = 1, pose = BRACED },
			{ at = 6, pose = with(BRACED, { px = -0.5 }), ease = "out" },
			{ at = 14, pose = SHIELD },
		},
	},
	-- Attaque annulée par une autre (issue #97) : renversé, puis tassé pendant la glisse, puis relevé. Étiré sur la durée du recul
	Rebound = {
		legs = "ground",
		enter = 2,
		stretch = true,
		keys = {
			{ at = 1, pose = JOLTED },
			{ at = 3, pose = with(JOLTED, { px = -0.36, lean = -24, ra = -74 }), ease = "out" },
			{ at = 6, pose = HUNCHED },
			{ at = 11, pose = with(HUNCHED, { py = -0.74, lean = 22 }) },
			{ at = 14, pose = with(GUARD, { py = -0.44, lean = 16, rp = -26 }) },
			{ at = 16, pose = GUARD },
		},
	},
	-- Les bras s'ouvrent, il se redresse au-delà de la garde puis s'y pose
	ShieldDrop = {
		legs = "ground",
		enter = 1,
		stretch = true,
		keys = {
			{ at = 1, pose = with(SHIELD, { la = 78, ra = 40, lel = 70, rel = 70 }) },
			{ at = 4, pose = with(REBOUND, { la = 74, lz = 26, lel = 34, ra = 10, rz = 32, rel = 40, look = 8 }) },
			{ at = 8, pose = GUARD },
		},
	},
	ShieldBreak = {
		legs = "ground",
		enter = 1,
		loop = 34,
		keys = {
			{
				at = 1,
				pose = with(
					SHIELD,
					{ py = -0.2, lean = -16, look = 30, la = 120, lz = 40, lel = 30, ra = 104, rz = 46, rel = 30 }
				),
			},
			{ at = 9, pose = SHATTERED, ease = "out" },
			{ at = 13, pose = with(SHATTERED, { py = 1.05, lean = -38 }) },
			{ at = 20, pose = with(CROUCH_LAND, { look = -40 }), ease = "in" },
			{
				at = 34,
				pose = with(
					DIZZY,
					{ px = -0.26, lean = -10, tilt = 12, hipz = 6, look = 14, lookz = 14, la = -6, ra = 6 }
				),
			},
			{
				at = 52,
				pose = with(
					DIZZY,
					{ px = 0.04, lean = 34, tilt = 0, hipz = 0, look = -62, lookz = 0, la = 40, ra = 28 }
				),
			},
			{
				at = 70,
				pose = with(
					DIZZY,
					{ px = 0.26, lean = 22, tilt = -12, hipz = -6, look = -30, lookz = -14, la = 26, ra = -6 }
				),
			},
			{
				at = 88,
				pose = with(
					DIZZY,
					{ px = -0.04, lean = -4, tilt = 0, hipz = 0, look = -14, lookz = 0, la = -10, ra = -14 }
				),
			},
			{
				at = 106,
				pose = with(
					DIZZY,
					{ px = -0.26, lean = -10, tilt = 12, hipz = 6, look = 14, lookz = 14, la = -6, ra = 6 }
				),
			},
		},
	},
	-- Roulade arrière : il s'assoit et culbute sur le dos, sans quitter l'adversaire des yeux au départ ni à l'arrivée. Roulade
	-- avant : son modèle s'est déjà retourné, le geste le garde face à sa course, puis il fait volte-face en se relevant
	DodgeRoll = {
		legs = "air",
		enter = 1,
		leave = 5,
		whole = true,
		keys = {
			{ at = 1, pose = CROUCHED },
			{ at = 4, pose = with(BALL, { roll = -28, lean = 26, look = -40, la = 74, ra = 74 }) },
			{ at = 5, pose = with(BALL, { roll = -58 }) },
			{ at = 17, pose = with(BALL, { roll = -330 }), ease = "linear" },
			{ at = 20, pose = with(RISING, { roll = -360 }), ease = "out" },
			{ at = 26, pose = with(STANDING, { py = -0.22, lean = 6, lt = 34, lk = 36, roll = -360 }) },
			{ at = 30, pose = with(STANDING, { roll = -360 }) },
		},
		cases = {
			{
				needs = { "turned" },
				animation = {
					legs = "air",
					enter = 1,
					leave = 1,
					whole = true,
					before = true,
					keys = {
						{ at = 1, pose = CROUCHED },
						{
							at = 4,
							pose = with(BALL, {
								px = 0.2,
								roll = 26,
								lean = 74,
								la = 96,
								lel = 20,
								ra = 90,
								rel = 24,
								lk = 90,
								rk = 84,
							}),
						},
						{ at = 5, pose = with(BALL, { roll = 58 }) },
						{ at = 17, pose = with(BALL, { roll = 330 }), ease = "linear" },
						{ at = 20, pose = with(RISING, { roll = 360 }), ease = "out" },
						{ at = 27, pose = with(STANDING, { py = -0.36, roll = 360, spin = 176 }) },
						{ at = 30, pose = with(STANDING, { roll = 360, spin = 180 }) },
					},
				},
			},
		},
	},
	AirDodge = {
		legs = "air",
		enter = 4,
		keys = {
			{ at = 1, pose = with(TWIST, { la = 90, ra = 80, lel = 40, rel = 50, lk = 70, rk = 80, spin = 10 }) },
			{ at = 4, pose = with(TWIST, { spin = 60 }) },
			{ at = 24, pose = with(TWIST, { spin = 356 }), ease = "out" },
			{
				at = 31,
				pose = with(FALL, {
					lean = -4,
					look = 4,
					la = 96,
					lz = 40,
					ra = 60,
					rz = 50,
					lt = 30,
					lk = 50,
					rt = 10,
					rk = 60,
					spin = 360,
				}),
				ease = "out",
			},
			{ at = 42, pose = with(FALL, { spin = 360 }) },
		},
	},
	DodgeLand = {
		legs = "ground",
		enter = 3,
		stretch = true,
		keys = {
			{ at = 1, pose = CROUCH_LAND },
			{ at = 4, pose = with(CROUCH_LAND, { py = -0.82, lean = 54 }), ease = "out" },
			{ at = 8, pose = with(REBOUND, { py = -0.22, lean = 6 }) },
			{ at = 10, pose = GUARD },
		},
	},
	-- Récupération d'un coup aérien coupé par le sol, ou de la chute impuissante : même réception, plus appuyée
	AttackLand = {
		legs = "ground",
		enter = 2,
		stretch = true,
		keys = {
			{ at = 1, pose = with(CROUCH_LAND, { ra = 20, rel = 40 }) },
			{ at = 3, pose = with(CROUCH_LAND, { py = -0.82, lean = 58, ra = 24, rel = 40 }), ease = "out" },
			{ at = 7, pose = with(REBOUND, { py = -0.24, lean = 8 }) },
			{ at = 10, pose = GUARD },
		},
	},
}

return DefenseAnimations
