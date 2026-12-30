-- Animations des attaques du premier personnage : poses clés de profil, calées au tick près sur les durées du kit
-- (Characters.Novice.Moves). Clés des poses et signes des angles : Shared.Combat.BodyPose. Lecture : Shared.Combat.MoveAnimation.
-- Partout trois temps : un armé qui recule à l'opposé du coup, une frappe atteinte d'un coup au premier tick actif et tenue
-- un peu après la fenêtre, un retour long qui dépasse la garde. Principes relevés sur 12 personnages de référence
-- (docs/combat.md, « Animations des coups ») ; poses et courbes originales.
-- La caméra voit le côté droit : le bras et la jambe droits frappent.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Stances = require(ReplicatedStorage.Shared.Characters.Novice.Stances)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Pose = Types.BodyPose

local GUARD, FALL, REBOUND, STANDING = Stances.GUARD, Stances.FALL, Stances.REBOUND, Stances.STANDING
local with, aloft = Stances.with, Stances.aloft

-- Cette méthode permet de placer un corps qui se renverse lorsqu'une pose clé le décrit : hanches à `x`, `y` de leur place debout, tournées
-- de `roll` autour d'elles-mêmes (sans cela, `px` et `py` se compteraient dans le repère du corps tourné).
local function swung(base: Pose, x: number, y: number, roll: number, changes: Pose?): Pose
	local pose = with(base, changes or {})
	pose.px, pose.cf, pose.py, pose.cy, pose.roll = x, x, y, y, roll
	return pose
end

-- Direct : coup de poing droit en fente plongeante. Le poing est à peine armé (une image), puis le corps entier part derrière lui
local JAB_ARMED: Pose = with(GUARD, {
	px = 0.1,
	py = -0.5,
	hipy = -20,
	lean = 8,
	twist = -36,
	look = 0,
	looky = -8,
	la = 48,
	lel = 50,
	ra = -40,
	rel = 110,
	lf = 1,
	rp = -26,
})
local JAB: Pose = {
	px = 1.65,
	py = -0.78,
	hip = 20,
	hipy = 30,
	lean = 32,
	twist = 46,
	look = 2,
	looky = 12,
	la = -52,
	lz = 14,
	lel = 70,
	ra = 71,
	rz = -4,
	rax = 0.45,
	lf = 2.65,
	rf = 0.05,
	rp = -50,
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
	px = 3.55,
	py = -0.62,
	hip = 34,
	lean = 54,
	look = 4,
	la = 85,
	lz = -12,
	lax = 0.45,
	ra = 85,
	rz = -12,
	rax = 0.45,
	lf = 4.5,
	rf = 1.75,
	rp = -60,
}

-- Fauchée : il se jette pieds devant, couché en arrière, et fauche en ciseaux : la jambe droite de haut en bas, puis la gauche
local SCYTHE_ARMED: Pose = {
	px = -0.15,
	py = 0.1,
	hip = 18,
	lean = 34,
	twist = -18,
	look = -8,
	la = 64,
	lel = 70,
	ra = -30,
	rel = 60,
	lt = 70,
	lk = 112,
	lp = -40,
	rt = 112,
	rk = 130,
	rp = -20,
}
local SCYTHE: Pose = {
	px = 2.35,
	py = 0.25,
	hip = -54,
	hipy = 10,
	lean = -76,
	twist = 6,
	look = -30,
	la = -18,
	lz = 26,
	lel = 14,
	ra = -40,
	rz = 24,
	rel = 14,
	rlx = 0.45,
	lt = 74,
	lk = 84,
	lp = 10,
	rt = 98,
	rk = 0,
	rp = 76,
}

-- Coup d'élan : la jambe droite part derrière, puis coup de pied de côté loin devant ; le corps bondit derrière elle et se couche en
-- arrière. La jambe se replie avant de perdre sa force
local KICK_ARMED: Pose = {
	px = -0.05,
	py = -0.42,
	hip = 14,
	lean = 34,
	twist = -28,
	look = 0,
	la = 102,
	lz = 8,
	lel = 20,
	ra = -66,
	rz = 14,
	rel = 25,
	lf = 0.35,
	rf = -1.2,
	rh = 0.62,
	rp = -80,
}
local KICK: Pose = {
	px = 4,
	py = 0.05,
	hip = -34,
	hipy = 14,
	lean = -52,
	twist = 12,
	look = -2,
	la = 64,
	lz = 12,
	lel = 85,
	ra = -28,
	rz = 14,
	rel = 15,
	rlx = 0.45,
	lf = 3.4,
	lp = -38,
	rf = 6.3,
	rh = 1.65,
	rp = 66,
}

-- Montant : ramassé jusqu'au sol, puis uppercut droit qui part de devant lui, l'arrache du sol et finit au-dessus de la tête
local UPPERCUT_ARMED: Pose = {
	px = 0.05,
	py = -0.95,
	hip = 16,
	hipy = -20,
	lean = 48,
	twist = -34,
	look = -14,
	la = 34,
	lel = 80,
	ra = -40,
	rz = 10,
	rel = 40,
	lf = 0.6,
	rf = -0.42,
	rp = -40,
}
local UPPERCUT: Pose = {
	px = 0.05,
	py = 1.0,
	hip = -6,
	hipy = 24,
	lean = -6,
	twist = 34,
	tilt = 20,
	look = 38,
	looky = 10,
	la = -30,
	lz = 16,
	lel = 60,
	ra = 181,
	rz = -4,
	rax = 0.45,
	lf = -0.15,
	lh = 0.83,
	lp = -62,
	rf = 0.45,
	rh = 1.58,
	rp = -36,
}

