-- Vérifie que le serveur entier (Server.CombatService) détecte et juge les attaques qui se croisent (issue #97), en lui
-- envoyant les messages que des clients enverraient : image serveur et coup porté, avant et après le croisement, attaque
-- interrompue, sol et air, charge, recul, fusées, mannequin.
return function(T, Loader)
	local newServer = Loader.new():require("tests/lib/CombatServer")(Loader)

	-- Cette méthode permet de monter le cas courant : A (Novice, à gauche) face à B (Novice) à `distance` studs (6 : à portée d'un
	-- Direct, dont les zones commencent à 2 studs des pieds).
	local function duel(distance: number?)
		local server = newServer()
		return server, server.join("A", "Novice", 0), server.join("B", "Novice", distance or 6)
	end

	-- Cette méthode permet de lancer un coup au sol de chacun pour que leurs fenêtres s'ouvrent ensemble, puis d'attendre ce
	-- moment ; les smashes partent après `charge` ticks. Rien n'est jugé : aucune image serveur ne passe.
	local function strikeTogether(server, a, first: string, b, second: string, charge: number?)
		local kit = server.Characters.Novice.moves
		-- Cette méthode permet de donner les ticks entre le départ d'un coup et sa première frappe.
		local function delay(slot: string): number
			return kit[slot].startup + (if kit[slot].chargeable then charge or 0 else 0)
		end
		local longest = math.max(delay(first), delay(second))
		for tick = 0, longest do
			for fighter, slot in { [a] = first, [b] = second } do
				local start = longest - delay(slot)
				if tick == start then
					fighter.send("start", slot, if fighter == a then 1 else -1)
				end
				if kit[slot].chargeable and tick == start + (charge or 0) then
					fighter.send("charge", charge or 0)
				end
			end
			if tick < longest then
				server.wait(1)
			end
		end
	end

	T.describe("Attaques qui se croisent : serveur", function()
		T.it("annule deux attaques proches à l'image serveur, avant les corps", function()
			local server, a, b = duel()
			strikeTogether(server, a, "GroundNeutral", b, "GroundNeutral")
			server.run(1)
			T.expectEqual(a.rebounds, 1)
			T.expectEqual(b.rebounds, 1)
			T.expectEqual(a.opponent, b.combatant)
			T.expect(a.rebound.vx < 0 and b.rebound.vx > 0, "chacun à l'opposé de l'autre")
			T.expectEqual(a.rebound.ticks, 8)
			T.expectEqual(a.model.attributes.CombatMove, "", "les autres clients cessent de jouer le coup")
			T.expect(string.find(a.model.attributes.CombatRebound, ":5:8$") ~= nil, a.model.attributes.CombatRebound)
			T.expectEqual(#server.clashes, 1, "un éclat")
			T.expectEqual(server.clashes[1].damage, 2)
			T.expectNear(server.clashes[1].x, 3, 1)
			-- Messages en retard : ils ne touchent plus
			a.send("hit", b.model, 1)
			b.send("hit", a.model, 1)
			T.expectEqual(a.launches + b.launches, 0)
			server.run(20)
			T.expectEqual(a.rebounds, 1, "une seule fois")
		end)

		T.it("juge le croisement en tête d'un coup porté arrivé entre deux images", function()
			local server, a, b = duel()
			strikeTogether(server, a, "TiltForward", b, "TiltDown")
			a.send("hit", b.model, 1)
			T.expectEqual(b.launches, 0)
			T.expectEqual(server.percents.B, nil)
			T.expectEqual(a.rebound.ticks, 26)
			T.expectEqual(b.rebound.ticks, 22, "chacun selon ses propres dégâts")
		end)

		T.it("croise aussi quand le coup porté arrive en avance sur l'horloge du serveur", function()
			local server, a, b = duel()
			b.send("start", "TiltDown", -1)
			a.send("start", "TiltForward", 1)
			server.wait(8)
			a.send("hit", b.model, 1)
			T.expectEqual(b.launches, 0)
			T.expectEqual(a.rebounds + b.rebounds, 2)
		end)

		T.it("ne saute pas une fenêtre courte quand une image serveur dure", function()
			local server, a, b = duel(5)
			a.send("start", "GroundNeutral", 1)
			b.send("start", "GroundNeutral", -1)
			server.lag(11)
			T.expectEqual(a.rebounds + b.rebounds, 2)
		end)

		T.it("croise deux Directs partis à 4 ticks d'écart, pas à 5", function()
			for late, crossed in { [4] = 2, [5] = 0 } do
				local server, a, b = duel(5)
				a.send("start", "GroundNeutral", 1)
				server.run(late)
				b.send("start", "GroundNeutral", -1)
				server.run(12)
				T.expectEqual(a.rebounds + b.rebounds, crossed, late .. " ticks d'écart")
			end
		end)

		T.it("finit une attaque annoncée en retard à la bonne heure, pas plus tard", function()
			local server, a, b = duel()
			local c = server.join("C", "Novice", 2)
			a.send("start", "TiltForward", 1)
			-- Coup porté 8 ticks en avance sur l'horloge : 9 ticks de pause, puis 8 de fenêtre et 3 de tolérance. L'autre frappe au 21e
			server.wait(1)
			a.send("hit", c.model, 1)
			T.expectEqual(c.launches, 1)
			server.run(17)
			b.send("start", "TiltDown", -1)
			server.run(12)
			T.expectEqual(a.rebounds + b.rebounds, 0)
		end)

		T.it("croise hors de portée des corps, sans aucun coup porté", function()
			local server, a, b = duel(8)
			strikeTogether(server, a, "TiltForward", b, "TiltForward")
			server.run(2)
			T.expectEqual(a.rebounds + b.rebounds, 2)
			server, a, b = duel(10.6)
			strikeTogether(server, a, "TiltForward", b, "TiltForward")
			server.run(6)
			T.expectEqual(a.rebounds + b.rebounds, 0, "au-delà de la tolérance de portée")
		end)

		T.it(
			"cherche ce que croise une Ruée là où son avance l'a menée, pas où le serveur la voit encore",
			function()
				-- Vue après 1 stud de son avance, elle en a fait 5,6 : sa zone touche celle du Direct, à 7 studs de là. Immobile, non
				for seen, crossed in { [1] = 1, [0] = 0 } do
					local server, a, b = duel(12.2)
					a.send("start", "DashAttack", 1)
					server.wait(7)
					a.x = seen
					b.send("start", "GroundNeutral", -1)
					server.wait(1)
					server.run(1)
					T.expectEqual(b.rebounds, crossed, "vue à " .. seen)
				end
			end
		)

		T.it(
			"laisse passer la plus forte à 10 points d'écart : elle touche aussitôt, l'éjection l'emporte",
			function()
				local server, a, b = duel()
				strikeTogether(server, a, "TiltForward", b, "GroundNeutral")
				a.send("hit", b.model, 1)
				T.expectEqual(a.rebounds, 0)
				T.expectEqual(b.rebounds, 1)
				T.expectEqual(b.launches, 1)
				T.expectEqual(b.model.attributes.CombatRebound, "", "son recul est oublié")
				T.expectEqual(server.clashes[1].damage, 2, "l'éclat de l'attaque annulée")
				b.send("hit", a.model, 1)
				T.expectEqual(a.launches, 0)
			end
		)

		T.it("ignore un combattant en l'air et un coup aérien", function()
			local server, a, b = duel()
			b.y = 1.5
			strikeTogether(server, a, "TiltForward", b, "TiltForward")
			server.run(4)
			T.expectEqual(a.rebounds + b.rebounds, 0)
			server, a, b = duel()
			strikeTogether(server, a, "TiltForward", b, "AirForward")
			server.run(1)
			a.send("hit", b.model, 1)
			b.send("hit", a.model, 1)
			T.expectEqual(a.launches + b.launches, 2, "les deux touchent")
		end)

		T.it("compte la charge retenue d'un smash, et attend qu'elle soit annoncée", function()
			for _, case in { { 35, 1 }, { 36, 0 } } do
				local server, a, b = duel()
				strikeTogether(server, a, "SmashForward", b, "TiltDown", case[1])
				server.run(1)
				T.expectEqual(a.rebounds, case[2], "chargé " .. case[1] .. " ticks")
				T.expectEqual(b.rebounds, 1)
			end
			local server, a, b = duel()
			a.send("start", "SmashForward", 1)
			server.wait(12)
			b.send("start", "GroundNeutral", -1)
			server.run(6)
			T.expectEqual(b.rebounds, 0, "en charge, il ne croise pas")
		end)

		T.it("ne croise plus une attaque interrompue : fin annoncée, coup reçu, blocage, saisie", function()
			local interruptions = {
				-- Témoin : sans interruption, le Direct est annulé
				rien = function() end,
				["end"] = function(_, b)
					b.send("end")
				end,
				coup = function(server, b, c)
					server.wait(2)
					c.send("hit", b.model, 1)
				end,
				saisie = function(_, b, c)
					c.send("grab", b.model, 1)
				end,
			}
			for name, interrupt in interruptions do
				local server, a, b = duel()
				local c = server.join("C", "Novice", 5)
				c.send("start", if name == "saisie" then "Grab" else "GroundNeutral", -1)
				server.wait(5)
				b.send("start", "TiltForward", -1)
				server.wait(3)
				interrupt(server, b, c)
				server.wait(7)
				a.send("start", "GroundNeutral", 1)
				server.run(8)
				T.expectEqual(a.rebounds + b.rebounds, if name == "rien" then 1 else 0, name)
			end
		end)

		T.it("garde la zone de l'attaquant figé là où elle en était", function()
			local server, a, b = duel(4)
			local c = server.join("C", "Novice", 2)
			a.send("start", "TiltForward", 1)
			server.wait(14)
			a.send("hit", c.model, 1)
			T.expectEqual(c.launches, 1)
			-- Pendant ses 8 ticks d'arrêt sur image, sa zone reste ouverte
			server.wait(1)
			b.send("start", "TiltDown", -1)
			server.wait(5)
			server.run(1)
			T.expectEqual(b.rebounds, 1)
		end)

		T.it("ne fige qu'une fois une attaque qui touche deux cibles à la fois", function()
			local server, a, b = duel()
			local c, d = server.join("C", "Novice", 3), server.join("D", "Novice", 7)
			a.send("start", "TiltForward", 1)
			server.wait(17)
			a.send("hit", b.model, 1)
			a.send("hit", c.model, 1)
			-- Dernier tick de sa fenêtre, 8 de pause et 3 de tolérance : finie quand D frappe. Comptée deux fois, elle durerait encore
			server.wait(11)
			d.send("start", "TiltDown", -1)
			server.run(12)
			T.expectEqual(b.launches + c.launches, 2)
			T.expectEqual(d.rebounds, 0)
		end)

		T.it("refuse coup et bouclier pendant le recul, pas après, ni une fois tombé du bord", function()
			local server, a, b = duel()
			strikeTogether(server, a, "SmashForward", b, "SmashForward", 0)
			server.run(1)
			T.expectEqual(a.rebound.hitlag + a.rebound.ticks, 42)
			server.run(38)
			a.send("start", "GroundNeutral", 1)
			b.send("shield", "up")
			T.expectEqual(a.model.attributes.CombatMove, "", "coup refusé")
			T.expect(not b.model.attributes.CombatShield, "bouclier refusé")
			T.expectEqual(server.service.occupation("A", a), "recul")
			server.run(4)
			a.send("start", "GroundNeutral", 1)
			b.send("shield", "up")
			T.expect(string.find(a.model.attributes.CombatMove, "GroundNeutral") ~= nil, "coup accepté")
			T.expect(string.find(b.model.attributes.CombatShield, "up") ~= nil, "bouclier accepté")
			server, a, b = duel()
			strikeTogether(server, a, "SmashForward", b, "SmashForward", 0)
			server.run(15)
			a.y = -4
			a.send("start", "AirBack", 1)
			T.expect(string.find(a.model.attributes.CombatMove, "AirBack") ~= nil, "tombé, il a repris la main")
			-- Reposé plus bas avant la fin prévue du recul, il reste libre
			server, a, b = duel()
			strikeTogether(server, a, "SmashForward", b, "SmashForward", 0)
			server.run(12)
			a.y = -4
			server.run(2)
			T.expectEqual(a.model.attributes.CombatRebound, "")
			a.y = 0
			a.send("shield", "up")
			T.expect(string.find(a.model.attributes.CombatShield, "up") ~= nil, "bouclier accepté")
		end)

		T.it("annule à trois sans dépendre de l'ordre des paires", function()
			local server, a, b = duel(4)
			local c = server.join("C", "Novice", 8)
			b.combatant.character = table.clone(b.combatant.character)
			b.combatant.character.moves = table.clone(b.combatant.character.moves)
			local both = table.clone(b.combatant.character.moves.TiltForward)
			both.hitboxes = { { shape = "circle", x = 0, y = 3, radius = 3 } }
			b.combatant.character.moves.TiltForward = both
			a.send("start", "TiltForward", 1)
			b.send("start", "TiltForward", 1)
			c.send("start", "TiltForward", -1)
			server.wait(10)
			server.run(1)
			T.expect(a.rebounds >= 1 and b.rebounds >= 1 and c.rebounds >= 1, "les trois")
		end)

		T.it("croise le mannequin par sa propre simulation, avant son coup", function()
			local server, a, b = duel()
			local move = server.Characters.Novice.moves.TiltForward
			local struck = {}
			b.combatant.swing = function()
				return {
					move = move,
					tick = 15,
					charge = 0,
					facing = -1,
					x = b.x,
					y = b.y,
					struck = struck,
				}
			end
			b.combatant.guard = function()
				return false, 50
			end
			a.send("start", "TiltDown", 1)
			server.wait(8)
			local use = server.service.newUse("B", "TiltForward")
			T.expectEqual(server.service.serverHit(b.combatant, "A", move.hit, use, -1, "Coup d'élan"), nil)
			T.expectEqual(a.launches, 0)
			T.expectEqual(a.rebounds, 1)
			T.expectEqual(b.rebounds, 1)
			-- Sans attaque en face, son coup porte
			local hitlag = server.service.serverHit(b.combatant, "A", move.hit, use, -1, "Coup d'élan")
			T.expectEqual(hitlag, 9, "sa pause : 13 points")
			T.expectEqual(a.launches, 1)
		end)

		T.it("annule une attaque sans recul par une pause seule : elle ne touche plus cet adversaire", function()
			local server, a, b = duel(5)
			local character = table.clone(server.Characters.Novice)
			character.moves = table.clone(character.moves)
			character.moves.TiltDown = table.clone(character.moves.TiltDown)
			character.moves.TiltDown.steady = true
			a.combatant.character = character
			strikeTogether(server, a, "TiltDown", b, "TiltDown")
			server.run(1)
			T.expectEqual(a.rebound.ticks, 0)
			T.expectEqual(a.rebound.hitlag, 8)
			T.expectEqual(b.rebound.ticks, 22)
			a.send("hit", b.model, 1)
			T.expectEqual(b.launches, 0)
			server.run(12)
			T.expectEqual(a.rebounds, 1, "une seule fois")
		end)
	end)

	T.describe("Attaques qui se croisent : objets lancés", function()
		-- Cette méthode permet de tirer une fusée de A et d'attendre qu'elle ait volé `age` ticks (images serveur comprises).
		local function rocket(server, a, age: number)
			a.send("start", "SpecialNeutral", 1)
			server.run(14 + age)
		end

		T.it("annule une fusée frappée au sol : elle disparaît sans explosion, le frappeur recule", function()
			local server, a, b = duel(15)
			-- Partie de x 1,8 à 22 studs/s, elle passe au-dessus du pied de B (x 8,5) vers son 18e tick
			rocket(server, a, 8)
			b.send("start", "TiltForward", -1)
			server.run(16)
			T.expectEqual(a.cancelled.slot, "SpecialNeutral")
			T.expect(string.find(a.model.attributes.CombatObjectCancelled, ":SpecialNeutral:%d+$") ~= nil)
			T.expectEqual(b.rebound.ticks, 26)
			T.expect(b.rebound.vx > 0, "à l'opposé de la fusée")
			T.expectEqual(b.opponent, nil)
			T.expectEqual(a.rebounds, 0)
			T.expectEqual(#server.clashes, 1)
			-- L'explosion que le lanceur annoncerait encore est refusée
			a.send("explode", "SpecialNeutral", a.cancelled.age, { b.model })
			T.expectEqual(b.launches, 0)
			T.expectEqual(a.model.attributes.CombatExplosion, nil)
		end)

		T.it("fige seulement un frappeur en l'air, et n'arrête pas une attaque de 19 points", function()
			local server, a, b = duel(15)
			b.y = 2
			rocket(server, a, 24)
			b.send("start", "AirNeutral", -1)
			server.run(12)
			T.expect(a.cancelled ~= nil, "annulée en l'air")
			T.expectEqual(b.rebound.ticks, 0)
			T.expectEqual(b.rebound.hitlag, 9)
			-- Frappe lourde : 17 points sans charge, 18,93 avec 17 ticks, 19,04 avec 18
			for _, case in { { 17, 1 }, { 18, 0 } } do
				server, a, b = duel(9)
				local character = table.clone(server.Characters.Novice)
				character.moves = table.clone(character.moves)
				character.moves.SmashForward = table.clone(character.moves.SmashForward)
				character.moves.SmashForward.hitboxes = { { shape = "circle", x = 0, y = 3, radius = 2.5 } }
				b.combatant.character = character
				a.send("start", "SpecialNeutral", 1)
				b.send("start", "SmashForward", -1)
				server.run(case[1])
				b.send("charge", case[1])
				server.run(24)
				T.expect(a.cancelled ~= nil, "annulée")
				T.expectEqual(b.rebounds, case[2], "chargé " .. case[1] .. " ticks")
			end
		end)

		T.it("retrouve la fusée annulée par son âge, jamais la suivante", function()
			local server = newServer()
			local def = server.Characters.Novice.moves.SpecialNeutral.projectile
			-- Cette méthode permet de décrire une fusée d'un âge donné.
			local function aged(age: number)
				local p = server.Projectile.spawn(def, 0, 0, 1)
				p.age = age
				return { p = p, slot = "SpecialNeutral" }
			end
			local nearest = server.Projectile.nearestAge
			T.expectEqual(nearest({ aged(50), aged(13) }, "SpecialNeutral", 45), 1)
			T.expectEqual(nearest({ aged(65), aged(29) }, "SpecialNeutral", 45), 1, "aller-retour de 20 ticks")
			T.expectEqual(nearest({ aged(29) }, "SpecialNeutral", 45), nil)
			T.expectEqual(nearest({ aged(13) }, "SpecialNeutral", 45), nil, "déjà finie ici : l'autre reste")
			T.expectEqual(nearest({ aged(45) }, "SpecialDown", 45), nil)
		end)

		T.it("fait disparaître deux fusées qui se croisent, sans dégâts", function()
			local server, a, b = duel(20)
			a.send("start", "SpecialNeutral", 1)
			b.send("start", "SpecialNeutral", -1)
			server.run(50)
			T.expect(a.cancelled ~= nil and b.cancelled ~= nil, "les deux")
			T.expectEqual(#server.clashes, 1)
			T.expectNear(server.clashes[1].x, 10, 1)
			T.expectEqual(a.launches + b.launches + a.rebounds + b.rebounds, 0)
		end)

		T.it("part d'où est le lanceur quand elle part, pas quand il appuie", function()
			local server, a, b = duel(15)
			a.send("start", "SpecialNeutral", 1)
			server.run(5)
			a.y = 8
			server.run(27)
			b.send("start", "TiltForward", -1)
			server.run(16)
			T.expectEqual(a.cancelled, nil, "elle passe au-dessus")
		end)

		T.it("laisse la bombe et la saisie hors de la règle", function()
			local server, a, b = duel(2)
			a.send("start", "SpecialDown", 1)
			server.run(20)
			b.send("start", "TiltDown", -1)
			server.run(10)
			T.expectEqual(b.rebounds, 0, "bombe")
			T.expectEqual(a.cancelled, nil)
			server, a, b = duel()
			strikeTogether(server, a, "Grab", b, "TiltForward")
			server.run(1)
			T.expectEqual(a.rebounds + b.rebounds, 0)
			a.send("grab", b.model, 1)
			T.expect(b.grabbed, "la saisie prend")
		end)

		T.it("annule la fusée du mannequin", function()
			local server, a, b = duel(6)
			local def = server.Characters.Novice.moves.SpecialNeutral.projectile
			local object = server.Projectile.spawn(def, 6, 0, -1)
			local use = server.service.newUse("B", "SpecialNeutral")
			object.x = 3
			b.combatant.swing = function()
				return nil
			end
			b.combatant.flying = function()
				return if b.cancelled then {} else { { p = object, slot = "SpecialNeutral", use = use } }
			end
			a.send("start", "GroundNeutral", 1)
			server.run(5)
			T.expectEqual(b.cancelled.slot, "SpecialNeutral")
			T.expectEqual(a.rebound.ticks, 8)
		end)
	end)
end
