-- Gestes du premier personnage hors de ses coups : coups reçus et éjection ici, défense dans DefenseAnimations,
-- prises dans GrabAnimations, rebord dans LedgeAnimations, chute impuissante dans SpecialAnimations. Clé : état de Shared.Combat.Fighter.States.
-- Même format que les attaques (MoveAnimations) ; clés des poses et signes des angles : Shared.Combat.BodyPose ; choix du
-- moment et des variantes : Shared.Combat.Gesture. Principes relevés sur 12 personnages de référence (docs/combat.md,
-- « Gestes des états ») ; poses et courbes originales.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DefenseAnimations = require(ReplicatedStorage.Shared.Characters.Novice.DefenseAnimations)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local GrabAnimations = require(ReplicatedStorage.Shared.Characters.Novice.GrabAnimations)
local GroundAnimations = require(ReplicatedStorage.Shared.Characters.Novice.GroundAnimations)
local LedgeAnimations = require(ReplicatedStorage.Shared.Characters.Novice.LedgeAnimations)
local SpecialAnimations = require(ReplicatedStorage.Shared.Characters.Novice.SpecialAnimations)
local Stances = require(ReplicatedStorage.Shared.Characters.Novice.Stances)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Pose = Types.BodyPose

local GUARD, FALL = Stances.GUARD, Stances.FALL
local with, aloft = Stances.with, Stances.aloft
-- Rotation d'un corps qui culbute : la simulation la suit pour savoir s'il tombe sur le ventre ou sur le dos
local ROTATION = DownConfig.ROTATION

-- Coup reçu. Petit : le buste claque, les pieds restent. Gros : tout le corps se casse autour du choc, les membres traînent
-- derrière. De face, le buste part en arrière ; de dos, le ventre part en avant.
local FLINCH: Pose = with(GUARD, {
	px = -0.22,
	py = -0.26,
	hip = -10,
	hipy = -4,
	lean = -28,
	twist = -8,
	look = 30,
	looky = 0,
	la = 62,
	lz = 18,
	lel = 46,
	ra = 34,
	rz = 22,
	rel = 60,
	lf = 0.62,
	lh = 0.12,
	lp = 16,
	rf = -0.72,
	rp = -26,
})
local FLINCH_BEHIND: Pose = with(GUARD, {
	px = 0.34,
	py = -0.34,
	hip = 14,
	hipy = 6,
	lean = 34,
	twist = 6,
	look = 34,
	looky = 4,
	la = -34,
	lz = 24,
	lel = 34,
	ra = -58,
	rz = 24,
	rel = 26,
	lf = 0.82,
	rf = -0.5,
	rh = 0.1,
	rp = -48,
})
local REEL: Pose = with(FLINCH, {
	px = -0.62,
	py = -0.5,
	hip = -26,
	lean = -56,
	twist = 6,
	look = 42,
	la = 104,
	lz = 30,
	lel = 16,
	ra = 78,
	rz = 38,
	rel = 20,
	lf = 0.92,
	lh = 0.42,
	lp = 38,
	rf = -0.95,
	rp = -34,
})
local REEL_BEHIND: Pose = with(FLINCH_BEHIND, {
	px = 0.72,
	py = -0.46,
	hip = 40,
	lean = 66,
	look = 52,
	la = -58,
	lz = 34,
	lel = 14,
	ra = -88,
	rz = 38,
	rel = 12,
	lf = 1.1,
	rf = -0.42,
	rh = 0.5,
	rp = -84,
})
-- Frappé par-dessous : tout le corps s'étire vers le haut, le menton d'abord, bras et pieds à la traîne
local UPPERCUT: Pose = with(FLINCH, {
	px = -0.1,
	py = 0.28,
	hip = -8,
	lean = -24,
	twist = 0,
	look = 64,
	la = 26,
	lz = 26,
	lel = 14,
	ra = 6,
	rz = 34,
	rel = 14,
	lf = 0.3,
	lh = 0.24,
	lp = -58,
	rf = -0.3,
	rh = 0.34,
	rp = -66,
})
-- Retombé, encore sonné : un genou près du sol, une main vers l'appui
local DAZED: Pose = {
	px = -0.05,
	py = -0.76,
	hip = 16,
	hipy = -8,
	lean = 40,
	twist = -14,
	look = -26,
	la = 34,
	lz = 14,
	lel = 24,
	ra = 6,
	rz = 14,
	rel = 40,
	lf = 0.72,
	rf = -1.42,
	rp = -70,
}

