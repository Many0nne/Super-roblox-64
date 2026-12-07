-- Mesure le vol d'un combattant éjecté (issue #24) en rejouant la simulation de combat : vitesse verticale tick par
-- tick autour de la fin de l'étourdissement pour une éjection vers le bas reçue en l'air, puis hauteur maximale,
-- éloignement horizontal et temps avant le premier contact avec le sol pour des éjections vers le haut et sur le
-- côté reçues au centre du sol du stage de test. Usage, depuis la racine du dépôt :
--   lune run tools/measure-tumble.luau [decay=nombre]
-- `decay=nombre` : décroissance (studs/s²) de l'excès de chute après l'étourdissement à essayer à la place de
-- CombatConfig.FALL_EXCESS_DECAY, pour régler cette valeur.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local CombatConfig = loader:require("src/shared/CombatConfig")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Knockback = loader:require("src/shared/Combat/Knockback")
local MovementConfig = loader:require("src/shared/MovementConfig")
local StageGeometry = loader:require("src/shared/StageGeometry")
local Stages = loader:require("src/shared/Stages")

for _, arg in process.args do
	local decay = tonumber(string.match(arg, "^decay=([%d%.]+)$"))
	if decay then
		CombatConfig.FALL_EXCESS_DECAY = decay
		print(string.format("FALL_EXCESS_DECAY = %g", decay))
	end
end

local character = Characters.Novice
local DT = MovementConfig.TICK_DURATION
local PERCENTS = { 0, 50, 100, 150 }
local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }
local TEST = Stages.Test
-- Ciel vide : aucun bloc, limites lointaines, pour suivre une chute sans qu'un sol l'arrête
local SKY = table.clone(TEST)
SKY.platforms = {}
SKY.blastZone = { left = -1e6, right = 1e6, bottom = -1e6, top = 1e6 }

-- Cette méthode permet d'éjecter une cible au repos (au sol ou en l'air) lorsqu'on la frappe avec un coup donné à un
-- pourcentage donné (avant le coup), l'attaquant regardant vers +X ; retourne l'état touché et l'éjection.
local function hitTarget(slot: string, percent: number, x: number, y: number, stage)
	local hit = character.moves[slot].hit
	local target = Fighter.step(Fighter.newState(x, y, -1, character, stage), NEUTRAL, character, stage)
	local launch = Knockback.launch(hit, Knockback.percentAfter(percent, hit), character.movement.weight, 1, 1, CombatConfig.TUNING)
	return Fighter.applyHit(target, launch), launch
end

-- Éjection vers le bas reçue en l'air ---------------------------------------------------------------------------

print("Talon plongeant reçu en l'air (ciel vide) : vitesse verticale (studs/s) par tick, de 4 ticks avant la fin")
print("de l'étourdissement à 12 ticks après (| marque le premier tick où le contrôle est rendu).")
print("")
print("| Pourcentage | Éjection | Étourdi | Vitesses | Plus grand saut d'un tick (tout le vol) |")
print("|---|---|---|---|---|")
for _, percent in PERCENTS do
	local state, launch = hitTarget("AirDown", percent, 0, 0, SKY)
	local trace = {}
	local stunEnd = nil
	local previousVy = nil
	local biggest = 0
	for _ = 1, 240 do
		local before = state
		state = Fighter.step(state, NEUTRAL, character, SKY)
		if state.hitlag == 0 and state.pending == nil then
			local vy = state.body.vy
			table.insert(trace, vy)
			if previousVy then
				biggest = math.max(biggest, math.abs(vy - previousVy))
			end
			previousVy = vy
			-- Le tick où l'étourdissement tombe à zéro est encore un tick de vol étourdi : le contrôle revient au suivant
			if not stunEnd and before.hitstun == 0 and before.pending == nil and before.hitlag == 0 then
				stunEnd = #trace
			end
		end
	end
	local cells = {}
	local from = math.max((stunEnd :: number) - 4, 1)
	for index = from, math.min((stunEnd :: number) + 12, #trace) do
		local mark = if index == stunEnd then "| " else ""
		table.insert(cells, mark .. string.format("%.1f", trace[index]))
	end
	print(
		string.format(
			"| %d %% | %.1f studs/s, vy %.1f | %d ticks | %s | %.1f |",
			percent,
			math.sqrt(launch.vx ^ 2 + launch.vy ^ 2),
			launch.vy,
			launch.hitstun,
			table.concat(cells, " "),
			biggest
		)
	)
end

-- Éjections vers le haut et sur le côté reçues au sol --------------------------------------------------------------

-- Cette méthode permet de suivre une cible frappée au centre du sol du stage de test jusqu'au repos, à la sortie des
-- limites ou à 15 s ; retourne hauteur max, éloignement horizontal max, temps avant le premier contact au sol, sortie.
local function flight(slot: string, percent: number)
	local state = hitTarget(slot, percent, 0, 0, TEST)
	local x0, y0 = state.body.x, state.body.y
	local height, distance = 0, 0
	local firstLanding = nil
	local airborne = false
	for tick = 1, 900 do
		state = Fighter.step(state, NEUTRAL, character, TEST)
		local body = state.body
		height = math.max(height, body.y - y0)
		distance = math.max(distance, math.abs(body.x - x0))
		if not body.grounded then
			airborne = true
		elseif airborne and not firstLanding then
			firstLanding = tick * DT
		end
		if StageGeometry.isOutsideBlastZone(TEST, body.x, body.y) then
			return height, distance, firstLanding, tick * DT
		end
		local settled = state.hitlag == 0 and state.hitstun == 0 and body.grounded and math.abs(body.vx) <= 0.05
		if settled then
			break
		end
	end
	return height, distance, firstLanding, nil
end

local LAUNCHES = {
	{ slot = "TiltUp", label = "Montant (86°)" },
	{ slot = "SmashUp", label = "Coup de bélier sans charge (88°)" },
	{ slot = "TiltForward", label = "Coup d'élan (38°)" },
	{ slot = "SmashForward", label = "Frappe lourde sans charge (38°)" },
}

print("")
print("Cible au centre du sol : hauteur max, éloignement horizontal max (studs), premier contact au sol (s).")
print("")
print("| Coup | 0 % | 50 % | 100 % |")
print("|---|---|---|---|")
for _, entry in LAUNCHES do
	local cells = {}
	for _, percent in { 0, 50, 100 } do
		local height, distance, landing, ko = flight(entry.slot, percent)
		local tail = if ko
			then string.format("sorti à %.2f s", ko)
			else string.format("sol à %s", if landing then string.format("%.2f s", landing) else "—")
		table.insert(cells, string.format("h %.1f, d %.1f, %s", height, distance, tail))
	end
	print(string.format("| %s | %s |", entry.label, table.concat(cells, " | ")))
end
