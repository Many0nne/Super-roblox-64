-- Mesure l'éjection de chaque réglage du groupe `ejection` de Shared.CombatPresets (issue #112), cible inerte au centre du sol, sauf
-- mention : vitesse et étourdissement de chaque coup, pourcentages (avant le coup) qui mettent à terre et qui sortent des limites,
-- trajectoires, et ce qui s'enchaîne. Usage, depuis la racine :
--   lune run tools/measure-ejection.luau [Novice|Chud] [A|B] [force|sorties|vols|suites]
-- Sans lettre, ou sans partie : toutes. Les lancer séparément permet de les faire tourner ensemble.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local CombatConfig = loader:require("src/shared/CombatConfig")
local CombatPresets = loader:require("src/shared/CombatPresets")
local Downed = loader:require("src/shared/Combat/Downed")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Knockback = loader:require("src/shared/Combat/Knockback")
local MovementConfig = loader:require("src/shared/MovementConfig")
local Moves = loader:require("src/shared/Combat/Moves")
local StageGeometry = loader:require("src/shared/StageGeometry")
local Stages = loader:require("src/shared/Stages")

local STAGE = Stages.Test
local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }
local MAX_PERCENT = 300
local MAX_TICKS = 900
local PARTS = { "force", "sorties", "vols", "suites" }

local character, letters, parts = Characters.Novice, {}, {}
for _, arg in process.args do
	if Characters[arg] then
		character = Characters[arg]
	elseif table.find(PARTS, arg) then
		table.insert(parts, arg)
	elseif #arg == 1 then
		table.insert(letters, arg)
	else
		error("argument inconnu : " .. arg)
	end
end
letters = if #letters > 0 then letters else { "A", "B" }
parts = if #parts > 0 then parts else PARTS

-- Cette méthode permet de lister les coups à mesurer : libellé et ce qu'ils infligent, charge pleine des smashes comprise.
local function hitsOf(): { { any } }
	local hits = {}
	for _, slot in Moves.filledSlots(character.moves) do
		local move = character.moves[slot]
		if move.hit then
			table.insert(hits, { move.label, move.hit, slot })
			if move.chargeable then
				local full = Moves.chargedHit(move.hit, CombatConfig.SMASH_CHARGE_MAX_TICKS)
				table.insert(hits, { move.label .. ", charge pleine", full, slot })
			end
		elseif move.projectile then
			table.insert(hits, { move.label, move.projectile.explosion.hit, slot })
		elseif move.counter then
			table.insert(hits, { move.label .. " (8 points)", move.counter.riposte.hit, slot })
		end
		for index, hitbox in move.hitboxes do
			if hitbox.hit then
				table.insert(hits, { string.format("%s, zone %d", move.label, index), hitbox.hit, slot })
			end
		end
	end
	return hits
end