-- En vol. Plié par le choc, jambes et bras à la traîne devant : le corps bascule sur le dos puis culbute en arrière
local THROWN: Pose = {
	cy = 0.4,
	roll = -34,
	hip = -12,
	lean = 14,
	look = -18,
	la = 104,
	lz = 26,
	lel = 14,
	ra = 84,
	rz = 34,
	rel = 18,
	lt = 74,
	lk = 22,
	lp = 30,
	lo = 6,
	rt = 50,
	rk = 34,
	rp = 6,
	ro = 8,
}
-- Pris de dos : le ventre part devant, bras et jambes à la traîne derrière, puis il culbute en avant
local THROWN_BEHIND: Pose = {
	cy = 0.4,
	roll = 26,
	hip = 8,
	lean = -26,
	look = 46,
	la = -52,
	lz = 34,
	lel = 12,
	ra = -78,
	rz = 40,
	rel = 10,
	lt = -26,
	lk = 46,
	lp = -80,
	lo = 6,
	rt = -50,
	rk = 20,
	rp = -88,
	ro = 8,
}
-- Envoyé vers le haut : une vrille debout, les bras écartés par la rotation
local SPINNING: Pose = {
	py = 0.1,
	lean = -10,
	look = 24,
	la = 20,
	lz = 74,
	lel = 10,
	ra = -10,
	rz = 78,
	rel = 10,
	lt = 14,
	lk = 30,
	lp = -50,
	lo = 12,
	rt = -14,
	rk = 40,
	rp = -70,
	ro = 12,
}

-- Cette méthode permet de décrire un tour complet qui se répète lorsqu'un corps culbute : `channel` va de `from` à
-- `from + turn`, les membres battant entre deux poses.
local function tumbling(
	base: Pose,
	beaten: Pose,
	channel: string,
	from: number,
	turn: number,
	at: number,
	length: number
)
	local keys = {}
	for quarter = 1, 4 do
		local pose = table.clone(if quarter % 2 == 0 then base else beaten)
		pose[channel] = from + turn * quarter / 4
		table.insert(keys, { at = at + length * quarter / 4, pose = pose, ease = "linear" })
	end
	return keys
end

