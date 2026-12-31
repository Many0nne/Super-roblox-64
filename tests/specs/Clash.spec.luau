-- Vérifie les règles des attaques qui se croisent (issue #97, Shared.Combat.Clash) avec les vrais kits, et le recul de leur
-- auteur dans la simulation (Shared.Combat.Fighter) : durée, vitesse et distance de chaque coup, bord, coup reçu, coup sans
-- recul, en l'air. Le jugement par le serveur est dans ClashServer.spec.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local Clash = loader:require("src/shared/Combat/Clash")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local KIT = NOVICE.moves
	local STAGE = Stages.Main
	local States = Fighter.States
	local GROUND = STAGE.platforms[1].rect
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }
	local MASHING = { moveX = 1, run = true, jump = true, down = false, up = false, attack = true, shield = true }

	-- Cette méthode permet de décrire une attaque en cours lorsqu'un test ne précise que son coup, son tick et sa place.
	local function swing(slot: string, tick: number, x: number, facing: number, changes: { [string]: any }?)
		local result = { move = KIT[slot], tick = tick, charge = 0, facing = facing, x = x, y = 0, struck = {} }
		for key, value in changes or {} do
			result[key] = value
		end
		return result
	end

	-- Cette méthode permet de dire comment finit la rencontre de deux coups face à face à la même hauteur, à toute distance et
	-- à tout moment : « = », « > », « < », ou « · » si leurs zones ne peuvent pas se toucher. Plusieurs signes : cela dépend de la zone
	-- (Ruée, plus faible en fin de fenêtre).
	local function outcome(first: string, second: string): string
		local seen = {}
		-- Cette méthode permet de placer une zone à chaque tick où elle frappe : elle suit son membre.
		local function placed(slot: string, facing: number)
			local shapes = {}
			for _, hitbox in KIT[slot].hitboxes do
				for tick = hitbox.from, hitbox.to do
					local shape = Hitboxes.place(hitbox, 0, 0, facing, 0, tick)
					table.insert(shapes, { shape = shape, damage = Moves.hitOf(KIT[slot], hitbox).damage })
				end
			end
			return shapes
		end
		local others = placed(second, -1)
		for _, a in placed(first, 1) do
			for _, b in others do
				local from = b.shape.x
				for step = 0, 60 do
					b.shape.x = from + step / 5
					if Hitboxes.crosses(a.shape, b.shape) then
						local lost, won = Clash.isCancelled(a.damage, b.damage), Clash.isCancelled(b.damage, a.damage)
						seen[if lost and won then "=" elseif won then ">" else "<"] = true
						break
					end
				end
				b.shape.x = from
			end
		end
		local result = (if seen["<"] then "<" else "")
			.. (if seen["="] then "=" else "")
			.. (if seen[">"] then ">" else "")
		return if result == "" then "·" else result
	end

	T.describe("Attaques qui se croisent : règle", function()
		T.it("n'épargne une attaque qu'à partir de 10 dégâts d'écart, chacune jugée séparément", function()
			for _, case in { { 10, 10 }, { 19, 10 }, { 10, 19 } } do
				T.expect(Clash.isCancelled(case[1], case[2]) and Clash.isCancelled(case[2], case[1]), "les deux")
			end
			T.expect(not Clash.isCancelled(20, 10) and Clash.isCancelled(10, 20), "écart de 10")
		end)

		T.it("donne le résultat attendu pour chaque paire de coups au sol", function()
			local order = {
				"GroundNeutral",
				"TiltForward",
				"TiltUp",
				"TiltDown",
				"DashAttack",
				"SmashForward",
				"SmashUp",
				"SmashDown",
				"LedgeAttack",
			}
			local expected = {
				"= < = = <= < < < =",
				"> = = = = = = = =",
				"= = = · = = = · =",
				"= = · = = = · = =",
				"=> = = = = = · = =",
				"> = = = = = = = >",
				"> = = · · = = · >",
				"> = · = = = · = =>",
				"= = = = = < < <= =",
			}
			for row, first in order do
				local line = {}
				for _, second in order do
					table.insert(line, outcome(first, second))
				end
				T.expectEqual(table.concat(line, " "), expected[row], first)
			end
		end)

		T.it("croise les zones hors de portée des corps, pendant leurs fenêtres seulement", function()
			local a = Clash.zones(swing("TiltForward", 10, 0, 1), "B")
			local b = Clash.zones(swing("TiltForward", 10, 8, -1), "A")
			local meeting = Clash.meet(a, b)
			T.expect(meeting ~= nil, "zones qui se touchent")
			T.expectNear(meeting.x, 4, 1e-6, "entre les deux")
			T.expectEqual(meeting.first, 13)
			local body = Hitboxes.hurtRect(8, 0, Hitboxes.hurtbox(NOVICE.hurtboxes))
			T.expect(not Hitboxes.overlaps(a[1].shape, body), "le corps, lui, est hors de portée")
			T.expectEqual(#Clash.zones(swing("TiltForward", 8, 0, 1), "B"), 0, "avant la fenêtre")
			T.expectEqual(#Clash.zones(swing("TiltForward", 16, 0, 1), "B"), 0, "après")
			T.expectEqual(#Clash.zones(swing("TiltForward", 6, 0, 1), "B", 0, 2), 0)
			T.expectEqual(#Clash.zones(swing("TiltForward", 7, 0, 1), "B", 0, 2), 3, "tolérance")
			T.expectEqual(Clash.meet(a, Clash.zones(swing("TiltForward", 10, 8.6, -1), "A")), nil, "trop loin")
		end)

		T.it("croise encore deux zones qui se touchaient quand l'une des horloges a 2 ticks de retard", function()
			-- Le poing du Montant monte : 2 ticks plus tard, il est au-dessus du pied du Coup d'élan
			local crossed = Clash.between(swing("TiltForward", 9, 0, 1), "A", swing("TiltUp", 6, 6, -1), "B")
			T.expect(crossed ~= nil, "au même instant")
			crossed = Clash.between(swing("TiltForward", 9, 0, 1), "A", swing("TiltUp", 8, 6, -1), "B")
			T.expect(crossed ~= nil, "le Montant vu 2 ticks plus tard")
		end)

		T.it("ne donne à une zone que ses vraies places, à la tolérance de temps près", function()
			for _, slot in { "TiltUp", "TiltDown", "SmashForward" } do
				local move = KIT[slot]
				for tick = move.startup - 3, move.startup + move.active + 5 do
					for tolerance = 0, 3, 3 do
						local zones = Clash.zones(swing(slot, tick + 0.4, 0, 1), "B", 0, tolerance)
						local expected = 0
						for _, hitbox in move.hitboxes do
							for at = math.max(hitbox.from, tick - tolerance), math.min(hitbox.to, tick + tolerance) do
								expected += 1
								local x, y = Hitboxes.center(hitbox, at)
								local found = false
								for _, zone in zones do
									found = found or (zone.shape.x == x and zone.shape.y == y)
								end
								T.expect(found, string.format("%s, tick %d, place du tick %d", slot, tick, at))
							end
						end
						T.expectEqual(
							#zones,
							expected,
							string.format("%s, tick %d, à %d près", slot, tick, tolerance)
						)
					end
				end
			end
		end)

		T.it("ignore un adversaire déjà touché ou déjà croisé", function()
			local struck = Clash.mark({}, KIT.TiltForward, "B")
			T.expectEqual(#Clash.zones(swing("TiltForward", 10, 0, 1, { struck = struck }), "B"), 0)
			T.expectEqual(#Clash.zones(swing("TiltForward", 10, 0, 1, { struck = struck }), "C"), 3)
		end)

		T.it("compte les dégâts chargés sans les arrondir, juste sous et juste au seuil", function()
			-- Charge minimale pour passer un coup de `damage` points
			for _, case in
				{
					{ "SmashForward", 9, 18 },
					{ "SmashForward", 10, 27 },
					{ "SmashForward", 12, 45 },
					{ "SmashForward", 13, 53 },
					{ "SmashUp", 9, 0 },
					{ "SmashUp", 10, 8 },
					{ "SmashUp", 12, 24 },
					{ "SmashUp", 13, 32 },
					{ "SmashDown", 9, 29 },
					{ "SmashDown", 10, 38 },
					{ "SmashDown", 12, 57 },
				}
			do
				local slot, damage, ticks = case[1], case[2], case[3]
				local tick = KIT[slot].startup + 1
				for charge = math.max(ticks - 1, 0), ticks do
					local own = Clash.zones(swing(slot, tick, 0, 1, { charge = charge }), "B")[1].damage
					T.expectEqual(
						Clash.isCancelled(own, damage),
						charge < ticks,
						string.format("%s chargé %d contre %d", slot, charge, damage)
					)
				end
			end
		end)

		T.it(
			"laisse les coups aériens, le gravity coil, la saisie, les projections et les objets hors de la règle",
			function()
				for _, slot in Moves.filledSlots(KIT) do
					local ground = Moves.CATEGORY_OF[slot] == Moves.Categories.Ground
						or slot == "LedgeAttack"
						or slot == "GetUpAttack"
					T.expectEqual(Clash.isGrounded(KIT[slot]), ground, slot)
				end
				for id, character in Characters do
					T.expectEqual(character.moves.LedgeAttack.steady, true, id .. " : attaque de remontée sans recul")
					T.expectEqual(character.moves.GetUpAttack.steady, true, id .. " : attaque de relevé sans recul")
				end
				T.expectEqual(KIT.SpecialDown.projectile.ignoresClash, true, "bombe")
				T.expect(not KIT.SpecialNeutral.projectile.ignoresClash, "fusée")
			end
		)

		T.it("croise un cercle et une boîte", function()
			local circle = Hitboxes.place({ shape = "circle", x = 0, y = 0, radius = 1 }, 0, 0, 1)
			local box = { shape = "box", x = 0, y = 0, halfWidth = 1, halfHeight = 1 }
			T.expect(Hitboxes.crosses(circle, Hitboxes.place(box, 1.7, 1.7, 1)), "coin atteint")
			T.expect(not Hitboxes.crosses(circle, Hitboxes.place(box, 1.8, 1.8, 1)), "coin manqué")
			T.expect(Hitboxes.crosses(Hitboxes.place(box, 1.9, 0, 1), circle), "dans les deux sens")
			T.expect(Hitboxes.crosses(Hitboxes.place(box, 0, 0, 1), Hitboxes.place(box, 1.9, 1.9, 1)))
		end)

		T.it("refuse un kit incohérent", function()
			local kit = table.clone(KIT)
			kit.AirNeutral = table.clone(KIT.AirNeutral)
			kit.AirNeutral.steady = true
			kit.SpecialNeutral = table.clone(KIT.SpecialNeutral)
			kit.SpecialNeutral.projectile = table.clone(KIT.SpecialNeutral.projectile)
			kit.SpecialNeutral.projectile.ignoresClash = true
			T.expectEqual(#Moves.validate(kit), 2)
		end)
	end)

	-- Cette méthode permet de faire frapper un combattant au sol, puis d'annuler son coup, lorsqu'un test suit son recul.
	local function cancelled(slot: string, damage: number, x: number?, direction: number?)
		local state = Fighter.step(Fighter.newState(x or 0, 0, 1, NOVICE, STAGE), NEUTRAL, NOVICE, STAGE)
		state.moveId = slot
		state.moveTick = KIT[slot].startup + 1
		return Fighter.applyRebound(state, NOVICE, "B", Clash.rebound(damage, direction or -1)), state
	end

	T.describe("Attaques qui se croisent : recul", function()
		T.it("fige, puis repousse chaque coup le temps et la distance prévus, sans contrôle", function()
			-- Coup, dégâts, pause, recul (ticks), vitesse de départ (studs/s), distance (studs)
			for _, case in
				{
					{ "GroundNeutral", 2, 5, 8, 10.1, 0.13 },
					{ "DashAttack", 10, 8, 21, 28.2, 1.35 },
					{ "TiltUp", 10, 8, 21, 28.2, 1.35 },
					{ "TiltDown", 12, 9, 24, 32.7, 1.86 },
					{ "DashAttack", 12, 9, 24, 32.7, 1.9 },
					{ "TiltForward", 13, 9, 26, 35.0, 2.15 },
					{ "SmashDown", 16, 10, 30, 41.8, 3.1 },
					{ "SmashForward", 17, 10, 32, 44.0, 3.5 },
					{ "SmashUp", 18, 11, 34, 46.3, 3.9 },
					{ "SmashUp", 25.2, 13, 45, 62.6, 7.3 },
				}
			do
				local slot, damage, pause, ticks, speed, distance = table.unpack(case)
				local name = slot .. " " .. damage
				local state = cancelled(slot, damage)
				T.expectEqual(state.moveId, nil, name .. " : coup abandonné")
				for _ = 1, pause do
					T.expectEqual(state.name, States.Rebound, name)
					T.expectEqual(state.body.x, 0, name .. " : figé")
					state = Fighter.step(state, MASHING, NOVICE, STAGE)
				end
				T.expectNear(state.body.vx, -speed, 0.06, name .. " : vitesse")
				for tick = 1, ticks do
					state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
					T.expectEqual(state.name, States.Rebound, name .. " : tick " .. tick)
				end
				T.expectNear(-state.body.x, distance, 0.08, name .. " : distance")
				T.expectEqual(Fighter.step(state, NEUTRAL, NOVICE, STAGE).name, States.Idle, name .. " : fini")
			end
		end)

		T.it("n'obéit à rien jusqu'à la fin", function()
			local state = cancelled("SmashForward", 17)
			for _ = 1, 10 + 32 - 7 do
				state = Fighter.step(state, MASHING, NOVICE, STAGE)
				T.expectEqual(state.name, States.Rebound)
			end
			T.expectEqual(state.moveId, nil)
			T.expectEqual(state.body.facing, 1, "le regard ne change pas")
		end)

		T.it("tombe du bord, et y reprend la main", function()
			local state = cancelled("SmashUp", 25.2, GROUND.left + 1)
			local fell = 0
			while state.name == States.Rebound do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				fell += 1
			end
			T.expectEqual(state.name, States.Fall)
			T.expect(fell < 13 + 45 and state.rebound == 0, "avant la fin du recul")
			T.expect(state.body.vx < 0, "il garde son élan")
		end)

		T.it("est interrompu par un coup reçu et par une saisie", function()
			for _, ticks in { 3, 20 } do
				local state = cancelled("SmashForward", 17)
				for _ = 1, ticks do
					state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				end
				local hit = Fighter.applyHit(state, blow(20, 30, 20, 4))
				for _ = 1, 4 do
					hit = Fighter.step(hit, NEUTRAL, NOVICE, STAGE)
				end
				T.expectNear(hit.body.pushX, 20, 1e-9, "l'éjection, pas le recul")
				T.expectEqual(hit.rebound, 0)
				local held = Fighter.applyHeld(state, 2, 0, -1, 90)
				held = Fighter.step(held, NEUTRAL, NOVICE, STAGE)
				T.expectEqual(held.name, States.Held)
				T.expectEqual(held.body.x, 2)
				-- Déjà éjecté ou tenu, il ne recule pas
				T.expectEqual(Fighter.applyRebound(hit, NOVICE, "B", Clash.rebound(17, 1)), hit)
				T.expectEqual(Fighter.applyRebound(held, NOVICE, "B", Clash.rebound(17, 1)), held)
			end
		end)

		T.it(
			"se fige seulement en l'air ou sans recul demandé : le coup va à son terme, sans toucher l'adversaire",
			function()
				local state = Fighter.step(Fighter.newState(0, 0, 1, NOVICE, STAGE), NEUTRAL, NOVICE, STAGE)
				state.moveId, state.moveTick = "LedgeAttack", 5
				local after = Fighter.applyRebound(state, NOVICE, "B", { hitlag = 8, ticks = 0, vx = 0 })
				T.expectEqual(after.moveId, "LedgeAttack")
				T.expectEqual(after.hitlag, 8)
				local targets = {
					{ id = "B", x = 2, y = 0, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes) },
					{ id = "C", x = 2, y = 0, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes) },
				}
				local strikes = Fighter.detectHits(after, NOVICE, targets)
				T.expectEqual(#strikes, 1)
				T.expectEqual(strikes[1].id, "C")
				local flying = Fighter.newState(0, 20, 1, NOVICE, STAGE)
				flying.moveId, flying.moveTick = "AirForward", 8
				after = Fighter.applyRebound(flying, NOVICE, nil, { hitlag = 9, ticks = 0, vx = 0 })
				T.expectEqual(after.moveId, "AirForward")
				T.expectEqual(after.hitlag, 9)
				-- Pause arrivée après la fin du coup annulé : ce qu'il fait maintenant continue
				local late = { hitlag = 9, ticks = 0, vx = 0, slot = "AirNeutral" }
				T.expectEqual(Fighter.applyRebound(flying, NOVICE, nil, late), flying)
				-- Déjà sorti du bord quand le recul arrive : pause, puis chute, sans le coup que le serveur a oublié
				after = Fighter.applyRebound(flying, NOVICE, "B", Clash.rebound(12, -1))
				T.expectEqual(after.moveId, nil)
				T.expectEqual(after.hitlag, 9)
				T.expectEqual(after.rebound, 0)
			end
		)
	end)
end