-- Balayage : il se jette assis au ras du sol, mains derrière, la jambe droite file loin devant ; le corps la rattrape aussitôt
local SWEEP_ARMED: Pose = {
	px = 0.1,
	py = -1.05,
	hip = 14,
	lean = 34,
	twist = -24,
	look = -4,
	la = 52,
	lel = 60,
	ra = -20,
	rel = 60,
	lf = 0.45,
	lp = -15,
	rf = 0.15,
	rh = 0.3,
	rp = -42,
}
local SWEEP: Pose = {
	px = 3.15,
	py = -1.14,
	hip = -28,
	lean = -46,
	twist = -14,
	look = -6,
	la = -30,
	lz = 12,
	ra = -22,
	rz = 12,
	rlx = 0.45,
	lf = 3.7,
	lp = 0,
	rf = 5.4,
	rh = 0.04,
	rp = 62,
}

-- Ruée : il plonge et glisse sur la hanche, la jambe droite tendue devant, l'autre repliée sous lui, une main qui traîne derrière
local SLIDE_ARMED: Pose = {
	px = 0.25,
	py = -0.6,
	hip = 18,
	hipy = -10,
	lean = 40,
	twist = -20,
	look = -4,
	la = 66,
	lel = 40,
	ra = -58,
	rel = 40,
	lf = 0.85,
	lp = 6,
	rf = -0.5,
	rh = 0.25,
	rp = -46,
}
local SLIDE: Pose = {
	px = -0.35,
	py = -1.24,
	hip = -34,
	hipy = 16,
	lean = -44,
	twist = 10,
	look = -4,
	la = -34,
	lz = 16,
	lel = 4,
	ra = 58,
	rz = 14,
	rel = 40,
	lf = 0.1,
	lp = 0,
	rf = 1.62,
	rh = 0.05,
	rp = 60,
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
	px = 0.55,
	py = 0.92,
	hip = 8,
	lean = 20,
	look = 24,
	la = -212,
	lz = -13,
	ra = -212,
	rz = -13,
	lf = 0.2,
	lh = 0.78,
	lp = -60,
	rf = -0.15,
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
	px = 4.2,
	py = -0.7,
	hip = -58,
	lean = -76,
	look = 46,
	la = -8,
	lz = 24,
	ra = 6,
	rz = 24,
	lf = 5.8,
	lh = 1.7,
	lp = 84,
	llx = 0.45,
	rf = 6.0,
	rh = 2.1,
	rp = 96,
	rlx = 0.45,
}

-- Toupie : coup de pied de haie, tenu tout le saut. La jambe droite file devant et vers le bas, la gauche reste ouverte derrière : le
-- corps couvre les deux côtés sans bouger
local TOP_ARMED: Pose = {
	py = 0.1,
	hip = 6,
	lean = 22,
	twist = -20,
	look = -6,
	la = 60,
	lel = 90,
	ra = 20,
	rel = 90,
	lt = 30,
	lk = 100,
	lp = -50,
	rt = 96,
	rk = 116,
	rp = -20,
}
local TOP: Pose = {
	px = 0.35,
	py = 0.15,
	hip = -8,
	hipy = 14,
	lean = -8,
	twist = -14,
	look = -4,
	la = 104,
	lz = 22,
	lel = 34,
	ra = -70,
	rz = 40,
	rel = 24,
	rlx = 0.2,
	lt = -42,
	lk = 62,
	lp = -100,
	rt = 66,
	rk = 2,
	rp = 40,
}

-- Ruade : genoux ramassés contre le ventre, devant lui, puis les deux pieds partent ensemble loin derrière, corps à plat
local MULE_ARMED: Pose = {
	px = 0.2,
	py = 0.2,
	hip = 34,
	lean = 48,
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
	px = -1.45,
	py = 0.8,
	hip = 74,
	lean = 78,
	look = 24,
	la = 96,
	lz = 14,
	lel = 10,
	ra = 78,
	rz = 14,
	rel = 14,
	llx = 0.45,
	rlx = 0.45,
	lt = -82,
	lk = 2,
	lp = -80,
	rt = -90,
	rk = 0,
	rp = -88,
}

-- Percée : il se jette sur le dos et le pied droit fauche en arc, de devant lui à derrière en passant au-dessus ; le corps suit la jambe,
-- tête en bas, et finit son tour. Angle de la jambe à l'écran : `rt - roll` (0 vers le bas, 90 devant, 180 au-dessus)
local PIERCE: Pose = {
	lean = -8,
	look = 24,
	la = -26,
	lz = 26,
	lel = 14,
	ra = -50,
	rz = 26,
	rel = 14,
	rlx = 0.45,
	lt = 74,
	lk = 108,
	lp = -40,
	rt = 0,
	rk = 0,
	rp = 50,
}
local PIERCE_END: Pose = {
	lean = 26,
	look = -10,
	la = 50,
	lz = 14,
	lel = 50,
	ra = -20,
	rz = 14,
	rel = 50,
	lt = 60,
	lk = 104,
	lp = -40,
	rt = 84,
	rk = 110,
	rp = -40,
}