-- Cette méthode permet d'assembler les poses clés d'un vol lorsqu'une entrée est suivie de sa culbute sans fin.
local function flight(entry: { Types.PoseKey }, loop: { Types.PoseKey }): { Types.PoseKey }
	local keys = table.clone(entry)
	table.move(loop, 1, #loop, #keys + 1, keys)
	return keys
end

local FLIGHT: Types.MoveAnimation = {
	legs = "air",
	enter = 2,
	leave = 14,
	whole = true,
	loop = ROTATION.at,
	keys = flight(
		{
			{ at = 1, pose = with(THROWN, { roll = -12, lean = 30 }) },
			{ at = 7, pose = THROWN },
			{ at = ROTATION.at, pose = with(THROWN, { roll = -ROTATION.angle }), ease = "out" },
		},
		tumbling(
			with(THROWN, { roll = -ROTATION.angle }),
			with(THROWN, { la = 78, ra = 116, lt = 46, lk = 40, rt = 76, rk = 24, lean = 4 }),
			"roll",
			-ROTATION.angle,
			-360,
			ROTATION.at,
			ROTATION.turn
		)
	),
}
local FLIGHT_BEHIND: Types.MoveAnimation = {
	legs = "air",
	enter = 2,
	leave = 14,
	whole = true,
	loop = ROTATION.at,
	keys = flight(
		{
			{ at = 1, pose = with(THROWN_BEHIND, { roll = 8, lean = -40 }) },
			{ at = 7, pose = THROWN_BEHIND },
			{ at = ROTATION.at, pose = with(THROWN_BEHIND, { roll = ROTATION.angle }), ease = "out" },
		},
		tumbling(
			with(THROWN_BEHIND, { roll = ROTATION.angle }),
			with(THROWN_BEHIND, { la = -84, ra = -46, lt = -52, lk = 24, rt = -22, rk = 48 }),
			"roll",
			ROTATION.angle,
			360,
			ROTATION.at,
			ROTATION.turn
		)
	),
}
-- Envoyé vers le haut : la vrille ne dure que l'étourdissement, puis il culbute comme les autres (`fall`)
local FLIGHT_UP: Types.MoveAnimation = {
	fall = FLIGHT,
	legs = "air",
	enter = 3,
	leave = 14,
	whole = true,
	loop = 8,
	keys = flight({
		{
			at = 1,
			pose = with(THROWN, { roll = 0, hip = 0, lean = -34, look = 50, lt = 20, rt = -10, lp = -50, rp = -80 }),
		},
		{ at = 8, pose = with(SPINNING, { spin = 60 }) },
	}, tumbling(SPINNING, with(SPINNING, { la = -10, ra = 20, lt = -14, rt = 14 }), "spin", 60, 360, 8, 20)),
}

local FLIGHT_UP_BEHIND = table.clone(FLIGHT_UP)
FLIGHT_UP_BEHIND.fall = FLIGHT_BEHIND
local StateAnimations: { [string]: Types.MoveAnimation } = {
	-- Touché au sol (et figé par l'arrêt sur image), ou retombé avant la fin de son étourdissement
	Stunned = {
		legs = "ground",
		enter = 1,
		keys = {
			{ at = 1, pose = FLINCH },
			{ at = 7, pose = with(FLINCH, { px = -0.28, lean = -32 }), ease = "out" },
			{
				at = 14,
				pose = with(
					GUARD,
					{ px = -0.06, py = -0.38, lean = 20, look = -16, la = 34, lel = 60, ra = -22, rel = 62, rp = -26 }
				),
			},
			{ at = 22, pose = with(GUARD, { py = -0.34, lean = 15, look = -8, rp = -26 }) },
		},
		cases = {
			{
				needs = { "heavy", "upward" },
				animation = {
					legs = "ground",
					enter = 1,
					keys = {
						{ at = 1, pose = UPPERCUT },
						{ at = 10, pose = with(UPPERCUT, { py = 0.36, look = 70 }), ease = "out" },
						{ at = 20, pose = DAZED },
						{ at = 36, pose = with(DAZED, { py = -0.72, lean = 34 }) },
					},
				},
			},
			{
				needs = { "heavy", "behind" },
				animation = {
					legs = "ground",
					enter = 1,
					keys = {
						{ at = 1, pose = REEL_BEHIND },
						{ at = 10, pose = with(REEL_BEHIND, { px = 0.8, lean = 70 }), ease = "out" },
						{ at = 20, pose = DAZED },
						{ at = 36, pose = with(DAZED, { py = -0.72, lean = 34 }) },
					},
				},
			},
			{
				needs = { "heavy" },
				animation = {
					legs = "ground",
					enter = 1,
					keys = {
						{ at = 1, pose = REEL },
						{ at = 10, pose = with(REEL, { px = -0.7, lean = -60 }), ease = "out" },
						{ at = 20, pose = DAZED },
						{ at = 36, pose = with(DAZED, { py = -0.72, lean = 34 }) },
					},
				},
			},
			{
				needs = { "behind" },
				animation = {
					legs = "ground",
					enter = 1,
					keys = {
						{ at = 1, pose = FLINCH_BEHIND },
						{ at = 7, pose = with(FLINCH_BEHIND, { px = 0.4, lean = 37 }), ease = "out" },
						{
							at = 14,
							pose = with(
								GUARD,
								{ px = 0.1, py = -0.37, lean = 6, look = 6, la = 20, ra = -30, rp = -28 }
							),
						},
						{ at = 22, pose = with(GUARD, { py = -0.34, lean = 15, look = -8, rp = -26 }) },
					},
				},
			},
		},
	},
	-- En vol
	Tumble = {
		legs = "air",
		enter = 1,
		whole = true,
		keys = {
			{ at = 1, pose = aloft(FLINCH, { roll = -4, lt = 36, lk = 40, lp = -20, rt = 6, rk = 46, rp = -50 }) },
			{
				at = 8,
				pose = aloft(
					FLINCH,
					{ roll = -14, lean = -32, lt = 48, lk = 44, lp = -14, rt = 18, rk = 52, rp = -44 }
				),
				ease = "out",
			},
			{ at = 20, pose = with(FALL, { lean = 14, look = -14, la = 80, ra = -40, lt = 6, rt = 50 }) },
		},
		cases = {
			{ needs = { "heavy", "upward", "behind" }, animation = FLIGHT_UP_BEHIND },
			{ needs = { "heavy", "upward" }, animation = FLIGHT_UP },
			{ needs = { "heavy", "behind" }, animation = FLIGHT_BEHIND },
			{ needs = { "heavy" }, animation = FLIGHT },
			{
				needs = { "behind" },
				animation = {
					legs = "air",
					enter = 1,
					whole = true,
					keys = {
						{
							at = 1,
							pose = aloft(
								FLINCH_BEHIND,
								{ roll = 4, lt = 20, lk = 50, lp = -50, rt = -26, rk = 56, rp = -80 }
							),
						},
						{
							at = 8,
							pose = aloft(
								FLINCH_BEHIND,
								{ roll = 12, lt = 6, lk = 54, lp = -60, rt = -38, rk = 60, rp = -88 }
							),
							ease = "out",
						},
						{ at = 20, pose = with(FALL, { lean = 20, look = -10, la = 40, ra = -60 }) },
					},
				},
			},
		},
	},
}

for _, state in
	{ "Shield", "ShieldStun", "ShieldDrop", "ShieldBreak", "AirDodge", "DodgeLand", "AttackLand", "Rebound" }
do
	StateAnimations[state] = DefenseAnimations[state]
end
for _, state in { "Hold", "Held", "GrabRelease" } do
	StateAnimations[state] = GrabAnimations[state]
end
for state, animation in LedgeAnimations do
	StateAnimations[state] = animation
end
StateAnimations.Helpless = SpecialAnimations.Helpless
for state, animation in GroundAnimations.states do
	StateAnimations[state] = animation
end

return StateAnimations
