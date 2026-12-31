-- Vérifie les boîtes touchées selon la posture (issues #109, #164) : posées sur le corps affiché, inversées avec le regard, la posture que donnent
-- la simulation et le serveur, ce qui touche encore un combattant couché, et l'éclat posé sur lui.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local newServer = loader:require("tests/lib/CombatServer")(Loader)
	local Characters = loader:require("src/shared/Characters")
	local DownConfig = loader:require("src/shared/DownConfig")
	local Downed = loader:require("src/shared/Combat/Downed")
	local EffectEvents = loader:require("src/shared/EffectEvents")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE, CHUD, STAGE = Characters.Novice, Characters.Chud, Stages.Main
	local Postures, Slots, Kinds = Hitboxes.Postures, Moves.Slots, DownConfig.Kinds
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }

	-- Haut d'un corps couché, bras et jambes compris (studs)
	local LYING_TOP = 3.3

	-- Cette méthode permet de vérifier que des boîtes sont celles d'une posture, du côté où regarde le combattant (le Novice par défaut).
	local function expectBox(box, posture: string, facing: number, label: string?, character)
		local wanted = Hitboxes.hurtbox((character or NOVICE).hurtboxes, posture, facing)
		T.expectNear(box.left, wanted.left, 1e-6, label)
		T.expectNear(box.right, wanted.right, 1e-6, label)
		T.expectNear(box.height, wanted.height, 1e-6, label)
		T.expectEqual(#box.limbs, #wanted.limbs, label)
	end

	-- Cette méthode permet d'écraser un combattant tourné vers `facing`, frappé de face ou de dos (`push` : sens de la poussée), à
	-- cette vitesse (studs/s).
	local function crashed(facing: number, push: number, speed: number)
		local state = Fighter.newState(0, 0, facing, NOVICE, STAGE)
		state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
		state = Fighter.applyHit(state, blow(push * 30, speed, 28, 6))
		for _ = 1, 400 do
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			if state.name == Fighter.States.Crash then
				return state
			end
		end
		error("jamais écrasé")
	end

	-- Cette méthode permet de savoir si un coup touche une cible au sol, à un moment de sa fenêtre active (`at` : écart des pieds).
	local function lands(slot: string, at: number, box, character): boolean
		local kit = character or NOVICE
		local state = Fighter.newState(0, 0, 1, kit, STAGE)
		state.moveId = slot
		for tick = 1, Moves.duration(kit.moves[slot]) do
			state.moveTick = tick
			if #Fighter.detectHits(state, kit, { { id = "cible", x = at, y = 0, hurtbox = box } }) > 0 then
				return true
			end
		end
		return false
	end

	T.describe("Boîte touchée : règle", function()
		T.it(
			"donne à chaque personnage dix boîtes par posture : tronc et tête, deux par bras, deux par jambe",
			function()
				for id, character in Characters do
					for _, posture in Postures do
						local box = character.hurtboxes[posture]
						T.expect(box ~= nil, id .. " : boîtes manquantes, " .. posture)
						T.expectEqual(#box.core, 2, id .. " " .. posture)
						T.expectEqual(#box.limbs, 8, id .. " " .. posture)
					end
				end
			end
		)

		T.it("se touche au bras de garde, pas dans le vide à côté", function()
			local rects = Hitboxes.hurtRects(0, 0, Hitboxes.hurtbox(NOVICE.hurtboxes, Postures.Standing, 1))
			-- Cette méthode permet de savoir si un point du plan est touchable.
			local function touched(x: number, y: number): boolean
				local point = { shape = "cube", x = x, y = y, radius = 0.01, halfWidth = 0, halfHeight = 0 }
				return Hitboxes.struck(point, rects) ~= nil
			end
			T.expect(touched(0, 2.5) and touched(0.6, 4.5), "tronc et tête")
			local reach = 0
			for step = 0, 60 do
				for height = 0, 50 do
					if touched(step / 20, height / 10) then
						reach = math.max(reach, step / 20)
					end
				end
			end
			-- Le bras affiché va jusqu'à 2,4 studs devant lui : l'ancienne boîte s'arrêtait à 1,1
			T.expectNear(reach, 2.4, 0.1, "bras de garde")
			T.expect(not touched(2.2, 4.6) and not touched(2.2, 0.5), "rien au-dessus ni au-dessous du bras")
		end)

		T.it("s'inverse avec le regard, inclinaison comprise", function()
			for _, posture in Postures do
				local right = Hitboxes.hurtbox(NOVICE.hurtboxes, posture, 1)
				local left = Hitboxes.hurtbox(NOVICE.hurtboxes, posture, -1)
				T.expectNear(left.left, -right.right)
				for index, limb in right.limbs do
					local other = left.limbs[index]
					T.expectNear(other.left, -limb.right)
					T.expectNear(other.top, limb.top)
					if limb.tilt then
						T.expectNear(other.tilt.sin, -limb.tilt.sin)
						T.expectNear(other.tilt.halfWidth, limb.tilt.halfWidth)
					end
				end
			end
			local box = Hitboxes.hurtbox(NOVICE.hurtboxes, Postures.Prone, -1)
			local rect = Hitboxes.hurtRect(10, 4, box)
			T.expectNear(rect.left, 10 + box.left)
			T.expectNear(rect.top, 4 + box.height)
		end)

		T.it("ne se saisit que par le tronc et la tête", function()
			local box = Hitboxes.hurtbox(NOVICE.hurtboxes, Postures.Standing, 1)
			T.expectEqual(#Hitboxes.grabRects(0, 0, box), 2)
			T.expectEqual(#Hitboxes.hurtRects(0, 0, box), 10)
			T.expectEqual(#Hitboxes.grabRects(0, 0, { left = -1, right = 1, height = 4 }), 1, "un rectangle simple")
		end)

		T.it("reste debout pour une posture que le personnage n'a pas", function()
			expectBox(Hitboxes.hurtbox(NOVICE.hurtboxes, "Inconnue", 1), Postures.Standing, 1)
		end)

		T.it("ne change pas le corps du déplacement", function()
			T.expectNear(NOVICE.movement.bodyHalfWidth, 0.5)
			T.expectNear(NOVICE.movement.bodyHeight, 5.2)
		end)
	end)

	T.describe("Boîte touchée : simulation", function()
		T.it("se couche à l'écrasement, du côté du ventre ou du dos, dans les deux sens", function()
			local seen = {}
			for _, facing in { 1, -1 } do
				for _, push in { 1, -1 } do
					for _, speed in { 35, 52 } do
						local state = crashed(facing, push, speed)
						local posture = if state.prone then Postures.Prone else Postures.Supine
						-- Tourné vers l'attaquant, quel qu'ait été son regard
						seen[posture .. -push] = true
						for _ = 1, DownConfig.CRASH_TICKS + 30 do
							expectBox(Fighter.hurtbox(state, NOVICE), posture, -push)
							state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
						end
					end
				end
			end
			for _, case in { "Prone1", "Prone-1", "Supine1", "Supine-1" } do
				T.expect(seen[case], "cas non couvert : " .. case)
			end
		end)

		T.it("est en l'air en culbute et redevient debout dès la sortie, encore intangible", function()
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			state = Fighter.applyHit(Fighter.step(state, NEUTRAL, NOVICE, STAGE), blow(-30, 45, 28, 6))
			while state.name ~= Fighter.States.Crash do
				local posture = if state.body.grounded then Postures.Standing else Postures.Airborne
				expectBox(Fighter.hurtbox(state, NOVICE), posture, 1, state.name)
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			for _ = 1, DownConfig.CRASH_TICKS do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			for _, keys in { { up = true }, { moveX = 1 }, { moveX = -1 }, { attack = true, attackPressed = true } } do
				local held = table.clone(NEUTRAL) :: any
				for key, value in keys do
					held[key] = value
				end
				local out = Fighter.step(state, held, NOVICE, STAGE)
				if keys.attack then
					-- L'attaque de relevé a la boîte de son geste (issue #133)
					local lying = Hitboxes.hurtbox(NOVICE.hurtboxes, Postures.Supine)
					T.expect(Fighter.hurtbox(out, NOVICE).left ~= lying.left, "plus la posture couchée")
				else
					expectBox(Fighter.hurtbox(out, NOVICE), Postures.Standing, 1, out.name)
				end
				T.expect(Fighter.isIntangible(out, NOVICE), out.name .. " : le passage est couvert")
			end
			expectBox(
				Fighter.hurtbox(Fighter.applyHit(state, blow(5, 5, 10)), NOVICE),
				Postures.Airborne,
				-1,
				"frappé"
			)
		end)

		T.it("couché, laisse passer les coups hauts et prend les coups bas plus loin", function()
			local standing = Hitboxes.hurtbox(NOVICE.hurtboxes, nil, -1)
			-- La courbe du Chud, tenue au-dessus de lui ; les poings du Coup de bélier, eux, redescendent assez bas, comme là-bas
			T.expect(lands(Slots.SmashUp, 2, standing, CHUD), "We're so back, debout")
			T.expect(lands(Slots.TiltDown, 5, standing), "Balayage, debout")
			T.expect(not lands(Slots.TiltDown, 5.3, standing), "Balayage trop loin, debout")
			for _, posture in { Postures.Prone, Postures.Supine } do
				for _, facing in { 1, -1 } do
					local box = Hitboxes.hurtbox(NOVICE.hurtboxes, posture, facing)
					for at = -4, 4, 0.5 do
						T.expect(
							not lands(Slots.SmashUp, at, box, CHUD),
							"We're so back sur une cible couchée à " .. at
						)
					end
					T.expect(lands(Slots.TiltDown, 5.3, box), "Balayage sur une cible couchée")
				end
			end
			-- Le corps s'étend devant la cible sur le ventre, derrière elle sur le dos
			local toward = Hitboxes.hurtbox(NOVICE.hurtboxes, Postures.Prone, -1)
			local away = Hitboxes.hurtbox(NOVICE.hurtboxes, Postures.Prone, 1)
			T.expect(
				lands(Slots.TiltDown, 6.4, toward) and not lands(Slots.TiltDown, 6.4, away),
				"ventre, tête en avant"
			)
			toward = Hitboxes.hurtbox(NOVICE.hurtboxes, Postures.Supine, -1)
			away = Hitboxes.hurtbox(NOVICE.hurtboxes, Postures.Supine, 1)
			T.expect(
				lands(Slots.TiltDown, 6.4, away) and not lands(Slots.TiltDown, 6.4, toward),
				"dos, tête en arrière"
			)
		end)

		T.it("pose l'éclat sur le corps couché, des deux côtés", function()
			for _, facing in { 1, -1 } do
				local box = Hitboxes.hurtbox(NOVICE.hurtboxes, Postures.Prone, facing)
				local high = Hitboxes.place({ shape = "circle", x = 0, y = 4, radius = 2 }, 0, 0, 1)
				local dx, dy = EffectEvents.contact(high, 0, 0, box, 1)
				T.expect(dy <= LYING_TOP and dx >= box.left and dx <= box.right, "éclat au-dessus du corps")
				for side, edge in { [1] = box.left, [-1] = box.right } do
					local x, y = EffectEvents.contact(nil, 0, 0, box, side)
					T.expectNear(x, edge)
					T.expect(y > 0 and y < LYING_TOP)
				end
			end
		end)
	end)

	T.describe("Boîte touchée : serveur", function()
		-- Cette méthode permet de monter A face à B, que A vient d'envoyer en l'air et que le serveur voit au-dessus du sol (`y`).
		local function knocked(y: number)
			local server = newServer()
			local a, b = server.join("A", "Novice", 0), server.join("B", "Chud", 3)
			server.percents.B = 60
			a.send("start", Slots.SmashForward, 1)
			a.send("charge", 0)
			server.wait(NOVICE.moves.SmashForward.startup + 1)
			a.send("hit", b.model, 1)
			b.y = y
			server.wait(b.launch.hitlag + b.launch.hitstun)
			return server, a, b
		end

		-- Cette méthode permet de lire la boîte de B telle que le serveur la juge.
		local function boxOf(server)
			for _, target in server.service.targetsFor("A") do
				if target.id == "B" then
					return target.hurtbox
				end
			end
			error("B n'est pas une cible")
		end

		T.it("juge avec la posture qu'il a acceptée, pas celle qu'on lui annonce", function()
			local server, _, b = knocked(45)
			expectBox(boxOf(server), Postures.Airborne, 1, "culbute", CHUD)
			b.send("down", Kinds.Crash, true)
			server.run(5)
			expectBox(boxOf(server), Postures.Airborne, 1, "annonce qui attend : pas encore couché", CHUD)
			b.y = 0
			server.run(1)
			-- Frappé depuis la gauche, il regarde à gauche ; ce que montre son client n'y change rien
			expectBox(boxOf(server), Postures.Prone, -1, "acceptée : sur le ventre", CHUD)
			b.facing = -1
			expectBox(boxOf(server), Postures.Prone, -1, "regard montré opposé", CHUD)
			-- Une sortie refusée, ou un ventre changé en dos, n'y change rien
			b.send("down", Kinds.Tech, false)
			expectBox(boxOf(server), Postures.Prone, -1, "annonce refusée", CHUD)

			local calm = newServer()
			calm.join("A", "Novice", 0)
			calm.join("B", "Novice", 3).send("down", Kinds.Crash, true)
			expectBox(boxOf(calm), Postures.Standing, 1, "jamais mis à terre")
		end)

		T.it("garde la boîte couchée jusqu'au premier tick permis d'une sortie arrivée trop tôt", function()
			local now = 1000
			local record = Downed.newRecord(now, blow(-30, 45, 28, 6))
			local _, crash = Downed.judge(record, Kinds.Crash, now + 34, STAGE, 0, 0, false)
			T.expectEqual(Downed.postureOf(crash, now + 34), Postures.Supine)
			local _, stand = Downed.judge(crash, Kinds.Stand, now + 40, STAGE, 0, 0, true)
			local free = now + 34 + DownConfig.CRASH_TICKS
			T.expectEqual(Downed.postureOf(stand, free - 1), Postures.Supine, "il ne se retourne pas")
			T.expectEqual(Downed.postureOf(stand, free), Postures.Standing)
			T.expectEqual(Downed.postureOf(nil, now), Postures.Standing)
		end)

		T.it("redevient debout quand le relevé est accepté", function()
			local server, _, b = knocked(0)
			b.send("down", Kinds.Crash, false)
			expectBox(boxOf(server), Postures.Supine, -1, nil, CHUD)
			server.run(DownConfig.CRASH_TICKS)
			b.send("down", Kinds.Stand, false)
			server.run(DownConfig.ACTIONS.Stand.intangible + 1)
			expectBox(boxOf(server), Postures.Standing, 1, nil, CHUD)
		end)

		T.it("une explosion au-dessus d'un combattant couché ne le touche pas, au sol si", function()
			for _, case in { { false, 7, 1 }, { true, 7, 0 }, { true, 5, 1 } } do
				local server, a, b = knocked(0)
				if case[1] then
					b.send("down", Kinds.Crash, true)
				end
				local before = b.launches
				local def = NOVICE.moves.SpecialNeutral.projectile
				local object = { x = 3, y = case[2], vx = 0, vy = 0, facing = 1, def = def, ended = "lifetime" }
				local use = server.service.newUse("A", Slots.SpecialNeutral)
				server.service.serverExplosion(a.combatant, Slots.SpecialNeutral, object, use)
				T.expectEqual(b.launches - before, case[3], "explosion à " .. case[2] .. " studs")
			end
		end)

		T.it("accepte un coup vu juste, que la cible se soit couchée ou non entre-temps", function()
			for _, lying in { false, true } do
				local server, a, b = knocked(0)
				server.wait(60)
				if lying then
					b.send("down", Kinds.Crash, true)
				end
				b.x = 2
				local before = b.launches
				a.send("start", Slots.TiltUp, 1)
				server.wait(NOVICE.moves.TiltUp.startup + 1)
				a.send("hit", b.model, 1)
				T.expectEqual(b.launches - before, 1)
			end
		end)

		T.it("envoie du côté des pieds de la cible, même touchée devant l'attaquant", function()
			for _, x in { 0.6, -0.6 } do
				local server, a, b = knocked(0)
				server.wait(60)
				b.send("down", Kinds.Crash, true)
				-- Sur le ventre, tête vers l'attaquant qui l'a couché : le corps passe devant lui même si ses pieds sont derrière
				b.x = x
				a.send("start", Slots.TiltForward, 1)
				server.wait(NOVICE.moves.TiltForward.startup + 1)
				a.send("hit", b.model, 1)
				T.expectEqual(b.launch.impulse.direction, math.sign(x), "pieds à " .. x)
			end
		end)

		T.it("pose l'éclat d'un coup du mannequin dans sa zone, jamais derrière lui", function()
			local server, a, b = knocked(0)
			b.send("down", Kinds.Crash, true)
			a.x, b.x = 2, 6
			local move = NOVICE.moves.TiltForward
			local zone = Hitboxes.place(move.hitboxes[1], a.x, 0, 1)
			local use = server.service.newUse("A", Slots.TiltForward)
			server.service.serverHit(a.combatant, "B", move.hit, use, 1, "Coup d'élan", zone)
			local at = b.x + server.strike.dx
			T.expect(at > a.x and at >= zone.x - zone.radius, "éclat à " .. at)
			T.expect(server.strike.dy < LYING_TOP)
		end)

		T.it("pose l'éclat sur le corps couché, pas là où l'éjection le relève", function()
			local server, a, b = knocked(0)
			server.wait(60)
			b.send("down", Kinds.Crash, true)
			b.x = 4
			a.send("start", Slots.TiltForward, 1)
			server.wait(NOVICE.moves.TiltForward.startup + 1)
			a.send("hit", b.model, 1)
			local zone = NOVICE.moves.TiltForward.hitboxes[1]
			local box = Hitboxes.hurtbox(CHUD.hurtboxes, Postures.Prone, -1)
			local tick = NOVICE.moves.TiltForward.startup + 2
			local dx, dy = EffectEvents.contact(Hitboxes.place(zone, 0, 0, 1, 0, tick), 4, 0, box, 1)
			T.expectNear(server.strike.dx, dx)
			T.expectNear(server.strike.dy, dy)
			T.expect(server.strike.dy < LYING_TOP)
		end)
	end)
end
