-- Mesure le kit d'un personnage en rejouant la simulation de combat (Shared.Combat) sur le stage de test : durées
-- de chaque coup, dégâts, éjection d'une cible au repos sur le sol à 0, 50, 100 et 150 %, smashes à charge nulle,
-- moyenne et pleine, bouclier (coup bloqué ou non, coups avant casse, tenue et recharge), puis prises et esquives
-- au réglage en place (portée de saisie, maintien, projections, roulade, esquive aérienne sur place et dirigée). Usage, depuis la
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
local Defense = loader:require("src/shared/Combat/Defense")
local CombatConfig = loader:require("src/shared/CombatConfig")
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
-- Coups qui frappent avec leurs zones (sans roulade, saisie ni projections, mesurées à part)
local strikeSlots = {}
for _, slot in Moves.filledSlots(character.moves) do
	if Moves.strikes(character.moves[slot]) then
		table.insert(strikeSlots, slot)
	end
end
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

print(
	string.format("Kit de %s : poids %d, cible au repos sur le sol en x = %g", id, character.movement.weight, targetX)
)
print("")
print("| Coup | Préparation | Active | Récupération | Total | Atterrissage | Dégâts | Angle |")
print("|---|---|---|---|---|---|---|---|")
for _, slot in strikeSlots do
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
			if move.air
				then string.format("%d (%d à %d)", move.landingLag, move.landingWindow.from, move.landingWindow.to)
				else "sans objet",
			(move.hit :: any).damage,
			(move.hit :: any).angle
		)
	)
end

print("")
print("Éloignement maximal du point d'impact (studs), cible sans direction tenue :")
print("")
print("| Coup | 0 % | 50 % | 100 % | 150 % |")
print("|---|---|---|---|---|")
for _, slot in strikeSlots do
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
for _, slot in strikeSlots do
	local move = character.moves[slot]
	local cells = {}
	for _, percent in PERCENTS do
		local record = measure(move.hit, percent)
		table.insert(cells, string.format("%.0f, %d", record.speed, record.hitstun))
	end
	print(string.format("| %s | %s |", move.label, table.concat(cells, " | ")))
end

-- Cette méthode permet de trouver le pourcentage (avant le coup) à partir duquel une cible inerte au centre du sol
-- sort des limites lorsqu'elle reçoit ce coup ; nil au-delà de 300 %.
local function killPercent(hit): number?
	for percent = 0, 300 do
		if measure(hit, percent).ko then
			return percent
		end
	end
	return nil
end

-- Cette méthode permet d'écrire un pourcentage de sortie des limites lorsqu'on remplit un tableau.
local function killCell(threshold: number?): string
	return if threshold then threshold .. " %" else "au-delà de 300 %"
end

print("")
print("Pourcentage (avant le coup) à partir duquel la cible sort des limites (smashes : sans charge) :")
print("")
print(string.format("| Coup | Cible en x = %g |", targetX))
print("|---|---|")
for _, slot in strikeSlots do
	local move = character.moves[slot]
	print(string.format("| %s | %s |", move.label, killCell(killPercent(move.hit))))
end

-- Smashes chargés -----------------------------------------------------------------------------------------------

local MAX_CHARGE = CombatConfig.SMASH_CHARGE_MAX_TICKS
local CHARGES = { 0, MAX_CHARGE / 2, MAX_CHARGE }

print("")
print(
	string.format(
		"Smashes selon la charge (0, %d et %d ticks ; pleine en %.2f s, dégâts × %.2f au bout) : dégâts, sortie des limites",
		MAX_CHARGE / 2,
		MAX_CHARGE,
		MAX_CHARGE * DT,
		CombatConfig.SMASH_CHARGE_MAX_DAMAGE_SCALE
	)
)
print("")
print("| Coup | Charge (ticks) | Dégâts | Sortie des limites (cible inerte au centre) | Durée totale |")
print("|---|---|---|---|---|")
local chargeGains = {}
for _, slot in strikeSlots do
	local move = character.moves[slot]
	if move.chargeable then
		local thresholds = {}
		for _, charge in CHARGES do
			local hit = Moves.chargedHit(move.hit, charge)
			local threshold = killPercent(hit)
			table.insert(thresholds, threshold)
			print(
				string.format(
					"| %s | %d | %.1f | %s | %d ticks (%.2f s) |",
					move.label,
					charge,
					hit.damage,
					killCell(threshold),
					Moves.duration(move, charge),
					Moves.duration(move, charge) * DT
				)
			)
		end
		table.insert(chargeGains, { label = move.label, thresholds = thresholds })
	end
end

