-- Où un bot peut aller et comment il revient sur le stage, en fonctions pures (issue #145) : place qui reste avant le vide, retour
-- (saut en l'air, puis spécial haut, puis rebord), rebord et relevé. Il ne donne que des entrées. Voir docs/bots.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotConfig = require(ReplicatedStorage.Shared.Bots.BotConfig)
local Dice = require(ReplicatedStorage.Shared.Bots.Dice)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Bots.Types)

-- Ce qu'un bot retient de sa façon de se rétablir. `out` : il est au-dessus du vide ; `clumsy` : il se trompe cette fois-ci ;
-- `exit` : façon choisie de quitter le rebord ou le sol, et `techs` : il se rattrapera à la fin de cette culbute
export type Memory = { out: boolean, clumsy: boolean, exit: string?, techs: boolean? }

local Footing = {}

local States, Slots = Fighter.States, Moves.Slots

local FOOTING = BotConfig.FOOTING

-- Cette méthode permet de créer la mémoire du rétablissement lorsqu'un bot apparaît.
function Footing.newMemory(): Memory
	return { out = false, clumsy = false, exit = nil, techs = nil }
end

-- Cette méthode permet de donner le bloc plein principal d'un stage (le plus large) lorsqu'un bot cherche où revenir.
function Footing.mainFloor(stage: StageTypes.Stage): StageTypes.Rect
	local best: StageTypes.Rect? = nil
	for _, platform in stage.platforms do
		local rect = platform.rect
		if not platform.passThrough and (not best or rect.right - rect.left > best.right - best.left) then
			best = rect
		end
	end
	return best :: StageTypes.Rect
end

-- Cette méthode permet de savoir si un point n'a que du vide sous lui lorsqu'un bot juge où il est ou où il va.
function Footing.isVoid(stage: StageTypes.Stage, x: number, y: number): boolean
	return StageGeometry.heightAbove(stage, x, y, 0) == math.huge
end

-- Cette méthode permet de donner la distance qui reste avant le bord du sol principal lorsqu'un bot avance vers `side` ; négative
-- une fois dehors.
function Footing.room(stage: StageTypes.Stage, x: number, side: number): number
	local floor = Footing.mainFloor(stage)
	return if side > 0 then floor.right - x else x - floor.left
end

-- Cette méthode permet de donner le côté du centre du stage lorsqu'un bot s'éloigne du vide.
function Footing.inward(stage: StageTypes.Stage, x: number): number
	local floor = Footing.mainFloor(stage)
	return if x < (floor.left + floor.right) / 2 then 1 else -1
end

-- Cette méthode permet de presser saut lorsqu'un bot saute ; tenue, la touche donne le saut haut.
function Footing.jump(input: Types.Input)
	input.jump = true
	input.jumpPressed = true
end

-- Cette méthode permet de quitter son socle de réapparition lorsqu'un bot le décide : bas tenu compte dès qu'il est debout, et le laisse
-- tomber tout droit.
function Footing.stepOff(input: Types.Input)
	input.down = true
end

-- Cette méthode permet de ramener un bot au-dessus du vide lorsqu'il est sorti du stage : direction tenue vers lui, saut en l'air
-- une fois sous le bord, puis spécial haut.
local function comeBack(memory: Memory, state: Fighter.State, input: Types.Input, world: Types.World)
	local body = state.body
	local floor = Footing.mainFloor(world.stage)
	input.moveX = Footing.inward(world.stage, body.x)
	input.run = true
	local below = floor.top - body.y
	local falling = body.vy + body.pushY <= 0
	if not falling or state.moveId then
		return
	elseif body.airJumpsLeft > 0 then
		if memory.clumsy or below > FOOTING.jumpBelow then
			Footing.jump(input)
		end
	elseif
		not state.helpless and below > (if memory.clumsy then FOOTING.clumsySpecialBelow else FOOTING.specialBelow)
	then
		if Fighter.canSpecial(state, world.character, Slots.SpecialUp) then
			input.up = true
			input.special = true
			input.specialPressed = true
		end
	end
end

-- Cette méthode permet de quitter le rebord lorsqu'un bot y pend depuis `delay` ticks : remontée, roulade ou attaque.
local function leaveLedge(memory: Memory, dice: Dice.Dice, state: Fighter.State, input: Types.Input, delay: number)
	if state.ledgeAction or state.ledgeHang < delay then
		return
	end
	memory.exit = memory.exit or Dice.pick(dice, FOOTING.ledgeExits)
	if memory.exit == "roll" then
		input.shield = true
	elseif memory.exit == "attack" then
		input.attackPressed = true
	else
		input.moveX = -state.ledgeSide
	end
end

-- Cette méthode permet de se relever lorsqu'un bot est allongé depuis `delay` ticks : sur place, en roulant vers le centre du stage,
-- ou en attaquant si quelqu'un est tout près.
local function getUp(
	memory: Memory,
	dice: Dice.Dice,
	state: Fighter.State,
	input: Types.Input,
	world: Types.World,
	delay: number,
	crowded: boolean
)
	if state.ticksInState < delay then
		return
	end
	local exits = FOOTING.downExits
	memory.exit = memory.exit
		or Dice.pick(dice, { stand = exits.stand, roll = exits.roll, attack = if crowded then exits.attack else 0 })
	if memory.exit == "roll" then
		input.moveX = Footing.inward(world.stage, state.body.x)
	elseif memory.exit == "attack" then
		input.attackPressed = true
	else
		input.up = true
	end
end

-- Cette méthode permet de rétablir un bot lorsqu'il n'est pas libre de se battre : vide, rebord, culbute, au sol. Retourne vrai si
-- elle a décidé des entrées. `comeback`, `tech` : chances de bien faire ; `delay` : attente avant de quitter le rebord ou le
-- sol ; `crowded` : un adversaire est tout près.
function Footing.recover(
	memory: Memory,
	dice: Dice.Dice,
	state: Fighter.State,
	input: Types.Input,
	world: Types.World,
	skill: { comeback: number, tech: number, down: number },
	crowded: boolean
): boolean
	local body, name = state.body, state.name
	local tumbling = name == States.Tumble or name == States.TumbleFall
	local settled = name ~= States.LedgeHang and name ~= States.Crash and name ~= States.Downed
	if settled then
		memory.exit = nil
	end
	if not tumbling then
		memory.techs = nil
	end
	local out = not body.grounded and state.ledgePlatform == nil and Footing.isVoid(world.stage, body.x, body.y)
	if out and not memory.out then
		memory.clumsy = Dice.roll(dice) >= skill.comeback
	end
	memory.out = out
	if state.ledgePlatform then
		leaveLedge(memory, dice, state, input, skill.down)
		return true
	elseif out then
		comeBack(memory, state, input, world)
		return true
	elseif name == States.Crash or name == States.Downed then
		getUp(memory, dice, state, input, world, if name == States.Crash then math.huge else skill.down, crowded)
		return true
	elseif tumbling then
		if memory.techs == nil then
			memory.techs = Dice.roll(dice) < skill.tech
		end
		local _, vy = body.vx, body.vy + body.pushY
		local height = StageGeometry.heightAbove(world.stage, body.x, body.y, 0)
		if memory.techs and vy < 0 and height <= -vy * FOOTING.techLead * MovementConfig.TICK_DURATION then
			input.shieldTapped = true
		end
		return true
	end
	return false
end

return Footing
