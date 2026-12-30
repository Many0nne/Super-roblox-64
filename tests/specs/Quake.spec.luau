-- Vérifie le tremblement de l'image (issue #120) : courbes, priorité, taille à l'écran, et ce qui le déclenche ou non sur le serveur.
return function(T, Loader)
	local loader = Loader.new()
	local Quake = loader:require("src/shared/Quake")
	local QuakeConfig = loader:require("src/shared/QuakeConfig")
	local ReferenceScale = loader:require("src/shared/ReferenceScale")
	local STAGE = loader:require("src/shared/Stages").Main
	local Forces = QuakeConfig.Forces
	local newServer = Loader.new():require("tests/lib/CombatServer")(Loader)
	local NEAR = QuakeConfig.FAR_DISTANCE / 2

	T.describe("Tremblement : courbes", function()
		T.it("dure 18 images (force 0) ou 30 (forces 1 et 2), de zéro à zéro", function()
			for force, ticks in { [0] = 18, [1] = 30, [2] = 30 } do
				T.expectEqual(Quake.duration(force), ticks)
				for _, tick in { -1, 0, ticks, ticks + 5 } do
					local x, y = Quake.sample(force, tick)
					T.expectEqual(math.abs(x) + math.abs(y), 0, force .. " au tick " .. tick)
				end
			end
		end)

		T.it("va droit d'un point à l'autre, deux images par point", function()
			local _, peak = Quake.sample(2, 2)
			T.expectNear(peak, ReferenceScale.length(160.5), 1e-9)
			local _, half = Quake.sample(2, 1)
			T.expectNear(half, peak / 2, 1e-9)
			local x, y = Quake.sample(1, 4)
			T.expectNear(x, ReferenceScale.length(27.5), 1e-9)
			T.expectNear(y, ReferenceScale.length(-74.2), 1e-9)
		end)

		T.it("garde sa taille dans le monde de près, à l'écran de loin", function()
			-- Cette méthode permet de lire le premier sommet de la force 2 lorsque la caméra est à cette distance.
			local function up(distance: number): number
				local _, y = Quake.offset({ { force = 2, at = 10 } }, 10 + 2 / 60, distance)
				return y
			end
			T.expectNear(up(NEAR), ReferenceScale.length(160.5), 1e-6)
			T.expectNear(up(QuakeConfig.FAR_DISTANCE * 2), 2 * up(NEAR), 1e-6)
		end)

		T.it("ne s'ajoute pas : le plus fort l'emporte, puis le dernier ; les finis sont oubliés", function()
			local shakes = {}
			Quake.add(shakes, 2, 10)
			Quake.add(shakes, 0, 10 + 2 / 60)
			Quake.add(shakes, nil, 10)
			Quake.add(shakes, 7, 10)
			T.expectEqual(#shakes, 2)
			local x, y = Quake.offset(shakes, 10 + 4 / 60, NEAR)
			local wantedX, wantedY = Quake.sample(2, 4)
			T.expectNear(x, wantedX, 1e-6)
			T.expectNear(y, wantedY, 1e-6)
			Quake.add(shakes, 2, 10 + 10 / 60)
			_, y = Quake.offset(shakes, 10 + 12 / 60, NEAR)
			T.expectNear(y, ReferenceScale.length(160.5), 1e-6, "le dernier à force égale")
			x, y = Quake.offset(shakes, 20, NEAR)
			T.expectEqual(math.abs(x) + math.abs(y), 0)
			T.expectEqual(#shakes, 0)
		end)
	end)

	T.describe("Tremblement : ce qui le déclenche", function()
		T.it("une sortie par le bas ou un côté, pas par le haut", function()
			local zone = STAGE.blastZone
			T.expectEqual(Quake.ofExit(STAGE, 0, zone.bottom), Forces.Exit)
			T.expectEqual(Quake.ofExit(STAGE, zone.left - 1, 10), Forces.Exit)
			T.expectEqual(Quake.ofExit(STAGE, zone.right + 1, zone.top + 2), Forces.Exit)
			T.expectEqual(Quake.ofExit(STAGE, 0, zone.top + 2), nil)
		end)

		-- Cette méthode permet de faire frapper B par A avec un coup au sol du Novice, et de rendre ce qui a tremblé.
		local function strike(slot: string, percent: number, change: ((any) -> ())?)
			local server = newServer()
			local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", 2)
			server.percents.B = percent
			local move = server.Characters.Novice.moves[slot]
			if change then
				change(move)
			end
			a.send("start", slot, 1)
			if move.chargeable then
				a.send("charge", 0)
			end
			server.wait(move.startup + 1)
			a.send("hit", b.model, 1)
			T.expectEqual(b.launches, 1, slot .. " porte")
			return server, a, b
		end

		T.it("un coup ordinaire jamais, même très fort", function()
			for slot, percent in { GroundNeutral = 0, TiltForward = 100, SmashForward = 300 } do
				local server = strike(slot, percent)
				T.expectEqual(#server.quakes, 0, slot)
			end
		end)

		T.it("une mise à terre, au tick de l'écrasement, chez les autres seulement", function()
			local server, _, b = strike("SmashForward", 60)
			server.wait(b.launch.hitlag + b.launch.hitstun)
			b.send("down", "Crash", true)
			T.expectEqual(#server.quakes, 1)
			T.expectEqual(server.quakes[1].force, Forces.Crash)
			T.expectEqual(server.quakes[1].except, b, "lui l'a déjà vu")
			server.wait(40)
			b.send("down", "Stand", true)
			T.expectEqual(#server.quakes, 1, "se relever ne tremble pas")
		end)

		T.it("une cible au sol frappée fort vers le bas", function()
			local server = strike("SmashForward", 100, function(move)
				for _, hitbox in move.hitboxes do
					if hitbox.hit then
						hitbox.hit.push.angle = -80
					end
				end
				if move.hit then
					move.hit.push.angle = -80
				end
			end)
			T.expectEqual(#server.quakes, 1)
			T.expectEqual(server.quakes[1].force, Forces.Bounce)
			T.expectEqual(server.quakes[1].except, nil)
		end)

		T.it("un bouclier brisé, une seule fois", function()
			local server = newServer()
			local a = server.join("A", "Novice", 0)
			a.send("shield", "up")
			server.wait(30)
			a.send("shield", "break")
			a.send("shield", "break")
			T.expectEqual(#server.quakes, 1)
			T.expectEqual(server.quakes[1].force, Forces.ShieldBreak)
			T.expectEqual(server.quakes[1].except, a)
		end)

		T.it("une projection, quand elle part", function()
			local server = newServer()
			local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", 2)
			local moves = server.Characters.Novice.moves
			a.send("start", "Grab", 1)
			server.wait(moves.Grab.startup + 1)
			a.send("grab", b.model, 1)
			T.expectEqual(b.grabbed, true)
			server.run(20)
			a.send("start", "ThrowForward", 1)
			T.expectEqual(#server.quakes, 0)
			server.run(moves.ThrowForward.startup + 10)
			T.expectEqual(b.launches, 1)
			T.expectEqual(#server.quakes, 1)
			T.expectEqual(server.quakes[1].force, Forces.Throw)
		end)
	end)
end
