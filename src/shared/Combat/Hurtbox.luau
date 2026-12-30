-- Boîte dans laquelle un combattant peut être touché maintenant, en fonctions pures : la seule règle, pour celui qui vise, le
-- serveur, les objets, les prises, les éclats et l'affichage. Hors d'un coup, celle de sa posture (Hitboxes.hurtbox), en garde
-- derrière son bouclier compris : ce qu'en arrête la bulle est dans Shared.Combat.Shield. Pendant un
-- coup, elle suit le corps qu'on voit (issue #133) : le tronc et la tête de son geste, plus le membre qui frappe. Rien à écrire
-- pour un nouveau coup : tout est tiré de son geste en poses clés, ou de son dessin. Voir docs/combat.md, « Boîte touchée ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyPose = require(ReplicatedStorage.Shared.Combat.BodyPose)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local DrawingTypes = require(ReplicatedStorage.Shared.Drawings.Types)
local Drawings = require(ReplicatedStorage.Shared.Drawings)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local MoveAnimation = require(ReplicatedStorage.Shared.Combat.MoveAnimation)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local MoveTrack = require(ReplicatedStorage.Shared.Drawn.MoveTrack)
local Placement = require(ReplicatedStorage.Shared.Drawn.Placement)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Rect = StageTypes.Rect

-- Coup en cours d'un combattant. `tick` : son tick, charge comprise (1 : le premier) ; `charge` : ticks de charge faits ;
-- `charging` : elle dure encore ; `riposting` : c'est la riposte de son contre ; `flags` : circonstances qui choisissent la variante
-- du geste (MoveAnimation.FLAGS : `air`, `prone`) ; `look` : son regard (1 ou -1) quand le coup est parti, celui de maintenant par
-- défaut (une projection arrière le retourne en route)
export type Moment = {
	look: number?,
	move: Types.Move,
	tick: number,
	charge: number,
	charging: boolean,
	riposting: boolean,
	flags: { [string]: boolean },
}

-- Corps vu de profil, tourné vers +X, pieds à l'origine : tronc et tête, chaque membre, et le bout de chacun
type Body = { core: Rect?, limbs: { [string]: Rect }, tips: { [string]: Rect } }

local Hurtbox = {}

local LIMBS = { "LeftArm", "RightArm", "LeftLeg", "RightLeg" }
-- Pièces de chaque membre d'un corps articulé (Shared.Combat.BodyPose), et son bout
local JOINTED = {
	LeftShoulder = "LeftArm",
	LeftElbow = "LeftArm",
	LeftWrist = "LeftArm",
	RightShoulder = "RightArm",
	RightElbow = "RightArm",
	RightWrist = "RightArm",
	LeftHip = "LeftLeg",
	LeftKnee = "LeftLeg",
	LeftAnkle = "LeftLeg",
	RightHip = "RightLeg",
	RightKnee = "RightLeg",
	RightAnkle = "RightLeg",
}
local TIPS = { LeftWrist = true, RightWrist = true, LeftAnkle = true, RightAnkle = true }

-- Cette méthode permet d'agrandir un rectangle pour qu'il en contienne un autre lorsqu'on réunit des pièces.
local function join(a: Rect?, b: Rect): Rect
	if not a then
		return b
	end
	return {
		left = math.min(a.left, b.left),
		right = math.max(a.right, b.right),
		bottom = math.min(a.bottom, b.bottom),
		top = math.max(a.top, b.top),
	}
end

-- Cette méthode permet de placer le corps articulé d'un geste lorsqu'un coup en a un : la même image que Client.PoseController,
-- posée sur le sol quand il y est.
local function jointedBody(animation: Types.MoveAnimation, moment: Moment): Body
	local pose = MoveAnimation.sample(animation, moment.tick, moment.charge, moment.charging)
	local joints = BodyPose.solve(pose, animation.legs)
	if not moment.flags.air then
		if animation.contact then
			joints = MoveAnimation.onGround(joints, 0, animation.contact, pose.rise)
		elseif animation.legs == BodyPose.Legs.Air then
			joints = MoveAnimation.aboveGround(joints, 0, animation.whole)
		end
	end
	local body: Body = { core = nil, limbs = {}, tips = {} }
	BodyPose.eachPiece(joints, function(name, rect)
		local limb = JOINTED[name]
		if not limb then
			body.core = join(body.core, rect)
			return
		end
		body.limbs[limb] = join(body.limbs[limb], rect)
		if TIPS[name] then
			body.tips[limb] = rect
		end
	end)
	return body
