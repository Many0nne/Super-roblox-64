-- Vérifie que le serveur entier (Server.CombatService) use les coups répétés (issue #104) sur tous les chemins de dégâts, en lui
-- envoyant les messages que des clients enverraient : coups, bouclier, explosions, projections, contre, croisements, mannequin,
-- et ce qui vide la file.
return function(T, Loader)
	local newServer = Loader.new():require("tests/lib/CombatServer")(Loader)

	-- Cette méthode permet de monter A (Novice) face à B à `distance` studs.
	local function duel(characterId: string?, distance: number?)
		local server = newServer()
		return server, server.join("A", "Novice", 0), server.join("B", characterId or "Novice", distance or 3)
	end

	-- Cette méthode permet de lancer un coup et d'attendre sa première zone, image serveur à chaque tick.
	local function swing(server, attacker, target, slot: string)
		local move = attacker.combatant.character.moves[slot]
		attacker.send("start", slot, if target.x >= attacker.x then 1 else -1)
		if move.chargeable then
			attacker.send("charge", 0)
		end
		server.run(server.Moves.strikesFrom(move) - 1)
	end

	-- Cette méthode permet de porter un coup du début à la fin sur une cible remise à 0 %, et de rendre les dégâts infligés.
	local function land(server, attacker, target, slot: string): number
		local move = attacker.combatant.character.moves[slot]
		server.percents[target.id] = 0
		swing(server, attacker, target, slot)
		attacker.send("hit", target.model, 1)
		local dealt = server.percents[target.id]
		server.run(server.Moves.duration(move) + target.launch.hitlag)
		return dealt
	end

	-- Cette méthode permet de lire la réserve de bouclier annoncée d'un combattant.
	local function reserve(fighter): number
		return tonumber(string.match(fighter.model.attributes.CombatShield, ":up:([%d%.]+)$")) :: number
	end

	-- Cette méthode permet d'attraper la cible puis de la projeter ; rend les dégâts et l'éjection de la projection.
	local function throw(server, attacker, target, slot: string)
		local kit = attacker.combatant.character.moves
		attacker.send("start", "Grab", 1)
		server.run(kit.Grab.startup)
		attacker.send("grab", target.model, 1)
		attacker.send("start", slot, 1)
		server.run(kit[slot].startup + 1)
		local dealt, launch = server.percents[target.id], target.launch
		server.run(60)
		return dealt, launch
	end

	T.describe("Usure des coups : serveur", function()
		T.it("un coup frais donne exactement les dégâts et l'éjection du kit", function()
			local loader = Loader.new()
			local Knockback = loader:require("src/shared/Combat/Knockback")
			local tested = 0
			for _, id in { "Novice", "Chud" } do
				local kit = newServer().Characters[id].moves
				for slot, move in kit do
					-- L'attaque de remontée et celle de relevé demandent un rebord, un écrasement
					-- et une projection, une prise
					local reachable = slot ~= "LedgeAttack" and slot ~= "GetUpAttack" and slot ~= "ThrowBack"
					if move.hit and #move.hitboxes > 0 and reachable then
						local server = newServer()
						local a, b = server.join("A", id, 0), server.join("B", "Novice", 2)
						server.percents.B = 40
						swing(server, a, b, slot)
						a.send("hit", b.model, 1)
						local hit = server.Moves.hitOf(move, move.hitboxes[1])
						local after = 40 + hit.damage
						T.expectEqual(server.percents.B, after, id .. " " .. slot)
						local tuning = server.CombatConfig.TUNING
						local expected = Knockback.launch(hit, after, 100, 1, 1, tuning, true)
						local weight = b.combatant.character.movement.weight
						if weight ~= 100 then
							expected = Knockback.launch(hit, after, weight, 1, 1, tuning, true)
						end
						for key, value in expected.impulse do
							T.expectEqual(b.launch.impulse[key], value, id .. " " .. slot .. " " .. key)
						end
						for _, key in { "vx", "vy", "hitstun", "hitlag" } do
							T.expectEqual(b.launch[key], expected[key], id .. " " .. slot .. " " .. key)
						end
						tested += 1
					end
				end
			end
			T.expect(tested >= 26, tested .. " coups")
		end)

		T.it("use un coup répété, dégâts et éjection, sans le cumuler", function()
			local server, a, b = duel()
			T.expectEqual(land(server, a, b, "TiltForward"), 13)
			local fresh = b.launch.vx
			for _ = 1, 5 do
				T.expectEqual(land(server, a, b, "TiltForward"), 10)
			end
			T.expect(b.launch.vx < fresh, "éjecté moins fort")
			T.expectEqual(land(server, a, b, "TiltUp"), 10, "un autre coup est frais")
		end)

		T.it("rafraîchit un coup à mesure que d'autres touchent", function()
			local others = { "TiltUp", "TiltDown", "AirBack", "AirDown" }
			for count, expected in { [0] = 13, 14, 16, 17, 17 } do
				local server, a, b = duel()
				land(server, a, b, "SmashForward")
				for index = 1, count do
					land(server, a, b, others[index])
				end
				T.expectEqual(land(server, a, b, "SmashForward"), expected, count .. " coups entre les deux")
			end
		end)

		T.it("compte la charge avant l'usure et l'arrondi", function()
			local server, a, b = duel()
			land(server, a, b, "SmashForward")
			server.percents.B = 0
			a.send("start", "SmashForward", 1)
			server.run(30)
			a.send("charge", 30)
			server.run(server.Characters.Novice.moves.SmashForward.startup)
			a.send("hit", b.model, 1)
			-- 17 × 1,2 = 20,4 ; × 0,75 = 15,3
			T.expectEqual(server.percents.B, 16)
		end)

		T.it("n'use pas un coup dans le vide, bloqué, ou refusé sur une cible intangible", function()
			local server, a, b = duel()
			swing(server, a, b, "TiltForward")
			server.run(60)
			T.expectEqual(land(server, a, b, "TiltForward"), 13, "dans le vide")
			server, a, b = duel()
			b.send("shield", "up")
			swing(server, a, b, "TiltForward")
			a.send("hit", b.model, 1)
			T.expectEqual(b.blocks, 1)
			b.send("shield", "down")
			server.run(60)
			T.expectEqual(land(server, a, b, "TiltForward"), 13, "bloqué")
			server, a, b = duel()
			b.send("airdodge", false)
			a.send("start", "GroundNeutral", 1)
			server.run(5)
			a.send("hit", b.model, 1)
			T.expectEqual(b.launches, 0, "intangible")
			server.run(60)
			a.send("start", "GroundNeutral", 1)
			server.run(1)
			T.expectEqual(server.service.factorOf(server.service.newUse("A", "GroundNeutral")), 1)
		end)

		T.it("retire moins de réserve au bouclier quand le coup est usé", function()
			local lost = {}
			for _, worn in { false, true } do
				local server, a, b = duel()
				if worn then
					land(server, a, b, "TiltForward")
					server.run(60)
				end
				b.send("shield", "up")
				swing(server, a, b, "TiltForward")
				a.send("hit", b.model, 1)
				T.expectEqual(b.blocks, 1)
				table.insert(lost, reserve(b))
			end
			local scale = newServer().CombatConfig.TUNING.shield.damageScale
			T.expectNear(lost[2] - lost[1], 3 * scale, 0.011)
		end)

		T.it(
			"donne une seule entrée et le même facteur à un coup qui touche deux cibles, ou plusieurs fois",
			function()
				local server, a, b = duel()
				local c = server.join("C", "Novice", 3)
				local character = table.clone(a.combatant.character)
				character.moves = table.clone(character.moves)
				local move = table.clone(character.moves.TiltForward)
				local zone = move.hitboxes[1]
				local second = table.clone(zone)
				second.group = 2
				move.hitboxes = { zone, second }
				character.moves.TiltForward = move
				server.service.setCharacter(a.combatant, character)
				-- Cette méthode permet de frapper B et C deux fois chacun d'une même exécution, et de rendre les dégâts de chaque coup.
				local function burst(): { number }
					local dealt = {}
					swing(server, a, b, "TiltForward")
					for index = 1, 2 do
						for _, target in { b, c } do
							server.percents[target.id] = 0
							a.send("hit", target.model, index)
							table.insert(dealt, server.percents[target.id])
						end
					end
					server.run(80)
					return dealt
				end
				T.expectEqual(table.concat(burst(), " "), "13 13 13 13")
				T.expectEqual(table.concat(burst(), " "), "10 10 10 10")
				land(server, a, b, "TiltUp")
				-- Quatre impacts, deux exécutions : le Coup d'élan est au deuxième rang
				T.expectEqual(table.concat(burst(), " "), "11 11 11 11")
			end
		)

		T.it("fige l'usure quand la zone apparaît, pas à l'impact", function()
			local server, a, b = duel()
			local def = server.Characters.Novice.moves.SpecialNeutral.projectile
			local c = server.join("C", "Novice", 40)
			land(server, a, b, "TiltForward")
			a.send("start", "SpecialNeutral", 1)
			server.run(40)
			swing(server, a, b, "TiltForward")
			server.run(1)
			-- La fusée touche C entre l'apparition de la zone et le coup porté : elle prendrait le premier rang
			local age = 40 + server.Moves.strikesFrom(server.Characters.Novice.moves.TiltForward) - (def.spawnTick - 1)
			c.x = def.x + def.vx * age / 60
			a.send("explode", "SpecialNeutral", age, { c.model })
			T.expectEqual(c.launches, 1, "la fusée touche")
			server.percents.B = 0
			a.send("hit", b.model, 1)
			T.expectEqual(server.percents.B, 10, "11 si elle était lue à l'impact")
		end)

		T.it(
			"fige aussi l'usure d'une attaque interrompue juste avant sa zone, encore jouée par son auteur",
			function()
				local server, a, b = duel()
				local def = server.Characters.Novice.moves.SpecialNeutral.projectile
				local c = server.join("C", "Novice", 40)
				land(server, a, b, "TiltForward")
				a.send("start", "SpecialNeutral", 1)
				server.run(40)
				a.send("start", "TiltForward", 1)
				b.send("start", "GroundNeutral", -1)
				server.run(4)
				b.send("hit", a.model, 1)
				T.expectEqual(a.launches, 1, "A est touché pendant sa préparation")
				local from = server.Moves.strikesFrom(server.Characters.Novice.moves.TiltForward)
				server.run(from - 4)
				local age = 40 + from - (def.spawnTick - 1)
				c.x = def.x + def.vx * age / 60
				a.send("explode", "SpecialNeutral", age, { c.model })
				T.expectEqual(c.launches, 1, "la fusée touche")
				server.percents.B = 0
				a.send("hit", b.model, 1)
				T.expectEqual(server.percents.B, 10, "11 si elle était lue à l'impact")
			end
		)

		T.it("réduit de moitié sur une cible écrasée après l'usure et son arrondi", function()
			local server, a, b = duel()
			land(server, a, b, "TiltForward")
			server.percents.B = 60
			swing(server, a, b, "SmashForward")
			a.send("hit", b.model, 1)
			server.run(80)
			b.send("down", "Crash", true)
			T.expectEqual(land(server, a, b, "TiltForward"), 5.5, "13 → 11 → 5,5")
		end)

		T.it("n'offre aucun moyen de rester frais à un client qui relance ou répète ses annonces", function()
			local server, a, b = duel()
			land(server, a, b, "TiltForward")
			for _ = 1, 6 do
				server.percents.B = 0
				-- Départs répétés pendant le coup, coups portés répétés, fins annoncées : rien ne change son usure
				a.send("start", "TiltForward", 1)
				for _ = 1, server.Characters.Novice.moves.TiltForward.startup do
					a.send("start", "TiltForward", 1)
					a.send("start", "TiltUp", 1)
					server.run(1)
				end
				a.send("hit", b.model, 1)
				a.send("hit", b.model, 1)
				a.send("end", 0, 1)
				T.expectEqual(server.percents.B, 10)
				server.run(60)
			end
		end)
	end)

	T.describe("Usure des coups : objets, prises, contre", function()
		-- Cette méthode permet de faire exploser la fusée de A sur B, partie il y a `age` ticks, et de rendre les dégâts.
		local function explode(server, a, b, age: number): number
			local def = server.Characters.Novice.moves.SpecialNeutral.projectile
			b.x = def.x + def.vx * age / 60
			server.percents.B = 0
			a.send("explode", "SpecialNeutral", age, { b.model })
			return server.percents.B
		end

		T.it("fige l'usure d'une fusée à son départ, et la garde jusqu'à l'explosion", function()
			local server, a, b = duel("Novice", 40)
			local spawn = server.Characters.Novice.moves.SpecialNeutral.projectile.spawnTick - 1
			a.send("start", "SpecialNeutral", 1)
			server.run(40)
			a.send("start", "SpecialNeutral", 1)
			server.run(spawn + 2)
			local full = server.Characters.Novice.moves.SpecialNeutral.projectile.explosion.hit.damage
			T.expectEqual(explode(server, a, b, 42), full)
			T.expectEqual(explode(server, a, b, 2), full, "partie avant que la première touche")
			server.run(40)
			a.send("start", "SpecialNeutral", 1)
			server.run(spawn + 5)
			T.expectEqual(explode(server, a, b, 5), math.ceil(full * 0.75))
		end)

		T.it("use la bombe contre son poseur sans jamais l'y compter", function()
			local server, a, b = duel("Novice", 60)
			local def = server.Characters.Novice.moves.SpecialDown.projectile
			-- Cette méthode permet de poser une bombe aux pieds de A et de rendre ce qu'il y perd.
			local function bomb(targets): number
				server.percents.A = 0
				a.send("start", "SpecialDown", 1)
				server.run(def.spawnTick - 1 + def.lifetime)
				a.send("explode", "SpecialDown", def.lifetime, targets)
				local lost = server.percents.A
				server.run(120)
				return lost
			end
			T.expectEqual(bomb({}), 12)
			T.expectEqual(bomb({}), 12, "se blesser n'use rien")
			b.x = 1.5
			bomb({ b.model })
			T.expectEqual(bomb({}), 9, "usée depuis qu'elle a touché B")
		end)

		T.it("use les dégâts d'une projection, jamais son éjection", function()
			local server, a, b = duel("Novice", 2)
			server.percents.B = 50
			local first, fresh = throw(server, a, b, "ThrowForward")
			T.expectEqual(first, 62)
			server.percents.B = 50
			local second, worn = throw(server, a, b, "ThrowForward")
			T.expectEqual(second, 59)
			T.expectEqual(worn.vx, fresh.vx)
			T.expectEqual(worn.vy, fresh.vy)
			T.expectEqual(worn.hitstun, fresh.hitstun)
		end)

		T.it("laisse le petit coup du maintien hors de la règle", function()
			local server, a, b = duel("Novice", 2)
			land(server, a, b, "TiltForward")
			server.percents.B = 0
			a.send("start", "Grab", 1)
			server.run(7)
			a.send("grab", b.model, 1)
			for _ = 1, 3 do
				server.run(20)
				a.send("pummel")
			end
			T.expectEqual(server.percents.B, 4.5, "ni usé")
			T.expectEqual(server.service.factorOf(server.service.newUse("A", "TiltForward")), 0.75, "ni compté")
		end)

		T.it("rend les dégâts usés du coup contré, qui n'entre pas dans la file", function()
			local server, a, b = duel("Chud")
			-- Cette méthode permet de frapper B pendant son contre, et de rendre les dégâts de la riposte à venir.
			local function countered(): number
				b.counter = nil
				b.send("start", "SpecialDown", 1)
				server.run(3)
				a.send("start", "TiltForward", 1)
				server.run(server.Characters.Novice.moves.TiltForward.startup + 1)
				a.send("hit", b.model, 1)
				local damage = b.counter.damage
				server.run(80)
				return damage
			end
			T.expectNear(countered(), 16.9, 1e-9)
			T.expectNear(countered(), 16.9, 1e-9, "contré : pas usé")
			land(server, a, b, "TiltForward")
			server.run(60)
			T.expectNear(countered(), 13, 1e-9, "10 × 1,3")
		end)

		T.it("use la riposte pour elle-même, à part du départ du contre", function()
			local server, a, b = duel("Chud")
			-- Cette méthode permet de faire contrer un Direct par B et de rendre ce que sa riposte inflige à A.
			local function riposte(): number
				server.percents.A = 0
				b.send("start", "SpecialDown", 1)
				server.run(8)
				a.send("start", "GroundNeutral", 1)
				server.run(4)
				a.send("hit", b.model, 1)
				server.run(8)
				b.send("hit", a.model, 1)
				local dealt = server.percents.A
				server.run(80)
				return dealt
			end
			T.expectEqual(riposte(), 8)
			T.expectEqual(riposte(), 6)
			local factorOf, newUse = server.service.factorOf, server.service.newUse
			T.expectEqual(factorOf(newUse("B", "SpecialDown")), 1, "le départ du contre reste frais")
		end)
	end)

	T.describe("Usure des coups : attaques qui se croisent", function()
		T.it("compare les dégâts usés : un Coup d'élan usé ne passe plus devant un Direct", function()
			for _, worn in { false, true } do
				local server, a, b = duel("Novice", 6)
				if worn then
					land(server, a, b, "TiltForward")
				end
				local kit = server.Characters.Novice.moves
				a.send("start", "TiltForward", 1)
				server.wait(kit.TiltForward.startup - kit.GroundNeutral.startup)
				b.send("start", "GroundNeutral", -1)
				server.wait(kit.GroundNeutral.startup)
				server.run(1)
				T.expectEqual(b.rebounds, 1)
				T.expectEqual(a.rebounds, if worn then 1 else 0)
				if worn then
					T.expectEqual(a.rebound.ticks, 21, "recul d'un coup de 10 points")
				end
			end
		end)

		T.it("compare les dégâts usés d'une fusée", function()
			for _, worn in { false, true } do
				local server, a, b = duel("Novice", 15)
				if worn then
					local use = server.service.newUse("A", "SpecialNeutral")
					use.history.queue = { { slot = "SpecialNeutral", number = use.number } }
				end
				a.send("start", "SpecialNeutral", 1)
				server.run(26)
				b.send("start", "SmashForward", -1)
				b.send("charge", 0)
				server.run(30)
				T.expect(a.cancelled ~= nil, "la fusée disparaît")
				-- 17 − 10 = 7 : sous les 9 points d'une fusée fraîche, pas sous les 7 d'une fusée usée
				T.expectEqual(b.rebounds, if worn then 0 else 1)
			end
		end)
	end)

	T.describe("Usure des coups : mannequin et remise à zéro", function()
		T.it("use les coups du mannequin comme ceux d'un joueur", function()
			local server, a, b = duel()
			local hit = server.Characters.Novice.moves.TiltForward.hit
			local def = server.Characters.Novice.moves.SpecialNeutral.projectile
			for _, expected in { 13, 10 } do
				server.percents.A = 0
				local use = server.service.newUse("B", "TiltForward")
				server.service.serverHit(b.combatant, "A", hit, use, -1, "Coup d'élan")
				T.expectEqual(server.percents.A, expected)
			end
			for _, expected in { 9, 7 } do
				server.percents.A = 0
				local use = server.service.newUse("B", "SpecialNeutral")
				local object = server.Projectile.spawn(def, 0, 0, -1)
				object.x = 0
				server.service.serverExplosion(b.combatant, "SpecialNeutral", object, use)
				T.expectEqual(server.percents.A, expected)
			end
		end)

		T.it("garde la file après une vie perdue, la vide à la partie suivante", function()
			local server, a, b = duel()
			land(server, a, b, "TiltForward")
			server.service.startLife("A")
			server.service.startLife("B")
			T.expectEqual(land(server, a, b, "TiltForward"), 10, "vie perdue")
			server.restart()
			T.expectEqual(land(server, a, b, "TiltForward"), 13, "nouvelle partie")
		end)

		T.it("vide la file au changement de personnage, pas en gardant le même", function()
			local server, a, b = duel()
			local Characters = server.Characters
			land(server, a, b, "TiltForward")
			server.service.setCharacter(a.combatant, Characters.Novice)
			T.expectEqual(land(server, a, b, "TiltForward"), 10, "réapparu avec le même")
			server.service.setCharacter(a.combatant, Characters.Chud)
			T.expectEqual(land(server, a, b, "TiltForward"), 18, "l'autre personnage : son coup à lui, frais")
			server.service.setCharacter(a.combatant, Characters.Novice)
			T.expectEqual(land(server, a, b, "TiltForward"), 13, "et retour")
		end)

		T.it("n'écrit pas dans la nouvelle file un objet lancé avant la remise à zéro", function()
			local server, a, b = duel("Novice", 40)
			local def = server.Characters.Novice.moves.SpecialNeutral.projectile
			a.send("start", "SpecialNeutral", 1)
			server.run(def.spawnTick - 1 + 20)
			server.restart()
			b.x = def.x + def.vx * 20 / 60
			a.send("explode", "SpecialNeutral", 20, { b.model })
			T.expectEqual(b.launches, 1)
			T.expectEqual(server.service.factorOf(server.service.newUse("A", "SpecialNeutral")), 1)
		end)

		T.it("oublie la file d'un joueur parti", function()
			local server, a, b = duel()
			land(server, a, b, "TiltForward")
			server.service.unregister("A", a)
			server.service.register(a.combatant, a)
			T.expectEqual(land(server, a, b, "TiltForward"), 13)
		end)
	end)
end
