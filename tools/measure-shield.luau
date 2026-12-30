-- Mesure le bouclier en rejouant la simulation (Shared.Combat) : figement, recul et punition possible après chaque coup bloqué,
-- réserve sous laquelle chaque coup le perce, coups qu'il faut pour le casser, temps tenu et recharge, durée d'une casse selon le
-- pourcentage. Usage, depuis la racine du dépôt (moins d'une minute) :
--   lune run tools/measure-shield.luau [id]
-- Les valeurs imprimées sont celles à reporter dans docs/combat.md (« Bouclier ») et dans la PR après un réglage.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local CombatConfig = loader:require("src/shared/CombatConfig")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
local Knockback = loader:require("src/shared/Combat/Knockback")
local Moves = loader:require("src/shared/Combat/Moves")
local Shield = loader:require("src/shared/Combat/Shield")
local Stages = loader:require("src/shared/Stages")

local character = Characters[process.args[1] or "Novice"]
if not character then
	print("Personnage inconnu : " .. tostring(process.args[1]))
	process.exit(1)
end

local STAGE, TUNING = Stages.Main, CombatConfig.TUNING
local STATS, States = TUNING.shield, Fighter.States
local HELD = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false, shield = true }
local NEUTRAL = table.clone(HELD)
NEUTRAL.shield = false

-- Coups au sol, en l'air (lancés posés : seules leurs zones comptent), et ripostes possibles
local strikes = {}
for _, slot in Moves.filledSlots(character.moves) do
	if Moves.strikes(character.moves[slot]) and not Moves.THROWS[slot] then
		table.insert(strikes, slot)
	end
end

-- Cette fonction permet de créer un combattant au repos en `x`, tourné vers `facing`, bouclier levé depuis 10 ticks si `held`.
local function fighter(x: number, facing: number, held: boolean)
	local state = Fighter.newState(x, 0, facing, character, STAGE, TUNING)
	for _ = 1, if held then 10 else 1 do
		state = Fighter.step(state, if held then HELD else NEUTRAL, character, STAGE, TUNING)
	end
	return state
end

-- Cette fonction permet de décrire un combattant comme cible.
local function target(state)
	return {
		id = "cible",
		x = state.body.x,
		y = state.body.y,
		hurtbox = Fighter.hurtbox(state, character),
		bubble = Fighter.bubble(state, TUNING),
	}
end

-- Cette fonction permet de lancer un coup déjà choisi, comme si ses touches venaient d'être pressées.
local function launch(state, slot: string)
	state = table.clone(state)
	state.moveId, state.moveTick, state.moveSeq, state.struck = slot, 0, state.moveSeq + 1, {}
	state.charge, state.charging = 0, false
	return state
end

-- Façons de punir : ce qu'il fait dès que le figement finit. `drops` : bouclier baissé d'abord
local PUNISH = {
	{ slot = "Grab", drops = false },
	{ slot = "GroundNeutral", drops = true },
	{ slot = "TiltForward", drops = true },
	{ slot = "TiltDown", drops = true },
	{ slot = "SmashForward", drops = true },
	{ slot = "SmashDown", drops = true },
	{ slot = "SmashUp", drops = true },
}

