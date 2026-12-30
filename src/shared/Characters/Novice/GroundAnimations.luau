-- Gestes du premier personnage mis à terre (issue #103) : écrasement, allongé, relevé, roulades au sol, rattrapages, et son attaque
-- de relevé (dans son kit, Moves). `prone` : sur le ventre, tête devant lui ; sinon sur le dos, pieds devant lui. Couché, tout
-- le corps est tourné d'un quart de tour (`roll`) : une cuisse à 90 pointe alors vers le ciel sur le dos, vers le sol sur le
-- ventre, et c'est `px` qui le descend (négatif sur le dos, positif sur le ventre). Le moteur pose le corps sur le sol à chaque image (`contact`). Format, clés des poses et
-- principes : StateAnimations.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MoveAnimation = require(ReplicatedStorage.Shared.Combat.MoveAnimation)
local Stances = require(ReplicatedStorage.Shared.Characters.Novice.Stances)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Pose = Types.BodyPose

local BALL, RISING, STANDING = Stances.BALL, Stances.RISING, Stances.STANDING
local with = Stances.with

-- Allongé sur le dos : genoux levés, bras en croix, tête un peu relevée
local BACK: Pose = {
	px = -1.55,
	roll = -90,
	lean = 7,
	look = 12,
	la = 6,
	lz = 46,
	lel = 10,
	ra = 14,
	rz = 34,
	rel = 26,
	lt = 52,
	lk = 104,
	lp = -4,
	lo = 6,
	rt = 14,
	rk = 26,
	rp = 6,
	ro = 8,
}
-- Allongé sur le ventre : bras devant la tête, un pied encore en l'air
local PRONE: Pose = {
	px = 1.55,
	roll = 90,
	lean = -7,
	look = 22,
	la = 168,
	lz = 24,
	lel = 6,
	ra = 150,
	rz = 62,
	rel = 24,
	lt = -4,
	lk = 34,
	lp = -80,
	lo = 6,
	rt = 2,
	rk = 6,
	rp = -84,
	ro = 8,
}
-- Première image de l'écrasement : le corps est à plat, bras et jambes encore portés par la chute
local BACK_HIT = with(BACK, { la = 74, lel = 20, ra = 58, rel = 30, lt = 74, lk = 40, rt = 50, rk = 34, look = -14 })
local PRONE_HIT =
	with(PRONE, { la = 196, lz = 40, ra = 206, rz = 50, lel = 0, rel = 0, lt = -46, lk = 30, rt = -30, rk = 44 })
-- Rebond sur le dos : les reins remontent, la tête et les bras traînent dessous, les jambes par-dessus
local BACK_AIR = with(BACK, {
	lean = -25,
	look = 58,
	la = -28,
	lz = 58,
	lel = 24,
	ra = -44,
	rz = 48,
	rel = 34,
	lt = 40,
	lk = 58,
	lp = -20,
	rt = 16,
	rk = 40,
	rp = -30,
})
-- Rebond sur le ventre : la poitrine se redresse d'abord, puis il replonge la tête la première, jambes en l'air
local PRONE_ARCH = with(PRONE, {
	hip = -10,
	lean = -52,
	look = 84,
	la = 128,
	lz = 46,
	lel = 14,
	ra = 100,
	rz = 54,
	rel = 24,
	lt = 6,
	lk = 34,
	rt = -14,
	rk = 52,
})
local PRONE_DIVE = with(PRONE, {
	hip = 40,
	lean = 34,
	look = -4,
	la = 158,
	lz = 52,
	lel = 10,
	ra = 146,
	rz = 60,
	rel = 20,
	lt = -34,
	lk = 42,
	rt = -52,
	rk = 30,
})

-- Assis, appuyé sur les mains derrière lui
local SEATED: Pose = {
	px = -0.1,
	py = -1.5,
	hip = -16,
	lean = -22,
	look = 4,
	la = -34,
	lz = 14,
	lel = 6,
	ra = -26,
	rz = 14,
	rel = 8,
	lt = 104,
	lk = 96,
	lp = 0,
	rt = 84,
	rk = 40,
	rp = 30,
}
-- À quatre pattes
local KNEELING: Pose = {
	px = -0.1,
	py = -1.05,
	hip = 58,
	lean = 70,
	look = 0,
	la = 34,
	lz = 10,
	lel = 26,
	ra = 22,
	rz = 10,
	rel = 34,
	lt = 14,
	lk = 96,
	lp = -80,
	rt = -4,
	rk = 80,
	rp = -84,
}
-- Presque debout : il dépasse un peu sa garde avant de s'y poser
local TALL = with(
	STANDING,
	{ py = -0.16, lean = 4, look = 2, la = 52, lel = 60, ra = -24, rel = 56, lt = 28, lk = 30, rt = -6, rk = 26 }
)

-- Hauteur (studs) du point le plus bas du corps à chaque image de l'écrasement, de la première à la 20e, où il retouche le sol :
-- relevée sur deux personnages de référence et ramenée à notre taille (docs/combat.md, « Mis à terre »)
local BACK_BOUNCE =
	{ 0, 0.48, 0.97, 1.05, 0.67, 0.52, 0.5, 0.63, 0.72, 0.77, 0.8, 0.81, 0.83, 0.87, 0.9, 0.78, 0.63, 0.46, 0.27, 0 }
local PRONE_BOUNCE =
	{ 0, 0.1, 0.63, 1.08, 1.53, 1.96, 2.32, 2.59, 2.73, 2.79, 2.83, 2.83, 2.66, 2.47, 2.24, 1.96, 1.46, 0.94, 0.46, 0 }

-- Cette méthode permet de décrire un écrasement lorsque le corps arrive à plat : il claque au sol, décolle, retombe et ne bouge
-- plus. `poses` : poses clés du corps ; `heights` : sa hauteur image par image, qui les découpe toutes.
local function crash(poses: { Types.PoseKey }, heights: { number }): Types.MoveAnimation
	local shape: Types.MoveAnimation = { legs = "air", keys = poses }
	local keys = {}
	for tick = 1, poses[#poses].at do
		local pose = table.clone(MoveAnimation.sample(shape, tick))
		pose.rise = heights[tick] or 0
		table.insert(keys, { at = tick, pose = pose, ease = "linear" })
	end
	return { legs = "air", enter = 1, leave = 8, contact = "laid", keys = keys }
end

-- Cette méthode permet de décrire un corps allongé qui respire, sans fin.
local function lying(pose: Pose, breath: Pose): Types.MoveAnimation
	return {
		legs = "air",
		enter = 2,
		leave = 8,
		contact = "laid",
		loop = 1,
		keys = {
			{ at = 1, pose = pose },
			{ at = 34, pose = with(pose, breath) },
			{ at = 74, pose = pose },
		},
	}
end

-- Cette méthode permet de décrire une roulade au sol lorsqu'il part allongé : il se met en boule, tourne de `from` à `to`
-- (degrés, vers l'avant s'ils montent) entre les ticks `first` et `last`, et se relève en `length` ticks.
local function rolling(
	start: { Types.PoseKey },
	from: number,
	to: number,
	first: number,
	last: number,
	length: number
): Types.MoveAnimation
	local turn = if to > from then 360 else -360
	local keys = table.clone(start)
	table.insert(keys, { at = first, pose = with(BALL, { roll = from }) })
	table.insert(keys, { at = last, pose = with(BALL, { roll = to }), ease = "linear" })
	table.insert(keys, { at = last + 3, pose = with(RISING, { roll = turn }), ease = "out" })
	table.insert(keys, { at = length - 4, pose = with(TALL, { roll = turn }) })
	table.insert(keys, { at = length, pose = with(STANDING, { roll = turn }) })
	return { legs = "air", enter = 3, contact = "laid", keys = keys }
end

-- Cette méthode permet de décrire un rattrapage sur place : il claque les mains au sol, passe par l'appui renversé et retombe
-- accroupi. `turn` : sens du tour (1 vers l'avant).
local function handspring(turn: number): Types.MoveAnimation
	return {
		legs = "air",
		enter = 3,
		contact = "clear",
		keys = {
			{ at = 1, pose = with(BALL, { roll = 96 * turn, la = 150, ra = 150, lel = 20, rel = 20 }) },
			{
				at = 7,
				pose = {
					py = -0.1,
					roll = 184 * turn,
					look = 20,
					la = 176,
					lz = 8,
					lel = 8,
					ra = 172,
					rz = 8,
					rel = 8,
					lt = 8,
					lk = 14,
					lp = -70,
					rt = 24,
					rk = 40,
					rp = -60,
				},
			},
			{ at = 14, pose = with(BALL, { py = 0.35, roll = 322 * turn }), ease = "linear" },
			{ at = 18, pose = with(RISING, { roll = 360 * turn }), ease = "in" },
			{ at = 23, pose = with(TALL, { roll = 360 * turn }) },
			{ at = 26, pose = with(STANDING, { roll = 360 * turn }) },
		},
	}
end

-- Attaque de relevé, préparée au ras du sol, tout le poids à l'opposé de la première frappe. Sur le dos : renversé sur les épaules,
-- genoux contre la poitrine, prêts à se détendre
local COILED_BACK: Pose = {
	px = -0.55,
	py = -1.4,
	hip = -66,
	lean = -76,
	look = -30,
	la = -44,
	lz = 34,
	lel = 52,
	ra = -36,
	rz = 34,
	rel = 60,
	lt = 148,
	lk = 140,
	lp = 40,
	lo = 6,
	rt = 138,
	rk = 134,
	rp = 40,
	ro = 6,
}
-- Sur le ventre : tassé en arrière sur ses talons, poitrine au sol, mains loin devant
local COILED_PRONE: Pose = {
	px = -0.75,
	py = -1.2,
	hip = 62,
	lean = 88,
	look = 14,
	la = 86,
	lz = 12,
	lel = 10,
	ra = 74,
	rz = 14,
	rel = 18,
	lt = 84,
	lk = 146,
	lp = -40,
	lo = 8,
	rt = 70,
	rk = 140,
	rp = -46,
	ro = 8,
}
-- Il passe les jambes sous lui entre ses mains, juste avant de les détendre
local TUCKED: Pose = {
	px = -0.45,
	py = -1.3,
	hip = -24,
	lean = -16,
	look = -10,
	la = 6,
	lz = 18,
	lel = 24,
	ra = 0,
	rz = 18,
	rel = 26,
	lt = 122,
	lk = 138,
	lp = 0,
	rt = 112,
	rk = 134,
	rp = 0,
}
-- La frappe : en appui sur les mains, dos au sol, les deux jambes tendues à hauteur de hanche. `spin` dit de quel côté
local SCISSOR: Pose = {
	px = 1.8,
	py = 0.2,
	hip = -76,
	lean = -104,
	look = -60,
	la = -6,
	lz = 14,
	ra = 4,
	rz = 14,
	llx = 0.4,
	rlx = 0.45,
	lt = 112,
	lk = 3,
	lp = 84,
	lo = 6,
	rt = 106,
	rk = 3,
	rp = 90,
	ro = 6,
}

-- Cette méthode permet de décrire l'attaque de relevé lorsque l'on sait d'où il part : `prepared`, ses poses jusqu'à la frappe, déjà
-- tournées vers l'arrière ; la suite est commune : derrière, puis devant (ordre de la référence, issue #128).
local function sweep(prepared: { Types.PoseKey }): Types.MoveAnimation
	local keys = table.clone(prepared)
	for _, key in
		{
			{ at = 20, pose = with(SCISSOR, { spin = 180 }) },
			{ at = 21, pose = with(SCISSOR, { px = 1.85, spin = 186 }) },
			{
				at = 23,
				pose = with(SCISSOR, { px = 1.2, llx = 0, rlx = 0, lt = 134, lk = 70, rt = 126, rk = 76, spin = 270 }),
			},
			{ at = 25, pose = with(SCISSOR, { spin = 360 }) },
			{ at = 29, pose = with(SCISSOR, { px = 1.85, spin = 364 }), ease = "out" },
			-- Les pieds passent sous lui sans toucher, puis se posent
			{ at = 33, pose = with(RISING, { spin = 366, rise = 0.3 }) },
			{ at = 36, pose = with(RISING, { spin = 362 }) },
			{ at = 43, pose = with(TALL, { spin = 360 }) },
			{ at = 49, pose = with(STANDING, { spin = 360 }) },
		} :: { Types.PoseKey }
	do
		table.insert(keys, key)
	end
	return { legs = "air", enter = 2, contact = "laid", keys = keys }
end

-- Cette méthode permet d'assembler les deux façons d'un geste lorsqu'il dépend du côté où il est couché.
local function sided(back: Types.MoveAnimation, prone: Types.MoveAnimation): Types.MoveAnimation
	local gesture = table.clone(back)
	gesture.cases = { { needs = { "prone" }, animation = prone } }
	return gesture
end

local downRoll = rolling({ { at = 1, pose = BACK } }, -34, 326, 6, 23, 36)
downRoll.cases = {
	{ needs = { "prone", "backward" }, animation = rolling({ { at = 1, pose = PRONE } }, 34, -326, 6, 24, 36) },
	{ needs = { "prone" }, animation = rolling({ { at = 1, pose = PRONE } }, 116, 326, 6, 23, 36) },
	{ needs = { "backward" }, animation = rolling({ { at = 1, pose = BACK } }, -116, -326, 6, 24, 36) },
}
local techRoll = rolling({}, 20, 336, 3, 27, 40)
techRoll.cases = { { needs = { "backward" }, animation = rolling({}, -20, -336, 3, 27, 40) } }

local states: { [string]: Types.MoveAnimation } = {
	Crash = sided(
		crash({
			{ at = 1, pose = BACK_HIT },
			{
				at = 4,
				pose = with(BACK, { lean = 2, look = 20, la = 40, ra = 26, lt = 66, lk = 60, rt = 44, rk = 46 }),
			},
			{ at = 9, pose = BACK_AIR },
			{ at = 16, pose = with(BACK_AIR, { la = -14, ra = -26, lt = 30, rt = 6 }) },
			{
				at = 20,
				pose = with(BACK, { lean = -17, look = 30, la = 4, lz = 70, ra = 0, rz = 66, lt = 34, lk = 40 }),
			},
			{
				at = 22,
				pose = with(BACK, { lean = -4, look = 30, lz = 72, rz = 66, lt = 20, lk = 34, rt = 4, rk = 10 }),
			},
			{ at = 25, pose = BACK },
			{ at = 26, pose = BACK },
		}, BACK_BOUNCE),
		crash({
			{ at = 1, pose = PRONE_HIT },
			{ at = 7, pose = PRONE_ARCH, ease = "out" },
			{ at = 11, pose = with(PRONE_ARCH, { hip = 8, lean = -32, look = 60, la = 138, ra = 112 }) },
			{ at = 16, pose = with(PRONE_DIVE, { hip = 34, lean = 20, look = 14 }) },
			{ at = 20, pose = PRONE_DIVE },
			{ at = 22, pose = with(PRONE_DIVE, { hip = 26, lean = 14, look = 10, lt = -24, rt = -38 }) },
			{ at = 25, pose = PRONE, ease = "in" },
			{ at = 26, pose = PRONE },
		}, PRONE_BOUNCE)
	),
	Downed = sided(
		lying(BACK, { lean = 11, look = 8, la = 10, ra = 20, lt = 56 }),
		lying(PRONE, { lean = -12, look = 28, la = 164, ra = 146, lk = 44 })
	),
	GetUp = sided({
		legs = "air",
		enter = 2,
		contact = "laid",
		keys = {
			{ at = 1, pose = BACK },
			{ at = 8, pose = SEATED },
			{ at = 15, pose = with(RISING, { py = -0.95, lean = 34 }) },
			{ at = 19, pose = RISING },
			{ at = 26, pose = TALL },
			{ at = 30, pose = STANDING },
		},
	}, {
		legs = "air",
		enter = 2,
		contact = "laid",
		keys = {
			{ at = 1, pose = PRONE },
			{ at = 9, pose = KNEELING },
			{ at = 15, pose = with(RISING, { py = -0.95, lean = 58, la = 30, ra = 20 }) },
			{ at = 19, pose = RISING },
			{ at = 26, pose = TALL },
			{ at = 30, pose = STANDING },
		},
	}),
	DownRoll = downRoll,
	Tech = sided(handspring(-1), handspring(1)),
	TechRoll = techRoll,
}

return {
	states = states,
	GetUpAttack = sided(
		sweep({
			{ at = 1, pose = BACK },
			{ at = 8, pose = with(COILED_BACK, { lean = -68, hip = -56, lt = 128, rt = 116, spin = 20 }) },
			{ at = 15, pose = with(COILED_BACK, { spin = 110 }) },
			{ at = 19, pose = with(COILED_BACK, { py = -0.9, lean = -92, lt = 156, rt = 146, spin = 176 }) },
		}),
		sweep({
			{ at = 1, pose = PRONE },
			{ at = 8, pose = with(COILED_PRONE, { px = -0.3, hip = 76, lt = 50, lk = 110, rt = 30, rk = 96 }) },
			{ at = 13, pose = with(COILED_PRONE, { spin = 50 }) },
			{ at = 16, pose = with(TUCKED, { spin = 120 }) },
			{ at = 19, pose = with(COILED_BACK, { py = -0.9, lean = -92, lt = 156, rt = 146, spin = 176 }) },
		})
	),
}
