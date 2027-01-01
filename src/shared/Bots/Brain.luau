-- Bot qui se bat (issue #145), en fonctions pures : à chaque tick, ce qu'il voit des autres (avec un temps de réaction) et son propre
-- état donnent des entrées, les mêmes que celles d'un joueur. Il s'approche, choisit parmi les coups à portée, bloque une partie des
-- attaques qu'il voit, revient sur le stage. Portées et durées viennent des kits (Shared.Bots.Reach), les niveaux de
-- BotConfig.LEVELS. Voir docs/bots.md, « Le bot qui se bat ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatTypes = require(ReplicatedStorage.Shared.Combat.Types)
local BotConfig = require(ReplicatedStorage.Shared.Bots.BotConfig)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Dice = require(ReplicatedStorage.Shared.Bots.Dice)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local Footing = require(ReplicatedStorage.Shared.Bots.Footing)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Hurtbox = require(ReplicatedStorage.Shared.Combat.Hurtbox)
local Movement = require(ReplicatedStorage.Shared.Movement)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Reach = require(ReplicatedStorage.Shared.Bots.Reach)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Bots.Types)

-- Autre combattant tel que le bot se le représente : vu il y a `reaction` ticks, avancé d'autant à la vitesse qu'il avait
type Seen = { sight: Types.Sight, x: number, y: number, vx: number, vy: number, void: boolean }
-- Ce qu'il a vu à un tick, par combattant
type Glimpse = { [string]: Types.Sight }

-- Ce qu'il retient. `past` : ce qu'il a vu, du plus ancien au plus récent ; `watched` : dernière attaque vue de chacun, et depuis
-- quand ; `plan` : ce qu'il fait en attendant de frapper ; `ready` : tick où il peut attaquer de nouveau, après `rest` ticks ; `recent` : ses derniers
-- coups ; `aim` : son erreur de visée du moment ; `high` : saut haut en cours ; `stand` :
-- ticks qu'il compte passer debout sur son socle
export type Memory = {
	dice: Dice.Dice,
	footing: Footing.Memory,
	tick: number,
	past: { Glimpse },
	watched: { [string]: { seq: number, since: number } },
	target: string?,
	plan: string,
	planUntil: number,
	ready: number,
	rest: number,
	lastSeq: number,
	recent: { string },
	aim: number,
	high: boolean,
	guardFrom: number,
	guardUntil: number,
	counters: boolean,
	stand: number?,
}

local Brain = {}

local Slots, States, Ground = Moves.Slots, Fighter.States, Movement.States
local RATE = MovementConfig.TICK_RATE
local FIGHT = BotConfig.FIGHT

-- Plans : avancer, sauter sur lui, tirer, se protéger d'avance, attendre, reculer
local Plans = table.freeze({
	Approach = "Approach",
	Leap = "Leap",
	Shoot = "Shoot",
	Guard = "Guard",
	Wait = "Wait",
	Back = "Back",
})
Brain.Plans = Plans

-- Entrées de chaque coup au sol à l'arrêt : `side`, inclinaison vers la cible ; `tapSide`, impulsion vers elle ; `turns` : il se
-- retourne en le lançant
local STANDING: { [string]: { [string]: any } } = {
	[Slots.GroundNeutral] = {},
	[Slots.TiltForward] = { side = FIGHT.attackTilt, turns = true },
	[Slots.TiltUp] = { side = FIGHT.attackTilt, up = true, turns = true },
	[Slots.TiltDown] = { side = FIGHT.attackTilt, down = true, turns = true },
	[Slots.SmashForward] = { tapSide = true, turns = true },
	[Slots.SmashUp] = { tapUp = true },
	[Slots.SmashDown] = { tapDown = true },
}
-- Entrées de chaque coup aérien : `ahead`, direction tenue par rapport au regard
local AERIAL: { [string]: { [string]: any } } = {
	[Slots.AirNeutral] = {},
	[Slots.AirForward] = { ahead = 1 },
	[Slots.AirBack] = { ahead = -1 },
	[Slots.AirUp] = { up = true },
	[Slots.AirDown] = { down = true },
}
local DASHING: { [string]: { [string]: any } } = { [Slots.DashAttack] = {} }

