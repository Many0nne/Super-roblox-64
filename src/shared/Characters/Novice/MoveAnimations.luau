-- Animations des attaques du premier personnage : poses clés de profil, calées au tick près sur les durées du kit
-- (Characters.Novice.Moves). Clés des poses et signes des angles : Shared.Combat.BodyPose. Lecture : Shared.Combat.MoveAnimation.
-- Partout trois temps : un armé qui recule à l'opposé du coup, une frappe atteinte d'un coup au premier tick actif et tenue
-- un peu après la fenêtre, un retour long qui dépasse la garde. Principes relevés sur 12 personnages de référence
-- (docs/combat.md, « Animations des coups ») ; poses et courbes originales.
-- La caméra voit le côté droit : le bras et la jambe droits frappent.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Pose = Types.BodyPose

-- Cette méthode permet de décrire une pose clé par ce qui la distingue d'une autre lorsqu'un geste ne change que
-- quelques parties du corps.
local function with(base: Pose, changes: Pose): Pose
	local result = table.clone(base)
	for key, value in changes do
		result[key] = value
	end
	return result
end

-- Garde au repos et chute (tools/animations/Novice.luau), décrites de profil : là où finissent les coups
local GUARD: Pose = {
	py = -0.3,
	hip = 5,
	hipy = -10,
	lean = 12,
	twist = -28,
	look = -4,
	looky = -6,
	la = 44,
	lz = 5,
	lel = 76,
	ra = -40,
	rz = 8,
	rel = 68,
	lf = 0.6,
	rf = -0.65,
	rp = -20,
}
local FALL: Pose = {
	lean = 9,
	look = -24,
	la = 71,
	lz = 12,
	lel = 12,
	ra = -83,
	rz = 16,
	rel = 12,
	lt = -10,
	lk = 32,
	lp = -72,
	rt = 56,
	rk = 78,
	rp = -42,
}
-- Fin d'un retour au sol : le corps se redresse un peu plus haut que la garde avant de s'y poser
local REBOUND: Pose = with(GUARD, { py = -0.14, lean = 3, look = 4, la = 52, lel = 60, ra = -24, rel = 56 })

-- Direct : coup de poing droit en fente. Le poing part de la hanche, l'épaule et le bassin tournent derrière lui
local JAB_ARMED: Pose = with(GUARD, {
	px = -0.18,
	py = -0.42,
	hipy = -26,
	lean = -2,
	twist = -42,
	look = 0,
	looky = -10,
	la = 48,
	lel = 40,
	ra = -58,
	rel = 105,
})
local JAB: Pose = {
	px = 0.55,
	py = -0.4,
	hip = 12,
	hipy = 28,
	lean = 14,
	twist = 44,
	look = 4,
	looky = 12,
	la = -40,
	lz = 14,
	lel = 85,
	ra = 98,
	rz = -4,
	lf = 1.3,
	rf = -0.55,
	rp = -38,
}

-- Frappe lourde : les deux poings joints passent par-dessus la tête et s'abattent loin devant, en fente profonde
local HAMMER_COIL: Pose = {
	px = -0.28,
	py = -0.42,
	hip = -4,
	hipy = -16,
	lean = -12,
	twist = -22,
	look = -2,
	looky = -10,
	la = 196,
	lz = -8,
	lel = 38,
	ra = 192,
	rz = -8,
	rel = 42,
	lf = 0.72,
	lh = 0.05,
	lp = 12,
	rf = -0.72,
	rp = -21,
}
-- Charge pleine : assis sur la jambe arrière, cambré, le pied avant quitte le sol
local HAMMER_FULL: Pose = with(HAMMER_COIL, {
	px = -0.5,
	py = -0.78,
	hip = -8,
	hipy = -24,
	lean = -27,
	twist = -34,
	look = 4,
	la = 214,
	lel = 52,
	ra = 210,
	rel = 56,
	lf = 0.7,
	lh = 0.34,
	lp = 26,
	rf = -0.78,
	rp = -32,
})
local HAMMER: Pose = {
	px = 1.1,
	py = -0.84,
	hip = 30,
	lean = 56,
	look = -2,
	la = 101,
	lz = -12,
	ra = 101,
	rz = -12,
	lf = 1.95,
	rf = -0.55,
	rp = -50,
}

-- Fauchée : genou ramassé contre le ventre, puis la jambe droite se détend devant et fauche de haut en bas
local SCYTHE_ARMED: Pose = {
	px = -0.15,
	py = 0.1,
	hip = 14,
	lean = 30,
	twist = 24,
	look = -6,
	la = 58,
	lz = 10,
	lel = 50,
	ra = 20,
	rz = 12,
	rel = 70,
	lt = -12,
	lk = 70,
	lp = -80,
	rt = 112,
	rk = 128,
	rp = -40,
}
local SCYTHE: Pose = {
	px = 0.75,
	py = 0.05,
	hip = -24,
	lean = -32,
	twist = -20,
	look = -4,
	la = 128,
	lz = 14,
	lel = 15,
	ra = -78,
	rz = 20,
	rel = 10,
	lt = -34,
	lk = 62,
	lp = -100,
	rt = 90,
	rk = 2,
	rp = 45,
}

