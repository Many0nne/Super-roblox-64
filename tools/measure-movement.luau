-- Mesure le mouvement d'un personnage en rejouant la simulation (Shared.Movement) sur le stage du jeu :
-- vitesses, durées, hauteurs de saut, inertie. Usage, depuis la racine du dépôt :
--   lune run tools/measure-movement.luau [id] [préréglage]
-- `préréglage` : lettre d'un préréglage de Shared.MovementPresets, pour mesurer une variante avant de la retenir.
-- Les valeurs imprimées sont celles à reporter dans docs/movement.md et dans la PR après un réglage.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Movement = loader:require("src/shared/Movement")
local MovementConfig = loader:require("src/shared/MovementConfig")
local MovementPresets = loader:require("src/shared/MovementPresets")
local Characters = loader:require("src/shared/Characters")
local Stages = loader:require("src/shared/Stages")

local id = process.args[1] or "Novice"
local character = Characters[id]
if not character then
	print("Personnage inconnu : " .. id)
	process.exit(1)
end
local STATS = character.movement
local presetId = process.args[2]
if presetId then
	local preset = MovementPresets.find(presetId)
	if not preset then
		print("Préréglage inconnu : " .. presetId)
		process.exit(1)
	end
	STATS = MovementPresets.apply(STATS, preset)
	print(string.format("Préréglage %s (%s) : %s", preset.id, MovementPresets.title, preset.label))
end
-- Sol nu et sans fin pour les mesures : les plateformes du stage arrêteraient sauts et dérives. Le stage ne sert qu'aux descentes
local PLAY_STAGE = Stages.Main
local STAGE = table.clone(PLAY_STAGE)
STAGE.platforms = { { name = "Sol", rect = { left = -500, right = 500, bottom = -10, top = 0 }, passThrough = false } }
local DT = MovementConfig.TICK_DURATION

local NEUTRAL = { moveX = 0, run = false, jump = false, down = false }
local RIGHT = { moveX = 1, run = true, jump = false, down = false }
local LEFT = { moveX = -1, run = true, jump = false, down = false }
local WALK = { moveX = 1, run = false, jump = false, down = false }
local JUMP = { moveX = 0, run = false, jump = true, down = false }
local DOWN = { moveX = 0, run = false, jump = false, down = true }
local RUN_JUMP = { moveX = 1, run = true, jump = true, down = false }

-- Cette méthode permet d'avancer la simulation d'un nombre de ticks avec les mêmes entrées lorsqu'un scénario
-- de mesure est rejoué.
local function run(state, input, ticks: number)
	for _ = 1, ticks do
		state = Movement.step(state, input, STATS, STAGE)
	end
	return state
end

-- Cette méthode permet d'avancer la simulation jusqu'à ce qu'une condition soit vraie lorsqu'une mesure attend un
-- événement ; retourne l'état et le nombre de ticks écoulés.
local function runUntil(state, input, condition: (any) -> boolean)
	for index = 1, 1200 do
		state = Movement.step(state, input, STATS, STAGE)
		if condition(state) then
			return state, index
		end
	end
	error("condition jamais atteinte", 2)
end

-- Cette méthode permet de créer un combattant au repos sur le sol, touches relâchées, lorsqu'une mesure commence.
local function standing(x: number, y: number)
	return run(Movement.newState(x, y, 1, STATS, STAGE), NEUTRAL, 1)
end

-- Cette méthode permet de mesurer un saut du sol (touche tenue `holdTicks` ticks) : sommet, temps jusqu'au
-- sommet, temps en l'air.
local function measureJump(holdTicks: number, moving: boolean)
	local state = if moving then run(standing(0, 0), RIGHT, 20) else standing(0, 0)
	local startX = state.x
	local apex, apexTick, airTicks, tick = 0, 0, 0, 0
	local leftAt = startX
	repeat
		tick += 1
		assert(tick < 1200, "saut sans atterrissage")
		local held = tick <= holdTicks
		local input = if moving then (if held then RUN_JUMP else RIGHT) else (if held then JUMP else NEUTRAL)
		local wasGrounded = state.grounded
		state = Movement.step(state, input, STATS, STAGE)
		if not state.grounded then
			if wasGrounded then
				leftAt = state.x
			end
			airTicks += 1
			if state.y > apex then
				apex, apexTick = state.y, airTicks
			end
		end
	until state.grounded and airTicks > 0
	return { apex = apex, toApex = apexTick * DT, air = airTicks * DT, distance = state.x - leftAt }
end

print(string.format("Personnage %s, %d ticks/s", id, MovementConfig.TICK_RATE))

-- Cette méthode permet de mesurer un appui bref sur une direction (`held` ticks) lorsqu'on compare des freinages :
-- distance et durée depuis l'arrêt jusqu'à l'arrêt.
local function measureTap(held: number): (number, number)
	local state = standing(0, 0)
	local startX = state.x
	state = run(state, RIGHT, held)
	local stopped, ticks = runUntil(state, NEUTRAL, function(s)
		return s.vx == 0
	end)
	return stopped.x - startX, (held + ticks) * DT