-- Cette méthode permet de créer la mémoire d'un bot lorsqu'il apparaît ; `seed` : graine de son hasard.
function Brain.newMemory(seed: number): Memory
	return {
		dice = Dice.new(seed),
		footing = Footing.newMemory(),
		tick = 0,
		past = {},
		watched = {},
		target = nil,
		plan = Plans.Wait,
		planUntil = 0,
		ready = 0,
		rest = 0,
		lastSeq = 0,
		recent = {},
		aim = 0,
		high = false,
		guardFrom = 0,
		guardUntil = -1,
		counters = false,
		stand = nil,
	}
end

-- Cette méthode permet de retenir ce qu'un bot voit à ce tick, puis de lui rendre ce qu'il en a compris : la scène d'il y a
-- `reaction` ticks, chacun avancé tout droit depuis. Vide tant qu'il n'a rien vu depuis assez longtemps.
local function perceive(memory: Memory, sights: { Types.Sight }, reaction: number, stage: StageTypes.Stage): { Seen }
	local glimpse: Glimpse = {}
	for _, sight in sights do
		glimpse[sight.id] = sight
	end
	local past = memory.past
	table.insert(past, glimpse)
	if #past > reaction + 1 + FIGHT.speedTicks then
		table.remove(past, 1)
	end
	local index = #past - reaction
	local scene = past[index]
	if not scene then
		return {}
	end
	local before = past[index - FIGHT.speedTicks] or {}
	local seen = {}
	for _, sight in sights do
		local old = scene[sight.id]
		if old then
			local previous = before[sight.id] or old
			local vx = (old.x - previous.x) * RATE / FIGHT.speedTicks
			local vy = (old.y - previous.y) * RATE / FIGHT.speedTicks
			if math.abs(vx) > FIGHT.speedMax or math.abs(vy) > FIGHT.speedMax then
				vx, vy = 0, 0
			end
			local x = old.x + vx * reaction / RATE
			local height = StageGeometry.heightAbove(stage, x, old.y, 0)
			table.insert(seen, {
				sight = old,
				x = x,
				-- Il ne l'imagine pas sous le sol
				y = old.y + math.max(vy * reaction / RATE, -height),
				vx = vx,
				vy = vy,
				void = height == math.huge,
			})
		end
	end
	return seen
end

-- Cette méthode permet de choisir l'adversaire d'un bot lorsqu'il en voit plusieurs : le plus proche, qu'il garde tant qu'un autre ne
-- l'est pas nettement plus. Un intouchable, ou quelqu'un au-dessus du vide, passe après les autres.
local function chooseTarget(memory: Memory, seen: { Seen }, x: number, y: number): Seen?
	local best: Seen?, cost = nil, math.huge
	for _, other in seen do
		local distance = math.abs(other.x - x) + FIGHT.heightWeight * math.abs(other.y - y)
		if other.sight.id == memory.target then
			distance -= FIGHT.loyalty
		end
		if other.sight.invulnerable or other.void or other.sight.hanging then
			distance += FIGHT.unreachable
		end
		if distance < cost then
			best, cost = other, distance
		end
	end
	memory.target = if best then best.sight.id else nil
	return best
end

-- Cette méthode permet de juger une attaque qu'un bot vient de voir partir : s'il est visé et qu'il a encore le temps, il la bloque
-- parfois. `age` : ticks écoulés depuis son vrai départ.
local function judgeAttack(memory: Memory, other: Seen, body, world: Types.World, level: Types.Level, age: number)
	local move = other.sight.character.moves[other.sight.move :: string]
	local dx = body.x - other.x
	if not move or dx * other.sight.facing < -FIGHT.threatBehind or math.abs(other.y - body.y) > FIGHT.threatHeight then
		return
	end
	local from, till
	local shot = move.projectile
	if shot and shot.contact and shot.vx > 0 then
		local arrival = shot.spawnTick + (math.abs(dx) - shot.x) / shot.vx * RATE - age
		if arrival > shot.lifetime then
			return
		end
		from, till = arrival - FIGHT.shotGuard[1], arrival + FIGHT.shotGuard[2]
	elseif Moves.strikes(move) then
		local strike = Reach.of(move)
		if math.abs(dx) > strike.front + FIGHT.threatReach then
			return
		end
		from, till = 0, strike.last - age + FIGHT.guardExtra
	else
		return
	end
	if till <= 0 or Dice.roll(memory.dice) >= level.guard then
		return
	end
	memory.guardFrom, memory.guardUntil = memory.tick + from, memory.tick + till
	-- Un personnage qui a un contre s'en sert parfois à la place du bouclier
	local special = world.character.moves[Slots.SpecialDown]
	memory.counters = special ~= nil
		and special.counter ~= nil
		and not shot
		and till > special.startup
		and Dice.roll(memory.dice) < FIGHT.counterChance
