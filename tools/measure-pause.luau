-- Mesure la pause à l'impact et le décalage de la cible (issue #105), préréglage par préréglage : durée de la pause de chaque coup,
-- temps vécu par l'attaquant et la cible, pourcentages de sortie selon le décalage, décalages possibles au clavier, écart entre la
-- pause de l'attaquant et celle du serveur selon la latence, gravity coil qui touche. Usage, depuis la racine du dépôt (moins de
-- 30 s) :
--   lune run tools/measure-pause.luau [id]
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Loader = require("../tests/lib/Loader")

local Enum = roblox.Enum

local keyboard = { held = {}, began = nil }
local loader = Loader.new({
	UserInputService = {
		InputBegan = {
			Connect = function(_, callback)
				keyboard.began = callback
			end,
		},
		IsKeyDown = function(_, key)
			return keyboard.held[key.Name] == true
		end,
		IsGamepadButtonDown = function()
			return false
		end,
		GetGamepadConnected = function()
			return false
		end,
		GetFocusedTextBox = function()
			return nil
		end,
	},
})
local Characters = loader:require("src/shared/Characters")
local CombatConfig = loader:require("src/shared/CombatConfig")
local CombatPresets = loader:require("src/shared/CombatPresets")
local DownConfig = loader:require("src/shared/DownConfig")
local EjectionMeter = loader:require("src/shared/Combat/EjectionMeter")
local Fighter = loader:require("src/shared/Combat/Fighter")
local InputReader = loader:require("src/client/InputReader")
local Knockback = loader:require("src/shared/Combat/Knockback")
local Moves = loader:require("src/shared/Combat/Moves")
local StageGeometry = loader:require("src/shared/StageGeometry")
local Staleness = loader:require("src/shared/Combat/Staleness")
local StrikePause = loader:require("src/shared/Combat/StrikePause")
local Stages = loader:require("src/shared/Stages")
InputReader.start()

local id = process.args[1] or "Novice"
local character = Characters[id] or error("personnage inconnu : " .. id)
local KIT, WEIGHT, STAGE = character.moves, character.movement.weight, Stages.Test
local FULL = CombatConfig.SMASH_CHARGE_MAX_TICKS
local WORN = CombatConfig.STALING.factors[1]
local A = CombatPresets.tuning({ pause = "A" })
local B = CombatPresets.tuning({ pause = "B" })
local C = CombatPresets.tuning({ pause = "C" })
local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }

-- Cette méthode permet de poser un combattant au repos au centre du sol.
local function standing()
	return Fighter.step(Fighter.newState(0, 0, -1, character, STAGE), NEUTRAL, character, STAGE)
end

print(id .. " : pause à l'impact (ticks)")
print("")
print("| Coup | Dégâts | A | B, frais | B, au plus usé | B, usé sur une cible à terre |")
print("|---|---|---|---|---|---|")
-- Cette méthode permet d'écrire la ligne d'un coup du tableau des pauses. `rule` : ce qui calcule la pause.
local function pauseRow(label: string, hit, rule)
	local worn = Staleness.hit(hit, WORN)
	local lying = table.clone(worn)
	lying.damage *= DownConfig.DAMAGE_SCALE
	print(
		string.format(
			"| %s | %s | %d | %d | %d | %d |",
			label,
			(string.gsub(string.format("%.1f", hit.damage), "%.0$", "")),
			rule(hit, A),
			rule(hit, B),
			rule(worn, B),
			rule(lying, B)
		)
	)
end
for _, slot in Moves.filledSlots(KIT) do
	local move = KIT[slot]
	local rule = if Moves.THROWS[slot] then Knockback.throwHitlag else Knockback.hitlag
	if move.hit then
		pauseRow(move.label, move.hit, rule)
	elseif move.projectile then
		pauseRow(move.label .. " (cible seule)", move.projectile.explosion.hit, rule)
	elseif move.pummel then
		pauseRow("Petit coup du maintien (attaquant seul)", move.pummel, Knockback.hitlag)
	end
	if move.chargeable then
		pauseRow(move.label .. ", charge pleine", Moves.chargedHit(move.hit, FULL), rule)
	end
	for index, hitbox in move.hitboxes do
		if hitbox.hit then
			pauseRow(string.format("%s, zone %d", move.label, index), hitbox.hit, rule)
		end
	end