-- Ce que la charge fait gagner : points de pourcentage de moins pour sortir la cible (objectif de l'issue #36 :
-- ~20 points à charge pleine).
print("")
print("Points de pourcentage gagnés par la charge (sortie sans charge moins sortie chargée) :")
print("")
print(string.format("| Coup | Charge %d | Charge pleine (%d) |", MAX_CHARGE / 2, MAX_CHARGE))
print("|---|---|---|")
for _, gain in chargeGains do
	local plain, half, full = gain.thresholds[1], gain.thresholds[2], gain.thresholds[3]
	if plain and half and full then
		print(string.format("| %s | %d | %d |", gain.label, plain - half, plain - full))
	else
		print(string.format("| %s | non mesurable (au-delà de 300 %%) | |", gain.label))
	end
end

-- Le facteur de charge ne s'applique qu'une fois : aux dégâts. La vitesse simulée doit égaler la formule avec les
-- dégâts multipliés, et rester sous celle qu'on obtiendrait en multipliant aussi l'éjection.
print("")
print(
	"Charge pleine, cible à 50 % avant le coup : vitesse simulée, formule (dégâts × facteur seulement), éjection × facteur en plus"
)
print("")
print(
	"| Coup | Sans charge | Chargé (simulé) | Formule, dégâts × facteur | Si l'éjection était aussi × facteur |"
)
print("|---|---|---|---|---|")
for _, slot in strikeSlots do
	local move = character.moves[slot]
	if move.chargeable then
		local scale = CombatConfig.SMASH_CHARGE_MAX_DAMAGE_SCALE
		local plain = measure(move.hit, 50).speed
		local charged = measure(Moves.chargedHit(move.hit, MAX_CHARGE), 50).speed
		-- Formule recalculée à la main : seuls les dégâts sont multipliés, l'éjection en découle
		local damage = move.hit.damage * scale
		local percent = 50 + damage
		local growth = move.hit.knockbackGrowth * (1 + CombatConfig.KNOCKBACK_DAMAGE_GROWTH * damage)
		local formula = (
			move.hit.baseKnockback
			+ CombatConfig.KNOCKBACK_DAMAGE_SPEED * damage
			+ growth * percent / 100
		)
			* Knockback.weightFactor(character.movement.weight)
			* TUNING.knockbackScale
		print(string.format("| %s | %.2f | %.2f | %.2f | %.2f |", move.label, plain, charged, formula, formula * scale))
	end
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
	local interval = Moves.duration(move) + Knockback.hitlag(hit.damage, tuning)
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
print(
	"| Coup | Sans bouclier : % après, éloignement (studs) | Bloqué : % après, poussée (studs) | Figement (ticks) | Réserve retirée |"
)
print("|---|---|---|---|---|")
for _, slot in strikeSlots do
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
print(
	"| Tenu jusqu'à la casse | Recharge de vide à plein | Coups d'élan avant casse | Directs avant casse | Étourdi après casse | Baisse |"
)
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

