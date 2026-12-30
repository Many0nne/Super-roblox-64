-- Vérifie qui la caméra cadre : repos d'un combattant, et point de sortie d'un éjecté gardé un instant.
return function(T, Loader)
	local loader = Loader.new()
	local CameraSubjects = loader:require("src/shared/CameraSubjects")
	local CONFIG = loader:require("src/shared/CameraConfig")
	local BOUNDS = { left = -70, right = 70, bottom = -25, top = 55 }

	-- Cette méthode permet de décrire un combattant vu à une image lorsqu'un test en place un.
	local function seen(x: number, y: number, busy: boolean?)
		return { x = x, y = y, facing = 1, busy = busy == true }
	end

	T.describe("CameraSubjects.update", function()
		T.it("tient un combattant pour au repos après le délai, et plus dès qu'il bouge", function()
			local memory = {}
			local function resting(now: number, x: number): boolean
				return CameraSubjects.update(memory, { a = seen(x, 3) }, BOUNDS, now, CONFIG)[1].resting
			end
			T.expectEqual(resting(0, 0), false)
			T.expectEqual(resting(CONFIG.REST_DELAY - 0.1, 0.05), false)
			T.expectEqual(resting(CONFIG.REST_DELAY, 0), true)
			T.expectEqual(resting(CONFIG.REST_DELAY + 0.1, 1), false)
			T.expectEqual(resting(2 * CONFIG.REST_DELAY, 1), false)
			T.expectEqual(resting(2 * CONFIG.REST_DELAY + 0.2, 1), true)
		end)

		T.it("ne tient pas pour au repos un combattant immobile mais occupé", function()
			local memory = {}
			for now = 0, 5 do
				local subjects = CameraSubjects.update(memory, { a = seen(0, 3, true) }, BOUNDS, now, CONFIG)
				T.expectEqual(subjects[1].resting, false)
			end
		end)

		T.it("garde le point de sortie d'un éjecté le temps prévu, puis l'oublie", function()
			local memory = {}
			CameraSubjects.update(memory, { a = seen(98, 20), b = seen(0, 3) }, BOUNDS, 0, CONFIG)
			local held = CameraSubjects.update(memory, { b = seen(0, 3) }, BOUNDS, CONFIG.EXIT_HOLD - 0.01, CONFIG)
			T.expectEqual(#held, 2)
			local after = CameraSubjects.update(memory, { b = seen(0, 3) }, BOUNDS, CONFIG.EXIT_HOLD, CONFIG)
			T.expectEqual(#after, 1)
			T.expectEqual(memory.a, nil)
		end)

		T.it("oublie aussitôt un combattant retiré sans être sorti (changement de personnage, départ)", function()
			local memory = {}
			CameraSubjects.update(memory, { a = seen(10, 3) }, BOUNDS, 0, CONFIG)
			T.expectEqual(#CameraSubjects.update(memory, {}, BOUNDS, 0.01, CONFIG), 0)
		end)
	end)
end
