-- Ce qu'on voit d'un coup à un tick : les pièces du corps du Novice, ou celles du dessin du Chud, accessoires compris. Dit à quelle distance un
-- point est de ce qui est dessiné : une zone de frappe loin de tout toucherait là où il n'y a rien (issue #144). Chargé par Loader:require.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Body = require("tests/lib/Body")
local BodyPose = require(ReplicatedStorage.Shared.Combat.BodyPose)
local Drawings = require(ReplicatedStorage.Shared.Drawings)
local MoveAnimation = require(ReplicatedStorage.Shared.Combat.MoveAnimation)
local MoveTrack = require(ReplicatedStorage.Shared.Drawn.MoveTrack)
local Placement = require(ReplicatedStorage.Shared.Drawn.Placement)

local Shown = {}

type Hull = { { number } }

-- Cette méthode permet de donner la distance d'un point à un contour convexe (0 : dedans).
local function distance(hull: Hull, x: number, y: number): number
	local left, right, best = true, true, math.huge
	for index, a in hull do
		local b = hull[index % #hull + 1]
		local dx, dy = b[1] - a[1], b[2] - a[2]
		local side = dx * (y - a[2]) - dy * (x - a[1])
		left, right = left and side >= 0, right and side <= 0
		local t = math.clamp(((x - a[1]) * dx + (y - a[2]) * dy) / math.max(dx * dx + dy * dy, 1e-9), 0, 1)
		best = math.min(best, math.sqrt((x - a[1] - dx * t) ^ 2 + (y - a[2] - dy * t) ^ 2))
	end
	return if left or right then 0 else best
end

-- Cette méthode permet de lister les contours affichés à un tick d'un coup (sans charge), corps tourné vers +X, pieds à l'origine.
function Shown.hulls(character: any, slot: string, tick: number): { Hull }
	local move = character.moves[slot]
	local hulls: { Hull } = {}
	local set = if character.drawings then Drawings[character.drawings] else nil
	if set then
		local name, frame, mirrored = MoveTrack.at(set, slot, tick, 0, false, false)
		local pose = set.poses[set.tracks[name :: string].frames[frame]]
		for _, piece in set.pieces do
			-- Une pièce qui ne se montre qu'après une charge ne compte pas
			local charged = false
			for _, level in set.chargeLevels do
				charged = charged or (level.part == piece.owner and level.fromTick > 0)
			end
			local at = if charged then nil else Placement.piece(pose, piece)
			if at then
				local y, z = piece.half[2], piece.half[3] * Placement.stretch(pose, piece)
				local hull = {}
				for _, corner in { { -y, -z }, { -y, z }, { y, z }, { y, -z } } do
					local p = at * Vector3.new(0, corner[1], corner[2])
					table.insert(hull, { if mirrored then p.Z else -p.Z, p.Y })
				end
				table.insert(hulls, hull)
			end
		end
		return hulls
	end
	local animation = move.animation
	local pose = MoveAnimation.sample(animation, tick)
	local joints = BodyPose.solve(pose, animation.legs)
	if animation.contact then
		joints = MoveAnimation.onGround(joints, 0, animation.contact, pose.rise)
	elseif animation.legs == "air" and not move.air then
		joints = MoveAnimation.aboveGround(joints, 0, animation.whole)
	end
	for index, frame in Body.place(joints, Body.ROOT) do
		table.insert(hulls, Body.outline(frame, Body.JOINTS[index][6] :: any))
	end
	return hulls
end

-- Cette méthode permet de donner la distance (studs) d'un point à la pièce affichée la plus proche.
function Shown.gap(hulls: { Hull }, x: number, y: number): number
	local best = math.huge
	for _, hull in hulls do
		best = math.min(best, distance(hull, x, y))
	end
	return best
end

return Shown
