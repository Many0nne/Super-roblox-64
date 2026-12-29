-- Prises du premier personnage, à deux corps : chaque geste du teneur porte celui de sa cible (`victim`), aux mêmes ticks.
-- La cible tenue est à 2 studs devant lui (Moves.Grab.holdDistance), tournée vers lui ; la simulation ne la déplace pas avant
-- son départ, c'est donc son corps (`px`, `py`) qui suit les mains. Son avance (`px` positif) la rapproche du teneur.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Stances = require(ReplicatedStorage.Shared.Characters.Novice.Stances)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Pose = Types.BodyPose

local GUARD, REBOUND = Stances.GUARD, Stances.REBOUND
local with = Stances.with

-- Saisie : bras armés aux hanches, puis jetés devant, mains ouvertes à hauteur de poitrine
local CLAWS: Pose = with(GUARD, {
	px = -0.2,
	py = -0.37,
	hipy = 0,
	lean = 2,
	twist = 0,
	look = 0,
	looky = 0,
	la = -26,
	lz = 14,
	lel = 74,
	ra = -26,
	rz = 14,
	rel = 74,
})
local LUNGE: Pose = {
	px = 0.5,
	py = -0.46,
	hip = 14,
	lean = 28,
	look = 2,
	la = 82,
	lz = -6,
	lel = 8,
	ra = 82,
	rz = -6,
	rel = 8,
	lf = 1.15,
	rf = -0.7,
	rp = -38,
}
-- Maintien : campé, les deux mains au col
local HOLD: Pose = {
	px = -0.06,
	py = -0.26,
	hip = 2,
	lean = 6,
	look = 4,
	la = 80,
	lz = -14,
	lel = 14,
	ra = 80,
	rz = -14,
	rel = 14,
	lf = 0.5,
	rf = -0.62,
	rp = -20,
}
-- Tenu : soulevé par le col, il s'agrippe aux poignets, les pieds cherchent le sol
local GRIPPED: Pose = {
	px = 0,
	py = 0.24,
	hip = -4,
	lean = -8,
	look = 22,
	la = 46,
	lz = 8,
	lel = 34,
	ra = 46,
	rz = 8,
	rel = 34,
	lt = 14,
	lk = 34,
	lp = -46,
	rt = -4,
	rk = 26,
	rp = -52,
}
-- Petit coup : le genou droit dans le ventre, sans lâcher
local KNEE: Pose = with(HOLD, {
	px = 0.16,
	py = -0.12,
	hip = -14,
	hipy = 22,
	lean = -6,
	look = -8,
	la = 80,
	lel = 26,
	ra = 80,
	rel = 26,
	lf = 0.35,
	lp = -12,
	rf = 1.36,
	rh = 1.5,
	rp = -46,
})

