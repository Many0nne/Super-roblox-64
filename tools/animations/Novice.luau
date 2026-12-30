-- Pistes originales du premier personnage (Novice) : états de déplacement, tempérament équilibré (rebondi, lisible, poses
-- franches et tenues). Fabriquées par `lune run tools/build-animations.luau Novice`.
-- Conventions des poses (clés, signes des angles) : tools/animations/Builder.luau. Valeurs en degrés et studs.
-- La caméra voit le côté droit du personnage : la silhouette se construit d'abord avec le bras et la jambe droits.
-- Durées et principes tirés de 12 personnages de référence : docs/animations.md, « Référence d'animation ».
local Builder = require("./Builder")
local Rig = require("./Rig")

type Spec = Builder.Spec

local TAU = 2 * math.pi
-- Durée d'une image à 60 par seconde : les pistes se calent sur les ticks de la simulation
local FRAME = 1 / 60

-- Cycle de marche : durée à vitesse de lecture 1, avance de la semelle pendant l'appui, part du cycle où un pied est
-- posé (plus de la moitié : les deux pieds touchent le sol quand les jambes sont en compas)
local WALK = { length = 27 * FRAME, stride = 2.95, stance = 0.52 }
-- Cycle de course : 4,8 pas par seconde, appuis très courts entre deux envols ; l'avance pendant l'appui donne au
-- pied posé un recul de 34,41 studs/s : lue au rythme de la vitesse au sol, la piste ne le fait pas glisser
local RUN = { length = 25 * FRAME, stride = 1.9, stance = 0.1325 }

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

-- Cette méthode permet de placer un pied dans le cycle de course lorsque sa phase est connue (0 : pose
-- du pied) : appui en ligne droite à vitesse constante, puis oscillation le long de `swing`.
local function foot(cycle, swing: { { number } }, u: number): (number, number, number)
	local half = cycle.stride / 2
	if u < cycle.stance then
		return half - cycle.stride * (u / cycle.stance), 0, 0
	end
	local point = spline(swing, (u - cycle.stance) / (1 - cycle.stance))
	return point[1], math.max(point[2], 0), point[3]
end

-- Marche : inclinaison du pied à la pose (talon) et au lever (pointe), et décalage de la foulée vers l'arrière
local WALK_HEEL, WALK_TOE, WALK_SHIFT = 20, -45, -0.16

-- Cette méthode permet de placer la cheville d'un pied qui se déroule lorsque sa semelle reste fixée au sol : elle tourne
-- autour du talon (inclinaison positive) ou de la pointe (négative). `x` : la cheville si le pied était à plat.
local function rolled(x: number, pitch: number): number
	local angle, half, sole = math.rad(pitch), Rig.FOOT_HALF_LENGTH, Rig.ANKLE_TO_SOLE
	local pivot = if pitch > 0 then -half else half
	return x + pivot - pivot * math.cos(angle) - sole * math.sin(angle)
end

local WALK_FRONT = rolled(WALK.stride / 2 + WALK_SHIFT, WALK_HEEL)
local WALK_BACK = rolled(-WALK.stride / 2 + WALK_SHIFT, WALK_TOE)
-- Oscillation de la marche : pointe qui quitte le sol en dernier, pied levé bas, talon qui se présente loin devant
local WALK_SWING = {
	{ 0, WALK_BACK, 0, WALK_TOE },
	{ 0.2, WALK_BACK + 0.15, 0.22, -55 },
	{ 0.5, 0.05, 0.36, -20 },
	{ 0.8, WALK_FRONT - 0.05, 0.2, 15 },
	{ 1, WALK_FRONT, 0, WALK_HEEL },
}

