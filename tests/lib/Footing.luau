-- Appui des pieds pendant un coup au sol, pour les tests et `lune run tools/measure-footing.luau` : où sont le talon et la pointe de chaque pied
-- dans le monde, avance du coup comprise, et de combien un pied posé glisse d'un tick au suivant (issue #144). Chargé par Loader:require.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyPose = require(ReplicatedStorage.Shared.Combat.BodyPose)
local Drawings = require(ReplicatedStorage.Shared.Drawings)
local MoveAnimation = require(ReplicatedStorage.Shared.Combat.MoveAnimation)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local MoveTrack = require(ReplicatedStorage.Shared.Drawn.MoveTrack)
local Stances = require(ReplicatedStorage.Shared.Characters.Novice.Stances)

local Footing = {}

-- Un pied est posé quand son point le plus bas est à moins de `GROUND` du sol (studs) ; posé, il glisse au-delà de `SLIP` par tick
Footing.GROUND, Footing.SLIP = 0.08, 0.15

-- Bouts d'un pied du rig en blocs, depuis la cheville : hauteur de la semelle, demi-longueur
local SOLE, HALF = -0.2519, 0.5
local HIP_X, HIP_HEIGHT, THIGH, SHIN = 0.5, 2, 0.8219, 0.9262

export type Foot = { heel: number, toe: number, low: number }

-- Cette méthode permet de placer un pied du rig en blocs lorsque ses articulations sont connues (corps tourné vers +X, pieds à l'origine).
local function jointedFoot(joints: { [string]: any }, side: string): Foot
	local ankle = CFrame.new(0, HIP_HEIGHT, 0)
		* joints.Root
		* CFrame.new(if side == "Left" then -HIP_X else HIP_X, 0, 0)
		* joints[side .. "Hip"]
		* CFrame.new(0, -THIGH, 0)
		* joints[side .. "Knee"]
		* CFrame.new(0, -SHIN, 0)
		* joints[side .. "Ankle"]
	local heel, toe = ankle * Vector3.new(0, SOLE, HALF), ankle * Vector3.new(0, SOLE, -HALF)
	return { heel = -heel.Z, toe = -toe.Z, low = math.min(heel.Y, toe.Y) }
end

-- Cette méthode permet de donner les deux pieds du Novice à un tick, tels qu'affichés : la garde, puis le geste, avec ses fondus.
local function jointedFeet(move: any, tick: number): { [string]: Foot }
	local animation = move.animation
	local guard = BodyPose.solve(Stances.GUARD, BodyPose.Legs.Ground)
	local sampled = MoveAnimation.sample(animation, math.max(tick, 1))
	local pose = BodyPose.solve(sampled, animation.legs)
	if animation.contact then
		pose = MoveAnimation.onGround(pose, 0, animation.contact, sampled.rise)
	end
	local entered = MoveAnimation.EASES.smooth(math.clamp(tick / (animation.enter or MoveAnimation.ENTER_TICKS), 0, 1))
	local left = MoveAnimation.weight(animation, tick, Moves.duration(move))
	-- Il part du rebord ou du sol, pas de la garde ; une projection arrière la reprend tourné de l'autre côté : pas de fondu à juger
	local share = (if animation.contact then 1 else entered) * (if animation.before then 1 else left)
	local joints = {}
	for name, transform in pose do
		joints[name] = guard[name]:Lerp(transform, share)
	end
	return { Left = jointedFoot(joints, "Left"), Right = jointedFoot(joints, "Right") }
end

-- Cette méthode permet de donner les deux pieds d'un personnage dessiné à un tick : ceux du dessin montré (au tick 0, celui du repos).
local function drawnFeet(set: any, move: any, tick: number): { [string]: Foot }
	local name, frame, mirrored = "Idle", 1, false
	if tick >= 1 and tick < Moves.duration(move) then
		name, frame, mirrored = MoveTrack.at(set, move.id, tick, 0, false, false)
	end
	local pose = set.poses[set.tracks[name].frames[frame]]
	local feet = {}
	for _, piece in set.pieces do
		local side = string.match(piece.name, "^(%a+)Foot$")
		local at = side and pose[piece.owner]
		if at then
			local frameAt = CFrame.new(0, at[1], at[2])
				* CFrame.Angles(at[3], 0, 0)
				* CFrame.new(0, piece.center[2], piece.center[3])
			local heel = frameAt * Vector3.new(0, -piece.half[2], piece.half[3])
			local toe = frameAt * Vector3.new(0, -piece.half[2], -piece.half[3])
			local way = if mirrored then 1 else -1
			feet[side :: string] = { heel = way * heel.Z, toe = way * toe.Z, low = math.min(heel.Y, toe.Y) }
		end
	end
	return feet
end

-- Cette méthode permet de suivre les pieds d'un coup tick par tick : pour chacun, posé ou non, et de combien il a glissé depuis le tick
-- d'avant (0 s'il pivote sur son talon ou sur sa pointe, ou s'il n'était pas posé aux deux). `advance` : avance du corps.
function Footing.trace(
	character: any,
	slot: string
): { { advance: number, feet: { [string]: Foot & { down: boolean, slip: number } } } }
	local move = character.moves[slot]
	local set = if character.drawings then Drawings[character.drawings] else nil
	local rows, before = {}, nil :: any
	for tick = 0, Moves.duration(move) do
		local advance = if tick > 0 then Moves.advance(move, tick) else 0
		local feet = if set then drawnFeet(set, move, tick) else jointedFeet(move, tick)
		for side, foot in feet :: any do
			foot.heel += advance
			foot.toe += advance
			foot.down = foot.low <= Footing.GROUND
			local last = before and before.feet[side]
			foot.slip = if last
					and last.down
					and foot.down
				then math.min(math.abs(foot.heel - last.heel), math.abs(foot.toe - last.toe))
				else 0
		end
		before = { advance = advance, feet = feet }
		table.insert(rows, before)
	end
	return rows
end

return Footing