local GrabAnimations: { [string]: Types.MoveAnimation } = {
	Grab = {
		legs = "ground",
		enter = 4,
		keys = {
			{ at = 5, pose = CLAWS },
			{ at = 6, pose = with(CLAWS, { px = -0.24, la = -32, ra = -32 }) },
			{ at = 7, pose = LUNGE },
			{ at = 10, pose = with(LUNGE, { px = 0.58, lean = 31 }), ease = "out" },
			-- Rien pris : les bras se referment sur le vide, le poids l'emporte devant
			{
				at = 16,
				pose = with(LUNGE, {
					px = 0.62,
					py = -0.54,
					lean = 40,
					look = -20,
					la = 70,
					lz = -30,
					lel = 40,
					ra = 70,
					rz = -30,
					rel = 40,
				}),
			},
			{
				at = 26,
				pose = with(
					GUARD,
					{ px = 0.2, py = -0.25, lean = 20, twist = -6, la = 40, ra = 0, rel = 60, lf = 0.85 }
				),
			},
			{ at = 32, pose = REBOUND },
			{ at = 36, pose = GUARD },
		},
	},
	Hold = {
		legs = "ground",
		enter = 2,
		loop = 1,
		keys = {
			{ at = 1, pose = HOLD },
			{ at = 13, pose = with(HOLD, { px = -0.1, lean = 3, py = -0.3 }) },
			{ at = 25, pose = HOLD },
			{ at = 37, pose = with(HOLD, { px = -0.02, lean = 8, py = -0.24 }) },
			{ at = 49, pose = HOLD },
		},
		-- Il se débat : une jambe puis l'autre
		victim = {
			legs = "air",
			enter = 2,
			loop = 1,
			keys = {
				{ at = 1, pose = GRIPPED },
				{
					at = 13,
					pose = with(
						GRIPPED,
						{ px = 0.1, lean = -14, look = 12, lookz = 8, lt = 46, lk = 60, rt = -26, rk = 40 }
					),
				},
				{ at = 25, pose = GRIPPED },
				{
					at = 37,
					pose = with(
						GRIPPED,
						{ px = 0.02, lean = -4, look = 30, lookz = -8, lt = -22, lk = 36, rt = 40, rk = 58 }
					),
				},
				{ at = 49, pose = GRIPPED },
			},
		},
	},
	Pummel = {
		legs = "ground",
		enter = 2,
		keys = {
			{ at = 3, pose = with(HOLD, { px = -0.2, py = -0.34, hipy = -14, lean = 10, rf = -0.85, rp = -34 }) },
			{ at = 4, pose = with(HOLD, { px = -0.22, py = -0.34, hipy = -16, lean = 11, rf = -0.88, rp = -36 }) },
			{ at = 5, pose = KNEE },
			{ at = 8, pose = with(KNEE, { px = 0.2 }), ease = "out" },
			{ at = 15, pose = HOLD },
		},
		victim = {
			legs = "air",
			enter = 1,
			keys = {
				{ at = 4, pose = GRIPPED },
				{
					at = 5,
					pose = with(GRIPPED, {
						px = -0.34,
						py = 0.42,
						hip = 18,
						lean = 26,
						look = -14,
						la = 66,
						ra = 66,
						lt = 56,
						lk = 24,
						rt = 44,
						rk = 22,
					}),
				},
				{
					at = 8,
					pose = with(GRIPPED, {
						px = -0.4,
						py = 0.46,
						hip = 20,
						lean = 30,
						look = -20,
						la = 64,
						ra = 64,
						lt = 62,
						lk = 26,
						rt = 50,
						rk = 24,
					}),
					ease = "out",
				},
				{ at = 15, pose = GRIPPED },
			},
		},
	},
	-- Projection avant : il la tire contre lui en pivotant, puis la jette à bout de bras
	ThrowForward = {
		legs = "ground",
		enter = 3,
		keys = {
			{
				at = 8,
				pose = with(HOLD, {
					px = -0.5,
					py = -0.4,
					hip = -8,
					hipy = -14,
					lean = -20,
					twist = -12,
					look = 6,
					la = 92,
					lel = 46,
					ra = 88,
					rel = 50,
					lf = 0.62,
					lh = 0.1,
					lp = 14,
					rf = -0.85,
					rp = -24,
				}),
			},
			{
				at = 10,
				pose = with(HOLD, {
					px = -0.56,
					py = -0.44,
					hip = -8,
					hipy = -16,
					lean = -22,
					twist = -14,
					look = 6,
					la = 93,
					lel = 48,
					ra = 89,
					rel = 52,
					lf = 0.62,
					lh = 0.12,
					lp = 16,
					rf = -0.88,
					rp = -26,
				}),
			},
			{
				at = 11,
				pose = with(
					LUNGE,
					{ px = 0.72, lean = 34, la = 94, ra = 94, lz = 4, rz = 4, lel = 0, rel = 0, lf = 1.3 }
				),
			},
			{
				at = 15,
				pose = with(
					LUNGE,
					{ px = 0.82, lean = 40, la = 100, ra = 100, lz = 12, rz = 12, lel = 0, rel = 0, lf = 1.3 }
				),
				ease = "out",
			},
			{
				at = 20,
				pose = with(
					GUARD,
					{ px = 0.3, py = -0.3, lean = 24, twist = -4, la = 60, lel = 30, ra = 40, rel = 40, lf = 1 }
				),
			},
			{ at = 25, pose = REBOUND },
			{ at = 29, pose = GUARD },
		},
		victim = {
			legs = "air",
			enter = 2,
			keys = {
				{
					at = 8,
					pose = with(GRIPPED, {
						px = 0.62,
						py = 0.5,
						lean = 6,
						look = 10,
						la = 60,
						lel = 70,
						ra = 60,
						rel = 70,
						lt = 34,
						lk = 60,
						rt = 20,
						rk = 66,
					}),
				},
				{
					at = 10,
					pose = with(GRIPPED, {
						px = 0.68,
						py = 0.54,
						lean = 8,
						look = 6,
						la = 60,
						lel = 70,
						ra = 60,
						rel = 70,
						lt = 36,
						lk = 62,
						rt = 22,
						rk = 68,
					}),
				},
				{
					at = 11,
					pose = with(GRIPPED, {
						px = -0.1,
						py = 0.4,
						hip = 10,
						lean = 22,
						look = -18,
						la = 92,
						lel = 10,
						ra = 92,
						rel = 10,
						lt = 60,
						lk = 20,
						rt = 46,
						rk = 20,
					}),
				},
			},
		},
	},
	-- Projection arrière : il passe dessous, la soulève à bout de bras et la fait basculer par-dessus lui. L'arrêt sur image la
	-- fige au plus haut, encore dans ses mains
	ThrowBack = {
		legs = "ground",
		enter = 3,
		keys = {
			{
				at = 6,
				pose = with(HOLD, {
					px = 0.3,
					py = -0.6,
					hip = 6,
					lean = 6,
					look = 20,
					la = 100,
					lel = 26,
					ra = 100,
					rel = 26,
					lf = 0.95,
					rf = -1.3,
					rp = -56,
				}),
			},
			{
				at = 11,
				pose = with(HOLD, {
					px = 0.1,
					py = -0.1,
					hip = -12,
					lean = -20,
					look = 40,
					la = 142,
					lel = 10,
					ra = 142,
					rel = 10,
					lf = 0.75,
					rf = -0.7,
					rp = -20,
				}),
			},
			{
				at = 12,
				pose = with(HOLD, {
					px = 0.02,
					py = -0.04,
					hip = -16,
					lean = -26,
					look = 46,
					la = 148,
					lel = 8,
					ra = 148,
					rel = 8,
					lf = 0.72,
					rf = -0.75,
					rp = -18,
				}),
			},
			{
				at = 13,
				pose = with(HOLD, {
					px = -0.06,
					py = -0.02,
					hip = -18,
					lean = -31,
					look = 48,
					la = 154,
					lel = 6,
					ra = 154,
					rel = 6,
					lf = 0.72,
					lp = 6,
					rf = -0.78,
					rp = -18,
				}),
			},
			{
				at = 17,
				pose = with(HOLD, {
					px = -0.42,
					py = -0.26,
					hip = -28,
					lean = -54,
					look = 24,
					la = 216,
					lel = 4,
					ra = 216,
					rel = 4,
					lz = 14,
					rz = 14,
					lf = 0.7,
					lh = 0.3,
					lp = 32,
					rf = -1.05,
					rp = -18,
				}),
				ease = "out",
			},
			{
				at = 24,
				pose = with(
					GUARD,
					{ px = -0.1, py = -0.36, lean = 20, twist = -10, la = 80, lel = 30, ra = 30, rel = 40 }
				),
			},
			{ at = 29, pose = REBOUND },
			{ at = 33, pose = GUARD },
		},
		-- Elle part du plus haut de ses bras, sur le trajet de son éjection (vers le haut et vers lui)
		victim = {
			legs = "air",
			enter = 2,
			leave = 8,
			keys = {
				{
					at = 6,
					pose = with(
						GRIPPED,
						{ px = 0.3, py = 0.3, lean = 4, look = 0, lt = 30, lk = 50, rt = 14, rk = 56 }
					),
				},
				{
					at = 11,
					pose = with(GRIPPED, {
						px = 0.62,
						py = 1.25,
						hip = 26,
						lean = 34,
						look = -10,
						la = 60,
						lel = 40,
						ra = 60,
						rel = 40,
						lt = -20,
						lk = 30,
						rt = -36,
						rk = 34,
					}),
				},
				{
					at = 12,
					pose = with(GRIPPED, {
						px = 0.72,
						py = 1.42,
						hip = 34,
						lean = 44,
						look = -16,
						la = 60,
						lel = 36,
						ra = 60,
						rel = 36,
						lt = -34,
						lk = 24,
						rt = -50,
						rk = 30,
					}),
				},
			},
		},
	},
	-- Tenu par un personnage dont le geste ne dit rien de sa cible
	Held = {
		legs = "air",
		enter = 3,
		loop = 1,
		keys = {
			{ at = 1, pose = GRIPPED },
			{ at = 19, pose = with(GRIPPED, { lean = -14, look = 12, lt = 40, lk = 60, rt = -24, rk = 40 }) },
			{ at = 37, pose = with(GRIPPED, { lean = -4, look = 30, lt = -20, lk = 36, rt = 38, rk = 58 }) },
			{ at = 49, pose = GRIPPED },
		},
	},
	-- Prise finie sans projection : les mains lâchent d'un coup, chacun est repoussé
	GrabRelease = {
		legs = "ground",
		enter = 1,
		stretch = true,
		keys = {
			{
				at = 1,
				pose = with(HOLD, {
					px = -0.2,
					lean = -16,
					look = 14,
					la = 116,
					lz = 34,
					lel = 24,
					ra = 100,
					rz = 38,
					rel = 24,
					lf = 0.62,
					lh = 0.14,
					lp = 18,
				}),
			},
			{
				at = 6,
				pose = with(HOLD, {
					px = -0.34,
					py = -0.4,
					lean = -24,
					look = 18,
					la = 128,
					lz = 44,
					lel = 14,
					ra = 108,
					rz = 48,
					rel = 14,
					lf = 0.6,
					lh = 0.24,
					lp = 24,
					rf = -0.85,
					rp = -24,
				}),
				ease = "out",
			},
			{ at = 11, pose = with(GUARD, { py = -0.38, lean = 18, look = -10, rp = -26 }) },
			{ at = 14, pose = GUARD },
		},
	},
}

return GrabAnimations