-- Coup d'élan : la jambe droite part loin derrière, puis coup de pied de côté à hauteur de poitrine, corps couché en arrière
local KICK_ARMED: Pose = {
	px = -0.05,
	py = -0.3,
	hip = 14,
	lean = 30,
	twist = -26,
	look = 0,
	la = 98,
	lz = 8,
	lel = 20,
	ra = -62,
	rz = 14,
	rel = 25,
	lf = 0.25,
	rf = -1.35,
	rh = 0.75,
	rp = -80,
}
local KICK: Pose = {
	px = 1.2,
	py = 0.04,
	hip = -34,
	hipy = 14,
	lean = -56,
	twist = 12,
	look = -2,
	la = 64,
	lz = 12,
	lel = 85,
	ra = -28,
	rz = 14,
	rel = 15,
	lf = 0.5,
	lp = -40,
	rf = 2.8,
	rh = 2.3,
	rp = 66,
}

-- Montant : ramassé jusqu'au sol, puis uppercut droit, corps étiré sur la pointe du pied gauche, genou droit levé
local UPPERCUT_ARMED: Pose = {
	px = 0.05,
	py = -0.92,
	hip = 16,
	hipy = -20,
	lean = 44,
	twist = -32,
	look = -14,
	la = 34,
	lel = 80,
	ra = -34,
	rz = 10,
	rel = 40,
	lf = 0.6,
	rf = -0.42,
	rp = -40,
}
local UPPERCUT: Pose = {
	px = 0.3,
	py = 0.3,
	hip = -6,
	hipy = 24,
	lean = -8,
	twist = 34,
	tilt = 20,
	look = 38,
	looky = 10,
	la = -30,
	lz = 16,
	lel = 60,
	ra = 176,
	rz = -4,
	lf = 0.12,
	lp = -50,
	rf = 0.6,
	rh = 0.95,
	rp = -30,
}

-- Balayage : assis au ras du sol sur la jambe gauche pliée, mains posées derrière, la jambe droite file devant
local SWEEP_ARMED: Pose = {
	px = -0.15,
	py = -1.05,
	hip = 14,
	lean = 34,
	twist = -24,
	look = -4,
	la = 52,
	lel = 60,
	ra = -20,
	rel = 60,
	lf = 0.2,
	lp = -15,
	rf = -0.1,
	rh = 0.3,
	rp = -42,
}
local SWEEP: Pose = {
	px = 0.95,
	py = -1.12,
	hip = -28,
	lean = -46,
	twist = -14,
	look = -6,
	la = -30,
	lz = 12,
	ra = -22,
	rz = 12,
	lf = 1.5,
	lp = 0,
	rf = 2.64,
	rh = 0.06,
	rp = 62,
}

-- Ruée : le côté droit passe devant, coude replié, tout le corps en diagonale derrière l'épaule
local CHARGE_ARMED: Pose = {
	px = -0.1,
	py = -0.5,
	hip = 8,
	hipy = -20,
	lean = 8,
	twist = -42,
	look = 2,
	la = 70,
	lel = 50,
	ra = -45,
	rel = 95,
	lf = 0.95,
	lp = 10,
	rf = -0.65,
	rp = -30,
}
local CHARGE: Pose = {
	px = 0.85,
	py = -0.68,
	hip = 26,
	hipy = 40,
	lean = 50,
	twist = 78,
	look = -4,
	looky = 34,
	la = -78,
	lz = 10,
	lel = 15,
	ra = 62,
	rel = 125,
	lf = 1.5,
	rf = -0.7,
	rp = -52,
}

-- Coup de bélier : accroupi, bras tirés en arrière, puis les deux poings joints jaillissent au-dessus de la tête et arrachent
-- le corps du sol
local RAM_COIL: Pose = {
	px = -0.02,
	py = -0.72,
	hip = 12,
	lean = 34,
	twist = -6,
	look = 6,
	la = -42,
	lz = 8,
	lel = 20,
	ra = -50,
	rz = 8,
	rel = 20,
	lf = 0.42,
	rf = -0.32,
	rp = -34,
	lp = -8,
}
local RAM_FULL: Pose = with(RAM_COIL, {
	px = -0.05,
	py = -1.12,
	hip = 18,
	lean = 58,
	twist = -10,
	look = 14,
	la = -76,
	ra = -86,
	lp = -14,
	rf = -0.2,
	rp = -44,
})
local RAM: Pose = {
	px = 0.15,
	py = 0.95,
	hip = -6,
	lean = -8,
	look = 46,
	la = 176,
	lz = -13,
	ra = 178,
	rz = -13,
	lf = 0.1,
	lh = 0.78,
	lp = -65,
	rf = -0.2,
	rh = 0.86,
	rp = -65,
}
-- Retombée : tout le poids s'écrase sur les jambes
local RAM_LAND: Pose = {
	py = -0.86,
	hip = 14,
	lean = 40,
	look = -10,
	la = 62,
	lz = 12,
	lel = 15,
	ra = 40,
	rz = 12,
	rel = 15,
	lf = 0.55,
	rf = -0.36,
	rp = -36,
}

