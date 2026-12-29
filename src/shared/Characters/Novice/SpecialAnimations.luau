-- Gestes des spéciaux haut et bas du premier personnage, et de sa chute impuissante (la Fusée est dans MoveAnimations). Tous
-- deux se jouent au sol comme en l'air. Format, clés des poses et principes : voir MoveAnimations.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Stances = require(ReplicatedStorage.Shared.Characters.Novice.Stances)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Pose = Types.BodyPose

local GUARD, FALL, REBOUND = Stances.GUARD, Stances.FALL, Stances.REBOUND
local with, aloft = Stances.with, Stances.aloft

-- Gravity coil : ramassé, le ressort comprimé contre la hanche, puis tout le corps s'étire sous le bras qui le brandit
local COILED: Pose = {
	px = -0.1,
	py = -0.62,
	hip = 16,
	hipy = -10,
	lean = 42,
	twist = -20,
	look = 6,
	la = 38,
	lz = 12,
	lel = 40,
	ra = -72,
	rz = 14,
	rel = 6,
	lf = 0.55,
	rf = -0.8,
	rp = -34,
}
local SOAR: Pose = {
	py = 0.12,
	hip = -4,
	hipy = 14,
	lean = -8,
	twist = 22,
	look = 36,
	la = -18,
	lz = 14,
	lel = 14,
	ra = 176,
	rz = -4,
	rel = 2,
	lt = -4,
	lk = 14,
	lp = -78,
	rt = -20,
	rk = 26,
	rp = -86,
}
-- Suspendu au ressort, assis dans le vide : il redescend sans pouvoir rien faire
local DRIFT: Pose = {
	hip = -20,
	lean = -4,
	twist = 8,
	look = -20,
	la = 74,
	lz = 30,
	lel = 24,
	ra = 168,
	rz = -4,
	rel = 8,
	lt = 58,
	lk = 62,
	lp = -20,
	rt = 38,
	rk = 74,
	rp = -46,
}

-- Bombe : levée à deux mains devant lui, puis posée à ses pieds, et il s'en écarte
local OFFERED: Pose = {
	px = -0.12,
	py = -0.22,
	lean = -4,
	look = -10,
	la = 26,
	lz = -6,
	lel = 64,
	ra = 26,
	rz = -6,
	rel = 64,
	rwr = 10,
	lwr = 10,
	lf = 0.5,
	rf = -0.65,
	rp = -26,
}
local SET_DOWN: Pose = {
	px = -0.6,
	py = -0.7,
	hip = 22,
	lean = 40,
	look = -30,
	la = 10,
	lz = -6,
	lel = 25,
	ra = 10,
	rz = -6,
	rel = 25,
	lf = 0.15,
	rf = -1.5,
	rp = -62,
}
local RECOILED: Pose = with(GUARD, {
	px = -0.4,
	py = -0.36,
	hip = -4,
	lean = -14,
	twist = -10,
	look = -16,
	la = 84,
	lz = 20,
	lel = 50,
	ra = 58,
	rz = 24,
	rel = 60,
	lf = 0.4,
	lh = 0.14,
	lp = 16,
	rf = -0.95,
	rp = -30,
})

-- Suite du coil une fois lancé : la même au sol et en l'air, il a décollé
local function rising(first: Pose, last: Pose): { Types.PoseKey }
	return {
		{ at = 3, pose = first },
		{ at = 4, pose = last },
		{ at = 5, pose = SOAR },
		{ at = 11, pose = with(SOAR, { py = 0.2, lean = -11, look = 40, lt = -10, rt = -28 }), ease = "out" },
		{
			at = 20,
			pose = with(SOAR, {
				py = 0.06,
				lean = -4,
				look = 14,
				la = 40,
				lz = 26,
				lt = 24,
				lk = 44,
				lp = -50,
				rt = 4,
				rk = 54,
				rp = -70,
			}),
		},
		{ at = 34, pose = DRIFT },
	}
end