-- Talon plongeant : genoux à la poitrine, puis il martèle devant lui et sous ses pieds, une jambe après l'autre, le corps couché en
-- arrière derrière ses talons, bras écartés pour l'équilibre. STOMP : la jambe droite tendue, la gauche repliée, genou haut ; `stomp`
-- échange les jambes à chaque appui
local STOMP_ARMED: Pose = {
	px = 0.1,
	py = 0.35,
	hip = 6,
	lean = 22,
	look = -22,
	la = 120,
	lz = 20,
	lel = 40,
	ra = 128,
	rz = 20,
	rel = 40,
	lt = 104,
	lk = 122,
	lp = -30,
	rt = 112,
	rk = 126,
	rp = -10,
}
local STOMP: Pose = {
	px = 2.65,
	py = -1.05,
	hip = -20,
	lean = -34,
	look = -30,
	la = 104,
	lz = 16,
	lel = 8,
	ra = -104,
	rz = 16,
	rel = 8,
	rlx = 0.45,
	lt = 130,
	lk = 84,
	lp = 46,
	rt = 30,
	rk = 0,
	rp = 40,
}

-- Cette méthode permet de décrire un appui du martèlement lorsqu'on écrit le Talon plongeant : `left`, le pied gauche frappe ; `x`, `y`,
-- ce qui déplace le corps pour que le pied tombe dans la zone.
local function stomp(left: boolean, x: number, y: number): Pose
	local pose = with(STOMP, { px = (STOMP.px :: number) + x, py = (STOMP.py :: number) + y })
	if left then
		pose.lt, pose.lk, pose.lp, pose.llx = STOMP.rt, STOMP.rk, STOMP.rp, STOMP.rlx
		pose.rt, pose.rk, pose.rp, pose.rlx = STOMP.lt, STOMP.lk, STOMP.lp, 0
		pose.la, pose.ra = (STOMP.la :: number) + 18, (STOMP.ra :: number) + 18
	end
	return pose
end

-- Cette méthode permet de donner les poses clés des huit appuis lorsqu'on écrit le Talon plongeant : un toutes les trois images, tenu deux,
-- les jambes se croisent sur la troisième.
local function hammering(): { Types.PoseKey }
	local places = {
		{ -0.7, 0.5 },
		{ 0.3, 0.05 },
		{ -0.35, 0 },
		{ 0, 0 },
		{ -0.15, -0.05 },
		{ -0.05, 0 },
		{ 0.6, 0.4 },
		{ 0, 0.85 },
	}
	local keys: { Types.PoseKey } = {}
	for index, place in places do
		local at = 10 + (index - 1) * 3
		local left = index % 2 == 0
		table.insert(keys, { at = at, pose = stomp(left, place[1], place[2]) })
		table.insert(keys, { at = at + 1, pose = stomp(left, place[1] + 0.08, place[2] - 0.08) })
		if index < #places then
			-- Les deux genoux remontent ensemble, le corps rebondit : l'appui suivant se lit comme un coup de plus
			table.insert(keys, {
				at = at + 2,
				pose = with(
					stomp(left, place[1] - 0.1, place[2] + 0.4),
					{ lt = 84, lk = 84, rt = 84, rk = 84, llx = 0, rlx = 0 }
				),
			})
		end
	end
	return keys
end

