-- Vérifie que le serveur entier (Server.CombatService) juge le bouclier (issue #146), en lui envoyant les messages que des clients
-- enverraient : réserve et bulle à lui, coup qui perce ce qui dépasse, figement qu'un client modifié n'écourte pas, casse dont il
-- tient le déroulé, appuis, messages qui se croisent, objets et corps d'une projection. Services Roblox et horloge simulés.
return function(T, Loader)
	local newServer = Loader.new():require("tests/lib/CombatServer")(Loader)

	-- Cette méthode permet de monter le cas courant : A (à gauche) face à B à `gap` studs (3 par défaut).
	local function duel(gap: number?, attackerId: string?)
		local server = newServer()
		return server, server.join("A", attackerId or "Novice", 0), server.join("B", "Novice", gap or 3)
	end

	-- Cette méthode permet de lire l'annonce du bouclier d'un combattant : genre, valeur, suite.
	local function shieldOf(fighter): (string?, number, number)
		local kind, value, more =
			string.match(fighter.model.attributes.CombatShield or "", "^%d+:(%a+):(%-?[%d%.]+):(%d+)$")
		return kind, tonumber(value) or 0, tonumber(more) or 0
	end

	-- Cette méthode permet de lire la situation au sol annoncée d'un combattant.
	local function downOf(fighter): string?
		return string.match(fighter.model.attributes.CombatDown or "", "^%d+:(%a+)")
	end

	-- Cette méthode permet de porter un coup jusqu'à sa première image active, puis de l'annoncer ; `dx`, `dy` : où l'attaquant se voyait.
	local function strike(server, attacker, target, slot: string, dx: number?, dy: number?)
		local move = attacker.combatant.character.moves[slot]
		attacker.send("start", slot, if target.x >= attacker.x then 1 else -1, attacker.x)
		server.run(move.startup + 1)
		attacker.send("hit", target.model, 1, 1, dx, dy, move.startup + 1)
	end

	-- Cette méthode permet d'user le bouclier levé d'un combattant jusqu'à ce qu'il lui reste au plus `reserve` points.
	local function wear(server, fighter, reserve: number)
		fighter.send("shield", "up")
		server.run((55 - reserve) * 16)
	end

	T.describe("Bouclier : serveur", function()
		T.it("tient la réserve, et l'annonce avec le figement d'un coup bloqué", function()
			local server, a, b = duel()
			b.send("shield", "up")
			local kind, reserve, frozen = shieldOf(b)
			T.expectEqual(kind, "up")
			T.expectNear(reserve, 55, 0.01)
			T.expectEqual(frozen, 0)
			strike(server, a, b, "TiltForward")
			T.expectEqual(b.blocks, 1)
			T.expectEqual(b.launches, 0)
			T.expectEqual(server.percents.B, nil)
			kind, reserve, frozen = shieldOf(b)
			T.expectEqual(kind, "up")
			T.expect(reserve <= 42 and reserve > 41, "13 points : " .. reserve)
			T.expectEqual(frozen, 9 + 26)
		end)

		T.it("ne laisse pas saisir de plus loin une cible derrière sa bulle", function()
			-- Cette méthode permet de donner l'écart le plus grand où le serveur accepte une saisie, bouclier levé ou non.
			local function reach(shielding: boolean): number
				local far = 0
				for gap = 3, 14, 0.25 do
					local server, a, b = duel(gap)
					if shielding then
						b.send("shield", "up")
					end
					a.send("start", "Grab", 1, a.x)
					server.run(a.combatant.character.moves.Grab.startup + 1)
					a.send("grab", b.model, 1)
					if b.grabbed then
						far = gap
					end
				end
				return far
			end
			local open, guarded = reach(false), reach(true)
			T.expect(open > 3, "saisie à découvert : " .. open)
			T.expect(guarded > 3, "saisie derrière le bouclier : " .. guarded)
			T.expect(guarded <= open + 0.5, string.format("%.2f derrière la bulle, %.2f sans", guarded, open))
		end)

		T.it("refuse ce qu'un client modifié tente pendant son figement, et l'accepte ensuite", function()
			local server, a, b = duel()
			b.send("shield", "up")
			strike(server, a, b, "TiltForward")
			server.run(5)
			-- Il prétend avoir baissé son bouclier et frappe, saisit, roule ou esquive
			for _, slot in { "GroundNeutral", "Grab", "DodgeRoll", "SpecialNeutral" } do
				b.send("start", slot, -1, b.x)
				T.expectEqual(b.model.attributes.CombatMove, nil, slot)
			end
			b.send("airdodge", false)
			T.expectEqual(b.model.attributes.CombatMove, nil, "esquive")
			b.send("shield", "down")
			b.send("start", "GroundNeutral", -1, b.x)
			T.expectEqual(b.model.attributes.CombatMove, nil, "bouclier baissé trop tard")
			server.run(9 + 26 - 5 - 6 + 1)
			b.send("start", "GroundNeutral", -1, b.x)
			T.expect(string.find(b.model.attributes.CombatMove or "", "GroundNeutral"), "figement écoulé")
		end)

		T.it("laisse agir celui qui avait déjà sauté quand il apprend qu'il a bloqué", function()
			local server, a, b = duel()
			b.combatant.ping = function()
				return 0.1
			end
			b.send("shield", "up")
			strike(server, a, b, "TiltForward")
			server.run(3)
			b.send("shield", "down")
			b.y = 4
			server.run(3)
			b.send("start", "AirNeutral", -1, b.x)
			T.expect(string.find(b.model.attributes.CombatMove or "", "AirNeutral"), "messages croisés")
			-- Le même saut, annoncé bien après avoir appris le coup : refusé
			server, a, b = duel()
			b.send("shield", "up")
			strike(server, a, b, "TiltForward")
			server.run(12)
			b.send("shield", "down")
			b.y = 4
			server.run(3)
			b.send("start", "AirNeutral", -1, b.x)
			T.expectEqual(b.model.attributes.CombatMove, nil, "figement écourté")
		end)

		T.it("bloque sur la bulle, laisse passer sur ce qui en dépasse, et donne le doute au bouclier", function()
			-- Montant de face, à toutes les distances : on cherche où il perce
			local pierced, blocked = 0, 0
			for _, reserve in { 55, 30, 6 } do
				for gap = 1, 8, 0.5 do
					local server, a, b = duel(gap)
					b.facing = -1
					wear(server, b, reserve)
					strike(server, a, b, "TiltUp", -gap, 0)
					if b.launches > 0 then
						pierced += 1
						T.expect(reserve < 42, "jamais plein")
						T.expectEqual(shieldOf(b), nil, "percé, le bouclier tombe")
						T.expectEqual(b.blocks, 0)
					elseif b.blocks > 0 then
						blocked += 1
					end
				end
			end
			T.expect(blocked > 20, blocked .. " bloqués")
			T.expect(pierced > 0, "aucun ne perce")
		end)

		T.it("ne laisse pas un client modifié percer en mentant sur sa place, ni sur sa bulle", function()
			-- Bouclier plein : aucune place annoncée ne perce
			for dx = -12, 12, 2 do
				for _, dy in { -8, 0, 8 } do
					local server, a, b = duel()
					b.send("shield", "up")
					strike(server, a, b, "GroundNeutral", dx, dy)
					T.expectEqual(b.launches, 0, dx .. " ; " .. dy)
					T.expectEqual(b.blocks, 1)
				end
			end
			for _, wrong in { "loin", 0 / 0, math.huge, {} } do
				local server, a, b = duel()
				b.send("shield", "up")
				strike(server, a, b, "GroundNeutral", wrong :: any, wrong :: any)
				T.expectEqual(b.blocks, 1, tostring(wrong))
			end
		end)

		T.it("casse sous un coup : intangible jusqu'à ce qu'il soit relevé, puis sonné, puis libre", function()
			local server, a, b = duel()
			server.percents.B = 50
			wear(server, b, 10)
			strike(server, a, b, "TiltForward")
			T.expectEqual(b.blocks, 1)
			local kind, total, dizzyAt = shieldOf(b)
			T.expectEqual(kind, "break")
			T.expectNear(total - dizzyAt, 440, 1.01, "490 moins 50 %")
			T.expectNear(dizzyAt, 9 + 61 + 26 + 30, 4)
			T.expectEqual(#server.quakes, 1, "l'image tremble")
			server.run(1)
			T.expectEqual(downOf(b), "BreakFly")
			-- Rien ne le touche ni ne le saisit tant qu'il n'est pas relevé
			server.run(50)
			strike(server, a, b, "GroundNeutral")
			T.expectEqual(b.launches, 0, "en l'air")
			server.run(20)
			T.expectEqual(downOf(b), "BreakCrash")
			server.run(26)
			T.expectEqual(downOf(b), "BreakStand")
			b.send("start", "GroundNeutral", -1, b.x)
			b.send("shield", "up")
			T.expectEqual(b.model.attributes.CombatMove, nil, "aucune action")
			T.expectEqual((shieldOf(b)), "break")
			server.run(30)
			T.expectEqual(downOf(b), nil, "sonné")
			strike(server, a, b, "GroundNeutral")
			T.expectEqual(b.launches, 1, "vulnérable")
			T.expectEqual(shieldOf(b), nil, "il en sort")
			server.run(60)
			b.send("shield", "up")
			local up, reserve = shieldOf(b)
			T.expectEqual(up, "up")
			T.expect(reserve >= 30 and reserve <= 40, "réserve rendue, puis rechargée : " .. reserve)
		end)

		T.it("finit une casse à son heure, plus tôt si son client annonce des appuis", function()
			for _, presses in { 0, 20 } do
				local server, a, b = duel()
				wear(server, b, 10)
				strike(server, a, b, "TiltForward")
				local _, total, dizzyAt = shieldOf(b)
				server.run(dizzyAt)
				for _ = 1, presses do
					b.send("mash")
					server.run(6)
				end
				server.run(total - dizzyAt - presses * (6 + 4) - 8)
				T.expectEqual((shieldOf(b)), "break", presses .. " appuis : pas encore")
				b.send("start", "GroundNeutral", -1, b.x)
				T.expectEqual(b.model.attributes.CombatMove, nil)
				server.run(10)
				T.expectEqual(shieldOf(b), nil, "fini")
				b.send("start", "GroundNeutral", -1, b.x)
				T.expect(string.find(b.model.attributes.CombatMove or "", "GroundNeutral"), "libre")
			end
		end)

		T.it("casse un bouclier tenu trop longtemps, que son client le dise ou non, une seule fois", function()
			for _, late in { 0, 3, 12 } do
				local server, a = duel()
				a.send("shield", "up")
				server.run(880 + late)
				a.send("shield", "break")
				local kind, total, dizzyAt = shieldOf(a)
				T.expectEqual(kind, "break", "message en retard de " .. late)
				T.expectNear(total - dizzyAt, 490, 1.01)
				T.expectEqual(a.blocks, if late > 6 then 1 else 0, "prévenu s'il ne l'a pas dit à temps")
				local before = a.model.attributes.CombatShield
				a.send("shield", "break")
				T.expectEqual(a.model.attributes.CombatShield, before, "annoncé une seule fois")
			end
		end)

		T.it("laisse un bouclier lâché au dernier point", function()
			local server, a = duel()
			a.send("shield", "up")
			server.run(883)
			a.send("shield", "down")
			T.expectEqual(shieldOf(a), nil)
			server.run(10)
			T.expectEqual(shieldOf(a), nil, "ni cassé")
			a.send("shield", "up")
			T.expectEqual((shieldOf(a)), "up")
		end)

		T.it(
			"retient la réserve la plus basse, la sienne ou celle qu'annonce le client en levant son bouclier",
			function()
				for claimed, kept in { [30] = 30, [54] = 54, [900] = 55, [-4] = 1 } do
					local server, a = duel()
					server.run(1)
					a.send("shield", "up", claimed)
					local _, reserve = shieldOf(a)
					T.expectNear(reserve, kept, 0.01, "annoncé " .. claimed)
				end
				for _, wrong in { "beaucoup", 0 / 0 } do
					local _, a = duel()
					a.send("shield", "up", wrong :: any)
					local _, reserve = shieldOf(a)
					T.expectNear(reserve, 55, 0.01)
				end
			end
		)

		T.it("sonne celui qui annonce une casse sans raison, sans le rendre intangible", function()
			local server, a, b = duel()
			b.send("shield", "up")
			server.run(10)
			b.send("shield", "break")
			T.expectEqual((shieldOf(b)), "break")
			strike(server, a, b, "GroundNeutral")
			T.expectEqual(b.launches, 1)
		end)

		T.it("oublie une casse quand il est saisi ou retiré du jeu", function()
			local server, a, b = duel()
			wear(server, b, 10)
			strike(server, a, b, "TiltForward")
			local _, _, dizzyAt = shieldOf(b)
			server.run(dizzyAt + 5)
			local grab = a.combatant.character.moves.Grab
			a.send("start", "Grab", 1, a.x)
			server.run(grab.startup + 1)
			a.send("grab", b.model, 1)
			T.expect(b.grabbed, "saisi")
			T.expectEqual(shieldOf(b), nil)
			server, a, b = duel()
			wear(server, b, 10)
			strike(server, a, b, "TiltForward")
			server.run(5)
			server.service.reset("B", b)
			T.expectEqual(shieldOf(b), nil)
			T.expectEqual(downOf(b), nil)
		end)

		T.it("arrête la fusée, la bombe et le corps d'une projection arrière", function()
			local server, a, b = duel(4)
			b.send("shield", "up")
			local def = server.Characters.Novice.moves.SpecialNeutral.projectile
			local object = server.Projectile.spawn(def, a.x, a.y, 1)
			object.x = 1
			local use = server.service.newUse("A", "SpecialNeutral")
			server.service.serverExplosion(a.combatant, "SpecialNeutral", object, use)
			T.expectEqual(b.launches, 0)
			T.expectEqual(b.blocks, 1, "atteint par sa bulle")
			-- Le lanceur derrière son bouclier encaisse sa propre bombe pareil
			server, a = duel(40)
			a.send("shield", "up")
			local bomb = server.Projectile.spawn(server.Characters.Novice.moves.SpecialDown.projectile, 0, 0, 1)
			server.service.serverExplosion(a.combatant, "SpecialDown", bomb, server.service.newUse("A", "SpecialDown"))
			T.expectEqual(a.launches, 0)
			T.expectEqual(a.blocks, 1)
		end)

		T.it("la riposte d'un contre se bloque au bouclier", function()
			local server, a, b = duel(3, "Chud")
			a.send("start", "SpecialDown", 1)
			server.run(12)
			b.send("start", "GroundNeutral", -1, b.x)
			server.run(4)
			b.send("hit", a.model, 1)
			T.expect(a.counter ~= nil, "contré")
			server.run(8)
			b.send("shield", "up")
			server.run(3)
			a.send("hit", b.model, 1)
			T.expectEqual(b.launches, 0)
		end)
	end)
end
