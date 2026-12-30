-- Gestes du premier personnage mis à terre (issue #103) : écrasement, allongé, relevé, roulades au sol, rattrapages, et son attaque
-- de relevé (dans son kit, Moves). `prone` : sur le ventre, tête devant lui ; sinon sur le dos, pieds devant lui. Couché, tout
-- le corps est tourné d'un quart de tour (`roll`) : une cuisse à 90 pointe alors vers le ciel sur le dos, vers le sol sur le
-- ventre, et c'est `px` qui le descend (négatif sur le dos, positif sur le ventre). Le moteur pose le corps sur le sol à chaque image (`contact`). Format, clés des poses et
-- principes : StateAnimations.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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
-- Le choc : tout claque au sol
local BACK_FLAT = with(
	BACK,
	{ lean = 0, look = 26, la = 0, lz = 74, lel = 0, ra = 0, rz = 70, rel = 0, lt = 4, lk = 8, rt = 0, rk = 6 }
)
local PRONE_FLAT = with(
	PRONE,
	{ lean = 0, look = 6, la = 174, lz = 50, lel = 0, ra = 172, rz = 60, rel = 0, lt = 0, lk = 2, rt = 0, rk = 2 }
)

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

-- Cette méthode permet de décrire un écrasement lorsque le corps arrive à plat : les membres claquent, un sursaut, puis plus rien.
local function crash(hit: Pose, flat: Pose, lying: Pose): Types.MoveAnimation
	return {
		legs = "air",
		enter = 1,
		leave = 8,
		contact = "clear",
		keys = {
			{ at = 1, pose = hit },
			{ at = 3, pose = flat, ease = "in" },
			{
				at = 8,
				pose = with(lying, { px = (lying.px or 0) * 0.72, roll = (lying.roll or 0) * 0.94 }),
				ease = "out",
			},
			{ at = 12, pose = flat, ease = "in" },
			{ at = 17, pose = lying },
			{ at = 26, pose = lying },
		},
	}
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

-- Attaque de relevé : appuyé sur les mains, jambes ramassées puis détendues devant, demi-tour, détendues derrière
local COILED: Pose = {
	px = -0.3,
	py = -1.2,
	hip = -4,
	lean = -10,
	look = -6,
	la = -26,
	lz = 16,
	lel = 10,
	ra = -18,
	rz = 16,
	rel = 14,
	lt = 118,
	lk = 128,
	lp = 10,
	rt = 108,
	rk = 122,
	rp = 10,
}
local SCISSOR: Pose = {
	px = 0.8,
	py = -1.02,
	hip = -56,
	lean = -62,
	look = -16,
	la = -20,
	lz = 14,
	ra = -10,
	rz = 14,
	lt = 92,
	lk = 4,
	lp = 74,
	lo = 6,
	rt = 82,
	rk = 6,
	rp = 84,
	ro = 6,
}

-- Cette méthode permet de décrire l'attaque de relevé lorsque l'on sait d'où il part : couché, puis `gathered` au tick 10.
local function sweep(start: Pose, gathered: Pose): Types.MoveAnimation
	return {
		legs = "air",
		enter = 2,
		contact = "laid",
		keys = {
			{ at = 1, pose = start },
			{ at = 10, pose = gathered },
			{ at = 17, pose = COILED },
			{ at = 20, pose = with(COILED, { px = -0.42, lt = 126, rt = 118 }) },
			{ at = 21, pose = SCISSOR },
			{ at = 22, pose = with(SCISSOR, { px = 0.9 }) },
			{ at = 24, pose = with(COILED, { px = -0.1, spin = 90 }) },
			{ at = 26, pose = with(SCISSOR, { spin = 180 }) },
			{ at = 29, pose = with(SCISSOR, { px = 0.9, spin = 184 }), ease = "out" },
			{ at = 37, pose = with(RISING, { spin = 300 }) },
			{ at = 44, pose = with(TALL, { spin = 360 }) },
			{ at = 50, pose = with(STANDING, { spin = 360 }) },
		},
	}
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
	Crash = sided(crash(BACK_HIT, BACK_FLAT, BACK), crash(PRONE_HIT, PRONE_FLAT, PRONE)),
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
	GetUpAttack = sided(sweep(BACK, SEATED), sweep(PRONE, KNEELING)),
}
