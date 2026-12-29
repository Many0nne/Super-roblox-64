-- Vérifie le relevé d'inertie (Shared.InertiaMeter) en lui faisant suivre la simulation du premier personnage :
-- mise en vitesse, arrêt, demi-tour avec et sans pause, passage en l'air, et reprise après une rupture.
return function(T, Loader)
	local loader = Loader.new()
	local InertiaMeter = loader:require("src/shared/InertiaMeter")
	local Movement = loader:require("src/shared/Movement")
	local MovementConfig = loader:require("src/shared/MovementConfig")
	local Characters = loader:require("src/shared/Characters")
	local Stages = loader:require("src/shared/Stages")

	-- Stats propres au test : le relevé se vérifie sur un personnage à inertie, sans départ de course instantané
	local STATS = table.clone(Characters.Novice.movement)
	for key, value in
		{
			dashSpeed = 0,
			jumpDriftSpeed = 0,
			airJumpRelaunchSpeed = 0,
			jumpSquatDeceleration = 0,
			runSpeed = 24,
			airMaxSpeed = 19,
			walkSpeed = 10,
			groundAcceleration = 120,
			groundDeceleration = 120,
			turnDeceleration = 180,
		}
	do
		STATS[key] = value
	end
	local STAGE = Stages.Test
	local DT = MovementConfig.TICK_DURATION
	local QUIET = 12

	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false }
	local RIGHT = { moveX = 1, run = true, jump = false, down = false }
	local LEFT = { moveX = -1, run = true, jump = false, down = false }
	local RUN_JUMP = { moveX = 1, run = true, jump = true, down = false }

	-- Cette méthode permet de rejouer un scénario (suite d'entrées tenues un nombre de ticks) en le faisant suivre
	-- par un relevé lorsqu'un test en attend les mesures ; retourne les mesures dans l'ordre et l'état final.
	local function record(stats, steps: { { input: any, ticks: number } }, meter: any?, from: any?)
		local used = meter or InertiaMeter.new(QUIET)
		local state = from or Movement.step(Movement.newState(-30, 0, 1, stats, STAGE), NEUTRAL, stats, STAGE)
		local events = {}
		for _, step in steps do
			for _ = 1, step.ticks do
				local before = state
				state = Movement.step(state, step.input, stats, STAGE)
				for _, event in InertiaMeter.push(used, before, state) do
					table.insert(events, event)
				end
			end
		end
		return events, state
	end

	-- Cette méthode permet de calculer le nombre de ticks qu'il faut pour gagner ou perdre une vitesse à un taux
	-- constant lorsqu'un test compare une durée relevée à celle des stats.
	local function ticksFor(speed: number, rate: number): number
		return math.ceil(speed / (rate * DT) - 1e-9)
	end

	T.describe("InertiaMeter", function()
		T.it("relève la mise en vitesse puis l'arrêt, au tick près", function()
			local events = record(STATS, { { input = RIGHT, ticks = 60 }, { input = NEUTRAL, ticks = 60 } })
			T.expectEqual(#events, 2)
			local start, stop = events[1], events[2]
			T.expectEqual(start.kind, "speed")
			T.expectEqual(start.grounded, true)
			T.expectEqual(start.fromVx, 0)
			T.expectNear(start.toVx, STATS.runSpeed)
			T.expectEqual(start.ticks, ticksFor(STATS.runSpeed, STATS.groundAcceleration))
			T.expectEqual(start.lostTicks, nil, "pas d'élan à perdre en partant de l'arrêt")
			T.expectEqual(start.cut, false)

			T.expectNear(stop.fromVx, STATS.runSpeed)
			T.expectEqual(stop.toVx, 0)
			T.expectEqual(stop.ticks, ticksFor(STATS.runSpeed, STATS.groundDeceleration))
			T.expectEqual(stop.lostTicks, stop.ticks)
			T.expect(stop.distance > 0, "glisse dans le sens de la course")
			T.expectNear(stop.slide, stop.distance)
		end)

		T.it("relève un demi-tour en une seule mesure, avec le temps de perte de l'élan", function()
			local events = record(STATS, { { input = RIGHT, ticks = 60 }, { input = LEFT, ticks = 90 } })
			T.expectEqual(#events, 2)
			local turn = events[2]
			T.expectNear(turn.fromVx, STATS.runSpeed)
			T.expectNear(turn.toVx, -STATS.runSpeed)
			local lost = ticksFor(STATS.runSpeed, STATS.turnDeceleration)
			T.expectEqual(turn.lostTicks, lost, "ticks jusqu'à la perte de l'élan")
			-- Le tick où l'élan est perdu peut déjà repartir dans l'autre sens : un tick d'écart au plus
			local expected = lost + ticksFor(STATS.runSpeed, STATS.groundAcceleration)
			T.expect(math.abs(turn.ticks - expected) <= 1, string.format("%d ticks, attendu %d", turn.ticks, expected))
			T.expect(turn.slide > 0, "glisse d'abord dans le sens de la course")
			T.expect(turn.distance < turn.slide, "puis revient")
		end)

		T.it("compte dans la mesure un palier plus court que le délai de fin", function()
			-- Vitesses successives d'un corps qui s'arrête 3 ticks avant de repartir : une seule mesure
			local meter = InertiaMeter.new(QUIET)
			local base = Movement.newState(0, 0, 1, STATS, STAGE)
			local speeds = { 6, 3, 0, 0, 0, 0, -3, -6 }
			local previous = table.clone(base)
			previous.vx = 9
			local events = {}
			for _, vx in speeds do
				local current = table.clone(previous)
				current.vx = vx
				current.x = previous.x + vx / 60
				for _, event in InertiaMeter.push(meter, previous, current) do
					table.insert(events, event)
				end
				previous = current
			end
			for _ = 1, QUIET do
				for _, event in InertiaMeter.push(meter, previous, previous) do
					table.insert(events, event)
				end
			end
			T.expectEqual(#events, 1)
			T.expectEqual(events[1].ticks, #speeds, "les ticks du palier sont comptés")
			T.expectEqual(events[1].lostTicks, 3)
			T.expectEqual(events[1].toVx, -6)
		end)

		T.it("sépare une mise en vitesse interrompue de l'arrêt qui la suit", function()
			local events = record(STATS, { { input = RIGHT, ticks = 3 }, { input = NEUTRAL, ticks = 40 } })
			T.expectEqual(#events, 2)
			T.expectEqual(events[1].fromVx, 0)
			T.expectNear(events[1].toVx, 3 * STATS.groundAcceleration * DT)
			T.expectEqual(events[1].ticks, 3)
			T.expectEqual(events[2].toVx, 0)
		end)

		T.it("relève l'élan d'un saut en course : à l'appui, au décollage, à l'atterrissage", function()
			local events = record(STATS, { { input = RIGHT, ticks = 60 }, { input = RUN_JUMP, ticks = 90 } })
			local air = nil
			for _, event in events do
				if event.kind == "air" then
					T.expectEqual(air, nil, "un seul passage en l'air")
					air = event
				end
			end
			T.expect(air ~= nil, "passage en l'air relevé")
			T.expectNear(air.pressVx, STATS.runSpeed)
			T.expectNear(air.takeoffVx, STATS.runSpeed)
			T.expect(air.landingVx > 0 and air.landingVx <= STATS.runSpeed, "élan gardé à l'atterrissage")
			-- Le saut haut dure près d'une seconde
			T.expect(air.ticks * DT > 0.6 and air.ticks * DT < 1.4, string.format("%.2f s en l'air", air.ticks * DT))

			-- Le freinage de l'élan en l'air est une mesure à part, comptée en l'air
			local airChange = nil
			for _, event in events do
				if event.kind == "speed" and not event.grounded then
					airChange = airChange or event
				end
			end
			T.expect(airChange ~= nil, "changement de vitesse en l'air relevé")
			T.expectNear(airChange.fromVx, STATS.runSpeed)
		end)

		T.it("coupe la mesure en cours au décollage", function()
			-- Saut pris pendant la mise en vitesse : la mesure au sol s'arrête au décollage
			local events =
				record(STATS, { { input = RIGHT, ticks = 2 }, { input = RUN_JUMP, ticks = STATS.jumpSquatTicks + 2 } })
			T.expect(#events >= 1, "une mesure au moins")
			T.expectEqual(events[1].kind, "speed")
			T.expectEqual(events[1].grounded, true)
			T.expectEqual(events[1].cut, true)
		end)

		T.it("repart de zéro quand la suite des états est rompue", function()
			local meter = InertiaMeter.new(QUIET)
			local events, state = record(STATS, { { input = RIGHT, ticks = 4 } }, meter)
			T.expectEqual(#events, 0, "mise en vitesse encore en cours")
			-- Autre personnage : son premier tick ne prolonge pas la mesure du précédent
			local other = Movement.newState(10, 0, -1, STATS, STAGE)
			events = record(STATS, { { input = LEFT, ticks = 60 } }, meter, other)
			T.expectEqual(#events, 1)
			T.expectEqual(events[1].fromVx, 0)
			T.expectNear(events[1].toVx, -STATS.runSpeed)
			T.expect(state.vx > 0, "le premier personnage courait vers la droite")
		end)

		T.it("écrit chaque mesure en une ligne", function()
			local events = record(STATS, {
				{ input = RIGHT, ticks = 60 },
				{ input = LEFT, ticks = 60 },
				{ input = { moveX = -1, run = true, jump = true, down = false }, ticks = 90 },
			})
			for _, event in events do
				local line = InertiaMeter.describe(event, DT)
				T.expect(#line > 0 and not string.find(line, "nan"), "ligne lisible : " .. line)
				if event.kind == "air" then
					T.expect(string.find(line, "au décollage", 1, true) ~= nil, line)
				else
					T.expect(string.find(line, "studs/s en", 1, true) ~= nil, line)
				end
			end
			local turn = InertiaMeter.describe(events[2], DT)
			T.expect(
				string.find(turn, "élan perdu", 1, true) ~= nil,
				"le demi-tour donne le temps de perte de l'élan : " .. turn
			)
		end)
	end)
end
