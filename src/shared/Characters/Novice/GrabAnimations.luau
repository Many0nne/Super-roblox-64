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
	px = 0.85,
	py = -0.62,
	hip = 18,
	lean = 34,
	look = 4,
	la = 74,
	lz = -6,
	lel = 8,
	ra = 74,
	rz = -6,
	rel = 8,
	lf = 1.6,
	rf = -0.5,
	rp = -42,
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
-- Projection avant, l'armé : il la tire contre lui, buste tourné et renversé
local HAUL: Pose = with(HOLD, {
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
})
local HAULED: Pose = with(GRIPPED, {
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
})
-- Projection arrière : il passe sous elle, puis tourne, renversé en arrière pour tenir son poids à bout de bras
local SCOOP: Pose = with(HOLD, {
	px = 0.2,
	py = -0.62,
	hip = 6,
	lean = 14,
	look = 10,
	la = 66,
	lel = 26,
	ra = 66,
	rel = 26,
	lf = 0.85,
	rf = -0.7,
	rp = -34,
})
local WHEEL: Pose = {
	px = -0.2,
	py = -0.42,
	hip = -8,
	lean = -16,
	look = 8,
	la = 86,
	lz = -10,
	ra = 86,
	rz = -10,
	lf = 0.42,
	rf = -0.36,
	rp = -24,
}
-- La cible au bout de ses bras : à l'horizontale, tête vers lui, jambes emportées
local STREAMING: Pose = {
	cf = 2,
	px = -1.85,
	py = 0.8,
	hip = 82,
	lean = 80,
	look = 52,
	la = 86,
	lz = 8,
	lel = 10,
	ra = 86,
	rz = 8,
	rel = 10,
	lt = -76,
	lk = 14,
	lp = -80,
	rt = -90,
	rk = 10,
	rp = -90,
}

