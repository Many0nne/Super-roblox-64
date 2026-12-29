-- Vérifie les gestes d'un combattant hors de ses coups : choix du moment et de la variante (Shared.Combat.Gesture), boucles et
-- étirement (Shared.Combat.MoveAnimation), et gestes de chaque personnage (sol, rotations, boucles sans à-coup).
return function(T, Loader)
	local loader = Loader.new()
	local AnimationConfig = loader:require("src/shared/AnimationConfig")
	local Body = loader:require("tests/lib/Body")
	local BodyPose = loader:require("src/shared/Combat/BodyPose")
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Gesture = loader:require("src/shared/Combat/Gesture")
	local MoveAnimation = loader:require("src/shared/Combat/MoveAnimation")
	local Moves = loader:require("src/shared/Combat/Moves")

	local ShieldConfig = loader:require("src/shared/ShieldConfig")

	local NOVICE = Characters.Novice
	local TUNING = CombatConfig.TUNING
	local STAGE = {
		id = "Plat",
		platforms = {
			{ name = "Sol", rect = { left = -100, right = 100, bottom = -10, top = 0 }, passThrough = false },
		},
		blastZone = { left = -400, right = 400, bottom = -400, top = 400 },
	}

	-- Cette méthode permet de donner l'écart entre deux images du corps : angle maximal (degrés) entre deux pièces.
	local function turn(a: { any }, b: { any }): number
		local worst = 0
		for index, frame in a do
			local _, _, _, xx, _, _, _, yy, _, _, _, zz = (frame:Inverse() * b[index]):GetComponents()
			worst = math.max(worst, math.deg(math.acos(math.clamp((xx + yy + zz - 1) / 2, -1, 1))))
		end
		return worst
	end

	-- Cette méthode permet de poser le corps à un tick d'un geste lorsqu'on le mesure.
	local function placed(animation, tick: number): { any }
		return Body.place(BodyPose.solve(MoveAnimation.sample(animation, tick), animation.legs), Body.ROOT)
	end

	T.describe("Gesture : choix du moment", function()
		-- Cette méthode permet de lire le moment d'un combattant lorsqu'un test l'avance.
		local function step(state, memory)
			return Gesture.ofState(state, memory, TUNING)
		end

		T.it("compte un coup reçu depuis l'impact, arrêt sur image compris, et le distingue du suivant", function()
			local memory = Gesture.newMemory()
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			step(state, memory)
			state = Fighter.applyHit(state, { vx = -10, vy = 20, hitstun = 12, hitlag = 4 }, TUNING)
			local moment = step(state, memory)
			T.expectEqual(moment.key, "Stunned", "figé au sol")
			T.expectEqual(moment.tick, 1)
			T.expectEqual(moment.duration, 16)
			T.expect(not moment.flags.behind and not moment.flags.heavy, "petit coup de face")
			local seq = moment.seq
			for _ = 1, 6 do
				state =
					Fighter.step(state, { moveX = 0, run = false, jump = false, down = false }, NOVICE, STAGE, TUNING)
				moment = step(state, memory)
			end
			T.expectEqual(moment.key, "Tumble", "parti en l'air")
			T.expectEqual(moment.tick, 7)
			T.expectEqual(moment.seq, seq, "même coup")
			state = Fighter.applyHit(state, { vx = 60, vy = 5, hitstun = 40, hitlag = 4 }, TUNING)
			moment = step(state, memory)
			T.expect(moment.seq ~= seq and moment.tick == 1, "nouveau coup")
			T.expect(moment.flags.behind and moment.flags.heavy, "gros coup dans le dos")
		end)

		T.it("garde le geste du coup reçu jusqu'au dernier tick de l'étourdissement", function()
			local memory = Gesture.newMemory()
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			state = Fighter.applyHit(state, { vx = 40, vy = 60, hitstun = 40, hitlag = 4 }, TUNING)
			local moment = step(state, memory)
			local seen = 0
			while state.name == "Tumble" do
				T.expect(moment.flags.heavy and moment.flags.behind, "même geste au tick " .. moment.tick)
				T.expect(moment.tick > seen, "le geste avance")
				seen = moment.tick
				state =
					Fighter.step(state, { moveX = 0, run = false, jump = false, down = false }, NOVICE, STAGE, TUNING)
				moment = step(state, memory)
			end
			T.expect(seen >= 44, "jusqu'à la fin : " .. seen)
		end)

		T.it("reconnaît un second coup plus faible que ce qu'il reste du premier", function()
			local memory = Gesture.newMemory()
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			state = Fighter.applyHit(state, { vx = -40, vy = 40, hitstun = 60, hitlag = 6 }, TUNING)
			local seq = step(state, memory).seq
			for _ = 1, 15 do
				state =
					Fighter.step(state, { moveX = 0, run = false, jump = false, down = false }, NOVICE, STAGE, TUNING)
				step(state, memory)
			end
			state = Fighter.applyHit(state, { vx = 12, vy = 10, hitstun = 12, hitlag = 3 }, TUNING)
			local moment = step(state, memory)
			T.expect(moment.seq ~= seq, "nouveau coup")
			T.expectEqual(moment.tick, 1)
			T.expect(moment.flags.behind and not moment.flags.heavy, "petit coup, dans le dos")
		end)

		T.it("fait avancer l'esquive aérienne jusqu'à sa dernière image", function()
			local memory = Gesture.newMemory()
			local state = Fighter.newState(0, 60, 1, NOVICE, STAGE)
			state.body.grounded = false
			local previous = 0
			for index = 1, 60 do
				local input = { moveX = 0, run = false, jump = false, down = false, shield = index >= 3 }
				state = Fighter.step(state, input, NOVICE, STAGE, TUNING)
				local moment = step(state, memory)
				if moment.key == "AirDodge" then
					T.expectEqual(moment.tick, previous + 1, "tick suivant")
					previous = moment.tick
				end
			end
			T.expectEqual(previous, TUNING.dodge.airDuration, "toute l'esquive")
		end)

		T.it("lit la force et le sens d'un coup d'après sa durée et sa poussée", function()
			local heavy = AnimationConfig.HEAVY_STUN_TICKS
			T.expect(Gesture.hurtFlags(heavy, -30, 10, 1).heavy)
			T.expect(not Gesture.hurtFlags(heavy - 1, -30, 10, 1).heavy)
			T.expect(Gesture.hurtFlags(20, -30, 10, -1).behind, "poussé dans le sens de son regard")
			T.expect(Gesture.hurtFlags(20, -5, 60, 1).upward)
			T.expect(not Gesture.hurtFlags(20, -30, 40, 1).upward)
		end)

		T.it("sait qu'une roulade commence en se retournant", function()
			for tap, turned in { [1] = true, [-1] = false } do
				local memory = Gesture.newMemory()
				local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
				local input = { moveX = 0, run = false, jump = false, down = false, shield = true }
				for _ = 1, 3 do
					state = Fighter.step(state, input, NOVICE, STAGE, TUNING)
					step(state, memory)
				end
				local roll = table.clone(input)
				roll.tapX = tap
				state = Fighter.step(state, roll, NOVICE, STAGE, TUNING)
				T.expectEqual(state.name, "Roll")
				T.expectEqual(step(state, memory).flags.turned, turned, "vers " .. tap)
				state = Fighter.step(state, input, NOVICE, STAGE, TUNING)
				T.expectEqual(step(state, memory).flags.turned, turned, "au tick suivant")
			end
		end)

		T.it("tourne le corps vers son regard d'avant, où qu'en soit le demi-tour du modèle", function()
			for _, angle in { -90, -150, -200, -270 } do
				local root = CFrame.new(3, 2, 0) * CFrame.Angles(0, math.rad(angle), 0)
				local look = (root * Gesture.facing(root, 1)).LookVector
				T.expect(look.X > 0.999, "vers +X : " .. look.X)
				look = (root * Gesture.facing(root, -1)).LookVector
				T.expect(look.X < -0.999, "vers -X : " .. look.X)
			end
		end)
	end)

	T.describe("MoveAnimation : boucle, étirement, variantes", function()
		T.it("reprend au tick de boucle après la dernière pose clé", function()
			local animation = {
				legs = "air",
				loop = 4,
				keys = {
					{ at = 1, pose = { ra = 0 } },
					{ at = 4, pose = { ra = 30 } },
					{ at = 8, pose = { ra = 70 }, ease = "linear" },
				},
			}
			T.expectEqual(MoveAnimation.sample(animation, 6).ra, 50)
			T.expectEqual(MoveAnimation.sample(animation, 8).ra, 70)
			T.expectEqual(MoveAnimation.sample(animation, 10).ra, 50)
			T.expectEqual(MoveAnimation.sample(animation, 46).ra, 50)
		end)

		T.it("s'étire sur la durée de l'état, et seulement si le geste le demande", function()
			local animation = { legs = "air", stretch = true, keys = { { at = 1, pose = {} }, { at = 30, pose = {} } } }
			T.expectEqual(MoveAnimation.tickIn(animation, 10, 20), 15)
			T.expectEqual(MoveAnimation.tickIn(animation, 10, nil), 10)
			animation.stretch = nil
			T.expectEqual(MoveAnimation.tickIn(animation, 10, 20), 10)
		end)

		T.it("prend la première variante dont toutes les conditions sont réunies", function()
			local a, b, c = { legs = "air", keys = {} }, { legs = "air", keys = {} }, nil
			c = {
				legs = "air",
				keys = {},
				cases = { { needs = { "heavy", "behind" }, animation = a }, { needs = { "heavy" }, animation = b } },
			}
			T.expect(MoveAnimation.pick(c, { heavy = true, behind = true }) == a)
			T.expect(MoveAnimation.pick(c, { heavy = true }) == b)
			T.expect(MoveAnimation.pick(c, { behind = true }) == c)
		end)
	end)

	T.describe("Gestes des personnages", function()
		for id, character in Characters do
			if not character.animations then
				continue
			end
			T.it(id .. " : données cohérentes, états connus", function()
				T.expectEqual(table.concat(Moves.validateGestures(character.animations), " ; "), "")
				for state in character.animations do
					T.expect(Fighter.States[state], "état inconnu : " .. state)
				end
			end)
			-- Tous les gestes : ceux des états, et ceux du kit qui se jouent à deux ou en boucle
			local all = {}
			-- Cette méthode permet de ranger un geste, ses variantes et celui de sa cible lorsqu'on les contrôle tous.
			local function add(name: string, animation)
				all[name] = animation
				for index, case in animation.cases or {} do
					add(name .. " variante " .. index, case.animation)
				end
				if animation.victim then
					add(name .. " cible", animation.victim)
				end
			end
			for state, animation in character.animations do
				add(state, animation)
			end
			local grab = character.moves.Grab
			if grab and grab.pummel and grab.pummel.animation then
				add("Pummel", grab.pummel.animation)
			end
			for slot, move in character.moves do
				if move.animation and (move.animation.cases or move.animation.victim) then
					add(slot, move.animation)
				end
			end
			if all.Shield then
				T.it(id .. " : le corps tient dans la bulle pleine", function()
					local center = Vector3.new(0, character.hurtbox.height * ShieldConfig.BUBBLE_CENTER, 0)
					for _, name in { "Shield", "ShieldStun" } do
						for tick = 1, all[name].keys[#all[name].keys].at do
							for index, frame in placed(all[name], tick) do
								local size = Body.JOINTS[index][6]
								for corner = 0, 7 do
									local point = frame
										* Vector3.new(
											size[1] * (corner % 2 - 0.5),
											size[2] * (corner // 2 % 2 - 0.5),
											size[3] * (corner // 4 - 0.5)
										)
									local out = (point - center).Magnitude - ShieldConfig.BUBBLE_MAX_RADIUS
									T.expect(out <= 0, string.format("%s tick %d : dépasse de %.2f", name, tick, out))
								end
							end
						end
					end
				end)
			end
			for name, animation in all do
				local last = animation.keys[#animation.keys].at
				T.it(id .. " " .. name .. " : au-dessus du sol, sans pièce qui saute, boucle sans à-coup", function()
					local previous
					for tick = 1, last + (if animation.loop then last - animation.loop else 0) do
						local frames = placed(animation, tick)
						if animation.legs == "ground" then
							local lowest = Body.lowest(frames)
							T.expect(lowest >= -0.0505, string.format("tick %d : %.2f stud sous le sol", tick, -lowest))
						elseif animation.whole then
							local joints = BodyPose.solve(MoveAnimation.sample(animation, tick), animation.legs)
							local raised = Body.place(MoveAnimation.aboveGround(joints, 0, true), Body.ROOT)
							T.expect(Body.lowest(raised) >= -0.35, string.format("tick %d : culbute dans le sol", tick))
						end
						local body = { frames[1], frames[2] }
						if previous then
							T.expect(turn(previous, body) <= 90, "tick " .. tick .. " : corps retourné d'un coup")
						end
						previous = body
					end
					if animation.loop then
						local a, b = placed(animation, animation.loop), placed(animation, last)
						T.expect(turn(a, b) < 1, "la boucle ne referme pas")
						for index, frame in a do
							T.expect((frame.Position - b[index].Position).Magnitude < 0.02, "la boucle ne referme pas")
						end
					end
				end)
			end
		end

		T.it("signale une faute dans le petit coup du maintien", function()
			local kit = table.clone(NOVICE.moves)
			local grab = table.clone(kit.Grab)
			grab.pummel = table.clone(grab.pummel)
			grab.pummel.animation = { legs = "ground", keys = { { at = 99, pose = { bras = 3 } } } }
			kit.Grab = grab
			local problems = table.concat(Moves.validate(kit), " ; ")
			for _, expected in { "clé de pose inconnue bras", "pose clé au tick 99" } do
				T.expect(string.find(problems, expected, 1, true) ~= nil, expected .. " absent de : " .. problems)
			end
		end)

		T.it("un personnage sans gestes garde ses poses provisoires", function()
			T.expect(Characters.Chud.animations == nil, "le Chud n'a pas de gestes")
			T.expect(Characters.Chud.poses.Tumble == NOVICE.poses.Tumble, "le Chud garde ses poses")
		end)
	end)
end
