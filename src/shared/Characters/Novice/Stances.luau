-- Postures du premier personnage d'où partent et où finissent ses gestes, et de quoi en dériver d'autres. Partagées par ses
-- attaques (MoveAnimations) et ses gestes d'états (StateAnimations). Clés des poses : Shared.Combat.BodyPose.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Pose = Types.BodyPose

local Stances = {}

-- Cette méthode permet de décrire une pose clé par ce qui la distingue d'une autre lorsqu'un geste ne change que
-- quelques parties du corps.
function Stances.with(base: Pose, changes: Pose): Pose
	local result = table.clone(base)
	for key, value in changes do
		result[key] = value
	end
	return result
end

-- Garde au repos et chute (tools/animations/Novice.luau), décrites de profil : là où finissent les coups
Stances.GUARD = {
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
Stances.FALL = {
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
Stances.REBOUND = Stances.with(Stances.GUARD, { py = -0.14, lean = 3, look = 4, la = 52, lel = 60, ra = -24, rel = 56 })

-- Cette méthode permet de donner la version en l'air d'une pose au sol lorsqu'un geste a les deux : même buste, jambes libres.
function Stances.aloft(pose: Pose, legs: Pose): Pose
	local result = Stances.with(pose, legs)
	for _, key in { "lf", "lh", "rf", "rh" } do
		result[key] = nil
	end
	return result
end

-- Boule : genoux contre la poitrine, menton rentré. Elle tourne autour de son milieu (`cf`, `cy`), qui est plus bas que les
-- hanches d'un corps debout puisqu'elle est au sol ;
-- décrite trop bas exprès, le moteur la pose sur le sol à chaque image (`whole`)
Stances.BALL = {
	py = -1.25,
	cf = 0.55,
	cy = -0.8,
	hip = 30,
	lean = 74,
	look = -120,
	la = 40,
	lz = -8,
	lel = 66,
	ra = 40,
	rz = -8,
	rel = 66,
	lt = 118,
	lk = 138,
	lp = -40,
	rt = 108,
	rk = 134,
	rp = -44,
}
-- Relevé d'une roulade : accroupi, une main au sol
Stances.RISING = {
	py = -0.8,
	hip = 18,
	lean = 40,
	look = -8,
	la = 40,
	lz = 8,
	lel = 26,
	ra = 10,
	rz = 12,
	rel = 40,
	lt = 78,
	lk = 92,
	lp = -4,
	rt = 14,
	rk = 94,
	rp = -66,
}
-- La garde, jambes libres
Stances.STANDING = {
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
	lt = 40,
	lk = 43,
	rt = 0,
	rk = 42,
	rp = -20,
}

return Stances
