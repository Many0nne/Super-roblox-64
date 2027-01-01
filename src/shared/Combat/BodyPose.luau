-- Pose d'un corps R15 en blocs décrite de profil, convertie en transformations d'articulations. Fonctions pures, lues par
-- le client (Client.PoseController), les tests et les outils de rendu. Voir docs/combat.md, « Animations des coups ».
--
-- Une pose est une table plate de nombres (degrés, studs) ; une clé absente vaut 0. Les angles sont ceux qu'on voit de
-- profil, pas ceux de l'articulation : un bras « à 90 » pointe devant soi quelle que soit l'inclinaison du buste.
--   bassin   px, py (avance, hauteur par rapport au corps debout), hip (penché vers l'avant), hipy (côté droit vers
--            l'avant), hipz
--   buste    lean (penché vers l'avant), twist (épaule droite vers l'avant), tilt (épaule droite vers le haut)
--   tête     look (regard vers le haut), looky (côté droit du visage vers l'avant : regard dos à la caméra), lookz
--   bras     la, ra (0 pendant, 90 devant, 180 en l'air, négatif derrière), lz, rz (écarté du corps), lel, rel (coude),
--            lwr, rwr (poignet) ; lax, rax (bras allongé, studs)
--   jambes   posées (`legs = "ground"`) : lf, lh, lp (avance de la cheville, hauteur du point le plus bas du pied au-dessus
--            du sol, pointe vers le haut), idem rf, rh, rp ; hanche, genou et cheville en découlent, le pied ne glisse pas
--            libres (`legs = "air"`) : lt (cuisse, comme un bras), lk (genou plié), lp (pied, pointe vers le haut),
--            lo (écartée), idem rt, rk, rp, ro ; dans les deux cas llx, rlx (jambe allongée, studs)
--   corps    spin (tour sur soi vers la gauche), roll (roulé vers l'avant), autour du point cf, cy (depuis les hanches) ;
--            rise (geste posé au sol, `contact` : hauteur de son point le plus bas, appliquée par MoveAnimation.onGround)
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local BodyPose = {}

-- Mesures du rig R15 en blocs commun à tous les joueurs, en studs (mêmes valeurs que tools/animations/Rig.luau)
local HIP_X = 0.5
local HIP_HEIGHT = 2
local THIGH = 0.8219
local SHIN = 0.9262
local ANKLE_TO_SOLE = 0.2519
local FOOT_HALF_LENGTH = 0.5

-- Membre allongé le temps d'une frappe (issue #128) : là où la référence grossit le poing ou le pied, le nôtre s'étire en écartant ses
-- pièces, qui se recouvrent. Leurs bouts sont arrondis : au-delà des plafonds, le coude ou le genou s'ouvre à l'écran (vu en jeu à 0,85,
-- invisible sur les rendus en blocs). Part prise à l'épaule ou à la hanche (le reste au coude ou au genou), et plafonds (studs)
local ARM_ROOT_SHARE, LEG_ROOT_SHARE = 0.6, 0.35
BodyPose.ARM_STRETCH_MAX, BodyPose.LEG_STRETCH_MAX = 0.45, 0.45

-- Clés comprises par `solve` : une autre est une faute de frappe (contrôlée par Moves.validate)
local CHANNELS = {}
for name in
	string.gmatch(
		"px py hip hipy hipz lean twist tilt look looky lookz la lz lel lwr ra rz rel rwr lf lh lp rf rh rp lt lk lo rt rk ro lax rax llx rlx spin roll cf cy rise",
		"%a+"
	)
do
	CHANNELS[name] = true
end
BodyPose.CHANNELS = table.freeze(CHANNELS)

-- Façons de poser les jambes
BodyPose.Legs = table.freeze({ Ground = "ground", Air = "air" })

-- Cette méthode permet de donner une rotation en degrés, dans l'ordre x, y, z, lorsqu'on oriente une pièce.
local function angles(x: number, y: number, z: number): CFrame
	return CFrame.Angles(math.rad(x), math.rad(y), math.rad(z))
end

-- Cette méthode permet de donner la hauteur de la cheville au-dessus du point le plus bas du pied lorsque le pied est
-- incliné de `pitch` degrés.
local function ankleHeight(pitch: number): number
	local angle = math.rad(pitch)
	return math.abs(math.sin(angle)) * FOOT_HALF_LENGTH + math.cos(angle) * ANKLE_TO_SOLE
end

-- Cette méthode permet de trouver l'angle de la cuisse et le pli du genou lorsque la cheville doit atteindre un point du
-- plan de profil (avance et hauteur depuis la hanche), genou vers l'avant ; hors de portée, la jambe est tendue vers lui. `stretch` :
-- allongement de la cuisse.
local function solveLeg(forward: number, up: number, stretch: number): (number, number)
	local thigh = THIGH + stretch
	local distance = math.sqrt(forward * forward + up * up)
	local reach = math.clamp(distance, math.abs(thigh - SHIN) + 1e-4, (thigh + SHIN) * 0.9999)
	local direction = math.atan2(forward, -up)
	local atHip = math.acos(math.clamp((thigh ^ 2 + reach ^ 2 - SHIN ^ 2) / (2 * thigh * reach), -1, 1))
	local atAnkle = math.acos(math.clamp((SHIN ^ 2 + reach ^ 2 - thigh ^ 2) / (2 * SHIN * reach), -1, 1))
	return math.deg(direction + atHip), math.deg(atHip + atAnkle)
end

-- Cette méthode permet de donner l'angle de la cuisse et le pli du genou d'une jambe posée (`prefix` : l ou r) lorsque le bassin est placé.
local function groundedLeg(pose: Types.BodyPose, pelvis: CFrame, prefix: string): (number, number)
	local hip = pelvis * Vector3.new(if prefix == "l" then -HIP_X else HIP_X, 0, 0)
	return solveLeg(
		(pose[prefix .. "f"] or 0) - (pose.px or 0) + hip.Z,
		(pose[prefix .. "h"] or 0) + ankleHeight(pose[prefix .. "p"] or 0) - HIP_HEIGHT - (pose.py or 0) - hip.Y,
		pose[prefix .. "lx"] or 0
	)
end

-- Cette méthode permet de décrire en jambes libres une pose aux pieds posés lorsqu'un geste couché (`legs = "air"`) passe par des appuis :
-- même corps, mêmes pieds.
function BodyPose.freed(pose: Types.BodyPose): Types.BodyPose
	local result = table.clone(pose)
	local pelvis = angles(-(pose.hip or 0), pose.hipy or 0, pose.hipz or 0)
	for _, prefix in { "l", "r" } do
		result[prefix .. "t"], result[prefix .. "k"] = groundedLeg(pose, pelvis, prefix)
		result[prefix .. "f"], result[prefix .. "h"] = nil, nil
	end
	return result
end

-- Cette méthode permet de convertir une pose de profil en transformations d'articulations (`Transform` des
-- AnimationConstraint, par nom) lorsqu'une image est rendue. `legs` : BodyPose.Legs.
function BodyPose.solve(pose: Types.BodyPose, legs: string): { [string]: CFrame }
	local function v(key: string): number
		return pose[key] or 0
	end
	local pivot = CFrame.new(0, v("cy"), -v("cf"))
	local whole = pivot * angles(0, v("spin"), 0) * angles(-v("roll"), 0, 0) * pivot:Inverse()
	local pelvis = angles(-v("hip"), v("hipy"), v("hipz"))
	local torso = angles(-v("lean"), v("twist"), v("tilt"))
	local inPelvis, inTorso = pelvis:Inverse(), torso:Inverse()
	-- Cette méthode permet d'écarter une pièce de celle qui la porte, le long du membre, lorsqu'il s'allonge.
	local function along(key: string, share: number): CFrame
		return CFrame.new(0, -v(key) * share, 0)
	end
	local joints = {
		Root = whole * CFrame.new(0, v("py"), -v("px")) * pelvis,
		Waist = inPelvis * torso,
		Neck = inTorso * angles(v("look"), v("looky"), v("lookz")),
		LeftShoulder = inTorso * angles(v("la"), 0, -v("lz")) * along("lax", ARM_ROOT_SHARE),
		LeftElbow = along("lax", 1 - ARM_ROOT_SHARE) * angles(v("lel"), 0, 0),
		LeftWrist = angles(v("lwr"), 0, 0),
		RightShoulder = inTorso * angles(v("ra"), 0, v("rz")) * along("rax", ARM_ROOT_SHARE),
		RightElbow = along("rax", 1 - ARM_ROOT_SHARE) * angles(v("rel"), 0, 0),
		RightWrist = angles(v("rwr"), 0, 0),
	}
	for side, prefix in { Left = "l", Right = "r" } do
		local pitch = v(prefix .. "p")
		local thighAngle, knee, outward
		if legs == BodyPose.Legs.Ground then
			thighAngle, knee = groundedLeg(pose, pelvis, prefix)
			outward = 0
		else
			thighAngle, knee = v(prefix .. "t"), v(prefix .. "k")
			outward = if side == "Left" then -v(prefix .. "o") else v(prefix .. "o")
		end
		local thigh = angles(thighAngle, 0, outward)
		local bend = angles(-knee, 0, 0)
		joints[side .. "Hip"] = inPelvis * thigh * along(prefix .. "lx", LEG_ROOT_SHARE)
		joints[side .. "Knee"] = along(prefix .. "lx", 1 - LEG_ROOT_SHARE) * bend
		joints[side .. "Ankle"] = (thigh * bend):Inverse() * angles(pitch, 0, outward)
	end
	return joints
end

-- Cette méthode permet de donner la hauteur du point le plus bas des deux pieds (0 : la semelle d'un corps debout) lorsqu'on
-- veut savoir si une image passerait sous le sol. `joints` : les transformations affichées.
function BodyPose.lowestFoot(joints: { [string]: CFrame }): number
	local lowest = math.huge
	local pelvis = CFrame.new(0, HIP_HEIGHT, 0) * (joints.Root or CFrame.new())
	for _, side in { "Left", "Right" } do
		local ankle = pelvis
			* CFrame.new(if side == "Left" then -HIP_X else HIP_X, 0, 0)
			* (joints[side .. "Hip"] or CFrame.new())
			* CFrame.new(0, -THIGH, 0)
			* (joints[side .. "Knee"] or CFrame.new())
			* CFrame.new(0, -SHIN, 0)
			* (joints[side .. "Ankle"] or CFrame.new())
		for _, z in { -FOOT_HALF_LENGTH, FOOT_HALF_LENGTH } do
			lowest = math.min(lowest, (ankle * Vector3.new(0, -ANKLE_TO_SOLE, z)).Y)
		end
	end
	return lowest
end

-- Bouts du haut du corps qui peuvent toucher le sol quand il culbute : chaîne d'articulations depuis le bassin (attache dans la
-- pièce parente), puis coins de la pièce au bout
local HEAD = { { "Waist", 0, 0.4, 0 }, { "Neck", 0, 1.6, 0 } }
local HEAD_CORNERS = { { 0.68, 1.3, 0.68 }, { -0.68, 1.3, 0.68 }, { 0.68, 1.3, -0.68 }, { -0.68, 1.3, -0.68 } }
local HAND_CORNERS = { { 0.5, -0.28, 0.5 }, { -0.5, -0.28, 0.5 }, { 0.5, -0.28, -0.5 }, { -0.5, -0.28, -0.5 } }

-- Cette méthode permet de donner la hauteur du point le plus bas du corps (tête, mains et pieds ; 0 : la semelle d'un corps
-- debout) lorsqu'il culbute près du sol. `joints` : les transformations affichées.
function BodyPose.lowest(joints: { [string]: CFrame }): number
	local lowest = BodyPose.lowestFoot(joints)
	local pelvis = CFrame.new(0, HIP_HEIGHT, 0) * (joints.Root or CFrame.new())
	local head = pelvis
	for _, link in HEAD :: { any } do
		head = head * CFrame.new(link[2], link[3], link[4]) * (joints[link[1]] or CFrame.new())
	end
	for _, corner in HEAD_CORNERS do
		lowest = math.min(lowest, (head * Vector3.new(corner[1], corner[2], corner[3])).Y)
	end
	local torso = pelvis * CFrame.new(0, 0.4, 0) * (joints.Waist or CFrame.new())
	for _, side in { "Left", "Right" } do
		local out = if side == "Left" then -1 else 1
		local hand = torso
			* CFrame.new(out, 1.363, 0)
			* (joints[side .. "Shoulder"] or CFrame.new())
			* CFrame.new(out * 0.5, -0.728, 0)
			* (joints[side .. "Elbow"] or CFrame.new())
			* CFrame.new(0, -0.76, 0)
			* (joints[side .. "Wrist"] or CFrame.new())
		for _, corner in HAND_CORNERS do
			lowest = math.min(lowest, (hand * Vector3.new(corner[1], corner[2], corner[3])).Y)
		end
	end
	return lowest
end

-- Pièces du corps, dans l'ordre où elles s'accrochent : articulation, articulation parente, attache dans la pièce parente et
-- dans la pièce (y ; x pour l'épaule), demi-tailles (mêmes mesures que tests/lib/Body.luau ; tête : cheveux compris)
local PIECES = {
	{ "Waist", "Root", 0, 0.4, 0, 0.8, 1, 0.8, 0.5 },
	{ "Neck", "Waist", 0, 1.6, 0, 0.6, 0.62, 0.62, 0.62 },
	{ "LeftShoulder", "Waist", -1, 1.363, -0.5, -0.394, 0.5, 0.585, 0.5 },
	{ "LeftElbow", "LeftShoulder", -0.5, -0.728, 0, -0.259, 0.5, 0.526, 0.5 },
	{ "LeftWrist", "LeftElbow", 0, -0.76, 0, -0.125, 0.5, 0.15, 0.5 },
	{ "RightShoulder", "Waist", 1, 1.363, 0.5, -0.394, 0.5, 0.585, 0.5 },
	{ "RightElbow", "RightShoulder", 0.5, -0.728, 0, -0.259, 0.5, 0.526, 0.5 },
	{ "RightWrist", "RightElbow", 0, -0.76, 0, -0.125, 0.5, 0.15, 0.5 },
	{ "LeftHip", "Root", -0.5, 0, 0, -0.421, 0.5, 0.609, 0.5 },
	{ "LeftKnee", "LeftHip", 0, -THIGH, 0, -0.379, 0.5, 0.597, 0.5 },
	{ "LeftAnkle", "LeftKnee", 0, -SHIN, 0, -0.102, 0.5, 0.15, 0.5 },
	{ "RightHip", "Root", 0.5, 0, 0, -0.421, 0.5, 0.609, 0.5 },
	{ "RightKnee", "RightHip", 0, -THIGH, 0, -0.379, 0.5, 0.597, 0.5 },
	{ "RightAnkle", "RightKnee", 0, -SHIN, 0, -0.102, 0.5, 0.15, 0.5 },
}

-- Cette méthode permet de parcourir les pièces du corps placées lorsqu'on y pose des boîtes : `visit` reçoit l'articulation qui porte
-- chacune (`Root` : le bassin), le repère du milieu de la pièce, ses demi-tailles et le repère de l'articulation. Pieds à l'origine, corps
-- tourné vers -Z.
function BodyPose.eachFrame(joints: { [string]: CFrame }, visit: (string, CFrame, number, number, number, CFrame) -> ())
	-- Repère de chaque articulation, tournée : la pièce qu'elle porte s'y accroche
	local frames: { [string]: CFrame } = { Root = CFrame.new(0, HIP_HEIGHT, 0) * (joints.Root or CFrame.new()) }
	visit("Root", frames.Root * CFrame.new(0, 0.2, 0), 1, 0.2, 0.5, frames.Root)
	for _, piece in PIECES :: { any } do
		local frame = frames[piece[2]] * CFrame.new(piece[3], piece[4], 0) * (joints[piece[1]] or CFrame.new())
		frames[piece[1]] = frame
		visit(piece[1], frame * CFrame.new(piece[5], piece[6], 0), piece[7], piece[8], piece[9], frame)
	end
end

-- Cette méthode permet de parcourir les pièces du corps vues de profil lorsqu'on mesure ce qu'elles couvrent : `visit` reçoit
-- l'articulation qui porte chacune et le rectangle droit qui la contient, corps tourné vers +X, pieds à l'origine.
function BodyPose.eachPiece(joints: { [string]: CFrame }, visit: (string, StageTypes.Rect) -> ())
	BodyPose.eachFrame(joints, function(name, at, x, y, z)
		local right, up, look = at.RightVector, at.UpVector, at.LookVector
		local height = math.abs(right.Y) * x + math.abs(up.Y) * y + math.abs(look.Y) * z
		local width = math.abs(right.Z) * x + math.abs(up.Z) * y + math.abs(look.Z) * z
		local center = at.Position
		visit(name, {
			left = -center.Z - width,
			right = -center.Z + width,
			bottom = center.Y - height,
			top = center.Y + height,
		})
	end)
end

-- Cette méthode permet de donner la hauteur du point le plus bas de tout le corps, torse, bras et jambes compris (0 : la semelle
-- d'un corps debout), lorsqu'il est couché ou s'écrase. `joints` : les transformations affichées.
function BodyPose.lowestBody(joints: { [string]: CFrame }): number
	local lowest = math.huge
	BodyPose.eachPiece(joints, function(_, rect)
		lowest = math.min(lowest, rect.bottom)
	end)
	return lowest
end

-- Cette méthode permet de mélanger deux poses lorsqu'un geste passe de l'une à l'autre (`alpha` de 0 à 1) ; une clé
-- absente d'une pose y vaut 0.
function BodyPose.blend(a: Types.BodyPose, b: Types.BodyPose, alpha: number): Types.BodyPose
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

return BodyPose
