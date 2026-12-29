-- Fabrique des pistes d'animation (KeyframeSequence) à partir de poses en données, sous Lune.
--
-- Une pose est une table plate de nombres (degrés, studs), 0 quand une clé manque :
--   bassin    px, py (avance, hauteur), prx, pry, prz (rotation), pcf, pcy (centre de rotation, depuis le pivot
--             des hanches : un salto tourne autour du corps groupé plutôt que des hanches)
--   buste     waist_x/y/z, neck_x/y/z
--   bras      lsh_x/y/z, lel, lwr (gauche), rsh_x/y/z, rel, rwr (droit)
--   jambes, pistes au sol (`legs = "ik"`) : lf, lh, lp (avance de la cheville, hauteur du point le plus bas du pied
--             au-dessus du sol, inclinaison du pied, pointe vers le haut positive), idem rf, rh, rp ; les angles
--             de hanche, genou et cheville en découlent (cinématique inverse), le pied posé ne glisse pas
--   jambes, pistes en l'air (`legs = "angles"`) : lhip, lhip_z, lknee, lankle, idem rhip, rhip_z, rknee, rankle
--
-- Rotation X positive : un membre qui pend part vers l'avant, le haut du buste part vers l'arrière. Le genou se
-- plie en négatif, le coude en positif.
local roblox = require("@lune/roblox")

local Rig = require("./Rig")

local CFrame = roblox.CFrame
local Instance = roblox.Instance

local Builder = {}

-- Fin tenue (secondes) ajoutée aux pistes non bouclées : Client.AnimationController fige une piste non bouclée
-- AnimationConfig.HOLD_MARGIN (0,15 s) avant sa fin ; sans cette fin, la pose figée ne serait pas la dernière
Builder.HOLD_TAIL = 0.2

export type Spec = { [string]: number }
export type Ease = "linear" | "smooth" | "out" | "in"
export type Key = { t: number, pose: Spec, ease: Ease? }
export type Clip = {
	name: string,
	length: number,
	loop: boolean,
	-- Échantillons par seconde : chaque échantillon devient une image clé linéaire
	rate: number,
	legs: "ik" | "angles",
	at: (t: number) -> Spec,
}

-- Rapport de fabrication d'une piste : nombre d'images clés, allonge maximale des jambes (1 = tendues), point le
-- plus bas des pieds par rapport au sol, et position de la cheville de chaque pied à chaque échantillon.
export type Report = {
	keyframes: number,
	reach: number,
	lowest: number,
	ankles: { { t: number, left: number, right: number, leftLow: number, rightLow: number } },
}

local EASES: { [string]: (number) -> number } = {
	linear = function(a)
		return a
	end,
	smooth = function(a)
		return a * a * (3 - 2 * a)
	end,
	out = function(a)
		return 1 - (1 - a) * (1 - a)
	end,
	["in"] = function(a)
		return a * a
	end,
}

-- Cette méthode permet de mélanger deux poses lorsqu'une piste passe de l'une à l'autre (`alpha` de 0 à 1) ; une
-- clé absente d'une pose vaut 0.
function Builder.blend(a: Spec, b: Spec, alpha: number): Spec
	local result = {}
	for key, value in a do
		result[key] = value + ((b[key] or 0) - value) * alpha
	end
	for key, value in b do
		if a[key] == nil then
			result[key] = value * alpha
		end
	end
	return result
end

-- Cette méthode permet de fusionner une pose de base et des retouches lorsqu'une image clé ne change que quelques
-- articulations.
function Builder.with(base: Spec, changes: Spec): Spec
	local result = table.clone(base)
	for key, value in changes do
		result[key] = value
	end
	return result
end