end

-- Cette méthode permet de suivre les attaques des autres lorsqu'un tick passe : chacune n'est jugée qu'une fois, quand il la voit.
local function watch(memory: Memory, seen: { Seen }, body, world: Types.World, level: Types.Level)
	for _, other in seen do
		local id, seq = other.sight.id, other.sight.moveSeq
		local known = memory.watched[id]
		if not known or known.seq ~= seq then
			memory.watched[id] = { seq = seq, since = memory.tick }
			-- La première annonce lue peut dater : il ne sait pas quand elle est partie
			if known and other.sight.move then
				judgeAttack(memory, other, body, world, level, level.reaction)
			end
		end
	end
end

-- Cette méthode permet de placer la cible lorsqu'un bot vise : couchée, debout ou en l'air, avec son erreur du moment.
local function targetOf(memory: Memory, target: Seen, stage: StageTypes.Stage): Reach.Target
	local sight = target.sight
	local height = StageGeometry.heightAbove(stage, target.x, target.y, 0)
	local lying = if sight.down then Hitboxes.Postures.Prone else Hitboxes.Postures.Standing
	local posture = Hurtbox.posture(lying, height > CombatConfig.AIRBORNE_HEIGHT)
	local hurtbox = Hurtbox.of(sight.character, posture, sight.facing)
	return Reach.target(hurtbox, function(ticks)
		return target.x + target.vx * ticks / RATE + memory.aim, target.y + math.max(target.vy * ticks / RATE, -height)
	end)
end

-- Cette méthode permet de donner le poids d'un coup lorsqu'un bot choisit parmi ceux qui toucheraient : il préfère ce qui fait mal,
-- évite ce qu'il vient de faire, et garde ses smashes pour éjecter, ou pour quelqu'un de sonné.
local function weightOf(memory: Memory, slot: string, move: CombatTypes.Move, sight: Types.Sight): number
	local weight = 1 + (if move.hit then move.hit.damage else 0) / FIGHT.damageUnit
	for _, used in memory.recent do
		if used == slot then
			weight *= FIGHT.repeated
		end
	end
	if Moves.SMASHES[slot] then
		local worth = sight.dizzy or sight.percent >= FIGHT.finishPercent
		weight *= if worth then FIGHT.finishWeight else FIGHT.earlyWeight
	end
	return weight
end

-- Cette méthode permet de presser les touches d'un coup lorsqu'un bot l'a choisi ; `side` : côté de la cible.
local function press(input: Types.Input, keys: { [string]: any }, side: number, facing: number)
	input.attackPressed = true
	input.run = false
	input.moveX = if keys.side then keys.side * side elseif keys.ahead then keys.ahead * facing else 0
	input.tapX = if keys.tapSide then side else nil
	for _, key in { "up", "down", "tapUp", "tapDown" } do
		(input :: any)[key] = keys[key] == true
	end
end

-- Cette méthode permet de donner les coups qu'un bot peut lancer lorsqu'il est dans cet état : à l'arrêt ou en marche, en course, en
-- l'air ; nil quand son déplacement les refuserait tous.
local function availableOf(body, character): { [string]: { [string]: any } }?
	if not body.grounded then
		return AERIAL
	elseif body.landing > 0 or body.jumpSquat > 0 then
		return nil
	elseif body.ground == Ground.Idle or body.ground == Ground.Walk then
		return STANDING
	elseif body.ground == Ground.Run then
		return DASHING
	elseif body.ground == Ground.Dash then
		local stats = character.movement
		return if body.groundTick > stats.dashFirmTicks and body.groundTick <= stats.dashActionTicks
			then DASHING
			else nil
	end
	return nil
end

