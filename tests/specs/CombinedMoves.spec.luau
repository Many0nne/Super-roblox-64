-- Vérifie que les coups tirés de la référence tiennent ensemble (issue #128, lots 2 et 3) sur le serveur entier et dans la simulation : usure
-- partagée, contre et bouclier sur chacun, saisie et projection après un coup aérien posé, Talon plongeant sur un lanceur, coup refusé
-- pendant une projection.
return function(T, Loader)
	local loader = Loader.new()
	local newServer = loader:require("tests/lib/CombatServer")(Loader)
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Duel = loader:require("tests/lib/Duel")(loader)
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local STAGE = Stages.Main
	local SCALE = CombatConfig.TUNING.shield.damageScale
	-- Dégâts de la première zone de chaque coup, cible à portée devant
	local STRIKES = {
		SmashForward = 17,
		SmashUp = 19,
		SmashDown = 17,
		AirNeutral = 14,
		AirForward = 16,
		AirBack = 16,
		AirUp = 12,
		AirDown = 3,
	}

	-- Cette méthode permet de monter A (Novice) face à B à 3 studs.
	local function duel(id: string?)
		local server = newServer()
		return server, server.join("A", "Novice", 0), server.join("B", id or "Novice", 3)
	end

	-- Cette méthode permet de lancer un coup jusqu'à sa première zone, puis de l'annoncer sur `target` ; rend les dégâts infligés.
	local function strike(server, attacker, target, slot: string): number
		local before = server.percents[target.id] or 0
		attacker.send("start", slot, 1)
		if NOVICE.moves[slot].chargeable then
			attacker.send("charge", 0)
		end
		server.run(Moves.strikesFrom(NOVICE.moves[slot]) - 1)
		attacker.send("hit", target.model, 1)
		return (server.percents[target.id] or 0) - before
	end

	-- Cette méthode permet de faire saisir B par A, puis de lancer une projection ; rend faux si le serveur a refusé la prise.
	local function throw(server, a, b, slot: string): boolean
		a.send("start", "Grab", 1)
		server.run(NOVICE.moves.Grab.startup)
		b.grabbed = nil
		a.send("grab", b.model, 1)
		a.send("start", slot, 1)
		return b.grabbed == true
	end

	-- Cette méthode permet de lire la réserve de bouclier annoncée.
	local function reserve(fighter): number
		return tonumber(string.match(fighter.model.attributes.CombatShield, ":up:([%d%.]+)$")) :: number
	end

	T.describe("Coups des lots 2 et 3 ensemble : serveur", function()
		T.it("partagent la file d'usure : smash, coup aérien et projection se rafraîchissent l'un l'autre", function()
			local server, a, b = duel()
			T.expectEqual(strike(server, a, b, "SmashForward"), 17)
			server.run(90)
			T.expectEqual(strike(server, a, b, "AirForward"), 16)
			server.run(90)
			local before = server.percents.B
			T.expect(throw(server, a, b, "ThrowForward"), "saisie")
			server.run(60)
			T.expectEqual(server.percents.B - before, 12)
			server.run(60)
			-- Troisième rang : × 0,89
			T.expectEqual(strike(server, a, b, "SmashForward"), 16)
			server.run(90)
			T.expectEqual(strike(server, a, b, "AirForward"), 15)
		end)

		T.it("se contrent tous : rien d'encaissé, 1,3 fois les dégâts rendus, dans les bornes du contre", function()
			for slot, damage in STRIKES do
				local server, a, b = duel("Chud")
				local delay = NOVICE.moves[slot].startup
				-- Le contre s'ouvre à temps, que le coup soit plus rapide ou plus lent que lui
				b.send("start", "SpecialDown", -1)
				server.run(math.max(6 - delay, 0))
				T.expectEqual(strike(server, a, b, slot), 0, slot)
				T.expect(b.counter ~= nil, slot .. " : contré")
				T.expectNear(b.counter.damage, math.clamp(damage * 1.3, 8, 30), 1e-6, slot)
			end
		end)

		T.it("se bloquent tous, chacun pour ses dégâts", function()
			for slot, damage in STRIKES do
				local server, a, b = duel()
				b.send("shield", "up")
				T.expectEqual(strike(server, a, b, slot), 0, slot)
				T.expectEqual(b.blocks, 1, slot)
				-- Le maintien use aussi la réserve, d'au plus 0,12 par tick
				T.expectNear(reserve(b), 50 - damage * SCALE - 1, 1.3, slot)
			end
		end)

		T.it("contre et bouclier arrêtent aussi le corps qui tourne pendant une projection arrière", function()
			local server, a, b = duel()
			local c = server.join("C", "Chud", -4)
			T.expect(throw(server, a, b, "ThrowBack"), "saisie")
			server.run(10)
			c.send("start", "SpecialDown", 1)
			server.run(8)
			a.send("hit", c.model, 1)
			T.expectEqual(server.percents.C, nil)
			T.expectNear(c.counter.damage, 13, 1e-6)
			server.run(60)
			T.expectEqual(b.launches, 1, "la cible part quand même")

			local other, d, e = duel()
			local f = other.join("C", "Novice", -4)
			f.send("shield", "up")
			throw(other, d, e, "ThrowBack")
			other.run(18)
			d.send("hit", f.model, 1)
			T.expectEqual(f.blocks, 1)
			T.expectEqual(other.percents.C, nil)
		end)

		T.it("laisse saisir et projeter juste après un coup aérien posé, pas pendant sa récupération", function()
			for slot, lag in { AirNeutral = 14, AirForward = 30, AirDown = 35 } do
				for _, smooth in { false, true } do
					local label = slot .. (if smooth then ", bouclier pressé" else "")
					local server, a, b = duel()
					local landed = NOVICE.moves[slot].startup + 4
					strike(server, a, b, slot)
					server.run(b.launch.hitlag + 4)
					a.send("end", if smooth then 0 else lag, landed)
					if not smooth then
						server.run(4)
						T.expect(not throw(server, a, b, "ThrowForward"), label .. " : trop tôt")
						server.run(lag)
					else
						server.run(4)
					end
					local before = server.percents.B
					T.expect(throw(server, a, b, "ThrowForward"), label .. " : saisie")
					server.run(20)
					T.expectEqual(server.percents.B - before, 12, label .. " : projection")
				end
			end
		end)

		T.it(
			"Talon plongeant sur un lanceur : refusé tant qu'il est intangible, puis il touche et libère la cible",
			function()
				local server, a, b = duel()
				local c = server.join("C", "Novice", -3)
				c.y = 3
				T.expect(throw(server, a, b, "ThrowBack"), "saisie")
				c.send("start", "AirDown", 1)
				server.run(9)
				for index = 1, 8 do
					c.send("hit", a.model, index * 2 - 1, index)
					-- Images 9 et 18 de la projection : la première est intangible, la suivante non
					T.expectEqual(server.percents.A or 0, math.max(index - 1, 0) * 3, "coup " .. index)
					server.run(9)
				end
				T.expectEqual(b.launches, 0, "elle n'est pas projetée")
				T.expectEqual(b.model.attributes.CombatGrab, "", "elle est libérée")
			end
		)

		T.it("compte aussi la pause d'un tiers refusé pendant une projection, une seule fois", function()
			for _, refused in { false, true } do
				local server, a, b = duel()
				local c = server.join("C", "Novice", -4)
				throw(server, a, b, "ThrowBack")
				server.run(12)
				if refused then
					c.send("airdodge", false)
				end
				server.run(6)
				if refused then
					for _ = 1, 10 do
						a.send("hit", c.model, 1)
						server.run(1)
					end
					T.expectEqual(server.percents.C, nil, "intangible")
				else
					server.run(10)
				end
				-- Départ à l'image 46, retardé de la pause d'un coup de 10 points
				server.run(16 + (if refused then 8 else 0))
				T.expectEqual(b.launches, 0, "pas encore")
				server.run(3)
				T.expectEqual(b.launches, 1, "partie")
			end
		end)
	end)

	T.describe("Coups des lots 2 et 3 ensemble : simulation", function()
		-- Cette méthode permet de composer les entrées d'un tick.
		local function input(held: { [string]: any }?)
			local result =
				{ moveX = 0, run = false, jump = false, down = false, up = false, attack = false, shield = false }
			for key, value in held or {} do
				result[key] = value
			end
			return result
		end

		T.it("saisit au premier tick libre après un coup aérien posé, puis projette", function()
			for _, character in { NOVICE, Characters.Chud } do
				for _, slot in { "AirNeutral", "AirForward", "AirBack", "AirUp", "AirDown" } do
					local move = character.moves[slot]
					local state = Duel.aloft(character, STAGE, 0, 0.1, -30)
					state.moveId, state.moveSeq, state.moveTick = slot, 1, move.landingWindow.from
					local waited = 0
					repeat
						waited += 1
						-- Touche de saisie pressée sans arrêt : elle ne passe pas pendant la récupération
						state = Fighter.step(state, input({ grab = true, grabPressed = true }), character, STAGE)
					until state.moveId == "Grab" or waited > 80
					T.expect(waited > move.landingLag and waited <= move.landingLag + 8, slot .. " : " .. waited)
					while #Fighter.activeShapes(state, character) == 0 do
						state = Fighter.step(state, input(), character, STAGE)
					end
					state = Fighter.beginHold(state, "B")
					local held = 0
					repeat
						held += 1
						state = Fighter.step(state, input({ moveX = 1, tapX = 1 }), character, STAGE)
					until state.moveId == "ThrowForward" or held > 30
					T.expectEqual(state.moveId, "ThrowForward", slot)
				end
			end
		end)
	end)
end
