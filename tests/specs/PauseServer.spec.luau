-- Vérifie la pause à l'impact (issue #105) sur le serveur entier (Server.CombatService) : dégâts vraiment infligés (usure, moitié à
-- terre), même durée pour les deux, correction envoyée à l'attaquant, bouclier, contre, projection, et rien de nouveau avec A.
return function(T, Loader)
	local newServer = Loader.new():require("tests/lib/CombatServer")(Loader)

	-- Cette méthode permet de monter A (Novice) face à B sous un préréglage de la pause.
	local function duel(preset: string?, characterId: string?)
		local server = newServer(preset)
		return server, server.join("A", "Novice", 0), server.join("B", characterId or "Novice", 3)
	end

	-- Cette méthode permet de porter un coup frais ou usé, puis de laisser passer sa durée.
	local function land(server, attacker, target, slot: string)
		local move = attacker.combatant.character.moves[slot]
		attacker.send("start", slot, 1)
		server.run(server.Moves.strikesFrom(move) - 1)
		attacker.send("hit", target.model, 1)
	end

	-- Cette méthode permet de lire la pause annoncée d'un combattant (attribut CombatFreeze).
	local function freeze(fighter): number?
		return tonumber(string.match(fighter.model.attributes.CombatFreeze or "", ":(%d+)$"))
	end

	-- Cette méthode permet de lister les corrections de pause envoyées à l'attaquant : « groupe:ticks ».
	local function corrections(server): string
		local list = {}
		for _, message in server.sent do
			if message.args[1] == "pause" then
				T.expectEqual(message.player.id, "A", "à l'attaquant seul")
				T.expectEqual(message.args[2].isInstance, true)
				table.insert(list, message.args[3] .. ":" .. message.args[4])
			end
		end
		return table.concat(list, " ")
	end

	T.describe("Pause à l'impact : serveur", function()
		T.it("A : la pause de chaque coup, usé ou non, et aucun message de plus", function()
			local server, a, b = duel()
			for _ = 1, 3 do
				land(server, a, b, "TiltForward")
				T.expectEqual(b.launch.hitlag, 8)
				T.expectEqual(freeze(a), 8)
				server.run(60)
			end
			T.expectEqual(corrections(server), "")
		end)

		T.it("B : la même durée pour les deux, d'après les dégâts usés, et l'attaquant l'apprend", function()
			local server, a, b = duel("B")
			land(server, a, b, "TiltForward")
			T.expectEqual(b.launch.hitlag, 9, "13 points")
			T.expectEqual(freeze(a), 9)
			T.expectEqual(corrections(server), "", "frais : il avait vu juste")
			server.run(60)
			land(server, a, b, "TiltForward")
			T.expectEqual(b.launch.hitlag, 8, "10 points")
			T.expectEqual(freeze(a), 8)
			T.expectEqual(corrections(server), "1:8")
		end)

		T.it("B : la moitié encaissée à terre raccourcit la pause des deux", function()
			local server, a, b = duel("B")
			server.percents.B = 100
			land(server, a, b, "TiltForward")
			server.run(b.launch.hitlag + b.launch.hitstun)
			b.send("down", "Crash", false)
			land(server, a, b, "TiltUp")
			-- 10 points, 5 encaissés
			T.expectEqual(b.launch.hitlag, 6)
			T.expectEqual(freeze(a), 6)
			T.expectEqual(corrections(server), "1:6")
		end)

		T.it("B : coup bloqué, contré et projection", function()
			local server, a, b = duel("B")
			b.send("shield", "up")
			land(server, a, b, "TiltForward")
			T.expectEqual(b.blocks, 1)
			T.expectEqual(freeze(a), 9)
			T.expectEqual(freeze(b), 9)

			local other, c, d = duel("B", "Chud")
			d.send("start", "SpecialDown", -1)
			other.run(6)
			land(other, c, d, "GroundNeutral")
			T.expectEqual(d.counter.hitlag, 6)
			T.expectEqual(freeze(c), 6)

			for preset, ticks in { A = 5, B = 0 } do
				local third, e, f = duel(preset)
				local kit = e.combatant.character.moves
				e.send("start", "Grab", 1)
				third.run(kit.Grab.startup)
				e.send("grab", f.model, 1)
				e.send("start", "ThrowBack", 1)
				third.run(kit.ThrowBack.startup + 1)
				T.expectEqual(f.launch.hitlag, ticks, "projection, " .. preset)
				T.expectEqual(freeze(e), ticks)
			end
		end)

		T.it("juge encore juste le second coup d'un enchaînement sur une cible décalée", function()
			for _, shift in { -4.4, 4.4 } do
				local server, a, b = duel("C")
				land(server, a, b, "GroundNeutral")
				server.run(server.Moves.duration(a.combatant.character.moves.GroundNeutral) + 6)
				b.x += shift
				land(server, a, b, "GroundNeutral")
				T.expectEqual(b.launches, 2, "décalée de " .. shift)
			end
		end)

		T.it("ne refuse pas le coup suivant d'un attaquant à la pause raccourcie", function()
			local server, a, b = duel("B")
			for index = 1, 4 do
				land(server, a, b, "TiltForward")
				T.expectEqual(b.launches, index)
				server.run(server.Moves.duration(a.combatant.character.moves.TiltForward) + b.launch.hitlag - 14)
			end
		end)
	end)
end