end

-- Cette méthode permet de faire porter un coup, sur une cible à `percent`, et de compter les ticks : de l'appui à la fin du coup
-- pour l'attaquant, de l'impact au retour du contrôle pour la cible, et l'avance de l'un sur l'autre.
local function exchange(slot: string, percent: number, tuning): (number, number, number)
	local move = KIT[slot]
	local attacker = standing()
	attacker.moveId, attacker.moveSeq = slot, 1
	if move.air then
		attacker.body.grounded, attacker.body.y = false, 60
	end
	local target = nil
	local tick, struckAt, attackerFree, targetFree = 0, nil, nil, nil
	while not (attackerFree and targetFree) do
		tick += 1
		attacker = Fighter.step(attacker, NEUTRAL, character, STAGE, tuning)
		if target then
			target = Fighter.step(target, NEUTRAL, character, STAGE, tuning)
			if not targetFree and target.hitstun == 0 and not target.pending then
				targetFree = tick
			end
		elseif attacker.moveTick == Moves.strikesFrom(move) then
			local hit = move.hit
			local launch = Knockback.launch(hit, Knockback.percentAfter(percent, hit), WEIGHT, 1, 1, tuning)
			target = Fighter.applyHit(Fighter.newState(0, 60, -1, character, STAGE), launch)
			attacker = Fighter.registerHit(attacker, "cible", Knockback.hitlag(hit, tuning))
			struckAt = tick
		end
		if not attackerFree and not attacker.moveId then
			attackerFree = tick
		end
	end
	return attackerFree, targetFree - struckAt, targetFree - attackerFree
end

print("")
print(
	"Temps vécu (ticks), cible à 0 % puis à 100 % : attaquant de l'appui à la fin du coup, cible de l'impact au contrôle rendu,"
)
print("et avance de l'attaquant sur elle (négative : la cible est libre avant lui) :")
print("")
print(
	"| Coup | Attaquant A → B | Cible 0 %, A → B | Avance 0 %, A → B | Cible 100 %, A → B | Avance 100 %, A → B |"
)
print("|---|---|---|---|---|---|")
for _, slot in { "GroundNeutral", "TiltDown", "AirNeutral", "SmashForward" } do
	local cells = {}
	local attackerA = exchange(slot, 0, A)
	local attackerB = exchange(slot, 0, B)
	table.insert(cells, string.format("%d → %d", attackerA, attackerB))
	for _, percent in { 0, 100 } do
		local _, targetA, leadA = exchange(slot, percent, A)
		local _, targetB, leadB = exchange(slot, percent, B)
		table.insert(cells, string.format("%d → %d", targetA, targetB))
		table.insert(cells, string.format("%d → %d", leadA, leadB))
	end
	print(string.format("| %s | %s |", KIT[slot].label, table.concat(cells, " | ")))
end

-- Cette méthode permet de savoir si une cible inerte au centre du sol sort des limites. `way` : direction de ses coups secs, aux
-- ticks `taps` de la pause.
local function kills(hit, percent: number, tuning, way: { number }?, taps: { number }?): boolean
	local target = standing()
	local launch = Knockback.launch(hit, Knockback.percentAfter(percent, hit), WEIGHT, 1, 1, tuning)
	local meter = EjectionMeter.new()
	EjectionMeter.begin(meter, 0, 0, launch, "")
	target = Fighter.applyHit(target, launch)
	local tick = 0
	while true do
		tick += 1
		local input = NEUTRAL
		if way and taps and target.pending and table.find(taps, tick) then
			input = table.clone(NEUTRAL)
			input.nudge = { x = way[1], y = way[2], age = 1 }
		end
		target = Fighter.step(target, input, character, STAGE, tuning)
		local outside = StageGeometry.isOutsideBlastZone(STAGE, target.body.x, target.body.y)
		local record = EjectionMeter.push(meter, target, outside)
		if record then
			return record.ko
		end
	end