-- Cette fonction permet de rejouer un coup bloqué à `gap` studs, puis une riposte ; retourne les ticks où le défenseur est libre d'agir
-- (figement fini) et l'attaquant pas encore, et vrai si la riposte touche avant qu'il le soit. Nil si le coup ne touche pas.
local function exchange(slot: string, gap: number, punish): (number?, boolean?)
	local attacker, defender = launch(fighter(0, 1, false), slot), fighter(gap, -1, true)
	local blockedAt, freeAt, attackerFree, answered, landed = nil, nil, nil, false, false
	for tick = 1, 400 do
		attacker = Fighter.step(attacker, NEUTRAL, character, STAGE, TUNING)
		if blockedAt and not attackerFree and attacker.moveId == nil and attacker.landingLag == 0 then
			attackerFree = tick
		end
		local input = HELD
		if freeAt and punish and punish.drops then
			input = NEUTRAL
		end
		local ready = if punish and punish.drops
			then freeAt ~= nil and defender.name == States.ShieldDrop and defender.shieldDrop == 0
			else freeAt ~= nil
		if punish and ready and not answered then
			defender, answered = launch(defender, punish.slot), true
		end
		defender = Fighter.step(defender, input, character, STAGE, TUNING)
		if blockedAt and not freeAt and defender.hitlag == 0 and defender.shieldStun == 0 then
			freeAt = tick
		end
		for _, strike in Fighter.detectHits(attacker, character, { target(defender) }) do
			if blockedAt and tick > blockedAt + 40 then
				break
			end
			local block = Shield.block(strike.hit, defender.shield, 1, TUNING)
			defender = Fighter.applyBlock(defender, block, TUNING)
			attacker = Fighter.registerHit(attacker, "cible", block.hitlag, strike.group)
			blockedAt, freeAt = tick, nil
		end
		if answered and not attackerFree then
			local victim = target(attacker)
			landed = landed
				or Fighter.detectGrab(defender, character, { victim }, TUNING) ~= nil
				or #Fighter.detectHits(defender, character, { victim }) > 0
		end
		if attackerFree and freeAt then
			return attackerFree - freeAt, landed
		elseif tick > 120 and not blockedAt then
			return nil, nil
		end
	end
	return nil, nil
end

-- Cette fonction permet de mesurer le recul d'un coup bloqué par un bouclier plein : studs, ticks de figement, réserve retirée.
local function blockOf(hit): (number, number, number)
	local state = fighter(0, -1, true)
	local before = state.shield
	local block = Shield.block(hit, before, 1, TUNING)
	state = Fighter.applyBlock(state, block, TUNING)
	while state.hitlag > 0 or state.name == States.ShieldStun do
		state = Fighter.step(state, HELD, character, STAGE, TUNING)
	end
	return state.body.x, block.stun, before - block.shield
end

-- Cette fonction permet de donner la réserve la plus haute à laquelle un coup perce, à la meilleure distance, l'attaquant devant ou
-- derrière, au sol ou, pour un coup aérien, jusqu'à 6 studs de haut ; 0 : jamais.
local function pierceAt(slot: string): number
	local move = character.moves[slot]
	local best = 0
	for _, height in if move.air then { 0, 1, 2, 3, 4, 5, 6 } else { 0 } do
		for tick = 1, Moves.duration(move) do
			if #Moves.activeHitboxes(move, tick) == 0 then
				continue
			end
			local state = launch(fighter(0, 1, false), slot)
			state.body.y, state.moveTick = height, tick
			for x = -8, 14, 0.5 do
				for _, facing in { 1, -1 } do
					local box = Hitboxes.hurtbox(character.hurtboxes, "Guarding", facing)
					while best < STATS.max do
						local bubble = Shield.bubble(x, 0, facing, best + 1, STATS)
						local shapes = {}
						for _, entry in Fighter.activeShapes(state, character) do
							table.insert(shapes, entry.shape)
						end
						if not Shield.pierces(shapes, Hitboxes.hurtRects(x, 0, box), bubble) then
							break
						end
						best += 1
					end
				end
			end
		end
	end
	return best
end

