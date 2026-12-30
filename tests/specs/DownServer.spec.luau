-- Vérifie ce que le serveur entier (Server.CombatService) juge d'un combattant mis à terre (issue #103), en lui envoyant les
-- messages que des clients enverraient : culbute annoncée, dégâts réduits, insaisissable, relevés impossibles refusés,
-- intangibilité, attaque de relevé, et ce que les autres clients en lisent.
return function(T, Loader)
	local newServer = Loader.new():require("tests/lib/CombatServer")(Loader)

	-- Cette méthode permet de monter A (Novice) face à B (Chud), et de frapper B d'une frappe lourde qui l'envoie en l'air.
	local function knocked()
		local server = newServer()
		local a, b = server.join("A", "Novice", 0), server.join("B", "Chud", 3)
		server.percents.B = 60
		a.send("start", "SmashForward", 1)
		a.send("charge", 0)
		server.wait(server.Characters.Novice.moves.SmashForward.startup + 1)
		a.send("hit", b.model, 1)
		T.expectEqual(b.launches, 1, "la frappe porte")
		return server, a, b
	end

	-- Cette méthode permet de lire la sorte annoncée aux autres clients.
	local function shown(fighter): string?
		return string.match(fighter.model.attributes.CombatDown or "", "^%d+:(%a+:%d)$")
	end

	-- Cette méthode permet de poser B écrasé, là où sa chute l'amène.
	local function crashed()
		local server, a, b = knocked()
		server.wait(b.launch.hitlag + b.launch.hitstun)
		b.send("down", "Crash", true)
		return server, a, b
	end

	-- Cette méthode permet de frapper B d'un Coup d'élan de A et de rendre les dégâts pris.
	local function strike(server, a, b): number
		local before = server.percents.B
		server.wait(80)
		a.send("start", "TiltForward", 1)
		server.wait(server.Characters.Novice.moves.TiltForward.startup + 1)
		a.send("hit", b.model, 1)
		return server.percents.B - before
	end

	-- Bord droit du sol, et ce que le serveur tolère au plus avant lui
	local EDGE = Loader.new():require("src/shared/Stages").Main.platforms[1].rect.right
	local TOLERANCE = Loader.new():require("src/shared/DownConfig").EDGE_TOLERANCE

	T.describe("Mis à terre : serveur", function()
		T.it("annonce la culbute d'un coup assez fort, avant l'étourdissement, pas celle d'un coup faible", function()
			local _, _, b = knocked()
			T.expectEqual(shown(b), "Tumble:0")
			local server = newServer()
			local a, c = server.join("A", "Novice", 0), server.join("C", "Novice", 2)
			a.send("start", "GroundNeutral", 1)
			server.wait(server.Characters.Novice.moves.GroundNeutral.startup + 1)
			a.send("hit", c.model, 1)
			T.expectEqual(c.launches, 1)
			T.expectEqual(shown(c), nil)
		end)

		T.it("écrasé puis allongé, il encaisse moitié moins ; relevé, tout", function()
			local server, a, b = crashed()
			T.expectEqual(shown(b), "Crash:1")
			local full = server.Characters.Novice.moves.TiltForward.hit.damage
			T.expectNear(strike(server, a, b), full / 2, 1e-6)
			local other, c, d = crashed()
			other.wait(26)
			d.send("down", "Stand", true)
			other.wait(30)
			T.expectNear(strike(other, c, d), full, 1e-6)
		end)

		T.it("refuse un relevé sans écrasement, et un sol encore loin", function()
			local again, _, c = knocked()
			again.wait(40)
			c.send("down", "Stand", false)
			T.expectEqual(shown(c), "Tumble:0", "pas d'abord écrasé")
			c.y = 60
			c.send("down", "Tech", false)
			again.run(5)
			T.expectEqual(shown(c), "Tumble:0", "loin du sol")

			local calm = newServer()
			local d = calm.join("D", "Novice", 0)
			d.send("down", "Tech", false)
			d.send("down", "Tumble", false)
			d.send("down", 12, "x")
			T.expectEqual(shown(d), nil, "jamais frappé")
		end)

		T.it(
			"accepte un écrasement vu en retard dès que le corps est près du sol, sans rien donner avant",
			function()
				for _, kind in { "Crash", "Tech" } do
					local server, _, b = knocked()
					server.wait(b.launch.hitlag + b.launch.hitstun)
					b.x, b.y = EDGE - 2, 45
					b.send("down", kind, true)
					server.run(6)
					T.expectEqual(shown(b), "Tumble:0", "vu en l'air, il n'y gagne rien")
					b.send("start", "GroundNeutral", -1)
					T.expect((b.model.attributes.CombatMove or "") == "", "toujours pas libre")
					b.x, b.y = EDGE / 2, 0
					server.run(1)
					T.expectEqual(shown(b), kind .. ":1", "vu au sol")
					server.run(26)
					if kind == "Crash" then
						b.send("down", "Stand", true)
						server.run(30)
					end
					b.send("start", "GroundNeutral", -1)
					T.expect(
						string.find(b.model.attributes.CombatMove, "GroundNeutral") ~= nil,
						kind .. " : libre ensuite"
					)
				end
			end
		)

		T.it("fait compter une sortie arrivée trop tôt depuis le premier tick permis, sans la jeter", function()
			local server, a, b = crashed()
			server.run(10)
			b.send("down", "Stand", true)
			T.expectEqual(shown(b), "Stand:1", "retenue")
			-- Encore écrasé pour le serveur : ni intangible, ni plein tarif
			local before = server.percents.B
			b.send("start", "GroundNeutral", -1)
			T.expect((b.model.attributes.CombatMove or "") == "", "pas libre pour autant")
			a.send("start", "GroundNeutral", 1)
			server.run(server.Characters.Novice.moves.GroundNeutral.startup + 1)
			a.send("hit", b.model, 1)
			T.expectNear(server.percents.B - before, 1.5, 1e-6, "dégâts réduits")
			local again, _, c = crashed()
			again.run(10)
			c.send("down", "Stand", true)
			again.run(16 + 30)
			c.send("start", "GroundNeutral", -1)
			T.expect(string.find(c.model.attributes.CombatMove, "GroundNeutral") ~= nil, "relevé, il frappe")
			local third, _, d = crashed()
			third.run(10)
			d.send("down", "Attack", false)
			d.send("start", "GetUpAttack", -1)
			T.expect(string.find(d.model.attributes.CombatMove, "GetUpAttack") ~= nil, "l'attaque de relevé aussi")
		end)

		T.it("libère un corps glissé du bord, même vu en retard au milieu du bloc", function()
			local server, _, b = crashed()
			-- 80 studs/s et 100 ms de retard : le serveur le voit encore à 8 studs du bord
			b.x = EDGE - 8
			b.send("down", "Free", false)
			b.send("start", "AirNeutral", 1)
			T.expect(string.find(b.model.attributes.CombatMove or "", "AirNeutral") ~= nil, "il attaque en tombant")
			local again, _, c = crashed()
			c.x = EDGE - TOLERANCE - 2
			c.send("down", "Free", false)
			again.run(3)
			T.expectEqual(shown(c), "Crash:1", "loin du bord, il reste couché")
			c.x, c.y = EDGE + 2, -2
			again.run(1)
			T.expectEqual(shown(c), nil, "vu hors du bord, il est libre")
		end)

		T.it("efface l'annonce d'un relevé fini, pour celui qui arrive ensuite", function()
			local server, _, b = crashed()
			server.run(26)
			b.send("down", "Stand", false)
			server.run(100)
			T.expectEqual(shown(b), nil)
		end)

		T.it("ne le laisse ni frapper, ni se protéger, ni esquiver avant d'être relevé", function()
			local server, _, b = crashed()
			b.send("start", "GroundNeutral", -1)
			b.send("shield", "up")
			b.send("airdodge", false)
			b.send("start", "GetUpAttack", -1)
			local attributes = b.model.attributes
			T.expect((attributes.CombatMove or "") == "", "aucun coup : " .. tostring(attributes.CombatMove))
			T.expect((attributes.CombatShield or "") == "", "aucun bouclier")
			b.send("down", "Free", false)
			T.expectEqual(shown(b), "Crash:1", "pas libre au milieu du stage")
			server.wait(26)
			b.send("down", "Stand", false)
			server.wait(30)
			b.send("start", "GroundNeutral", -1)
			T.expect(string.find(attributes.CombatMove, "GroundNeutral") ~= nil, "relevé, il frappe")
		end)

		T.it("libère une culbute quittée par un coup, une fois l'étourdissement fini seulement", function()
			local server, _, b = knocked()
			server.wait(8)
			b.send("down", "Free", false)
			T.expectEqual(shown(b), "Tumble:0", "encore étourdi")
			server.wait(b.launch.hitlag + b.launch.hitstun)
			b.send("down", "Free", false)
			T.expectEqual(shown(b), nil)
			b.send("start", "AirNeutral", -1)
			T.expect(string.find(b.model.attributes.CombatMove, "AirNeutral") ~= nil)
		end)

		T.it("permet l'attaque de relevé une fois, quand il est allongé", function()
			local server, _, b = crashed()
			server.wait(26)
			b.send("down", "Attack", false)
			b.send("start", "GetUpAttack", -1)
			T.expect(string.find(b.model.attributes.CombatMove, "GetUpAttack") ~= nil)
			local stamp = b.model.attributes.CombatMove
			server.wait(60)
			b.send("start", "GetUpAttack", -1)
			T.expectEqual(b.model.attributes.CombatMove, stamp, "pas debout")
		end)

		T.it("rend intangible un rattrapage, le temps relevé", function()
			for wait, touched in { [4] = false, [30] = true } do
				local server, a, b = knocked()
				server.wait(80)
				a.send("start", "TiltForward", 1)
				server.wait(server.Characters.Novice.moves.TiltForward.startup + 1 - math.min(wait, 10))
				b.send("down", "Tech", false)
				server.wait(math.min(wait, 10))
				if touched then
					server.wait(wait)
					a.send("start", "TiltForward", 1)
					server.wait(60)
					a.send("start", "TiltForward", 1)
					server.wait(server.Characters.Novice.moves.TiltForward.startup + 1)
				end
				a.send("hit", b.model, 1)
				T.expectEqual(b.launches, if touched then 2 else 1, wait .. " ticks après")
			end
		end)

		T.it("est insaisissable allongé, pas pendant l'écrasement", function()
			local grab = nil
			for wait, held in { [0] = true, [40] = false } do
				local server, a, b = knocked()
				server.wait(80)
				grab = server.Characters.Novice.moves.Grab
				if wait > 0 then
					b.send("down", "Crash", false)
					server.wait(wait)
				end
				a.send("start", "Grab", 1)
				server.wait(grab.startup + 1)
				if wait == 0 then
					b.send("down", "Crash", false)
				end
				a.send("grab", b.model, 1)
				T.expectEqual(b.grabbed == true, held)
				T.expectEqual(shown(b), if held then nil else "Crash:0", "saisi, il n'est plus à terre")
			end
		end)

		T.it("oublie tout d'un combattant réapparu ou retiré", function()
			local server, _, b = crashed()
			server.service.reset("B", b)
			b.send("start", "GroundNeutral", -1)
			T.expect(string.find(b.model.attributes.CombatMove, "GroundNeutral") ~= nil)
		end)
	end)
end
