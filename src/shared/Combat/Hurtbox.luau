-- Là où un combattant peut être touché maintenant, en fonctions pures : la seule règle, pour celui qui vise, le serveur, les bots, les
-- objets, les prises, les éclats et l'affichage. Des boîtes posées sur son corps affiché (issue #164, Shared.Combat.BodyBoxes) : celles de sa
-- posture hors d'un coup, celles de son geste ou de son dessin pendant un coup, tick par tick. Le serveur les recalcule d'après ce qu'il
-- a lui-même accepté, sans recevoir de pose. Voir docs/combat.md, « Boîtes touchées ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyBoxes = require(ReplicatedStorage.Shared.Combat.BodyBoxes)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Drawings = require(ReplicatedStorage.Shared.Drawings)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local MoveAnimation = require(ReplicatedStorage.Shared.Combat.MoveAnimation)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local MoveTrack = require(ReplicatedStorage.Shared.Drawn.MoveTrack)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Body = BodyBoxes.Body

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

local Hurtbox = {}

local Postures = Hitboxes.Postures

-- Corps déjà placés, par coup puis par geste ou piste, puis par tick et charge (settled) : ils ne dépendent de rien d'autre. Partagés d'un
-- combattant à l'autre
local placed: { [Types.Move]: { [any]: { [number]: Body } } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de placer un corps une seule fois lorsque plusieurs combattants, ou plusieurs ticks, le demandent.
local function remember(move: Types.Move, source: any, key: number, build: () -> Body): Body
	local sources = placed[move]
	if not sources then
		sources = {}
		placed[move] = sources
	end
	local bodies = sources[source]
	if not bodies then
		bodies = {}
		sources[source] = bodies
	end
	local body = bodies[key]
	if not body then
		body = build()
		bodies[key] = body
	end
	return body
end

-- Cette méthode permet de ramener un tick et une charge aux plus petits qui montrent la même pose lorsqu'on garde un corps : une charge n'y
-- change plus rien une fois sa dernière pose clé tenue, ni une fois le geste lancé. Le nombre de corps reste donc borné, même si elle ne finit jamais.
local function settled(
	animation: Types.MoveAnimation,
	tick: number,
	charge: number,
	charging: boolean
): (number, number)
	local entered = animation.enter or MoveAnimation.ENTER_TICKS
	local keys = animation.charge
	local own = tick - charge
	if not charging and own >= math.max(entered, if keys then animation.keys[1].at else 0) then
		return own, 0
	end
	local held = math.ceil(math.max(entered, if keys then keys[#keys].at else 0, 1)) - math.min(own, 0)
	local kept = math.min(charge, held)
	return own + kept, kept
end

-- Cette méthode permet de placer le corps articulé d'un coup lorsqu'il a un geste : l'image que montre Client.PoseController, fondus
-- d'entrée et de sortie compris (de la garde, de la chute ou du sol).
local function jointed(
	character: CharacterTypes.Character,
	moment: Moment,
	animation: Types.MoveAnimation,
	tick: number,
	charge: number
): Body
	local move, flags = moment.move, moment.flags
	local stances = character.stances
	local rest = if flags.air then stances.Airborne else stances.Standing
	-- Attaque de relevé : il part du sol
	local from = if move.id ~= Moves.Slots.GetUpAttack
		then rest
		elseif flags.prone then stances.Prone
		else stances.Supine
	local entered = math.clamp(tick / math.max(animation.enter or MoveAnimation.ENTER_TICKS, 1e-3), 0, 1)
	local left = if moment.charging then 1 else MoveAnimation.weight(animation, tick, Moves.duration(move, charge))
	return BodyBoxes.ofJoints(BodyBoxes.jointsAt(animation, tick, charge, moment.charging, flags.air == true, {
		from = from.joints or {},
		entered = MoveAnimation.EASES.smooth(entered),
		rest = rest.joints or {},
		left = left,
	}))
end

-- Cette méthode permet de placer le corps qu'on voit pendant un coup, tourné vers +X, lorsque son personnage le montre par un dessin ou un
-- geste ; nil s'il n'a ni l'un ni l'autre. Un combattant distant est minuté en fractions de tick : son corps est celui d'un tick entier.
function Hurtbox.bodyAt(character: CharacterTypes.Character, moment: Moment): Body?
	local move = moment.move
	local charge = math.floor(moment.charge)
	local set = if character.drawings then Drawings[character.drawings] else nil
	if set then
		local own = math.floor(moment.tick - charge)
		local track, frame, mirrored = MoveTrack.at(set, move.id, own, charge, moment.charging, moment.riposting)
		if not track then
			return nil
		end
		return remember(move, track, frame * 2 + (if mirrored then 1 else 0), function()
			return BodyBoxes.ofDrawing(set, track, frame, mirrored)
		end)
	end
	if not move.animation then
		return nil
	end
	local flags = moment.flags
	local animation = MoveAnimation.pick(move.animation, flags)
	local tick, held = settled(animation, math.floor(moment.tick + 0.5), charge, moment.charging)
	local key = (held * 1024 + tick) * 8
		+ (if flags.air then 4 else 0)
		+ (if flags.prone then 2 else 0)
		+ (if moment.charging then 1 else 0)
	return remember(move, animation, key, function()
		return jointed(character, moment, animation, tick, held)
	end)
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

-- Cette méthode permet de donner la posture d'un combattant hors d'un coup lorsqu'on cherche ses boîtes : couché (`down`, Downed.posture),
-- ou debout, sinon en l'air. Tout ce que le serveur sait sans recevoir de pose ; marche, course, saut et culbute s'y ramènent.
function Hurtbox.posture(down: string, airborne: boolean): string
	return if down == Postures.Standing and airborne then Postures.Airborne else down
end

-- Cette méthode permet de donner les boîtes où un combattant peut être touché lorsque sa posture (Hurtbox.posture), son regard (1 ou -1) et
-- son coup en cours (`moment`, nil : aucun) sont connus. Un coup fini, ou lancé couché, n'y change rien. Ne pas modifier le résultat.
function Hurtbox.of(
	character: CharacterTypes.Character,
	posture: string?,
	facing: number?,
	moment: Moment?
): Types.Hurtbox
	local side = if (facing or 1) < 0 then -1 else 1
	local up = posture == nil or posture == Postures.Standing or posture == Postures.Airborne
	if moment and up and moment.tick >= 1 then
		local over = not moment.charging and moment.tick > Moves.duration(moment.move, moment.charge)
		local body = if over then nil else Hurtbox.bodyAt(character, moment)
		if body then
			return Hitboxes.turned(body.hurtbox, sideOf(character, moment, side))
		end
	end
	return Hitboxes.hurtbox(character.hurtboxes, posture, side)
end

return Hurtbox
