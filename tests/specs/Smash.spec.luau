-- Vérifie la dash attack et les smashes (issue #28) : un smash part dès l'appui, touche tenue ou non (issue #143),
-- entrées (impulsion + attaque dans les deux ordres, course, touche de marche), et ce que le serveur en accepte.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local Moves = loader:require("src/shared/Combat/Moves")
	local StageGeometry = loader:require("src/shared/StageGeometry")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local MOVES = NOVICE.moves
	local STAGE = Stages.Main
	local Slots = Moves.Slots
	local Reasons = HitValidation.Reasons
	local WINDOW = CombatConfig.SMASH_INPUT_WINDOW_TICKS
	local LATE = CombatConfig.SMASH_LATE_TICKS

	-- Cette méthode permet de composer les entrées d'un tick lorsqu'un test décrit un scénario : tout est relâché
	-- sauf ce que `held` précise.
	local function input(held: { [string]: any }?)
		local result = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }
		for key, value in held or {} do
			result[key] = value
		end
		return result
	end

	local NEUTRAL = input()
	local HOLD = input({ attack = true })

	-- Cette méthode permet d'avancer un combattant de plusieurs ticks avec les mêmes entrées lorsqu'un test rejoue un
	-- scénario.
	local function run(state, held, ticks: number)
		for _ = 1, ticks do
			state = Fighter.step(state, held, NOVICE, STAGE)
		end
		return state
	end

	-- Cette méthode permet de poser un combattant immobile au sol lorsqu'un test commence.
	local function standing(facing: number?)
		return run(Fighter.newState(0, 0, facing or 1, NOVICE, STAGE), NEUTRAL, 1)
	end

	-- Entrées qui lancent chaque smash
	local TAPS = {
		{ Slots.SmashForward, { tapX = 1, moveX = 1 } },
		{ Slots.SmashUp, { tapUp = true } },
		{ Slots.SmashDown, { tapDown = true } },
	}

	-- Cette méthode permet de dérouler un smash jusqu'après sa fin, attaque tenue (`held`) ou seulement tapée, et de noter à
	-- chaque tick le coup, sa place et ce qu'il touche d'une cible collée.
	local function trace(character, slot: string, tap: { [string]: any }, held: boolean)
		local state = Fighter.step(Fighter.newState(0, 0, 1, character, STAGE), input(), character, STAGE)
		-- Des cibles devant et derrière : chaque smash en touche au moins une
		local targets = {}
		for _, x in { -2, 1, 2, 4 } do
			local box = Hitboxes.hurtbox(character.hurtboxes)
			table.insert(targets, { id = "cible " .. x, x = x, y = 0, hurtbox = box })
		end
		local rows, strikes = {}, {}
		for tick = 1, Moves.duration(character.moves[slot]) + 20 do
			local keys = input({ attack = held or tick == 1, attackPressed = tick == 1 })
			for key, value in if tick == 1 then tap else {} do
				keys[key] = value
			end
			state = Fighter.step(state, keys, character, STAGE)
			for _, strike in Fighter.detectHits(state, character, targets) do
				table.insert(strikes, { tick = tick, id = strike.id, damage = strike.hit.damage })
				state = Fighter.registerHit(state, strike.id, 0, strike.group)
			end
			table.insert(
				rows,
				string.format(
					"%d %s %d %d %.3f %.3f",
					tick,
					tostring(state.moveId),
					state.moveTick,
					state.moveSeq,
					state.body.x,
					state.body.y
				)
			)
		end
		return table.concat(rows, "\n"), strikes, state
	end

	T.describe("Smash : il part à l'appui", function()
		T.it("part et frappe aux mêmes ticks, avec les mêmes effets, attaque tenue ou tapée", function()
			for id, character in Characters do
				for _, case in TAPS do
					local slot, tap = case[1], case[2]
					local label = id .. " " .. slot
					local move = character.moves[slot]
					local tapped, tappedStrikes = trace(character, slot, tap, false)
					local held, heldStrikes = trace(character, slot, tap, true)
					T.expectEqual(held, tapped, label)
					T.expect(
						string.find(tapped, "1 " .. slot .. " 1 1", 1, true) == 1,
						label .. " : parti au tick de l'appui"
					)
					T.expectEqual(#heldStrikes, #tappedStrikes, label)
					T.expect(#tappedStrikes > 0, label .. " : il touche")
					for index, strike in tappedStrikes do
						T.expectEqual(heldStrikes[index].tick, strike.tick, label .. " : même tick")
						T.expectEqual(heldStrikes[index].id, strike.id, label .. " : même cible")
						T.expectEqual(heldStrikes[index].damage, strike.damage, label .. " : mêmes dégâts")
					end
					T.expectEqual(tappedStrikes[1].damage, move.hit.damage, label .. " : ceux du kit")
					T.expect(tappedStrikes[1].tick > move.startup, label .. " : après sa préparation")
				end
			end
		end)

		T.it("ne relance pas un second smash et ne bloque rien quand l'attaque reste tenue", function()
			for _, case in TAPS do
				local slot, tap = case[1], case[2]
				local _, _, state = trace(NOVICE, slot, tap, true)
				T.expectEqual(state.moveId, nil, slot .. " : fini")
				T.expectEqual(state.moveSeq, 1, slot .. " : un seul")
				local jumped = Fighter.step(state, input({ attack = true, jump = true }), NOVICE, STAGE)
				T.expectEqual(jumped.name, Fighter.States.JumpSquat, slot .. " : il saute, attaque tenue")
				local again = Fighter.step(state, input({ attack = true, attackPressed = true }), NOVICE, STAGE)
				T.expectEqual(again.moveId, Slots.GroundNeutral, slot .. " : un nouvel appui frappe")
			end
		end)

		T.it("est abandonné quand un coup est reçu", function()
			local state = Fighter.step(standing(), input({ tapX = 1, moveX = 1, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SmashForward)
			state = Fighter.applyHit(run(state, HOLD, 5), blow(10, 10, 20, 3))
			T.expectEqual(state.moveId, nil)
		end)

		T.it("fait sortir une cible aux pourcentages de ses dégâts, sans bonus", function()
			-- Cette méthode permet de dire si une cible inerte au centre du sol sort des limites lorsqu'elle reçoit
			-- ce coup à ce pourcentage (avant le coup), comme tools/measure-combat.luau.
			local function knockedOut(hit, percent: number): boolean
				local launch =
					Knockback.launch(hit, Knockback.percentAfter(percent, hit), 100, 1, 1, CombatConfig.TUNING)
				local state = Fighter.applyHit(standing(-1), launch)
				for _ = 1, 900 do
					state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
					if StageGeometry.isOutsideBlastZone(STAGE, state.body.x, state.body.y) then
						return true
					end
					if state.body.grounded and state.hitstun == 0 and state.hitlag == 0 and state.body.pushX == 0 then
						return false
					end
				end
				return false
			end
			-- Cette méthode permet de trouver, par dichotomie entre 0 et 300 %, le pourcentage à partir duquel le
			-- coup fait sortir la cible lorsqu'un test compare des seuils de sortie.
			local function threshold(hit): number
				local low, high = 0, 300
				while low < high do
					local middle = (low + high) // 2
					if knockedOut(hit, middle) then
						high = middle
					else
						low = middle + 1
					end
				end
				return low
			end
			-- Seuils de la règle choisie par l'utilisateur le 2026-12-30 (issue #112) ; Grand balayage : valeurs de l'issue #144
			for slot, expected in { SmashForward = 27, SmashUp = 73, SmashDown = 52 } do
				T.expectEqual(threshold(MOVES[slot].hit), expected, slot)
			end
		end)
	end)

	T.describe("Smash : entrées", function()
		T.it("donne le smash de la direction de l'impulsion, quelles que soient les directions tenues", function()
			local cases = {
				{ { tapX = 1, moveX = 1, run = true }, Slots.SmashForward, 1 },
				{ { tapX = -1, moveX = -1, run = true }, Slots.SmashForward, -1 },
				{ { tapX = -1 }, Slots.SmashForward, -1 },
				{ { tapUp = true, up = true, jump = true }, Slots.SmashUp, 1 },
				{ { tapDown = true, down = true }, Slots.SmashDown, 1 },
			}
			for _, case in cases do
				local held = case[1]
				held.attack = true
				local state = Fighter.step(standing(), input(held), NOVICE, STAGE)
				T.expectEqual(state.moveId, case[2])
				T.expectEqual(state.body.facing, case[3], case[2] .. " : regard")
				T.expect(state.body.grounded, case[2] .. " : au sol")
			end
		end)

		T.it("accepte l'attaque jusqu'à la fin de la fenêtre après l'impulsion, pas au-delà", function()
			local state = Fighter.step(standing(), input({ tapX = 1, moveX = 1 }), NOVICE, STAGE)
			state = run(state, input({ moveX = 1 }), WINDOW - 1)
			state = Fighter.step(state, input({ moveX = 1, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SmashForward, "dans la fenêtre")

			state = Fighter.step(standing(), input({ tapX = 1, moveX = 1 }), NOVICE, STAGE)
			state = run(state, input({ moveX = 1 }), WINDOW)
			state = Fighter.step(state, input({ moveX = 1, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.TiltForward, "après la fenêtre, marche : le tilt")
		end)

		T.it("change le Direct en smash quand l'impulsion suit de peu l'attaque", function()
			local state = Fighter.step(standing(), HOLD, NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.GroundNeutral)
			state = run(state, HOLD, LATE - 1)
			state = Fighter.step(state, input({ attack = true, tapX = -1, moveX = -1, run = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SmashForward, "attaque puis impulsion")
			T.expectEqual(state.body.facing, -1)
			T.expectEqual(state.moveSeq, 2, "un nouveau coup, annoncé comme tel")

			state = Fighter.step(standing(), HOLD, NOVICE, STAGE)
			state = run(state, HOLD, LATE)
			state = Fighter.step(state, input({ attack = true, tapUp = true, up = true, jump = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.GroundNeutral, "trop tard : le Direct continue")
		end)

		T.it("annule la préparation du saut pour le smash haut", function()
			local state = Fighter.step(standing(), input({ tapUp = true, up = true, jump = true }), NOVICE, STAGE)
			T.expectEqual(state.name, Fighter.States.JumpSquat)
			state = Fighter.step(state, input({ up = true, jump = true, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SmashUp)
			T.expect(state.body.grounded)
		end)

		T.it("donne la dash attack en pleine course, le tilt en marchant", function()
			local state = run(standing(), input({ moveX = 1, run = true }), 30)
			T.expectEqual(state.name, "Run")
			state = Fighter.step(state, input({ moveX = 1, run = true, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.DashAttack, "course")

			state = run(standing(), input({ moveX = 1 }), 30)
			T.expectEqual(state.name, "Walk")
			state = Fighter.step(state, input({ moveX = 1, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.TiltForward, "marche")

			state = run(standing(), input({ moveX = 1, run = true }), 30)
			state = Fighter.step(state, input({ moveX = -1, run = true, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.DashAttack, "inversé au même tick : encore la course")
			T.expectEqual(state.body.facing, 1)

			state = run(standing(), input({ moveX = 1, run = true }), 30)
			state = Fighter.step(state, input({ moveX = 1, run = true, tapUp = true, attack = true }), NOVICE, STAGE)
			T.expectEqual(
				state.moveId,
				Slots.DashAttack,
				"aucun smash en pleine course, sauf par la préparation d'un saut"
			)
		end)

		T.it("dirige un coup aérien par le stick d'attaque, sans retourner le combattant", function()
			local state = run(standing(), input({ jump = true }), 6)
			T.expect(not state.body.grounded)
			local cases = {
				{ { tapX = -1, aim = true }, Slots.AirBack },
				{ { tapX = 1, aim = true }, Slots.AirForward },
				{ { tapUp = true, aim = true }, Slots.AirUp },
				{ { tapDown = true, aim = true }, Slots.AirDown },
			}
			for _, case in cases do
				local held = case[1]
				held.attackPressed = true
				held.jump = true
				local after = Fighter.step(state, input(held), NOVICE, STAGE)
				T.expectEqual(after.moveId, case[2])
				T.expectEqual(after.body.facing, 1, case[2] .. " : regard gardé")
			end
		end)

		T.it("choisit les coups au sol (fonction pure)", function()
			T.expectEqual(Moves.select(true, 1, false, false, 1, true), Slots.DashAttack)
			T.expectEqual(Moves.select(true, 1, false, false, 1, false), Slots.TiltForward)
			T.expectEqual(Moves.select(true, 0, false, false, 1, true), Slots.DashAttack, "direction lâchée")
			T.expectEqual(Moves.select(true, 1, true, false, 1, true), Slots.DashAttack)
			local tap = { kind = Moves.TapKinds.Side, sign = -1, aim = false }
			local slot, facing = Moves.select(true, 1, false, false, 1, false, tap)
			T.expectEqual(slot, Slots.SmashForward)
			T.expectEqual(facing, -1)
			T.expectEqual(
				Moves.select(false, 1, false, false, 1, false, tap),
				Slots.AirForward,
				"en l'air sans stick d'attaque, l'impulsion ne compte pas"
			)
		end)
	end)

	T.describe("Smash : validation du serveur", function()
		T.it("attend la fin d'un smash, et le laisse remplacer un Direct en préparation", function()
			local tolerance = CombatConfig.START_TOLERANCE_TICKS
			local total = Moves.duration(MOVES.SmashForward)
			local ok, reason = HitValidation.checkStart(MOVES, "GroundNeutral", "SmashForward", total - tolerance - 1)
			T.expect(not ok, "smash pas fini")
			T.expectEqual(reason, Reasons.TooEarly)
			T.expect(HitValidation.checkStart(MOVES, "GroundNeutral", "SmashForward", total - tolerance))

			T.expect(HitValidation.checkStart(MOVES, "SmashUp", "GroundNeutral", 2, false), "Direct changé en smash")
			ok = HitValidation.checkStart(MOVES, "SmashUp", "GroundNeutral", 2, true)
			T.expect(not ok, "pas un Direct qui a déjà touché")
			ok = HitValidation.checkStart(MOVES, "TiltUp", "GroundNeutral", 2, false)
			T.expect(not ok, "seulement vers un smash")
		end)

		T.it("est jouée dès son départ : annonce simple, frappe au premier tick actif, dégâts du kit", function()
			local newServer = Loader.new():require("tests/lib/CombatServer")(Loader)
			for _, id in { "Novice", "Chud" } do
				for _, case in TAPS do
					local slot = case[1]
					local server = newServer()
					local a, b = server.join("A", id, 0), server.join("B", "Novice", 2)
					local move = server.Characters[id].moves[slot]
					a.send("start", slot, 1)
					T.expectEqual(a.model.attributes.CombatMove, "1:" .. slot, id .. " : sans suffixe")
					-- Un message que le serveur ne connaît plus ne change rien
					a.send("charge", 60)
					T.expectEqual(a.model.attributes.CombatMove, "1:" .. slot)
					server.run(server.Moves.strikesFrom(move) - 1)
					a.send("hit", b.model, 1)
					T.expectEqual(b.launches, 1, id .. " " .. slot)
					T.expectEqual(server.percents.B, move.hit.damage, id .. " " .. slot)
				end
			end
		end)
	end)
end