-- Prises et esquives (issue #30) ------------------------------------------------------------------------------

local MASHING = { moveX = 0, run = false, jump = false, down = false, attack = false, attackPressed = true }

-- Cette méthode permet de mesurer combien de ticks une cible reste tenue lorsqu'on rejoue sa simulation : sans
-- matraquage, ou en matraquant au plus vite ; le serveur libère à la durée maximale moins le matraquage compté.
local function heldTicks(limit: number, mashing: boolean): number
	local hold = Defense.newHold("teneur", "cible", 1, 0, limit)
	local state = Fighter.applyHeld(Fighter.newState(2, 0, -1, character, STAGE, TUNING), 2, 0, -1, limit)
	local ticks = 0
	while ticks < Defense.releaseAt(hold) do
		local before = state.mashSeq
		state = Fighter.step(state, if mashing then MASHING else NEUTRAL, character, STAGE, TUNING)
		ticks += 1
		if state.mashSeq ~= before then
			Defense.mash(hold, ticks, TUNING.grab)
		end
	end
	return ticks
end

-- Cette méthode permet d'écrire une durée en ticks et en secondes lorsqu'on remplit un tableau.
local function ticksCell(ticks: number): string
	return string.format("%d ticks (%.2f s)", ticks, ticks * DT)
end

local grabMove = character.moves.Grab
if grabMove then
	local stats = TUNING.grab
	local box = Defense.grabHitbox(grabMove.hitboxes[1], stats.rangeScale)
	local reach = box.x + (box.halfWidth or box.radius or 0) + character.hurtbox.halfWidth
	print("")
	print("Saisie : portée (pieds du teneur -> centre de la cible la plus loin attrapée) et maintien (cible inerte, ou qui matraque au plus vite) :")
	print("")
	print("| Portée (studs) | Maintien à 0 % | à 50 % | à 100 % | à 100 %, matraquage | Plafond |")
	print("|---|---|---|---|---|---|")
	print(
		string.format(
			"| %.2f | %s | %s | %s | %s | %s |",
			reach,
			ticksCell(Defense.holdLimit(0, stats)),
			ticksCell(Defense.holdLimit(50, stats)),
			ticksCell(Defense.holdLimit(100, stats)),
			ticksCell(heldTicks(Defense.holdLimit(100, stats), true)),
			ticksCell(stats.holdMax)
		)
	)

	print("")
	print("Projections : éloignement maximal (studs) de la cible inerte posée au centre, pourcentage avant la projection :")
	print("")
	print("| Projection | 0 % | 50 % | 100 % | 150 % | Sortie des limites |")
	print("|---|---|---|---|---|---|")
	for _, slot in { "ThrowForward", "ThrowBack" } do
		local move = character.moves[slot]
		if move then
			local hit = Defense.throwHit(move.hit, stats)
			local cells = {}
			for _, percent in PERCENTS do
				table.insert(cells, cell(measure(hit, percent)))
			end
			print(
				string.format(
					"| %s (%d dégâts, %d°) | %s | %s |",
					move.label,
					hit.damage,
					hit.angle,
					table.concat(cells, " | "),
					killCell(killPercent(hit))
				)
			)
		end
	end
end

local rollMove = character.moves.DodgeRoll
local dodge = TUNING.dodge
print("")
print("Esquives : intangibilité, durée, distance :")
print("")
print("| Esquive | Intangible | Durée sans action | Trajet imposé |")
print("|---|---|---|---|")
if rollMove then
	local from, to = Defense.intangibleWindow(rollMove, dodge)
	print(
		string.format(
			"| Roulade | %d ticks (%d à %d, %.2f s) | %s | %.1f studs |",
			to - from + 1,
			from,
			to,
			(to - from + 1) * DT,
			ticksCell(Moves.duration(rollMove)),
			rollMove.travel or 0
		)
	)
end
do
	local from, to = Defense.intangibleWindow(nil, dodge)
	for _, kind in { { "Esquive aérienne sur place", 0 }, { "Esquive aérienne dirigée", 1 } } do
		print(
			string.format(
				"| %s | %d ticks (%d à %d, %.2f s) | %s, dérive comprise, puis la main revient (au sol : %d ticks de récupération) | %.1f studs |",
				kind[1],
				to - from + 1,
				from,
				to,
				(to - from + 1) * DT,
				ticksCell(Defense.airDodgeDuration(kind[2], 0, dodge)),
				dodge.airLandingLag,
				kind[2] * dodge.airDistance
			)
		)
	end
end

-- Cette méthode permet de mesurer le déplacement d'une esquive aérienne lorsqu'on la rejoue haut en l'air, au-delà du
-- bord du stage (rien sur la trajectoire), à partir du repos : `press` direction de l'esquive (moveX, up, down),
-- `hold` direction tenue pendant l'esquive. Retourne la distance horizontale du trajet imposé, celle de toute
-- l'esquive et la chute (studs).
local function airDodgeTravel(press: { [string]: any }, hold: number): (number, number, number)
	local state = Fighter.newState(60, 80, 1, character, STAGE, TUNING)
	state = Fighter.step(state, NEUTRAL, character, STAGE, TUNING)
	local body = table.clone(state.body)
	body.vy = 0
	state.body = body
	local x0, y0 = state.body.x, state.body.y
	local first = table.clone(NEUTRAL)
	for key, value in press do
		first[key] = value
	end
	first.shield = true
	state = Fighter.step(state, first, character, STAGE, TUNING)
	local travelX = 0
	local held = { moveX = hold, run = false, jump = false, down = false, attack = false, shield = true }
	while state.airDodgeTick > 0 do
		if state.airDodgeTick == dodge.airTravel then
			travelX = state.body.x - x0
		end
		state = Fighter.step(state, held, character, STAGE, TUNING)
	end
	return travelX, state.body.x - x0, y0 - state.body.y
end

print("")
print("Esquive aérienne, depuis le repos haut en l'air : déplacement horizontal (studs) et chute pendant l'esquive :")
print("")
print("| Esquive | Direction tenue pendant l'esquive | Trajet imposé | Toute l'esquive | Chute |")
print("|---|---|---|---|---|")
for _, case in {
	{ "Sur place", {}, 0, "aucune" },
	{ "Sur place", {}, 1, "vers l'avant" },
	{ "Dirigée vers l'avant", { moveX = 1 }, 0, "aucune" },
	{ "Dirigée vers l'avant", { moveX = 1 }, 1, "vers l'avant" },
	{ "Dirigée vers l'avant", { moveX = 1 }, -1, "vers l'arrière" },
} do
	local travel, total, fall = airDodgeTravel(case[2], case[3])
	print(
		string.format(
			"| %s | %s | %s | %.1f | %.1f |",
			case[1],
			case[4],
			if next(case[2]) then string.format("%.1f", travel) else "sans objet",
			total,
			fall
		)
	)
end
