-- Vérifie le relevé d'inertie (Shared.InertiaMeter) en lui faisant suivre un corps dont les vitesses sont écrites :
-- mise en vitesse, arrêt, demi-tour avec et sans pause, passage en l'air, et reprise après une rupture.
return function(T, Loader)
	local loader = Loader.new()
	local InertiaMeter = loader:require("src/shared/InertiaMeter")
	local Movement = loader:require("src/shared/Movement")
	local MovementConfig = loader:require("src/shared/MovementConfig")
	local Characters = loader:require("src/shared/Characters")

	local STATS = Characters.Novice.movement
	local STAGE =
		{ platforms = { { rect = { left = -500, right = 500, bottom = -10, top = 0 }, passThrough = false } } }
	local DT = MovementConfig.TICK_DURATION
	local QUIET = 12

	-- Cette méthode permet de faire suivre au relevé un corps dont le test écrit la vitesse à chaque tick ; `air` : premier et dernier
	-- tick en l'air, `squat` : tick où il prépare son saut. Retourne les mesures dans l'ordre et le dernier état.
	local function record(speeds: { number }, air: { number }?, squat: number?, meter: any?, from: any?)
		local used = meter or InertiaMeter.new(QUIET)
		local state = from or Movement.newState(-30, 0, 1, STATS, STAGE)
		local events = {}
		for tick, vx in speeds do
			local after = table.clone(state)
			after.vx = vx
			after.x = state.x + vx * DT
			after.grounded = not (air and tick >= air[1] and tick <= air[2])
			after.name = if tick == squat then Movement.States.JumpSquat else Movement.States.Idle
			for _, event in InertiaMeter.push(used, state, after) do
				table.insert(events, event)
			end
			state = after
		end
		return events, state
	end

	-- Cette méthode permet d'écrire une suite de vitesses lorsqu'un test enchaîne des rampes : { vitesse visée, ticks }, linéaires.
	local function ramps(steps: { { number } }): { number }
		local speeds, current = {}, 0
		for _, step in steps do
			local from = current
			for index = 1, step[2] do
				current = from + (step[1] - from) * index / step[2]
				table.insert(speeds, current)
			end
		end
		return speeds
	end

	T.describe("InertiaMeter", function()
		T.it("relève la mise en vitesse puis l'arrêt, au tick près", function()
			local events = record(ramps({ { 24, 12 }, { 24, 40 }, { 0, 10 }, { 0, 20 } }))
			T.expectEqual(#events, 2)
			local start, stop = events[1], events[2]
			T.expectEqual(start.kind, "speed")
			T.expectEqual(start.grounded, true)
			T.expectEqual(start.fromVx, 0)
			T.expectNear(start.toVx, 24)
			T.expectEqual(start.ticks, 12)
			T.expectEqual(start.lostTicks, nil, "pas d'élan à perdre en partant de l'arrêt")
			T.expectEqual(start.cut, false)

			T.expectNear(stop.fromVx, 24)
			T.expectEqual(stop.toVx, 0)
			T.expectEqual(stop.ticks, 10)
			T.expectEqual(stop.lostTicks, stop.ticks)
			T.expect(stop.distance > 0, "glisse dans le sens de la course")
			T.expectNear(stop.slide, stop.distance)
		end)

		T.it("relève un demi-tour en une seule mesure, avec le temps de perte de l'élan", function()
			local events = record(ramps({ { 24, 12 }, { 24, 20 }, { 0, 8 }, { -24, 12 }, { -24, 20 } }))
			T.expectEqual(#events, 2)
			local turn = events[2]
			T.expectNear(turn.fromVx, 24)
			T.expectNear(turn.toVx, -24)
			T.expectEqual(turn.lostTicks, 8, "ticks jusqu'à la perte de l'élan")
			T.expectEqual(turn.ticks, 20)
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
			local events = record(ramps({ { 6, 3 }, { 0, 3 }, { 0, 20 } }))
			T.expectEqual(#events, 2)
			T.expectEqual(events[1].fromVx, 0)
			T.expectNear(events[1].toVx, 6)
			T.expectEqual(events[1].ticks, 3)
			T.expectEqual(events[2].toVx, 0)
		end)

		-- Course, saut préparé au tick 41 et décollé au 44, frottement en l'air, posé au 90
		local JUMP = ramps({ { 24, 12 }, { 24, 31 }, { 19, 20 }, { 19, 60 } })

		T.it("relève l'élan d'un saut en course : à l'appui, au décollage, à l'atterrissage", function()
			local events = record(JUMP, { 44, 89 }, 41)
			local air, airChange = nil, nil
			for _, event in events do
				if event.kind == "air" then
					T.expectEqual(air, nil, "un seul passage en l'air")
					air = event
				elseif not event.grounded then
					airChange = airChange or event
				end
			end
			T.expect(air ~= nil, "passage en l'air relevé")
			T.expectNear(air.pressVx, 24)
			T.expectNear(air.takeoffVx, 24)
			T.expectNear(air.landingVx, 19)
			-- Le tick du décollage compte en l'air, celui de l'atterrissage non
			T.expectEqual(air.ticks, 46)
			T.expect(airChange ~= nil, "changement de vitesse en l'air relevé")
			T.expectNear(airChange.fromVx, 24)
		end)

		T.it("coupe la mesure en cours au décollage", function()
			local events = record(ramps({ { 24, 12 } }), { 6, 12 }, 3)
			T.expectEqual(events[1].kind, "speed")
			T.expectEqual(events[1].grounded, true)
			T.expectEqual(events[1].cut, true)
		end)

		T.it("repart de zéro quand la suite des états est rompue", function()
			local meter = InertiaMeter.new(QUIET)
			local events = record(ramps({ { 8, 4 } }), nil, nil, meter)
			T.expectEqual(#events, 0, "mise en vitesse encore en cours")
			-- Autre personnage : son premier tick ne prolonge pas la mesure du précédent
			local other = Movement.newState(10, 0, -1, STATS, STAGE)
			events = record(ramps({ { -24, 12 }, { -24, 20 } }), nil, nil, meter, other)
			T.expectEqual(#events, 1)
			T.expectEqual(events[1].fromVx, 0)
			T.expectNear(events[1].toVx, -24)
		end)

		T.it("écrit chaque mesure en une ligne", function()
			local events = record(ramps({ { 24, 12 }, { 24, 20 }, { 0, 8 }, { -24, 12 }, { -24, 60 } }), { 70, 95 }, 67)
			for _, event in events do
				local line = InertiaMeter.describe(event, DT)
				T.expect(#line > 0 and not string.find(line, "nan"), "ligne lisible : " .. line)
				local expected = if event.kind == "air" then "au décollage" else "studs/s en"
				T.expect(string.find(line, expected, 1, true) ~= nil, line)
			end
			local turn = InertiaMeter.describe(events[2], DT)
			T.expect(string.find(turn, "élan perdu", 1, true) ~= nil, "temps de perte de l'élan : " .. turn)
		end)
	end)
end