print(string.format("## %s\n", character.id))
print("Coup bloqué à sa première image, bouclier plein. Avance : ticks où le défenseur peut agir et pas l'attaquant.")
print("")
print("| Coup | Dégâts | Figement | Recul | Réserve | Avance | Ce qui punit à temps | Perce sous |")
print("|---|---|---|---|---|---|---|---|")
for _, slot in strikes do
	local move = character.moves[slot]
	local hit = Moves.hitOf(move, move.hitboxes[1])
	local recoil, stun, spent = blockOf(hit)
	local advance, punishers, gaps = nil, {}, {}
	for gap = 0.5, 12, 0.5 do
		local found = exchange(slot, gap, nil)
		if found then
			advance = math.max(advance or -math.huge, found)
			table.insert(gaps, gap)
		end
	end
	for _, punish in PUNISH do
		local count = 0
		for _, gap in gaps do
			local _, landed = exchange(slot, gap, punish)
			count += if landed then 1 else 0
		end
		if count > 0 then
			table.insert(
				punishers,
				string.format("%s (%d %%)", character.moves[punish.slot].label, 100 * count / #gaps)
			)
		end
	end
	local pierce = pierceAt(slot)
	print(
		string.format(
			"| %s | %g | %d | %.2f | %g | %s | %s | %s |",
			move.label,
			hit.damage,
			stun,
			recoil,
			spent,
			if move.air or not advance then "selon la chute" else tostring(advance),
			if move.air then "" elseif #punishers > 0 then table.concat(punishers, ", ") else "rien",
			if pierce > 0 then pierce .. " points" else "jamais"
		)
	)
end

print("")
print("Coups d'affilée pour casser un bouclier plein, tenu tout du long, au plus vite :")
print("")
print("| Coup | Coups | Durée (s) |")
print("|---|---|---|")
for _, slot in strikes do
	local move = character.moves[slot]
	if move.air then
		continue
	end
	local hit = Moves.hitOf(move, move.hitboxes[1])
	local interval = Moves.duration(move) + Knockback.hitlag(hit.damage, TUNING)
	local state, ticks, count = fighter(0, -1, true), 0, 0
	while state.shieldBreak == 0 do
		state = Fighter.applyBlock(state, Shield.block(hit, state.shield, 1, TUNING), TUNING)
		count += 1
		for _ = 1, interval do
			if state.shieldBreak == 0 then
				state = Fighter.step(state, HELD, character, STAGE, TUNING)
				ticks += 1
			end
		end
	end
	print(string.format("| %s | %d | %.1f |", move.label, count, ticks / 60))
end

local state, held = fighter(0, 1, false), 0
while state.shieldBreak == 0 do
	state = Fighter.step(state, HELD, character, STAGE, TUNING)
	held += 1
end
local empty, refill = fighter(0, 1, false), 0
empty.shield = 0
while empty.shield < STATS.max do
	empty = Fighter.step(empty, NEUTRAL, character, STAGE, TUNING)
	refill += 1
end
print(string.format("\nTenu %.1f s ; rechargé de vide à plein en %.1f s\n", held / 60, refill / 60))

print("| Casse à | Vol | Écrasé | Relevé | Sonné | Total (s) | Total, 8 appuis par seconde (s) |")
print("|---|---|---|---|---|---|---|")
for _, percent in { 0, 50, 150 } do
	local totals, counts = {}, {}
	for index, mashes in { false, true } do
		local broken = fighter(0, 1, true)
		broken = Fighter.applyBlock(
			broken,
			Shield.block({ damage = 60, push = { angle = 0, growth = 0, base = 0 } }, 1, 1, TUNING, percent),
			TUNING
		)
		broken.hitlag = 0
		local total = 0
		while broken.shieldBreak > 0 do
			local input = NEUTRAL
			if mashes then
				input = table.clone(NEUTRAL)
				input.attackPressed = total % 7.5 < 1
			end
			broken = Fighter.step(broken, input, character, STAGE, TUNING)
			total += 1
			if index == 1 then
				counts[broken.name] = (counts[broken.name] or 0) + 1
			end
		end
		totals[index] = total / 60
	end
	print(
		string.format(
			"| %d %% | %d | %d | %d | %d | %.1f | %.1f |",
			percent,
			counts[States.TumbleFall] or 0,
			counts[States.Crash] or 0,
			counts[States.GetUp] or 0,
			counts[States.ShieldBreak] or 0,
			totals[1],
			totals[2]
		)
	)
end
