-- Mesure le kit d'un personnage en rejouant la simulation de combat (Shared.Combat) sur le stage de test : durées
-- de chaque coup, dégâts, éjection d'une cible au repos sur le sol à 0, 50, 100 et 150 %, et bouclier (coup bloqué
-- ou non, coups avant casse, tenue et recharge). Usage, depuis la
-- racine du dépôt :
--   lune run tools/measure-combat.luau [id] [groupe=lettre ...] [x=nombre]
-- `groupe=lettre` : préréglage de Shared.CombatPresets à mesurer avant de le retenir (ex. knockback=B),
-- quand Shared.CombatPresets en déclare.
-- `x=nombre` : position de la cible sur le sol (0 par défaut, le centre), pour rejouer une mesure faite en jeu.
-- Les valeurs imprimées sont celles à reporter dans docs/combat.md et dans la PR après un réglage.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local CombatPresets = loader:require("src/shared/CombatPresets")
local EjectionMeter = loader:require("src/shared/Combat/EjectionMeter")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Knockback = loader:require("src/shared/Combat/Knockback")
local MovementConfig = loader:require("src/shared/MovementConfig")
local Moves = loader:require("src/shared/Combat/Moves")
local Shield = loader:require("src/shared/Combat/Shield")
local StageGeometry = loader:require("src/shared/StageGeometry")
local Stages = loader:require("src/shared/Stages")

local id = "Novice"
local selection = {}
local targetX = 0
for _, arg in process.args do
	local group, letter = string.match(arg, "^(%w+)=(%w+)$")
	local x = tonumber(string.match(arg, "^x=(-?[%d%.]+)$"))
	if x then
		targetX = x
	elseif group then
		local found = CombatPresets.group(group)
		if not found or not CombatPresets.find(found, letter) then
			print("Préréglage inconnu : " .. arg)
			process.exit(1)
		end
		selection[group] = letter
		print(string.format("Préréglage %s = %s", group, letter))
	else
		id = arg
	end
end
local character = Characters[id]
if not character then
	print("Personnage inconnu : " .. id)
	process.exit(1)
end

local STAGE = Stages.Test
local DT = MovementConfig.TICK_DURATION
local TUNING = CombatPresets.tuning(selection)
local PERCENTS = { 0, 50, 100, 150 }
local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }

-- Cette méthode permet de mesurer l'éjection d'une cible au repos au centre du sol lorsqu'elle reçoit un coup à un
-- pourcentage donné (avant le coup), l'attaquant regardant vers +X ; retourne le relevé de la sonde.
local function measure(hit, percent: number)
	local target = Fighter.step(Fighter.newState(targetX, 0, -1, character, STAGE), NEUTRAL, character, STAGE)
	local after = Knockback.percentAfter(percent, hit)
	local launch = Knockback.launch(hit, after, character.movement.weight, 1, 1, TUNING)
	local meter = EjectionMeter.new()
	EjectionMeter.begin(meter, target.body.x, target.body.y, launch, "")
	target = Fighter.applyHit(target, launch)
	while true do
		target = Fighter.step(target, NEUTRAL, character, STAGE)
		local outside = StageGeometry.isOutsideBlastZone(STAGE, target.body.x, target.body.y)
		local record = EjectionMeter.push(meter, target, outside)
		if record then
			return record, launch
		end
	end
end

-- Cette méthode permet d'écrire une cellule du tableau des éjections : éloignement maximal, ou sortie des limites.
local function cell(record): string
	if record.ko then
		return string.format("sorti (%.2f s)", record.ticks * DT)
	end
	return string.format("%.1f", record.distance)
end

print(string.format("Kit de %s : poids %d, cible au repos sur le sol en x = %g", id, character.movement.weight, targetX))
print("")
print("| Coup | Préparation | Active | Récupération | Total | Atterrissage | Dégâts | Angle |")
print("|---|---|---|---|---|---|---|---|")
for _, slot in Moves.filledSlots(character.moves) do
	local move = character.moves[slot]
	print(
		string.format(
			"| %s (%s) | %d | %d | %d | %d (%.2f s) | %s | %d | %d° |",
			move.label,
			slot,
			move.startup,
			move.active,
			move.recovery,
			Moves.duration(move),
			Moves.duration(move) * DT,
			if move.air then tostring(move.landingLag or 0) else "sans objet",
			move.hit.damage,
			move.hit.angle
		)
	)
end

print("")
print("Éloignement maximal du point d'impact (studs), cible sans direction tenue :")
print("")
print("| Coup | 0 % | 50 % | 100 % | 150 % |")
print("|---|---|---|---|---|")
for _, slot in Moves.filledSlots(character.moves) do
	local move = character.moves[slot]
	local cells = {}
	for _, percent in PERCENTS do
		table.insert(cells, cell(measure(move.hit, percent)))
	end
	print(string.format("| %s | %s |", move.label, table.concat(cells, " | ")))
end

print("")
print("Vitesse d'éjection (studs/s) et étourdissement (ticks) :")
print("")
print("| Coup | 0 % | 50 % | 100 % | 150 % |")
print("|---|---|---|---|---|")
for _, slot in Moves.filledSlots(character.moves) do
	local move = character.moves[slot]
	local cells = {}
	for _, percent in PERCENTS do
		local record = measure(move.hit, percent)
		table.insert(cells, string.format("%.0f, %d", record.speed, record.hitstun))
	end
	print(string.format("| %s | %s |", move.label, table.concat(cells, " | ")))
