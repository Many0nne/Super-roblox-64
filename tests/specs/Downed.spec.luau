-- Vérifie la culbute, la chute allongée, le relevé et le rattrapage (issue #103) dans la simulation : seuil d'envol, ce qui sort
-- de la culbute, écrasement sur le ventre ou le dos, durées, intangibilité, roulades, attaque de relevé, bord du stage ; et
-- que le corps affiché arrive à plat et repose sur le sol.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Body = loader:require("tests/lib/Body")
	local BodyPose = loader:require("src/shared/Combat/BodyPose")
	local Characters = loader:require("src/shared/Characters")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local DownConfig = loader:require("src/shared/DownConfig")
	local Downed = loader:require("src/shared/Combat/Downed")
	local Ejection = loader:require("src/shared/Combat/Ejection")
	local EjectionConfig = loader:require("src/shared/EjectionConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Gesture = loader:require("src/shared/Combat/Gesture")
	local MoveAnimation = loader:require("src/shared/Combat/MoveAnimation")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Movement = loader:require("src/shared/Movement")
	local StageGeometry = loader:require("src/shared/StageGeometry")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE, STAGE = Characters.Novice, Stages.Main
	-- Bord gauche du sol
	local EDGE = STAGE.platforms[1].rect.left
	local States, Kinds = Fighter.States, DownConfig.Kinds
	local TUNING = CombatConfig.TUNING
	-- Vitesse (studs/s) d'une éjection qui atteint tout juste le seuil d'envol
	local SPEED = loader:require("src/shared/ReferenceScale").speed(EjectionConfig.KNOCKDOWN_FORCE)

	-- Cette méthode permet de composer les entrées d'un tick : tout est relâché sauf ce que `held` précise.
	local function input(held: { [string]: any }?)
		local result = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }
		for key, value in held or {} do
			result[key] = value
		end
		return result
	end
	local NEUTRAL = input()

	-- Cette méthode permet de frapper un combattant posé au sol (`from` : sens de la poussée) d'un coup de cette vitesse.
	local function struck(speed: number, from: number?, x: number?)
		local state = Fighter.newState(x or 0, 0, 1, NOVICE, STAGE)
		state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
		local angle = math.rad(60)
		return Fighter.applyHit(state, blow((from or -1) * math.cos(angle) * speed, math.sin(angle) * speed, 28, 6))
	end

	-- Cette méthode permet d'avancer jusqu'à ce qu'une condition soit vraie ; rend l'état et les ticks passés.
	local function untilTrue(state, held, condition, limit: number?)
		for ticks = 1, limit or 400 do
			state = Fighter.step(state, held, NOVICE, STAGE)
			if condition(state) then
				return state, ticks
			end
		end
		error("condition jamais atteinte, état " .. state.name)
	end

	-- Cette méthode permet de donner un combattant qui vient de s'écraser.
	local function crashed(from: number?, x: number?)
		return (untilTrue(struck(SPEED + 5, from, x), NEUTRAL, function(s)
			return s.name == States.Crash
		end))
	end

	-- Cette méthode permet d'avancer de `ticks` ticks.
	local function run(state, held, ticks: number)
		for _ = 1, ticks do
			state = Fighter.step(state, held, NOVICE, STAGE)
		end
		return state
	end

	-- Cette méthode permet de compter les ticks passés dans un état à partir du suivant.
	local function length(state, held, name: string): (number, any)
		local count = 0
		repeat
			state = Fighter.step(state, held, NOVICE, STAGE)
			count += 1
		until state.name ~= name
		return count - 1, state
	end

	T.describe("Mis à terre : culbute", function()
		T.it("commence au seuil d'envol, pas en dessous", function()
			T.expectEqual(struck(SPEED + 0.1).downKind, Kinds.Tumble)
			local weak = struck(SPEED - 0.1)
			T.expectEqual(weak.downKind, nil)
			local seen = {}
			for _ = 1, 120 do
				weak = Fighter.step(weak, NEUTRAL, NOVICE, STAGE)
				seen[weak.name] = true
			end
			T.expect(not seen.Crash and not seen.TumbleFall, "un coup faible ne met pas à terre")
			T.expectEqual(weak.name, States.Idle)
		end)

		T.it("dure jusqu'au sol une fois l'étourdissement fini, direction seule comprise", function()
			local state = untilTrue(struck(SPEED + 5), NEUTRAL, function(s)
				return s.name == States.TumbleFall
			end)
			T.expectEqual(state.hitstun, 0)
			state = untilTrue(state, input({ moveX = 1, run = true }), function(s)
				T.expect(s.body.grounded or s.name == States.TumbleFall, "sorti en " .. s.name)
				return s.body.grounded
			end)
			T.expectEqual(state.name, States.Crash)
		end)

		T.it("se quitte par un saut en l'air, une attaque aérienne ou un spécial", function()
			local falling = untilTrue(struck(SPEED + 20), NEUTRAL, function(s)
				return s.name == States.TumbleFall
			end)
			for name, held in
				{
					[States.AirJump] = { jump = true, jumpPressed = true },
					[States.AirAttack] = { attack = true, attackPressed = true },
				}
			do
				local after = Fighter.step(falling, input(held), NOVICE, STAGE)
				T.expectEqual(after.name, name)
				T.expectEqual(after.downKind, nil)
				T.expectEqual((Fighter.downEvent(falling, after)), Kinds.Free, "annoncé")
			end
			local special = Fighter.step(falling, input({ special = true, specialPressed = true }), NOVICE, STAGE)
			T.expectEqual(special.moveId, Moves.Slots.SpecialNeutral)
			-- Sans saut en réserve, l'appui ne libère pas
			local spent = table.clone(falling)
			spent.body = table.clone(falling.body)
			spent.body.airJumpsLeft = 0
			local still = Fighter.step(spent, input({ jump = true, jumpPressed = true }), NOVICE, STAGE)
			T.expectEqual(still.name, States.TumbleFall)
		end)

		T.it("ne lance pas l'esquive : le bouclier y arme le rattrapage", function()
			local falling = untilTrue(struck(SPEED + 5), NEUTRAL, function(s)
				return s.name == States.TumbleFall
			end)
			local state = Fighter.step(falling, input({ shield = true }), NOVICE, STAGE)
			T.expectEqual(state.name, States.TumbleFall)
			T.expectEqual(state.airDodgeSeq, falling.airDodgeSeq)
		end)

		T.it("s'accroche à un rebord à portée", function()
			local state = Fighter.newState(EDGE - 1.5, -1, 1, NOVICE, STAGE)
			state = Fighter.applyHit(state, blow(-SPEED - 1, 0, 1))
			state.body.pushX, state.body.x, state.body.y = 0, EDGE - 1, -2
			state = untilTrue(state, NEUTRAL, function(s)
				return s.name == States.LedgeHang
			end, 60)
			T.expectEqual(state.downKind, nil)
		end)

		T.it("reprend à zéro sur un nouveau coup, et finit sur un coup faible", function()
			local state = run(struck(SPEED + 5), NEUTRAL, 20)
			local again = Fighter.applyHit(state, blow(-60, 20, 30))
			T.expectEqual(again.downKind, Kinds.Tumble)
			T.expectEqual(again.tumbleTick, 1)
			local weak = Fighter.applyHit(state, blow(-10, 5, 12))
			T.expectEqual(weak.downKind, nil)
		end)
	end)

	T.describe("Mis à terre : sol", function()
		T.it("tombe sur le ventre ou sur le dos selon la rotation, sans rebond", function()
			-- Poussé d'un côté ou de l'autre, il s'est tourné vers l'attaquant : il part toujours en arrière
			for _, from in { -1, 1 } do
				local seen = {}
				for speed = SPEED + 1, SPEED + 40, 2 do
					local state = untilTrue(struck(speed, from), NEUTRAL, function(s)
						return s.body.grounded and s.pending == nil
					end)
					T.expectEqual(state.name, States.Crash)
					T.expectEqual(state.prone, Downed.isProne(state.tumbleTick, -1))
					T.expectEqual(run(state, NEUTRAL, 5).body.y, state.body.y, "pas de rebond")
					seen[state.prone] = true
				end
				T.expect(seen[true] and seen[false], "les deux côtés arrivent")
			end
			T.expect(not Downed.isProne(10, -1) and Downed.isProne(10, 1), "d'abord sur le dos, en arrière")
		end)

		T.it("tient les durées de la référence : écrasement 26, allongé 180, relevé 30", function()
			local state = crashed()
			local crash, after = length(state, NEUTRAL, States.Crash)
			T.expectEqual(crash + 1, DownConfig.CRASH_TICKS, "le tick du sol compris")
			T.expectEqual(after.name, States.Downed)
			local lie, standing = length(after, NEUTRAL, States.Downed)
			T.expectEqual(lie + 1, DownConfig.LIE_MAX_TICKS)
			T.expectEqual(standing.name, States.GetUp)
			local stand, idle = length(standing, NEUTRAL, States.GetUp)
			T.expectEqual(stand + 1, 30)
			T.expectEqual(idle.name, States.Idle)
			T.expectEqual(idle.downKind, nil)
		end)

		T.it("n'obéit à rien pendant l'écrasement, sauf l'attaque, qu'il retient", function()
			local state = run(crashed(), input({ up = true, jump = true, jumpPressed = true, moveX = 1 }), 20)
			T.expectEqual(state.name, States.Crash)
			local asked = Fighter.step(crashed(), input({ attack = true, attackPressed = true }), NOVICE, STAGE)
			asked = untilTrue(asked, NEUTRAL, function(s)
				return s.name ~= States.Crash
			end)
			T.expectEqual(asked.moveId, Moves.Slots.GetUpAttack)
			T.expectEqual((Fighter.downEvent(crashed(), asked)), Kinds.Attack)
		end)

		T.it("quitte le sol comme demandé, avec les durées et l'intangibilité relevées", function()
			local lying = run(crashed(), NEUTRAL, DownConfig.CRASH_TICKS)
			T.expectEqual(lying.name, States.Downed)
			T.expect(not Fighter.isIntangible(lying, NOVICE), "allongé, il peut être frappé")
			for _, case in
				{
					{ { up = true }, States.GetUp, Kinds.Stand },
					{ { shield = true }, States.GetUp, Kinds.Stand },
					{ { moveX = 1 }, States.DownRoll, Kinds.RollForward },
					{ { moveX = -1 }, States.DownRoll, Kinds.RollBack },
				}
			do
				local state = Fighter.step(lying, input(case[1]), NOVICE, STAGE)
				T.expectEqual(state.name, case[2])
				T.expectEqual((Fighter.downEvent(lying, state)), case[3])
				local ticks, intangible = Downed.timing(case[3])
				local safe, count, x = 0, 0, state.body.x
				while state.name == case[2] do
					count += 1
					safe += if Fighter.isIntangible(state, NOVICE) then 1 else 0
					state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				end
				T.expectEqual(count, ticks, case[3])
				T.expectEqual(safe, intangible, case[3] .. " intangible")
				local distance = DownConfig.ACTIONS[case[3]].distance
				if distance then
					T.expectNear(math.abs(state.body.x - x), distance, 1.1, case[3])
					T.expect((state.body.x - x) * case[1].moveX > 0, "du côté demandé")
				end
			end
		end)

		T.it("attaque en se relevant : devant, puis derrière, intangible jusqu'à la seconde frappe", function()
			local state = run(crashed(), NEUTRAL, DownConfig.CRASH_TICKS)
			state = Fighter.step(state, input({ attack = true, attackPressed = true }), NOVICE, STAGE)
			local hits = {}
			local safe = 0
			while state.moveId do
				safe += if Fighter.isIntangible(state, NOVICE) then 1 else 0
				for _, target in { { id = "devant", x = 2 }, { id = "derrière", x = -2 } } :: { any } do
					target.x += state.body.x
					target.y, target.hurtbox = 0, Hitboxes.hurtbox(NOVICE.hurtboxes)
					for _, strike in Fighter.detectHits(state, NOVICE, { target }) do
						hits[strike.id] = hits[strike.id] or state.moveTick
						local force = Ejection.force(strike.hit, 0, NOVICE.movement.weight)
						T.expect(force >= EjectionConfig.KNOCKDOWN_FORCE, "elle met à terre")
					end
				end
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			T.expectEqual(hits["devant"], 21)
			T.expectEqual(hits["derrière"], 26)
			T.expectEqual(safe, DownConfig.ACTIONS.Attack.intangible)
		end)

		T.it("se rattrape si le bouclier est pressé moins de 20 ticks avant le sol", function()
			local _, fall = untilTrue(struck(SPEED + 5), NEUTRAL, function(s)
				return s.body.grounded and s.pending == nil
			end)
			for early, caught in { [0] = true, [19] = true, [20] = false } do
				for side, name in { [0] = States.Tech, [1] = States.TechRoll, [-1] = States.TechRoll } do
					local state = struck(SPEED + 5)
					for tick = 1, fall do
						local held = { shieldTapped = tick == fall - early }
						-- La direction ne compte qu'au sol : tenue plus tôt, elle changerait le vol
						held.moveX = if tick == fall then side else 0
						state = Fighter.step(state, input(held), NOVICE, STAGE)
					end
					T.expectEqual(state.name, if caught then name else States.Crash, early .. " ticks avant")
					if caught then
						T.expect(Fighter.isIntangible(state, NOVICE), "intangible aussitôt")
					end
				end
			end
		end)

		T.it("s'arrête au bord en roulant, et tombe libre s'il en glisse", function()
			local lying = run(crashed(-1, EDGE + 10), NEUTRAL, DownConfig.CRASH_TICKS)
			local state = Fighter.step(lying, input({ moveX = -1 }), NOVICE, STAGE)
			while state.name == States.DownRoll do
				T.expect(state.body.grounded, "tombé en roulant")
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			local edge = crashed(-1, 0)
			edge.body = table.clone(edge.body)
			edge.body.x, edge.body.vx = EDGE - 0.3, -30
			local after = Fighter.step(edge, NEUTRAL, NOVICE, STAGE)
			after = untilTrue(after, NEUTRAL, function(s)
				return not s.body.grounded
			end, 20)
			T.expectEqual(after.downKind, nil)
			T.expectEqual(after.name, States.Fall)
		end)

		T.it("écourte la fin du relevé par un saut, pas avant", function()
			local lying = run(crashed(), NEUTRAL, DownConfig.CRASH_TICKS)
			local state = Fighter.step(lying, input({ up = true }), NOVICE, STAGE)
			local jump = input({ jump = true, jumpPressed = true })
			T.expectEqual(run(state, jump, 1).name, States.GetUp)
			state = run(state, NEUTRAL, DownConfig.STAND_CANCEL_TICK)
			T.expectEqual(Fighter.step(state, jump, NOVICE, STAGE).name, States.JumpSquat)
		end)

		T.it("bas n'écourte le relevé que sur une plateforme traversable", function()
			local down = input({ down = true, downPressed = true })
			for _, case in { { 0, 0, false }, { 18, 22, true } } do
				local state = Fighter.newState(case[1], case[2], 1, NOVICE, STAGE)
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				state.downKind, state.downTick = Kinds.Stand, DownConfig.STAND_CANCEL_TICK + 1
				state = Fighter.step(state, down, NOVICE, STAGE)
				T.expectEqual(state.name ~= States.GetUp, case[3], "hauteur " .. case[2])
				T.expectEqual(state.body.grounded, not case[3])
			end
		end)

		T.it("un coup reçu au sol le relance ou le fait chanceler", function()
			local lying = run(crashed(), NEUTRAL, DownConfig.CRASH_TICKS + 5)
			local weak = Fighter.applyHit(lying, blow(5, 5, 10))
			T.expectEqual(weak.downKind, nil)
			local strong = Fighter.applyHit(lying, blow(60, 30, 30))
			T.expectEqual(strong.downKind, Kinds.Tumble)
		end)
	end)

	T.describe("Mis à terre : gestes", function()
		-- Cette méthode permet de donner le geste d'un personnage selon le côté où il est couché.
		local function gesture(name: string, flags)
			return MoveAnimation.pick(NOVICE.animations[name], flags)
		end

		-- Cette méthode permet de poser le corps à un tick d'un geste, comme le client : tout le corps sur le sol.
		local function placed(animation, tick: number)
			local joints = BodyPose.solve(MoveAnimation.sample(animation, tick), animation.legs)
			local rise = MoveAnimation.sample(animation, tick).rise
			return Body.place(MoveAnimation.onGround(joints, 0, animation.contact, rise), Body.ROOT)
		end

		T.it("allongé, le corps entier repose au sol à 0,05 stud près, et respire", function()
			for _, prone in { true, false } do
				local animation = gesture("Downed", { prone = prone })
				local moves = 0
				local before = placed(animation, 1)
				for tick = 1, 160 do
					local frames = placed(animation, tick)
					T.expectNear(Body.lowest(frames), 0, 0.05, "tick " .. tick)
					T.expect(frames[2].Position.Y < 1, "torse couché")
					moves = math.max(moves, (frames[3].Position - before[3].Position).Magnitude)
				end
				T.expect(moves > 0.02, "il respire")
			end
		end)

		T.it("sur le ventre, la tête est devant ; sur le dos, derrière", function()
			for prone, side in { [true] = 1, [false] = -1 } do
				local frames = placed(gesture("Downed", { prone = prone }), 1)
				T.expect(frames[3].Position.X * side > 1, "tête en " .. frames[3].Position.X)
			end
		end)

		T.it("aucun geste au sol n'entre dans le sol, ni ne tourne de plus de 90 degrés en une image", function()
			for _, name in { "Crash", "Downed", "GetUp", "DownRoll", "Tech", "TechRoll" } do
				for _, flags in { {}, { prone = true }, { backward = true }, { prone = true, backward = true } } do
					local animation = gesture(name, flags)
					local last = animation.keys[#animation.keys].at
					local before = placed(animation, 1)
					for tick = 1, last do
						local frames = placed(animation, tick)
						T.expect(Body.lowest(frames) > -0.05, string.format("%s tick %d", name, tick))
						for index, frame in frames do
							local relative = before[index]:ToObjectSpace(frame)
							local _, angle = relative:ToAxisAngle()
							T.expect(
								math.deg(angle) <= 90,
								string.format("%s tick %d : %.0f", name, tick, math.deg(angle))
							)
						end
						before = frames
					end
				end
			end
		end)

		T.it("rebondit à l'écrasement comme la référence, puis se pose dans la pose allongée", function()
			-- Sommet du point le plus bas (studs), tick où il l'atteint, tick où le corps retouche le sol
			for prone, wanted in { [true] = { 2.83, 11 }, [false] = { 1.05, 4 } } do
				local animation = gesture("Crash", { prone = prone })
				local best, at, touched = 0, 0, nil
				for tick = 1, DownConfig.CRASH_TICKS do
					local low = Body.lowest(placed(animation, tick))
					if low > best + 1e-3 then
						best, at = low, tick
					end
					if tick > 5 and low < 0.05 then
						touched = touched or tick
					end
				end
				T.expectNear(Body.lowest(placed(animation, 1)), 0, 0.05, "contact au premier tick")
				T.expectNear(best, wanted[1], 0.05, "sommet")
				T.expectEqual(at, wanted[2], "tick du sommet")
				T.expectEqual(touched, 20, "second contact")
				local last = placed(animation, DownConfig.CRASH_TICKS)
				local lying = placed(gesture("Downed", { prone = prone }), 1)
				for index, frame in last do
					T.expect((frame.Position - lying[index].Position).Magnitude < 1e-3, "raccord avec l'allongé")
				end
			end
		end)

		T.it("envoyé vers le haut, bascule de la vrille à la culbute commune en 15 ticks, sans à-coup", function()
			for _, spin in { 1, -1 } do
				local flags = { heavy = true, upward = true, behind = spin > 0 }
				local animation = gesture("Tumble", flags)
				local common = gesture("Tumble", { heavy = true, behind = spin > 0 })
				T.expectEqual(animation.fall, common, "la culbute des autres coups")
				for stunned = 25, 70 do
					local upright = MoveAnimation.sample(animation, stunned)
					local before = nil
					for since = 0, DownConfig.TOPPLE_TICKS + 5 do
						local tick = stunned + since
						local pose = Downed.topple(upright, MoveAnimation.sample(common, tick), tick, since, spin)
						local frames = Body.place(BodyPose.solve(pose, "air"), Body.ROOT)
						for index, frame in frames do
							local _, angle = (before or frames)[index]:ToObjectSpace(frame):ToAxisAngle()
							T.expect(
								math.deg(angle) <= 90,
								string.format("%d + %d : %.0f", stunned, since, math.deg(angle))
							)
						end
						before = frames
					end
					local tick = stunned + DownConfig.TOPPLE_TICKS
					local final = Downed.topple(upright, MoveAnimation.sample(common, tick), tick, tick - stunned, spin)
					T.expectNear((final.roll - spin * Downed.rotation(tick)) % 360, 0, 1e-6, "angle de la culbute")
					T.expectNear(final.spin % 360, 0, 1e-6, "vrille finie")
				end
			end
		end)

		T.it("se met à plat avant le sol, dans la première pose de l'écrasement", function()
			for _, spin in { 1, -1 } do
				for landing = 30, 90 do
					local prone = Downed.isProne(landing, spin)
					local flat = gesture("Crash", { prone = prone }).keys[1].pose
					local base = NOVICE.animations.Tumble
					local animation = MoveAnimation.pick(base, { heavy = true, behind = spin > 0 })
					local before = nil
					for left = 14, 0, -1 do
						local tick = landing - left
						local turn = spin * (Downed.rotation(landing) - Downed.rotation(tick))
						local pose = Downed.settle(MoveAnimation.sample(animation, tick), flat, turn, left)
						if before then
							-- Pas de tour de trop, même au moment où la boucle du geste repart
							local moved = math.abs((pose.roll - before + 180) % 360 - 180)
							T.expect(
								moved < 45,
								string.format("sol au tick %d, à %d : %.0f degrés", landing, left, moved)
							)
						end
						before = pose.roll
						if left == 0 then
							T.expectNear((pose.roll - flat.roll) % 360, 0, 1e-6, "à plat")
						end
					end
				end
			end
		end)

		T.it("prévoit de quel côté il tombera dès qu'il commence à se mettre à plat", function()
			local wrong, count = 0, 0
			-- Sol nu : sous une plateforme, il peut la manquer au dernier moment, ce que rien ne prévoit
			local flat = table.clone(STAGE)
			flat.platforms = { STAGE.platforms[1] }
			for _, from in { 1, -1 } do
				for speed = SPEED + 0.5, SPEED + 30, 0.5 do
					local state = struck(speed, from)
					local guess = nil
					repeat
						state = Fighter.step(state, NEUTRAL, NOVICE, flat)
						if not state.body.grounded then
							local height = StageGeometry.heightAbove(flat, state.body.x, state.body.y, 0.5)
							local gravity, cap = Downed.fallOf(NOVICE.movement, state.hitstun > 0)
							local _, vy = Movement.velocity(state.body)
							local left = Downed.ticksToGround(height, vy, gravity, cap)
							if left < DownConfig.SETTLE_TICKS and guess == nil then
								guess = Downed.isProne(state.tumbleTick + left, state.tumbleSpin)
							end
						end
					until state.name == States.Crash or state.body.y < -5
					T.expectEqual(state.name, States.Crash, "retombe sur le stage")
					count += 1
					wrong += if guess ~= state.prone then 1 else 0
				end
			end
			T.expect(wrong / count <= 0.05, string.format("%d prévisions fausses sur %d", wrong, count))
		end)

		T.it("montre la culbute, puis chaque situation au sol", function()
			local memory = Gesture.newMemory()
			local state = struck(SPEED + 5)
			local moment = Gesture.ofState(state, memory, TUNING)
			T.expectEqual(moment.key, States.Stunned, "figé au sol pendant l'arrêt sur image")
			T.expectEqual(moment.spin, nil)
			local seen, seq = {}, nil
			for _ = 1, 400 do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				moment = Gesture.ofState(state, memory, TUNING)
				if state.name == States.TumbleFall then
					T.expectEqual(moment.key, States.Tumble, "le même geste continue")
					T.expectEqual(moment.seq, seq)
					T.expect(moment.flags.heavy, "gros coup")
				end
				seq = moment.seq
				seen[moment.key] = moment.tick
			end
			for _, name in { "Tumble", "Crash", "Downed", "GetUp", "Idle" } do
				T.expect(seen[name], name .. " jamais montré")
			end
			T.expectEqual(seen.Crash, DownConfig.CRASH_TICKS)
		end)
	end)
end