-- Cette méthode permet de placer un pied dans le cycle de marche lorsque sa phase est connue (0 : pose du talon) : la
-- semelle recule à vitesse constante, le pied se pose à plat puis se déroule jusqu'à la pointe.
local function walkFoot(u: number): (number, number, number)
	if u >= WALK.stance then
		local point = spline(WALK_SWING, (u - WALK.stance) / (1 - WALK.stance))
		return point[1], math.max(point[2], 0), point[3]
	end
	local a = u / WALK.stance
	local pitch = WALK_HEEL * math.max(1 - a / 0.25, 0) + WALK_TOE * math.max((a - 0.5) / 0.5, 0) ^ 1.5
	return rolled(WALK.stride * (0.5 - a) + WALK_SHIFT, pitch), 0, pitch
end

-- Oscillation de la course : talon chassé derrière pendant l'envol, genou qui passe, jambe lancée loin devant puis posée
local RUN_SWING = {
	{ 0, -0.95, 0, 0 },
	{ 0.08, -1.3, 0.25, -45 },
	{ 0.22, -1.42, 0.68, -75 },
	{ 0.5, -0.1, 0.85, -40 },
	{ 0.74, 1.18, 0.6, 10 },
	{ 0.88, 1.16, 0.22, 12 },
	{ 1, 0.95, 0, 0 },
}

-- Cette méthode permet de donner la pose de la marche lorsque la phase du cycle est connue (0 : pose du pied gauche) :
-- buste à 13°, jambes en compas et corps haut à la pose du talon, corps bas quand les pieds se croisent.
local function walk(t: number): Spec
	local phase = (t / WALK.length) % 1
	local lf, lh, lp = walkFoot(phase)
	local rf, rh, rp = walkFoot((phase + 0.5) % 1)
	local swing = math.cos(TAU * phase)
	local dip = 0.5 - 0.5 * math.cos(2 * TAU * (phase - 0.02))
	return {
		py = -0.37 - 0.26 * dip,
		prx = -5,
		waist_x = -8 - 3 * dip,
		waist_y = 10 * swing,
		neck_x = 8 + 3 * dip,
		neck_y = -8 * swing,
		lsh_x = 8 - 42 * swing,
		lel = 40 - 12 * swing,
		rsh_x = 8 + 42 * swing,
		rel = 40 + 12 * swing,
		lf = lf,
		lh = lh,
		lp = lp,
		rf = rf,
		rh = rh,
		rp = rp,
	}
end

-- Phase de la course au milieu de l'appui gauche (corps écrasé) et au milieu de l'envol qui suit (corps au plus haut)
local RUN_SQUASH = RUN.stance / 2
local RUN_FLIGHT = RUN_SQUASH + 0.25

-- Cette méthode permet de donner la pose de la course lorsque la phase du cycle est connue (0 : pose du pied gauche) :
-- buste à 32°, regard devant, deux rebonds nets par cycle, épaules et bras en opposition, à leur extrême en plein envol.
local function run(t: number): Spec
	local phase = (t / RUN.length) % 1
	local lf, lh, lp = foot(RUN, RUN_SWING, phase)
	local rf, rh, rp = foot(RUN, RUN_SWING, (phase + 0.5) % 1)
	local swing = math.cos(TAU * (phase - RUN_FLIGHT))
	local dip = 0.5 + 0.5 * math.cos(2 * TAU * (phase - RUN_SQUASH))
	return {
		py = -0.03 - 0.55 * dip,
		prx = -10,
		waist_x = -20 - 5 * dip,
		waist_y = -18 * swing,
		neck_x = 22 + 5 * dip,
		neck_y = 16 * swing,
		lsh_x = 15 + 65 * swing,
		lsh_z = -6,
		lel = 50,
		rsh_x = 15 - 65 * swing,
		rsh_z = 6,
		rel = 50,
		lf = lf,
		lh = lh,
		lp = lp,
		rf = rf,
		rh = rh,
		rp = rp,
	}
end

-- Garde : pied gauche devant, pied arrière sur la pointe, buste ouvert vers la caméra ; le poing gauche mène à hauteur
-- de poitrine, avant-bras relevé, le coude droit est tiré derrière le dos
local GUARD: Spec = {
	py = -0.3,
	prx = -5,
	pry = -10,
	waist_x = -7,
	waist_y = -18,
	neck_x = 8,
	neck_y = 22,
	lsh_x = 56,
	lsh_z = -5,
	lel = 76,
	rsh_x = -28,
	rsh_z = 8,
	rel = 68,
	lf = 0.6,
	rf = -0.65,
	rp = -15,
}
local IDLE_LENGTH = 50 * FRAME

