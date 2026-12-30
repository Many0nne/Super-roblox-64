-- Vérifie la dash attack et les smashes (issue #28) : phase de charge et son plafond, facteur de charge appliqué une
-- seule fois (aux dégâts), entrées (impulsion + attaque dans les deux ordres, course, touche de marche), et ce que le
-- serveur accepte d'une charge annoncée (Shared.Combat.HitValidation).
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Ejection = loader:require("src/shared/Combat/Ejection")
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
	local Phases = Moves.Phases
	local Reasons = HitValidation.Reasons
	local MAX = CombatConfig.SMASH_CHARGE_MAX_TICKS
	local SCALE = CombatConfig.SMASH_CHARGE_MAX_DAMAGE_SCALE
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

	-- Cette méthode permet de lancer un smash avant (impulsion de côté et attaque au même tick, attaque tenue)
	-- lorsqu'un test a besoin d'un smash en charge.
	local function smashStarted()
		return Fighter.step(standing(), input({ moveX = 1, run = true, tapX = 1, attack = true }), NOVICE, STAGE)
	end

	T.describe("Smash : phase de charge", function()
		T.it("place la charge avant la préparation et décale toute la suite", function()
			local move = MOVES.SmashForward
			local charge = 20
			for tick = 1, charge do
				T.expectEqual(Moves.phase(move, tick, charge), Phases.Charge, "tick " .. tick)
			end
			T.expectEqual(Moves.phase(move, charge + 1, charge), Phases.Startup)
			T.expectEqual(Moves.phase(move, charge + move.startup + 1, charge), Phases.Active)
			T.expectEqual(Moves.phase(move, charge + move.startup + move.active + 1, charge), Phases.Recovery)
			T.expectEqual(Moves.duration(move, charge), charge + Moves.duration(move))
			T.expectEqual(Moves.phase(move, Moves.duration(move, charge) + 1, charge), nil)
			T.expectEqual(Moves.phase(move, 0, charge), nil)
			local from, to = Moves.window(move, move.hitboxes[1], charge)
			local plainFrom, plainTo = Moves.window(move, move.hitboxes[1])
			T.expectEqual(from, plainFrom + charge)
			T.expectEqual(to, plainTo + charge)
			T.expectEqual(#Moves.activeHitboxes(move, plainFrom, charge), 0, "rien ne touche pendant la charge")
			T.expect(#Moves.activeHitboxes(move, from, charge) > 0, "la fenêtre décalée touche")
		end)

		T.it("multiplie les dégâts de 1 à 1,4 sur 60 ticks, plafonné, et rien d'autre", function()
			T.expectEqual(Moves.chargeScale(0), 1)
			T.expectNear(Moves.chargeScale(MAX / 2), 1 + (SCALE - 1) / 2, 1e-9)
			T.expectNear(Moves.chargeScale(MAX), SCALE, 1e-9)
			T.expectNear(Moves.chargeScale(MAX * 3), SCALE, 1e-9, "plafond")
			T.expectEqual(Moves.chargeScale(-10), 1)
			local hit = MOVES.SmashForward.hit
			T.expect(Moves.chargedHit(hit, 0) == hit, "sans charge, le coup tel quel")
			local charged = Moves.chargedHit(hit, MAX)
			T.expectNear(charged.damage, hit.damage * SCALE, 1e-9)
			for key, value in hit do
				if key ~= "damage" then
					T.expectEqual(charged[key], value, key .. " inchangé")
				end
			end
			T.expectEqual(hit.damage, 17, "le kit n'est pas modifié")
		end)

		T.it("n'applique le facteur qu'une fois : l'éjection découle des dégâts multipliés", function()
			local hit = MOVES.SmashForward.hit
			local charged = Moves.chargedHit(hit, MAX)
			-- Force recalculée à la main avec les seuls dégâts multipliés : 17 × 1,4 = 23,8 points, 73,8 % après le coup
			local expected = (73.8 * 0.1 + 73.8 * 23.8 * 0.05) * 1.4 + 18 + 30
			local force = Ejection.force(charged, Knockback.percentAfter(50, charged), 100)
			T.expectNear(force, expected, 1e-6)
			local plain = Ejection.force(hit, Knockback.percentAfter(50, hit), 100)
			T.expect(force > plain, "la charge éjecte plus fort")
			T.expect(force < plain * SCALE, "pas d'éjection × 1,4 en plus")
		end)

		T.it("fait sortir une cible bien plus tôt à charge pleine", function()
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
			-- Seuils de la règle choisie par l'utilisateur le 2026-12-30 (issue #112), sans charge et à charge pleine ; Grand balayage :
			-- valeurs de l'issue #144
			local REFERENCE = { SmashForward = { 27, 8 }, SmashUp = { 73, 41 }, SmashDown = { 52, 28 } }
			for slot, expected in REFERENCE do
				local hit = MOVES[slot].hit
				T.expectEqual(threshold(hit), expected[1], slot .. " sans charge")
				T.expectEqual(threshold(Moves.chargedHit(hit, MAX)), expected[2], slot .. " à charge pleine")
			end
		end)

		T.it("charge tant que l'attaque est tenue, sans rien toucher, puis part au relâchement", function()
			local state = smashStarted()
			T.expectEqual(state.moveId, Slots.SmashForward)
			T.expect(state.charging, "en charge")
			T.expectEqual(state.charge, 1)
			state = run(state, HOLD, 19)
			T.expectEqual(state.charge, 20)
			T.expectEqual(state.name, Fighter.States.Attack)
			T.expectEqual(Moves.phase(MOVES.SmashForward, state.moveTick, state.charge), Phases.Charge)
			T.expectEqual(#Fighter.activeShapes(state, NOVICE), 0, "aucune zone pendant la charge")
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expect(not state.charging, "relâché")
			T.expectEqual(state.charge, 20, "charge retenue")
			T.expectEqual(state.moveTick, 21, "premier tick de la préparation")
			T.expectEqual(Moves.phase(MOVES.SmashForward, state.moveTick, state.charge), Phases.Startup)
			state = run(state, NEUTRAL, Moves.duration(MOVES.SmashForward) - 2)
			T.expectEqual(state.moveId, Slots.SmashForward, "encore là au dernier tick")
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expectEqual(state.moveId, nil, "terminé après charge + durée")
		end)

		T.it("part tout seul à charge pleine, attaque toujours tenue", function()
			local state = run(smashStarted(), HOLD, MAX - 1)
			T.expectEqual(state.charge, MAX)
			T.expect(state.charging, "60 ticks de charge")
			state = Fighter.step(state, HOLD, NOVICE, STAGE)
			T.expect(not state.charging, "parti au plafond")
			T.expectEqual(state.charge, MAX, "pas une image de plus")
			state = run(state, HOLD, 200)
			T.expectEqual(state.moveId, nil, "le coup se termine même attaque tenue")
		end)

		T.it("sort aussitôt, sans charge, si l'attaque n'est plus tenue au départ", function()
			local state = Fighter.step(
				standing(),
				input({ moveX = 1, run = true, tapX = 1, attackPressed = true }),
				NOVICE,
				STAGE
			)
			T.expectEqual(state.moveId, Slots.SmashForward)
			T.expect(not state.charging)
			T.expectEqual(state.charge, 0)
			T.expectEqual(Moves.phase(MOVES.SmashForward, state.moveTick, state.charge), Phases.Startup)
		end)

		T.it("porte les dégâts de sa charge dans le coup détecté", function()
			local state = run(smashStarted(), HOLD, MAX)
			local move = MOVES.SmashForward
			state = run(state, NEUTRAL, move.startup)
			T.expectEqual(Moves.phase(move, state.moveTick, state.charge), Phases.Active)
			local strikes = Fighter.detectHits(state, NOVICE, {
				{ id = "cible", x = state.body.x + 3, y = 0, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes) },
			})
			T.expectEqual(#strikes, 1)
			T.expectNear(strikes[1].hit.damage, move.hit.damage * SCALE, 1e-9)
		end)

		T.it("abandonne la charge quand un coup est reçu", function()
			local state = run(smashStarted(), HOLD, 10)
			state = Fighter.applyHit(state, blow(10, 10, 20, 3))
			T.expectEqual(state.moveId, nil)
			T.expect(not state.charging)
			T.expectEqual(state.charge, 0)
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
			T.expect(state.charging, "l'attaque tenue charge le smash")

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

	T.describe("Smash : contrôle des données", function()
		T.it("exige que les smashes, et eux seuls, soient chargeables avec une pose de charge", function()
			local broken = table.clone(MOVES)
			local tilt = table.clone(MOVES.TiltForward)
			tilt.chargeable = true
			tilt.animation = nil
			tilt.pose = {}
			tilt.chargePose = {}
			broken.TiltForward = tilt
			local smash = table.clone(MOVES.SmashUp)
			smash.animation = nil
			smash.pose = {}
			broken.SmashUp = smash
			local plain = table.clone(MOVES.SmashDown)
			plain.chargeable = nil
			plain.animation = nil
			plain.pose = {}
			broken.SmashDown = plain
			local problems = table.concat(Moves.validate(broken), "\n")
			T.expect(string.find(problems, "TiltForward : chargeable", 1, true) ~= nil, problems)
			T.expect(string.find(problems, "SmashUp : pose de charge", 1, true) ~= nil, problems)
			T.expect(string.find(problems, "SmashDown : chargeable", 1, true) ~= nil, problems)
		end)
	end)

	T.describe("Smash : validation du serveur", function()
		T.it("retient la charge annoncée quand la durée mesurée la rend possible", function()
			local move = MOVES.SmashForward
			local ok, charge, reason = HitValidation.checkCharge(move, 40, 38, false)
			T.expect(ok)
			T.expectEqual(charge, 40)
			T.expectEqual(reason, nil)
			ok, charge = HitValidation.checkCharge(move, 0, 0, false)
			T.expect(ok, "smash non chargé")
			T.expectEqual(charge, 0)
		end)

		T.it("ramène une charge pleine annoncée aussitôt à ce que le serveur a mesuré", function()
			local ok, charge, reason = HitValidation.checkCharge(MOVES.SmashForward, MAX, 0, false)
			T.expect(ok)
			T.expectEqual(charge, CombatConfig.CHARGE_TOLERANCE_TICKS)
			T.expectEqual(reason, Reasons.ChargeReduced)
		end)

		T.it("plafonne une charge plus longue que le plafond", function()
			local _, charge = HitValidation.checkCharge(MOVES.SmashUp, 500, 500, false)
			T.expectEqual(charge, MAX)
			_, charge = HitValidation.checkCharge(MOVES.SmashUp, 1e9, 1e9, false)
			T.expectEqual(charge, MAX)
		end)

		T.it("refuse une charge invalide, en double, ou sur un coup non chargeable", function()
			for _, announced in { -1, "60", 0 / 0, true } do
				local ok, _, reason = HitValidation.checkCharge(MOVES.SmashDown, announced, 10, false)
				T.expect(not ok, tostring(announced))
				T.expectEqual(reason, Reasons.ChargeInvalid)
			end
			local ok, _, reason = HitValidation.checkCharge(MOVES.SmashDown, 10, 10, true)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.ChargeAlready)
			ok, _, reason = HitValidation.checkCharge(MOVES.TiltForward, 10, 10, false)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.NotChargeable)
			ok, _, reason = HitValidation.checkCharge(nil, 10, 10, false)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.NoMove)
		end)

		T.it("ne laisse toucher un smash qu'une fois sa charge annoncée, fenêtre décalée d'autant", function()
			local move = MOVES.SmashForward
			local hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes)
			local from = Moves.window(move, move.hitboxes[1])
			local tolerance = CombatConfig.WINDOW_TOLERANCE_TICKS
			local ok, reason = HitValidation.checkHit(move, 1, from, 1, 0, 0, 3, 0, hurtbox, nil)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.ChargePending)
			T.expect(HitValidation.checkHit(move, 1, from, 1, 0, 0, 3, 0, hurtbox, 0), "sans charge")
			T.expect(
				HitValidation.checkHit(move, 1, from + 40, 1, 0, 0, 3, 0, hurtbox, 40),
				"après 40 ticks de charge"
			)
			ok, reason = HitValidation.checkHit(move, 1, from + 40 - tolerance - 1, 1, 0, 0, 3, 0, hurtbox, 40)
			T.expect(not ok, "trop tôt pour une charge de 40")
			T.expectEqual(reason, Reasons.OutOfWindow)
		end)

		T.it("compte la charge dans l'enchaînement, et laisse un smash remplacer un Direct en préparation", function()
			local tolerance = CombatConfig.START_TOLERANCE_TICKS
			local total = Moves.duration(MOVES.SmashForward, MAX)
			local ok, reason =
				HitValidation.checkStart(MOVES, "GroundNeutral", "SmashForward", total - tolerance - 1, MAX)
			T.expect(not ok, "smash chargé pas fini")
			T.expectEqual(reason, Reasons.TooEarly)
			T.expect(HitValidation.checkStart(MOVES, "GroundNeutral", "SmashForward", total - tolerance, MAX))

			T.expect(
				HitValidation.checkStart(MOVES, "SmashUp", "GroundNeutral", 2, nil, false),
				"Direct changé en smash"
			)
			ok = HitValidation.checkStart(MOVES, "SmashUp", "GroundNeutral", 2, nil, true)
			T.expect(not ok, "pas un Direct qui a déjà touché")
			ok = HitValidation.checkStart(MOVES, "TiltUp", "GroundNeutral", 2, nil, false)
			T.expect(not ok, "seulement vers un smash")
		end)
	end)

	T.describe("Smash : charge retirée par son seul réglage", function()
		T.it("garde des kits valides, des durées et des dégâts de base, touche tenue ou non", function()
			local bare = Loader.new()
			bare:require("src/shared/CombatConfig").SMASH_CHARGE_MAX_TICKS = 0
			local BareMoves, BareFighter =
				bare:require("src/shared/Combat/Moves"), bare:require("src/shared/Combat/Fighter")
			T.expectEqual(BareMoves.chargeScale(0), 1)
			for id, character in bare:require("src/shared/Characters") do
				T.expectEqual(table.concat(BareMoves.validate(character.moves), " ; "), "", id)
				for slot, tap in
					{
						SmashForward = { tapX = 1, moveX = 1 },
						SmashUp = { tapUp = true },
						SmashDown = { tapDown = true },
					}
				do
					local move = character.moves[slot]
					local state = BareFighter.newState(0, 0, 1, character, STAGE)
					state = BareFighter.step(state, { moveX = 0 }, character, STAGE)
					local held = { moveX = 0, run = false, jump = false, down = false, attack = true }
					local press = table.clone(held)
					press.attackPressed = true
					for key, value in tap do
						press[key] = value
					end
					state = BareFighter.step(state, press, character, STAGE)
					local ticks, damage = 1, nil
					while state.moveId == slot do
						T.expect(not state.charging and state.charge == 0, slot .. " : aucune charge")
						local box = character.hurtboxes.Standing
						local target = {
							id = "B",
							x = 2,
							y = 0,
							hurtbox = { left = -box.back, right = box.front, height = box.height },
						}
						for _, strike in BareFighter.detectHits(state, character, { target }) do
							damage = damage or strike.hit.damage
						end
						state = BareFighter.step(state, held, character, STAGE)
						ticks += 1
					end
					T.expectEqual(ticks, BareMoves.duration(move), id .. " " .. slot)
					T.expectEqual(damage, move.hit.damage, id .. " " .. slot)
				end
			end
		end)

		T.it("est jouée telle quelle par le serveur", function()
			local server = Loader.new():require("tests/lib/CombatServer")(Loader)()
			server.CombatConfig.SMASH_CHARGE_MAX_TICKS = 0
			local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", 4)
			a.send("start", "SmashForward", 1)
			a.send("charge", 60)
			server.run(server.Characters.Novice.moves.SmashForward.startup)
			a.send("hit", b.model, 1)
			T.expectEqual(server.percents.B, 17)
		end)
	end)
end
