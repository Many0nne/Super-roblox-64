-- Mesure l'accroche au rebord (issue #22) en rejouant la simulation de combat (Shared.Combat) sur le stage de test :
-- distance maximale au bord depuis laquelle un combattant revient sur le stage, sans accroche (comme avant l'issue)
-- et avec le réglage en place (ou chaque préréglage d'un groupe « ledge » de Shared.CombatPresets, s'il en est
-- déclaré un pour une nouvelle comparaison), puis les durées de chaque façon de quitter le rebord. Usage, depuis la racine du dépôt :
--   lune run tools/measure-ledge.luau [id]
-- Le combattant part au repos en l'air, à `d` studs à droite du bord droit du sol (pieds), à une hauteur donnée par
-- rapport au dessus du sol ; il tient la direction du stage tout du long et cherche le meilleur moment pour son saut
-- en l'air (et, en second, pour une esquive aérienne en diagonale vers le haut et le stage). Il revient s'il se pose
-- sur le stage, ou s'accroche au rebord. Les valeurs imprimées sont celles à reporter dans docs/combat.md et la PR.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local CombatPresets = loader:require("src/shared/CombatPresets")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Ledge = loader:require("src/shared/Combat/Ledge")
local LedgeConfig = loader:require("src/shared/LedgeConfig")
local MovementConfig = loader:require("src/shared/MovementConfig")
local Stages = loader:require("src/shared/Stages")

local id = process.args[1] or "Novice"
local character = Characters[id]
if not character then
	print("Personnage inconnu : " .. id)
	process.exit(1)
end

local STAGE = Stages.Test
local EDGE = STAGE.platforms[1].rect.right
local TOP = STAGE.platforms[1].rect.top
local DT = MovementConfig.TICK_DURATION
local States = Fighter.States
-- Au-delà de ce nombre de ticks, ou sous cette hauteur, sans saut ni esquive restants, le retour est raté
local MAX_TICKS = 600
local LOST_BELOW = TOP - 40
-- Moments essayés pour le saut en l'air (ticks depuis le départ), et pour l'esquive après le saut
local JUMP_TICKS = {}
for tick = 0, 90, 3 do
	table.insert(JUMP_TICKS, tick)
end
local DODGE_DELAYS = { 0, 8, 16, 24, 32, 40 }
local HEIGHTS = { 10, 0, -10 }

-- Cette méthode permet de composer les entrées d'un tick du retour : direction du stage tenue, et un appui sur
-- saut ou sur bouclier (esquive en diagonale vers le haut) quand le scénario le demande.
local function recoveryInput(jump: boolean, dodge: boolean)
	return {
		moveX = -1,
		run = false,
		jump = jump,
		down = false,
		up = dodge,
		attack = false,
		shield = dodge,
	}
end

-- Cette méthode permet de rejouer un retour depuis `d` studs du bord et `height` studs au-dessus du sol, saut en l'air
-- au tick `jumpAt` et esquive au tick `dodgeAt` (nil : sans) ; vrai s'il se pose sur le stage ou s'accroche.
local function returns(d: number, height: number, jumpAt: number, dodgeAt: number?, tuning): boolean
	local state = Fighter.newState(EDGE + d, TOP + height, -1, character, STAGE, tuning)
	for tick = 0, MAX_TICKS do
		local held = recoveryInput(tick == jumpAt, tick == dodgeAt)
		state = Fighter.step(state, held, character, STAGE, tuning)
		if state.name == States.LedgeHang or (state.body.grounded and state.body.platform ~= nil) then
			return true
		end
		local spent = tick > jumpAt and (dodgeAt == nil or tick > dodgeAt)
		if spent and state.body.y < LOST_BELOW then
			return false
		end
	end
	return false
end

-- Cette méthode permet de savoir si un combattant revient depuis `d` studs au meilleur moment de saut (et
-- d'esquive si `withDodge`) lorsqu'on cherche la distance maximale.
local function canReturn(d: number, height: number, withDodge: boolean, tuning): boolean
	for _, jumpAt in JUMP_TICKS do
		if withDodge then
			for _, delay in DODGE_DELAYS do
				if returns(d, height, jumpAt, jumpAt + delay, tuning) then
					return true
				end
			end
		elseif returns(d, height, jumpAt, nil, tuning) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de trouver, au quart de stud près, la distance maximale au bord depuis laquelle le
-- combattant revient, par dichotomie entre 0 et 60 studs ; nil s'il ne revient même pas depuis le bord.
local function maxDistance(height: number, withDodge: boolean, tuning): number?
	if not canReturn(0, height, withDodge, tuning) then
		return nil
	end
	local low, high = 0, 60
	while high - low > 0.25 do
		local middle = (low + high) / 2
		if canReturn(middle, height, withDodge, tuning) then
			low = middle
		else
			high = middle
		end
	end
	return low
end

-- Cette méthode permet d'écrire une distance mesurée dans une cellule de tableau.
local function distanceCell(distance: number?): string
	return if distance then string.format("%.2f", distance) else "ne revient pas"
end

-- Réglages comparés : sans accroche (portée impossible, comme avant l'issue), puis le réglage en place, ou chaque
-- préréglage du groupe « ledge » s'il y en a un
local group = CombatPresets.group("ledge")
local configs = {}
local without = CombatPresets.tuning({})
without = table.clone(without)
without.ledge = table.clone(without.ledge)
without.ledge.reachOut = -math.huge
table.insert(configs, { name = "Sans accroche (avant)", tuning = without })
if group then
	for _, preset in group.presets do
		table.insert(configs, { name = "Préréglage " .. preset.id, tuning = CombatPresets.tuning({ ledge = preset.id }) })
	end
else
	table.insert(configs, { name = "Réglage en place", tuning = CombatPresets.tuning({}) })
end

print(string.format("Distance maximale au bord (studs, pieds -> bord) depuis laquelle %s revient, parti au repos :", id))
print("")
local header = { "Réglage" }
for _, height in HEIGHTS do
	table.insert(header, string.format("%+d, saut", height))
	table.insert(header, string.format("%+d, saut + esquive", height))
end
print("| " .. table.concat(header, " | ") .. " |")
print("|" .. string.rep("---|", #header))
for _, config in configs do
	local cells = { config.name }
	for _, height in HEIGHTS do
		table.insert(cells, distanceCell(maxDistance(height, false, config.tuning)))
		table.insert(cells, distanceCell(maxDistance(height, true, config.tuning)))
	end
	print("| " .. table.concat(cells, " | ") .. " |")
end

-- Durées et intangibilité de chaque réglage mesuré ----------------------------------------------------------------
print("")
print("Accroche et façons de quitter le rebord (secondes ; intangible entre parenthèses) :")
print("")
print("| Réglage | Portée (dehors / dessus / dessous) | Intangible aux accroches 1 à 4 | Lâcher forcé | Remontée | Roulade | Attaque (remontée + coup) | Saut |")
print("|---|---|---|---|---|---|---|---|")
local ledgeAttack = character.moves.LedgeAttack
local attackTicks = if ledgeAttack then ledgeAttack.startup + ledgeAttack.active + ledgeAttack.recovery else 0
for index = 2, #configs do
	local config = configs[index]
	local stats = config.tuning.ledge
	local sequence = {}
	for grabs = 1, 4 do
		table.insert(sequence, string.format("%.2f", Ledge.hangIntangible(grabs, stats) * DT))
	end
	print(
		string.format(
			"| %s | %.1f / %.1f / %.1f | %s | %.1f s | %.2f (%.2f) | %.2f sur %g studs (%.2f) | %.2f + %.2f (%.2f) | %.2f (%.2f) |",
			config.name,
			stats.reachOut,
			stats.reachAbove,
			stats.reachBelow,
			table.concat(sequence, " / "),
			stats.hangMax * DT,
			stats.climbTicks * DT,
			stats.climbIntangible * DT,
			stats.rollTicks * DT,
			stats.rollDistance,
			stats.rollIntangible * DT,
			stats.attackClimbTicks * DT,
			attackTicks * DT,
			stats.attackIntangible * DT,
			LedgeConfig.JUMP_TICKS * DT,
			LedgeConfig.JUMP_INTANGIBLE * DT
		)
	)
end
