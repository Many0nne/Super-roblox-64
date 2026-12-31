-- Vérifie le déroulé des coups (Shared.Combat.Moves) : kit du premier personnage cohérent, phases image par image,
-- zones actives, choix du coup selon les entrées, et contrôle des données.
return function(T, Loader)
	local loader = Loader.new()
	local Moves = loader:require("src/shared/Combat/Moves")
	local Characters = loader:require("src/shared/Characters")

	local Slots = Moves.Slots
	local Phases = Moves.Phases

	T.describe("Moves", function()
		T.it("tient une structure de moveset commune : 23 emplacements en 6 catégories", function()
			local counts = { Ground = 8, Air = 5, Special = 3, Defense = 5, Ledge = 1, Down = 1 }
			local total = 0
			for category, expected in counts do
				T.expectEqual(#Moves.BY_CATEGORY[category], expected, "emplacements de " .. category)
				total += expected
			end
			T.expectEqual(#Moves.ORDER, total, "tous les emplacements sont dans ORDER")

			local seen = {}
			for _, slot in Moves.ORDER do
				T.expect(Slots[slot] == slot, slot .. " : absent de Slots")
				T.expect(not seen[slot], slot .. " : en double dans ORDER")
				T.expect(Moves.CATEGORY_OF[slot] ~= nil, slot .. " : sans catégorie")
				seen[slot] = true
			end
			for slot in Slots do
				T.expect(seen[slot], slot .. " : absent de ORDER")
			end
			-- Deux absences voulues : pas de spécial latéral, pas de projection haute ni basse
			T.expectEqual(Slots.SpecialForward, nil)
			T.expectEqual(Slots.ThrowUp, nil)
			T.expectEqual(Slots.ThrowDown, nil)

			-- Les emplacements exigés aujourd'hui sont un sous-ensemble de la structure
			for _, slot in Moves.REQUIRED do
				T.expect(seen[slot], slot .. " : exigé mais hors de la structure")
			end
		end)

		T.it("accepte un kit qui laisse vide un emplacement réservé, pas un emplacement exigé", function()
			local kit = table.clone(Characters.Novice.moves)
			T.expectEqual(table.concat(Moves.validate(kit), " ; "), "", "kit du Novice, emplacements vides compris")
			T.expectEqual(#Moves.filledSlots(kit), #Moves.REQUIRED, "le Novice remplit les emplacements exigés")

			kit.AirUp = nil
			T.expectEqual(table.concat(Moves.validate(kit), " ; "), "AirUp : coup manquant")
		end)

		T.it("chaque personnage a un kit complet et cohérent", function()
			for id, character in Characters do
				local problems = table.concat(Moves.validate(character.moves), " ; ")
				T.expectEqual(problems, "", "kit de " .. id)
				T.expectEqual(table.concat(Moves.validatePoses(character.poses), " ; "), "", "poses de " .. id)
				T.expect(
					character.hurtboxes.Standing.right > 0 and character.hurtboxes.Standing.height > 0,
					id .. " : boîte vide"
				)
			end
		end)

		T.it("déroule un coup image par image : préparation, fenêtre active, récupération", function()
			for slot, move in Characters.Novice.moves do
				local total = Moves.duration(move)
				T.expectEqual(total, move.startup + move.active + move.recovery, slot)
				T.expectEqual(Moves.phase(move, 0), nil, slot .. " avant le début")
				T.expectEqual(Moves.phase(move, total + 1), nil, slot .. " après la fin")
				local counts = { [Phases.Startup] = 0, [Phases.Active] = 0, [Phases.Recovery] = 0 }
				local order = {}
				for tick = 1, total do
					local phase = Moves.phase(move, tick)
					counts[phase] += 1
					if order[#order] ~= phase then
						table.insert(order, phase)
					end
				end
				T.expectEqual(counts[Phases.Startup], move.startup, slot .. " préparation")
				T.expectEqual(counts[Phases.Active], move.active, slot .. " fenêtre active")
				T.expectEqual(counts[Phases.Recovery], move.recovery, slot .. " récupération")
				T.expectEqual(table.concat(order, ">"), "Startup>Active>Recovery", slot .. " ordre des phases")
			end
		end)

		T.it("ne touche que pendant la fenêtre de chaque zone", function()
			for slot, move in Characters.Novice.moves do
				for tick = 1, Moves.duration(move) do
					local active = Moves.activeHitboxes(move, tick)
					-- Projection arrière : le corps de la cible frappe avant qu'elle parte
					local swung = Moves.THROWS[slot] and Moves.phase(move, tick) == Phases.Startup
					if Moves.phase(move, tick) ~= Phases.Active and not swung then
						T.expectEqual(#active, 0, string.format("%s tick %d : zone hors fenêtre active", slot, tick))
					end
					for _, index in active do
						local from, to = Moves.window(move, move.hitboxes[index])
						T.expect(tick >= from and tick <= to, slot .. " : zone active hors de sa fenêtre")
					end
				end
				-- Au moins une zone touche à chaque tick de la fenêtre active (sauf roulade et projections, sans zone, et
				-- l'attaque de relevé, qui frappe derrière puis devant ; un coup multiple s'interrompt entre deux coups)
				local whole = slot ~= Slots.GetUpAttack and not Moves.THROWS[slot] and not Moves.isMultiple(move)
				local strikes = #move.hitboxes > 0 and whole
				for tick = move.startup + 1, if strikes then move.startup + move.active else 0 do
					T.expect(
						#Moves.activeHitboxes(move, tick) > 0,
						string.format("%s tick %d : rien ne touche", slot, tick)
					)
				end
			end
		end)

		T.it("donne à une zone sa propre fenêtre et son propre coup quand elle les précise", function()
			local hit = { damage = 1, push = { angle = 0, growth = 100, base = 1 } }
			local strong = { damage = 9, push = { angle = 90, growth = 100, base = 5 } }
			local move = {
				id = "GroundNeutral",
				label = "essai",
				air = false,
				startup = 4,
				active = 6,
				recovery = 5,
				hit = hit,
				hitboxes = {
					{ shape = "circle", x = 1, y = 3, radius = 1, from = 5, to = 6, hit = strong },
					{ shape = "box", x = 1, y = 3, halfWidth = 1, halfHeight = 1 },
				},
				pose = {},
			}
			T.expectEqual(table.concat(Moves.activeHitboxes(move, 5), ","), "1,2")
			T.expectEqual(table.concat(Moves.activeHitboxes(move, 7), ","), "2")
			T.expectEqual(table.concat(Moves.activeHitboxes(move, 11), ","), "")
			T.expectEqual(Moves.hitOf(move, move.hitboxes[1]), strong)
			T.expectEqual(Moves.hitOf(move, move.hitboxes[2]), hit)
		end)

		T.it("choisit le coup au sol selon les directions tenues", function()
			local slot, facing = Moves.select(true, 0, false, false, 1)
			T.expectEqual(slot, Slots.GroundNeutral)
			T.expectEqual(facing, 1)
			slot, facing = Moves.select(true, -1, false, false, 1)
			T.expectEqual(slot, Slots.TiltForward)
			T.expectEqual(facing, -1, "le coup avant se porte dans la direction tenue")
			slot = Moves.select(true, 0.3, false, false, 1)
			T.expectEqual(slot, Slots.TiltForward, "un stick peu incliné suffit")
			T.expectEqual(Moves.select(true, 0, true, false, 1), Slots.TiltUp)
			T.expectEqual(Moves.select(true, 0, false, true, 1), Slots.TiltDown)
			slot, facing = Moves.select(true, -1, true, false, 1)
			T.expectEqual(slot, Slots.TiltUp, "haut l'emporte sur la direction")
			T.expectEqual(facing, -1)
		end)

		T.it("choisit le coup en l'air, dont le coup arrière", function()
			T.expectEqual(Moves.select(false, 0, false, false, 1), Slots.AirNeutral)
			T.expectEqual(Moves.select(false, 0, true, false, 1), Slots.AirUp)
			T.expectEqual(Moves.select(false, 1, false, true, 1), Slots.AirDown)
			local slot, facing = Moves.select(false, 1, false, false, 1)
			T.expectEqual(slot, Slots.AirForward)
			T.expectEqual(facing, 1)
			-- Direction pressée dans le dos au tick même de l'attaque
			slot, facing = Moves.select(false, -1, false, false, 1)
			T.expectEqual(slot, Slots.AirBack)
			T.expectEqual(facing, 1, "le regard ne change pas")
			slot, facing = Moves.select(false, 1, false, false, -1)
			T.expectEqual(slot, Slots.AirBack, "tourné vers la gauche")
			T.expectEqual(facing, -1)
		end)

		T.it("signale un kit incohérent", function()
			local broken = table.clone(Characters.Novice.moves)
			broken.TiltUp = nil
			local jab = table.clone(broken.GroundNeutral)
			jab.startup = 0
			jab.hitboxes =
				{ { shape = "triangle", x = 0, y = 0 }, { shape = "circle", x = 0, y = 0, radius = 1, from = 99 } }
			jab.animation = nil
			jab.pose = { Tail = { 0, 0, 0 }, Neck = { 0, 0 } }
			jab.hit = { damage = -1, push = { angle = 400, growth = -1, base = 1 } }
			broken.GroundNeutral = jab
			broken.Special = table.clone(broken.AirUp)
			local problems = table.concat(Moves.validate(broken), " ; ")
			for _, expected in
				{
					"TiltUp : coup manquant",
					"durées invalides",
					"forme inconnue triangle",
					"fenêtre hors de la fenêtre active",
					"articulation inconnue Tail",
					"attend 3 ou 6 nombres",
					"dégâts négatifs",
					"angle hors de -180 à 180",
					"éjection négative",
					"Special : emplacement inconnu",
					"Special : id différent de la clé",
				}
			do
				T.expect(string.find(problems, expected, 1, true) ~= nil, "problème attendu : " .. expected)
			end
		end)

		T.it("borne l'enchaînement de deux coups", function()
			local moves = Characters.Novice.moves
			T.expectEqual(Moves.minimumInterval(moves.TiltForward), Moves.duration(moves.TiltForward))
			T.expectEqual(Moves.minimumInterval(moves.AirDown), Moves.duration(moves.AirDown))
			T.expectEqual(Moves.minimumInterval(moves.SpecialUp), moves.SpecialUp.landingLag)
		end)
	end)
end