-- Cette méthode permet de lancer un coup qui toucherait sa cible lorsqu'un bot est libre et prêt. Retourne vrai s'il attaque.
local function tryAttack(
	memory: Memory,
	state: Fighter.State,
	input: Types.Input,
	target: Seen,
	world: Types.World,
	eager: number
): boolean
	local body, character = state.body, world.character
	local available = availableOf(body, character)
	if not available or target.sight.invulnerable then
		return false
	end
	local stats = character.movement
	local side = if target.x >= body.x then 1 else -1
	local aimed = targetOf(memory, target, world.stage)
	local height = if body.grounded then 0 else StageGeometry.heightAbove(world.stage, body.x, body.y, 0)
	-- Cette méthode permet de prévoir la place du bot lorsqu'un coup frappera : au sol il s'arrête, en l'air il continue.
	local function mine(ticks: number): (number, number)
		if body.grounded then
			return body.x, body.y
		end
		local x, y = Reach.ahead(body, ticks, stats.gravity, stats.maxFallSpeed)
		return x, math.max(y, body.y - height)
	end
	local weights = {}
	for slot, keys in available do
		local move = character.moves[slot]
		if move and Moves.strikes(move) then
			local strike = Reach.of(move)
			local facing = if keys.turns then side else body.facing
			-- Un coup qui avance ne doit pas l'emmener dans le vide
			local safe = not body.grounded
				or strike.advance <= 1
				or Footing.room(world.stage, body.x, facing) > strike.advance + FIGHT.walkMargin
			local contact = if safe then Reach.hits(strike, facing, mine, aimed) else nil
			if contact then
				-- Un coup qui avance et touche tard vise une place qu'il faut deviner : il ne s'y fie que si la cible s'éloigne
				local guess = strike.advance ~= 0 and contact > FIGHT.trustTicks and target.vx * side <= 0
				if not guess then
					weights[slot] = weightOf(memory, slot, move, target.sight)
				end
			end
		end
	end
	local slot = Dice.pick(memory.dice, weights)
	-- Une occasion moins tentante se laisse plus souvent passer : sans cela le coup le plus lent, vu venir de plus loin, sortirait toujours
	if not slot or Dice.roll(memory.dice) >= weights[slot] * eager then
		return false
	end
	press(input, available[slot], side, body.facing)
	return true
end

-- Cette méthode permet de tirer l'objet du spécial neutre lorsque la cible est à bonne distance, à la même hauteur. Retourne vrai
-- s'il tire.
local function tryShoot(state: Fighter.State, input: Types.Input, target: Seen, world: Types.World): boolean
	local body = state.body
	local move = world.character.moves[Slots.SpecialNeutral]
	local gap = math.abs(target.x - body.x)
	local shot = move and move.projectile
	if
		not shot
		or not body.grounded
		or body.landing > 0
		or gap < FIGHT.shot[1]
		or gap > FIGHT.shot[2]
		or math.abs(target.y - body.y) > FIGHT.shotHeight
		or not Fighter.canSpecial(state, world.character, Slots.SpecialNeutral)
	then
		return false
	end
	input.special = true
	input.specialPressed = true
	input.moveX = if target.x >= body.x then FIGHT.attackTilt else -FIGHT.attackTilt
	return true
end

-- Cette méthode permet de choisir ce que fait un bot en attendant de frapper lorsque son plan est fini.
local function choosePlan(memory: Memory, gap: number, level: Types.Level)
	local dice, plans = memory.dice, FIGHT.plans
	memory.plan = Dice.pick(dice, {
		[Plans.Approach] = plans.approach,
		[Plans.Leap] = if gap >= FIGHT.leap[1] then plans.leap else plans.closeLeap,
		[Plans.Guard] = if gap <= FIGHT.guardFrom then plans.guard * level.guard else 0,
		[Plans.Shoot] = if gap >= FIGHT.shot[1] then plans.shoot else 0,
		[Plans.Wait] = plans.wait * level.wander,
		[Plans.Back] = plans.back * level.wander,
	}) :: string
	memory.planUntil = memory.tick + math.floor(Dice.between(dice, FIGHT.planTicks[1], FIGHT.planTicks[2]))
	memory.aim = Dice.between(dice, -level.aim, level.aim)
end