-- Cette méthode permet de donner la pose de repos lorsque le temps dans la boucle est connu : le corps rebondit sur les
-- jambes, pieds immobiles, la tête et les bras suivent avec un temps de retard. La boucle part de la garde.
local function idle(t: number): Spec
	local phase = t / IDLE_LENGTH
	local dip = 0.5 - 0.5 * math.cos(TAU * phase)
	-- Retard nul au début de la boucle, pour que la garde des remontées s'y raccorde sans saut
	local late = 0.5 - 0.5 * math.cos(TAU * (phase - 0.12 * math.sin(math.pi * phase)))
	return Builder.with(GUARD, {
		py = GUARD.py - 0.24 * dip,
		waist_x = GUARD.waist_x - 5 * dip,
		neck_x = GUARD.neck_x + 6 * late,
		lsh_x = GUARD.lsh_x - 8 * late,
		lel = GUARD.lel + 4 * late,
		rsh_x = GUARD.rsh_x + 14 * late,
		rel = GUARD.rel - 8 * late,
	})
end

-- Préparation du saut : accroupi profond, bras jetés en arrière, regard déjà levé
local CROUCH: Spec = {
	py = -0.86,
	prx = -20,
	waist_x = -24,
	neck_x = 34,
	lsh_x = -55,
	lsh_z = -10,
	lel = 10,
	rsh_x = -75,
	rsh_z = 10,
	rel = 10,
	lf = 0.38,
	rf = -0.32,
}

-- Chute : buste un peu penché, regard vers le sol, bras soulevés par l'air devant et derrière, jambes qui traînent
local FALL: Spec = {
	waist_x = -9,
	neck_x = -15,
	lsh_x = 80,
	lsh_z = -12,
	lel = 12,
	rsh_x = -74,
	rsh_z = 16,
	rel = 12,
	lhip = -10,
	lknee = -32,
	lankle = -30,
	rhip = 56,
	rknee = -78,
	rankle = -20,
}
local FALL_LENGTH = 16 * FRAME

-- Cette méthode permet de donner la pose de chute lorsque le temps dans la boucle est connu : le corps est presque figé,
-- seul le bras droit bat.
local function fall(t: number): Spec
	local beat = math.sin(TAU * t / FALL_LENGTH)
	return Builder.with(FALL, {
		lsh_x = FALL.lsh_x + 3 * beat,
		rsh_x = FALL.rsh_x + 13 * beat,
		rel = FALL.rel + 8 * beat,
		rhip = FALL.rhip + 2 * beat,
	})
end

-- Saut avant : détente d'une image, puis une silhouette en opposition tenue jusqu'au sommet : poing gauche levé, genou
-- droit haut, bras droit et jambe gauche tendus derrière. Elle se déplie dans la pose de chute.
local JUMP_LAUNCH: Spec = {
	py = 0.1,
	waist_x = 6,
	neck_x = 4,
	lsh_x = 140,
	lsh_z = -8,
	rsh_x = 20,
	rsh_z = 10,
	rel = 10,
	lhip = -12,
	lknee = -5,
	lankle = -45,
	rhip = 15,
	rknee = -25,
	rankle = -40,
}
local JUMP_RISE: Spec = {
	py = 0.1,
	prx = 5,
	waist_x = 7,
	neck_x = 2,
	lsh_x = 124,
	lsh_z = -10,
	lel = 8,
	rsh_x = -55,
	rsh_z = 14,
	rel = 22,
	lhip = -20,
	lknee = -6,
	lankle = -45,
	rhip = 88,
	rknee = -100,
	rankle = -10,
}
-- Montée d'un saut haut : 34 ticks ; la dernière pose est la première de la chute
local JUMP_LENGTH = 34 * FRAME

