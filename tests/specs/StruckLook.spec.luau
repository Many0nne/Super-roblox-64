-- Vérifie le regard d'un combattant frappé (issue #130) et le décalage vers le bas contre le sol (issue #118), règles relevées dans la
-- référence : un cas par test, dans la simulation, sur le serveur et chez l'autre joueur.
return function(T, Loader)
	local loader = Loader.new()
	local newServer = loader:require("tests/lib/CombatServer")(Loader)
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local DownConfig = loader:require("src/shared/DownConfig")
	local Ejection = loader:require("src/shared/Combat/Ejection")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local Movement = loader:require("src/shared/Movement")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Shield = loader:require("src/shared/Combat/Shield")

	local NOVICE = Characters.Novice
	local MOVES, STATS = NOVICE.moves, NOVICE.movement
	local STAGE = loader:require("src/shared/Stages").Main
	local TUNING = CombatConfig.TUNING
	local States, Kinds, Slots = Fighter.States, DownConfig.Kinds, Moves.Slots
	local GROUND = STAGE.platforms[1].rect

	-- Cette méthode permet de composer les entrées d'un tick : tout est relâché sauf ce que `held` précise.
	local function input(held: { [string]: any }?): any
		local result = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }
		for key, value in held or {} do
			result[key] = value
		end
		return result
	end

	-- Cette méthode permet d'avancer de `ticks` ticks.
	local function run(state, held, ticks: number)
		for _ = 1, ticks do
			state = Fighter.step(state, held, NOVICE, STAGE)
		end
		return state
	end

	-- Cette méthode permet de créer un combattant au repos, posé ou en l'air.
	local function at(x: number, y: number, facing: number)
		return run(Fighter.newState(x, y, facing, NOVICE, STAGE), input(), 1)
	end

	-- Cette méthode permet de faire une éjection de cette force vers `direction`.
	local function blow(force: number, direction: number, hitlag: number?, angle: number?)
		local impulse = { force = force, angle = angle or 361, direction = direction }
		return Ejection.launch(impulse, false, hitlag or 0)
	end

	-- Cette méthode permet d'avancer un éjecté jusqu'à son écrasement.
	local function crash(state)
		for _ = 1, 400 do
			state = Fighter.step(state, input(), NOVICE, STAGE)
			if state.name == States.Crash then
				return state
			end
		end
		error("jamais écrasé : " .. state.name)
	end

	-- Cette méthode permet de lire l'annonce d'étourdissement d'un combattant du serveur simulé : ticks, regard.
	local function announced(fighter): (number?, number?)
		local ticks, facing = string.match(fighter.model.attributes.CombatStun or "", "^%d+:(%d+):(-?%d+)$")
		return tonumber(ticks), tonumber(facing)
	end

	-- Cette méthode permet de porter un coup sur le serveur simulé.
	local function strike(server, attacker, target, slot: string, facing: number)
		attacker.send("start", slot, facing)
		server.run(Moves.strikesFrom(MOVES[slot]) - 1)
		attacker.send("hit", target.model, 1)
	end

	T.describe("Regard d'un combattant frappé : simulation", function()
		T.it("se tourne vers l'attaquant au tick de l'impact, au sol et en l'air, coup faible ou fort", function()
			for _, force in { 20, 45, 120 } do
				for _, height in { 0, 12 } do
					for _, facing in { 1, -1 } do
						for _, direction in { 1, -1 } do
							local state = Fighter.applyHit(at(0, height, facing), blow(force, direction, 8))
							local label = string.format("force %d, hauteur %d, regard %d", force, height, facing)
							for tick = 0, 20 do
								T.expectEqual(state.body.facing, -direction, label .. ", tick " .. tick)
								state = Fighter.step(state, input({ moveX = direction }), NOVICE, STAGE)
							end
						end
					end
				end
			end
		end)

		T.it("abandonne le demi-tour en cours : le regard affiché est déjà le bon", function()
			local state = at(0, 0, 1)
			for tick = 1, 60 do
				-- Course à droite, puis demi-tour
				state = Fighter.step(state, input({ moveX = if tick < 40 then 1 else -1, run = true }), NOVICE, STAGE)
				if state.body.ground == Movement.States.TurnRun then
					local struck = Fighter.applyHit(state, blow(45, 1, 8))
					T.expectEqual(Movement.shownFacing(struck.body, STATS), -1, "tick " .. tick)
				end
			end
			T.expect(Fighter.isStruck(Fighter.applyHit(state, blow(45, 1, 8))), "figé")
			T.expect(Fighter.isStruck(Fighter.applyHit(state, blow(45, 1))), "projeté sans pause")
			T.expect(not Fighter.isStruck(state), "libre")
		end)

		T.it("se retourne sur un coup reçu pendant l'étourdissement", function()
			local state = run(Fighter.applyHit(at(0, 0, 1), blow(100, 1, 6)), input(), 20)
			T.expect(state.hitstun > 0, "encore étourdi")
			T.expectEqual(state.body.facing, -1)
			T.expectEqual(Fighter.applyHit(state, blow(40, -1, 6)).body.facing, 1)
		end)

		T.it("ne se tourne pas derrière son bouclier, même cassé", function()
			for _, reserve in { 50, 1 } do
				local block = Shield.block(MOVES.TiltForward.hit, reserve, 1, TUNING)
				T.expectEqual(block.broken, reserve == 1)
				T.expectEqual(Fighter.applyBlock(at(0, 0, 1), block).body.facing, 1)
			end
		end)

		T.it("ne se tourne pas quand les attaques se croisent", function()
			local attacking = Fighter.step(at(0, 0, 1), input({ attack = true, attackPressed = true }), NOVICE, STAGE)
			local rebound = { hitlag = 6, ticks = 9, vx = -12 }
			T.expectEqual(Fighter.applyRebound(attacking, NOVICE, "b", rebound).body.facing, 1)
			rebound.vx = 12
			T.expectEqual(Fighter.applyRebound(attacking, NOVICE, "b", rebound).body.facing, 1)
		end)

		T.it("projeté, il fait face à celui qui l'a lancé, devant comme derrière", function()
			for _, case in { { "ThrowForward", -1 }, { "ThrowBack", 1 } } do
				-- Teneur en 0, tourné vers +X ; la cible est devant lui et le regarde
				local held = Fighter.applyHeld(at(5, 0, 1), 2, 0, -1, 90)
				T.expectEqual(held.body.facing, -1, "tenu, il regarde son teneur")
				local hit = MOVES[case[1]].hit
				local launch = Knockback.launch(hit, 20, STATS.weight, 1, 1, TUNING)
				launch.hitlag = 0
				T.expectEqual(Fighter.applyHit(held, launch).body.facing, case[2], case[1])
			end
			local freed = Fighter.applyRelease(Fighter.applyHeld(at(5, 0, 1), 2, 0, -1, 90), 14, 10)
			T.expectEqual(freed.body.facing, -1, "libéré, il garde son regard")
		end)

		T.it("tombe, se relève et roule d'après ce regard", function()
			for _, direction in { 1, -1 } do
				for _, facing in { 1, -1 } do
					local state = crash(Fighter.applyHit(at(0, 0, facing), blow(75, direction, 6)))
					T.expectEqual(state.body.facing, -direction, "écrasé")
					local posture = if state.prone then "Prone" else "Supine"
					local wanted = Hitboxes.hurtbox(NOVICE.hurtboxes, posture, -direction)
					T.expectEqual(Fighter.hurtbox(state, NOVICE).left, wanted.left)
					local lying = run(state, input(), DownConfig.CRASH_TICKS)
					local toward = Fighter.step(lying, input({ moveX = -direction }), NOVICE, STAGE)
					T.expectEqual(toward.downKind, Kinds.RollForward, "vers l'attaquant : en avant")
					local away = Fighter.step(lying, input({ moveX = direction }), NOVICE, STAGE)
					T.expectEqual(away.downKind, Kinds.RollBack, "à l'opposé : en arrière")
					for _, out in { toward, away, Fighter.step(lying, input({ up = true }), NOVICE, STAGE) } do
						T.expectEqual(run(out, input(), 12).body.facing, -direction, out.name)
					end
				end
			end
		end)

		T.it("frappé de dos ou de face, il tombe du même côté", function()
			for force = 62, 100, 2 do
				local front = crash(Fighter.applyHit(at(0, 0, -1), blow(force, 1, 6)))
				local back = crash(Fighter.applyHit(at(0, 0, 1), blow(force, 1, 6)))
				T.expectEqual(front.prone, back.prone, "force " .. force)
			end
		end)
	end)

	T.describe("Regard d'un combattant frappé : serveur", function()
		T.it("annonce le regard avec l'étourdissement, d'après les pieds, quel que soit celui de la cible", function()
			for _, x in { 2, -2 } do
				for _, facing in { 1, -1 } do
					local server = newServer()
					local a, b = server.join("a", "Novice", 0), server.join("b", "Novice", x)
					b.facing = facing
					strike(server, a, b, Slots.TiltForward, math.sign(x))
					local ticks, look = announced(b)
					T.expectEqual(ticks, b.launch.hitlag + b.launch.hitstun)
					T.expectEqual(look, -math.sign(x))
				end
			end
		end)

		T.it(
			"juge la boîte d'un combattant couché du côté où le coup l'a tourné, pas de celui que montre son client",
			function()
				local server = newServer()
				local a, b = server.join("a", "Novice", 0), server.join("b", "Novice", 2)
				server.percents.b = 60
				strike(server, a, b, Slots.TiltForward, 1)
				server.run(b.launch.hitlag + b.launch.hitstun)
				b.send("down", Kinds.Crash, true)
				for _, facing in { 1, -1 } do
					b.facing = facing
					local box = server.service.targetsFor("a")[1].hurtbox
					local wanted = Hitboxes.hurtbox(NOVICE.hurtboxes, Hitboxes.Postures.Prone, -1)
					T.expectEqual(box.left, wanted.left, "regard montré " .. facing)
				end
			end
		)

		T.it("projection : annonce le regard vers le lanceur, devant comme derrière", function()
			for slot, look in { ThrowForward = -1, ThrowBack = 1 } do
				local server = newServer()
				local a, b = server.join("a", "Novice", 0), server.join("b", "Novice", 3)
				a.send("start", Slots.Grab, 1)
				server.run(MOVES.Grab.startup)
				a.send("grab", b.model, 1)
				a.send("start", slot, 1)
				server.run(MOVES[slot].startup + 1)
				local _, facing = announced(b)
				T.expectEqual(facing, look, slot)
			end
		end)

		T.it("coup bloqué : n'annonce aucun regard", function()
			local server = newServer()
			local a, b = server.join("a", "Novice", 0), server.join("b", "Novice", 2)
			b.send("shield", "up")
			strike(server, a, b, Slots.TiltForward, 1)
			T.expectEqual(b.blocks, 1)
			T.expectEqual(b.model.attributes.CombatStun, nil)
		end)

		T.it("objet percuté en vol : dans le sens du vol ; à côté de l'explosion : loin du centre", function()
			local def = MOVES.SpecialNeutral.projectile
			-- Fusée qui file vers +X ; pieds de la cible par rapport à son centre
			for _, case in
				{
					{ -0.6, 1, "percutée, pieds derrière le centre" },
					{ 1, 1, "percutée" },
					{ -2.8, -1, "à côté" },
				}
			do
				local server = newServer()
				local a, b = server.join("a", "Novice", -20), server.join("b", "Novice", case[1])
				local object = { x = 0, y = 3.4, vx = def.vx, vy = 0, facing = 1, def = def, ended = "hit" }
				local use = server.service.newUse("a", Slots.SpecialNeutral)
				server.service.serverExplosion(
					a.combatant,
					Slots.SpecialNeutral,
					object,
					use,
					if case[2] == 1 then "b" else nil
				)
				T.expectEqual(b.launch.impulse.direction, case[2], case[3])
				local _, look = announced(b)
				T.expectEqual(look, -case[2], case[3])
			end
		end)

		T.it(
			"fusée d'un joueur : seul celui qu'elle percute part dans le sens du vol, ses voisins s'éloignent du centre",
			function()
				local def = MOVES.SpecialNeutral.projectile
				local age = 30
				local center = def.x + def.vx * age / 60
				-- Place des pieds de B par rapport au centre, B annoncé percuté ou non, côté attendu
				for _, case in
					{
						{ -0.6, true, 1, "percuté, pieds derrière le centre" },
						{ -0.6, false, -1, "fusée finie contre un mur, B à côté" },
						{ -4.3, true, -1, "annoncé percuté, mais trop loin d'elle" },
					}
				do
					local server = newServer()
					local a, b, c =
						server.join("a", "Novice", 0), server.join("b", "Novice", 0), server.join("c", "Novice", 0)
					-- C est juste au-dessus d'elle : dans l'explosion, pas sur son trajet
					b.x, c.x, c.y = center + case[1], center - 1, 4.5
					a.send("start", Slots.SpecialNeutral, 1)
					server.run(def.spawnTick - 1 + age)
					a.send("explode", Slots.SpecialNeutral, age, { b.model, c.model }, if case[2] then b.model else nil)
					T.expectEqual(b.launch.impulse.direction, case[3], case[4])
					T.expectEqual(c.launch.impulse.direction, -1, case[4] .. " : le voisin s'éloigne du centre")
				end
			end
		)

		T.it("objet immobile (bombe) : loin du centre, son poseur compris", function()
			local def = MOVES.SpecialDown.projectile
			for _, x in { -1, 1 } do
				local server = newServer()
				local a = server.join("a", "Novice", x)
				local object = { x = 0, y = 0.8, vx = 0, vy = 0, facing = 1, def = def, ended = "lifetime" }
				local use = server.service.newUse("a", Slots.SpecialDown)
				server.service.serverExplosion(a.combatant, Slots.SpecialDown, object, use)
				T.expectEqual(a.launch.impulse.direction, x)
			end
		end)
	end)

	T.describe("Regard d'un combattant frappé : autres joueurs", function()
		-- Chargé dans ces seuls tests : le module n'existait pas avant l'issue #130
		-- Cette méthode permet de suivre un combattant distant : une image par tick, `look` livré par le réseau (nil : rien de neuf), avec
		-- sa vitesse de côté `vx` (par défaut, celle d'un corps poussé vers +X).
		local function watch()
			local StruckLook = loader:require("src/shared/Combat/StruckLook")
			local follow = StruckLook.newFollow("1:30:1")
			local self = { now = 0, others = {}, stamp = "1:30:1", look = 1 }
			function self.frame(look: number?, vx: number?): number?
				self.now += 1
				local shown = StruckLook.follow(
					follow,
					self.stamp,
					table.clone(self.others),
					self.now,
					look or self.look,
					look ~= nil,
					vx or 10
				)
				self.look = shown or look or self.look
				return shown
			end
			return self
		end

		T.it("se montre tourné dès l'annonce, sans pivoter pendant que le réseau livre le demi-tour", function()
			local s = watch()
			T.expectEqual(s.frame(1), nil, "ancienne annonce : rien à montrer")
			s.stamp = "2:30:-1"
			-- Ancien regard encore en route, puis demi-tour étalé par le moteur
			for _, look in { 1, 1, 1, 0.5, 0, -0.5, -1, -1 } do
				T.expectEqual(s.frame(look), -1, "livré : " .. look)
			end
			for _ = 9, 29 do
				T.expectEqual(s.frame(-1), -1)
			end
			s.frame(-1)
			T.expectEqual(s.frame(-1), nil, "étourdissement fini : au réseau")
			T.expectEqual(s.frame(1), nil, "il peut se retourner")
		end)

		T.it("attend un réseau lent après l'étourdissement, sans fin", function()
			local s = watch()
			s.stamp = "2:10:-1"
			local limit = 10 + CombatConfig.TURN_LATE_TICKS
			for _ = 1, limit do
				T.expectEqual(s.frame(1), -1)
			end
			T.expectEqual(s.frame(1), nil)
		end)

		T.it("ne se fie pas à un regard livré qui date d'avant le coup", function()
			-- Il regardait déjà du bon côté, puis s'est retourné juste avant d'être frappé. La latence dépasse l'étourdissement : quand
			-- celui-ci finit, tout ce que livre le réseau date encore d'avant
			local s = watch()
			s.frame(-1, 0)
			s.stamp = "2:15:-1"
			for tick = 1, 24 do
				local look = if tick <= 17 then -1 elseif tick <= 21 then 1 else -1
				local shown = s.frame(look, if tick < 22 then 0 else 10)
				T.expectEqual(shown, if tick < 22 then -1 else nil, "tick " .. tick)
			end
		end)

		T.it("rend la main dès qu'il est relevé, pas quand son coup interrompu s'annonce fini", function()
			local s = watch()
			s.others = { move = "1:TiltForward", down = "2:Tumble:0" }
			s.stamp = "3:90:-1"
			s.frame(-1)
			s.others.move = ""
			T.expectEqual(s.frame(-1), -1, "fin du coup interrompu")
			s.others.down = "4:Crash:0"
			T.expectEqual(s.frame(-1), nil, "au sol, le réseau a livré le regard")
		end)
	end)

	T.describe("Décalage vers le bas contre le sol (issue #118)", function()
		-- Cette méthode permet de faire passer la pause d'un coup, avec des coups secs (`nudges` : tick -> direction).
		local function paused(height: number, force: number, nudges: { [number]: { number } }, angle: number?)
			local state = Fighter.applyHit(at(0, height, -1), blow(force, 1, 9, angle))
			for tick = 1, 9 do
				local held = input()
				local nudge = nudges[tick]
				if nudge then
					held.nudge = { x = nudge[1], y = nudge[2], age = 1 }
				end
				state = Fighter.step(state, held, NOVICE, STAGE)
			end
			return state
		end

		T.it("empêche de décoller un coup qui ne met pas à terre, même reçu au sol", function()
			for _, force in { 33, 45, 59 } do
				local plain = paused(0, force, {})
				T.expect(not plain.body.grounded and plain.body.pushY > 0, "sans décalage, il décolle")
				local state = paused(0, force, { [3] = { 0, -1 } })
				local label = "force " .. force
				T.expect(state.body.grounded and state.body.y == GROUND.top, label .. " : au sol")
				T.expectEqual(state.body.pushY, 0, label)
				T.expectEqual(state.body.pushX, plain.body.pushX, label .. " : même glisse")
				T.expectEqual(state.hitstun, plain.hitstun, label .. " : même étourdissement")
				for _ = 1, state.hitstun do
					state = Fighter.step(state, input(), NOVICE, STAGE)
					T.expectEqual(state.name, States.Stunned, label)
				end
			end
		end)

		T.it("en diagonale aussi, et sur une plateforme traversable", function()
			local state = paused(0, 45, { [2] = { 1, -1 } })
			T.expect(state.body.grounded, "diagonale")
			T.expectNear(state.body.x, CombatConfig.PAUSE.nudgeDistance)
			local thin = STAGE.platforms[2].rect
			local on = at((thin.left + thin.right) / 2, thin.top, 1)
			on = Fighter.applyHit(on, blow(45, 1, 4))
			on = Fighter.step(on, input({ nudge = { x = 0, y = -1, age = 1 } }), NOVICE, STAGE)
			on = run(on, input(), 3)
			T.expect(on.body.grounded and on.body.y == thin.top, "plateforme")
		end)

		T.it("monté puis redescendu pendant la pause, il glisse ; posé, il ne remonte plus", function()
			local state = paused(0, 45, { [2] = { 0, 1 }, [6] = { 0, -1 } })
			T.expect(state.body.grounded and state.body.pushY == 0, "redescendu")
			state = paused(0, 45, { [2] = { 0, -1 }, [6] = { 0, 1 } })
			T.expect(state.body.grounded and state.body.y == GROUND.top, "ne remonte plus")
		end)

		T.it(
			"ne met pas à terre un coup fort : dans la référence, le contact ne compte qu'une fois la pause finie",
			function()
				for _, height in { 0, 1.5 } do
					for _, force in { 60, 120 } do
						local state = paused(height, force, { [3] = { 0, -1 } })
						T.expect(not state.body.grounded and state.body.pushY > 0, "l'éjection part, force " .. force)
						T.expectEqual(state.downKind, Kinds.Tumble)
					end
				end
			end
		)

		T.it("posé contre le sol, un coup fort vers le bas l'y écrase dès la fin de la pause", function()
			local state = paused(1.5, 100, { [3] = { 0, -1 } }, -70)
			T.expectEqual(state.body.y, GROUND.top)
			T.expectEqual(Fighter.step(state, input(), NOVICE, STAGE).name, States.Crash)
		end)
	end)
end