end

print("")
print("Pourcentage (avant le coup) à partir duquel la cible sort des limites :")
print("")
print(string.format("| Coup | Cible en x = %g |", targetX))
print("|---|---|")
for _, slot in Moves.filledSlots(character.moves) do
	local move = character.moves[slot]
	local threshold = nil
	for percent = 0, 300 do
		if measure(move.hit, percent).ko then
			threshold = percent
			break
		end
	end
	print(string.format("| %s | %s |", move.label, if threshold then threshold .. " %" else "au-delà de 300 %"))
end

-- Bouclier ------------------------------------------------------------------------------------------------------

local SHIELD_HELD = { moveX = 0, run = false, jump = false, down = false, attack = false, shield = true }

-- Cette méthode permet de faire tenir son bouclier à une cible au repos au centre du sol lorsqu'une mesure du
-- bouclier commence (réglages `tuning`).
local function shieldingTarget(tuning)
	local state = Fighter.newState(targetX, 0, -1, character, STAGE, tuning)
	for _ = 1, 5 do
		state = Fighter.step(state, SHIELD_HELD, character, STAGE, tuning)
	end
	return state
end

-- Cette méthode permet de mesurer un coup bloqué par une cible pleine qui tient son bouclier : poussée (studs),
-- figement (ticks) et réserve retirée.
local function measureBlock(hit, tuning)
	local state = shieldingTarget(tuning)
	local x, before = state.body.x, state.shield
	local block = Shield.block(hit, state.shield, 1, tuning)
	state = Fighter.applyBlock(state, block)
	while state.hitlag > 0 or state.name == Fighter.States.ShieldStun do
		state = Fighter.step(state, SHIELD_HELD, character, STAGE, tuning)
	end
	return state.body.x - x, block.stun, before - block.shield
end

-- Cette méthode permet de compter les coups qu'encaisse un bouclier plein avant de casser lorsqu'un attaquant
-- répète le même coup au plus vite (durée du coup plus son arrêt sur image), la cible tenant son bouclier entre
-- deux coups ; retourne le nombre de coups et la durée (ticks) jusqu'à la casse.
local function hitsToBreak(move, tuning)
	local state = shieldingTarget(tuning)
	local hit = move.hit
	local interval = Moves.duration(move) + Knockback.hitlag(hit, tuning)
	local ticks = 0
	for count = 1, 100 do
		local block = Shield.block(hit, state.shield, 1, tuning)
		state = Fighter.applyBlock(state, block)
		if block.broken then
			return count, ticks
		end
		for _ = 1, interval do
			state = Fighter.step(state, SHIELD_HELD, character, STAGE, tuning)
			ticks += 1
			if state.name == Fighter.States.ShieldBreak then
				return count, ticks
			end
		end
	end
	return math.huge, ticks
end

-- Cette méthode permet de mesurer combien de temps (ticks) un bouclier plein tient avant de casser, et combien il
-- en faut pour recharger une réserve vide, en rejouant la simulation.
local function holdAndRegen(tuning)
	local state = shieldingTarget(tuning)
	local hold = 5
	while state.name ~= Fighter.States.ShieldBreak do
		state = Fighter.step(state, SHIELD_HELD, character, STAGE, tuning)
		hold += 1
	end
	local empty = Fighter.newState(targetX, 0, -1, character, STAGE, tuning)
	empty.shield = 0
	local regen = 0
	while empty.shield < tuning.shield.max do
		empty = Fighter.step(empty, NEUTRAL, character, STAGE, tuning)
		regen += 1
	end
	return hold, regen
end

print("")
print("Coup reçu par une cible à 0 %, sans bouclier puis bouclier levé (réserve pleine) :")
print("")
print("| Coup | Sans bouclier : % après, éloignement (studs) | Bloqué : % après, poussée (studs) | Figement (ticks) | Réserve retirée |")
print("|---|---|---|---|---|")
for _, slot in Moves.filledSlots(character.moves) do
	local move = character.moves[slot]
	local record = measure(move.hit, 0)
	local push, stun, spent = measureBlock(move.hit, TUNING)
	print(
		string.format(
			"| %s | %d %%, %s | 0 %%, %.2f | %d | %.1f |",
			move.label,
			Knockback.percentAfter(0, move.hit),
			cell(record),
			push,
			stun,
			spent
		)
	)
end

print("")
print("Bouclier en place (coups répétés au plus vite sur un bouclier plein tenu entre deux coups) :")
print("")
print("| Tenu jusqu'à la casse | Recharge de vide à plein | Coups d'élan avant casse | Directs avant casse | Étourdi après casse | Baisse |")
print("|---|---|---|---|---|---|")
do
	local stats = TUNING.shield
	local hold, regen = holdAndRegen(TUNING)
	local heavy, heavyTicks = hitsToBreak(character.moves.TiltForward, TUNING)
	local light, lightTicks = hitsToBreak(character.moves.GroundNeutral, TUNING)
	print(
		string.format(
			"| %.1f s | %.1f s | %d (%.1f s) | %d (%.1f s) | %.2f s | %d ticks |",
			hold * DT,
			regen * DT,
			heavy,
			heavyTicks * DT,
			light,
			lightTicks * DT,
			stats.breakStun * DT,
			stats.dropLag
		)
	)
end