end

-- Cette méthode permet de placer le corps d'un personnage dessiné lorsque le coup a sa piste : ses pièces du corps, sans ses
-- accessoires ; nil sans piste.
local function drawnBody(set: DrawingTypes.Set, moment: Moment): Body?
	-- Un combattant distant est minuté en fractions de tick ; un dessin, non
	local charge = math.floor(moment.charge)
	local own = math.floor(moment.tick - charge)
	local track, frame, mirrored = MoveTrack.at(set, moment.move.id, own, charge, moment.charging, moment.riposting)
	if not track then
		return nil
	end
	local pose = set.poses[set.tracks[track].frames[frame]]
	local body: Body = { core = nil, limbs = {}, tips = {} }
	for _, piece in set.pieces do
		local at = if piece.body then Placement.piece(pose, piece) else nil
		if not at then
			continue
		end
		local half = piece.half
		-- Le dessin regarde vers -Z ; en miroir, il frappe derrière lui
		local forward = if mirrored then at.Position.Z else -at.Position.Z
		local width = math.abs(at.UpVector.Z) * half[2] + math.abs(at.LookVector.Z) * half[3]
		local height = math.abs(at.UpVector.Y) * half[2] + math.abs(at.LookVector.Y) * half[3]
		local rect = {
			left = forward - width,
			right = forward + width,
			bottom = at.Position.Y - height,
			top = at.Position.Y + height,
		}
		local limb = piece.body :: string
		if limb == DrawingTypes.CORE then
			body.core = join(body.core, rect)
		else
			body.limbs[limb] = join(body.limbs[limb], rect)
			if piece.tip then
				body.tips[limb] = join(body.tips[limb], rect)
			end
		end
	end
	return body
end

-- Cette méthode permet de placer le corps qu'on voit pendant un coup lorsque son personnage le montre par un dessin ou un geste ; nil
-- s'il n'a ni l'un ni l'autre.
local function bodyOf(character: CharacterTypes.Character, moment: Moment): Body?
	local set = if character.drawings then Drawings[character.drawings] else nil
	if set then
		return drawnBody(set, moment)
	end
	local animation = moment.move.animation
	return if animation then jointedBody(MoveAnimation.pick(animation, moment.flags), moment) else nil
end

-- Cette méthode permet de donner l'écart entre une zone et le bout d'un membre lorsqu'on cherche lequel frappe (0 : il y est).
local function gap(shape: Hitboxes.Shape, tip: Rect): number
	if Hitboxes.overlaps(shape, tip) then
		return 0
	end
	return math.abs(shape.x - (tip.left + tip.right) / 2) + math.abs(shape.y - (tip.bottom + tip.top) / 2)
end

-- Membres qui frappent, par coup : relevés une fois
local strikers: { [Types.Move]: { string } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de trouver les membres qui frappent pendant un coup lorsqu'on place sa boîte : ceux dont le bout est dans une
-- zone active à un tick au moins, ou à défaut celui qui s'en approche le plus. Aucun pour un coup sans zone.
local function strikersOf(character: CharacterTypes.Character, moment: Moment): { string }
	local move = moment.move
	local known = strikers[move]
	if known then
		return known
	end
	local inside: { [string]: boolean } = {}
	local nearest, best = nil :: string?, math.huge
	for tick = 1, Moves.duration(move) do
		local active = Moves.activeHitboxes(move, tick)
		local body = if #active > 0
			then bodyOf(character, {
				move = move,
				tick = tick,
				charge = 0,
				charging = false,
				riposting = moment.riposting,
				flags = { air = move.air },
			})
			else nil
		for _, index in if body then active else {} do
			local shape = Hitboxes.place(move.hitboxes[index], 0, 0, 1)
			for limb, tip in (body :: Body).tips do
				local distance = gap(shape, tip)
				inside[limb] = inside[limb] or distance == 0
				if distance < best then
					nearest, best = limb, distance
				end
			end
		end
	end
	local found = {}
	for _, limb in LIMBS do
		if inside[limb] or (best > 0 and limb == nearest) then
			table.insert(found, limb)
		end
	end
	strikers[move] = found
	return found
end

-- Cette méthode permet de rapprocher un rectangle d'un autre lorsque le corps entre dans son geste ou en sort (`weight` : 0, le
-- second ; 1, le premier).
local function mix(rect: Rect, rest: Rect, weight: number): Rect
	return {
		left = rest.left + (rect.left - rest.left) * weight,
		right = rest.right + (rect.right - rest.right) * weight,
		bottom = rest.bottom + (rect.bottom - rest.bottom) * weight,
		top = rest.top + (rect.top - rest.top) * weight,
	}