local GrabAnimations: { [string]: Types.MoveAnimation } = {
	Grab = {
		legs = "ground",
		enter = 4,
		keys = {
			{ at = 4, pose = CLAWS },
			{ at = 5, pose = with(CLAWS, { px = -0.24, la = -32, ra = -32 }) },
			{ at = 6, pose = LUNGE },
			-- Rien pris : les bras se referment sur le vide, puis il se redresse aussitôt
			{
				at = 8,
				pose = with(LUNGE, {
					px = 0.92,
					lean = 39,
					look = -14,
					la = 66,
					lz = -26,
					lel = 30,
					ra = 66,
					rz = -26,
					rel = 30,
				}),
				ease = "out",
			},
			{
				at = 12,
				pose = with(GUARD, { px = 0.3, py = -0.3, lean = 18, twist = -8, la = 48, ra = -10, lf = 0.95 }),
			},
			{ at = 15, pose = GUARD },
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
	-- Projection avant : il la tire contre lui en pivotant, puis la jette à bout de bras
	-- Projection avant : il la tire contre lui en pivotant, puis la jette à bout de bras
	-- Projection avant : il la tire contre lui en pivotant, puis la jette à bout de bras
	-- Projection avant : il la tire contre lui en pivotant, puis la jette à bout de bras
	-- Projection avant : il la tire contre lui en pivotant, puis la jette à bout de bras
	ThrowForward = {
		legs = "ground",
		enter = 3,
		keys = {
			{ at = 7, pose = HAUL },
			{
				at = 13,
				pose = with(HAUL, { px = -0.62, py = -0.5, lean = -26, twist = -18, hipy = -20, rf = -0.92, rp = -28 }),
			},
			{
				at = 14,
				pose = with(
					LUNGE,
					{
						px = 0.9,
						py = -0.46,
						hip = 14,
						lean = 34,
						la = 94,
						ra = 94,
						lz = 4,
						rz = 4,
						lel = 0,
						rel = 0,
						rp = -38,
					}
				),
			},
			{
				at = 17,
				pose = with(
					LUNGE,
					{
						px = 1,
						py = -0.48,
						hip = 14,
						lean = 41,
						la = 102,
						ra = 102,
						lz = 12,
						rz = 12,
						lel = 0,
						rel = 0,
						rp = -40,
					}
				),
				ease = "out",
			},
			{
				at = 21,
				pose = with(
					GUARD,
					{ px = 0.3, py = -0.3, lean = 24, twist = -4, la = 60, lel = 30, ra = 40, rel = 40, lf = 1 }
				),
			},
			{ at = 24, pose = REBOUND },
			{ at = 27, pose = GUARD },
		},
		victim = {
			legs = "air",
			enter = 2,
			keys = {
				{ at = 7, pose = HAULED },
				{
					at = 13,
					pose = with(
						HAULED,
						{ px = 0.72, py = 0.56, lean = 10, look = 4, lt = 38, lk = 64, rt = 24, rk = 70 }
					),
				},
				{
					at = 14,
					pose = with(GRIPPED, {
						px = -0.35,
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
	-- Projection arrière : il passe dessous, l'arrache du sol et tourne deux fois et demie sur ses talons, elle à l'horizontale au bout
	-- de ses bras ; au dernier demi-tour il la hisse au-dessus de lui et la lâche dans son dos. Les deux corps tournent autour de lui
	-- (`cf` de la cible : l'écart du maintien). Poses décrites selon son regard d'avant : il se retourne en la lâchant
	-- Projection arrière : il passe dessous, l'arrache du sol et tourne deux fois et demie sur ses talons, elle à l'horizontale au bout
	-- de ses bras ; au dernier demi-tour il la hisse au-dessus de lui et la lâche dans son dos. Les deux corps tournent autour de lui
	-- (`cf` de la cible : l'écart du maintien). Poses décrites selon son regard d'avant : il se retourne en la lâchant
	-- Projection arrière : il passe dessous, l'arrache du sol et tourne deux fois et demie sur ses talons, elle à l'horizontale au bout
	-- de ses bras ; au dernier demi-tour il la hisse au-dessus de lui et la lâche dans son dos. Les deux corps tournent autour de lui
	-- (`cf` de la cible : l'écart du maintien). Poses décrites selon son regard d'avant : il se retourne en la lâchant
	-- Projection arrière : il passe dessous, l'arrache du sol et tourne deux fois et demie sur ses talons, elle à l'horizontale au bout
	-- de ses bras ; au dernier demi-tour il la hisse au-dessus de lui et la lâche dans son dos. Les deux corps tournent autour de lui
	-- (`cf` de la cible : l'écart du maintien). Poses décrites selon son regard d'avant : il se retourne en la lâchant
	-- Projection arrière : il passe dessous, l'arrache du sol et tourne deux fois et demie sur ses talons, elle à l'horizontale au bout
	-- de ses bras ; au dernier demi-tour il la hisse au-dessus de lui et la lâche dans son dos. Les deux corps tournent autour de lui
	-- (`cf` de la cible : l'écart du maintien). Poses décrites selon son regard d'avant : il se retourne en la lâchant
	ThrowBack = {
		legs = "ground",
		enter = 3,
		leave = 5,
		before = true,
		keys = {
			{ at = 5, pose = SCOOP },
			{
				at = 11,
				pose = with(SCOOP, { px = -0.1, py = -0.66, lean = 2, twist = 16, la = 70, ra = 70, spin = 8 }),
			},
			{
				at = 18,
				pose = with(WHEEL, { py = -0.52, lean = -6, la = 68, ra = 68, lh = 0.3, lp = -30, spin = -180 }),
			},
			{ at = 21.5, pose = with(WHEEL, { lean = -13, la = 80, ra = 80, spin = -270 }), ease = "linear" },
			{ at = 25, pose = with(WHEEL, { rh = 0.35, rp = -30, spin = -360 }), ease = "linear" },
			{ at = 28.5, pose = with(WHEEL, { spin = -450 }), ease = "linear" },
			{ at = 32, pose = with(WHEEL, { lh = 0.35, lp = -20, spin = -540 }), ease = "linear" },
			{ at = 35.25, pose = with(WHEEL, { spin = -630 }), ease = "linear" },
			{
				at = 38.5,
				pose = with(WHEEL, { rh = 0.35, rp = -30, lean = -18, la = 92, ra = 92, spin = -720 }),
				ease = "linear",
			},
			{
				at = 42,
				pose = with(WHEEL, { py = -0.2, lean = -14, look = 20, la = 124, ra = 124, spin = -815 }),
				ease = "linear",
			},
			{
				at = 45,
				pose = with(WHEEL, { py = -0.05, lean = -20, look = 34, la = 152, ra = 152, spin = -900 }),
				ease = "linear",
			},
			-- Lâchée : les bras la suivent
			{
				at = 46,
				pose = with(
					WHEEL,
					{
						px = 0.3,
						py = -0.2,
						hip = 8,
						lean = 8,
						look = 26,
						la = 140,
						ra = 140,
						lf = 0.95,
						rf = -0.7,
						rp = -24,
						spin = -900,
					}
				),
			},
			{
				at = 50,
				pose = with(WHEEL, {
					px = 0.55,
					py = -0.42,
					hip = 12,
					lean = 26,
					look = 12,
					la = 112,
					lz = 10,
					ra = 112,
					rz = 10,
					lf = 1.2,
					rf = -0.65,
					rp = -34,
					spin = -900,
				}),
				ease = "out",
			},
			{
				at = 57,
				pose = with(
					GUARD,
					{
						px = 0.2,
						py = -0.34,
						lean = 20,
						twist = -8,
						la = 66,
						lel = 30,
						ra = 20,
						rel = 40,
						lf = 0.85,
						rp = -28,
						spin = -900,
					}
				),
			},
			{ at = 62, pose = with(REBOUND, { spin = -900 }) },
			{ at = 66, pose = with(GUARD, { spin = -900 }) },
		},
		-- Elle part du plus haut de ses bras, sur le trajet de son éjection
		victim = {
			legs = "air",
			enter = 2,
			leave = 8,
			keys = {
				{
					at = 5,
					pose = with(
						GRIPPED,
						{ px = 0.2, py = 0.1, lean = 6, look = 0, lt = 20, lk = 46, rt = 4, rk = 50, cf = 2 }
					),
				},
				{
					at = 11,
					pose = with(
						STREAMING,
						{
							px = -0.7,
							py = 0.1,
							hip = 30,
							lean = 36,
							look = 24,
							lt = -10,
							lk = 30,
							rt = -24,
							rk = 40,
							spin = 8,
						}
					),
				},
				{
					at = 18,
					pose = with(
						STREAMING,
						{ px = -1.5, py = -0.75, hip = 58, lean = 56, look = 40, lt = -56, rt = -66, spin = -180 }
					),
				},
				{ at = 21.5, pose = with(STREAMING, { py = 0.1, spin = -270 }), ease = "linear" },
				{ at = 25, pose = with(STREAMING, { py = 0.75, spin = -360 }), ease = "linear" },
				{ at = 28.5, pose = with(STREAMING, { py = 0.85, lt = -92, rt = -74, spin = -450 }), ease = "linear" },
				{ at = 32, pose = with(STREAMING, { py = 0.9, spin = -540 }), ease = "linear" },
				{ at = 35.25, pose = with(STREAMING, { py = 0.95, lt = -92, rt = -74, spin = -630 }), ease = "linear" },
				{ at = 38.5, pose = with(STREAMING, { py = 1.25, spin = -720 }), ease = "linear" },
				{
					at = 42,
					pose = with(
						STREAMING,
						{ px = -0.9, py = 2.5, hip = 100, lean = 104, look = 10, lt = -110, rt = -96, spin = -815 }
					),
					ease = "linear",
				},
				{
					at = 45,
					pose = with(
						STREAMING,
						{ px = 0.7, py = 3.1, hip = 126, lean = 132, look = -10, lt = -140, rt = -120, spin = -900 }
					),
					ease = "linear",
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
