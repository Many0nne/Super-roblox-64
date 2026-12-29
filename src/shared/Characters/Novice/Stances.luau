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

return Stances
