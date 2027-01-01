-- Boîtes posées sur le corps affiché (issue #164), en fonctions pures : dix rectangles, penchés comme les membres, tirés d'un geste en
-- poses clés (Shared.Combat.BodyPose) ou d'un dessin (Shared.Drawings). Rien à écrire à la main pour un nouveau coup ni un nouveau
-- personnage. Donne aussi les points de chaque membre, où se posent les zones de frappe (Shared.Combat.LimbZones). Corps tourné vers +X,
-- pieds à l'origine. Voir docs/combat.md, « Boîtes touchées ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyPose = require(ReplicatedStorage.Shared.Combat.BodyPose)
local DrawingTypes = require(ReplicatedStorage.Shared.Drawings.Types)
local MoveAnimation = require(ReplicatedStorage.Shared.Combat.MoveAnimation)
local MoveTrack = require(ReplicatedStorage.Shared.Drawn.MoveTrack)
local Placement = require(ReplicatedStorage.Shared.Drawn.Placement)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type HurtRect = Types.HurtRect

-- Point du plan : avance, hauteur
export type Point = { number }

-- Corps placé. `hurtbox` : là où il se touche ; `points` : par membre, ses points de la racine au bout (épaule, coude, main ; hanche, genou,
-- pied), un seul pour la tête et le tronc ; `Prop` : l'accessoire d'un dessin, de la prise à son bout
export type Body = { hurtbox: Types.Hurtbox, points: { [string]: { Point } } }

-- Corps au repos dans une posture : un geste articulé (`joints`, d'où partent et où reviennent les coups) ou un dessin
export type Stance = { body: Body, joints: { [string]: CFrame }? }

local BodyBoxes = {}

BodyBoxes.HEAD, BodyBoxes.TRUNK, BodyBoxes.PROP = "Head", "Trunk", "Prop"
BodyBoxes.LIMBS = table.freeze({ "RightArm", "LeftArm", "RightLeg", "LeftLeg" })

-- Boîtes, dans l'ordre où une zone les cherche : tronc et tête d'abord, les seules qu'une saisie prend
local ORDER = {
	"Trunk",
	"Head",
	"RightArmUpper",
	"RightArmLower",
	"LeftArmUpper",
	"LeftArmLower",
	"RightLegUpper",
	"RightLegLower",
	"LeftLegUpper",
	"LeftLegLower",
}
local CORE_COUNT = 2

-- Boîte de chaque pièce du corps articulé. La première pièce d'une boîte en donne l'inclinaison
local JOINTED = {
	Waist = "Trunk",
	Root = "Trunk",
	Neck = "Head",
	RightShoulder = "RightArmUpper",
	RightElbow = "RightArmLower",
	RightWrist = "RightArmLower",
	LeftShoulder = "LeftArmUpper",
	LeftElbow = "LeftArmLower",
	LeftWrist = "LeftArmLower",
	RightHip = "RightLegUpper",
	RightKnee = "RightLegLower",
	RightAnkle = "RightLegLower",
	LeftHip = "LeftLegUpper",
	LeftKnee = "LeftLegLower",
	LeftAnkle = "LeftLegLower",
}
local LEADS = {
	Waist = true,
	Neck = true,
	RightShoulder = true,
	RightElbow = true,
	LeftShoulder = true,
	LeftElbow = true,
	RightHip = true,
	RightKnee = true,
	LeftHip = true,
	LeftKnee = true,
}
-- En dessous de cette part de sa longueur dans le plan, une pièce pointe vers la caméra : sa boîte reste droite
local FLAT = 0.4

-- Pièce placée : son repère, ses demi-tailles, et si elle donne l'inclinaison de sa boîte
type Piece = { at: CFrame, x: number, y: number, z: number, lead: boolean }

-- Cette méthode permet de réunir des pièces dans un rectangle, penché comme celle qui mène, lorsqu'elles forment une boîte ; le rig et
-- les dessins regardent vers -Z.
local function enclose(pieces: { Piece }): HurtRect
	local lead = pieces[1]
	for _, piece in pieces do
		if piece.lead then
			lead = piece
			break
		end
	end
	local up = lead.at.UpVector
	local ux, uy = -up.Z, up.Y
	local length = math.sqrt(ux * ux + uy * uy)
	-- Axe de la largeur ; celui de la hauteur est à sa gauche
	local cos, sin = 1, 0
	if length > FLAT then
		cos, sin = uy / length, -ux / length
		if cos < 0 then
			cos, sin = -cos, -sin
		end
	end
	local minU, maxU, minV, maxV = math.huge, -math.huge, math.huge, -math.huge
	for _, piece in pieces do
		local center = piece.at.Position
		local px, py = -center.Z, center.Y
		local u, v = px * cos + py * sin, -px * sin + py * cos
		local right, above, look = piece.at.RightVector, piece.at.UpVector, piece.at.LookVector
		-- Cette méthode permet de donner la demi-étendue de la pièce le long d'un axe du plan.
		local function spread(ax: number, ay: number): number
			return math.abs(-right.Z * ax + right.Y * ay) * piece.x
				+ math.abs(-above.Z * ax + above.Y * ay) * piece.y
				+ math.abs(-look.Z * ax + look.Y * ay) * piece.z
		end
		local su, sv = spread(cos, sin), spread(-sin, cos)
		minU, maxU = math.min(minU, u - su), math.max(maxU, u + su)
		minV, maxV = math.min(minV, v - sv), math.max(maxV, v + sv)
	end
	local u, v = (minU + maxU) / 2, (minV + maxV) / 2
	local halfWidth, halfHeight = (maxU - minU) / 2, (maxV - minV) / 2
	local x, y = u * cos - v * sin, u * sin + v * cos
	local w = halfWidth * cos + halfHeight * math.abs(sin)
	local h = halfWidth * math.abs(sin) + halfHeight * cos
	return {
		left = x - w,
		right = x + w,
		bottom = y - h,
		top = y + h,
		tilt = if math.abs(sin) > 1e-6
			then { cos = cos, sin = sin, halfWidth = halfWidth, halfHeight = halfHeight }
			else nil,
	}
end

-- Cette méthode permet d'assembler les boîtes d'un corps lorsque ses pièces sont rangées par boîte.
local function assemble(groups: { [string]: { Piece } }): Types.Hurtbox
	local core: { HurtRect }, limbs: { HurtRect } = {}, {}
	local left, right, bottom, top = math.huge, -math.huge, math.huge, -math.huge
	for index, name in ORDER do
		local pieces = groups[name]
		if pieces then
			local rect = enclose(pieces)
			if index <= CORE_COUNT then
				table.insert(core, rect)
				left, right = math.min(left, rect.left), math.max(right, rect.right)
				bottom, top = math.min(bottom, rect.bottom), math.max(top, rect.top)
			else
				table.insert(limbs, rect)
			end
		end
	end
	return { left = left, right = right, bottom = bottom, height = top, core = core, limbs = limbs }
end

-- Cette méthode permet de donner un point du plan lorsqu'une pièce est placée.
local function pointOf(at: CFrame, x: number, y: number, z: number): Point
	local p = at * Vector3.new(x, y, z)
	return { -p.Z, p.Y }
end

-- Cette méthode permet de placer les boîtes d'un corps articulé lorsque ses transformations affichées sont connues.
function BodyBoxes.ofJoints(joints: { [string]: CFrame }): Body
	local groups: { [string]: { Piece } } = {}
	local points: { [string]: { Point } } = {}
	BodyPose.eachFrame(joints, function(name, at, x, y, z, joint)
		local box = JOINTED[name]
		local pieces = groups[box] or {}
		groups[box] = pieces
		table.insert(pieces, { at = at, x = x, y = y, z = z, lead = LEADS[name] == true })
		if name == "Waist" then
			points.Trunk = { pointOf(at, 0, 0, 0) }
		elseif name == "Neck" then
			points.Head = { pointOf(at, 0, 0, 0) }
		elseif name ~= "Root" then
			local side, part = string.match(name, "^(%u%l+)(%u%l+)$")
			local limb = (side :: string)
				.. (if part == "Shoulder" or part == "Elbow" or part == "Wrist" then "Arm" else "Leg")
			local chain = points[limb] or {}
			points[limb] = chain
			-- Le bout d'un membre est le milieu de la main ou du pied
			local tip = part == "Wrist" or part == "Ankle"
			table.insert(chain, if tip then pointOf(at, 0, 0, 0) else pointOf(joint, 0, 0, 0))
		end
	end)
	return { hurtbox = assemble(groups), points = points }
end

-- Fondus d'un geste : ce que le corps quitte et la part déjà quittée, ce qu'il rejoint et la part encore tenue
export type Blend = {
	from: { [string]: CFrame },
	entered: number,
	rest: { [string]: CFrame },
	left: number,
}

-- Cette méthode permet de donner les transformations d'un geste à un tick lorsqu'on place son corps : fondus compris, posé sur le sol
-- quand il y est, comme Client.PoseController. `air` : son auteur est en l'air.
function BodyBoxes.jointsAt(
	animation: Types.MoveAnimation,
	tick: number,
	air: boolean,
	blend: Blend?
): { [string]: CFrame }
	local pose = MoveAnimation.sample(animation, tick)
	local joints = BodyPose.solve(pose, animation.legs)
	if blend and (blend.entered < 1 or blend.left < 1) then
		for name, transform in joints do
			local rest, from = blend.rest[name] or CFrame.new(), blend.from[name] or CFrame.new()
			joints[name] = from:Lerp(rest:Lerp(transform, blend.left), blend.entered)
		end
	end
	if air then
		return joints
	elseif animation.contact then
		return MoveAnimation.onGround(joints, 0, animation.contact, pose.rise)
	elseif animation.legs == BodyPose.Legs.Air then
		return MoveAnimation.aboveGround(joints, 0, animation.whole)
	end
	return joints
end

-- Boîte de chaque pièce d'un dessin, d'après le nom de ce qui la porte ; un dessin d'un seul tenant est un tronc
local DRAWN_PARTS = {
	UpperArm = "ArmUpper",
	LowerArm = "ArmLower",
	Hand = "ArmLower",
	UpperLeg = "LegUpper",
	LowerLeg = "LegLower",
	Foot = "LegLower",
}
local DRAWN_LEADS = { UpperArm = true, LowerArm = true, UpperLeg = true, LowerLeg = true }

-- Cette méthode permet de ranger une pièce du corps d'un dessin dans sa boîte ; vrai si elle en donne l'inclinaison.
local function drawnPart(owner: string): (string, boolean)
	local side, part = string.match(owner, "^(Left)(%a+)$")
	if not side then
		side, part = string.match(owner, "^(Right)(%a+)$")
	end
	local box = part and DRAWN_PARTS[part]
	if side and box then
		return side .. box, DRAWN_LEADS[part :: string] == true
	elseif string.match(owner, "^Head") or string.match(owner, "^Face") then
		return "Head", owner == "Head" or owner == "HeadBig"
	end
	return "Trunk", owner ~= "LowerTorso"
end

-- Ce qu'un dessin montre sans que cela frappe : traits de vitesse, larme, étincelle...
local EFFECTS = { Speed = true, Tear = true, Halo = true, Spark = true, Smoke = true, Puff = true }

-- Pièce d'un accessoire : son repère et ses demi-tailles
type Prop = { at: CFrame, y: number, z: number }

-- Cette méthode permet de donner la prise et le bout de l'accessoire qui frappe lorsqu'un dessin en montre : de la main au bord le plus
-- lointain, en passant par son milieu. De plusieurs pièces, celle qui va le plus loin du corps (`trunk`).
local function propChain(props: { Prop }, hands: { Point }, trunk: Point): { Point }?
	local chain, best = nil :: { Point }?, -1
	for _, prop in props do
		local center = pointOf(prop.at, 0, 0, 0)
		local grip, near = center, math.huge
		for _, hand in hands do
			local gap = math.sqrt((hand[1] - center[1]) ^ 2 + (hand[2] - center[2]) ^ 2)
			if gap < near then
				grip, near = hand, gap
			end
		end
		local ax, ay = 1, 0
		if near > 1e-3 and near < math.huge then
			ax, ay = (center[1] - grip[1]) / near, (center[2] - grip[2]) / near
		else
			near = 0
		end
		-- Du milieu au bord, dans cet axe
		local up, look = prop.at.UpVector, prop.at.LookVector
		local alongUp, alongLook = math.abs(-up.Z * ax + up.Y * ay), math.abs(-look.Z * ax + look.Y * ay)
		local edge = math.min(prop.y / math.max(alongUp, 1e-6), prop.z / math.max(alongLook, 1e-6))
		local tip = { grip[1] + ax * (near + edge), grip[2] + ay * (near + edge) }
		local reach = math.sqrt((tip[1] - trunk[1]) ^ 2 + (tip[2] - trunk[2]) ^ 2)
		if reach > best then
			best, chain = reach, { grip, tip }
		end
	end
	return chain
end

-- Cette méthode permet de placer les boîtes d'un personnage dessiné lorsqu'une image de ses pistes est connue. `mirrored` : montrée en
-- miroir ; `drop` : ce dont elle est descendue pour toucher le sol. L'accessoire n'a pas de boîte : il frappe, il ne se touche pas.
function BodyBoxes.ofDrawing(
	set: DrawingTypes.Set,
	track: string,
	frame: number,
	mirrored: boolean,
	drop: number?
): Body
	local pose = set.poses[set.tracks[track].frames[frame]]
	local groups: { [string]: { Piece } } = {}
	local props: { Prop } = {}
	-- Le dessin regarde vers -Z ; en miroir, il frappe derrière lui
	local flip = if mirrored then CFrame.Angles(0, math.pi, 0) else CFrame.new()
	local placed = CFrame.new(0, -(drop or 0), 0) * flip
	for _, piece in set.pieces do
		local at = Placement.piece(pose, piece)
		if not at then
			continue
		end
		local half = piece.half
		local frameAt = placed * at
		if piece.body then
			local box, lead = drawnPart(piece.owner)
			local pieces = groups[box] or {}
			groups[box] = pieces
			table.insert(pieces, { at = frameAt, x = 0, y = half[2], z = half[3], lead = lead })
		elseif not piece.free and not EFFECTS[piece.owner] then
			table.insert(props, { at = frameAt, y = half[2], z = half[3] * Placement.stretch(pose, piece) })
		end
	end
	local points: { [string]: { Point } } = {}
	local hands: { Point } = {}
	for _, name in { "Trunk", "Head" } do
		local pieces = groups[name]
		if pieces then
			local rect = enclose(pieces)
			points[name] = { { (rect.left + rect.right) / 2, (rect.bottom + rect.top) / 2 } }
		end
	end
	for _, limb in BodyBoxes.LIMBS do
		local upper, lower = groups[limb .. "Upper"], groups[limb .. "Lower"]
		if upper and lower then
			-- Racine : le haut du premier segment ; milieu : le haut du second ; bout : le milieu de la main ou du pied, sa dernière pièce
			local tip = lower[#lower]
			points[limb] = {
				pointOf(upper[1].at, 0, upper[1].y, 0),
				pointOf(lower[1].at, 0, lower[1].y, 0),
				pointOf(tip.at, 0, 0, 0),
			}
			if string.match(limb, "Arm$") then
				table.insert(hands, points[limb][3])
			end
		end
	end
	points.Prop = propChain(props, hands, if points.Trunk then points.Trunk[1] else { 0, 0 }) :: any
	return { hurtbox = assemble(groups), points = points }
end

-- Cette méthode permet de décrire une posture du corps articulé lorsqu'on écrit un personnage : une pose tenue, au sol ou en l'air.
function BodyBoxes.posed(pose: Types.BodyPose, legs: string): Stance
	local joints = BodyPose.solve(pose, legs)
	return { body = BodyBoxes.ofJoints(joints), joints = joints }
end

-- Cette méthode permet de décrire une posture par un geste d'état, à son premier tick, lorsqu'on écrit un personnage ; `flags` en choisit la
-- variante (MoveAnimation.FLAGS).
function BodyBoxes.gesture(animation: Types.MoveAnimation, flags: { [string]: boolean }): Stance
	local joints = BodyBoxes.jointsAt(MoveAnimation.pick(animation, flags), 1, false)
	return { body = BodyBoxes.ofJoints(joints), joints = joints }
end

-- Cette méthode permet de choisir le dessin qui représente le mieux une boucle lorsqu'une posture n'en garde qu'un : celui dont la tête est la
-- plus proche de sa place moyenne (le Chud passe la moitié de son repos la tête basse). Le serveur ignore où en est la boucle.
local function typical(set: DrawingTypes.Set, track: string): Body
	local frames = set.tracks[track].frames
	local bodies: { [number]: Body } = {}
	local x, y = 0, 0
	for frame, drawing in frames do
		local body = bodies[drawing] or BodyBoxes.ofDrawing(set, track, frame, false)
		bodies[drawing] = body
		local head = body.points.Head[1]
		x, y = x + head[1] / #frames, y + head[2] / #frames
	end
	local best, nearest = bodies[frames[1]], math.huge
	for _, drawing in frames do
		local head = bodies[drawing].points.Head[1]
		local gap = (head[1] - x) ^ 2 + (head[2] - y) ^ 2
		if gap < nearest - 1e-9 then
			best, nearest = bodies[drawing], gap
		end
	end
	return best
end

-- Cette méthode permet de donner les postures d'un personnage dessiné lorsqu'on l'écrit : au repos, en chute, couché de chaque façon,
-- derrière son bouclier. Un coup bloqué l'écrase la première moitié du figement, puis il reprend ce dessin.
function BodyBoxes.drawn(set: DrawingTypes.Set): { [string]: Stance }
	local prone, supine = MoveTrack.LYING[true], MoveTrack.LYING[false]
	local guarding = { body = typical(set, "Shield") }
	return {
		Standing = { body = typical(set, "Idle") },
		Airborne = { body = typical(set, "Fall") },
		Prone = { body = BodyBoxes.ofDrawing(set, prone.track, prone.frame, false, prone.drop) },
		Supine = { body = BodyBoxes.ofDrawing(set, supine.track, supine.frame, false, supine.drop) },
		Guarding = guarding,
		Blocking = guarding,
	}
end

-- Cette méthode permet de donner les boîtes de chaque posture lorsqu'on écrit un personnage.
function BodyBoxes.hurtboxes(stances: { [string]: Stance }): Types.PostureBoxes
	local boxes = {}
	for posture, stance in stances do
		boxes[posture] = stance.body.hurtbox
	end
	return boxes
end

return BodyBoxes
