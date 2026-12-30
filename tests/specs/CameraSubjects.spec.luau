-- Vérifie qui la caméra cadre : repos d'un combattant, point de sortie d'un éjecté, et combattant remplacé ou absent.
return function(T, Loader)
	local loader = Loader.new()
	local CameraSubjects = loader:require("src/shared/CameraSubjects")
	local CameraFraming = loader:require("src/shared/CameraFraming")
	local CONFIG = loader:require("src/shared/CameraConfig")
	local BOUNDS = { left = -70, right = 70, bottom = -25, top = 55 }

	-- Cette méthode permet de décrire un combattant vu à une image lorsqu'un test en place un.
	local function seen(x: number, y: number, busy: boolean?)
		return { x = x, y = y, facing = 1, busy = busy == true }
	end

	-- Cette méthode permet de faire passer une image lorsqu'un test suit des combattants dans le temps.
	local function update(memory, now: number, sightings, absences)
		return CameraSubjects.update(memory, sightings, absences or {}, now, CONFIG)
	end

	-- Cette méthode permet de donner le cadre visé lorsqu'un test juge ce que la caméra montre.
	local function frameOf(subjects)
		return CameraFraming.computeTarget(subjects, BOUNDS, 16 / 9, CONFIG)
	end

	-- Cette méthode permet de vérifier que deux cadres sont les mêmes lorsque la caméra ne doit pas bouger.
	local function expectSameFrame(actual, expected)
		for _, axis in { "x", "y", "halfHeight" } do
			T.expectNear(actual[axis], expected[axis])
		end
	end

	T.describe("CameraSubjects.update, repos", function()
		T.it("tient un combattant pour au repos après le délai, et plus dès qu'il bouge", function()
			local memory = CameraSubjects.newMemory()
			-- Cette méthode permet de lire si le combattant est au repos lorsqu'il est vu en `x` à l'heure `now`.
			local function resting(now: number, x: number): boolean
				return update(memory, now, { a = seen(x, 3) })[1].resting
			end
			T.expectEqual(resting(0, 0), false)
			T.expectEqual(resting(CONFIG.REST_DELAY - 0.1, 0.05), false)
			T.expectEqual(resting(CONFIG.REST_DELAY, 0), true)
			T.expectEqual(resting(CONFIG.REST_DELAY + 0.1, 1), false)
			T.expectEqual(resting(2 * CONFIG.REST_DELAY, 1), false)
			T.expectEqual(resting(2 * CONFIG.REST_DELAY + 0.2, 1), true)
		end)

		T.it("ne tient pas pour au repos un combattant immobile mais occupé", function()
			local memory = CameraSubjects.newMemory()
			for now = 0, 5 do
				T.expectEqual(update(memory, now, { a = seen(0, 3, true) })[1].resting, false)
			end
		end)
	end)

	T.describe("CameraSubjects.update, éjection", function()
		T.it("garde le point de sortie du serveur, même vu avec 0,1 à 0,3 s de retard", function()
			-- Éjecté à 250 studs/s depuis x = 40 : le serveur le sort à x = 100. Le client le voit encore loin derrière, souvent
			-- dans la zone de suivi, quand le tag tombe
			local speed, exit = 250, { x = 100, y = 20 }
			for _, delay in { 0.1, 0.2, 0.3 } do
				local memory = CameraSubjects.newMemory()
				local outAt = 60 / speed
				local now = 0
				while now < outAt do
					local x = math.max(40, 40 + speed * (now - delay))
					update(memory, now, { a = seen(x, 20), b = seen(0, 3) })
					now += 1 / 60
				end
				local label = string.format("retard de %.1f s", delay)
				local gone = { a = { exit = exit, left = false } }
				local held = update(memory, now + 0.5, { b = seen(0, 3) }, gone)
				T.expectEqual(#held, 2)
				local frame = frameOf(held)
				T.expect(
					frame.x + frame.halfHeight * 16 / 9 > BOUNDS.right,
					label .. " : point de sortie hors de l'image"
				)
				local after = update(memory, now + CONFIG.EXIT_HOLD, { b = seen(0, 3) }, gone)
				T.expectEqual(#after, 1)
				T.expectEqual(memory.tracks.a, nil)
			end
		end)

		T.it("prend le point de sortie même s'il arrive après le retrait du tag", function()
			local memory = CameraSubjects.newMemory()
			update(memory, 0, { a = seen(60, 20), b = seen(0, 3) })
			update(memory, 0.02, { b = seen(0, 3) }, { a = { left = false } })
			local gone = { a = { exit = { x = -100, y = 5 }, left = false } }
			T.expect(frameOf(update(memory, 0.04, { b = seen(0, 3) }, gone)).x < 0, "cadre du côté de la sortie")
		end)
	end)

	T.describe("CameraSubjects.update, absence", function()
		T.it("ne bouge pas quand un joueur seul change de personnage", function()
			local memory = CameraSubjects.newMemory()
			local before = frameOf(update(memory, 0, { a = seen(30, 3) }))
			for _, now in { 0.02, 0.5, 2.5 } do
				expectSameFrame(frameOf(update(memory, now, {}, { a = { left = false } })), before)
			end
			local after = frameOf(update(memory, 2.6, { a = seen(30, 3) }))
			expectSameFrame(after, before)
		end)

		T.it("ne bouge pas quand un seul des deux combattants change de personnage", function()
			local memory = CameraSubjects.newMemory()
			local before = frameOf(update(memory, 0, { a = seen(-20, 3), b = seen(20, 3) }))
			local during = update(memory, 0.5, { b = seen(20, 3) }, { a = { left = false } })
			T.expectEqual(#during, 2)
			expectSameFrame(frameOf(during), before)
		end)

		T.it("garde le dernier cadre entre la sortie d'un joueur seul et son retour", function()
			local memory = CameraSubjects.newMemory()
			update(memory, 0, { a = seen(80, 20) })
			local gone = { a = { exit = { x = 101, y = 20 }, left = false } }
			local held = frameOf(update(memory, 0.1, {}, gone))
			expectSameFrame(frameOf(update(memory, 1.3, {}, gone)), held)
		end)

		T.it("oublie aussitôt un joueur qui quitte la partie", function()
			local memory = CameraSubjects.newMemory()
			update(memory, 0, { a = seen(10, 3), b = seen(0, 3) })
			T.expectEqual(#update(memory, 0.02, { b = seen(0, 3) }, { a = { left = true } }), 1)
		end)

		T.it("ne cadre personne au démarrage, ni après une vraie absence", function()
			local memory = CameraSubjects.newMemory()
			T.expectEqual(#update(memory, 0, {}), 0)
			update(memory, 1, { a = seen(10, 3) })
			update(memory, 1 + CONFIG.ABSENCE_HOLD, {})
			T.expectEqual(#update(memory, 1 + 2 * CONFIG.ABSENCE_HOLD, {}), 0)
		end)
	end)
end