-- Cette méthode permet de calculer l'éjection d'une cible au sol (ou en l'air : projections) à un pourcentage avant le coup.
local function launchOf(hit, slot: string, percent: number, tuning)
	local after = Knockback.percentAfter(percent, hit)
	return Knockback.launch(hit, after, character.movement.weight, 1, 1, tuning, not Moves.THROWS[slot])
end

-- Cette méthode permet de suivre une cible frappée jusqu'à son repos ou sa sortie : hauteur, distance, temps en l'air (s) depuis
-- le départ, sortie, et vitesse la plus haute relevée.
local function fly(launch, tuning)
	local target = Fighter.step(Fighter.newState(0, 0, -1, character, STAGE), NEUTRAL, character, STAGE, tuning)
	target = Fighter.applyHit(target, launch, tuning)
	local result = { height = 0, distance = 0, air = 0, ko = false }
	local flying = false
	for _ = 1, MAX_TICKS do
		target = Fighter.step(target, NEUTRAL, character, STAGE, tuning)
		local body = target.body
		result.height = math.max(result.height, body.y)
		result.distance = math.max(result.distance, math.abs(body.x))
		if target.hitlag == 0 and not target.pending then
			flying = flying or not body.grounded
			if not flying or (not result.landed and not body.grounded) then
				result.air += 1
			else
				result.landed = result.landed or body.x
			end
		end
		if StageGeometry.isOutsideBlastZone(STAGE, body.x, body.y) then
			result.ko = true
			break
		end
		local still = body.grounded and math.abs(body.vx) <= 0.05 and body.pushX == 0
		if still and target.hitlag == 0 and target.hitstun == 0 and not target.pending then
			break
		end
	end
	return result
end

-- Cette méthode permet de donner le premier pourcentage qui remplit une condition, en texte.
local function first(test: (number) -> boolean): string
	for percent = 0, MAX_PERCENT do
		if test(percent) then
			return percent .. " %"
		end
	end
	return "jamais"
end

local MEASURES = {}

function MEASURES.force(tuning)
	print("| Coup | 0 % | 50 % | 100 % | 150 % | (studs/s, ticks d'étourdissement)")
	print("|---|---|---|---|---|")
	for _, entry in hitsOf() do
		local cells = {}
		for _, percent in { 0, 50, 100, 150 } do
			local launch = launchOf(entry[2], entry[3], percent, tuning)
			local speed = math.sqrt(launch.vx ^ 2 + launch.vy ^ 2)
			table.insert(cells, string.format("%.1f, %d", speed, launch.hitstun))
		end
		print(string.format("| %s | %s |", entry[1], table.concat(cells, " | ")))
	end
end

function MEASURES.sorties(tuning)
	print("| Coup | Met à terre à partir de | Sort des limites à partir de |")
	print("|---|---|---|")
	for _, entry in hitsOf() do
		local hit, slot = entry[2], entry[3]
		print(string.format(
			"| %s | %s | %s |",
			entry[1],
			first(function(percent)
				return Downed.knocksDown(launchOf(hit, slot, percent, tuning))
			end),
			first(function(percent)
				return fly(launchOf(hit, slot, percent, tuning), tuning).ko
			end)
		))
	end
end

function MEASURES.vols(tuning)
	print("| Coup | Hauteur | Distance au premier sol, puis au plus loin | Temps avant le sol | (studs, s)")
	print("|---|---|---|---|")
	for _, case in { { "TiltForward", 0 }, { "TiltForward", 50 }, { "TiltForward", 100 }, { "TiltUp", 50 } } do
		local move = character.moves[case[1]]
		local result = fly(launchOf(move.hit, case[1], case[2], tuning), tuning)
		local time = string.format("%.2f", result.air * MovementConfig.TICK_DURATION)
		print(string.format(
			"| %s à %d %% | %.1f | %s, %.1f | %s |",
			move.label,
			case[2],
			result.height,
			if result.landed then string.format("%.1f", math.abs(result.landed)) else "aucun",
			result.distance,
			if result.landed then time else if result.ko then "sorti à " .. time else time
		))
	end
end

-- Écart entre la fin de l'étourdissement et le premier tick libre de l'attaquant, le coup porté au premier tick de sa fenêtre et la
-- cible au sol. Les deux arrêts sur image se valent. Positif : ticks où l'attaquant agit contre une cible encore étourdie
function MEASURES.suites(tuning)
	print("| Coup | 0 % | 30 % | 60 % | (avance de l'attaquant, ticks ; écart au moment où il est libre, studs)")
	print("|---|---|---|---|")
	for _, slot in { "GroundNeutral", "TiltDown", "TiltUp", "AirNeutral" } do
		local move = character.moves[slot]
		local cells = {}
		-- Toupie : elle se finit au sol, posée au tick où elle touche, avec ou sans sa récupération
		local endings = if move.air
			then { { "posée, bouclier", 0 }, { "posée", move.landingLag } }
			else { { "", move.active - 1 + move.recovery } }
		for _, ending in endings do
			cells = {}
			for _, percent in { 0, 30, 60 } do
				local launch = launchOf(move.hit, slot, percent, tuning)
				local target =
					Fighter.step(Fighter.newState(0, 0, -1, character, STAGE), NEUTRAL, character, STAGE, tuning)
				target = Fighter.applyHit(target, launch, tuning)
				for _ = 1, launch.hitlag + ending[2] do
					target = Fighter.step(target, NEUTRAL, character, STAGE, tuning)
				end
				local gap = math.sqrt(target.body.x ^ 2 + target.body.y ^ 2)
				table.insert(cells, string.format("%+d ; %.1f", launch.hitstun - ending[2], gap))
			end
			local label = move.label .. (if ending[1] ~= "" then ", " .. ending[1] else "")
			print(string.format("| %s | %s |", label, table.concat(cells, " | ")))
		end
	end
end

for _, letter in letters do
	local tuning = CombatPresets.tuning({ ejection = letter })
	for _, part in parts do
		print(string.format("\n%s, réglage %s, %s", character.id, letter, part))
		MEASURES[part](tuning)
	end
end