end

-- Cette méthode permet de donner le premier pourcentage qui sort la cible : cherché par moitiés, puis un à un juste avant, au cas
-- où un pourcentage plus bas la sortirait aussi.
local function killPercent(hit, tuning, way: { number }?, taps: { number }?): string
	local low, high = 0, 300
	if not kills(hit, high, tuning, way, taps) then
		return "jamais"
	end
	while low < high do
		local middle = (low + high) // 2
		if kills(hit, middle, tuning, way, taps) then
			high = middle
		else
			low = middle + 1
		end
	end
	for percent = math.max(high - 5, 0), high do
		if kills(hit, percent, tuning, way, taps) then
			return percent .. " %"
		end
	end
	return high .. " %"
end

print("")
print("Sortie des limites (cible inerte au centre du sol, coup vers +X) :")
print("")
print("| Coup | A | B | C, sans se décaler |")
print("|---|---|---|---|")
for _, slot in { "TiltForward", "TiltUp", "SmashForward", "SmashDown", "SmashUp", "AirForward", "AirBack" } do
	local hit = KIT[slot].hit
	print(
		string.format(
			"| %s | %s | %s | %s |",
			KIT[slot].label,
			killPercent(hit, A),
			killPercent(hit, B),
			killPercent(hit, C)
		)
	)
end
print("")
print(
	"| Décalage en C (un coup sec, puis deux) | " .. KIT.TiltForward.label .. " | " .. KIT.SmashForward.label .. " |"
)
print("|---|---|---|")
local WAYS = {
	{ "aucun", nil },
	{ "vers l'attaquant", { -1, 0 } },
	{ "vers l'attaquant et le haut", { -1, 1 } },
	{ "vers le haut", { 0, 1 } },
	{ "à l'opposé et vers le haut", { 1, 1 } },
	{ "à l'opposé", { 1, 0 } },
	{ "vers le bas", { 0, -1 } },
}
for _, entry in WAYS do
	local cells = {}
	for _, slot in { "TiltForward", "SmashForward" } do
		local once = killPercent(KIT[slot].hit, C, entry[2], { 2 })
		local repeated = killPercent(KIT[slot].hit, C, entry[2], { 2, 8 })
		table.insert(cells, if entry[2] then once .. ", " .. repeated else once)
	end
	print(string.format("| %s | %s |", entry[1], table.concat(cells, " | ")))
end

-- Cette méthode permet de tapoter une direction au clavier (tous les `period` ticks, le premier au tick `first`) pendant une pause
-- de `hitlag` ticks, et de donner la distance parcourue.
local function tap(hitlag: number, period: number, first: number): number
	local state = Fighter.applyHit(standing(), { vx = 0, vy = 1, hitstun = 20, hitlag = hitlag })
	InputReader.clear()
	for tick = 1, hitlag do
		local since = tick - first
		keyboard.held.D = nil
		if since >= 0 and since % period < period / 2 then
			keyboard.held.D = true
			if since % period == 0 then
				keyboard.began({ UserInputType = Enum.UserInputType.Keyboard, KeyCode = Enum.KeyCode.D }, false)
			end
		end
		state = Fighter.step(state, InputReader.read(), character, STAGE, C)
	end
	keyboard.held.D = nil
	return state.body.x
end

print("")
print(
	"Décalages pendant la pause au clavier, selon la cadence des appuis (le moins et le plus, selon l'instant du premier appui) :"
)
print("")
print("| Pause | un appui tous les 6 ticks | 8 ticks | 10 ticks |")
print("|---|---|---|---|")
for _, hitlag in { 6, 8, 9, 10, 11, 13 } do
	local cells = {}
	for _, period in { 6, 8, 10 } do
		local least, most = math.huge, 0
		for first = 1, period do
			local distance = tap(hitlag, period, first)
			least, most = math.min(least, distance), math.max(most, distance)
		end
		local unit = C.nudgeDistance
		table.insert(
			cells,
			string.format("%d à %d (%.1f à %.1f studs)", least / unit + 0.5, most / unit + 0.5, least, most)
		)
	end
	print(string.format("| %d ticks | %s |", hitlag, table.concat(cells, " | ")))