-- Saut arrière du sol : le corps part à la renverse, long et cambré, bras au-dessus de la tête, et fait un tour
local BACK_LAUNCH: Spec = {
	py = 0.1,
	waist_x = 16,
	neck_x = 12,
	lsh_x = 165,
	lsh_z = -8,
	rsh_x = 150,
	rsh_z = 8,
	lhip = -14,
	lknee = -12,
	lankle = -45,
	rhip = -8,
	rknee = -12,
	rankle = -45,
}
local BACK_ARCH: Spec = Builder.with(BACK_LAUNCH, {
	waist_x = 18,
	neck_x = 18,
	lsh_x = 172,
	rsh_x = 160,
	lhip = -16,
	lknee = -42,
	rhip = -4,
	rknee = -42,
})
-- Fin du tour. La montée d'un saut écourté peut durer moins (16 ticks) : la chute attend alors la fin du tour (`finish`
-- de la piste, à garder égal à cette valeur)
local BACK_FLIP_END = 23 * FRAME

-- Saut en l'air : corps étiré une image, puis boule serrée. Vers l'avant comme vers l'arrière, le sens de rotation change
local AIR_OPEN: Spec = {
	py = 0.1,
	lsh_x = 150,
	lsh_z = -15,
	rsh_x = 150,
	rsh_z = 15,
	lhip = -10,
	lknee = -10,
	lankle = -40,
	rhip = -10,
	rknee = -10,
	rankle = -40,
}
local AIR_TUCK: Spec = {
	py = 0.1,
	waist_x = -30,
	neck_x = -22,
	lsh_x = 62,
	lsh_z = -6,
	lel = 60,
	rsh_x = 52,
	rsh_z = 6,
	rel = 62,
	lhip = 112,
	lknee = -125,
	lankle = -20,
	rhip = 118,
	rknee = -132,
	rankle = -20,
}
-- Saut en l'air arrière : jambes lancées par-dessus la tête, tendues et écartées en ciseaux
local AIR_BACK_KICK: Spec = {
	py = 0.1,
	waist_x = -12,
	neck_x = 10,
	lsh_x = -50,
	lsh_z = -20,
	lel = 10,
	rsh_x = -70,
	rsh_z = 20,
	rel = 10,
	lhip = 48,
	lknee = -6,
	lankle = -30,
	rhip = 112,
	rknee = -6,
	rankle = -30,
}
-- Montée d'un saut en l'air : 31 ticks
local AIR_JUMP_LENGTH = 31 * FRAME

-- Cette méthode permet d'ajouter un tour complet à une piste en l'air lorsqu'un saut tourne : `turns` tours vers
-- l'arrière (négatif : vers l'avant) entre `from` et `to`, autour du centre du corps (`height` au-dessus des hanches).
local function flip(pose: (number) -> Spec, turns: number, from: number, to: number, forward: number, height: number)
	return function(t: number): Spec
		local alpha = math.clamp((t - from) / (to - from), 0, 1)
		local spec = pose(t)
		-- Le centre de rotation ne compte que pendant le tour : en dehors, le bassin garde l'inclinaison de la pose
		local turned = 360 * turns * alpha * alpha * (3 - 2 * alpha)
		return Builder.with(spec, { prx = (spec.prx or 0) + turned, pcf = forward, pcy = height })
	end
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

-- Pose tenue : les pistes de transition posent une pose extrême dès la première image, la tiennent (légère dérive)
-- plus longtemps que le mouvement qui y mène, puis la relâchent (docs/animations.md, « Poses tenues »).

-- Réception : corps plié en deux, main droite au sol devant, bras gauche resté en l'air derrière ; la tête pique plus que
-- le buste
local LAND_IMPACT: Spec = {
	py = -0.88,
	prx = -20,
	waist_x = -30,
	neck_x = -30,
	lsh_x = -60,
	lsh_z = -20,
	lel = 10,
	rsh_x = 58,
	rsh_z = 6,
	rel = 5,
	lf = 0.6,
	rf = -0.55,
	rp = -12,
}

