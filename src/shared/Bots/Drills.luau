-- Comportements simples d'un bot d'entraînement en fonctions pures (issue #145), d'après le mode entraînement de la référence :
-- marche, saute, attaque, se protège. Prévisibles : ils servent à répéter un geste. Voir docs/bots.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.Bots.BotConfig)
local Dice = require(ReplicatedStorage.Shared.Bots.Dice)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local Footing = require(ReplicatedStorage.Shared.Bots.Footing)
local Types = require(ReplicatedStorage.Shared.Bots.Types)

-- Ce qu'il retient. `side` : sens de sa marche ; `turn` : rang de sa prochaine attaque ; `lowered` : bouclier baissé le temps qu'il
-- se recharge
export type Memory = { side: number, turn: number, lowered: boolean, footing: Footing.Memory, dice: Dice.Dice }

local Drills = {}

local Behaviors = BotConfig.Behaviors

-- Distance (studs) au bord de son bloc où un marcheur fait demi-tour
local EDGE_MARGIN = 3
-- Un bot d'entraînement revient et se relève sans se tromper, tout de suite, mais ne se rattrape pas : le joueur voit la chute
local SKILL = table.freeze({ comeback = 1, tech = 0, down = 20 })
-- Attaques au sol, à tour de rôle : direction ou impulsion de chacune, vers le joueur pour les côtés
local ATTACKS: { { [string]: any } } = {
	{ side = 0.5 },
	{ up = true },
	{ down = true },
	{ tapSide = true },
	{ tapUp = true },
	{ tapDown = true },
}

-- Cette méthode permet de créer la mémoire d'un bot d'entraînement lorsqu'il apparaît ou change de comportement.
function Drills.newMemory(seed: number): Memory
	return { side = 1, turn = 0, lowered = false, footing = Footing.newMemory(), dice = Dice.new(seed) }
end

-- Cette méthode permet de donner le combattant vu le plus proche lorsqu'un bot se tourne vers lui ; nil s'il est seul.
local function nearest(sights: { Types.Sight }, x: number): Types.Sight?
	local best: Types.Sight?, distance = nil, math.huge
	for _, sight in sights do
		if math.abs(sight.x - x) < distance then
			best, distance = sight, math.abs(sight.x - x)
		end
	end
	return best
end

-- Cette méthode permet de faire marcher un bot d'un bout à l'autre de son bloc lorsqu'il est au sol.
local function walk(memory: Memory, body, input: Types.Input, world: Types.World)
	local platform = if body.platform then world.stage.platforms[body.platform] else nil
	if not platform then
		return
	end
	local rect = platform.rect
	if body.x >= rect.right - EDGE_MARGIN then
		memory.side = -1
	elseif body.x <= rect.left + EDGE_MARGIN then
		memory.side = 1
	end
	input.moveX = memory.side * BotConfig.WALK_TILT
end

-- Cette méthode permet de lancer l'attaque suivante de la liste vers le joueur lorsque son tour vient.
local function attack(memory: Memory, body, input: Types.Input, target: Types.Sight?)
	local keys = ATTACKS[memory.turn % #ATTACKS + 1]
	memory.turn += 1
	local side = if target then (if target.x >= body.x then 1 else -1) else body.facing
	input.attackPressed = true
	input.moveX = (keys.side or 0) * side
	input.tapX = if keys.tapSide then side else nil
	for _, key in { "up", "down", "tapUp", "tapDown" } do
		(input :: any)[key] = keys[key] == true
	end
end

-- Cette méthode permet de savoir si un bot qui se protège lève son bouclier à ce tick : quelqu'un est proche, et sa réserve n'est pas
-- en train de se recharger.
local function guards(memory: Memory, state: Fighter.State, target: Types.Sight?): boolean
	if state.shield <= BotConfig.GUARD_LOW then
		memory.lowered = true
	elseif state.shield >= BotConfig.GUARD_HIGH then
		memory.lowered = false
	end
	if memory.lowered or not target then
		return false
	end
	-- Quelqu'un sous sa plateforme ou au-dessus de sa tête ne le menace pas
	local dx, dy = target.x - state.body.x, target.y - state.body.y
	return math.abs(dx) <= BotConfig.GUARD_DISTANCE and math.abs(dy) <= BotConfig.GUARD_DISTANCE
end

-- Cette méthode permet de remplir les entrées d'un bot d'entraînement lorsqu'un tick va être simulé. Immobile, il ne touche à rien,
-- sauf pour descendre de son socle : éjecté, il tombe et réapparaît, comme le mannequin de Studio.
function Drills.think(
	behavior: string,
	memory: Memory,
	state: Fighter.State,
	input: Types.Input,
	sights: { Types.Sight },
	world: Types.World
)
	if state.rebirthTick then
		-- Revenu sur son socle, il en descend dès qu'il le peut : le joueur l'attend
		Footing.stepOff(input)
		return
	elseif behavior == Behaviors.Idle then
		return
	elseif Footing.recover(memory.footing, memory.dice, state, input, world, SKILL, false) then
		return
	end
	local body = state.body
	if not body.grounded then
		-- Touche tenue pendant la montée : saut haut
		input.jump = body.vy > 0
		return
	end
	local target = nearest(sights, body.x)
	if behavior == Behaviors.Walk then
		walk(memory, body, input, world)
	elseif behavior == Behaviors.Jump then
		input.jump = world.tick % BotConfig.JUMP_PERIOD < 10
		input.jumpPressed = world.tick % BotConfig.JUMP_PERIOD == 0
	elseif behavior == Behaviors.Attack and world.tick % BotConfig.ATTACK_PERIOD == 0 then
		attack(memory, body, input, target)
	elseif behavior == Behaviors.Shield then
		input.shield = guards(memory, state, target)
	end
end

return Drills
