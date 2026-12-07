-- Pistes originales du premier personnage (Novice) : états de déplacement, style vif (poses franches, anticipations
-- courtes, course penchée, garde au repos). Fabriquées par `lune run tools/build-animations.luau Novice`.
-- Conventions des poses (clés, signes des angles) : tools/animations/Builder.luau. Valeurs en degrés et studs.
local Builder = require("./Builder")

type Spec = Builder.Spec

local TAU = 2 * math.pi

-- Cycle de marche : durée à vitesse de lecture 1, avance du pied pendant l'appui, part du cycle où un pied est posé
local WALK = { length = 0.4, stride = 1.7, stance = 0.5 }
-- Cycle de course : foulée longue avec une phase de vol, 4,8 pas par seconde à 24 studs/s
local RUN = { length = 25 / 60, stride = 1.8, stance = 0.18 }

-- Cette méthode permet d'interpoler une courbe de Catmull-Rom lorsqu'un pied suit des points de passage pendant
-- l'oscillation ; `points` : listes {w, valeurs...} triées par w de 0 à 1.
local function spline(points: { { number } }, w: number): { number }
	local index = 1
	while index < #points - 1 and w > points[index + 1][1] do
		index += 1
	end
	local p1, p2 = points[index], points[index + 1]
	local p0 = points[math.max(index - 1, 1)]
	local p3 = points[math.min(index + 2, #points)]
	local s = (w - p1[1]) / (p2[1] - p1[1])
	local result = {}
	for k = 2, #p1 do
		local a, b, c, d = p0[k], p1[k], p2[k], p3[k]
		result[k - 1] = 0.5
			* (2 * b + (-a + c) * s + (2 * a - 5 * b + 4 * c - d) * s * s + (-a + 3 * b - 3 * c + d) * s * s * s)
	end
	return result
end

-- Cette méthode permet de placer un pied dans un cycle de marche ou de course lorsque sa phase est connue (0 : pose
-- du pied) : appui en ligne droite à vitesse constante, puis oscillation le long de `swing`.
local function foot(cycle, swing: { { number } }, u: number): (number, number, number)
	local half = cycle.stride / 2
	if u < cycle.stance then
		return half - cycle.stride * (u / cycle.stance), 0, 0
	end
	local point = spline(swing, (u - cycle.stance) / (1 - cycle.stance))
	return point[1], math.max(point[2], 0), point[3]
end

-- Oscillation de la marche : pointe qui pousse, pied levé bas, retour à plat avant la pose
local WALK_SWING = {
	{ 0, -0.85, 0, 0 },
	{ 0.2, -0.75, 0.22, -30 },
	{ 0.5, 0, 0.45, -5 },
	{ 0.8, 0.85, 0.18, 10 },
	{ 1, 0.85, 0, 0 },
}

-- Oscillation de la course : talon chassé vers les fesses, genou qui monte, jambe qui se déplie puis griffe le sol
local RUN_SWING = {
	{ 0, -0.9, 0, 0 },
	{ 0.12, -1.15, 0.45, -45 },
	{ 0.35, -0.55, 1.25, -55 },
	{ 0.6, 0.55, 1.0, -20 },
	{ 0.82, 1.0, 0.4, 5 },
	{ 1, 0.9, 0, 0 },
}

-- Cette méthode permet de donner la pose de la marche lorsque la phase du cycle est connue (0 : pose du pied gauche).
local function walk(t: number): Spec
	local phase = (t / WALK.length) % 1
	local lf, lh, lp = foot(WALK, WALK_SWING, phase)
	local rf, rh, rp = foot(WALK, WALK_SWING, (phase + 0.5) % 1)
	local swing = math.cos(TAU * phase)
	return {
		py = -0.22 + 0.04 * math.cos(2 * TAU * (phase - 0.25)),
		prx = -5,
		waist_x = -5,
		waist_y = 7 * swing,
		neck_x = 8,
		neck_y = -5 * swing,
		lsh_x = 5 - 30 * swing,
		lel = 30 - 12 * swing,
		rsh_x = 5 + 30 * swing,
		rel = 30 + 12 * swing,
		lf = lf,
		lh = lh,
		lp = lp,
		rf = rf,
		rh = rh,
		rp = rp,
	}
end

-- Cette méthode permet de donner la pose de la course lorsque la phase du cycle est connue (0 : pose du pied gauche) :
-- buste penché, bassin le plus bas au milieu de l'appui, bras qui pompent coudes pliés.
local function run(t: number): Spec
	local phase = (t / RUN.length) % 1
	local lf, lh, lp = foot(RUN, RUN_SWING, phase)
	local rf, rh, rp = foot(RUN, RUN_SWING, (phase + 0.5) % 1)
	local swing = math.cos(TAU * (phase - 0.04))
	return {
		py = -0.24 - 0.1 * math.cos(2 * TAU * (phase - RUN.stance / 2)),
		prx = -6,
		waist_x = -12,
		waist_y = 10 * swing,
		neck_x = 14,
		neck_y = -8 * swing,
		lsh_x = 10 - 70 * swing,
		lsh_z = -8,
		lel = 65 + 15 * swing,
		rsh_x = 10 + 70 * swing,
		rsh_z = 8,
		rel = 65 - 15 * swing,
		lf = lf,
		lh = lh,
		lp = lp,
		rf = rf,
		rh = rh,
		rp = rp,
	}
end

-- Garde : pied gauche devant, pied arrière sur la pointe, poings hauts, buste tourné épaule gauche en avant
local GUARD: Spec = {
	py = -0.34,
	prx = -6,
	pry = -10,
	waist_x = -8,
	waist_y = -20,
	neck_x = 8,
	neck_y = 25,
	lsh_x = 95,
	lsh_z = -5,
	lel = 70,
	lwr = -10,
	rsh_x = 70,
	rsh_z = -15,
	rel = 85,
	rwr = -10,
	lf = 0.6,
	rf = -0.65,
	rp = -15,
}
local IDLE_LENGTH = 0.9

-- Cette méthode permet de donner la pose de repos lorsque le temps dans la boucle est connu : la garde rebondit
-- légèrement sur les jambes, pieds immobiles.
local function idle(t: number): Spec
	local dip = 0.5 - 0.5 * math.cos(TAU * t / IDLE_LENGTH)
	local late = 0.5 - 0.5 * math.cos(TAU * (t / IDLE_LENGTH - 0.12))
	return Builder.with(GUARD, {
		py = GUARD.py - 0.07 * dip,
		waist_x = GUARD.waist_x - 3 * dip,
		neck_x = GUARD.neck_x + 3 * dip,
		lsh_x = GUARD.lsh_x - 5 * late,
		lel = GUARD.lel + 6 * late,
		rsh_x = GUARD.rsh_x - 4 * late,
		rel = GUARD.rel + 5 * late,
	})
end

-- Préparation du saut : accroupi profond, bras jetés en arrière
local CROUCH: Spec = {
	py = -0.82,
	prx = -22,
	waist_x = -18,
	neck_x = 24,
	lsh_x = -70,
	lsh_z = -10,
	lel = 10,
	rsh_x = -65,
	rsh_z = 10,
	rel = 10,
	lf = 0.38,
	rf = -0.32,
}

-- Saut : détente bras gauche au ciel, puis genou gauche qui monte, jambe droite repliée sous le corps
local JUMP_LAUNCH: Spec = {
	py = 0.1,
	waist_x = 4,
	neck_x = -4,
	lsh_x = 160,
	lsh_z = -8,
	lel = 0,
	rsh_x = 140,
	rsh_z = 8,
	rel = 5,
	lhip = -5,
	lknee = -5,
	lankle = -40,
	rhip = -10,
	rknee = -10,
	rankle = -40,
}
local JUMP_RISE: Spec = {
	py = 0.1,
	waist_x = -8,
	neck_x = 8,
	lsh_x = 100,
	lsh_z = -20,
	lel = 10,
	rsh_x = -25,
	rsh_z = 20,
	rel = 40,
	lhip = 75,
	lknee = -105,
	lankle = -5,
	rhip = -5,
	rknee = -70,
	rankle = -30,
}

-- Saut en l'air : salto avant groupé, puis ouverture en ciseaux
local AIR_OPEN: Spec = {
	py = 0.1,
	lsh_x = 150,
	lsh_z = -20,
	lel = 0,
	rsh_x = 150,
	rsh_z = 20,
	rel = 0,
	lhip = -10,
	lknee = -10,
	lankle = -40,
	rhip = -10,
	rknee = -10,
	rankle = -40,
}
local AIR_TUCK: Spec = {
	py = 0.1,
	pcf = 0.3,
	pcy = 0.8,
	waist_x = -25,
	neck_x = -10,
	lsh_x = 70,
	lsh_z = -10,
	lel = 110,
	rsh_x = 70,
	rsh_z = 10,
	rel = 110,
	lhip = 115,
	lknee = -140,
	lankle = -20,
	rhip = 115,
	rknee = -140,
	rankle = -20,
}
local AIR_SPREAD: Spec = {
	py = 0.1,
	pcf = 0.3,
	pcy = 0.8,
	waist_x = 6,
	neck_x = -6,
	lsh_x = 120,
	lsh_z = -30,
	lel = 5,
	rsh_x = -50,
	rsh_z = 25,
	rel = 30,
	lhip = 50,
	lknee = -30,
	lankle = -20,
	rhip = -35,
	rknee = -50,
	rankle = -30,
}
local AIR_JUMP_LENGTH = 0.48
-- Rotation du salto : début, fin (secondes)
local FLIP_START, FLIP_END = 0.03, 0.36

local airJumpPose = Builder.keyed({
	{ t = 0, pose = AIR_OPEN },
	{ t = 0.07, pose = AIR_TUCK, ease = "out" },
	{ t = 0.3, pose = AIR_TUCK },
	{ t = AIR_JUMP_LENGTH, pose = AIR_SPREAD, ease = "out" },
})

-- Cette méthode permet de donner la pose du saut en l'air lorsque le temps depuis l'impulsion est connu : la
-- rotation du salto (un tour vers l'avant) s'ajoute à la pose groupée.
local function airJump(t: number): Spec
	local alpha = math.clamp((t - FLIP_START) / (FLIP_END - FLIP_START), 0, 1)
	return Builder.with(airJumpPose(t), { prx = -360 * alpha * alpha * (3 - 2 * alpha) })
end

-- Chute : bras levés et écartés, jambe gauche repliée, regard vers le sol
local FALL: Spec = {
	waist_x = 4,
	neck_x = -12,
	lsh_x = 140,
	lsh_z = -25,
	lel = 5,
	rsh_x = 120,
	rsh_z = 25,
	rel = 10,
	lhip = 30,
	lknee = -55,
	lankle = -15,
	rhip = -12,
	rknee = -25,
	rankle = -25,
}
local FALL_LENGTH = 0.6

-- Cette méthode permet de donner la pose de chute lorsque le temps dans la boucle est connu : bras et jambes battent
-- légèrement.
local function fall(t: number): Spec
	local beat = math.sin(TAU * t / FALL_LENGTH)
	return Builder.with(FALL, {
		lsh_x = FALL.lsh_x + 8 * beat,
		rsh_x = FALL.rsh_x - 8 * beat,
		lhip = FALL.lhip + 5 * beat,
		rhip = FALL.rhip - 5 * beat,
	})
end

-- Chute rapide : corps gainé, bras plaqués en arrière, pointes tendues vers le sol, tête baissée
local FAST_FALL: Spec = {
	py = 0.05,
	waist_x = -6,
	neck_x = -20,
	lsh_x = -55,
	lsh_z = -12,
	lel = 5,
	rsh_x = -55,
	rsh_z = 12,
	rel = 5,
	lhip = 6,
	lknee = -6,
	lankle = -50,
	rhip = -4,
	rknee = -4,
	rankle = -50,
}
local FAST_FALL_LENGTH = 0.3

-- Cette méthode permet de donner la pose de chute rapide lorsque le temps dans la boucle est connu : le corps vibre
-- à peine, comme dans un piqué.
local function fastFall(t: number): Spec
	local beat = math.sin(TAU * t / FAST_FALL_LENGTH)
	return Builder.with(FAST_FALL, {
		lsh_x = FAST_FALL.lsh_x + 3 * beat,
		rsh_x = FAST_FALL.rsh_x - 3 * beat,
		lankle = FAST_FALL.lankle + 4 * beat,
		rankle = FAST_FALL.rankle - 4 * beat,
	})
end

-- Réception : impact accroupi bras écartés vers le bas, puis remontée vers la garde
local LAND_IMPACT: Spec = {
	py = -0.75,
	prx = -18,
	waist_x = -20,
	neck_x = 22,
	lsh_x = 70,
	lsh_z = -25,
	lel = 30,
	rsh_x = 55,
	rsh_z = 25,
	rel = 30,
	lf = 0.6,
	rf = -0.55,
}
local LAND_RECOVER: Spec = {
	py = -0.55,
	prx = -12,
	waist_x = -14,
	neck_x = 16,
	lsh_x = 90,
	lsh_z = -10,
	lel = 60,
	rsh_x = 70,
	rsh_z = -5,
	rel = 75,
	lf = 0.6,
	rf = -0.6,
	rp = -8,
}

-- Freinage : pied avant planté talon en avant, bassin reculé, buste en arrière, bras qui équilibrent
local SKID_START: Spec = {
	px = -0.15,
	py = -0.45,
	prx = 8,
	waist_x = 8,
	neck_x = -2,
	lsh_x = 60,
	lsh_z = -30,
	lel = 20,
	rsh_x = -50,
	rsh_z = 30,
	rel = 35,
	lf = 0.95,
	lp = 20,
	rf = -0.6,
}
local SKID_HOLD: Spec = {
	px = -0.25,
	py = -0.6,
	prx = 14,
	waist_x = 12,
	neck_x = -4,
	lsh_x = 80,
	lsh_z = -35,
	lel = 20,
	rsh_x = -70,
	rsh_z = 35,
	rel = 35,
	lf = 1.05,
	lp = 25,
	rf = -0.65,
	rp = -10,
}

local clips: { Builder.Clip } = {
	{ name = "Idle", length = IDLE_LENGTH, loop = true, rate = 30, legs = "ik", at = idle },
	{ name = "Walk", length = WALK.length, loop = true, rate = 60, legs = "ik", at = walk },
	{ name = "Run", length = RUN.length, loop = true, rate = 60, legs = "ik", at = run },
	{
		name = "Skid",
		length = 0.06,
		loop = false,
		rate = 60,
		legs = "ik",
		at = Builder.keyed({
			{ t = 0, pose = SKID_START },
			{ t = 0.06, pose = SKID_HOLD, ease = "out" },
		}),
	},
	{
		name = "JumpSquat",
		length = 0.05,
		loop = false,
		rate = 60,
		legs = "ik",
		at = Builder.keyed({
			{ t = 0, pose = Builder.blend(GUARD, CROUCH, 0.5) },
			{ t = 0.05, pose = CROUCH, ease = "out" },
		}),
	},
	{
		name = "Jump",
		length = 0.32,
		loop = false,
		rate = 30,
		legs = "angles",
		at = Builder.keyed({
			{ t = 0, pose = JUMP_LAUNCH },
			{ t = 0.12, pose = Builder.blend(JUMP_LAUNCH, JUMP_RISE, 0.75), ease = "out" },
			{ t = 0.32, pose = JUMP_RISE },
		}),
	},
	{ name = "AirJump", length = AIR_JUMP_LENGTH, loop = false, rate = 60, legs = "angles", at = airJump },
	{ name = "Fall", length = FALL_LENGTH, loop = true, rate = 30, legs = "angles", at = fall },
	{ name = "FastFall", length = FAST_FALL_LENGTH, loop = true, rate = 30, legs = "angles", at = fastFall },
	{
		name = "Land",
		length = 0.1,
		loop = false,
		rate = 60,
		legs = "ik",
		at = Builder.keyed({
			{ t = 0, pose = LAND_IMPACT },
			{ t = 0.1, pose = LAND_RECOVER, ease = "out" },
		}),
	},
}

return {
	clips = clips,
	-- Vitesse au sol à laquelle le pied d'appui ne glisse pas, piste lue à vitesse 1 (avance du pied pendant l'appui
	-- / durée de l'appui) : à reporter dans `groundSpeed` du jeu d'animations
	groundSpeeds = {
		Walk = WALK.stride / (WALK.stance * WALK.length),
		Run = RUN.stride / (RUN.stance * RUN.length),
	},
}
