-- Gestes du premier personnage au rebord : accroché, remontée, roulade, saut. La simulation place son corps (Shared.Combat.Ledge) :
-- accroché, ses pieds sont à 4,6 studs sous le dessus du bloc, dont le bord est à 0,5 devant lui ; il monte tout droit pendant
-- 60 % de la remontée (30 % de la roulade), puis avance. Les mains restent sur le bord pendant qu'il monte.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Stances = require(ReplicatedStorage.Shared.Characters.Novice.Stances)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Pose = Types.BodyPose

local BALL, RISING, STANDING = Stances.BALL, Stances.RISING, Stances.STANDING
local with = Stances.with

-- Pendu à bout de bras, les yeux sur le bord
local HANG: Pose = {
	px = -0.06,
	py = -0.4,
	hip = -4,
	lean = -5,
	look = 14,
	la = 144,
	lz = -2,
	ra = 144,
	rz = -2,
	lt = -4,
	lk = 14,
	lp = -66,
	rt = -14,
	rk = 26,
	rp = -74,
}
-- Traction : la poitrine à hauteur du bord, les coudes passent au-dessus des mains
local PULL: Pose = {
	px = -0.04,
	hip = 4,
	lean = 14,
	look = 20,
	la = 44,
	lel = 96,
	ra = 44,
	rel = 96,
	lt = 30,
	lk = 70,
	lp = -50,
	rt = -8,
	rk = 40,
	rp = -70,
}
local PRESS: Pose = {
	px = 0.1,
	hip = 24,
	lean = 48,
	look = 4,
	la = -8,
	lel = 44,
	ra = -8,
	rel = 44,
	lt = 40,
	lk = 96,
	lp = -40,
	rt = 84,
	rk = 118,
	rp = -26,
}
-- Un genou sur le dessus, l'autre jambe suit
local KNEEL: Pose = {
	px = 0.5,
	py = -0.7,
	hip = 26,
	lean = 50,
	look = -6,
	la = 24,
	lz = 6,
	lel = 14,
	ra = 24,
	rz = 6,
	rel = 14,
	lt = -34,
	lk = 40,
	lp = -80,
	rt = 86,
	rk = 88,
	rp = 0,
}

local LedgeAnimations: { [string]: Types.MoveAnimation } = {
	-- Le poids tire sur les bras, puis il se balance à peine
	LedgeHang = {
		legs = "air",
		enter = 2,
		loop = 12,
		keys = {
			{
				at = 1,
				pose = with(HANG, { py = -0.58, look = 20, la = 150, ra = 150, lt = 16, lk = 24, rt = 2, rk = 34 }),
			},
			{ at = 12, pose = HANG },
			{ at = 36, pose = with(HANG, { py = -0.44, hip = -7, look = 10, lt = -12, lk = 18, rt = -6, rk = 18 }) },
			{ at = 60, pose = HANG },
		},
	},
	LedgeClimb = {
		legs = "air",
		enter = 2,
		stretch = true,
		whole = true,
		keys = {
			{ at = 1, pose = HANG },
			{ at = 5, pose = PULL },
			{
				at = 11,
				pose = with(
					PRESS,
					{ lean = 34, la = -26, ra = -26, lel = 70, rel = 70, lt = 20, lk = 60, rt = 54, rk = 90 }
				),
			},
			{ at = 16, pose = PRESS },
			{ at = 20, pose = KNEEL },
			{ at = 26, pose = with(RISING, { px = 0.1 }) },
			{ at = 30, pose = with(RISING, { py = -0.6, lean = 28, rt = 4, rk = 76 }) },
		},
	},
	LedgeRoll = {
		legs = "air",
		enter = 2,
		stretch = true,
		whole = true,
		keys = {
			{ at = 1, pose = HANG },
			{ at = 5, pose = PULL },
			{ at = 11, pose = PRESS },
			{ at = 15, pose = with(BALL, { px = 0.4, roll = 40, lean = 62, la = 70, lel = 30, ra = 70, rel = 30 }) },
			{ at = 35, pose = with(BALL, { roll = 326 }), ease = "linear" },
			{ at = 39, pose = with(RISING, { roll = 360 }), ease = "out" },
			{ at = 46, pose = with(STANDING, { py = -0.36, lean = 16, roll = 360 }) },
		},
	},
	-- Six ticks : une traction explosive, puis le saut prend le relais
	LedgeJump = {
		legs = "air",
		enter = 1,
		stretch = true,
		keys = {
			{ at = 1, pose = with(HANG, { py = -0.5, lt = 20, lk = 50, rt = 10, rk = 60 }) },
			{ at = 3, pose = with(PULL, { lt = 60, lk = 96, rt = 40, rk = 100 }) },
			{ at = 6, pose = with(PRESS, { lean = 26, look = 30, la = -30, lel = 20, ra = -30, rel = 20 }) },
		},
	},
}

return LedgeAnimations