-- Grand balayage : accroupi vrillé, la jambe droite fauche devant, bras ouverts, puis tout le corps fait demi-tour et fauche
-- derrière ; il finit son tour en se relevant
local SPIN_COIL: Pose = {
	px = -0.08,
	py = -0.92,
	hip = 8,
	hipy = -14,
	lean = 18,
	twist = -44,
	look = 0,
	looky = -10,
	la = 60,
	lel = 60,
	ra = -58,
	rz = 14,
	rel = 40,
	lf = 0.4,
	rf = -0.45,
	rp = -31,
}
local SPIN_FULL: Pose = with(SPIN_COIL, {
	px = -0.16,
	py = -1.2,
	hipy = -26,
	lean = 26,
	twist = -76,
	look = 4,
	la = 78,
	lel = 85,
	ra = -88,
	rz = 20,
	rp = -32,
})
local SPIN: Pose = {
	px = 0.72,
	py = -1.12,
	hip = -8,
	lean = -10,
	look = 0,
	la = -108,
	lz = 10,
	ra = 112,
	rz = 12,
	lf = 1.2,
	lp = 0,
	rf = 2.42,
	rh = 0.04,
	rp = 62,
}

-- Toupie : jambes en grand écart, bras en croix, le corps tourne sur lui-même
local TOP_ARMED: Pose = {
	hip = 8,
	lean = 18,
	twist = -40,
	la = 70,
	lel = 100,
	ra = 50,
	rel = 110,
	lt = 40,
	lk = 90,
	lp = -60,
	rt = 74,
	rk = 105,
	rp = -40,
	spin = 24,
}
local TOP: Pose = {
	py = 0.1,
	lean = 4,
	look = 0,
	lz = 88,
	rz = 88,
	lt = -76,
	lk = 8,
	lp = -110,
	rt = 82,
	rk = 2,
	rp = 40,
}

-- Ruade : genoux ramassés sous le ventre, puis les deux pieds partent ensemble derrière, corps à plat
local MULE_ARMED: Pose = {
	px = 0.2,
	py = 0.15,
	hip = 34,
	lean = 46,
	look = -8,
	la = 40,
	lel = 80,
	ra = 28,
	rel = 90,
	lt = 104,
	lk = 128,
	lp = -40,
	rt = 112,
	rk = 130,
	rp = -40,
}
local MULE: Pose = {
	px = -0.85,
	py = 0.12,
	hip = 62,
	lean = 66,
	look = 6,
	la = 84,
	lz = 10,
	lel = 10,
	ra = 58,
	rz = 14,
	rel = 15,
	lt = -58,
	lk = 4,
	lp = -58,
	rt = -70,
	rk = 2,
	rp = -70,
}

-- Percée : le corps bascule en arrière, tête en bas, et le pied droit monte à la verticale ; il finit son tour
local PIERCE_ARMED: Pose = {
	py = 0.05,
	hip = 10,
	lean = 26,
	look = 4,
	la = 46,
	lel = 60,
	ra = -30,
	rel = 40,
	lt = 50,
	lk = 90,
	lp = -50,
	rt = 96,
	rk = 124,
	rp = -30,
}
local PIERCE: Pose = {
	hip = 0,
	lean = -6,
	look = 20,
	la = -30,
	lz = 26,
	lel = 10,
	ra = -58,
	rz = 26,
	rel = 10,
	lt = 82,
	lk = 104,
	lp = -40,
	rt = 54,
	rk = 0,
	rp = 50,
	roll = -128,
	cf = -0.4,
	cy = 1.1,
}

-- Talon plongeant : le corps se ramasse et monte, bras au ciel, puis le talon droit descend droit sous lui
local STOMP_ARMED: Pose = {
	py = 0.42,
	hip = 16,
	lean = 28,
	look = -26,
	la = 150,
	lz = 14,
	lel = 20,
	ra = 158,
	rz = 14,
	rel = 20,
	lt = 98,
	lk = 122,
	lp = -40,
	rt = 112,
	rk = 126,
	rp = -10,
}
local STOMP: Pose = {
	px = 0.18,
	py = -0.75,
	hip = -4,
	lean = -8,
	look = -26,
	la = 132,
	lz = 14,
	ra = 222,
	rz = 14,
	lt = 92,
	lk = 108,
	lp = -40,
	rt = 5,
	rk = 0,
	rp = 14,
}

-- Attaque de remontée : mains au sol derrière lui, le corps se couche et les deux pieds partent ensemble au ras du sol
local LEDGE_ARMED: Pose = {
	px = -0.15,
	py = -1.1,
	hip = 26,
	lean = 52,
	look = -6,
	la = 24,
	lel = 10,
	ra = 16,
	rel = 10,
	lf = 0.35,
	lp = -20,
	rf = 0.1,
	rp = -35,
}
local LEDGE: Pose = {
	px = 1.0,
	py = -0.98,
	hip = -58,
	lean = -64,
	look = -20,
	la = -22,
	lz = 12,
	ra = -12,
	rz = 12,
	lf = 2.62,
	lh = 0.36,
	lp = 74,
	rf = 2.68,
	rh = 0.72,
	rp = 84,
}