end

-- Cette méthode permet de compter la pause vécue par un attaquant dont le serveur corrige la prévision au bout de `trip` ticks
-- (aller-retour ; nil : jamais).
local function lived(predicted: number, granted: number, trip: number?): number
	local state = standing()
	local pause = {}
	StrikePause.add(pause, false, "cible", 1, 0, predicted)
	state.moveId, state.moveTick = "TiltForward", 15
	state = Fighter.registerHit(state, "cible", predicted)
	local tick = 0
	while state.hitlag > 0 do
		tick += 1
		state = Fighter.step(state, NEUTRAL, character, STAGE, B)
		if trip and tick >= trip and granted < predicted then
			local remaining = StrikePause.grant(pause, "cible", 1, granted, tick)
			state = if remaining then Fighter.shortenHitlag(state, remaining) else state
		end
	end
	return tick
end

print("")
print("Écart de la pause de l'attaquant avec celle de la cible en B (ticks), selon l'aller-retour du réseau :")
print("")
print("| Coup | Prévue → vraie | Sans correction | 0 à 50 ms | 125 ms | 200 ms | 400 ms |")
print("|---|---|---|---|---|---|---|")
for _, case in
	{
		{ "Direct", "GroundNeutral", 1, false },
		{ "Coup d'élan usé", "TiltForward", 1, true },
		{ "Coup d'élan, cible à terre", "TiltForward", DownConfig.DAMAGE_SCALE, false },
		{ "Coup de bélier usé, charge pleine", "SmashUp", 1, true },
		{ "Coup de bélier usé, charge pleine, à terre", "SmashUp", DownConfig.DAMAGE_SCALE, true },
	} :: { { any } }
do
	local move = KIT[case[2]]
	local hit = if move.chargeable then Moves.chargedHit(move.hit, FULL) else move.hit
	local real = table.clone(if case[4] then Staleness.hit(hit, WORN) else hit)
	real.damage *= case[3]
	local predicted, granted = Knockback.hitlag(hit, B), Knockback.hitlag(real, B)
	local cells = { tostring(predicted - granted) }
	for _, trip in { 3, 8, 12, 24 } do
		table.insert(cells, tostring(lived(predicted, granted, trip) - granted))
	end
	print(string.format("| %s | %d → %d | %s |", case[1], predicted, granted, table.concat(cells, " | ")))
end

print("")
print(KIT.SpecialUp.label .. " (spécial haut) qui touche au départ :")
print("")
print("| Préréglage | Pause | Hauteur gagnée | Sommet (ticks après l'appui) |")
print("|---|---|---|---|")
-- Cette méthode permet de lancer le spécial haut depuis le sol, avec ou sans cible touchée, et de donner sa hauteur et son sommet.
local function rise(tuning, touches: boolean): (number, number, number)
	local state = standing()
	state.moveId, state.moveSeq = "SpecialUp", 1
	local move, best, at, pause = KIT.SpecialUp, 0, 0, 0
	for tick = 1, 120 do
		state = Fighter.step(state, NEUTRAL, character, STAGE, tuning)
		if touches and state.moveTick == Moves.strikesFrom(move) and next(state.struck) == nil then
			pause = Knockback.hitlag(move.hit, tuning)
			state = Fighter.registerHit(state, "cible", pause)
		end
		if state.body.y > best then
			best, at = state.body.y, tick
		end
	end
	return pause, best, at
end
for _, case in { { "sans toucher", A, false }, { "A", A, true }, { "B", B, true } } :: { { any } } do
	local pause, best, at = rise(case[2], case[3])
	print(string.format("| %s | %d | %.2f studs | %d |", case[1], pause, best, at))
end
