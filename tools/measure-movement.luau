-- Mesure le mouvement d'un personnage en rejouant la simulation (Shared.Movement) sur le stage de test :
-- vitesses, durées, hauteurs de saut. Usage, depuis la racine du dépôt : lune run tools/measure-movement.luau [id]
-- Les valeurs imprimées sont celles à reporter dans docs/movement.md et dans la PR après un réglage.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Movement = loader:require("src/shared/Movement")
local MovementConfig = loader:require("src/shared/MovementConfig")
local Characters = loader:require("src/shared/Characters")
local Stages = loader:require("src/shared/Stages")

local id = process.args[1] or "Novice"
local character = Characters[id]
if not character then
	print("Personnage inconnu : " .. id)
	process.exit(1)
end
local STATS = character.movement
local STAGE = Stages.Test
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
	-- En course : élan pris au milieu du sol, là où aucune plateforme n'est au-dessus de la trajectoire à l'atterrissage
	local state = if moving then run(standing(-7, 0), RIGHT, 30) else standing(0, 0)
	local startX = state.x
	local apex, apexTick, airTicks, tick = 0, 0, 0, 0
	local leftAt = startX
	repeat
		tick += 1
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

do
	local state, ticks = runUntil(standing(-35, 0), WALK, function(s)
		return s.vx >= STATS.walkSpeed
	end)
	print(string.format("Marche        : %.1f studs/s, atteinte en %.2f s", state.vx, ticks * DT))
	state, ticks = runUntil(standing(-35, 0), RIGHT, function(s)
		return s.vx >= STATS.runSpeed
	end)
	print(string.format("Course        : %.1f studs/s, atteinte en %.2f s", state.vx, ticks * DT))
	local startX = state.x
	local stopped, stopTicks = runUntil(state, NEUTRAL, function(s)
		return s.vx == 0
	end)
	print(string.format("Arrêt         : %.2f s, %.1f studs de glisse", stopTicks * DT, stopped.x - startX))
	startX = state.x
	local turned, turnTicks = runUntil(state, LEFT, function(s)
		return s.vx <= -STATS.runSpeed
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
			"Demi-tour     : %.2f s pour repartir à pleine vitesse, %.1f studs de glisse (état final %s)",
			turnTicks * DT,
			farthest.x - startX,
			turned.name
		)
	)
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

do
	local state = runUntil(standing(0, 0), JUMP, function(s)
		return not s.grounded
	end)
	local _, ticks = runUntil(state, RUN_JUMP, function(s)
		return s.vx >= STATS.airMaxSpeed
	end)
	print(string.format("Air           : %.0f studs/s au plus, atteints en %.2f s depuis l'arrêt", STATS.airMaxSpeed, ticks * DT))
end

for _, platform in STAGE.platforms do
	if platform.passThrough then
		local x = (platform.rect.left + platform.rect.right) / 2
		local state = Movement.step(standing(x, platform.rect.top), DOWN, STATS, STAGE)
		local _, ticks = runUntil(state, NEUTRAL, function(s)
			return s.grounded
		end)
		print(string.format("Descente      : %s (%.0f studs) -> sol en %.2f s", platform.name, platform.rect.top, (ticks + 1) * DT))
	end
end