-- Cette méthode permet de faire avancer un bot vers un côté lorsqu'il est au sol, sans jamais marcher dans le vide.
local function advance(body, input: Types.Input, side: number, fast: boolean, stage: StageTypes.Stage)
	-- Cette méthode permet de savoir s'il y a encore un sol devant lui, à cette distance, lorsqu'il choisit son allure.
	local function isOpen(distance: number): boolean
		return not Footing.isVoid(stage, body.x + side * distance, body.y)
	end
	if not isOpen(FIGHT.walkMargin) then
		return
	end
	input.moveX = side
	input.run = fast and isOpen(FIGHT.runMargin)
	if not input.run then
		-- Sous le seuil qui pousse hors du bord (MovementConfig.STICK.EDGE)
		input.moveX = FIGHT.walkTilt * side
	end
end

-- Cette méthode permet de diriger un bot en l'air lorsqu'il saute vers sa cible : il revient vers le centre s'il finirait dehors, et
-- saute encore si elle est toujours au-dessus de lui.
local function steerInAir(
	memory: Memory,
	state: Fighter.State,
	input: Types.Input,
	target: Seen,
	stage: StageTypes.Stage
)
	local body = state.body
	local dx = target.x - body.x
	local landing = body.x + body.vx * FIGHT.airLead
	if
		Footing.isVoid(stage, landing, body.y)
		or Footing.room(stage, body.x, -Footing.inward(stage, body.x)) < FIGHT.airMargin
	then
		input.moveX = Footing.inward(stage, body.x)
	elseif math.abs(dx) > FIGHT.contact then
		input.moveX = math.sign(dx)
	end
	input.jump = memory.high and body.vy > 0
	local above = target.y - body.y > FIGHT.levelGap and math.abs(target.vy) < FIGHT.steadySpeed
	if above and body.vy <= FIGHT.secondJumpSpeed and body.airJumpsLeft > 0 and not target.void then
		Footing.jump(input)
	end
end

-- Cette méthode permet de déplacer un bot au sol selon son plan lorsqu'il n'attaque pas.
local function move(memory: Memory, state: Fighter.State, input: Types.Input, target: Seen, stage: StageTypes.Stage)
	local body = state.body
	local dx, dy = target.x - body.x, target.y - body.y
	local side, gap = if dx >= 0 then 1 else -1, math.abs(dx)
	if body.jumpSquat > 0 then
		input.jump = memory.high
		input.moveX = side
		return
	elseif body.landing > 0 then
		return
	end
	local away = target.void or target.sight.hanging or target.sight.invulnerable
	if away then
		-- Il ne le suit pas dans le vide, et garde ses distances d'un intouchable
		if gap < FIGHT.keepAway then
			advance(body, input, -side, false, stage)
		end
		return
	end
	local platform = if body.platform then stage.platforms[body.platform] else nil
	if dy < -FIGHT.levelGap and platform and platform.passThrough and gap < FIGHT.follow then
		input.down = true
		input.downPressed = not body.downHeld
		return
	end
	local plan = memory.plan
	-- Il monte rejoindre quelqu'un qui se tient plus haut, pas quelqu'un qui ne fait que sauter
	local climbs = dy > FIGHT.levelGap and gap < FIGHT.follow and math.abs(target.vy) < FIGHT.steadySpeed
	local leaps = plan == Plans.Leap and gap >= FIGHT.leap[1] and gap <= FIGHT.leap[2]
	if (climbs or leaps) and not Footing.isVoid(stage, body.x + side * math.min(gap, FIGHT.leapMargin), body.y) then
		memory.high = climbs or Dice.roll(memory.dice) < FIGHT.highLeap
		input.moveX = side
		Footing.jump(input)
		memory.plan = Plans.Approach
		return
	end
	if plan == Plans.Back and gap < FIGHT.backTo then
		advance(body, input, -side, false, stage)
	elseif plan == Plans.Wait or plan == Plans.Back then
		-- Il attend, tourné vers sa cible
		if body.facing ~= side and body.ground == Ground.Idle then
			input.moveX = FIGHT.turnTilt * side
		end
	elseif gap > FIGHT.contact then
		advance(body, input, side, gap > FIGHT.runFrom, stage)
	elseif body.facing ~= side then
		input.moveX = FIGHT.turnTilt * side
	end
end

-- Cette méthode permet de tenir le compte des coups d'un bot lorsqu'un tick passe : il se repose après chacun, et les retient pour
-- varier. Un coup reçu lui fait perdre du temps aussi.
local function keepCount(memory: Memory, state: Fighter.State, level: Types.Level)
	if state.moveSeq ~= memory.lastSeq then
		memory.lastSeq = state.moveSeq
		memory.rest = math.floor(Dice.between(memory.dice, level.pause[1], level.pause[2]))
		if state.moveId then
			table.insert(memory.recent, 1, state.moveId)
			memory.recent[FIGHT.remembered + 1] = nil
		end
	end
	if state.moveId or state.hitstun > 0 or state.pending then
		memory.ready = memory.tick + memory.rest
	end