-- Attaque de remontée : il plante les mains au sol, la tête en bas, et les deux pieds passent par-dessus lui ; ils partent devant et
-- vers le haut, puis retombent en le remettant debout. Un tour complet vers l'avant (`roll`), le moteur garde les mains au sol
local LEDGE_ARMED: Pose = {
	px = 0.2,
	py = -0.6,
	cy = 0.4,
	roll = 86,
	lean = 14,
	look = 20,
	la = 150,
	lel = 24,
	ra = 146,
	rel = 24,
	lt = 80,
	lk = 100,
	lp = -40,
	rt = 66,
	rk = 96,
	rp = -46,
}
local LEDGE: Pose = {
	cy = 0.4,
	roll = 202,
	lean = -6,
	look = 34,
	la = 172,
	lz = 6,
	ra = 178,
	rz = 6,
	llx = 0.35,
	rlx = 0.35,
	lt = -18,
	lk = 2,
	lp = -20,
	lo = 3,
	rt = -26,
	rk = 2,
	rp = -26,
	ro = 3,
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

-- Cette méthode permet de mettre bout à bout des poses clés lorsqu'une partie d'un geste est calculée.
local function after(...: { Types.PoseKey }): { Types.PoseKey }
	local keys = {}
	for _, list in { ... } do
		table.move(list, 1, #list, #keys + 1, keys)
	end
	return keys
end

local MoveAnimations: { [string]: Types.MoveAnimation } = {
	GroundNeutral = {
		legs = "ground",
		enter = 2,
		leave = 4,
		keys = {
			{ at = 1, pose = JAB_ARMED },
			{ at = 2, pose = JAB },
			{ at = 6, pose = with(JAB, { px = 1.72, twist = 50, ra = 69 }), ease = "out" },
			{
				at = 11,
				pose = with(JAB, {
					px = 0.6,
					py = -0.46,
					lean = 14,
					twist = 8,
					la = 4,
					ra = 50,
					rel = 82,
					rax = 0,
					lf = 1.3,
					lh = 0.06,
					rf = -0.5,
					rp = -34,
				}),
			},
			{ at = 14, pose = with(REBOUND, { px = 0.08 }) },
			{ at = 17, pose = GUARD },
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
			{ at = 14, pose = with(HAMMER_FULL, { px = -0.56, py = -0.84, lean = -32, la = 220, ra = 216 }) },
			-- Une seule image de passage : les poings au-dessus de la tête, le corps déjà lancé
			{
				at = 15,
				pose = with(HAMMER, {
					px = 1.5,
					py = -0.2,
					hip = 8,
					lean = 14,
					la = 164,
					lax = 0,
					ra = 164,
					rax = 0,
					lf = 2.9,
					lh = 0.4,
					lp = 15,
					rf = 0.1,
					rp = -40,
				}),
				ease = "in",
			},
			{ at = 16, pose = HAMMER },
			{ at = 17, pose = with(HAMMER, { lean = 57, la = 83, ra = 83 }) },
			-- Le poids se rassoit : les poings touchent encore, de moins en moins loin
			{ at = 18, pose = with(HAMMER, { px = 3.05, py = -0.7, lean = 58, la = 80, ra = 80, lf = 4.1, rf = 1.4 }) },
			{
				at = 19,
				pose = with(HAMMER, { px = 2.75, py = -0.62, lean = 50, la = 84, ra = 84, lf = 3.8, rf = 1.1 }),
			},
			{
				at = 20,
				pose = with(HAMMER, {
					px = 2.0,
					py = -0.6,
					lean = 42,
					la = 84,
					lax = 0.2,
					ra = 84,
					rax = 0.2,
					lf = 3.1,
					rf = 0.4,
				}),
			},
			{
				at = 27,
				pose = with(HAMMER, {
					px = 1.3,
					py = -0.86,
					lean = 56,
					la = 66,
					lax = 0,
					ra = 66,
					rax = 0,
					look = -8,
					lf = 2.3,
					rf = -0.2,
				}),
				ease = "out",
			},
			{
				at = 39,
				pose = with(HAMMER, {
					px = 0.5,
					py = -0.5,
					hip = 12,
					lean = 26,
					la = 48,
					lax = 0,
					lel = 40,
					ra = 20,
					rax = 0,
					rel = 40,
					lf = 1.2,
					lh = 0.12,
					rf = -0.65,
					rp = -26,
				}),
			},
			{ at = 46, pose = REBOUND },
			{ at = 53, pose = GUARD },
		},
	},
	TiltForward = {
		legs = "ground",
		enter = 4,
		keys = {
			{ at = 4, pose = KICK_ARMED },
			{
				at = 7,
				pose = with(KICK_ARMED, { px = 0.1, lean = 38, twist = -32, la = 108, ra = -76, rf = -1.1, rh = 0.8 }),
			},
			-- Une image de passage : le genou monte devant le corps qui bondit
			{
				at = 8,
				pose = with(KICK, {
					px = 1.9,
					py = -0.12,
					hip = -8,
					lean = -8,
					la = 80,
					ra = 10,
					rlx = 0,
					lf = 1.7,
					lp = -20,
					rf = 2.7,
					rh = 1.2,
					rp = 20,
				}),
			},
			{ at = 9, pose = KICK },
			{ at = 13, pose = with(KICK, { px = 3.95, lean = -56, rf = 6.25 }), ease = "out" },
			-- La jambe se replie : elle touche encore, moins loin
			{ at = 14, pose = with(KICK, { px = 3.2, lean = -48, rlx = 0.4, lf = 2.6, rf = 5.45, rh = 1.45 }) },
			{ at = 16, pose = with(KICK, { px = 2.85, lean = -36, rlx = 0.3, lf = 2.25, rf = 4.95, rh = 1.2 }) },
			{
				at = 17,
				pose = with(KICK, {
					px = 2,
					py = -0.15,
					hip = -14,
					lean = -16,
					la = 54,
					ra = -14,
					rel = 40,
					rlx = 0,
					lf = 1.7,
					lp = -16,
					rf = 3,
					rh = 0.5,
					rp = 34,
				}),
			},
			{
				at = 23,
				pose = with(GUARD, {
					px = 1.15,
					py = -0.5,
					lean = 26,
					twist = 4,
					look = -4,
					la = 30,
					ra = 6,
					rel = 60,
					lf = 1.2,
					lh = 0.03,
					lp = -10,
					rf = 1.7,
					rp = 0,
				}),
			},
			{
				at = 31,
				pose = with(
					GUARD,
					{ px = 0.4, py = -0.36, lean = 18, twist = -10, lf = 0.85, rf = 0.1, rh = 0.12, rp = -24 }
				),
			},
			{ at = 36, pose = REBOUND },
			{ at = 42, pose = GUARD },
		},
	},
	TiltUp = {
		legs = "ground",
		enter = 3,
		keys = {
			{ at = 2, pose = UPPERCUT_ARMED },
			{ at = 4, pose = with(UPPERCUT_ARMED, { py = -1.02, lean = 54, twist = -38, ra = -50 }) },
			-- Le poing passe devant, où il touche aussi, puis au-dessus de la tête
			{
				at = 5,
				pose = with(UPPERCUT, {
					px = 1.25,
					py = 0.35,
					lean = 14,
					look = 22,
					ra = 136,
					lf = 0.35,
					lh = 0,
					lp = -54,
					rf = 0.9,
					rh = 0.7,
				}),
			},
			{
				at = 6,
				pose = with(
					UPPERCUT,
					{ px = 1.2, py = 0.6, lean = 8, look = 28, ra = 146, lf = 0.1, lh = 0.2, rh = 1 }
				),
			},
			{ at = 7, pose = UPPERCUT },
			{ at = 11, pose = with(UPPERCUT, { py = 1.08, lean = -10, ra = 184, rh = 1.73, lh = 0.93 }), ease = "out" },
			{
				at = 16,
				pose = with(
					UPPERCUT,
					{ px = 0.05, py = 0.35, lean = -12, ra = 190, rax = 0.35, lf = 0.1, lh = 0, lp = -44, rh = 0.55 }
				),
				ease = "in",
			},
			{
				at = 20,
				pose = with(GUARD, {
					py = -0.72,
					lean = 26,
					twist = 10,
					look = 0,
					ra = 120,
					rel = 40,
					la = 16,
					lel = 60,
					rf = -0.35,
					rp = -32,
				}),
			},
			{
				at = 27,
				pose = with(
					GUARD,
					{ py = -0.6, lean = 26, twist = -6, look = -8, ra = 30, rel = 56, la = 26, rp = -28 }
				),
			},
			{ at = 35, pose = REBOUND },
			{ at = 41, pose = GUARD },
		},
	},
	TiltDown = {
		legs = "ground",
		enter = 3,
		leave = 5,
		keys = {
			{ at = 2, pose = SWEEP_ARMED },
			{ at = 4, pose = with(SWEEP_ARMED, { px = 0.3, py = -1.12, lean = 40, twist = -30, lf = 0.7, rf = 0.4 }) },
			{ at = 5, pose = SWEEP },
			{ at = 6, pose = with(SWEEP, { px = 3.17, lean = -50 }) },
			{ at = 7, pose = with(SWEEP, { px = 2.45, rlx = 0.4, lf = 2.95, rf = 4.65 }) },
			-- Le corps rattrape la jambe, qui reste tendue
			{ at = 8, pose = with(SWEEP, { px = 1.45, lean = -44, rlx = 0.3, lf = 2.05, rf = 3.5 }) },
			{ at = 14, pose = with(SWEEP, { px = 1.3, lean = -40, rlx = 0, lf = 1.95, rf = 3.1 }), ease = "out" },
			{ at = 20, pose = with(SWEEP, { px = 1, lean = -28, rlx = 0, lf = 1.6, rf = 2.6, rh = 0.1, rp = 50 }) },
			{
				at = 27,
				pose = with(
					SWEEP_ARMED,
					{ px = 0.35, py = -0.92, lean = 26, twist = -10, rf = 0.35, rh = 0.12, lf = 0.62, lp = -14 }
				),
			},
			{ at = 34, pose = with(REBOUND, { py = -0.2, lean = 8 }) },
			{ at = 39, pose = GUARD },
		},
	},
	DashAttack = {
		legs = "ground",
		enter = 4,
		keys = {
			{ at = 3, pose = SLIDE_ARMED },
			{
				at = 6,
				pose = with(
					SLIDE_ARMED,
					{ px = 0.1, py = -0.95, lean = 26, la = 40, ra = -30, rf = 0.4, rh = 0.3, rp = 0 }
				),
			},
			-- Une image de passage : la jambe file devant, le corps tombe sur la hanche
			{
				at = 7,
				pose = with(
					SLIDE,
					{ px = -0.1, py = -1.12, hip = -12, lean = -12, la = 0, ra = 20, lf = 0.3, rf = 1.35, rp = 36 }
				),
			},
			{ at = 8, pose = SLIDE },
			{ at = 14, pose = with(SLIDE, { px = -0.42, lean = -50, ra = 68, rf = 1.58 }), ease = "out" },
			{ at = 28, pose = with(SLIDE, { px = -0.3, lean = -38, ra = 50, la = -26, rf = 1.66 }) },
			{
				at = 33,
				pose = with(GUARD, {
					px = 0.05,
					py = -0.85,
					hip = 14,
					lean = 34,
					twist = -8,
					la = 40,
					lel = 40,
					ra = 6,
					rel = 50,
					lf = 0.3,
					lp = -20,
					rf = 0.95,
					rp = 0,
				}),
			},
			{ at = 37, pose = with(REBOUND, { rf = 0.1, rh = 0.08 }) },
			{ at = 40, pose = GUARD },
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
			{ at = 4, pose = RAM_FULL },
			-- Une image de passage : il se redresse, les bras encore derrière
			{
				at = 6,
				pose = with(RAM, {
					px = -0.1,
					py = -0.35,
					hip = 6,
					lean = 14,
					look = 6,
					la = -112,
					ra = -112,
					lh = 0,
					lp = -20,
					rh = 0,
					rp = -40,
					lf = 0.3,
					rf = -0.25,
				}),
			},
			-- Les poings passent derrière la tête, puis au-dessus et devant lui, le corps décollé
			{
				at = 7,
				pose = with(
					RAM,
					{ px = 0, py = 0.86, hip = -4, lean = -6, look = 34, la = -154, ra = -154, lf = 0.1, rf = -0.2 }
				),
			},
			{ at = 8, pose = RAM },
			{ at = 11, pose = with(RAM, { px = 0.6, py = 0.98, lean = 22 }), ease = "out" },
			{
				at = 12,
				pose = with(
					RAM,
					{ px = 0.9, py = 0.8, hip = 14, lean = 30, look = 14, la = -222, ra = -222, lh = 0.62, rh = 0.7 }
				),
			},
			{
				at = 15,
				pose = with(
					RAM,
					{ px = 1.0, py = 0.62, hip = 16, lean = 33, look = 10, la = -223, ra = -223, lh = 0.42, rh = 0.5 }
				),
			},
			{
				at = 19,
				pose = with(RAM, {
					px = 0.9,
					py = 0.2,
					hip = 16,
					lean = 38,
					look = 0,
					la = -242,
					ra = -244,
					lh = 0.05,
					rh = 0.12,
					lf = 0.7,
					rf = 0.1,
				}),
				ease = "in",
			},
			-- Il retombe tassé sur ses jambes et y reste, plié en deux : l'ouverture se voit
			{
				at = 22,
				pose = with(RAM_LAND, { px = 0.55, la = -298, ra = -320, lf = 1.1, rf = 0.15, rp = -50 }),
				ease = "in",
			},
			{
				at = 30,
				pose = with(
					RAM_LAND,
					{ px = 0.45, py = -0.88, lean = 56, look = -22, la = -320, ra = -338, lf = 1.0, rf = 0.1, rp = -62 }
				),
				ease = "out",
			},
			{
				at = 40,
				pose = with(
					RAM_LAND,
					{ px = 0.35, py = -0.84, lean = 52, look = -20, la = -330, ra = -348, lf = 0.9, rf = 0, rp = -60 }
				),
			},
			{
				at = 49,
				pose = with(
					RAM_LAND,
					{ px = 0.1, py = -0.55, lean = 30, la = -320, ra = -366, rel = 40, lel = 45, lf = 0.7, rf = -0.35 }
				),
			},
			{ at = 54, pose = with(REBOUND, { la = -308, ra = -384 }) },
			{ at = 59, pose = with(GUARD, { la = -316, ra = -400 }) },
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
			{ at = 4, pose = SPIN_FULL },
			{ at = 6, pose = with(SPIN_FULL, { py = -1.24, twist = -84, ra = -96 }) },
			-- Une image de passage : il bascule en arrière, les mains cherchent le sol
			{
				at = 7,
				pose = with(SPIN_FULL, {
					px = 0.9,
					py = -1.05,
					hip = -26,
					hipy = -10,
					lean = -30,
					twist = -30,
					look = 20,
					la = 20,
					lel = 20,
					ra = -30,
					rel = 10,
					lf = 2.0,
					lh = 0.5,
					lp = 30,
					rf = 0.9,
					rp = -20,
				}),
			},
			-- Il se jette sur les mains, les deux jambes lancées loin devant
			{
				at = 8,
				pose = with(SPIN, { px = 2.35, lf = 3.85, lh = 1.3, rf = 4.05, rh = 1.7, llx = 0.2, rlx = 0.2 }),
			},
			{ at = 9, pose = SPIN },
			{ at = 11, pose = with(SPIN, { px = 4.3, rf = 6.1, lf = 5.9 }), ease = "out" },
			{ at = 12, pose = with(SPIN, { px = 2.6, lf = 4.1, lh = 1.5, rf = 4.3, rh = 1.9, llx = 0.2, rlx = 0.2 }) },
			{ at = 16, pose = with(SPIN, { px = 2.1, lf = 3.6, lh = 1.4, rf = 3.8, rh = 1.8, llx = 0.1, rlx = 0.1 }) },
			-- Le corps pivote sur ses mains, les jambes balaient au ras du sol, côté caméra
			{
				at = 17,
				pose = with(SPIN, { px = 1.3, lf = 2.7, lh = 0.9, rf = 2.9, rh = 1.2, llx = 0, rlx = 0, spin = -60 }),
				ease = "linear",
			},
			{
				at = 18,
				pose = with(SPIN, { px = 1.3, lf = 2.8, lh = 0.6, rf = 3.0, rh = 0.8, llx = 0, rlx = 0, spin = -120 }),
				ease = "linear",
			},
			{
				at = 19,
				pose = with(SPIN, { px = 1.4, lf = 3.0, lh = 0.5, rf = 3.2, rh = 0.7, llx = 0, rlx = 0, spin = -165 }),
				ease = "linear",
			},
			{
				at = 20,
				pose = with(SPIN, { px = 1.5, lf = 3.1, lh = 0.5, rf = 3.3, rh = 0.7, llx = 0, rlx = 0, spin = -180 }),
			},
			{
				at = 23,
				pose = with(SPIN, { px = 1.6, lf = 3.2, lh = 0.5, rf = 3.4, rh = 0.7, llx = 0, rlx = 0, spin = -180 }),
			},
			-- Dernière détente : elles repartent loin, derrière
			{
				at = 24,
				pose = with(
					SPIN,
					{ px = 2.4, lf = 4.2, lh = 0.7, rf = 4.5, rh = 1.0, llx = 0.3, rlx = 0.3, spin = -180 }
				),
			},
			{
				at = 27,
				pose = with(
					SPIN,
					{ px = 2.5, lf = 4.3, lh = 0.7, rf = 4.6, rh = 1.0, llx = 0.3, rlx = 0.3, spin = -182 }
				),
				ease = "out",
			},
			{
				at = 29,
				pose = with(SPIN, { px = 1.8, lf = 3.4, lh = 0.8, rf = 3.6, rh = 1.1, llx = 0, rlx = 0, spin = -186 }),
			},
			-- Il finit le tour en se ramassant, retour court
			{ at = 35, pose = with(SPIN_COIL, { py = -1.0, twist = 0, la = 40, ra = 10, spin = -290, rp = -34 }) },
			{ at = 40, pose = with(REBOUND, { spin = -366 }) },
			{ at = 44, pose = with(GUARD, { spin = -360 }) },
		},
	},
	AirNeutral = {
		legs = "air",
		enter = 2,
		keys = {
			{ at = 1, pose = TOP_ARMED },
			{ at = 2, pose = with(TOP_ARMED, { lean = 26, rt = 104, rk = 120 }) },
			{ at = 3, pose = TOP },
			{ at = 8, pose = with(TOP, { px = 0.45, lean = -13, la = 110, ra = -76, rt = 68 }), ease = "out" },
			-- Tenue jusqu'au bout de la fenêtre : la jambe ne cède qu'un peu, le coup faible se lit sans se fermer
			{
				at = 36,
				pose = with(TOP, { px = 0.3, lean = -2, la = 92, ra = -58, lt = -34, rt = 61 }),
				ease = "linear",
			},
			{ at = 42, pose = with(FALL, { px = 0.1, lean = 16, rt = 62, rk = 60, lt = -14, lk = 60 }) },
			{ at = 49, pose = FALL },
		},
	},
	AirBack = {
		legs = "air",
		enter = 6,
		keys = {
			{ at = 5, pose = MULE_ARMED },
			{ at = 9, pose = with(MULE_ARMED, { px = 0.42, py = 0.4, hip = 42, lean = 58, rt = 120, lt = 112 }) },
			-- Il touche d'abord des genoux, devant lui, puis les pieds traversent
			{
				at = 10,
				pose = with(
					MULE_ARMED,
					{ px = 0.35, py = 0.5, hip = 48, lean = 64, rt = 96, rk = 126, lt = 88, lk = 122 }
				),
			},
			{
				at = 11,
				pose = with(
					MULE,
					{ px = 0.1, py = 0.72, hip = 64, lean = 74, llx = 0, rlx = 0, lt = -66, lk = 34, rt = -72, rk = 28 }
				),
			},
			{ at = 12, pose = MULE },
			{ at = 13, pose = with(MULE, { px = -1.55, lt = -84, rt = -92 }) },
			{
				at = 19,
				pose = with(
					MULE,
					{ px = -1.2, py = 0.76, lean = 70, look = 14, llx = 0.3, rlx = 0.3, lt = -80, rt = -89 }
				),
				ease = "out",
			},
			{
				at = 23,
				pose = with(MULE, {
					px = -0.8,
					py = 0.5,
					hip = 54,
					lean = 56,
					look = 4,
					llx = 0,
					rlx = 0,
					lt = -46,
					lk = 30,
					rt = -56,
					rk = 26,
				}),
			},
			{
				at = 31,
				pose = with(
					FALL,
					{ px = -0.1, hip = 20, lean = 30, look = -14, rt = 36, rk = 100, lt = 14, lk = 88, ra = -40 }
				),
			},
			{ at = 39, pose = FALL },
		},
	},
	AirUp = {
		legs = "air",
		enter = 1,
		keys = {
			-- Une seule image avant la frappe : déjà couché sur le dos, la jambe ramassée
			{ at = 1, pose = swung(PIERCE, 1.3, 0.6, -46, { rlx = 0, rt = 30, rk = 80 }) },
			{ at = 2, pose = swung(PIERCE, 3.1, 0.95, -62, { rt = -8 }) },
			{ at = 3, pose = swung(PIERCE, 3.15, 1.4, -84, { rt = 6 }) },
			{ at = 4, pose = swung(PIERCE, 3.05, 1.5, -100, { rt = 20 }) },
			{ at = 5, pose = swung(PIERCE, 2.95, 1.6, -116, { rt = 32 }) },
			{ at = 6, pose = swung(PIERCE, 2.45, 1.65, -128, { rt = 36 }) },
			{ at = 7, pose = swung(PIERCE, 1.65, 2.1, -140, { rt = 38 }) },
			{ at = 8, pose = swung(PIERCE, 1.3, 2.2, -150, { rt = 36 }) },
			{ at = 9, pose = swung(PIERCE, 0.2, 1.95, -160, { rt = 38 }) },
			{ at = 11, pose = swung(PIERCE, 0.1, 1.75, -172, { rt = 42 }), ease = "out" },
			-- Retour long : la jambe se replie, le corps finit son tour
			{ at = 16, pose = swung(PIERCE, 0.05, 1.3, -196, { rlx = 0.1, rt = 40, rk = 30 }), ease = "linear" },
			{ at = 24, pose = swung(PIERCE_END, 0, 0.7, -270), ease = "linear" },
			{ at = 32, pose = swung(FALL, 0, 0.1, -348, { lean = 20, rt = 72, rk = 96, lt = 20, lk = 70 }) },
			{ at = 39, pose = swung(FALL, 0, 0, -360) },
		},
	},
	AirDown = {
		legs = "air",
		enter = 5,
		leave = 4,
		keys = after(
			{
				{ at = 5, pose = STOMP_ARMED, ease = "out" },
				{
					at = 9,
					pose = with(STOMP_ARMED, { px = 0.2, py = 0.5, lean = 14, la = 132, ra = 140, rt = 120, rk = 130 }),
				},
			},
			hammering(),
			{
				{
					at = 34,
					pose = with(
						STOMP,
						{ px = 1.2, py = -0.3, lean = -10, rlx = 0, rt = 60, rk = 50, lt = 74, lk = 90 }
					),
				},
				{ at = 38, pose = FALL },
			}
		),
	},
	LedgeAttack = {
		legs = "air",
		enter = 3,
		contact = "laid",
		keys = {
			{ at = 1, pose = LEDGE_ARMED },
			{
				at = 4,
				pose = with(
					LEDGE_ARMED,
					{ px = 0, roll = 168, la = 170, ra = 168, lel = 30, rel = 30, lt = 30, lk = 90, rt = 16, rk = 84 }
				),
			},
			{
				at = 5,
				pose = with(
					LEDGE,
					{ px = -1, roll = 200, lel = 30, rel = 30, llx = 0, rlx = 0, lt = -44, lk = 44, rt = -54, rk = 36 }
				),
			},
			{
				at = 6,
				pose = with(LEDGE, {
					px = -0.9,
					roll = 208,
					lel = 20,
					rel = 20,
					llx = 0.2,
					rlx = 0.2,
					lt = -40,
					lk = 14,
					rt = -48,
					rk = 10,
				}),
			},
			{ at = 7, pose = with(LEDGE, { px = -0.3 }) },
			{ at = 10, pose = with(LEDGE, { roll = 214, lt = -14, rt = -22 }), ease = "out" },
			{
				at = 13,
				pose = with(LEDGE, { roll = 236, llx = 0.1, rlx = 0.1, lt = -10, rt = -20, lk = 10, rk = 14 }),
				ease = "linear",
			},
			-- Les pieds retrouvent le sol, le buste suit
			{
				at = 20,
				pose = with(STANDING, {
					roll = 334,
					py = -0.7,
					lean = -30,
					look = 10,
					la = 150,
					ra = 160,
					lel = 10,
					rel = 10,
					lt = 58,
					lk = 70,
					rt = 34,
					rk = 84,
				}),
				ease = "linear",
			},
			{
				at = 26,
				pose = with(
					STANDING,
					{ roll = 360, py = -0.6, lean = 30, la = 60, ra = 20, lt = 62, lk = 74, rt = 8, rk = 66 }
				),
			},
			{
				at = 33,
				pose = with(
					STANDING,
					{ roll = 360, py = -0.14, lean = 3, look = 4, lt = 28, lk = 28, rt = -6, rk = 26 }
				),
			},
			{ at = 38, pose = with(STANDING, { roll = 360 }) },
		},
	},
	AirForward = {
		legs = "air",
		enter = 6,
		keys = {
			{ at = 5, pose = SCYTHE_ARMED },
			{
				at = 10,
				pose = with(
					SCYTHE_ARMED,
					{ px = -0.25, py = 0.2, hip = 6, lean = 16, rt = 124, rk = 136, lt = 90, lk = 122 }
				),
			},
			-- Une image de passage : les hanches filent devant, la jambe s'ouvre
			{
				at = 11,
				pose = with(
					SCYTHE,
					{ px = 1.05, hip = -24, lean = -30, rlx = 0.2, rt = 98, rk = 14, lt = 86, lk = 100 }
				),
			},
			{ at = 12, pose = SCYTHE },
			{ at = 14, pose = with(SCYTHE, { px = 2.4, rt = 92, lt = 84, lk = 70 }), ease = "linear" },
			-- Le ciseau : la droite finit en bas, la gauche passe au-dessus et retombe à son tour
			{ at = 15, pose = with(SCYTHE, { px = 1.9, rlx = 0.35, rt = 72, lt = 96, lk = 50 }) },
			{ at = 16, pose = with(SCYTHE, { px = 1.75, rlx = 0.3, rt = 66, lt = 104, lk = 24 }) },
			{ at = 17, pose = with(SCYTHE, { px = 1.4, rlx = 0, rt = 48, rk = 16, lt = 108, lk = 2, lp = 80 }) },
			{
				at = 18,
				pose = with(SCYTHE, { px = 1.45, rlx = 0, rt = 36, rk = 30, llx = 0.2, lt = 106, lk = 0, lp = 78 }),
			},
			{
				at = 19,
				pose = with(SCYTHE, { px = 1.8, rlx = 0, rt = 30, rk = 42, llx = 0.3, lt = 90, lk = 0, lp = 70 }),
			},
			{
				at = 23,
				pose = with(
					SCYTHE,
					{ px = 1.7, lean = -68, rlx = 0, rt = 24, rk = 50, llx = 0.3, lt = 80, lk = 0, lp = 62 }
				),
				ease = "out",
			},
			{
				at = 26,
				pose = with(SCYTHE, { px = 1.05, lean = -54, rlx = 0, rt = 26, rk = 60, lt = 86, lk = 4, lp = 58 }),
			},
			{
				at = 32,
				pose = with(
					FALL,
					{ px = 0.3, lean = 14, look = -14, la = 40, ra = -50, lt = 40, lk = 70, rt = 50, rk = 90 }
				),
			},
			{ at = 39, pose = FALL },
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
		cases = {
			{
				needs = { "air" },
				animation = {
					legs = "air",
					enter = 7,
					leave = 8,
					keys = {
						{
							at = 4,
							pose = aloft(
								ROCKET_HEAVE,
								{ py = 0.1, lt = 40, lk = 54, lp = -30, rt = -20, rk = 40, rp = -70 }
							),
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
						{
							at = 12,
							pose = aloft(ROCKET_AIM, { lt = 106, lk = 104, lp = -6, rt = -24, rk = 56, rp = -86 }),
						},
						{
							at = 14,
							pose = aloft(ROCKET_AIM, { lt = 106, lk = 104, lp = -6, rt = -24, rk = 56, rp = -86 }),
						},
						{
							at = 15,
							pose = aloft(ROCKET_KICK, { lt = 106, lk = 90, lp = 4, rt = -8, rk = 78, rp = -78 }),
						},
						{
							at = 17,
							pose = aloft(ROCKET_KICK_END, { lt = 106, lk = 62, lp = 20, rt = 26, rk = 98, rp = -46 }),
						},
						{
							at = 20,
							pose = aloft(ROCKET_RECOIL, { lt = 104, lk = 30, lp = 44, rt = 74, rk = 78, rp = 0 }),
							ease = "out",
						},
						{
							at = 24,
							pose = aloft(ROCKET_RECOIL, {
								px = -0.68,
								lean = -23,
								ra = 74,
								lt = 96,
								lk = 36,
								lp = 32,
								rt = 68,
								rk = 80,
								rp = -8,
							}),
						},
						{
							at = 30,
							pose = aloft(
								ROCKET_LOWER,
								{ py = -0.15, lt = 24, lk = 48, lp = -36, rt = 52, rk = 80, rp = -36 }
							),
						},
						{ at = 36, pose = with(FALL, { ra = -50, rel = 40 }) },
					},
				},
			},
		},
	},
}

return MoveAnimations