end

for _, held in { 3, 5, 7, 10, 13, 14, 30 } do
	local distance, duration = measureTap(held)
	print(
		string.format(
			"Appui %3d ms  : %5.2f studs (%.2f hauteur), arrêt après %.2f s",
			held * 1000 // 60,
			distance,
			distance / STATS.bodyHeight,
			duration
		)
	)
end

do
	local state, ticks = runUntil(standing(0, 0), WALK, function(s)
		return s.vx >= STATS.walkSpeed
	end)
	print(string.format("Marche        : %.1f studs/s, atteinte en %.2f s", state.vx, ticks * DT))
	state, ticks = runUntil(standing(0, 0), RIGHT, function(s)
		return s.vx >= STATS.runSpeed
	end)
	print(string.format("Départ        : %.1f studs/s, atteints en %.2f s", state.vx, ticks * DT))
	-- Le départ de course est passé : vitesse de croisière
	state = run(standing(0, 0), RIGHT, 20)
	print(string.format("Course        : %.1f studs/s après 20 ticks, %.1f studs parcourus", state.vx, state.x))
	local startX = state.x
	local stopped, stopTicks = runUntil(state, NEUTRAL, function(s)
		return s.vx == 0
	end)
	print(string.format("Arrêt         : %.2f s, %.1f studs de glisse", stopTicks * DT, stopped.x - startX))
	startX = state.x
	local turned, turnTicks = runUntil(state, LEFT, function(s)
		return s.vx <= -STATS.runSpeed
	end)
	local _, lostTicks = runUntil(state, LEFT, function(s)
		return s.vx <= 0
	end)
	local _, leaveTicks = runUntil(state, LEFT, function(s)
		return s.vx < 0
	end)
	local farthest = state
	for _ = 1, turnTicks do
		local nextState = Movement.step(farthest, LEFT, STATS, STAGE)
		if nextState.x < farthest.x then
			break
		end
		farthest = nextState
	end
	print(
		string.format(
			"Demi-tour     : élan perdu en %.2f s, repart après %.2f s, pleine vitesse inverse en %.2f s, %.1f studs de glisse (état final %s)",
			lostTicks * DT,
			(leaveTicks - 1) * DT,
			turnTicks * DT,
			farthest.x - startX,
			turned.name
		)
	)
end

-- Cette méthode permet de mesurer l'élan gardé par un saut haut lancé en pleine course lorsque la direction est
-- tenue ou relâchée à l'appui : vitesse horizontale à l'appui, au décollage et à l'atterrissage.
local function measureTakeoff(held: boolean)
	local state = run(standing(0, 0), RIGHT, 20)
	local atPress = state.vx
	local atTakeoff = atPress
	local airborne = false
	local tick = 0
	repeat
		tick += 1
		assert(tick < 1200, "saut sans atterrissage")
		local wasGrounded = state.grounded
		if wasGrounded and not airborne then
			atTakeoff = state.vx
		end
		state = Movement.step(state, if held then RUN_JUMP else JUMP, STATS, STAGE)
		airborne = airborne or not state.grounded
	until state.grounded and airborne
	return atPress, atTakeoff, state.vx
end

do
	for _, held in { true, false } do
		local atPress, atTakeoff, atLanding = measureTakeoff(held)
		print(
			string.format(
				"Élan au saut  : direction %s, %.1f studs/s à l'appui, %.1f au décollage (%.0f %%), %.1f à l'atterrissage (%.0f %%)",
				if held then "tenue" else "relâchée",
				atPress,
				atTakeoff,
				atTakeoff / atPress * 100,
				atLanding,
				atLanding / atPress * 100
			)
		)
	end
end

do
	local short = measureJump(1, false)
	local full = measureJump(600, false)
	local runFull = measureJump(600, true)
	print(string.format("Délai de saut : %d ticks (%.0f ms)", STATS.jumpSquatTicks, STATS.jumpSquatTicks * DT * 1000))
	print(string.format("Saut court    : %.2f studs, sommet en %.2f s, %.2f s en l'air", short.apex, short.toApex, short.air))
	print(string.format("Saut haut     : %.2f studs, sommet en %.2f s, %.2f s en l'air", full.apex, full.toApex, full.air))
	print(string.format("Saut en course: %.1f studs de portée (saut haut)", runFull.distance))
	local heights = {}
	for _, hold in { 1, 4, 6, 7, 8, 10, 12, 16, 20, 26 } do
		table.insert(heights, string.format("%d ms : %.1f", math.round(hold * DT * 1000), measureJump(hold, false).apex))
	end
	print("Hauteur selon la durée d'appui (studs) : " .. table.concat(heights, " ; "))

	local atApex = runUntil(standing(0, 0), JUMP, function(s)
		return not s.grounded and s.vy <= 0
	end)
	local second = Movement.step(Movement.step(atApex, NEUTRAL, STATS, STAGE), JUMP, STATS, STAGE)
	local top = runUntil(second, JUMP, function(s)
		return s.vy <= 0
	end)
	print(
		string.format(
			"Saut en l'air : +%.2f studs ; saut haut + saut en l'air au sommet : %.2f studs",
			top.y - atApex.y,
			top.y
		)
	)

	local _, normalTicks = runUntil(atApex, NEUTRAL, function(s)
		return s.grounded
	end)
	local _, fastTicks = runUntil(atApex, DOWN, function(s)
		return s.grounded
	end)
	print(
		string.format(
			"Chute         : %.0f studs/s au plus, %.2f s depuis le sommet du saut haut ; chute rapide %.0f studs/s, %.2f s",
			STATS.maxFallSpeed,
			normalTicks * DT,
			STATS.fastFallSpeed,
			fastTicks * DT
		)
	)