local SpecialAnimations: { [string]: Types.MoveAnimation } = {
	SpecialUp = {
		legs = "ground",
		enter = 2,
		leave = 1,
		keys = {
			{ at = 3, pose = COILED },
			{ at = 4, pose = with(COILED, { py = -0.68, lean = 46, ra = -80 }) },
			-- Encore au sol une image : il décolle au tick 5
			{
				at = 5,
				pose = with(COILED, {
					py = 0.1,
					hip = 0,
					lean = -6,
					twist = 16,
					look = 34,
					la = -10,
					ra = 170,
					rz = 0,
					rel = 4,
					lf = 0.15,
					lp = -60,
					rf = -0.2,
					rp = -64,
				}),
			},
			{ at = 34, pose = GUARD },
		},
		cases = {
			{
				needs = { "air" },
				animation = {
					legs = "air",
					enter = 2,
					leave = 1,
					keys = rising(
						aloft(COILED, { py = -0.2, lt = 96, lk = 108, lp = -20, rt = 62, rk = 116, rp = -50 }),
						aloft(COILED, {
							py = -0.26,
							lean = 46,
							ra = -80,
							lt = 100,
							lk = 112,
							lp = -20,
							rt = 66,
							rk = 120,
							rp = -50,
						})
					),
				},
			},
		},
	},
	-- Chute impuissante : il se balance sous le ressort
	Helpless = {
		legs = "air",
		enter = 6,
		loop = 1,
		keys = {
			{ at = 1, pose = DRIFT },
			{ at = 15, pose = with(DRIFT, { hip = -28, lean = -12, la = 92, lt = 74, lk = 50, rt = 54, rk = 60 }) },
			{ at = 29, pose = DRIFT },
			{ at = 43, pose = with(DRIFT, { hip = -10, lean = 4, la = 54, lt = 42, lk = 72, rt = 20, rk = 84 }) },
			{ at = 57, pose = DRIFT },
		},
	},
	SpecialDown = {
		legs = "ground",
		enter = 3,
		keys = {
			{ at = 4, pose = OFFERED },
			{ at = 8, pose = SET_DOWN, ease = "in" },
			{ at = 9, pose = SET_DOWN },
			{ at = 11, pose = with(SET_DOWN, { la = 34, lz = 14, lel = 20, ra = 30, rz = 16, rel = 20 }) },
			{ at = 16, pose = RECOILED, ease = "out" },
			{ at = 20, pose = with(RECOILED, { px = -0.34, lean = -10 }) },
			{ at = 26, pose = GUARD },
		},
		cases = {
			{
				needs = { "air" },
				animation = {
					legs = "air",
					enter = 4,
					keys = {
						{
							at = 4,
							pose = aloft(OFFERED, { py = 0, lt = 60, lk = 76, lp = -20, rt = 24, rk = 80, rp = -50 }),
						},
						{
							at = 8,
							pose = aloft(SET_DOWN, { lt = 50, lk = 110, lp = -50, rt = -30, rk = 70, rp = -90 }),
							ease = "in",
						},
						{
							at = 9,
							pose = aloft(SET_DOWN, { lt = 50, lk = 110, lp = -50, rt = -30, rk = 70, rp = -90 }),
						},
						{
							at = 11,
							pose = aloft(SET_DOWN, {
								py = -0.5,
								la = 34,
								lz = 14,
								lel = 20,
								ra = 30,
								rz = 16,
								rel = 20,
								lt = 54,
								lk = 106,
								lp = -46,
								rt = -20,
								rk = 74,
								rp = -84,
							}),
						},
						{
							at = 17,
							pose = aloft(
								RECOILED,
								{ py = 0.1, lt = 66, lk = 60, lp = -10, rt = 34, rk = 72, rp = -36 }
							),
							ease = "out",
						},
						{ at = 26, pose = FALL },
					},
				},
			},
		},
	},
}
-- La garde remonte par un léger dépassement, comme après une attaque
table.insert(SpecialAnimations.SpecialDown.keys, 7, { at = 23, pose = REBOUND })

return SpecialAnimations
