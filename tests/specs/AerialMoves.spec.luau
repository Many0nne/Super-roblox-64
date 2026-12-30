-- Vérifie les coups aériens tirés de la référence (issue #128, lot 3) : durées, dégâts, éjection et portée de chaque coup, tels que le
-- relevé les donne ; partie faible d'un coup à deux forces ; Talon plongeant en coup multiple, seul, au bouclier, contré, croisé par une
-- fusée, et jugé par le serveur.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local Duel = loader:require("tests/lib/Duel")(loader)
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Stages = loader:require("src/shared/Stages")
	local newServer = loader:require("tests/lib/CombatServer")(Loader)

	local STAGE = Stages.Main
	local NOVICE = Characters.Novice

	-- Préparation, fenêtre, fin ; dégâts forts, puis tick et dégâts de la partie faible ; angle, croissance, base (forte, puis faible) ;
	-- portée debout au plus près et au plus loin, à la meilleure hauteur (studs). Percée et Talon plongeant portent moins loin devant que la
	-- référence : le corps reste sur sa trajectoire (issue #144)
	local EXPECTED = {
		AirNeutral = { 2, 34, 13, 14, 11, 11, { 361, 100, 15 }, { 361, 100, 0 }, -3.3, 4.3 },
		AirForward = { 10, 16, 13, 16, 15, 10, { 361, 100, 10 }, { 361, 100, 0 }, -1.6, 7.35 },
		AirBack = { 9, 10, 20, 16, 14, 10, { 361, 100, 10 }, { 361, 100, 0 }, -6.7, 4.1 },
		AirUp = { 1, 10, 28, 12, 5, 9, { 80, 120, 0 }, { 70, 120, 0 }, -3.8, 6.0 },
		AirDown = { 9, 23, 6, 3, nil, nil, { -70, 100, 0 }, nil, -2.9, 6.5 },
	}

	-- Cette méthode permet de donner les écarts extrêmes où un coup touche une cible debout, l'attaquant de 0 à 7 studs au-dessus d'elle.
	local function reach(slot: string, character): (number, number)
		local near, far = math.huge, -math.huge
		local hurtbox = Hitboxes.hurtbox(character.hurtboxes)
		local state = Fighter.newState(0, 0, 1, character, STAGE)
		state.moveId = slot
		for tick = 1, Moves.duration(character.moves[slot]) do
			state.moveTick = tick
			for height = 0, 7, 0.5 do
				state.body.y = height
				for step = -90, 100 do
					local target = { id = "B", x = step / 10, y = 0, hurtbox = hurtbox }
					if
						(step / 10 < near or step / 10 > far)
						and #Fighter.detectHits(state, character, { target }) > 0
					then
						near, far = math.min(near, step / 10), math.max(far, step / 10)
					end
				end
			end
		end
		return near, far
	end

	-- Cette méthode permet de lancer le Talon plongeant en l'air sur une cible en l'air, et de le jouer jusqu'au bout.
	local function stomp(character, options)
		local attacker = Duel.aloft(character, STAGE, 0, 60)
		attacker.moveId, attacker.moveSeq = "AirDown", 1
		local target = Duel.aloft(NOVICE, STAGE, 1.6, 58)
		return Duel.run(STAGE, attacker, character, target, NOVICE, options.ticks or 100, options)
	end

	T.describe("Coups aériens de la référence", function()
		for slot, expected in EXPECTED do
			T.it(slot .. " : durées, dégâts, éjection et portée du relevé", function()
				for id, character in Characters do
					local move = character.moves[slot]
					for index, key in { "startup", "active", "recovery" } do
						T.expectEqual(move[key], expected[index], id .. " " .. key)
					end
					for tick = move.startup + 1, move.startup + move.active do
						local index = Moves.activeHitboxes(move, tick)[1]
						if index then
							local weak = expected[5] ~= nil and tick >= expected[5]
							local hit = Moves.hitOf(move, move.hitboxes[index])
							local push = expected[if weak then 8 else 7]
							T.expectEqual(hit.damage, expected[if weak then 6 else 4], id .. " tick " .. tick)
							T.expectEqual(hit.push.angle, push[1], id .. " angle")
							T.expectEqual(hit.push.growth, push[2], id .. " croissance")
							T.expectEqual(hit.push.base, push[3], id .. " base")
							T.expectEqual(hit.push.fixed, if slot == "AirDown" then 30 else nil, id .. " force fixe")
						end
					end
				end
				local near, far = reach(slot, NOVICE)
				T.expectNear(near, expected[9], 0.15, "au plus près")
				T.expectNear(far, expected[10], 0.15, "au plus loin")
			end)
		end

		T.it("ne retouche pas avec sa partie faible une cible déjà touchée, mais en touche une autre", function()
			for _, slot in { "AirNeutral", "AirForward", "AirBack", "AirUp" } do
				local move = NOVICE.moves[slot]
				local state = Fighter.newState(0, 60, 1, NOVICE, STAGE)
				state.body.grounded = false
				state.moveId = slot
				local seen = { A = 0, B = 0 }
				-- La cible A est partout où il frappe, B n'arrive qu'avec la partie faible
				for tick = 1, Moves.duration(move) - 1 do
					state.moveTick = tick
					local index = Moves.activeHitboxes(move, tick)[1]
					local at = if index then move.hitboxes[index] else { x = 0, y = 0 }
					local targets = {}
					for id, from in { A = 1, B = EXPECTED[slot][5] } do
						if tick >= from then
							local box = Hitboxes.hurtbox(NOVICE.hurtboxes)
							table.insert(targets, { id = id, x = at.x, y = 60 + at.y - 2, hurtbox = box })
						end
					end
					for _, strike in Fighter.detectHits(state, NOVICE, targets) do
						seen[strike.id] += 1
						state = Fighter.registerHit(state, strike.id, 0, strike.group)
					end
				end
				T.expectEqual(seen.A, 1, slot .. " : une fois")
				T.expectEqual(seen.B, 1, slot .. " : l'autre aussi")
			end
		end)
	end)

	T.describe("Talon plongeant : coup multiple", function()
		T.it("porte huit coups de 3 points en trois images de coup, quel que soit le pourcentage", function()
			for _, character in { NOVICE, Characters.Chud } do
				for _, percent in { 0, 60, 150 } do
					local ended = nil
					local blows, _, _, after = stomp(character, {
						percent = percent,
						watch = function(tick, attacker)
							ended = ended or (if attacker.moveId then nil else tick)
						end,
					})
					T.expectEqual(#blows, 8)
					T.expectEqual(after, percent + 24)
					for index, blow in blows do
						T.expectEqual(blow.moveTick, 10 + 3 * (index - 1), "tick du coup " .. index)
						T.expectEqual(blow.damage, 3)
						-- Six ticks de pause à chaque coup, trois images de coup entre deux
						T.expectEqual(blow.tick, 10 + 9 * (index - 1), "durée vécue")
					end
					T.expectEqual(ended, 38 + 8 * 6, "les pauses allongent le coup")
				end
			end
		end)

		T.it("accompagne la cible sans l'envoyer sous le stage", function()
			local blows, attacker, target = stomp(NOVICE, { ticks = 82 })
			T.expectEqual(#blows, 8)
			T.expectNear(target.body.y, attacker.body.y, 3, "à la même hauteur que lui")
			T.expect(target.body.x > 0 and target.body.x < 9, "devant lui")
			T.expect(target.downKind == nil, "jamais mise à terre")
			T.expect(target.hitstun > 0, "encore étourdie au dernier coup")
		end)

		T.it("use le bouclier de chaque coup, sans le laisser agir entre deux", function()
			local attacker = Duel.aloft(NOVICE, STAGE, 0, 3.4, 0)
			attacker.moveId, attacker.moveSeq, attacker.moveTick = "AirDown", 1, 9
			local guard = { moveX = 0, run = false, jump = false, down = false, attack = false, shield = true }
			local target = Fighter.step(Fighter.newState(1.6, 0, -1, NOVICE, STAGE), guard, NOVICE, STAGE)
			local before = target.shield
			local blows, _, blocked = Duel.run(STAGE, attacker, NOVICE, target, NOVICE, 24, {
				guard = function()
					return guard
				end,
			})
			T.expect(#blows >= 2, #blows .. " coups")
			for _, blow in blows do
				T.expect(blow.blocked, "bloqué")
			end
			T.expectNear(before - blocked.shield, #blows * 3, 1e-6, "3 points par coup, rien pendant le figement")
		end)
	end)

	T.describe("Talon plongeant : serveur", function()
		-- Cette méthode permet de porter les huit coups comme un client le fait : à leur tick, pauses comprises. `each` : après chaque coup.
		local function hammer(server, a, b, each: ((number) -> ())?)
			local move = a.combatant.character.moves.AirDown
			a.send("start", "AirDown", 1)
			server.run(move.startup)
			for index = 1, 8 do
				a.send("hit", b.model, index * 2 - 1, index)
				if each then
					each(index)
				end
				server.run(9)
			end
		end

		-- Cette méthode permet de monter A au-dessus de B, à portée du talon.
		local function duel(characterId: string?)
			local server = newServer()
			local a, b = server.join("A", "Novice", 0), server.join("B", characterId or "Novice", 3)
			a.y = 3
			return server, a, b
		end

		T.it("accepte les huit coups, une seule entrée dans la file d'usure", function()
			local server, a, b = duel()
			-- Cette méthode permet de porter un Coup d'élan et de rendre ses dégâts.
			local function kick(): number
				local before = server.percents.B or 0
				a.send("start", "TiltForward", 1)
				server.run(8)
				a.send("hit", b.model, 1)
				local dealt = server.percents.B - before
				server.run(60)
				return dealt
			end
			T.expectEqual(kick(), 13)
			hammer(server, a, b)
			T.expectEqual(server.percents.B, 13 + 24)
			T.expectEqual(b.launches, 9)
			server.run(60)
			-- Le Talon n'a pris qu'une place : le Coup d'élan est au deuxième rang (× 0,82). Huit places l'auraient rendu frais
			T.expectEqual(kick(), 11)
		end)

		T.it("refuse un même coup annoncé deux fois, et un coup trop en avance", function()
			local server, a, b = duel()
			a.send("start", "AirDown", 1)
			server.run(9)
			a.send("hit", b.model, 1)
			a.send("hit", b.model, 2)
			a.send("hit", b.model, 1)
			T.expectEqual(server.percents.B, 3, "le même groupe")
			a.send("hit", b.model, 15)
			T.expectEqual(server.percents.B, 3, "le huitième coup, 21 images trop tôt")
		end)

		T.it("compte la pause des coups refusés : les premiers dans le vide, les suivants touchent", function()
			-- Intangible pendant les trois premiers coups (esquive), puis hors de portée pour le serveur seulement
			for _, case in { "intangible", "loin" } do
				local server, a, b = duel()
				if case == "loin" then
					b.x = 20
				end
				a.send("start", "AirDown", 1)
				server.run(4)
				if case == "intangible" then
					b.send("airdodge", false)
				end
				server.run(5)
				for index = 1, 8 do
					if index == 4 then
						b.x = 3
					end
					a.send("hit", b.model, index * 2 - 1, index)
					T.expectEqual(server.percents.B or 0, math.max(index - 3, 0) * 3, case .. ", coup " .. index)
					server.run(9)
				end
			end
		end)

		T.it("ne laisse pas des coups refusés allonger l'attaque plus que huit pauses", function()
			-- Cette méthode permet d'envoyer à chaque tick tous les coups refusés possibles sur B, puis de juger un vrai coup sur C au tick `at`.
			local function flood(x: number, at: number): boolean
				local server, a, b = duel()
				local c = server.join("C", "Novice", 3)
				b.x = x
				a.send("start", "AirDown", 1)
				for _ = 1, at do
					server.run(1)
					for index = 1, 16 do
						a.send("hit", b.model, index)
					end
				end
				a.send("hit", c.model, 15)
				return server.percents.C ~= nil
			end
			-- Huitième coup : images 31 et 32, 12 ticks de marge, 8 pauses de 6 au plus
			T.expect(flood(20, 32 + 48), "au plus tard d'un client honnête")
			T.expect(not flood(20, 32 + 48 + 14), "pas au-delà")
			-- Cible trop loin pour qu'on ait pu la croire touchée : aucune pause
			T.expect(flood(60, 32 + 10), "dans la marge ordinaire")
			T.expect(not flood(60, 32 + 14), "rien de gagné")
		end)

		T.it("ne compte rien pour un coup à un seul groupe : la marge ordinaire suffit au gravity coil", function()
			for late, accepted in { [0] = true, [7] = true, [14] = false } do
				local server, a, b = duel()
				local c = server.join("C", "Novice", 2)
				a.y = 0
				b.x = 2
				b.send("airdodge", false)
				server.run(4)
				a.send("start", "SpecialUp", 1)
				server.run(4)
				a.send("hit", b.model, 1)
				T.expectEqual(server.percents.B, nil, "refusé : intangible")
				-- Figé 7 ticks chez lui, il peut toucher un autre combattant jusqu'à la fin de sa fenêtre
				server.run(4 + late)
				a.send("hit", c.model, 1)
				T.expectEqual(server.percents.C ~= nil, accepted, late .. " ticks après la fenêtre")
			end
		end)

		T.it("bloqué, chaque coup retire 3,6 à la réserve", function()
			local server, a, b = duel()
			b.send("shield", "up")
			hammer(server, a, b)
			T.expectEqual(server.percents.B, nil)
			T.expectEqual(b.blocks, 8)
		end)

		T.it("croisé par une fusée, il l'annule, se fige sans reculer et continue de frapper", function()
			local server = newServer()
			local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", 15)
			b.y = 4.5
			a.send("start", "SpecialNeutral", 1)
			server.run(28)
			b.send("start", "AirDown", -1)
			server.run(12)
			T.expect(a.cancelled ~= nil, "la fusée disparaît")
			T.expectEqual(b.rebound.ticks, 0)
			T.expectEqual(b.rebound.hitlag, 6, "la pause d'un coup de 3 points")
			a.x = 12
			server.run(10)
			b.send("hit", a.model, 5)
			T.expectEqual(server.percents.A, 3, "le martèlement continue")
		end)

		T.it("contré, il ne rend que le coup reçu, au minimum du contre", function()
			local server, a, b = duel("Chud")
			b.send("start", "SpecialDown", -1)
			server.run(6)
			a.send("start", "AirDown", 1)
			server.run(9)
			a.send("hit", b.model, 1)
			T.expectEqual(server.percents.B, nil, "rien d'encaissé")
			-- 3 points × 1,3 : sous le minimum du contre
			T.expect(b.counter ~= nil, "il riposte")
			T.expectEqual(b.counter.damage, 8)
			-- Riposte intangible : la suite du martèlement ne la coupe pas
			server.run(9)
			a.send("hit", b.model, 3)
			T.expectEqual(server.percents.B, nil)
		end)
	end)
end
