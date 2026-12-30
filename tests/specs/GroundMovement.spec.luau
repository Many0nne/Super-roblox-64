-- Vérifie le déplacement au sol aux règles de la référence (issue #117) : départ, demi-tour, course, demi-tour de course, freinage,
-- marche, atterrissage, bords, touches alternées, et ce que chaque état laisse faire. Les durées attendues sont écrites en dur : ce sont
-- celles relevées, pas celles des stats.
return function(T, Loader)
	local loader = Loader.new()
	local Movement = loader:require("src/shared/Movement")
	local MovementConfig = loader:require("src/shared/MovementConfig")
	local KeyDirection = loader:require("src/shared/KeyDirection")
	local Characters = loader:require("src/shared/Characters")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Ejection = loader:require("src/shared/Combat/Ejection")

	local NOVICE = Characters.Novice
	local STATS = NOVICE.movement
	local DT = MovementConfig.TICK_DURATION
	local States = Movement.States
	local Slots = Moves.Slots
	-- Échelle : 5,2 studs pour 447 unités ; une vitesse en unités par image
	local UNIT = 5.2 / 447
	local SPEED = UNIT * 60

	-- Sol long et plat, avec une petite plateforme posée loin au-dessus pour les bords
	local STAGE = {
		platforms = {
			{ rect = { left = -1000, right = 1000, bottom = -10, top = 0 }, passThrough = false },
			{ rect = { left = 0, right = 40, bottom = 99, top = 100 }, passThrough = true },
		},
	}
	local LEDGE = STAGE.platforms[2].rect

	-- Cette méthode permet d'écrire les entrées d'un tick lorsqu'un scénario tient une direction.
	local function input(moveX: number, more: { [string]: any }?)
		local result: { [string]: any } = { moveX = moveX, run = true, jump = false, down = false }
		for key, value in more or {} do
			result[key] = value
		end
		return result
	end
	local NEUTRAL, RIGHT, LEFT = input(0), input(1), input(-1)
	local WALK = input(1, { run = false })

	-- Cette méthode permet de rejouer des entrées lorsqu'un test en suit l'effet ; `onTick` reçoit l'état et le tick (1 : le premier).
	local function run(state, held, ticks: number, onTick: ((any, number) -> ())?)
		for tick = 1, ticks do
			state = Movement.step(state, held, STATS, STAGE)
			if onTick then
				onTick(state, tick)
			end
		end
		return state
	end

	-- Cette méthode permet de poser un combattant au repos lorsqu'un scénario commence.
	local function standing(x: number?, y: number?, facing: number?)
		return run(Movement.newState(x or 0, y or 0, facing or 1, STATS, STAGE), NEUTRAL, 1)
	end

	-- Cette méthode permet de donner un combattant en pleine course vers la droite.
	local function running(x: number?)
		local state = run(standing(x), RIGHT, 30)
		T.expectEqual(state.name, States.Run)
		return state
	end

	T.describe("Sol : départ", function()
		T.it("part à pleine vitesse, tient 6 ticks, freine, puis court au 14e si la direction est tenue", function()
			for _, side in { 1, -1 } do
				run(standing(0, 0, side), input(side), 30, function(state, tick)
					local speed = state.vx * side / SPEED
					if tick < 14 then
						T.expectEqual(state.name, States.Dash, "tick " .. tick)
						T.expectNear(speed, 54 - 2.8 * math.max(tick - 6, 0), 0.01, "tick " .. tick)
					else
						T.expectEqual(state.name, States.Run, "tick " .. tick)
						T.expectNear(speed, 44, 0.01)
					end
				end)
			end
		end)

		T.it(
			"va à son terme quelle que soit la durée de l'appui, puis garde les trois quarts de son élan",
			function()
				local distance
				for held = 1, 13 do
					local state = run(standing(), RIGHT, held)
					local before
					state = run(state, NEUTRAL, 22 - held, function(after)
						T.expectEqual(after.name, States.Dash, held .. " ticks")
						before = after.vx
					end)
					state = run(state, NEUTRAL, 1)
					T.expectEqual(state.name, States.Idle)
					T.expectNear(state.vx, before * 0.75 - STATS.groundDeceleration * DT, 1e-9)
					state = run(state, NEUTRAL, 20)
					T.expectEqual(state.vx, 0)
					distance = distance or state.x
					T.expectNear(state.x, distance, 1e-9, held .. " ticks")
				end
				T.expectNear(distance / UNIT, 808, 1)
			end
		)

		T.it("demande un coup sec : une direction tenue ou inclinée doucement ne donne que la marche", function()
			local state = standing()
			for _, tilt in { 0.3, 0.5, 0.7, 1, 1 } do
				state = run(state, input(tilt), 1)
				T.expectEqual(state.name, States.Walk)
			end
			T.expectNear(state.vx, STATS.walkSpeed)
			-- Du repos au seuil en deux ticks : c'en est un ; juste sous le seuil, non
			T.expectEqual(run(run(standing(), input(0.3), 1), input(0.7), 1).name, States.Dash)
			T.expectEqual(run(standing(), input(0.69), 2).name, States.Walk)
			-- La touche de marche ne le donne jamais
			T.expectEqual(run(standing(), WALK, 5).name, States.Walk)
		end)

		T.it("ne se retourne pas dans ses 5 premiers ticks quand il part de l'arrêt, puis jusqu'au bout", function()
			-- `at` : tick du départ où la direction s'inverse d'un coup sec, tenue ensuite
			for at = 2, 23 do
				local state = run(standing(), RIGHT, 1)
				state = run(state, NEUTRAL, at - 2)
				local turned = false
				run(state, LEFT, 3, function(after)
					turned = turned or after.name == States.Turn
				end)
				T.expectEqual(turned, at >= 5, "inversé au tick " .. at)
			end
		end)

		T.it("repart du même côté sur un nouveau coup sec, seulement à la fin", function()
			for _, case in { { 10, false }, { 18, false }, { 20, true }, { 21, true } } do
				local state = run(run(standing(), RIGHT, 1), NEUTRAL, case[1] - 2)
				local restarted = false
				run(state, RIGHT, 2, function(after)
					restarted = restarted or (after.name == States.Dash and after.ticksInState == 0)
				end)
				T.expectEqual(restarted, case[2], "tick " .. case[1])
			end
		end)
	end)

	T.describe("Sol : demi-tour", function()
		T.it("freine 5 ticks sans se retourner, puis repart à pleine vitesse avant d'avoir perdu son élan", function()
			local state = run(standing(), RIGHT, 8)
			local before = state.vx
			state = run(state, LEFT, 5, function(after, tick)
				T.expectEqual(after.name, States.Turn)
				T.expectEqual(after.facing, 1)
				T.expectNear(after.vx, before - tick * STATS.groundDeceleration * DT, 1e-9, "élan gardé")
			end)
			T.expect(state.vx > 0, "glisse encore vers la droite")
			state = run(state, LEFT, 1)
			T.expectEqual(state.name, States.Dash)
			T.expectEqual(state.facing, -1)
			T.expectNear(state.vx, -STATS.dashSpeed)
			-- Il court au 14e tick de ce départ
			T.expectEqual(run(state, LEFT, 12).name, States.Dash)
			T.expectEqual(run(state, LEFT, 13).name, States.Run)
		end)

		T.it("se retourne seulement, en 11 ticks, sans coup sec ou si la direction n'est plus tenue", function()
			for _, held in { input(-1, { run = false }), input(-0.5) } do
				run(standing(), held, 14, function(state, tick)
					T.expectEqual(state.name, if tick < 12 then States.Turn else States.Walk, "tick " .. tick)
					T.expectEqual(state.facing, if tick < 6 then 1 else -1, "tick " .. tick)
				end)
			end
			local state = run(run(standing(), LEFT, 3), NEUTRAL, 8)
			T.expectEqual(state.name, States.Turn)
			state = run(state, NEUTRAL, 1)
			T.expectEqual(state.name, States.Idle)
			T.expectEqual(state.facing, -1)
			T.expectEqual(state.x, 0)
		end)

		T.it("fait un pas au repos avant de se retourner depuis la marche", function()
			local state = run(standing(), WALK, 20)
			state = run(state, input(-1, { run = false }), 1)
			T.expectEqual(state.name, States.Idle)
			T.expectEqual(run(state, input(-1, { run = false }), 1).name, States.Turn)
			-- D'un coup sec, il part aussitôt
			T.expectEqual(run(run(standing(), WALK, 20), LEFT, 1).name, States.Turn)
		end)

		T.it("donne un saut arrière avant que le regard se retourne, avant ensuite", function()
			for wait = 1, 9 do
				local state = run(standing(), LEFT, 1)
				state = run(state, if wait < 5 then LEFT else NEUTRAL, wait - 1)
				state = run(state, input(-1, { jump = true }), 1)
				T.expectEqual(state.name, States.JumpSquat)
				T.expectEqual(state.facing, if wait < 5 then 1 else -1, "saut au tick " .. wait + 1)
				state = run(state, input(-1, { jump = true }), 3)
				T.expectEqual(state.grounded, false)
				T.expect(state.vx < 0, "vers la direction tenue")
			end
		end)

		T.it("montre le pivot un peu avant que le regard change, jamais plus tôt", function()
			local shown = {}
			run(standing(), input(-0.5), 11, function(state, tick)
				shown[tick] = Movement.shownFacing(state, STATS)
			end)
			T.expectEqual(table.concat(shown, " "), "1 1 1 -1 -1 -1 -1 -1 -1 -1 -1")
		end)
	end)

	T.describe("Sol : course", function()
		T.it("freine 23 ticks une fois lâchée, sur 495 unités", function()
			local start = running()
			local state = run(start, NEUTRAL, 23, function(after, tick)
				T.expectEqual(after.name, States.Skid)
				T.expectNear(after.vx / SPEED, 44 - 1.875 * tick, 0.01)
			end)
			state = run(state, NEUTRAL, 1)
			T.expectEqual(state.name, States.Idle)
			T.expectEqual(state.vx, 0)
			T.expectNear((state.x - start.x) / UNIT, 495, 4)
			-- Stick sous le seuil de la course, ou touche de marche : pareil
			T.expectEqual(run(start, input(0.62), 1).name, States.Skid)
			T.expectEqual(run(start, input(0.63), 1).name, States.Run)
			T.expectEqual(run(start, WALK, 1).name, States.Skid)
		end)

		T.it("se retourne en 22 ticks, mené par l'animation, et reprend à pleine vitesse", function()
			local start = running()
			local farthest = start.x
			local state = run(start, LEFT, 22, function(after, tick)
				T.expectEqual(after.name, States.TurnRun)
				T.expectEqual(after.facing, if tick < 17 then 1 else -1, "tick " .. tick)
				T.expect(math.abs(after.vx) <= STATS.runSpeed, "tick " .. tick)
				farthest = math.max(farthest, after.x)
				if tick == 15 then
					T.expectEqual(after.x, farthest, "au plus loin")
				end
			end)
			T.expectNear(farthest - start.x, 792 / 4 * 1.12 * UNIT, 0.001)
			T.expectNear(state.x, start.x, 0.15)
			state = run(state, LEFT, 1)
			T.expectEqual(state.name, States.Run)
			T.expectNear(state.vx, -STATS.runSpeed)
		end)

		T.it("passe du demi-tour au freinage si la direction est lâchée une fois retourné, pas avant", function()
			local state = run(running(), LEFT, 1)
			state = run(state, NEUTRAL, 15, function(after)
				T.expectEqual(after.name, States.TurnRun)
			end)
			state = run(state, NEUTRAL, 1)
			T.expectEqual(state.name, States.Skid)
			T.expectEqual(state.facing, -1)
			T.expect(state.vx < 0)
			-- Ce freinage-là ne se retourne plus
			T.expectEqual(run(state, RIGHT, 1).name, States.Skid)
		end)

		T.it("devient un demi-tour de course dans ses 4 premiers ticks seulement", function()
			for wait = 1, 8 do
				local state = run(run(running(), NEUTRAL, wait), LEFT, 1)
				T.expectEqual(state.name, if wait <= 4 then States.TurnRun else States.Skid, wait .. " ticks")
			end
		end)

		T.it("laisse sauter depuis chaque état, regard gardé", function()
			for _, held in { RIGHT, NEUTRAL, LEFT } do
				local state = run(running(), held, 4)
				local facing = state.facing
				state = run(state, input(held.moveX, { jump = true }), 1)
				T.expectEqual(state.name, States.JumpSquat)
				T.expectEqual(run(state, input(held.moveX, { jump = true }), 3).facing, facing)
			end
		end)
	end)

	T.describe("Sol : marche", function()
		T.it(
			"marche à la vitesse que dose le stick, prise en un tick, rendue au repos dès qu'il est lâché",
			function()
				for _, tilt in { 0.3, 0.5, 0.69 } do
					local state = run(standing(), input(tilt), 1)
					T.expectNear(state.vx, STATS.walkSpeed * tilt)
				end
				local state = run(run(standing(), WALK, 10), input(0.3), 1)
				T.expectNear(state.vx, STATS.walkSpeed - 1.5 * SPEED, 0.01, "retombe à son rythme")
				T.expectEqual(run(state, NEUTRAL, 1).name, States.Idle)
			end
		)
	end)

	T.describe("Sol : atterrissage", function()
		-- Cette méthode permet de tomber jusqu'au sol, en chute rapide ou non, lorsqu'un test part de la réception.
		local function landing(fast: boolean, held: any?)
			local state = Movement.newState(0, 4, 1, STATS, STAGE)
			state = run(state, NEUTRAL, 1)
			for _ = 1, 60 do
				state = Movement.step(state, held or input(0, { down = fast }), STATS, STAGE)
				if state.grounded then
					return state
				end
			end
			error("jamais posé")
		end

		T.it("bloque 4 ticks, 8 après une chute rapide", function()
			for _, case in { { false, 4 }, { true, 8 } } do
				local state = landing(case[1])
				T.expectEqual(state.name, States.Land)
				state = run(state, RIGHT, case[2] - 1, function(after)
					T.expectEqual(after.name, States.Land)
					T.expectEqual(after.x, 0, "immobile")
				end)
				-- La direction pressée au début du blocage n'est plus un coup sec : il marche
				T.expectEqual(run(state, RIGHT, 1).name, States.Walk)
			end
		end)

		T.it(
			"part en course si la direction est donnée au plus 2 ticks avant la fin, et sert un saut en attente",
			function()
				local state = run(landing(false), NEUTRAL, 2)
				T.expectEqual(run(state, RIGHT, 2).name, States.Dash)
				state = run(landing(false), input(0, { jump = true }), 1)
				state = run(state, NEUTRAL, 2, function(after)
					T.expectEqual(after.name, States.Land)
				end)
				T.expectEqual(run(state, NEUTRAL, 1).name, States.JumpSquat)
			end
		)

		T.it("marche, sans repartir en course, quand la direction est tenue depuis l'air", function()
			T.expectEqual(run(landing(false, RIGHT), RIGHT, 20).name, States.Walk)
		end)
	end)

	T.describe("Sol : bords", function()
		-- Cette méthode permet de jouer un scénario vers le bord droit de la petite plateforme, et de dire s'il en tombe.
		local function falls(state, held): (boolean, any)
			state = run(state, held, 60)
			return not state.grounded or state.y < LEDGE.top, state
		end

		T.it("arrête la marche douce, la glisse du repos, le freinage et la fin d'un départ", function()
			local walking = standing(LEDGE.right - 2, LEDGE.top)
			local fell, state = falls(walking, input(0.5))
			T.expectEqual(fell, false, "marche douce")
			T.expectEqual(state.x, LEDGE.right)
			T.expectEqual(state.vx, 0)
			T.expectEqual(state.name, States.Idle)
			T.expectEqual(falls(walking, WALK), true, "poussée à fond")
			-- Départ : tombe avant le 14e tick, s'arrête après
			T.expectEqual(
				falls(run(standing(LEDGE.right - 5, LEDGE.top), RIGHT, 1), NEUTRAL),
				true,
				"début du départ"
			)
			T.expectEqual(
				falls(run(standing(LEDGE.right - 8.5, LEDGE.top), RIGHT, 1), NEUTRAL),
				false,
				"fin du départ"
			)
			-- Course : elle tombe ; lâchée, elle s'arrête
			local course = run(standing(LEDGE.right - 18, LEDGE.top), RIGHT, 26)
			T.expectEqual(course.name, States.Run)
			T.expectEqual(falls(course, RIGHT), true, "course")
			fell, state = falls(course, NEUTRAL)
			T.expectEqual(fell, false, "freinage")
			T.expectEqual(state.x, LEDGE.right)
		end)

		T.it("fait tomber pendant un demi-tour et un demi-tour de course", function()
			local turning = run(run(standing(LEDGE.right - 5.5, LEDGE.top), RIGHT, 8), LEFT, 6)
			T.expectEqual(turning.grounded, false, "demi-tour")
			local course = run(standing(LEDGE.right - 16, LEDGE.top), RIGHT, 29)
			T.expectEqual(course.name, States.Run)
			local lowest = LEDGE.top
			run(course, LEFT, 30, function(after)
				lowest = math.min(lowest, after.y)
			end)
			T.expect(lowest < LEDGE.top, "demi-tour de course")
		end)

		T.it("ne retient pas un combattant qui glisse dos au vide", function()
			local state = standing(LEDGE.right - 0.3, LEDGE.top, -1)
			state.vx = 30
			T.expectEqual(falls(state, NEUTRAL), true)
		end)
	end)

	T.describe("Sol : poussée d'une éjection (issue #112)", function()
		-- Cette méthode permet de jouer les mêmes touches avec et sans poussée restante, et de vérifier à chaque tick que seul l'élan
		-- suit les règles du sol : mêmes états, même élan, et une poussée qui s'use et s'ajoute au déplacement.
		local function compare(push: number, script: { { any } }): { [string]: boolean }
			local plain, pushed = standing(), standing()
			pushed.pushX = push
			local expected, drift, seen = push, 0, {}
			for _, step in script do
				for _ = 1, step[2] do
					plain = Movement.step(plain, step[1], STATS, STAGE)
					pushed = Movement.step(pushed, step[1], STATS, STAGE)
					expected = (Ejection.wear(expected, 0, true))
					drift += expected * DT
					local label = plain.name .. " " .. plain.groundTick
					T.expectEqual(pushed.name, plain.name)
					T.expectEqual(pushed.facing, plain.facing, label)
					T.expectNear(pushed.vx, plain.vx, 1e-9, label .. " : élan")
					T.expectNear(pushed.pushX, expected, 1e-9, label .. " : poussée")
					T.expectNear(pushed.x - plain.x, drift, 1e-6, label .. " : les deux s'ajoutent")
					T.expectNear((Movement.velocity(pushed)), plain.vx + expected, 1e-9, label)
					if expected ~= 0 then
						seen[plain.name] = true
					end
				end
			end
			return seen
		end

		T.it("laisse départ, demi-tour et course fixer l'élan seul, sans effacer la poussée", function()
			for _, push in { 60, -60 } do
				local seen = compare(push, { { RIGHT, 8 }, { LEFT, 20 }, { RIGHT, 40 } })
				T.expect(seen.Dash and seen.Turn, "poussée encore là au départ et au demi-tour")
				compare(push, { { RIGHT, 16 }, { NEUTRAL, 40 } })
				compare(push, { { LEFT, 8 }, { NEUTRAL, 20 } })
				compare(push, { { WALK, 10 }, { input(-0.5), 20 } })
			end
		end)

		T.it("laisse freinage et demi-tour de course faire de même", function()
			for _, held in { NEUTRAL, LEFT } do
				for _, push in { 60, -60 } do
					local plain, pushed = running(), running()
					pushed.pushX = push
					local first = Ejection.wear(push, 0, true)
					plain, pushed = run(plain, held, 1), run(pushed, held, 1)
					T.expectNear(pushed.vx, plain.vx, 1e-9)
					T.expectNear(pushed.pushX, first, 1e-9)
					T.expectNear(pushed.x - plain.x, first * DT, 1e-6)
				end
			end
		end)

		T.it("arrête l'élan au bord, puis tombe si la poussée l'y entraîne encore", function()
			local state = standing(LEDGE.right - 1, LEDGE.top)
			state.pushX = 60
			local stopped = nil
			run(state, NEUTRAL, 20, function(after)
				if after.x == LEDGE.right then
					stopped = after
				end
				state = after
			end)
			T.expect(stopped ~= nil and stopped.pushX > 0, "arrêté un tick, poussée gardée")
			T.expectEqual(stopped.vx, 0)
			T.expect(state.y < LEDGE.top, "puis entraîné dans le vide")
			-- Trop faible pour l'y mener, ou vers le stage : il reste
			for _, case in { { LEDGE.right - 10, 30 }, { LEDGE.right, -30 } } do
				local held = standing(case[1], LEDGE.top)
				held.pushX = case[2]
				T.expectEqual(run(held, NEUTRAL, 60).grounded, true, "poussée de " .. case[2])
			end
		end)

		T.it("tombe quand la poussée l'emporte dans son dos, même en départ vers le stage", function()
			local state = standing(LEDGE.right - 0.5, LEDGE.top, -1)
			state.pushX = 90
			local fell = false
			run(state, LEFT, 6, function(after)
				fell = fell or not after.grounded
			end)
			T.expectEqual(fell, true)
		end)
	end)

	T.describe("Sol : touches alternées", function()
		-- Cette méthode permet d'alterner gauche et droite tous les `period` ticks lorsqu'un test compte les départs : `gap` ticks de blanc
		-- avant chaque changement, ou `-gap` ticks où les deux touches sont tenues. Retourne les départs, et l'étendue parcourue.
		local function alternate(period: number, gap: number, first: number)
			local keys, state = KeyDirection.new(), standing()
			local starts, low, high = 0, 0, 0
			for tick = 0, period * 20 - 1 do
				local index, phase = tick // period, tick % period
				local side = if index % 2 == 0 then first else -first
				local held = { [side] = phase < period - gap, [-side] = gap < 0 and index > 0 and phase < -gap }
				local pressed = if phase == 0 then side else 0
				local moveX, heldX = KeyDirection.read(keys, held[-1] == true, held[1] == true, pressed)
				state = Movement.step(state, input(moveX, { heldX = heldX }), STATS, STAGE)
				if state.name == States.Dash and state.ticksInState == 0 then
					starts += 1
				end
				low, high = math.min(low, state.x), math.max(high, state.x)
			end
			return starts, high - low
		end

		T.it(
			"donne un départ à chaque changement et reste sur place, avec ou sans blanc, touches qui se chevauchent",
			function()
				for _, period in { 6, 7, 8, 9, 10, 12 } do
					for gap = -3, 3 do
						for _, first in { 1, -1 } do
							local starts, width = alternate(period, gap, first)
							local label =
								string.format("tous les %d ticks, blanc de %d, d'abord %d", period, gap, first)
							T.expectEqual(starts, 20, label)
							T.expect(width < 9.5, string.format("%s : %.1f studs", label, width))
						end
					end
				end
			end
		)

		T.it("donne un départ à chaque changement quand le rythme est irrégulier", function()
			local seed = 117
			-- Cette méthode permet de tirer un entier entre deux bornes, le même à chaque lancement des tests.
			local function draw(low: number, high: number): number
				seed = (seed * 1103515245 + 12345) % 2147483648
				return low + (seed // 65536) % (high - low + 1)
			end
			for _ = 1, 40 do
				local keys, state, side = KeyDirection.new(), standing(), 1
				local low, high = 0, 0
				for change = 1, 30 do
					local length, gap, starts = draw(6, 12), draw(0, 3), 0
					for tick = 0, length - 1 do
						local down = tick < length - gap
						local pressed = if tick == 0 then side else 0
						local moveX, heldX = KeyDirection.read(keys, down and side < 0, down and side > 0, pressed)
						state = Movement.step(state, input(moveX, { heldX = heldX }), STATS, STAGE)
						if state.name == States.Dash and state.ticksInState == 0 then
							starts += 1
						end
						low, high = math.min(low, state.x), math.max(high, state.x)
					end
					T.expectEqual(starts, 1, "changement " .. change)
					side = -side
				end
				T.expect(high - low < 30, string.format("%.1f studs", high - low))
			end
		end)

		T.it("ne dérive pas tous les 16 ticks : la course a commencé, il fait un demi-tour de course", function()
			local starts, width = alternate(16, 0, 1)
			T.expectEqual(starts, 1)
			T.expect(width < 14, width .. " studs")
			starts, width = alternate(16, 3, 1)
			T.expectEqual(starts, 20)
			T.expect(width < 10, width .. " studs")
		end)

		T.it(
			"suit la dernière touche pressée, revient à l'autre si elle est encore tenue, et retient un appui très bref",
			function()
				local keys = KeyDirection.new()
				T.expectEqual((KeyDirection.read(keys, false, true, 1)), 1)
				T.expectEqual((KeyDirection.read(keys, true, true, -1)), -1)
				T.expectEqual((KeyDirection.read(keys, true, true, 0)), -1)
				T.expectEqual((KeyDirection.read(keys, false, true, 0)), 1)
				for tick = 1, 5 do
					local direction, held = KeyDirection.read(keys, false, false, 0)
					T.expectEqual(direction, 0)
					T.expectEqual(held, if tick <= MovementConfig.KEY_LINGER_TICKS then 1 else 0)
				end
				T.expectEqual((KeyDirection.read(keys, false, false, -1)), -1, "relâchée avant d'être lue")
				T.expectEqual((KeyDirection.read(keys, false, false, 0)), 0)
			end
		)
	end)

	T.describe("Sol : ce que chaque état laisse faire", function()
		-- Cette méthode permet de créer un combattant complet au repos.
		local function fighter()
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			return Fighter.step(state, NEUTRAL, NOVICE, STAGE)
		end

		-- Cette méthode permet de rejouer des entrées sur un combattant complet.
		local function play(state, held, ticks: number)
			for _ = 1, ticks do
				state = Fighter.step(state, held, NOVICE, STAGE)
			end
			return state
		end

		-- États de départ, et ce qu'ils donnent au tick suivant pour une attaque, un bouclier, une saisie, un spécial neutre et bas
		local dash = play(fighter(), input(1, { tapX = 1 }), 1)
		local course = play(fighter(), RIGHT, 30)
		local cases = {
			{ "départ, début", play(dash, RIGHT, 1), RIGHT, Slots.SmashForward, true, true, false },
			{ "départ", play(dash, RIGHT, 7), RIGHT, Slots.DashAttack, true, true, false },
			{ "départ lâché", play(dash, NEUTRAL, 9), NEUTRAL, Slots.DashAttack, true, true, false },
			{ "fin du départ", play(dash, NEUTRAL, 19), NEUTRAL, nil, true, false, false },
			{ "course", course, RIGHT, Slots.DashAttack, true, true, false },
			{ "demi-tour, début", play(play(dash, RIGHT, 7), LEFT, 2), LEFT, Slots.SmashForward, true, false, false },
			{ "demi-tour, retourné", play(fighter(), input(-0.5), 7), NEUTRAL, Slots.GroundNeutral, true, true, true },
			{ "freinage", play(course, NEUTRAL, 3), NEUTRAL, nil, false, false, false },
			{ "demi-tour de course", play(course, LEFT, 3), LEFT, nil, false, false, false },
			{ "marche", play(fighter(), input(0.5), 5), input(0.5), Slots.TiltForward, true, true, true },
		}

		T.it("suit la règle de la référence dans chaque état", function()
			for _, case in cases do
				local label, state, held = case[1], case[2], case[3]
				-- Cette méthode permet de presser une touche en plus de la direction tenue.
				local function press(more)
					return Fighter.step(state, input(held.moveX, more), NOVICE, STAGE)
				end
				T.expectEqual(press({ attack = true }).moveId, case[4], label .. " : attaque")
				local guards = case[5]
				T.expectEqual(press({ grab = true }).moveId, if guards then Slots.Grab else nil, label .. " : saisie")
				T.expectEqual(press({ shield = true }).name == Fighter.States.Shield, guards, label .. " : bouclier")
				local neutral = press({ special = true }).moveId
				T.expectEqual(neutral, if case[6] then Slots.SpecialNeutral else nil, label .. " : spécial neutre")
				local down = press({ special = true, down = true }).moveId
				T.expectEqual(down, if case[7] then Slots.SpecialDown else nil, label .. " : spécial bas")
				T.expectEqual(press({ jump = true }).name, States.JumpSquat, label .. " : saut")
			end
		end)

		T.it("retient une attaque pressée trop tôt dans un demi-tour et la donne une fois retourné", function()
			local state = play(fighter(), input(-0.5), 3)
			state = Fighter.step(state, input(-0.5, { attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, nil)
			state = play(state, input(-0.5), 2)
			T.expectEqual(state.moveId, Slots.TiltForward)
			T.expectEqual(state.body.facing, -1)
		end)

		T.it("roule devant lui quand le bouclier est pressé au tout début d'un départ", function()
			for wait, rolls in { [1] = true, [2] = true, [3] = false, [6] = false } do
				local state = play(dash, RIGHT, wait - 1)
				state = Fighter.step(state, input(1, { shield = true }), NOVICE, STAGE)
				T.expectEqual(state.name, Fighter.States.Shield, "le serveur voit d'abord le bouclier")
				state = Fighter.step(state, input(1, { shield = true }), NOVICE, STAGE)
				T.expectEqual(state.moveId == Slots.DodgeRoll, rolls, wait .. " ticks")
				if rolls then
					T.expect(play(state, NEUTRAL, 10).body.x > state.body.x, "vers l'avant")
				end
			end
		end)

		T.it("ne part pas en course avec une direction déjà tenue à l'apparition (revue de #122)", function()
			for _, side in { 1, -1 } do
				local held = input(side)
				-- Une réapparition ou un changement de personnage repartent d'un état neuf
				for _, character in { Characters.Novice, Characters.Chud } do
					local state = Fighter.newState(0, 0, 1, character, STAGE)
					local seen = {}
					for _ = 1, 40 do
						state = Fighter.step(state, held, character, STAGE)
						seen[state.name] = true
					end
					T.expectEqual(seen.Dash, nil, character.id)
					T.expectEqual(state.name, States.Walk)
					-- Relâchée puis redonnée, elle vaut un coup sec
					state = Fighter.step(state, NEUTRAL, character, STAGE)
					T.expectEqual(Fighter.step(state, held, character, STAGE).name, States.Dash)
				end
				-- Apparu en l'air, il marche en se posant
				local state = run(Movement.newState(0, 6, 1, STATS, STAGE), held, 60)
				T.expectEqual(state.name, States.Walk)
			end
		end)

		T.it("ne prend pas pour un coup sec une direction tenue pendant un coup, une pause ou un bouclier", function()
			local state = Fighter.step(fighter(), input(0, { attack = true }), NOVICE, STAGE)
			state = play(state, RIGHT, Moves.duration(NOVICE.moves.GroundNeutral) + 3)
			T.expectEqual(state.name, States.Walk)
			local frozen = Fighter.freeze(fighter(), 8)
			T.expectEqual(play(frozen, RIGHT, 9).name, States.Walk)
			local guarded = play(fighter(), input(0, { shield = true }), 5)
			guarded = play(guarded, NEUTRAL, 3)
			T.expectEqual(play(guarded, RIGHT, 12).name, States.Walk)
		end)

		T.it("reprend du repos après un coup lancé en course", function()
			local state = Fighter.step(course, input(1, { attack = true }), NOVICE, STAGE)
			state = play(state, NEUTRAL, Moves.duration(NOVICE.moves.DashAttack))
			T.expectEqual(state.name, States.Idle)
			T.expectEqual(state.body.ground, States.Idle)
		end)
	end)
end
