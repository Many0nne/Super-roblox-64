-- Vérifie les animations de coups : lecture par tick, charge, poids et fondus (Shared.Combat.MoveAnimation), pose de profil
-- convertie en articulations (Shared.Combat.BodyPose), et animations du kit calées sur leurs fenêtres et leurs zones.
return function(T, Loader)
	local loader = Loader.new()
	local Body = loader:require("tests/lib/Body")
	local BodyPose = loader:require("src/shared/Combat/BodyPose")
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local MoveAnimation = loader:require("src/shared/Combat/MoveAnimation")
	local Moves = loader:require("src/shared/Combat/Moves")

	local FULL = CombatConfig.SMASH_CHARGE_MAX_TICKS

	-- Cette méthode permet de comparer deux nombres lorsque le calcul arrondit.
	local function near(value: number, expected: number, margin: number, label: string)
		T.expect(
			math.abs(value - expected) <= margin,
			string.format("%s : %.3f au lieu de %.3f", label, value, expected)
		)
	end

	-- Cette méthode permet de donner l'écart entre deux images du corps : angle maximal (degrés) entre deux articulations.
	local function turn(a: { [string]: CFrame }, b: { [string]: CFrame }): number
		local worst = 0
		for joint, transform in a do
			local _, _, _, xx, _, _, _, yy, _, _, _, zz = (transform:Inverse() * b[joint]):GetComponents()
			worst = math.max(worst, math.deg(math.acos(math.clamp((xx + yy + zz - 1) / 2, -1, 1))))
		end
		return worst
	end

	-- Cette méthode permet de poser le corps à un tick d'un coup lorsqu'on le mesure.
	local function posed(move, tick: number, charge: number?, charging: boolean?): { [string]: CFrame }
		local animation = move.animation
		return BodyPose.solve(MoveAnimation.sample(animation, tick, charge, charging), animation.legs)
	end

	T.describe("MoveAnimation : lecture", function()
		local animation = {
			legs = "air",
			charge = { { at = 0, pose = { ra = 0 } }, { at = 60, pose = { ra = -60 } } },
			keys = {
				{ at = 4, pose = { ra = -80 } },
				{ at = 5, pose = { ra = 90 } },
				{ at = 9, pose = { ra = 100, la = 40 }, ease = "linear" },
			},
		}

		T.it("atteint chaque pose clé à son tick, tient avant la première et après la dernière", function()
			T.expectEqual(MoveAnimation.sample(animation, 1).ra, -80)
			T.expectEqual(MoveAnimation.sample(animation, 4).ra, -80)
			T.expectEqual(MoveAnimation.sample(animation, 5).ra, 90)
			T.expectEqual(MoveAnimation.sample(animation, 7).ra, 95)
			T.expectEqual(MoveAnimation.sample(animation, 7).la, 20, "une clé absente vaut 0")
			T.expectEqual(MoveAnimation.sample(animation, 50).ra, 100)
			T.expectEqual(MoveAnimation.sample(animation, 4.5).ra, 5, "tick fractionnaire d'un combattant distant")
		end)

		T.it("suit la charge, puis part de la pose où elle s'est arrêtée", function()
			T.expectEqual(MoveAnimation.sample(animation, 30, 30, true).ra, -30)
			T.expectEqual(MoveAnimation.sample(animation, 200, 200, true).ra, -60, "bornée à la charge pleine")
			T.expectEqual(MoveAnimation.sample(animation, 30, 30).ra, -30, "départ du coup sans saut")
			T.expectEqual(MoveAnimation.sample(animation, 34, 30).ra, -80, "ticks du coup décalés de la charge")
			T.expectEqual(MoveAnimation.sample(animation, 35, 30).ra, 90)
		end)

		T.it("rend le corps à l'animation de fond à la fin du coup seulement", function()
			T.expectEqual(MoveAnimation.weight(animation, 1, 20), 1)
			T.expectEqual(MoveAnimation.weight(animation, 20 - MoveAnimation.LEAVE_TICKS, 20), 1)
			T.expectEqual(MoveAnimation.weight(animation, 17, 20), 0.5)
			T.expectEqual(MoveAnimation.weight(animation, 20, 20), 0)
		end)

		T.it("prévoit la hauteur de l'image suivante pendant une chute, jamais sous le sol", function()
			T.expectEqual(MoveAnimation.clearanceAhead(3, -30, 0.1), 0)
			T.expectEqual(MoveAnimation.clearanceAhead(3, -10, 0.1), 2)
			T.expectEqual(MoveAnimation.clearanceAhead(3, 10, 0.1), 3, "en montée, la hauteur actuelle")
			T.expectEqual(MoveAnimation.clearanceAhead(math.huge, -30, 0.1), math.huge, "dans le vide")
		end)

		T.it("passe d'une occupation à l'autre sans saut, et ne retarde rien ensuite", function()
			local fade = MoveAnimation.newFade()
			local rest = { Waist = CFrame.new() }
			local raised = { Waist = CFrame.new(0, 1, 0) }
			T.expectEqual(MoveAnimation.fade(fade, nil, rest, 4, 1).Waist.Y, 0)
			local first = MoveAnimation.fade(fade, "coup 1", raised, 4, 1).Waist.Y
			T.expect(first > 0 and first < 1, "première image entre les deux : " .. first)
			local second = MoveAnimation.fade(fade, "coup 1", raised, 4, 1).Waist.Y
			T.expect(second > first and second < 1, "le fondu avance : " .. second)
			for _ = 1, 2 do
				MoveAnimation.fade(fade, "coup 1", raised, 4, 1)
			end
			T.expectEqual(
				MoveAnimation.fade(fade, "coup 1", rest, 4, 1).Waist.Y,
				0,
				"même coup, fondu fini : la pose telle quelle"
			)
			-- Interrompu en plein fondu : on repart de ce qui était affiché
			MoveAnimation.fade(fade, "coup 2", raised, 4, 1)
			local shown = fade.shown.Waist.Y
			local after = MoveAnimation.fade(fade, nil, rest, 1000, 1).Waist.Y
			near(after, shown, 0.01, "coupé")
		end)
	end)

	T.describe("BodyPose", function()
		T.it("garde le corps debout quand la pose est vide", function()
			local frames = Body.place(BodyPose.solve({}, "ground"), Body.ROOT)
			near(Body.lowest(frames), 0, 0.01, "semelles au sol")
			for _, transform in BodyPose.solve({}, "ground") do
				near(turn({ a = transform }, { a = CFrame.new() }), 0, 2, "articulation au repos")
			end
		end)

		T.it("vise de profil, quelle que soit l'inclinaison du buste et du bassin", function()
			for _, lean in { -50, 0, 60 } do
				local joints = BodyPose.solve({ lean = lean, hip = lean / 2, twist = 40, hipy = 20, ra = 90 }, "ground")
				local frames = Body.place(joints, Body.ROOT)
				local shoulder, hand = frames[7], frames[9]
				near(hand.Y - shoulder.Y, 0, 0.01, "bras à l'horizontale, buste à " .. lean)
				T.expect(hand.X > shoulder.X + 1, "bras devant")
			end
		end)

		T.it("pose les pieds où la pose le demande, bassin tourné ou non", function()
			for _, hipy in { 0, 40 } do
				local pose = { py = -0.5, px = 0.3, hip = 15, hipy = hipy, lf = 0.9, rf = -0.6, rp = -30, rh = 0.1 }
				local frames = Body.place(BodyPose.solve(pose, "ground"), Body.ROOT)
				local left, right = Body.outline(frames[12], { 1, 0.3, 1 }), Body.outline(frames[15], { 1, 0.3, 1 })
				local low = { math.huge, math.huge }
				for index, hull in { left, right } do
					for _, p in hull do
						low[index] = math.min(low[index], p[2])
					end
				end
				near(low[1], 0, 0.06, "pied gauche au sol")
				near(low[2], 0.1, 0.06, "pied droit à la hauteur voulue")
				near(frames[12].X, 0.9, 0.06, "pied gauche en place")
			end
		end)
	end)

	T.describe("Animations du kit", function()
		-- Coups dont le membre met un tick à traverser une seconde zone au contact : la zone principale se juge ensuite
		local PASSING = { TiltUp = 1, SmashUp = 1 }
		-- Racine d'une cible tenue : devant le teneur, tournée vers lui
		local HELD_ROOT = CFrame.new(Characters.Novice.moves.Grab.holdDistance, 3, 0) * CFrame.Angles(0, math.pi / 2, 0)

		for id, character in Characters do
			for slot, move in character.moves do
				local animation = move.animation
				if not animation then
					continue
				end
				local name = id .. " " .. slot
				local duration = Moves.duration(move)

				T.it(
					name .. " : frappe au premier tick actif, tenue pendant la fenêtre, fin sur la durée du coup",
					function()
						local keyed = {}
						for _, key in animation.keys do
							keyed[key.at] = true
						end
						T.expect(keyed[move.startup + 1], "une pose clé au premier tick actif")
						T.expectEqual(animation.keys[#animation.keys].at, duration, "dernière pose clé")
						local held = MoveAnimation.weight(animation, move.startup + move.active + 1, duration)
						T.expectEqual(held, 1, "le coup tient tout le corps au-delà de sa fenêtre")
						local entry = animation.enter or MoveAnimation.ENTER_TICKS
						T.expect(entry <= move.startup + 1, "le fondu d'entrée est fini quand le coup touche")
					end
				)

				T.it(name .. " : ce qui frappe est dans la zone à chaque tick actif", function()
					-- Projection arrière : c'est la cible qui frappe, avant son départ
					local swung = Moves.THROWS[slot] and animation.victim
					for tick = 1, move.startup + move.active do
						local index = Moves.activeHitboxes(move, tick)[1]
						if index then
							local frames = if swung
								then Body.place(
									BodyPose.solve(MoveAnimation.sample(swung, tick), swung.legs),
									HELD_ROOT
								)
								else Body.place(posed(move, tick), Body.ROOT)
							local zone = Hitboxes.place(move.hitboxes[index], 0, 0, 1, 0, tick)
							local gap = Body.cover(frames, zone, slot)
							-- Son corps tourne : aux bords de chaque fenêtre, il passe devant ou derrière lui
							local limit = if swung
								then 1.75
								elseif tick <= move.startup + (PASSING[slot] or 0) then 1
								else 0.55
							T.expect(gap <= limit, string.format("tick %d : à %.2f stud du centre", tick, gap))
						end
					end
				end)

				T.it(name .. " : le corps ne tourne jamais de plus de 90 degrés d'une image à la suivante", function()
					local previous
					for tick = 1, duration - 1 do
						local frames = Body.place(posed(move, tick), Body.ROOT)
						local body = { bassin = frames[1], buste = frames[2] }
						local turned = if previous then turn(previous, body) else 0
						T.expect(turned <= 90, string.format("tick %d : %.0f degrés", tick, turned))
						previous = body
					end
				end)

				local aloft = MoveAnimation.pick(animation, { air = true })
				if aloft ~= animation then
					T.it(name .. " : en l'air, mêmes ticks qu'au sol, sans plus de 90 degrés par image", function()
						local ground, air = {}, {}
						for _, key in animation.keys do
							ground[key.at] = true
						end
						for _, key in aloft.keys do
							air[key.at] = true
						end
						T.expect(air[move.startup] and air[move.startup + 1], "armé et tir sur leurs ticks")
						T.expectEqual(aloft.keys[#aloft.keys].at, duration, "dernière pose clé")
						local previous
						for tick = 1, duration - 1 do
							local joints = BodyPose.solve(MoveAnimation.sample(aloft, tick), aloft.legs)
							local frames = Body.place(joints, Body.ROOT)
							local body = { bassin = frames[1], buste = frames[2] }
							local turned = if previous then turn(previous, body) else 0
							T.expect(turned <= 90, string.format("tick %d : %.0f degrés", tick, turned))
							T.expect(Body.lowest(frames) >= -0.5, string.format("tick %d : jambes trop basses", tick))
							previous = body
						end
					end)
				end

				if move.air then
					T.it(
						name .. " : ne traverse pas le sol en arrivant dessus, et ne change pas loin du sol",
						function()
							for tick = 1, duration do
								local joints = posed(move, tick)
								T.expect(
									MoveAnimation.aboveGround(joints, 5) == joints,
									"loin du sol, pose telle quelle"
								)
								for _, clearance in { 0, 0.3, 0.8 } do
									local frames = Body.place(MoveAnimation.aboveGround(joints, clearance), Body.ROOT)
									local lowest = Body.lowest({ frames[12], frames[15] }, { 12, 15 })
									T.expect(
										lowest >= -clearance - 0.06,
										string.format("tick %d, à %.1f du sol : %.2f", tick, clearance, lowest)
									)
								end
							end
						end
					)
				end

				if animation.legs == "ground" then
					T.it(name .. " : ne traverse pas le sol", function()
						for tick = 1, duration do
							local lowest = Body.lowest(Body.place(posed(move, tick), Body.ROOT))
							T.expect(lowest >= -0.05, string.format("tick %d : %.2f stud", tick, lowest))
						end
						for tick = 0, if animation.charge then FULL else -1 do
							local lowest = Body.lowest(Body.place(posed(move, tick, tick, true), Body.ROOT))
							T.expect(lowest >= -0.05, string.format("charge %d : %.2f stud", tick, lowest))
						end
					end)
				end

				if animation.charge then
					T.it(name .. " : la charge monte sans trembler et sans à-coup au départ du coup", function()
						local previous = posed(move, 0, 0, true)
						local moved = 0
						for tick = 1, FULL do
							local current = posed(move, tick, tick, true)
							local step = turn(previous, current)
							T.expect(step <= 3, string.format("tick %d : %.1f degrés en une image", tick, step))
							moved += step
							previous = current
						end
						T.expect(moved >= 25, "charge immobile : " .. moved)
						for _, charge in { 1, 20, FULL } do
							local jump = turn(posed(move, charge, charge, true), posed(move, charge + 0.01, charge))
							T.expect(jump < 1, string.format("charge de %d : saut de %.1f degrés", charge, jump))
						end
					end)
				end
			end
		end
	end)

	T.describe("Animations : contrôle des données", function()
		T.it("un coup qui n'a qu'une pose reste valide ; sans l'une ni l'autre, il est signalé", function()
			local kit = table.clone(Characters.Novice.moves)
			local jab = table.clone(kit.GroundNeutral)
			jab.animation = nil
			jab.pose = { RightShoulder = { 95, 0, 0 } }
			kit.GroundNeutral = jab
			T.expectEqual(table.concat(Moves.validate(kit), " ; "), "")
			jab.pose = nil
			T.expectEqual(table.concat(Moves.validate(kit), " ; "), "GroundNeutral : ni animation ni pose")
		end)

		T.it("signale une variante en l'air mal formée ou inutile", function()
			local kit = table.clone(Characters.Novice.moves)
			local jab = table.clone(kit.GroundNeutral)
			jab.animation = table.clone(jab.animation)
			jab.animation.cases = {
				{ needs = { "air", "mouille" }, animation = { legs = "eau", keys = { { at = 1, pose = {} } } } },
			}
			kit.GroundNeutral = jab
			local problems = table.concat(Moves.validate(kit), " ; ")
			for _, expected in
				{ "réservée à un coup utilisable partout", "jambes inconnues eau", "circonstance inconnue mouille" }
			do
				T.expect(string.find(problems, expected, 1, true) ~= nil, expected .. " absent de : " .. problems)
			end
		end)

		T.it("signale une animation incohérente", function()
			local kit = table.clone(Characters.Novice.moves)
			local jab = table.clone(kit.GroundNeutral)
			jab.animation = {
				legs = "eau",
				keys = {
					{ at = 5, pose = { bras = 90 } },
					{ at = 5, pose = {}, ease = "mou" },
					{ at = 99, pose = {} },
				},
			}
			kit.GroundNeutral = jab
			local smash = table.clone(kit.SmashUp)
			smash.animation = table.clone(smash.animation)
			smash.animation.charge = nil
			kit.SmashUp = smash
			local problems = table.concat(Moves.validate(kit), " ; ")
			for _, expected in
				{
					"jambes inconnues eau",
					"clé de pose inconnue bras",
					"arrivée inconnue mou",
					"pose clé au tick 5 hors de l'ordre",
					"pose clé au tick 99 hors de l'ordre",
					"SmashUp : pose de charge attendue",
				}
			do
				T.expect(string.find(problems, expected, 1, true) ~= nil, expected .. " absent de : " .. problems)
			end
		end)
	end)
end
