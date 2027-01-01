-- Gestes d'un combattant hors de ses coups (coup reçu, bouclier, prise, esquive, rebord...) en fonctions pures : quel moment
-- d'un geste montrer d'après sa simulation, et quelle variante choisir. Les gestes sont des données
-- (Characters.<id>.animations, même format que les coups : Types.MoveAnimation) ; ce module ne connaît ni personnage ni pose.
-- Lu par Client.PoseController et par les outils de rendu. Voir docs/combat.md, « Gestes des états ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimationConfig = require(ReplicatedStorage.Shared.AnimationConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Downed = require(ReplicatedStorage.Shared.Combat.Downed)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local Ledge = require(ReplicatedStorage.Shared.Combat.Ledge)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Rebirth = require(ReplicatedStorage.Shared.Combat.Rebirth)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Gesture = {}

local States = Fighter.States

-- Circonstances qui choisissent une variante (MoveAnimation.FLAGS)
export type Flags = { [string]: boolean }

-- Moment à montrer : clé du geste (nom d'état), tick depuis son début (1 = premier), durée si elle est connue, circonstances,
-- et numéro qui change quand le même geste recommence. `tumbles` : il culbute jusqu'au sol (il s'y mettra à plat) ; `stunned` :
-- durée de l'étourdissement depuis l'impact, au bout de laquelle une vrille bascule en culbute
export type Moment = {
	key: string,
	tick: number,
	duration: number?,
	flags: Flags,
	seq: unknown,
	tumbles: boolean?,
	stunned: number?,
}

-- Ce qu'il faut retenir d'une image à l'autre : dernier coup reçu (ticks restants et total, circonstances, numéro), façon de
-- quitter le rebord, regard au tick précédent, coup en cours et s'il a commencé en se retournant
export type Memory = {
	remaining: number,
	total: number,
	hurt: Flags,
	-- Dernière éjection vue en attente : une autre est un nouveau coup, même plus faible que ce qu'il reste du précédent
	pending: unknown,
	seq: number,
	ledge: string?,
	facing: number,
	moveSeq: number,
	turned: boolean,
	-- Tick du petit coup du maintien : il repart de 1 quand un autre commence
	pummel: number,
}

-- Cette méthode permet de créer la mémoire d'un combattant lorsqu'on commence à l'afficher.
function Gesture.newMemory(): Memory
	return {
		remaining = 0,
		total = 0,
		hurt = {},
		pending = nil,
		seq = 0,
		ledge = nil,
		facing = 0,
		moveSeq = 0,
		turned = false,
		pummel = 0,
	}
end

-- Cette méthode permet de décrire un coup reçu lorsqu'on choisit son geste. `heavy` : il met à terre (Ejection.knocksDown) ;
-- `vx`, `vy` : éjection (studs/s). Toujours de face : frappé, il s'est tourné vers l'attaquant (Shared.Combat.StruckLook).
function Gesture.hurtFlags(heavy: boolean, vx: number, vy: number): Flags
	return {
		heavy = heavy,
		upward = vy > math.abs(vx) * AnimationConfig.UPWARD_RATIO,
	}
end

-- Cette méthode permet de suivre les coups reçus d'un combattant simulé lorsqu'une image est rendue : son temps restant qui
-- remonte, ou une nouvelle éjection en attente, est un nouveau coup. Retourne vrai tant qu'il est étourdi.
local function followHurt(state: Fighter.State, memory: Memory): boolean
	local pending = state.pending
	local remaining = if pending then state.hitlag + pending.hitstun else state.hitstun
	local struck = pending ~= nil and pending ~= memory.pending
	memory.pending = pending
	if struck or remaining > memory.remaining then
		memory.total = remaining
		memory.seq += 1
		local body = state.body
		local vx, vy = Movement.velocity(body)
		memory.hurt = Gesture.hurtFlags(
			state.downKind == DownConfig.Kinds.Tumble,
			if pending then pending.vx else vx,
			if pending then pending.vy else vy
		)
	end
	memory.remaining = remaining
	-- Au dernier tick, il ne reste rien mais l'état dure encore
	return remaining > 0 or (memory.total > 0 and (state.name == States.Tumble or state.name == States.Stunned))
end

-- Durée de chaque façon de quitter le rebord : celle de son état
local LEDGE_ACTIONS = { [States.LedgeClimb] = true, [States.LedgeRoll] = true, [States.LedgeJump] = true }

-- Cette méthode permet de donner le moment à montrer d'un combattant sur son socle de réapparition lorsqu'il y est depuis `tick`
-- ticks : couché sur le ventre, puis il se relève. Nil une fois debout.
function Gesture.ofRebirth(tick: number): Moment?
	local key, at, duration = Rebirth.shown(tick)
	return if key then { key = key, tick = at, duration = duration, flags = { prone = true }, seq = "socle" } else nil
end

-- Cette méthode permet de donner le moment à montrer d'un combattant simulé (le joueur local, un essai hors du jeu) lorsqu'une
-- image est rendue. À appeler à chaque image, coup en cours compris : `memory` suit ce que l'état ne dit pas.
function Gesture.ofState(state: Fighter.State, memory: Memory, tuning: Types.Tuning): Moment
	local body = state.body
	local name = state.name
	local tick = state.ticksInState + 1
	local duration: number? = nil
	local flags: Flags = { air = not body.grounded }
	if state.moveSeq ~= memory.moveSeq then
		memory.moveSeq = state.moveSeq
		memory.turned = memory.facing ~= 0 and memory.facing ~= body.facing
	end
	memory.facing = body.facing
	flags.turned = memory.turned
	flags.prone = state.prone
	local tumbles = false
	local pummel = memory.pummel
	memory.pummel = state.pummelTick
	if state.ledgeAction then
		memory.ledge = state.ledgeAction
	end
	local hurt = followHurt(state, memory)
	local rebirth = if state.rebirthTick then Gesture.ofRebirth(state.rebirthTick) else nil
	if rebirth then
		return rebirth
	end
	if state.downKind == DownConfig.Kinds.BreakFly then
		-- Bouclier cassé : la même culbute, sans coup reçu
		name = States.Tumble
		tick = state.tumbleTick + 1
		tumbles = true
		flags.heavy = true
	elseif state.downKind == DownConfig.Kinds.Tumble then
		-- La culbute continue jusqu'au sol, étourdissement fini compris
		name = if body.grounded then States.Stunned else States.Tumble
		tick = state.tumbleTick
		-- Encore au sol pendant l'arrêt sur image, il n'a pas à s'y mettre à plat
		tumbles = not body.grounded
		for flag, value in memory.hurt do
			flags[flag] = value
		end
	elseif state.downKind then
		tick = state.downTick - (if name == States.Downed then DownConfig.CRASH_TICKS else 0)
		duration = if name == States.Downed then nil else Downed.timing(state.downKind)
		flags.backward = Downed.BACKWARD[state.downKind] == true
	elseif hurt then
		name = if body.grounded then States.Stunned else States.Tumble
		tick = memory.total - memory.remaining + 1
		duration = memory.total
		for flag, value in memory.hurt do
			flags[flag] = value
		end
	elseif name == States.Hold then
		tick = state.holdTicks
	elseif name == States.Pummel then
		tick = state.pummelTick
		if tick < pummel then
			memory.seq += 1
		end
	elseif name == States.ShieldDrop then
		duration = tuning.shield.dropLag
	elseif name == States.ShieldStun then
		-- Pause du coup comprise : son geste s'étire sur tout le figement
		duration = tick + state.hitlag + state.shieldStun
	elseif name == States.AttackLand or name == States.DodgeLand then
		duration = tick + state.landingLag
	elseif name == States.GrabRelease then
		duration = tick + state.releaseLag
	elseif name == States.Rebound then
		-- Pendant la pause, le geste attend sur sa première image
		tick = math.max(state.reboundTotal - state.rebound, 1)
		duration = state.reboundTotal
	elseif LEDGE_ACTIONS[name] and memory.ledge then
		duration = Ledge.actionTicks(memory.ledge, tuning.ledge)
	end
	return {
		key = name,
		tick = tick,
		duration = duration,
		flags = flags,
		seq = memory.seq,
		tumbles = tumbles,
		stunned = if state.downKind == DownConfig.Kinds.BreakFly then 0 else memory.total,
	}
end

-- Cette méthode permet de tourner tout un corps vers son regard d'avant lorsque son modèle s'est retourné au début du geste
-- (`animation.before`) : `root` est l'orientation affichée du modèle, `facing` le regard voulu. À composer devant Root.
function Gesture.facing(root: CFrame, facing: number): CFrame
	return root.Rotation:Inverse() * CFrame.Angles(0, if facing < 0 then math.pi / 2 else -math.pi / 2, 0)
end

return Gesture