-- Fusée : il hisse le lance-fusée au-dessus de l'épaule, tombe un genou à terre pour viser, et le tir le rejette en
-- arrière. La fusée part à 3,4 studs du sol : c'est le genou à terre qui met l'épaule, donc le tube, à cette hauteur.
-- `ra + rel + rwr` donne l'inclinaison du tube : 90 à l'horizontale, plus : bouche en l'air
local ROCKET_HEAVE: Pose = {
	px = -0.1,
	py = -0.08,
	hip = -4,
	hipy = -14,
	lean = -14,
	twist = -24,
	look = 10,
	looky = 6,
	la = 96,
	lz = -14,
	lel = 40,
	ra = 62,
	rel = 78,
	rwr = 8,
	lf = 0.6,
	lh = 0.12,
	lp = 14,
	rf = -0.62,
	rp = -14,
}
local ROCKET_AIM: Pose = {
	px = -0.12,
	py = -0.78,
	hip = 4,
	hipy = -14,
	lean = 12,
	twist = -26,
	look = 0,
	looky = 8,
	la = 76,
	lz = -16,
	lel = 16,
	ra = 56,
	rel = 22,
	rwr = 12,
	lf = 0.95,
	rf = -1.52,
	rp = -72,
}
-- Tick du tir : le tube recule à plat dans l'épaule pendant que la fusée en sort
local ROCKET_KICK: Pose = with(ROCKET_AIM, {
	px = -0.42,
	lean = 3,
	look = -6,
	la = 74,
	lel = 30,
	rel = 24,
	rwr = 11,
	lp = 6,
	rf = -1.82,
})
local ROCKET_KICK_END: Pose = with(ROCKET_KICK, {
	px = -0.6,
	py = -0.76,
	hip = 0,
	lean = -7,
	la = 84,
	rel = 34,
	rwr = 8,
	lh = 0.1,
	lp = 14,
	rf = -1.97,
})
-- Recul : le buste part en arrière, la bouche se lève, le pied avant décolle
local ROCKET_RECOIL: Pose = with(ROCKET_AIM, {
	px = -0.75,
	py = -0.68,
	hip = -10,
	lean = -27,
	look = 8,
	la = 118,
	lel = 24,
	ra = 80,
	rel = 42,
	rwr = 3,
	lf = 0.72,
	lh = 0.4,
	lp = 30,
	rf = -1.97,
	rp = -66,
})
-- Le tube redescend à la hanche, bouche vers le sol
local ROCKET_LOWER: Pose = with(GUARD, {
	px = -0.05,
	py = -0.42,
	lean = 16,
	twist = -24,
	look = -6,
	la = 50,
	lz = -8,
	lel = 44,
	ra = -16,
	rel = 60,
	rwr = -2,
	lf = 0.68,
	rf = -0.75,
	rp = -24,
})

-- Cette méthode permet de donner la version en l'air d'une pose de tir lorsque le combattant n'est pas au sol : même buste,
-- donc même tube, jambes libres.
local function aloft(pose: Pose, legs: Pose): Pose
	local result = with(pose, legs)
	for _, key in { "lf", "lh", "rf", "rh" } do
		result[key] = nil
	end
	return result
end