-- Remontée après la réception : le corps dépasse la garde vers le haut, puis s'y pose
local LAND_RISE: Spec = Builder.with(GUARD, {
	py = -0.17,
	prx = 0,
	waist_x = 3,
	neck_x = 4,
	lsh_x = 50,
	lel = 35,
	rsh_x = -15,
	rel = 45,
})

-- Freinage : debout sur les talons, bassin décollé du sol, corps porté par la jambe arrière pliée, buste à 30° en
-- arrière, jambe gauche tendue en diagonale loin devant, bras écartés, regard devant
local SKID_HOLD: Spec = {
	px = -0.5,
	py = -0.76,
	prx = 12,
	pry = -8,
	waist_x = 18,
	waist_y = -14,
	neck_x = -29,
	neck_y = 16,
	lsh_x = 66,
	lsh_z = -12,
	lel = 15,
	rsh_x = -62,
	rsh_z = 20,
	rel = 25,
	lf = 1.095,
	lp = 20,
	rf = -0.74,
	rp = -12,
}
-- Le pied avant se plante : le corps tombe en arrière, il arrive encore un peu haut
local SKID_START: Spec =
	Builder.with(SKID_HOLD, { px = -0.36, py = -0.58, prx = 7, waist_x = 10, neck_x = -16, lf = 1.05 })
-- Fin de la glisse : la pose tient, le buste revient de quelques degrés
local SKID_DRIFT: Spec = Builder.with(SKID_HOLD, { waist_x = 15, neck_x = -26, lsh_x = 62, rsh_x = -56 })

-- Remontée après le freinage : le buste passe vers l'avant au-delà de la garde, le pied avant se replace
local SKID_REBOUND: Spec = Builder.with(GUARD, {
	py = -0.2,
	prx = -9,
	waist_x = -13,
	neck_x = 16,
	lsh_x = 72,
	rsh_x = -40,
	lf = 0.75,
	lh = 0.15,
	lp = 5,
})

-- Départ de course : le buste plonge à 58° dès la deuxième image, le bassin tombe, puis la jambe droite pousse et le corps
-- s'étire en diagonale avant de rejoindre le cycle
local RUN_PLUNGE: Spec = {
	py = -0.72,
	prx = -20,
	waist_x = -38,
	waist_y = 14,
	neck_x = 28,
	neck_y = -12,
	lsh_x = 85,
	lsh_z = -8,
	lel = 20,
	rsh_x = -62,
	rsh_z = 10,
	rel = 15,
	lf = 0.7,
	rf = -0.85,
	rp = -30,
}
local RUN_PUSH: Spec = {
	py = -0.2,
	prx = -16,
	waist_x = -30,
	waist_y = -14,
	neck_x = 32,
	neck_y = 12,
	lsh_x = -35,
	lsh_z = -8,
	lel = 35,
	rsh_x = 85,
	rsh_z = 8,
	rel = 35,
	lf = 0.95,
	lh = 0.4,
	lp = 8,
	rf = -1.3,
	rh = 0.2,
	rp = -65,
}
local RUN_START_LENGTH = 14 * FRAME

-- Demi-tour en course : quand cette piste commence, le personnage est déjà affiché presque tourné et glisse encore quatre
-- ticks à reculons. La pose de freinage y est donc retournée : jambe droite tendue derrière, plantée contre la glisse,
-- corps ramassé sur la jambe gauche, tête en retard sur le buste. Le corps bascule ensuite et pousse dans le nouveau sens
local TURN_HOLD: Spec = {
	px = 0.4,
	py = -0.95,
	prx = -8,
	waist_x = -12,
	waist_y = 10,
	neck_x = 38,
	lsh_x = 70,
	lsh_z = -12,
	lel = 20,
	rsh_x = -72,
	rsh_z = 18,
	rel = 15,
	lf = 0.6,
	rf = -1.17,
	rp = -12,
}
-- Bascule : le buste plonge vers le nouveau sens, la tête suit avec un temps de retard
local TURN_TIP: Spec = Builder.with(TURN_HOLD, {
	py = -0.68,
	prx = -20,
	waist_x = -36,
	waist_y = 4,
	neck_x = 44,
	lsh_x = 45,
	rsh_x = -30,
	lf = 0.75,
	lh = 0.1,
	rf = -1.05,
	rp = -40,
})
local TURN_RUN_LENGTH = 14 * FRAME

