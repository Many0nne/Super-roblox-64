-- Vérifie les croisements que le serveur jugeait mal (issue #135) : départ arrivé juste après un coup déjà reçu, et élan d'avant
-- l'appui que le serveur n'a pas encore vu. Contrôle aussi ce qu'un client modifié pourrait en tirer.
return function(T, Loader)
	local loader = Loader.new()
	local newServer = loader:require("tests/lib/CombatServer")(Loader)
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local Clash = loader:require("src/shared/Combat/Clash")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE, STAGE = Characters.Novice, Stages.Main
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }
	local TICK = 1 / 60

	-- Cette méthode permet de monter A face à B, à portée d'un Direct ; `pings` : leurs allers-retours, en ticks.
	local function duel(pings: { number }?, distance: number?)
		local server = newServer()
		local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", distance or 5)
		b.facing = -1
		for index, fighter in { a, b } do
			local ping = if pings then pings[index] else 0
			fighter.combatant.ping = function()
				return ping * TICK
			end
		end
		return server, a, b
	end

	-- Cette méthode permet de faire porter un coup de A à B, dont le départ n'est pas encore arrivé.
	local function strikeFirst(server, a, b, slot: string?)
		a.send("start", slot or "GroundNeutral", 1, a.x)
		server.run(NOVICE.moves[slot or "GroundNeutral"].startup)
		a.send("hit", b.model, 1, 1)
	end

	-- Cette méthode permet de faire courir un combattant, vu par le serveur à `speed` studs par tick pendant `ticks` ticks.
	local function runUp(server, fighter, ticks: number, speed: number)
		for _ = 1, ticks do
			fighter.x += speed
			server.run(1)
		end
	end

	T.describe("Croisement : départ arrivé après un coup déjà reçu", function()
		T.it("reprend le coup et fait reculer les deux", function()
			for delay = 0, 1 do
				local server, a, b = duel()
				server.percents.B = 40
				strikeFirst(server, a, b)
				T.expectEqual(server.percents.B, 42, "le coup touche sans attendre")
				T.expectEqual(b.launches, 1)
				server.run(delay)
				b.send("start", "GroundNeutral", -1, b.x)
				T.expectEqual(server.percents.B, 40, delay .. " ticks : dégâts repris")
				T.expectEqual(a.rebounds, 1)
				T.expectEqual(b.rebounds, 1)
				T.expect(b.rebound.undo == -1 and not a.rebound.undo, "seul B reprend un coup reçu, du même regard")
				T.expect(a.rebound.vx < 0 and b.rebound.vx > 0)
				T.expectEqual(b.model.attributes.CombatStun, "")
				T.expectEqual(#server.clashes, 1)
				-- Son propre coup, parti avant la nouvelle, ne touche plus
				b.send("hit", a.model, 1, 1)
				T.expectEqual(a.launches, 0)
				T.expectEqual(
					server.service.factorOf(server.service.newUse("A", "GroundNeutral")),
					1,
					"rien dans la file"
				)
			end
		end)

		T.it("laisse acquis un coup plus ancien, à connexions égales", function()
			for _, pings in { { 0, 0 }, { 12, 12 }, { 12, 0 } } do
				local server, a, b = duel(pings)
				strikeFirst(server, a, b)
				server.run(2)
				b.send("start", "GroundNeutral", -1, b.x)
				T.expectEqual(server.percents.B, 2, "il a appuyé après avoir été touché")
				T.expectEqual(a.rebounds + b.rebounds, 0)
			end
		end)

		T.it("compte le retard propre au plus lent des deux, et pas au-delà de la pause du coup", function()
			for delay, crossed in { [4] = 2, [5] = 2, [6] = 0 } do
				local server, a, b = duel({ 0, 8 })
				strikeFirst(server, a, b)
				server.run(delay)
				b.send("start", "GroundNeutral", -1, b.x)
				T.expectEqual(a.rebounds + b.rebounds, crossed, delay .. " ticks")
			end
			-- Un ping annoncé énorme ne donne pas plus que lateCredit
			T.expectEqual(Clash.lateTick(0, 600, 0), 1 + CombatConfig.CLASH.lateCredit)
			T.expectEqual(Clash.lateTick(2, 0, 12), -1, "le plus rapide n'y gagne rien")
		end)

		T.it("ne reprend rien pour une attaque pas encore prête à frapper, en l'air, ou d'un autre coup", function()
			local server, a, b = duel()
			strikeFirst(server, a, b)
			b.send("start", "TiltForward", -1, b.x)
			T.expectEqual(server.percents.B, 2, "elle frappait 6 ticks plus tard")
			server, a, b = duel()
			strikeFirst(server, a, b)
			b.y = 2
			b.send("start", "GroundNeutral", -1, b.x)
			T.expectEqual(server.percents.B, 2, "en l'air")
			server, a, b = duel()
			strikeFirst(server, a, b)
			server.percents.B = 9
			b.send("start", "GroundNeutral", -1, b.x)
			T.expectEqual(server.percents.B, 9, "touché par autre chose depuis")
		end)

		T.it("garde le coup d'une attaque bien plus forte, et oublie l'autre", function()
			local server, a, b = duel()
			strikeFirst(server, a, b, "TiltForward")
			b.send("start", "GroundNeutral", -1, b.x)
			T.expectEqual(server.percents.B, 13)
			T.expectEqual(a.rebounds, 0)
			server.run(1)
			b.send("hit", a.model, 1, 1)
			server.run(2)
			T.expectEqual(a.rebounds + b.rebounds, 0)
		end)

		T.it("ne se rejoue pas : un second départ ne reprend rien", function()
			local server, a, b = duel()
			strikeFirst(server, a, b)
			b.send("start", "Inconnu", -1, b.x)
			T.expectEqual(server.percents.B, 2)
			b.send("start", "TiltDown", -1, b.x)
			b.send("start", "GroundNeutral", -1, b.x)
			T.expectEqual(server.percents.B, 2)
			T.expectEqual(b.rebounds, 0)
		end)

		T.it("vaut aussi pour un coup porté arrivé avant ou après l'heure du serveur", function()
			for late = -1, 4 do
				local server, a, b = duel()
				a.send("start", "GroundNeutral", 1, a.x)
				server.run(1 + late)
				a.send("hit", b.model, 1, 1)
				T.expectEqual(server.percents.B, 2)
				b.send("start", "GroundNeutral", -1, b.x)
				T.expectEqual(server.percents.B, 0, late .. " ticks")
			end
		end)

		T.it("vaut pour le dernier impact d'un coup multiple", function()
			local server, a, b = duel(nil, 7)
			-- Un coup qui touche deux fois, aux ticks 2 et 6
			local character = table.clone(NOVICE)
			character.moves = table.clone(NOVICE.moves)
			local move = table.clone(NOVICE.moves.GroundNeutral)
			local zone = NOVICE.moves.GroundNeutral.hitboxes[1]
			move.active, move.hitboxes = 8, {}
			for group, at in { 2, 6 } do
				local hitbox = table.clone(zone)
				hitbox.from, hitbox.to, hitbox.group = at, at + 1, group
				table.insert(move.hitboxes, hitbox)
			end
			character.moves.GroundNeutral = move
			a.combatant.character = character
			strikeFirst(server, a, b)
			T.expectEqual(server.percents.B, 2)
			-- Figé 5 ticks par le premier impact, il touche encore au tick 6
			server.run(9)
			a.send("hit", b.model, 2, 2)
			T.expectEqual(server.percents.B, 4)
			b.send("start", "GroundNeutral", -1, b.x)
			T.expectEqual(server.percents.B, 2, "seul le dernier est repris")
			T.expectEqual(a.rebounds + b.rebounds, 2)
		end)

		T.it("chez la cible, remplace l'éjection tant que la pause dure, pas une fois partie", function()
			local state = Fighter.step(Fighter.newState(0, 0, 1, NOVICE, STAGE), NEUTRAL, NOVICE, STAGE)
			local rebound = { hitlag = 5, ticks = 8, vx = 10, slot = "GroundNeutral", undo = 1 }
			local struck = Fighter.applyHit(state, blow(30, 45, 28, 6))
			local freed = Fighter.applyRebound(struck, NOVICE, "A", rebound)
			T.expectEqual(freed.name, Fighter.States.Rebound)
			T.expectEqual(freed.pending, nil)
			T.expectEqual(struck.body.facing, -1, "le coup l'avait retourné")
			T.expectEqual(freed.body.facing, 1, "un croisement ne retourne personne")
			T.expectEqual(freed.downKind, nil)
			for _ = 1, 5 do
				freed = Fighter.step(freed, NEUTRAL, NOVICE, STAGE)
			end
			T.expectNear(freed.body.y, 0, 1e-6, "il recule au sol")
			local plain = table.clone(rebound)
			plain.undo = nil
			T.expectEqual(Fighter.applyRebound(struck, NOVICE, "A", plain), struck, "sans reprise, le coup l'emporte")
			for _ = 1, 6 + CombatConfig.CLASH.undoFlightTicks + 2 do
				struck = Fighter.step(struck, NEUTRAL, NOVICE, STAGE)
			end
			T.expectEqual(Fighter.applyRebound(struck, NOVICE, "A", rebound), struck, "déjà parti")
		end)
	end)

	T.describe("Croisement : élan d'avant l'appui", function()
		local DASH = NOVICE.moves.DashAttack
		local RUN = NOVICE.movement.runSpeed * TICK

		T.it("compte la place annoncée, bornée par la vitesse que le serveur a vue", function()
			local limit = CombatConfig.MOTION_LAG_TICKS * TICK
			T.expectNear(HitValidation.runLead(7, 0, 1, 30), 7)
			T.expectNear(HitValidation.runLead(-7, 0, -1, 30), 7)
			T.expectNear(HitValidation.runLead(500, 0, 1, 30), 30 * limit, 1e-6, "place inventée")
			T.expectEqual(HitValidation.runLead(7, 0, 1, 0), 0, "vu immobile")
			T.expectEqual(HitValidation.runLead(-7, 0, 1, 30), 0, "derrière lui")
			for _, claimed in { "7", 0 / 0, {}, true } do
				T.expectEqual(HitValidation.runLead(claimed, 0, 1, 30), 0)
			end
			T.expectEqual(HitValidation.runLead(nil, 0, 1, 30), 0)
			-- Élan et avance s'ajoutent ; ce que le serveur a déjà vu s'en retire
			local advance = Moves.advance(DASH, 10)
			T.expectNear(HitValidation.unseenAdvance(DASH, 10, 1, 0, 3, 6), advance + 6 - 3)
			T.expectNear(HitValidation.unseenAdvance(DASH, 10, 1, 0, 0, 6), advance + 6, 1e-6, "vu courir avant")
			T.expectEqual(HitValidation.unseenAdvance(DASH, 10, 1, 0, 6 + advance, 6), 0, "déjà tout vu")
			T.expectNear(
				HitValidation.unseenAdvance(NOVICE.moves.GroundNeutral, 2, 1, 0, 1, 3),
				2,
				1e-6,
				"Direct en marchant"
			)
		end)

		T.it("croise une Ruée lancée en pleine course là où elle est, à l'image serveur", function()
			-- 8 studs de retard à l'appui ; au 8e tick elle a fait 5,1 studs de plus : sa zone touche celle du Direct
			for claimed, crossed in { [true] = 1, [false] = 0 } do
				local server, a, b = duel(nil, 20)
				runUp(server, a, 15, RUN)
				local seen = a.x
				b.x = seen + 8 + 5.1 + 6
				a.send("start", "DashAttack", 1, if claimed then seen + 8 else nil)
				runUp(server, a, 6, RUN)
				b.send("start", "GroundNeutral", -1, b.x)
				runUp(server, a, 2, RUN)
				T.expectEqual(b.rebounds, crossed, if claimed then "place annoncée" else "sans elle")
			end
		end)

		T.it("place l'auteur d'un coup plausible au contact de sa cible pour juger le croisement", function()
			local move = NOVICE.moves.DashAttack
			local swing = { move = move, tick = 9, charge = 0, facing = 1, x = 0, y = 0, struck = {} }
			local rects = { Hitboxes.hurtRect(10, 0, Hitboxes.hurtbox(NOVICE.hurtboxes)) }
			local moved = Clash.touching(swing, 1, rects)
			local shape = Hitboxes.place(move.hitboxes[1], moved.x, 0, 1, 1e-6, moved.tick)
			T.expect(Hitboxes.struck(shape, rects) ~= nil, "au contact")
			T.expect(moved.x < 10 and moved.x > 5, "pas plus loin qu'il ne faut : " .. moved.x)
			T.expectEqual(Clash.touching(moved, 1, rects), moved, "déjà au contact : inchangé")
			-- La cible plongeait vers lui et s'est redressée : il la touchait bien de là, l'avancer croiserait à tort son attaque
			local dived = { { left = 1, right = 9, bottom = 0, top = 4 } }
			T.expectEqual(Clash.touching(swing, 1, rects, dived), swing, "bien placé pour ce qu'il a vu")
			-- Deux Ruées qui se rejoignent, vues chacune trop loin : le premier coup porté les croise
			local server, a, b = duel(nil, 30)
			runUp(server, a, 10, RUN)
			for _ = 1, 10 do
				b.x -= RUN
				server.run(1)
			end
			local gap = b.x - a.x
			a.send("start", "DashAttack", 1)
			b.send("start", "DashAttack", -1)
			a.x, b.x = a.x + gap / 2 - 5, b.x - gap / 2 + 5
			server.wait(8)
			a.send("hit", b.model, 1, 1)
			T.expectEqual(b.launches, 0)
			T.expectEqual(a.rebounds + b.rebounds, 2)
		end)

		T.it("ne refuse plus une Ruée vue juste en pleine course, sans étendre celle d'un joueur immobile", function()
			-- Cette méthode permet de juger une Ruée qui touche à `distance` studs de là où le serveur voit son auteur.
			local function judge(distance: number, running: boolean): boolean
				local server, a, b = duel(nil, 60)
				if running then
					runUp(server, a, 20, RUN)
				else
					server.run(20)
				end
				b.x = a.x + distance
				a.send("start", "DashAttack", 1, a.x + 8.5)
				server.run(9)
				a.send("hit", b.model, 1, 1)
				return b.launches > 0
			end
			T.expect(judge(16, true), "vu 8,5 studs trop loin")
			T.expect(not judge(16, false), "immobile, sa place annoncée ne vaut rien")
			T.expect(not judge(30, true), "hors d'atteinte même en courant")
		end)

		T.it("n'étend pas une Ruée dont l'auteur était immobile, même s'il suit ensuite son avance", function()
			-- Cette méthode permet de dire si une Ruée touche à `distance` studs, son auteur immobile à l'appui puis vu avancer comme le
			-- coup le veut ; `claimed` : la place qu'il annonce.
			local function lands(distance: number, claimed: number?): boolean
				local server, a, b = duel(nil, distance)
				server.run(20)
				a.send("start", "DashAttack", 1, claimed)
				for tick = 1, 10 do
					a.x = Moves.advance(DASH, tick)
					server.run(1)
				end
				a.send("hit", b.model, 1, 1)
				return b.launches > 0
			end
			for distance = 14, 34 do
				T.expectEqual(
					lands(distance, 30),
					lands(distance),
					distance .. " studs : sa place inventée n'ajoute rien"
				)
			end
			T.expect(lands(14) and not lands(30))
		end)

		T.it("ne prête plus d'avance à une Ruée finie", function()
			local server, a, b = duel(nil, 60)
			runUp(server, b, 15, -RUN)
			b.send("start", "DashAttack", -1, b.x - 8)
			for _ = 1, Moves.duration(DASH) + 6 do
				b.x -= Moves.advance(DASH, 40) / Moves.duration(DASH)
				server.run(1)
			end
			a.x = b.x - 18
			a.send("start", "GroundNeutral", 1, a.x)
			server.run(1)
			a.send("hit", b.model, 1, 1)
			T.expectEqual(b.launches, 0, "à 18 studs de là où il est")
		end)

		T.it("ne refuse plus un coup vu juste sur une cible qui court vers lui", function()
			for claimed, landed in { [true] = 1, [false] = 0 } do
				local server, a, b = duel(nil, 60)
				runUp(server, b, 15, -RUN)
				local seen = b.x
				b.send("start", "DashAttack", -1, if claimed then seen - 8 else nil)
				a.send("start", "AirForward", 1, a.x)
				server.run(9)
				-- Vue 1 stud plus près seulement, elle a couru 8 studs et avancé de 6 : elle est à 9 studs du coup aérien, pas à 23
				b.x = seen - 1
				a.x = seen - 8 - Moves.advance(DASH, 10) - 9
				a.send("hit", b.model, 1, 1)
				T.expectEqual(b.launches, landed, if claimed then "place annoncée" else "sans elle")
			end
		end)
	end)
end