-- Cette méthode permet de construire la fonction d'une piste à images clés lorsqu'elle est décrite par une suite
-- de poses datées ; `ease` d'une clé règle l'arrivée sur elle depuis la précédente (lissée par défaut).
function Builder.keyed(keys: { Key }): (number) -> Spec
	return function(t)
		if t <= keys[1].t then
			return keys[1].pose
		end
		for index = 2, #keys do
			local key = keys[index]
			if t <= key.t then
				local previous = keys[index - 1]
				local alpha = (t - previous.t) / (key.t - previous.t)
				return Builder.blend(previous.pose, key.pose, EASES[key.ease or "smooth"](alpha))
			end
		end
		return keys[#keys].pose
	end
end

-- Cette méthode permet de donner la hauteur de la cheville au-dessus du point le plus bas du pied lorsque le pied
-- est incliné de `pitch` degrés (pointe vers le haut positive).
function Builder.ankleHeight(pitch: number): number
	local angle = math.rad(pitch)
	local lowest = math.huge
	for _, x in { -Rig.FOOT_HALF_LENGTH, Rig.FOOT_HALF_LENGTH } do
		lowest = math.min(lowest, x * math.sin(angle) - Rig.ANKLE_TO_SOLE * math.cos(angle))
	end
	return -lowest
end

-- Cette méthode permet de calculer les angles de hanche, genou et cheville d'une jambe lorsque la cheville doit
-- atteindre un point (repère du HumanoidRootPart, plan de profil) : genou vers l'avant, pied à l'inclinaison voulue.
-- Retourne aussi l'allonge (distance hanche-cheville rapportée à la jambe tendue).
local function solveLeg(
	hipF: number,
	hipY: number,
	ankleF: number,
	ankleY: number,
	pelvisPitch: number,
	footPitch: number
): (number, number, number, number)
	local thigh, shin = Rig.THIGH, Rig.SHIN
	local dF, dY = ankleF - hipF, ankleY - hipY
	local distance = math.sqrt(dF * dF + dY * dY)
	local reach = distance / (thigh + shin)
	distance = math.clamp(distance, math.abs(thigh - shin) + 1e-4, (thigh + shin) * 0.9999)
	local direction = math.atan2(dF, -dY)
	local atHip =
		math.acos(math.clamp((thigh * thigh + distance * distance - shin * shin) / (2 * thigh * distance), -1, 1))
	local atAnkle =
		math.acos(math.clamp((shin * shin + distance * distance - thigh * thigh) / (2 * shin * distance), -1, 1))
	local thighAngle = math.deg(direction + atHip)
	local shinAngle = math.deg(direction - atAnkle)
	return thighAngle - pelvisPitch, shinAngle - thighAngle, footPitch - shinAngle, reach
end

-- Cette méthode permet de donner la rotation d'une articulation lorsqu'elle est décrite en degrés.
local function angles(x: number, y: number, z: number): any
	return CFrame.Angles(math.rad(x), math.rad(y), math.rad(z))
end

-- Cette méthode permet de convertir une pose en transformations d'articulations (Pose.CFrame) lorsqu'une piste est
-- échantillonnée ; pour des jambes en cinématique inverse, retourne aussi l'allonge et les pieds (avance de la
-- cheville, point le plus bas par rapport au sol).
function Builder.solve(pose: Spec, legs: "ik" | "angles"): ({ [string]: any }, number, { [string]: { number } })
	local function v(key: string): number
		return pose[key] or 0
	end
	local pivot = CFrame.new(0, v("pcy"), -v("pcf"))
	local root = CFrame.new(0, v("py"), -v("px")) * pivot * angles(v("prx"), v("pry"), v("prz")) * pivot:Inverse()
	local joints: { [string]: any } = {
		Root = root,
		Waist = angles(v("waist_x"), v("waist_y"), v("waist_z")),
		Neck = angles(v("neck_x"), v("neck_y"), v("neck_z")),
		LeftShoulder = angles(v("lsh_x"), v("lsh_y"), v("lsh_z")),
		LeftElbow = angles(v("lel"), 0, 0),
		LeftWrist = angles(v("lwr"), 0, 0),
		RightShoulder = angles(v("rsh_x"), v("rsh_y"), v("rsh_z")),
		RightElbow = angles(v("rel"), 0, 0),
		RightWrist = angles(v("rwr"), 0, 0),
	}
	local reach = 0
	local feet = {}
	for side, prefix in { Left = "l", Right = "r" } do
		if legs == "ik" then
			local hip = root * roblox.Vector3.new(if side == "Left" then -Rig.HIP_X else Rig.HIP_X, 0, 0)
			local footPitch = v(prefix .. "p")
			local ankleF = v(prefix .. "f")
			local ankleY = Rig.GROUND_Y + v(prefix .. "h") + Builder.ankleHeight(footPitch)
			local hipX, kneeX, ankleX, legReach =
				solveLeg(-hip.Z, Rig.HIP_Y + hip.Y, ankleF, ankleY, v("prx"), footPitch)
			reach = math.max(reach, legReach)
			joints[side .. "Hip"] = angles(hipX, 0, v(prefix .. "hip_z"))
			joints[side .. "Knee"] = angles(kneeX, 0, 0)
			joints[side .. "Ankle"] = angles(ankleX, 0, 0)
			feet[side] = { ankleF, v(prefix .. "h") }
		else
			joints[side .. "Hip"] = angles(v(prefix .. "hip"), 0, v(prefix .. "hip_z"))
			joints[side .. "Knee"] = angles(v(prefix .. "knee"), 0, 0)
			joints[side .. "Ankle"] = angles(v(prefix .. "ankle"), 0, 0)
		end
	end
	return joints, reach, feet