end

-- Stage sans aucun bloc : un combattant y tombe sans jamais atterrir, pour les mesures du contrôle aérien
local AIR_STAGE = table.clone(STAGE)
AIR_STAGE.platforms = {}

-- Cette méthode permet d'avancer un combattant en chute libre jusqu'à ce qu'une condition soit vraie lorsqu'une
-- mesure du contrôle aérien ne doit pas être écourtée par un atterrissage ; retourne nil au-delà de 20 s.
local function fallUntil(state, input, condition: (any) -> boolean)
	for index = 1, 1200 do
		state = Movement.step(state, input, STATS, AIR_STAGE)
		if condition(state) then
			return state, index
		end
	end
	return nil, nil
end

-- Cette méthode permet d'écrire une durée mesurée en ticks lorsqu'elle est imprimée ; nil : jamais atteinte.
local function seconds(ticks: number?): string
	return if ticks then string.format("%.2f s", ticks * DT) else "plus de 20 s"
end

do
	local state = runUntil(standing(0, 0), JUMP, function(s)
		return not s.grounded
	end)
	local cruising, ticks = fallUntil(Movement.newState(0, 0, 1, STATS, AIR_STAGE), RIGHT, function(s)
		return s.vx >= STATS.airMaxSpeed
	end)
	print(string.format("Air           : %.0f studs/s au plus, atteints en %s depuis l'arrêt", STATS.airMaxSpeed, seconds(ticks)))
	local drifted = runUntil(state, RUN_JUMP, function(s)
		return s.grounded
	end)
	print(
		string.format(
			"Dérive        : saut haut sur place, direction tenue dès le décollage, %.1f studs parcourus",
			drifted.x - state.x
		)
	)
	print(
		string.format(
			"Contrôle air  : accélération %.0f studs/s²",
			STATS.airAcceleration
		)
	)

	-- La suite part de la vitesse max en l'air, toujours en chute libre
	if cruising then
		local _, lostTicks = fallUntil(cruising, LEFT, function(s)
			return s.vx <= 0
		end)
		local _, reverseTicks = fallUntil(cruising, LEFT, function(s)
			return s.vx <= -STATS.airMaxSpeed
		end)
		print(
			string.format(
				"Inversion air : de +%.0f à 0 en %s, à -%.0f en %s",
				STATS.airMaxSpeed,
				seconds(lostTicks),
				STATS.airMaxSpeed,
				seconds(reverseTicks)
			)
		)
		local second = cruising
		for _ = 1, 60 do
			second = Movement.step(second, NEUTRAL, STATS, AIR_STAGE)
		end
		local _, driftTicks = fallUntil(cruising, NEUTRAL, function(s)
			return s.vx == 0
		end)
		print(
			string.format(
				"Friction air  : sans direction, %.1f studs/s perdus en 1 s, arrêt depuis %.0f en %s",
				cruising.vx - second.vx,
				STATS.airMaxSpeed,
				seconds(driftTicks)
			)
		)
		local relaunched = Movement.step(
			Movement.step(cruising, LEFT, STATS, AIR_STAGE),
			{ moveX = -1, run = true, jump = true, down = false },
			STATS,
			AIR_STAGE
		)
		print(
			string.format(
				"Saut en l'air : à contresens depuis +%.0f studs/s, vitesse horizontale %.1f au tick du saut (%s)",
				STATS.airMaxSpeed,
				relaunched.vx,
				relaunched.name
			)
		)
	end
end

do
	local floor = PLAY_STAGE.platforms[1].rect
	local _, ticks = runUntil(standing(0, 0), RIGHT, function(s)
		return s.x >= floor.right - floor.left
	end)
	print(string.format("Traversée     : sol de %.1f studs, d'un bord à l'autre en %.2f s", floor.right - floor.left, ticks * DT))
end

STAGE = PLAY_STAGE
for _, platform in STAGE.platforms do
	if platform.passThrough then
		local x = (platform.rect.left + platform.rect.right) / 2
		local state = Movement.step(standing(x, platform.rect.top), DOWN, STATS, STAGE)
		local _, ticks = runUntil(state, NEUTRAL, function(s)
			return s.grounded
		end)
		print(string.format("Descente      : %s (%.1f studs) -> bloc du dessous en %.2f s", platform.name, platform.rect.top, (ticks + 1) * DT))
	end
end
