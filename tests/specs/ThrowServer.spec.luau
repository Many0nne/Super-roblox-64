-- Vérifie que le serveur entier (Server.CombatService) juge une projection comme la référence (issue #128) : départ de la cible, corps qui
-- tourne et frappe les autres, pause qui retarde ce départ, intangibilité du lanceur.
return function(T, Loader)
	local newServer = Loader.new():require("tests/lib/CombatServer")(Loader)

	-- Cette méthode permet de faire tenir B par A, C étant à `x`, puis de lancer une projection.
	local function thrown(slot: string, x: number, id: string?)
		local server = newServer()
		local a, b = server.join("A", id or "Novice", 0), server.join("B", "Novice", 2)
		local c = server.join("C", "Novice", x)
		a.send("start", "Grab", 1)
		server.run(a.combatant.character.moves.Grab.startup)
		a.send("grab", b.model, 1)
		a.send("start", slot, 1)
		return server, a, b, c
	end

	T.describe("Projections : serveur", function()
		T.it("lâche la cible à l'image 14 ou 46, avec les dégâts de la référence", function()
			for _, id in { "Novice", "Chud" } do
				for slot, expected in { ThrowForward = { 13, 12, 1 }, ThrowBack = { 45, 16, -1 } } do
					local server, _, b = thrown(slot, 30, id)
					server.run(expected[1] - 1)
					T.expectEqual(b.launches, 0, id .. " " .. slot)
					server.run(2)
					T.expectEqual(b.launches, 1, id .. " " .. slot)
					T.expectEqual(server.percents.B, expected[2])
					T.expectEqual(math.sign(b.launch.vx), expected[3], "sens")
				end
			end
		end)

		T.it("laisse le corps qui tourne frapper un tiers, pas la cible ; la pause retarde son départ", function()
			local server, a, b, c = thrown("ThrowBack", -4)
			server.run(17)
			a.send("hit", b.model, 1)
			T.expectEqual(server.percents.B, nil, "pas elle-même")
			a.send("hit", c.model, 1)
			T.expectEqual(server.percents.C, 10)
			T.expect(c.launch.vx < 0, "il part de son côté")
			local pause = c.launch.hitlag
			T.expect(pause > 0)
			a.send("hit", c.model, 2)
			T.expectEqual(server.percents.C, 10, "une fois")
			server.run(28 + pause - 1)
			T.expectEqual(b.launches, 0, "figée elle aussi")
			server.run(2)
			T.expectEqual(b.launches, 1)
			T.expectEqual(server.percents.B, 16, "le premier coup n'a pas usé la projection")
		end)

		T.it("refuse un corps annoncé trop tôt, ou pendant la projection avant", function()
			local server, a, _, c = thrown("ThrowBack", -4)
			server.run(3)
			a.send("hit", c.model, 1)
			T.expectEqual(server.percents.C, nil)
			-- Prise finie avant l'heure (cible frappée) : il n'a plus de corps à faire tourner
			local b
			server, a, b, c = thrown("ThrowBack", -4)
			server.run(10)
			c.x = 4
			c.send("start", "GroundNeutral", -1)
			server.run(1)
			c.send("hit", b.model, 1)
			c.x = -4
			server.run(8)
			a.send("hit", c.model, 1)
			T.expectEqual(b.launches, 1, "libérée par le tiers")
			T.expectEqual(server.percents.C, nil, "plus de prise, plus de corps lancé")
			server, a, _, c = thrown("ThrowForward", 4)
			server.run(5)
			a.send("hit", c.model, 1)
			T.expectEqual(server.percents.C, nil)
		end)

		T.it("rend le lanceur intouchable de la 4e image à la 13e ou 17e", function()
			for slot, last in { ThrowForward = 13, ThrowBack = 17 } do
				for tick, touched in { [2] = true, [6] = false, [last - 1] = false, [last + 2] = true } do
					local server, a, _, c = thrown(slot, -4)
					server.wait(tick - 1)
					-- Son Direct est actif à la 2e image : parti juste avant
					c.send("start", "GroundNeutral", 1)
					server.wait(1)
					c.send("hit", a.model, 1)
					T.expectEqual(a.launches, if touched then 1 else 0, slot .. " tick " .. tick)
				end
			end
		end)

		T.it("rend le lanceur touchable dès que la prise finit avant l'heure, sans lui ôter une esquive", function()
			-- Cette méthode permet de libérer la cible par un tiers à la 5e image de la projection.
			local function freed()
				local server, a, b, c = thrown("ThrowBack", 6)
				server.run(3)
				c.send("start", "GroundNeutral", -1)
				server.run(1)
				c.send("hit", b.model, 1)
				T.expectEqual(b.launches, 1, "libérée par le tiers")
				-- Son Direct ne croisera plus rien
				c.send("end", 0, 2)
				return server, a, b, c
			end
			local server, a, _, c = freed()
			local d = server.join("D", "Novice", -4)
			d.send("start", "GroundNeutral", 1)
			server.run(1)
			d.send("hit", a.model, 1)
			T.expectEqual(a.launches, 1, "plus intangible")
			-- Une esquive annoncée depuis, elle, le protège toujours
			server, a, _, c = freed()
			a.send("end", 0, 5)
			server.run(80)
			a.send("airdodge", false)
			server.run(6)
			c.x = 4
			c.send("start", "GroundNeutral", -1)
			server.run(1)
			c.send("hit", a.model, 1)
			T.expectEqual(a.launches, 0, "esquive")
		end)

		T.it(
			"accepte le corps lancé annoncé un peu après le départ de la cible, pas plus tard, ni sur elle",
			function()
				local tolerance = Loader.new():require("src/shared/CombatConfig").WINDOW_TOLERANCE_TICKS
				for late, accepted in { [2] = true, [tolerance - 2] = true, [tolerance + 3] = false } do
					local server, a, b, c = thrown("ThrowBack", -4)
					server.run(45 + late)
					T.expectEqual(b.launches, 1, "déjà partie")
					a.send("hit", b.model, 5)
					T.expectEqual(b.launches, 1, "pas elle")
					a.send("hit", c.model, 5)
					T.expectEqual(server.percents.C, if accepted then 10 else nil, late .. " ticks de retard")
				end
			end
		)
	end)
end