end

-- Cette méthode permet de donner la part du geste dans l'image affichée lorsqu'un coup commence ou finit : le corps y entre et en
-- sort par un fondu (MoveAnimation.fade, MoveAnimation.weight). Un dessin, lui, change d'un coup.
local function shareOf(character: CharacterTypes.Character, moment: Moment): number
	local animation = moment.move.animation
	if character.drawings or not animation then
		return 1
	end
	local variant = MoveAnimation.pick(animation, moment.flags)
	local entered = MoveAnimation.EASES.smooth(
		math.clamp(moment.tick / math.max(variant.enter or MoveAnimation.ENTER_TICKS, 1e-3), 0, 1)
	)
	if moment.charging then
		return entered
	end
	local duration = Moves.duration(moment.move, moment.charge)
	return entered * MoveAnimation.weight(variant, moment.tick, duration)
end

-- Cette méthode permet de savoir si un coup a déjà retourné son auteur au tick `own` (charge non comprise) : une projection arrière,
-- une fois la cible lâchée.
function Hurtbox.hasTurned(move: Types.Move, own: number): boolean
	return Moves.THROWS[move.id] == true
		and move.hit ~= nil
		and move.hit.push.back == true
		and math.floor(own) > move.startup
end

-- Cette méthode permet de dire de quel côté est décrit le corps qu'on place : un dessin se retourne avec son auteur ; un geste qui se
-- retourne garde le regard d'avant (Types.MoveAnimation.before).
local function sideOf(character: CharacterTypes.Character, moment: Moment, facing: number): number
	local look = moment.look or facing
	local animation = moment.move.animation
	local before = not character.drawings
		and animation ~= nil
		and MoveAnimation.pick(animation, moment.flags).before == true
	local turned = if Moves.THROWS[moment.move.id]
		then not before and Hurtbox.hasTurned(moment.move, moment.tick - moment.charge)
		else before
	return if turned then -look else look
end

-- Cette méthode permet de donner la boîte dans laquelle un combattant peut être touché lorsque sa posture, son regard (1 ou -1) et
-- son coup en cours (`moment`, nil : aucun) sont connus. Un coup fini, ou lancé couché, n'y change rien.
function Hurtbox.of(
	character: CharacterTypes.Character,
	posture: string?,
	facing: number?,
	moment: Moment?
): Types.Hurtbox
	local side = if (facing or 1) < 0 then -1 else 1
	local resting = Hitboxes.hurtbox(character.hurtboxes, posture, side)
	local standing = posture == nil or posture == Hitboxes.Postures.Standing
	if not moment or not standing or moment.tick < 1 then
		return resting
	elseif not moment.charging and moment.tick > Moves.duration(moment.move, moment.charge) then
		return resting
	end
	local body = bodyOf(character, moment)
	local core = body and body.core
	if not body or not core then
		return resting
	end
	side = sideOf(character, moment, side)
	local share = shareOf(character, moment)
	local own = character.hurtboxes[Hitboxes.Postures.Standing]
	-- Des pieds à la tête, ou plus bas si le corps y descend
	local rest = { left = -own.back, right = own.front, bottom = 0, top = own.height }
	local trunk =
		mix({ left = core.left, right = core.right, bottom = math.min(core.bottom, 0), top = core.top }, rest, share)
	-- Cette méthode permet de tourner un rectangle vers le regard du combattant lorsqu'il est placé.
	local function turned(rect: Rect): Rect
		if side > 0 then
			return rect
		end
		return { left = -rect.right, right = -rect.left, bottom = rect.bottom, top = rect.top }
	end
	local limbs = {}
	for _, name in strikersOf(character, moment) do
		local limb = body.limbs[name]
		if limb then
			-- En fondu, le membre rentre dans le corps
			local inside = {
				left = math.clamp(limb.left, trunk.left, trunk.right),
				right = math.clamp(limb.right, trunk.left, trunk.right),
				bottom = math.clamp(limb.bottom, trunk.bottom, trunk.top),
				top = math.clamp(limb.top, trunk.bottom, trunk.top),
			}
			table.insert(limbs, turned(mix(limb, inside, share)))
		end
	end
	local placed = turned(trunk)
	return { left = placed.left, right = placed.right, bottom = placed.bottom, height = placed.top, limbs = limbs }
end

return Hurtbox
