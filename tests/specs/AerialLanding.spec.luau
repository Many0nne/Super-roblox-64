-- Vérifie l'atterrissage pendant une attaque aérienne (issue #96), pour chaque personnage : récupération due seulement
-- pendant que le coup touche, évitée par le bouclier pressé juste avant le sol, arrêt au bord pendant la récupération ;
-- spéciaux et coups au sol inchangés.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Choice = loader:require("src/shared/Drawn/Choice")
	local Drawings = loader:require("src/shared/Drawings")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Gesture = loader:require("src/shared/Combat/Gesture")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Stages = loader:require("src/shared/Stages")

	local STAGE = Stages.Test
	local GROUND = STAGE.platforms[1].rect
	local States = Fighter.States
	local Slots = Moves.Slots
	local SMOOTH = CombatConfig.SMOOTH_LANDING_TICKS
	local AERIALS = { "AirNeutral", "AirForward", "AirBack", "AirUp", "AirDown" }

	-- Cette méthode permet de composer les entrées d'un tick lorsqu'un test décrit un scénario : tout est relâché
	-- sauf ce que `held` précise.
	local function input(held: { [string]: any }?)
		local result =
			{ moveX = 0, run = false, jump = false, down = false, up = false, attack = false, shield = false }
		for key, value in held or {} do
			result[key] = value
		end
		return result
	end

	local NEUTRAL = input()
	local SHIELD = input({ shield = true })

	-- Cette méthode permet de placer un combattant juste au-dessus du sol lorsqu'un test veut qu'il se pose au tick
	-- `tick` de son coup, à `x`, avec l'élan `vx`.
	local function aboutToLand(character, slot: string, tick: number, x: number?, vx: number?)
		local state = Fighter.newState(x or 0, GROUND.top + 0.1, 1, character, STAGE)
		state.body.grounded = false
		state.body.vy = -30
		state.body.vx = vx or 0
		state.moveId = slot
		state.moveTick = tick - 1
		state.moveSeq = 1
		state.shieldHeld = false
		return state
	end

	-- Cette méthode permet de compter les ticks sans contrôle qui suivent un atterrissage lorsqu'un test les mesure.
	local function lagAfter(state, character): number
		local ticks = 0
		while true do
			state = Fighter.step(state, NEUTRAL, character, STAGE)
			if state.name ~= States.AttackLand then
				return ticks
			end
			ticks += 1
		end
	end

	for id, character in { Novice = Characters.Novice, Chud = Characters.Chud } do
		T.describe("Atterrissage d'une attaque aérienne : " .. id, function()
			T.it("a pour fenêtre les ticks où le coup touche", function()
				for _, slot in AERIALS do
					local move = character.moves[slot]
					T.expectEqual(move.landingWindow.from, move.startup + 1, slot)
					T.expectEqual(move.landingWindow.to, move.startup + move.active, slot)
				end
			end)

			T.it("ne doit sa récupération que posé pendant la fenêtre, à chaque tick du coup", function()
				for _, slot in AERIALS do
					local move = character.moves[slot]
					for tick = 1, Moves.duration(move) - 1 do
						local landed = Fighter.step(aboutToLand(character, slot, tick), NEUTRAL, character, STAGE)
						local due = tick >= move.landingWindow.from and tick <= move.landingWindow.to
						local label = slot .. " tick " .. tick
						T.expect(landed.body.grounded and landed.moveId == nil, label .. " : coup interrompu")
						T.expectEqual(lagAfter(landed, character), if due then move.landingLag else 0, label)
					end
				end
			end)

			T.it("ne doit que l'atterrissage ordinaire hors de la fenêtre du coup", function()
				for _, slot in AERIALS do
					local move = character.moves[slot]
					for _, tick in { 1, move.landingWindow.to + 1 } do
						local landed = Fighter.step(aboutToLand(character, slot, tick), NEUTRAL, character, STAGE)
						local after = Fighter.step(landed, input({ attack = true }), character, STAGE)
						for _ = 2, character.movement.landingTicks do
							T.expectEqual(after.moveId, nil, slot .. " : encore posé")
							after = Fighter.step(after, NEUTRAL, character, STAGE)
						end
						T.expectEqual(after.moveId, Slots.GroundNeutral, slot .. " tick " .. tick)
					end
				end
			end)

			T.it("évite la récupération si le bouclier est pressé juste avant le sol, pas plus tôt", function()
				for _, slot in AERIALS do
					local move = character.moves[slot]
					local tick = move.landingWindow.from
					for age = 0, SMOOTH + 2 do
						local state = aboutToLand(character, slot, tick)
						-- Pressé il y a `age` ticks : l'état d'avant le porte, sauf au tick même
						state.shieldAge = age - 1
						local landed = Fighter.step(state, if age == 0 then SHIELD else NEUTRAL, character, STAGE)
						local lag = if age <= SMOOTH then 0 else move.landingLag
						T.expectEqual(lagAfter(landed, character), lag, slot .. " bouclier " .. age)
					end
				end
			end)

			T.it(
				"compte l'appui depuis la pression, même pendant l'arrêt sur image, sans lancer d'esquive",
				function()
					local move = character.moves.AirDown
					-- Cette méthode permet de presser le bouclier `held` ticks, `before` ticks avant de toucher le sol.
					local function fall(before: number, held: number)
						local state = aboutToLand(character, "AirDown", move.landingWindow.from)
						state.hitlag = before
						for index = 1, before do
							state = Fighter.step(state, if index <= held then SHIELD else NEUTRAL, character, STAGE)
							T.expectEqual(state.airDodgeTick, 0, "pas d'esquive")
						end
						return Fighter.step(state, if before < held then SHIELD else NEUTRAL, character, STAGE)
					end
					T.expectEqual(fall(SMOOTH, 1).landingLag, 0, "à la limite")
					local brief = aboutToLand(character, "AirDown", move.landingWindow.from)
					brief = Fighter.step(brief, input({ shieldTapped = true }), character, STAGE)
					T.expectEqual(brief.landingLag, 0, "appui plus court qu'un tick")
					T.expectEqual(fall(SMOOTH + 1, 1).landingLag, move.landingLag, "trop tôt")
					T.expectEqual(
						fall(SMOOTH + 1, 99).landingLag,
						move.landingLag,
						"tenu trop tôt : c'est l'appui qui compte"
					)
					local held = fall(4, 99)
					T.expectEqual(held.landingLag, 0)
					for _ = 1, character.movement.landingTicks do
						held = Fighter.step(held, SHIELD, character, STAGE)
					end
					T.expectEqual(held.name, States.Shield, "tenu : il se lève")
				end
			)

			T.it("s'arrête au bord pendant la récupération et reprend la main ; il en tombe s'il pousse", function()
				local move = character.moves.AirForward
				local tick = move.landingWindow.from
				-- Cette méthode permet de glisser vers le bord droit après s'être posé, direction `held` tenue.
				local function slide(held, facing: number)
					local state = aboutToLand(character, "AirForward", tick, GROUND.right - 0.3, 23)
					state.body.facing = facing
					state = Fighter.step(state, NEUTRAL, character, STAGE)
					T.expectEqual(state.landingLag, move.landingLag)
					for elapsed = 1, move.landingLag do
						state = Fighter.step(state, held, character, STAGE)
						if state.landingLag == 0 then
							return state, elapsed
						end
					end
					return state, move.landingLag
				end
				local stopped, elapsed = slide(NEUTRAL, 1)
				T.expect(stopped.body.grounded, "resté sur le stage")
				T.expectEqual(stopped.body.vx, 0)
				T.expect(elapsed < move.landingLag, "récupération écourtée")
				local after = Fighter.step(stopped, input({ attack = true }), character, STAGE)
				T.expectEqual(after.moveId, Slots.GroundNeutral, "libre au tick suivant")
				T.expect(not slide(input({ moveX = 1, run = true }), 1).body.grounded, "direction à fond : il tombe")
				T.expect(not slide(NEUTRAL, -1).body.grounded, "dos au vide : il tombe")
			end)

			T.it("juge le bord sur tout ce qui le déplace, poussée d'une éjection comprise", function()
				-- Cette méthode permet de glisser en récupération au bord droit, avec cet élan et cette poussée.
				local function slide(facing: number, vx: number, pushX: number)
					local state = Fighter.newState(GROUND.right + 0.3, GROUND.top, facing, character, STAGE)
					state.landingLag, state.attackLanding = 20, true
					state.body.vx, state.body.pushX = vx, pushX
					for _ = 1, 20 do
						state = Fighter.step(state, NEUTRAL, character, STAGE)
					end
					return state.body.grounded
				end
				T.expect(slide(1, 0, 25), "poussé face au vide : arrêté")
				T.expect(slide(1, -4, 30), "poussé plus fort que son élan : arrêté")
				T.expect(not slide(-1, 0, 25), "poussé dos au vide : il tombe")
				T.expect(not slide(-1, -4, 30), "élan vers le stage, dos au vide : il tombe")
			end)

			T.it("ne montre la pose de récupération chez le joueur que si elle est due", function()
				local move = character.moves.AirForward
				for tick, due in { [2] = false, [move.landingWindow.from] = true, [move.landingWindow.to + 3] = false } do
					local state = aboutToLand(character, "AirForward", tick)
					local gestures, drawings = Gesture.newMemory(), Choice.newMemory()
					local gesture, track = false, false
					for _ = 1, move.landingLag do
						state = Fighter.step(state, NEUTRAL, character, STAGE)
						local moment = Gesture.ofState(state, gestures, CombatConfig.TUNING)
						local shown = Choice.next(drawings, Choice.viewOf(state), Drawings.Chud, character.movement)
						gesture = gesture or moment.key == States.AttackLand
						track = track or shown.track == "AttackLand"
					end
					T.expectEqual(gesture, due, "geste, tick " .. tick)
					T.expectEqual(track, due, "dessin, tick " .. tick)
				end
			end)

			T.it("ne change rien aux coups au sol, bouclier pressé ou non", function()
				for _, slot in { "GroundNeutral", "TiltForward", "TiltUp", "TiltDown", "DashAttack", "SmashDown" } do
					local move = character.moves[slot]
					T.expectEqual(move.landingWindow, nil, slot)
					for _, held in { NEUTRAL, SHIELD } do
						local state = Fighter.newState(0, GROUND.top, 1, character, STAGE)
						state.moveId, state.moveTick, state.shieldHeld = slot, 0, false
						local ticks = 0
						while state.moveId do
							state = Fighter.step(state, held, character, STAGE)
							ticks += 1
						end
						T.expectEqual(ticks, Moves.duration(move), slot)
						T.expectEqual(state.landingLag, 0, slot)
					end
				end
			end)

			T.it("ne change rien au spécial haut, à la chute impuissante ni à l'esquive", function()
				local move = character.moves.SpecialUp
				for _, tick in { move.motion[#move.motion].to + 1, Moves.duration(move) - 1 } do
					local state = aboutToLand(character, "SpecialUp", tick)
					local landed = Fighter.step(state, SHIELD, character, STAGE)
					T.expectEqual(landed.landingLag, move.landingLag, "spécial haut tick " .. tick)
					T.expect(not landed.attackLanding, "le bord ne l'arrête pas")
				end
				local helpless = aboutToLand(character, "AirUp", 1)
				helpless.moveId = nil
				helpless.helpless = true
				helpless.attackLanding = true
				helpless = Fighter.step(helpless, SHIELD, character, STAGE)
				T.expect(helpless.landingLag > 0 and not helpless.attackLanding, "chute impuissante")
				local dodging = aboutToLand(character, "AirUp", 1)
				dodging.moveId = nil
				dodging.attackLanding = true
				dodging = Fighter.step(dodging, SHIELD, character, STAGE)
				T.expectEqual(dodging.landingLag, CombatConfig.TUNING.dodge.airLandingLag, "esquive")
				T.expect(not dodging.attackLanding)
			end)
		end)
	end

	T.describe("Atterrissage d'une attaque aérienne : données", function()
		T.it("refuse une fenêtre manquante, hors du coup, ou sur un coup au sol", function()
			-- Cette méthode permet de lister les problèmes d'un kit dont un coup est modifié.
			local function problems(slot: string, change: (any) -> ()): string
				local kit = table.clone(Characters.Novice.moves)
				kit[slot] = table.clone(kit[slot])
				change(kit[slot])
				return table.concat(Moves.validate(kit), " ; ")
			end
			-- Cette méthode permet de chercher un problème attendu lorsqu'un kit modifié vient d'être contrôlé.
			local function expectProblem(text: string, expected: string)
				T.expect(string.find(text, expected, 1, true) ~= nil, "attendu : " .. expected .. ", obtenu : " .. text)
			end
			expectProblem(
				problems("AirUp", function(move)
					move.landingWindow = nil
				end),
				"AirUp : fenêtre d'atterrissage absente"
			)
			expectProblem(
				problems("AirUp", function(move)
					move.landingWindow = { from = 6, to = 99 }
				end),
				"AirUp : fenêtre d'atterrissage hors du coup"
			)
			expectProblem(
				problems("TiltUp", function(move)
					move.landingWindow = { from = 1, to = 2 }
				end),
				"TiltUp : fenêtre d'atterrissage absente ou inutile"
			)
		end)
	end)
end
