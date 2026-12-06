-- Vérifie le déroulé des coups (Shared.Combat.Moves) : kit du premier personnage cohérent, phases image par image,
-- zones actives, choix du coup selon les entrées, et contrôle des données.
return function(T, Loader)
	local loader = Loader.new()
	local Moves = loader:require("src/shared/Combat/Moves")
	local Characters = loader:require("src/shared/Characters")

	local Slots = Moves.Slots
	local Phases = Moves.Phases

	T.describe("Moves", function()
		T.it("chaque personnage a un kit complet et cohérent", function()
			for id, character in Characters do
				local problems = table.concat(Moves.validate(character.moves), " ; ")
				T.expectEqual(problems, "", "kit de " .. id)
				T.expectEqual(table.concat(Moves.validatePoses(character.poses), " ; "), "", "poses de " .. id)
				T.expect(character.hurtbox.halfWidth > 0 and character.hurtbox.height > 0, id .. " : boîte vide")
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
					if Moves.phase(move, tick) ~= Phases.Active then
						T.expectEqual(#active, 0, string.format("%s tick %d : zone hors fenêtre active", slot, tick))
					end
					for _, index in active do
						local from, to = Moves.window(move, move.hitboxes[index])
						T.expect(tick >= from and tick <= to, slot .. " : zone active hors de sa fenêtre")
					end
				end
				-- Au moins une zone touche à chaque tick de la fenêtre active
				for tick = move.startup + 1, move.startup + move.active do
					T.expect(
						#Moves.activeHitboxes(move, tick) > 0,
						string.format("%s tick %d : rien ne touche", slot, tick)
					)
				end
			end
		end)

		T.it("donne à une zone sa propre fenêtre et son propre coup quand elle les précise", function()
			local hit = { damage = 1, angle = 0, baseKnockback = 1, knockbackGrowth = 1, hitlag = 0 }
			local strong = { damage = 9, angle = 90, baseKnockback = 5, knockbackGrowth = 5, hitlag = 2 }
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
			local slot, facing = Moves.select(true, 0, false, false, 1, false)
			T.expectEqual(slot, Slots.GroundNeutral)
			T.expectEqual(facing, 1)
			slot, facing = Moves.select(true, -1, false, false, 1, false)
			T.expectEqual(slot, Slots.GroundForward)
			T.expectEqual(facing, -1, "le coup avant se porte dans la direction tenue")
			slot = Moves.select(true, 0.3, false, false, 1, false)
			T.expectEqual(slot, Slots.GroundForward, "un stick peu incliné suffit")
			T.expectEqual(Moves.select(true, 0, true, false, 1, false), Slots.GroundUp)
			T.expectEqual(Moves.select(true, 0, false, true, 1, false), Slots.GroundDown)
			slot, facing = Moves.select(true, -1, true, false, 1, false)
			T.expectEqual(slot, Slots.GroundUp, "haut l'emporte sur la direction")
			T.expectEqual(facing, -1)
		end)

		T.it("choisit le coup en l'air, dont le coup arrière", function()
			T.expectEqual(Moves.select(false, 0, false, false, 1, false), Slots.AirNeutral)
			T.expectEqual(Moves.select(false, 0, true, false, 1, false), Slots.AirUp)
			T.expectEqual(Moves.select(false, 1, false, true, 1, false), Slots.AirDown)
			local slot, facing = Moves.select(false, 1, false, false, 1, false)
			T.expectEqual(slot, Slots.AirForward)
			T.expectEqual(facing, 1)
			-- Direction pressée dans le dos au tick même de l'attaque
			slot, facing = Moves.select(false, -1, false, false, 1, false)
			T.expectEqual(slot, Slots.AirBack)
			T.expectEqual(facing, 1, "le regard ne change pas")
			-- Demi-tour tout juste fait en l'air : le coup arrière reprend l'ancien regard
			slot, facing = Moves.select(false, -1, false, false, -1, true)
			T.expectEqual(slot, Slots.AirBack)
			T.expectEqual(facing, 1)
		end)

		T.it("signale un kit incohérent", function()
			local broken = table.clone(Characters.Novice.moves)
			broken.GroundUp = nil
			local jab = table.clone(broken.GroundNeutral)
			jab.startup = 0
			jab.hitboxes =
				{ { shape = "triangle", x = 0, y = 0 }, { shape = "circle", x = 0, y = 0, radius = 1, from = 99 } }
			jab.pose = { Tail = { 0, 0, 0 }, Neck = { 0, 0 } }
			jab.hit = { damage = -1, angle = 400, baseKnockback = 1, knockbackGrowth = 1, hitlag = 1 }
			broken.GroundNeutral = jab
			broken.Special = table.clone(broken.AirUp)
			local problems = table.concat(Moves.validate(broken), " ; ")
			for _, expected in
				{
					"GroundUp : coup manquant",
					"durées invalides",
					"forme inconnue triangle",
					"fenêtre hors de la fenêtre active",
					"articulation inconnue Tail",
					"attend 3 ou 6 nombres",
					"dégâts négatifs",
					"angle hors de 0 à 360",
					"Special : emplacement inconnu",
					"Special : id différent de la clé",
				}
			do
				T.expect(string.find(problems, expected, 1, true) ~= nil, "problème attendu : " .. expected)
			end
		end)

		T.it("borne l'enchaînement de deux coups", function()
			local moves = Characters.Novice.moves
			T.expectEqual(Moves.minimumInterval(moves.GroundForward), Moves.duration(moves.GroundForward))
			T.expectEqual(Moves.minimumInterval(moves.AirDown), moves.AirDown.landingLag)
		end)
	end)
end