local clips: { Builder.Clip } = {
	{ name = "Idle", length = IDLE_LENGTH, loop = true, rate = 30, legs = "ik", at = idle },
	{ name = "Walk", length = WALK.length, loop = true, rate = 60, legs = "ik", at = walk },
	{ name = "Run", length = RUN.length, loop = true, rate = 60, legs = "ik", at = run },
	{
		name = "RunStart",
		length = RUN_START_LENGTH,
		loop = false,
		rate = 60,
		legs = "ik",
		at = Builder.keyed({
			{ t = 0, pose = Builder.with(RUN_PLUNGE, { py = -0.5, waist_x = -26 }) },
			{ t = 2 * FRAME, pose = RUN_PLUNGE, ease = "out" },
			{ t = 6 * FRAME, pose = Builder.with(RUN_PLUNGE, { py = -0.78, neck_x = 34, rsh_x = -68 }) },
			{ t = 10 * FRAME, pose = RUN_PUSH },
			{ t = RUN_START_LENGTH, pose = run(0.97 * RUN.length) },
		}),
	},
	{
		name = "TurnRun",
		length = TURN_RUN_LENGTH,
		loop = false,
		rate = 60,
		legs = "ik",
		at = Builder.keyed({
			{ t = 0, pose = TURN_HOLD },
			{ t = 4 * FRAME, pose = Builder.with(TURN_HOLD, { py = TURN_HOLD.py - 0.04 }), ease = "linear" },
			{ t = 7 * FRAME, pose = TURN_TIP },
			{ t = 10 * FRAME, pose = RUN_PUSH },
			{ t = TURN_RUN_LENGTH, pose = run(0.97 * RUN.length) },
		}),
	},
	{
		name = "Skid",
		length = 12 * FRAME,
		loop = false,
		rate = 60,
		legs = "ik",
		at = Builder.keyed({
			{ t = 0, pose = SKID_START },
			{ t = 2 * FRAME, pose = SKID_HOLD, ease = "out" },
			-- La tête part en arrière avec un temps de retard, puis revient
			{ t = 4 * FRAME, pose = Builder.with(SKID_HOLD, { neck_x = SKID_HOLD.neck_x + 6 }) },
			{ t = 8 * FRAME, pose = SKID_HOLD },
			{ t = 12 * FRAME, pose = SKID_HOLD, ease = "linear" },
		}),
	},
	{
		name = "SkidRecover",
		length = 17 * FRAME,
		loop = false,
		rate = 60,
		legs = "ik",
		-- Le personnage glisse encore 13 ticks : la pose de freinage tient, puis il se relève quand il s'arrête
		at = Builder.keyed({
			{ t = 0, pose = SKID_HOLD },
			{ t = 11 * FRAME, pose = SKID_DRIFT },
			{ t = 14.5 * FRAME, pose = SKID_REBOUND },
			{ t = 17 * FRAME, pose = GUARD },
		}),
	},
	{
		name = "JumpSquat",
		length = 3 * FRAME,
		loop = false,
		rate = 60,
		legs = "ik",
		at = Builder.keyed({
			{ t = 0, pose = Builder.blend(Builder.with(GUARD, { lsh_x = 62, lel = 50 }), CROUCH, 0.75) },
			{ t = 1.5 * FRAME, pose = CROUCH, ease = "out" },
			{ t = 3 * FRAME, pose = CROUCH },
		}),
	},
	{
		name = "Jump",
		length = JUMP_LENGTH,
		loop = false,
		rate = 60,
		legs = "angles",
		at = Builder.keyed({
			{ t = 0, pose = JUMP_LAUNCH },
			{ t = 4 * FRAME, pose = JUMP_RISE, ease = "out" },
			{ t = 21 * FRAME, pose = Builder.with(JUMP_RISE, { prx = 3, waist_x = 3, rsh_x = -58 }), ease = "linear" },
			{ t = JUMP_LENGTH, pose = FALL },
		}),
	},
	{
		name = "JumpBack",
		length = JUMP_LENGTH,
		loop = false,
		rate = 60,
		legs = "angles",
		at = flip(
			Builder.keyed({
				{ t = 0, pose = BACK_LAUNCH },
				{ t = 5 * FRAME, pose = BACK_ARCH, ease = "out" },
				{ t = 16 * FRAME, pose = BACK_ARCH },
				{ t = 26 * FRAME, pose = FALL },
				{ t = JUMP_LENGTH, pose = FALL },
			}),
			1,
			0,
			BACK_FLIP_END,
			0,
			0.6
		),
	},
	{
		name = "AirJump",
		length = AIR_JUMP_LENGTH,
		loop = false,
		rate = 60,
		legs = "angles",
		at = flip(
			Builder.keyed({
				{ t = 0, pose = AIR_OPEN },
				{ t = 4 * FRAME, pose = AIR_TUCK, ease = "out" },
				{ t = 18 * FRAME, pose = AIR_TUCK },
				{ t = 27 * FRAME, pose = FALL, ease = "out" },
				{ t = AIR_JUMP_LENGTH, pose = FALL },
			}),
			-1,
			2 * FRAME,
			23 * FRAME,
			0.3,
			0.8
		),
	},
	{
		name = "AirJumpBack",
		length = AIR_JUMP_LENGTH,
		loop = false,
		rate = 60,
		legs = "angles",
		at = flip(
			Builder.keyed({
				{ t = 0, pose = Builder.blend(AIR_OPEN, AIR_BACK_KICK, 0.4) },
				{ t = 4 * FRAME, pose = AIR_BACK_KICK, ease = "out" },
				{ t = 16 * FRAME, pose = AIR_BACK_KICK },
				{ t = 26 * FRAME, pose = FALL, ease = "out" },
				{ t = AIR_JUMP_LENGTH, pose = FALL },
			}),
			1,
			0,
			24 * FRAME,
			0.2,
			0.5
		),
	},
	{ name = "Fall", length = FALL_LENGTH, loop = true, rate = 60, legs = "angles", at = fall },
	{ name = "FastFall", length = FAST_FALL_LENGTH, loop = true, rate = 30, legs = "angles", at = fastFall },
	{
		name = "Land",
		length = 6 * FRAME,
		loop = false,
		rate = 60,
		legs = "ik",
		at = Builder.keyed({
			{ t = 0, pose = LAND_IMPACT },
			-- La tête finit de plonger une image après le corps, puis amorce son retour
			{ t = 1 * FRAME, pose = Builder.with(LAND_IMPACT, { py = -0.9, neck_x = -42 }), ease = "out" },
			{ t = 3 * FRAME, pose = Builder.with(LAND_IMPACT, { neck_x = -34 }) },
			{ t = 6 * FRAME, pose = Builder.with(LAND_IMPACT, { py = -0.84, neck_x = -20 }) },
		}),
	},
	{
		name = "LandRecover",
		length = 9 * FRAME,
		loop = false,
		rate = 60,
		legs = "ik",
		at = Builder.keyed({
			{ t = 0, pose = Builder.with(LAND_IMPACT, { py = -0.84, neck_x = -20 }) },
			{ t = 5 * FRAME, pose = LAND_RISE },
			{ t = 9 * FRAME, pose = GUARD },
		}),
	},
}

return {
	clips = clips,
	-- Vitesse au sol à laquelle chaque cycle est lu à vitesse 1 : la marche du personnage, et la course à laquelle la piste a été
	-- fabriquée (le personnage court moins vite depuis l'issue #113 : elle est lue un peu plus lentement). À reporter dans
	-- `groundSpeed` du jeu d'animations ; l'outil imprime le recul du pied d'appui et le glissement qui en découle
	groundSpeeds = {
		Walk = 16.75,
		Run = 34.41,
	},
}