local MoveAnimations: { [string]: Types.MoveAnimation } = {
	GroundNeutral = {
		legs = "ground",
		enter = 2,
		leave = 4,
		keys = {
			{ at = 1, pose = with(JAB_ARMED, { px = -0.1, twist = -38 }) },
			{ at = 3, pose = JAB_ARMED },
			{ at = 4, pose = JAB },
			{ at = 7, pose = with(JAB, { px = 0.62, twist = 49, ra = 95 }), ease = "out" },
			{
				at = 10,
				pose = with(
					JAB,
					{ px = 0.3, py = -0.3, lean = 6, twist = 8, la = 10, ra = 62, rel = 78, lf = 0.9, lh = 0.06 }
				),
			},
			{ at = 13, pose = REBOUND },
			{ at = 15, pose = GUARD },
		},
	},
	SmashForward = {
		legs = "ground",
		enter = 8,
		-- La tension monte en deux respirations : le corps s'enroule, se relâche à peine, puis s'enroule plus loin
		charge = {
			{ at = 0, pose = HAMMER_COIL },
			{
				at = 14,
				pose = with(HAMMER_COIL, {
					px = -0.37,
					py = -0.56,
					lean = -18,
					twist = -27,
					la = 203,
					ra = 199,
					lh = 0.16,
					lp = 17,
					rp = -26,
				}),
			},
			{
				at = 24,
				pose = with(HAMMER_COIL, {
					px = -0.34,
					py = -0.51,
					lean = -16,
					twist = -25,
					la = 200,
					ra = 196,
					lh = 0.12,
					lp = 15,
					rp = -26,
				}),
			},
			{
				at = 38,
				pose = with(
					HAMMER_COIL,
					{ px = -0.45, py = -0.7, lean = -23, twist = -31, la = 210, ra = 206, lh = 0.27, lp = 22, rp = -26 }
				),
			},
			{
				at = 47,
				pose = with(HAMMER_COIL, {
					px = -0.42,
					py = -0.65,
					lean = -21,
					twist = -29,
					la = 207,
					ra = 203,
					lh = 0.23,
					lp = 20,
					rp = -26,
				}),
			},
			{ at = 60, pose = HAMMER_FULL },
		},
		keys = {
			{ at = 8, pose = HAMMER_FULL },
			{ at = 13.5, pose = with(HAMMER_FULL, { px = -0.56, py = -0.84, lean = -32, la = 220, ra = 216 }) },
			-- Une seule image de passage : les poings au-dessus de la tête, le corps déjà lancé
			{
				at = 15,
				pose = with(HAMMER, {
					px = 0.35,
					py = -0.4,
					hip = 8,
					lean = 12,
					la = 168,
					ra = 168,
					lf = 1.5,
					lh = 0.35,
					lp = 15,
					rf = -0.6,
					rp = -25,
				}),
				ease = "in",
			},
			{ at = 16, pose = HAMMER },
			{ at = 18, pose = with(HAMMER, { py = -0.95, lean = 64, la = 92, ra = 92, look = -12 }), ease = "out" },
			{ at = 28, pose = with(HAMMER, { py = -0.92, lean = 60, la = 86, ra = 86, look = -8 }) },
			{
				at = 36,
				pose = with(HAMMER, {
					px = 0.5,
					py = -0.5,
					hip = 12,
					lean = 26,
					la = 48,
					lel = 40,
					ra = 20,
					rel = 40,
					lf = 1.2,
					lh = 0.12,
					rf = -0.65,
					rp = -26,
				}),
			},
			{ at = 42, pose = REBOUND },
			{ at = 48, pose = GUARD },
		},
	},
	TiltForward = {
		legs = "ground",
		enter = 7,
		keys = {
			{ at = 7, pose = KICK_ARMED },
			{
				at = 12,
				pose = with(
					KICK_ARMED,
					{ px = -0.12, lean = 34, twist = -32, la = 106, ra = -72, rf = -1.4, rh = 0.9 }
				),
			},
			-- Une image de passage : le genou monte devant le corps qui part déjà en arrière
			{
				at = 14,
				pose = with(KICK, {
					px = 0.35,
					py = -0.15,
					hip = -8,
					lean = -10,
					la = 80,
					ra = 10,
					lf = 0.3,
					lp = -10,
					rf = 0.75,
					rh = 1.35,
					rp = 20,
				}),
				ease = "in",
			},
			{ at = 15, pose = KICK },
			{ at = 18, pose = with(KICK, { px = 1.26, lean = -60, rf = 2.86 }), ease = "out" },
			{ at = 23, pose = with(KICK, { px = 1.18, lean = -52, rf = 2.72, rh = 2.15 }) },
			{
				at = 28,
				pose = with(KICK, {
					px = 0.5,
					py = -0.15,
					hip = -8,
					lean = -4,
					la = 50,
					ra = -10,
					rel = 50,
					lf = 0.4,
					lp = -10,
					rf = 0.95,
					rh = 1.1,
					rp = 25,
				}),
			},
			{ at = 34, pose = with(REBOUND, { px = 0.1, lean = 18, look = -4 }) },
			{ at = 40, pose = GUARD },
		},
	},
	TiltUp = {
		legs = "ground",
		enter = 5,
		keys = {
			{ at = 4, pose = UPPERCUT_ARMED },
			{ at = 6, pose = with(UPPERCUT_ARMED, { py = -0.98, lean = 50, twist = -36, ra = -44 }) },
			-- Le poing passe devant (il touche aussi au contact), puis au-dessus de la tête
			{ at = 7, pose = with(UPPERCUT, { py = 0.22, lean = -2, look = 28, ra = 152, rh = 0.75 }) },
			{ at = 8, pose = UPPERCUT },
			{ at = 11, pose = with(UPPERCUT, { py = 0.33, lean = -12, ra = 180, rh = 1.05 }), ease = "out" },
			{ at = 14, pose = with(UPPERCUT, { py = 0.24, lean = -10, ra = 178, rh = 0.9 }) },
			{
				at = 18,
				pose = with(
					GUARD,
					{ py = -0.62, lean = 24, twist = 6, look = -4, ra = 70, rel = 50, la = 20, rf = -0.4, rp = -30 }
				),
			},
			{ at = 22, pose = REBOUND },
			{ at = 26, pose = GUARD },
		},
	},
	TiltDown = {
		legs = "ground",
		enter = 4,
		leave = 5,
		keys = {
			{ at = 3, pose = SWEEP_ARMED },
			{ at = 5, pose = with(SWEEP_ARMED, { px = -0.22, py = -1.12, lean = 40, twist = -30 }) },
			{ at = 6, pose = SWEEP },
			{ at = 9, pose = with(SWEEP, { px = 1.02, lean = -50, rf = 2.73 }), ease = "out" },
			{ at = 12, pose = with(SWEEP, { px = 0.95, lean = -44, rf = 2.58 }) },
			{
				at = 16,
				pose = with(
					SWEEP_ARMED,
					{ px = 0.2, py = -0.85, lean = 24, twist = -10, rf = 0.3, rh = 0.12, lf = 0.45, lp = -14 }
				),
			},
			{ at = 20, pose = with(REBOUND, { py = -0.2, lean = 8 }) },
			{ at = 23, pose = GUARD },
		},
	},
	DashAttack = {
		legs = "ground",
		enter = 5,
		keys = {
			{ at = 3, pose = CHARGE_ARMED },
			{ at = 5, pose = with(CHARGE_ARMED, { px = -0.18, py = -0.58, lean = 2, twist = -52, ra = -56 }) },
			-- Une image de passage : l'épaule part, le corps bascule
			{
				at = 6,
				pose = with(CHARGE, {
					px = 0.25,
					py = -0.58,
					hip = 14,
					hipy = 10,
					lean = 22,
					twist = 6,
					looky = 10,
					la = 0,
					ra = 10,
					lf = 1.2,
					rp = -40,
				}),
			},
			{ at = 7, pose = CHARGE },
			{ at = 12, pose = with(CHARGE, { px = 0.98, lean = 48, py = -0.66 }), ease = "out" },
			{ at = 19, pose = with(CHARGE, { px = 0.85, py = -0.72, lean = 40, twist = 66, la = -64 }) },
			{
				at = 26,
				pose = with(GUARD, {
					px = 0.25,
					py = -0.45,
					lean = 14,
					twist = 4,
					la = 20,
					ra = 24,
					rel = 80,
					lf = 0.9,
					rf = -0.6,
					rp = -30,
				}),
			},
			{ at = 30, pose = REBOUND },
			{ at = 34, pose = GUARD },
		},
	},
	SmashUp = {
		legs = "ground",
		enter = 6,
		charge = {
			{ at = 0, pose = RAM_COIL },
			{ at = 14, pose = with(RAM_COIL, { py = -0.88, lean = 43, la = -55, ra = -64 }) },
			{ at = 24, pose = with(RAM_COIL, { py = -0.83, lean = 40, la = -51, ra = -60 }) },
			{
				at = 38,
				pose = with(
					RAM_COIL,
					{ py = -1.02, lean = 52, la = -67, ra = -77, look = 10, rp = -40, rf = -0.28, lp = -14 }
				),
			},
			{
				at = 47,
				pose = with(
					RAM_COIL,
					{ py = -0.97, lean = 49, la = -63, ra = -73, look = 9, rp = -39, rf = -0.29, lp = -12 }
				),
			},
			{ at = 60, pose = RAM_FULL },
		},
		keys = {
			{ at = 6, pose = RAM_FULL },
			{ at = 9, pose = with(RAM_FULL, { py = -1.1, lean = 64, la = -84, ra = -94 }) },
			{
				at = 10,
				pose = with(RAM, {
					py = -0.2,
					hip = 4,
					lean = 18,
					look = 10,
					la = 70,
					ra = 66,
					lh = 0,
					lp = -40,
					rh = 0,
					rp = -45,
					lf = 0.3,
					rf = -0.25,
				}),
			},
			-- Les poings passent devant, puis au plus haut
			{ at = 11, pose = with(RAM, { py = 0.78, lean = -4, look = 34, la = 160, ra = 158, lh = 0.6, rh = 0.68 }) },
			{ at = 12, pose = RAM },
			{ at = 15, pose = with(RAM, { py = 1.02, lean = -12, lh = 0.86, rh = 0.96 }), ease = "out" },
			{
				at = 20,
				pose = with(RAM, { py = 0.62, lean = -8, look = 30, la = 168, ra = 170, lh = 0.36, rh = 0.44 }),
				ease = "in",
			},
			{ at = 23, pose = RAM_LAND, ease = "in" },
			{ at = 30, pose = with(RAM_LAND, { py = -0.78, lean = 44, la = 34, ra = 14 }) },
			{ at = 37, pose = REBOUND },
			{ at = 43, pose = GUARD },
		},
	},
	SmashDown = {
		legs = "ground",
		enter = 6,
		charge = {
			{ at = 0, pose = SPIN_COIL },
			{ at = 14, pose = with(SPIN_COIL, { py = -1.02, lean = 21, twist = -56, la = 67, ra = -69 }) },
			{ at = 24, pose = with(SPIN_COIL, { py = -0.98, lean = 20, twist = -52, la = 65, ra = -66 }) },
			{
				at = 38,
				pose = with(
					SPIN_COIL,
					{ px = -0.13, py = -1.13, hipy = -22, lean = 24, twist = -68, la = 74, lel = 76, ra = -81, rz = 18 }
				),
			},
			{
				at = 47,
				pose = with(
					SPIN_COIL,
					{ px = -0.12, py = -1.09, hipy = -20, lean = 23, twist = -64, la = 72, lel = 72, ra = -78, rz = 17 }
				),
			},
			{ at = 60, pose = SPIN_FULL },
		},
		keys = {
			{ at = 5, pose = SPIN_FULL },
			{ at = 8, pose = with(SPIN_FULL, { py = -1.24, twist = -84, ra = -96 }) },
			{ at = 9, pose = SPIN },
			{ at = 11, pose = with(SPIN, { px = 0.78, rf = 2.48 }), ease = "out" },
			{ at = 12, pose = with(SPIN, { spin = -34 }) },
			{ at = 13, pose = with(SPIN, { spin = -156 }) },
			{ at = 14, pose = with(SPIN, { spin = -180 }) },
			{ at = 16, pose = with(SPIN, { px = 0.78, rf = 2.48, spin = -184 }), ease = "out" },
			{ at = 22, pose = with(SPIN, { py = -1.06, lean = -4, spin = -192 }) },
			{ at = 30, pose = with(SPIN_COIL, { py = -0.85, twist = 0, la = 40, ra = 10, spin = -330, rp = -34 }) },
			{ at = 37, pose = with(REBOUND, { spin = -366 }) },
			{ at = 44, pose = with(GUARD, { spin = -360 }) },
		},
	},
	AirNeutral = {
		legs = "air",
		enter = 3,
		keys = {
			{ at = 1, pose = with(TOP_ARMED, { spin = 12 }) },
			{ at = 3, pose = TOP_ARMED },
			{ at = 4, pose = TOP },
			{ at = 15, pose = with(TOP, { spin = -540 }), ease = "linear" },
			{ at = 17, pose = with(TOP, { lt = -60, rt = 70, spin = -612 }), ease = "linear" },
			{ at = 22, pose = with(FALL, { lean = 14, rt = 70, spin = -724 }), ease = "out" },
			{ at = 27, pose = with(FALL, { spin = -720 }) },
		},
	},
	AirBack = {
		legs = "air",
		enter = 5,
		keys = {
			{ at = 3, pose = MULE_ARMED },
			{ at = 6, pose = with(MULE_ARMED, { px = 0.32, hip = 40, lean = 54, rt = 118, lt = 110 }) },
			{ at = 7, pose = MULE },
			{ at = 9, pose = with(MULE, { px = -0.95, lean = 70, rt = -73, lt = -62 }), ease = "out" },
			{ at = 13, pose = with(MULE, { px = -0.85, lean = 62, rt = -66, lt = -54 }) },
			{
				at = 18,
				pose = with(
					FALL,
					{ px = -0.1, hip = 24, lean = 34, look = -14, rt = 34, rk = 104, lt = 14, lk = 90, ra = -40 }
				),
			},
			{ at = 26, pose = FALL },
		},
	},
	AirUp = {
		legs = "air",
		enter = 3,
		keys = {
			-- Ramassé, puis le corps se renverse : dos à l'horizontale juste avant la frappe, qui finit la rotation
			{ at = 2, pose = PIERCE_ARMED },
			{
				at = 5,
				pose = with(PIERCE_ARMED, {
					hip = 4,
					lean = 12,
					look = 24,
					la = 20,
					ra = -44,
					rt = 104,
					rk = 128,
					lt = 84,
					lk = 112,
					roll = -102,
					cf = PIERCE.cf,
					cy = 0.9,
				}),
				ease = "linear",
			},
			{ at = 6, pose = with(PIERCE, { rt = 64, roll = -116 }) },
			{ at = 7, pose = PIERCE },
			{ at = 10, pose = with(PIERCE, { rt = 50, roll = -137 }), ease = "out" },
			{ at = 13, pose = with(PIERCE, { rt = 50, roll = -150 }), ease = "linear" },
			{ at = 19, pose = with(FALL, { lean = 24, rt = 80, rk = 100, lt = 30, lk = 80, roll = -345, cy = 0.7 }) },
			{ at = 24, pose = with(FALL, { roll = -360 }) },
		},
	},
	AirDown = {
		legs = "air",
		enter = 6,
		keys = {
			{ at = 7, pose = STOMP_ARMED, ease = "out" },
			{ at = 12, pose = with(STOMP_ARMED, { py = 0.56, lean = 34, la = 158, ra = 168, rt = 118, rk = 130 }) },
			{ at = 13, pose = STOMP },
			{ at = 16, pose = with(STOMP, { py = -0.82, lean = -11 }), ease = "out" },
			{ at = 22, pose = with(STOMP, { py = -0.7, lean = -4, la = 124, ra = 214 }) },
			{
				at = 29,
				pose = with(FALL, { py = 0.05, lean = 16, la = 96, ra = 262, rt = 62, rk = 90, lt = 20, lk = 60 }),
			},
			{ at = 36, pose = with(FALL, { ra = FALL.ra + 360 }) },
		},
	},
	LedgeAttack = {
		legs = "ground",
		enter = 3,
		keys = {
			{ at = 2, pose = LEDGE_ARMED },
			{ at = 3, pose = with(LEDGE_ARMED, { px = -0.22, lean = 58 }) },
			-- Une image de passage : le corps bascule par-dessus ses mains, pieds ramenés devant
			{
				at = 4,
				pose = with(LEDGE, {
					px = 0.35,
					py = -1,
					hip = -14,
					lean = -6,
					look = -8,
					la = 6,
					ra = 10,
					lf = 1.15,
					lh = 0.12,
					lp = 20,
					rf = 1.05,
					rh = 0.25,
					rp = 25,
				}),
			},
			{ at = 5, pose = LEDGE },
			{ at = 8, pose = with(LEDGE, { px = 1.08, rf = 2.76, lf = 2.7 }), ease = "out" },
			{ at = 13, pose = with(LEDGE, { px = 0.98, lean = -58, rh = 0.5, lh = 0.2, rf = 2.6, lf = 2.54 }) },
			{
				at = 19,
				pose = with(
					SWEEP_ARMED,
					{ px = 0.25, py = -0.9, lean = 26, twist = -10, lf = 0.75, lp = -10, rf = -0.05, rh = 0, rp = -46 }
				),
			},
			{ at = 25, pose = REBOUND },
			{ at = 30, pose = GUARD },
		},
	},
	AirForward = {
		legs = "air",
		enter = 6,
		keys = {
			{ at = 4, pose = SCYTHE_ARMED },
			{ at = 7, pose = with(SCYTHE_ARMED, { px = -0.22, lean = 34, rt = 118, rk = 132 }) },
			{ at = 8, pose = SCYTHE },
			{
				at = 11,
				pose = with(SCYTHE, { hip = -4, lean = 4, twist = 14, la = 84, ra = -96, rt = 60, rp = 12, lt = -46 }),
				ease = "linear",
			},
			{
				at = 15,
				pose = with(
					SCYTHE,
					{ px = 0.7, hip = 2, lean = 12, twist = 18, la = 70, ra = -100, rt = 52, rp = 4, lt = -50 }
				),
				ease = "out",
			},
			{ at = 20, pose = with(FALL, { px = 0.2, lean = 20, rt = 72, rk = 60, lt = -20 }) },
			{ at = 27, pose = FALL },
		},
	},
	SpecialNeutral = {
		legs = "ground",
		enter = 4,
		leave = 5,
		keys = {
			{ at = 4, pose = ROCKET_HEAVE },
			-- Le tube tombe sur l'épaule en même temps que le corps, un peu trop bas, puis se cale
			{
				at = 9,
				pose = with(
					ROCKET_AIM,
					{ py = -0.84, hip = 6, lean = 20, look = -4, ra = 38, rel = 56, rwr = -10, rf = -1.64 }
				),
				ease = "in",
			},
			{ at = 12, pose = ROCKET_AIM },
			{ at = 14, pose = ROCKET_AIM },
			{ at = 15, pose = ROCKET_KICK },
			{ at = 17, pose = ROCKET_KICK_END },
			{ at = 20, pose = ROCKET_RECOIL, ease = "out" },
			{ at = 24, pose = with(ROCKET_RECOIL, { px = -0.68, lean = -23, lh = 0.24, lp = 20, ra = 74 }) },
			{ at = 30, pose = ROCKET_LOWER },
			{ at = 33, pose = with(REBOUND, { ra = -20, rel = 58 }) },
			{ at = 36, pose = GUARD },
		},
		-- En l'air : mêmes bustes et mêmes ticks, donc même tube ; au tir, les jambes partent devant et le buste derrière
		air = {
			legs = "air",
			enter = 7,
			leave = 8,
			keys = {
				{
					at = 4,
					pose = aloft(ROCKET_HEAVE, { py = 0.1, lt = 40, lk = 54, lp = -30, rt = -20, rk = 40, rp = -70 }),
				},
				{
					at = 9,
					pose = aloft(ROCKET_AIM, {
						py = -0.84,
						hip = 6,
						lean = 20,
						look = -4,
						ra = 38,
						rel = 56,
						rwr = -10,
						lt = 112,
						lk = 110,
						lp = -6,
						rt = -18,
						rk = 62,
						rp = -86,
					}),
					ease = "in",
				},
				{ at = 12, pose = aloft(ROCKET_AIM, { lt = 106, lk = 104, lp = -6, rt = -24, rk = 56, rp = -86 }) },
				{ at = 14, pose = aloft(ROCKET_AIM, { lt = 106, lk = 104, lp = -6, rt = -24, rk = 56, rp = -86 }) },
				{ at = 15, pose = aloft(ROCKET_KICK, { lt = 106, lk = 90, lp = 4, rt = -8, rk = 78, rp = -78 }) },
				{ at = 17, pose = aloft(ROCKET_KICK_END, { lt = 106, lk = 62, lp = 20, rt = 26, rk = 98, rp = -46 }) },
				{
					at = 20,
					pose = aloft(ROCKET_RECOIL, { lt = 104, lk = 30, lp = 44, rt = 74, rk = 78, rp = 0 }),
					ease = "out",
				},
				{
					at = 24,
					pose = aloft(
						ROCKET_RECOIL,
						{ px = -0.68, lean = -23, ra = 74, lt = 96, lk = 36, lp = 32, rt = 68, rk = 80, rp = -8 }
					),
				},
				{
					at = 30,
					pose = aloft(ROCKET_LOWER, { py = -0.15, lt = 24, lk = 48, lp = -36, rt = 52, rk = 80, rp = -36 }),
				},
				{ at = 36, pose = with(FALL, { ra = -50, rel = 40 }) },
			},
		},
	},
}

return MoveAnimations