end

-- Cette méthode permet de lever le bouclier d'un bot, ou son contre, pendant l'attaque qu'il a vue venir. Retourne vrai s'il se protège.
local function guard(memory: Memory, state: Fighter.State, input: Types.Input): boolean
	if memory.tick < memory.guardFrom or memory.tick > memory.guardUntil then
		return false
	elseif not state.body.grounded or state.shield < FIGHT.shieldMin or state.attackBuffer > 0 then
		return false
	end
	if memory.counters then
		memory.counters = false
		memory.guardUntil = memory.tick
		input.down = true
		input.special = true
		input.specialPressed = true
		return true
	end
	input.shield = true
	-- Le bouclier baissé, il répond aussitôt
	memory.ready = math.min(memory.ready, memory.tick + 1)
	return true
end

-- Cette méthode permet de quitter le socle de réapparition lorsqu'un bot le juge bon : après un court moment, plus tard si quelqu'un le
-- guette dessous ; il tombe alors du côté opposé, sinon vers sa cible.
local function leaveRebirth(memory: Memory, state: Fighter.State, input: Types.Input, target: Seen?)
	if state.name ~= States.RebirthWait then
		return
	end
	memory.stand = memory.stand or Dice.between(memory.dice, FIGHT.rebirthTicks[1], FIGHT.rebirthTicks[2])
	local dx = if target then target.x - state.body.x else math.huge
	local watched = target ~= nil and math.abs(dx) < FIGHT.keepAway and not target.sight.invulnerable
	if state.ticksInState < (if watched then FIGHT.rebirthMax else memory.stand) then
		return
	elseif not target then
		Footing.stepOff(input)
		return
	end
	local side = if dx >= 0 then 1 else -1
	input.moveX = if watched then -side else side
end

-- Cette méthode permet de remplir les entrées d'un bot qui se bat lorsqu'un tick va être simulé.
function Brain.think(
	memory: Memory,
	state: Fighter.State,
	input: Types.Input,
	sights: { Types.Sight },
	world: Types.World,
	level: Types.Level
)
	memory.tick += 1
	local body, stage = state.body, world.stage
	local seen = perceive(memory, sights, level.reaction, stage)
	local target = chooseTarget(memory, seen, body.x, body.y)
	keepCount(memory, state, level)
	watch(memory, seen, body, world, level)
	local gap = if target then math.abs(target.x - body.x) else math.huge
	if state.rebirthTick then
		leaveRebirth(memory, state, input, target)
		return
	elseif state.name == States.ShieldBreak then
		-- Sonné : il appuie pour en sortir, à son rythme
		input.attackPressed = memory.tick % level.mash == 0
		return
	elseif Footing.recover(memory.footing, memory.dice, state, input, world, level, gap < FIGHT.crowded) then
		return
	elseif not target or state.hitlag > 0 or state.hitstun > 0 then
		return
	elseif state.moveId then
		if not body.grounded and gap > FIGHT.contact then
			steerInAir(memory, state, input, target, stage)
			input.jump, input.jumpPressed = false, false
		end
		return
	end
	if memory.tick >= memory.planUntil then
		choosePlan(memory, gap, level)
		if memory.plan == Plans.Guard then
			memory.guardFrom, memory.guardUntil =
				memory.tick, memory.tick + Dice.between(memory.dice, FIGHT.guardTicks[1], FIGHT.guardTicks[2])
			memory.counters, memory.plan = false, Plans.Approach
		end
	end
	if guard(memory, state, input) then
		return
	end
	if memory.tick >= memory.ready then
		if tryAttack(memory, state, input, target, world, level.eager) then
			return
		elseif memory.plan == Plans.Shoot and tryShoot(state, input, target, world) then
			memory.plan = Plans.Approach
			return
		end
	end
	if body.grounded then
		move(memory, state, input, target, stage)
	elseif state.name ~= States.AirDodge and not state.helpless then
		steerInAir(memory, state, input, target, stage)
	end
end

return Brain