end

-- Cette méthode permet de fabriquer une image clé lorsque la transformation de chaque pièce est connue : arborescence
-- des Pose depuis le HumanoidRootPart, `joints` donné parent avant enfant, interpolation linéaire.
function Builder.keyframe(
	time: number,
	joints: { { part: string, parent: string } },
	transforms: { [string]: any }
): any
	local keyframe = Instance.new("Keyframe")
	keyframe.Time = time
	local rootPose = Instance.new("Pose")
	rootPose.Name = "HumanoidRootPart"
	rootPose.Weight = 0
	rootPose.Parent = keyframe
	local poses = { HumanoidRootPart = rootPose }
	for _, joint in joints do
		local pose = Instance.new("Pose")
		pose.Name = joint.part
		pose.CFrame = transforms[joint.part]
		pose.Weight = 1
		pose.EasingStyle = roblox.Enum.PoseEasingStyle.Linear
		pose.EasingDirection = roblox.Enum.PoseEasingDirection.In
		pose.Parent = poses[joint.parent]
		poses[joint.part] = pose
	end
	return keyframe
end

-- Ordre parent avant enfant : Root, Waist, puis les membres
local ORDER = {
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"LeftElbow",
	"LeftWrist",
	"RightShoulder",
	"RightElbow",
	"RightWrist",
	"LeftHip",
	"LeftKnee",
	"LeftAnkle",
	"RightHip",
	"RightKnee",
	"RightAnkle",
}

-- Cette méthode permet de fabriquer la KeyframeSequence d'une piste lorsqu'on la construit : la piste est
-- échantillonnée à `clip.rate` images par seconde, chaque échantillon devient une image clé à interpolation linéaire.
function Builder.sequence(clip: Clip): (any, Report)
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = clip.name
	sequence.Loop = clip.loop
	sequence.Priority = roblox.Enum.AnimationPriority.Movement

	local count = math.max(1, math.ceil(clip.length * clip.rate - 1e-6))
	local times = {}
	for index = 0, count do
		table.insert(times, clip.length * index / count)
	end
	if not clip.loop then
		table.insert(times, clip.length + Builder.HOLD_TAIL)
	end
	local report: Report = { keyframes = #times, reach = 0, lowest = math.huge, ankles = {} }
	for _, t in times do
		local joints, reach, feet = Builder.solve(clip.at(math.min(t, clip.length)), clip.legs)
		report.reach = math.max(report.reach, reach)
		if feet.Left then
			report.lowest = math.min(report.lowest, feet.Left[2], feet.Right[2])
			table.insert(report.ankles, {
				t = t,
				left = feet.Left[1],
				right = feet.Right[1],
				leftLow = feet.Left[2],
				rightLow = feet.Right[2],
			})
		end

		local order, transforms = {}, {}
		for index, name in ORDER do
			order[index] = Rig.JOINTS[name]
			transforms[Rig.JOINTS[name].part] = joints[name]
		end
		Builder.keyframe(t, order, transforms).Parent = sequence
	end
	return sequence, report
end

return Builder
