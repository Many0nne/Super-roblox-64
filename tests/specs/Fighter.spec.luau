-- Vérifie la machine à états du combattant (Shared.Combat.Fighter) avec le premier personnage, sur le stage de
-- test : déplacement inchangé sans attaque, coups au sol et en l'air, atterrissage pendant un coup, arrêt sur
-- image, étourdissement, vol d'éjection, rebond, sortie des limites et vie perdue.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local Match = loader:require("src/shared/Combat/Match")
	local Movement = loader:require("src/shared/Movement")
	local Moves = loader:require("src/shared/Combat/Moves")
	local StageGeometry = loader:require("src/shared/StageGeometry")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local STATS = NOVICE.movement
	local MOVES = NOVICE.moves
	local STAGE = Stages.Main
	local LOW, EDGE = STAGE.platforms[2].rect, STAGE.platforms[1].rect.right
	local LOW_X = (LOW.left + LOW.right) / 2
	local States = Fighter.States
	local Slots = Moves.Slots
	local TUNING = CombatConfig.TUNING
	local DT = 1 / 60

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
	local ATTACK = input({ attack = true })
	local RIGHT = input({ moveX = 1, run = true })
	local LEFT = input({ moveX = -1, run = true })
	local JUMP = input({ jump = true })

	-- Cette méthode permet d'avancer un combattant de plusieurs ticks avec les mêmes entrées lorsqu'un test rejoue
	-- un scénario ; `onTick` reçoit l'état avant et après chaque tick.
	local function run(state, held, ticks: number, onTick: ((any, any, number) -> ())?)
		for index = 1, ticks do
			local before = state
			state = Fighter.step(state, held, NOVICE, STAGE)
			if onTick then
				onTick(before, state, index)
			end
		end
		return state
	end

	-- Cette méthode permet d'avancer un combattant jusqu'à ce qu'une condition soit vraie lorsqu'un test attend un
	-- événement ; retourne l'état et le nombre de ticks, et échoue après `limit` ticks.
	local function runUntil(state, held, condition: (any) -> boolean, limit: number?)
		local max = limit or 900
		for index = 1, max do
			state = Fighter.step(state, held, NOVICE, STAGE)
			if condition(state) then
				return state, index
			end
		end
		error("condition jamais atteinte en " .. max .. " ticks", 2)
	end

	-- Cette méthode permet de créer un combattant au repos, touches relâchées, lorsqu'un test démarre un scénario.
	local function standing(x: number, y: number, facing: number?)
		return run(Fighter.newState(x, y, facing or 1, NOVICE, STAGE), NEUTRAL, 1)
	end

	-- Cette méthode permet de mettre un combattant en l'air, touche de saut tenue, lorsqu'un test a besoin d'un
	-- coup aérien : il vient de décoller pour un saut haut.
	local function airborne(x: number)
		return runUntil(standing(x, 0), JUMP, function(s)
			return not s.body.grounded
		end)
	end

	-- Cette méthode permet de placer un combattant à un tick précis d'un coup, sans le dérouler, lorsqu'un test
	-- ne s'intéresse qu'à ses zones.
	local function midMove(x: number, y: number, facing: number, slot: string, tick: number)
		local state = Fighter.newState(x, y, facing, NOVICE, STAGE)
		state.moveId = slot
		state.moveTick = tick
		return state
	end

	-- Cette méthode permet de décrire une cible aux pieds posés en (x, y), tournée vers l'origine, lorsqu'un test cherche si un coup touche.
	local function target(id: string, x: number, y: number)
		return { id = id, x = x, y = y, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes, nil, if x > 0 then -1 else 1) }
	end

	T.describe("Fighter : déplacement", function()
		T.it("se déplace exactement comme la simulation du mouvement tant qu'il n'attaque pas", function()
			local script = {
				{ RIGHT, 40 },
				{ NEUTRAL, 10 },
				{ LEFT, 25 },
				{ input({ moveX = -1, run = true, jump = true }), 20 },
				{ input({ moveX = 1, run = true }), 30 },
				{ input({ jump = true }), 12 },
				{ input({ down = true }), 20 },
				{ NEUTRAL, 60 },
				{ input({ moveX = 0.5 }), 30 },
			}
			local fighter = Fighter.newState(LOW_X, LOW.top, 1, NOVICE, STAGE)
			local body = Movement.newState(LOW_X, LOW.top, 1, STATS, STAGE)
			for _, entry in script do
				for _ = 1, entry[2] do
					fighter = Fighter.step(fighter, entry[1], NOVICE, STAGE)
					body = Movement.step(body, entry[1], STATS, STAGE)
					for _, key in { "x", "y", "vx", "vy", "facing", "grounded", "name", "airJumpsLeft" } do
						T.expectEqual(fighter.body[key], body[key], key)
					end
					T.expectEqual(fighter.name, body.name, "état nommé")
				end
			end
		end)

		T.it("n'attaque pas à l'apparition si la touche est déjà tenue", function()
			local state = run(Fighter.newState(0, 0, 1, NOVICE, STAGE), ATTACK, 10)
			T.expectEqual(state.moveId, nil)
			T.expectEqual(state.name, States.Idle)
		end)
	end)

	T.describe("Fighter : coups au sol", function()
		T.it("porte le coup neutre pendant toute sa durée, puis rend la main", function()
			local move = MOVES.GroundNeutral
			local total = Moves.duration(move)
			local state = Fighter.step(standing(0, 0), ATTACK, NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.GroundNeutral)
			T.expectEqual(state.moveTick, 1)
			T.expectEqual(state.moveSeq, 1)
			T.expectEqual(state.name, States.Attack)
			for tick = 2, total do
				T.expectEqual(state.moveTick, tick - 1)
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				T.expectEqual(state.name, States.Attack, "tick " .. tick)
				T.expectEqual(state.ticksInState, tick - 1)
			end
			T.expectEqual(state.moveId, nil, "coup terminé au dernier tick")
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expectEqual(state.name, States.Idle, "l'état « coup » dure exactement la durée du coup")
		end)

		T.it("ne se déplace ni ne saute pendant un coup au sol", function()
			local state = Fighter.step(standing(0, 0), ATTACK, NOVICE, STAGE)
			local held = input({ moveX = 1, run = true, jump = true })
			state = run(state, held, Moves.duration(MOVES.GroundNeutral) - 1, function(_, after)
				T.expectEqual(after.body.x, 0, "immobile")
				T.expect(after.body.grounded, "au sol")
				T.expectEqual(after.body.facing, 1)
			end)
			-- Saut tenu depuis le coup : pas un nouvel appui, il ne part pas à la fin
			state = run(state, held, 5)
			T.expect(state.body.grounded, "le saut tenu pendant le coup ne part pas ensuite")
			T.expect(state.body.x > 0, "la direction, elle, fait repartir")
		end)

		T.it(
			"suit la piste de la référence pendant une attaque en course : 11,7 studs, 15,1 pour le Chud, arrêté à la fin (#125, #144)",
			function()
				-- Avance avant la frappe, puis en tout
				for id, expected in { Novice = { 4.45, 11.73 }, Chud = { 1.69, 15.12 } } do
					local character = Characters[id]
					local move = character.moves.DashAttack
					-- En pleine course vers la droite, vers la gauche, et dès le départ de course : l'allure d'avant ne compte pas
					for _, case in { { 1, 30 }, { -1, 30 }, { 1, 6 } } do
						local side = case[1]
						local held = input({ moveX = side, run = true })
						local state = Fighter.newState(-20 * side, 0, side, character, STAGE)
						state = Fighter.step(state, NEUTRAL, character, STAGE)
						for _ = 1, case[2] do
							state = Fighter.step(state, held, character, STAGE)
						end
						local startX = state.body.x
						state =
							Fighter.step(state, input({ moveX = side, run = true, attack = true }), character, STAGE)
						T.expectEqual(state.moveId, Slots.DashAttack, "en course, c'est la dash attack")
						local before
						for tick = 1, Moves.duration(move) - 1 do
							if tick == move.startup then
								before = (state.body.x - startX) * side
							end
							state = Fighter.step(state, NEUTRAL, character, STAGE)
						end
						T.expectNear(state.body.vx, 0, 1e-6, "arrêté à la fin du coup")
						T.expectNear(before, expected[1], 0.01, "avance avant la frappe")
						T.expectNear((state.body.x - startX) * side, expected[2], 0.01, "avance en tout")
					end
				end
			end
		)

		T.it("reste sur place pendant le Montant et le Balayage, des deux personnages (#144)", function()
			for _, case in { { "TiltUp", { up = true, jump = true } }, { "TiltDown", { down = true } } } :: { any } do
				for _, character in { NOVICE, Characters.Chud } do
					local side = 1
					local state = Fighter.newState(0, 0, side, character, STAGE)
					state = Fighter.step(state, NEUTRAL, character, STAGE)
					local keys = table.clone(case[2])
					keys.attack = true
					state = Fighter.step(state, input(keys), character, STAGE)
					T.expectEqual(state.moveId, case[1])
					while state.moveId do
						T.expectNear(state.body.x, 0, 1e-6, case[1] .. " : ne bouge pas")
						state = Fighter.step(state, NEUTRAL, character, STAGE)
					end
				end
			end
		end)

		T.it("freine sur l'élan d'avant pendant un coup dont la piste n'avance pas", function()
			local state = standing(0, 0)
			state.body.vx = 20
			state = Fighter.step(state, input({ attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.GroundNeutral)
			state = run(state, NEUTRAL, Moves.duration(MOVES.GroundNeutral) - 2)
			T.expect(state.body.vx < 20 and state.body.x > 0.5, string.format("glisse de %.2f studs", state.body.x))
		end)

		T.it("glisse sur son élan, et pas plus, pendant un coup lancé en marchant (#144, #156)", function()
			-- Voulu : c'est le freinage de l'original. 20 studs/s donnent 0,64 stud, quel que soit le coup ou le personnage
			for _, case in
				{
					{ Slots.GroundNeutral, {} },
					{ Slots.TiltForward, { moveX = 1 } },
					{ Slots.TiltUp, { up = true, jump = true } },
					{ Slots.TiltDown, { down = true } },
				} :: { any }
			do
				for _, character in { NOVICE, Characters.Chud } do
					local state = Fighter.newState(0, 0, 1, character, STAGE)
					state = Fighter.step(state, NEUTRAL, character, STAGE)
					state.body.vx = 20
					local keys = table.clone(case[2])
					keys.attack = true
					state = Fighter.step(state, input(keys), character, STAGE)
					T.expectEqual(state.moveId, case[1])
					while state.moveId do
						state = Fighter.step(state, NEUTRAL, character, STAGE)
					end
					T.expectNear(state.body.x, 0.635, 0.02, case[1] .. " : glisse")
					T.expectNear(state.body.vx, 0, 1e-6, case[1] .. " : arrêté à la fin")
				end
			end
		end)

		T.it("choisit le coup au sol d'après les directions tenues", function()
			local cases = {
				{ input({ attack = true }), Slots.GroundNeutral, 1 },
				{ input({ attack = true, moveX = 1, run = true }), Slots.TiltForward, 1 },
				{ input({ attack = true, moveX = -1, run = true }), Slots.TiltForward, -1 },
				{ input({ attack = true, up = true, jump = true }), Slots.TiltUp, 1 },
				{ input({ attack = true, down = true }), Slots.TiltDown, 1 },
			}
			for _, case in cases do
				local state = Fighter.step(standing(0, 0), case[1], NOVICE, STAGE)
				T.expectEqual(state.moveId, case[2])
				T.expectEqual(state.body.facing, case[3], case[2] .. " : regard")
				T.expect(state.body.grounded, case[2] .. " : reste au sol")
			end
		end)

		T.it("annule la préparation du saut pour le coup haut, haut tenu", function()
			local up = input({ up = true, jump = true })
			local state = Fighter.step(standing(0, 0), up, NOVICE, STAGE)
			T.expectEqual(state.name, States.JumpSquat)
			state = Fighter.step(state, input({ up = true, jump = true, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.TiltUp)
			state = run(state, up, Moves.duration(MOVES.TiltUp) - 1, function(_, after)
				T.expect(after.body.grounded, "le saut est annulé")
			end)
			T.expectEqual(state.moveId, nil)
		end)

		T.it("attend le décollage quand l'attaque est pressée pendant la préparation d'un saut sans haut", function()
			local state = Fighter.step(standing(0, 0), JUMP, NOVICE, STAGE)
			state = Fighter.step(state, input({ jump = true, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, nil, "pas de coup au sol")
			state = runUntil(state, JUMP, function(s)
				return s.moveId ~= nil
			end, CombatConfig.ATTACK_BUFFER_TICKS)
			T.expectEqual(state.moveId, Slots.AirNeutral)
			T.expect(not state.body.grounded, "le coup part en l'air")
		end)

		T.it("sert un appui fait en fin de récupération dès que le coup se termine", function()
			local total = Moves.duration(MOVES.GroundNeutral)
			local state = Fighter.step(standing(0, 0), ATTACK, NOVICE, STAGE)
			state = run(state, NEUTRAL, total - 4)
			state = Fighter.step(state, ATTACK, NOVICE, STAGE)
			T.expectEqual(state.moveSeq, 1, "le premier coup n'est pas fini")
			state = run(state, NEUTRAL, 2)
			T.expectEqual(state.moveId, nil, "premier coup terminé")
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.GroundNeutral)
			T.expectEqual(state.moveSeq, 2)
			T.expectEqual(state.moveTick, 1)
		end)

		T.it("oublie un appui trop ancien", function()
			local state = Fighter.step(standing(0, 0), ATTACK, NOVICE, STAGE)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			state = Fighter.step(state, ATTACK, NOVICE, STAGE)
			state = run(state, NEUTRAL, Moves.duration(MOVES.GroundNeutral) + 5)
			T.expectEqual(state.moveSeq, 1)
		end)

		T.it("abandonne un coup au sol quand l'élan emporte hors du bord", function()
			local state = runUntil(standing(EDGE - 10, 0), RIGHT, function(s)
				return s.body.x >= EDGE - 0.6
			end)
			state = Fighter.step(state, input({ moveX = 1, run = true, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.DashAttack)
			state = runUntil(state, NEUTRAL, function(s)
				return not s.body.grounded
			end, 40)
			T.expectEqual(state.moveId, nil)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expectEqual(state.name, States.Fall)
		end)
	end)

	T.describe("Fighter : coups aériens", function()
		T.it("garde son élan et son regard pendant un coup aérien", function()
			local state = run(standing(-20, 0), RIGHT, 30)
			state = runUntil(state, input({ moveX = 1, run = true, jump = true }), function(s)
				return not s.body.grounded
			end)
			local speed = state.body.vx
			T.expect(speed > 0, "le saut part dans la direction tenue")
			state = Fighter.step(state, input({ jump = true, attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.AirNeutral)
			T.expectEqual(state.name, States.AirAttack)
			local x = state.body.x
			state = run(state, input({ moveX = -1, run = true, jump = true }), 10, function(_, after)
				T.expect(after.body.x > x, "avance encore")
				x = after.body.x
				T.expectEqual(after.body.facing, 1, "ne se retourne pas pendant le coup")
				T.expectEqual(after.body.airJumpsLeft, STATS.airJumps, "pas de saut en l'air pendant le coup")
			end)
			T.expect(state.body.vx > 0 and state.body.vx < speed, "dérive : l'élan se réduit sans s'annuler")
		end)

		T.it("choisit le coup aérien d'après les directions tenues", function()
			local cases = {
				{ input({ attack = true, jump = true }), Slots.AirNeutral },
				{ input({ attack = true, jump = true, moveX = 1, run = true }), Slots.AirForward },
				{ input({ attack = true, jump = true, up = true }), Slots.AirUp },
				{ input({ attack = true, jump = true, down = true }), Slots.AirDown },
			}
			for _, case in cases do
				local state = Fighter.step(airborne(0), case[1], NOVICE, STAGE)
				T.expectEqual(state.moveId, case[2])
				T.expectEqual(state.body.facing, 1)
			end
		end)

		T.it("donne le coup arrière sur une direction pressée dans le dos", function()
			-- Au même tick que l'attaque
			local state = Fighter.step(airborne(0), input({ attack = true, jump = true, moveX = -1 }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.AirBack)
			T.expectEqual(state.body.facing, 1)
			-- Tenue depuis plus ou moins longtemps : toujours le coup arrière, regard gardé
			for _, held in { 1, 3, 9, 20, 40 } do
				state = run(airborne(0), input({ jump = true, moveX = -1 }), held)
				T.expectEqual(state.body.facing, 1, "ne se retourne pas en l'air")
				state = Fighter.step(state, input({ attack = true, jump = true, moveX = -1 }), NOVICE, STAGE)
				T.expectEqual(state.moveId, Slots.AirBack, "direction tenue " .. held .. " ticks")
				T.expectEqual(state.body.facing, 1)
			end
		end)

		T.it("donne le coup arrière en sautant en arrière, dans les deux ordres d'appui", function()
			local back = input({ moveX = -1, run = true })
			local backJump = input({ moveX = -1, run = true, jump = true })
			for _, first in { back, JUMP } do
				local state = runUntil(run(standing(0, 0), first, 2), backJump, function(s)
					return not s.body.grounded
				end)
				T.expectEqual(state.body.facing, 1)
				T.expect(state.body.vx < 0, "il recule")
				state = run(state, backJump, 5)
				state = Fighter.step(state, input({ attack = true, moveX = -1, jump = true }), NOVICE, STAGE)
				T.expectEqual(state.moveId, Slots.AirBack)
			end
		end)

		T.it("garde le regard en chute impuissante, en esquive aérienne et une fois le contrôle repris", function()
			local falling = airborne(0)
			falling.helpless = true
			local dodging = Fighter.step(airborne(0), input({ shield = true, moveX = -1 }), NOVICE, STAGE)
			T.expectEqual(dodging.name, States.AirDodge)
			local launched = Fighter.applyHit(airborne(0), blow(5, 60, 10))
			T.expectEqual(launched.body.facing, -1, "frappé, il s'est tourné vers l'attaquant")
			for label, start in { impuissante = falling, esquive = dodging, ["éjection"] = launched } do
				local state = start
				local facing, held = state.body.facing, if state.body.facing > 0 then LEFT else RIGHT
				for _ = 1, 60 do
					state = Fighter.step(state, held, NOVICE, STAGE)
					if state.body.grounded then
						break
					end
					T.expectEqual(state.body.facing, facing, label)
				end
			end
		end)

		T.it("se tourne avec un spécial neutre lancé vers l'arrière, puis garde ce regard", function()
			local state = Fighter.step(airborne(0), input({ special = true, moveX = -1, jump = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SpecialNeutral)
			T.expectEqual(state.body.facing, -1, "le spécial part vers la direction tenue")
			state = run(state, RIGHT, 20)
			T.expectEqual(state.body.facing, -1)
		end)

		T.it("interrompt le coup à l'atterrissage, avec sa récupération au sol", function()
			local move = MOVES.AirDown
			local state = runUntil(airborne(0), NEUTRAL, function(s)
				return s.body.vy < 0 and s.body.y < 4
			end)
			state = Fighter.step(state, input({ attack = true, down = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.AirDown)
			-- Déjà à la frappe quand il touche le sol (les autres moments : AerialLanding.spec)
			state.moveTick = move.startup
			state.body.y = 0.1
			state = runUntil(state, NEUTRAL, function(s)
				return s.body.grounded
			end, move.active)
			T.expectEqual(state.moveId, nil, "coup interrompu")
			T.expectEqual(state.landingLag, move.landingLag)
			local lagTicks = 0
			state = runUntil(state, RIGHT, function(s)
				if s.name == States.AttackLand then
					lagTicks += 1
					T.expectEqual(s.body.vx, 0, "sans contrôle pendant la récupération")
				end
				return s.name ~= States.AttackLand
			end, move.landingLag + 1)
			T.expectEqual(lagTicks, move.landingLag)
			T.expect(state.body.vx > 0, "contrôle rendu")
		end)

		T.it("termine un coup aérien en l'air sans récupération au sol", function()
			local state = Fighter.step(airborne(0), input({ attack = true, jump = true }), NOVICE, STAGE)
			state = run(state, JUMP, Moves.duration(MOVES.AirNeutral) - 1)
			T.expectEqual(state.moveId, nil)
			T.expect(not state.body.grounded, "encore en l'air")
			T.expectEqual(state.landingLag, 0)
		end)

		T.it("donne le coup bas sans chute rapide, même lancé au sommet d'un saut court", function()
			local move = MOVES.AirDown
			local victim = target("dessous", 0.3, 0)
			local apex = runUntil(airborne(0), NEUTRAL, function(s)
				return s.body.vy <= 0
			end)
			local state = Fighter.step(apex, input({ attack = true, down = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.AirDown)
			local touched = false
			state = run(state, input({ down = true }), move.startup + move.active - 1, function(_, after)
				T.expect(not after.body.fastFalling, "pas de chute rapide pendant le coup")
				T.expect(after.body.vy >= -STATS.maxFallSpeed - 1e-6, "chute ordinaire")
				touched = touched or #Fighter.detectHits(after, NOVICE, { victim }) > 0
			end)
			T.expect(touched, "le coup touche une cible debout sous lui")
			-- Il martèle plus longtemps que ne dure la descente d'un saut court : le sol l'arrête pendant qu'il frappe
			T.expect(state.body.grounded and state.landingLag > 0, "posé pendant la fenêtre")
			-- Bas relâché : il redevient une touche de chute rapide
			T.expect(state.downLock, "bas tenu depuis le coup")
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expect(not state.downLock, "bas relâché")
		end)

		T.it(
			"garde la chute rapide déjà lancée, et n'en laisse lancer aucune pendant une attaque aérienne",
			function()
				local apex = runUntil(airborne(0), NEUTRAL, function(s)
					return s.body.vy <= 0
				end)
				local falling = Fighter.step(apex, input({ down = true }), NOVICE, STAGE)
				T.expect(falling.body.fastFalling, "bas en l'air : chute rapide")
				for _, slot in { Slots.AirDown, Slots.AirNeutral } do
					local held = input({ attack = true, down = slot == Slots.AirDown })
					local state = Fighter.step(falling, held, NOVICE, STAGE)
					T.expectEqual(state.moveId, slot)
					T.expect(state.body.fastFalling, "elle continue")
					T.expectNear(state.body.vy, -STATS.fastFallSpeed)
				end
				-- Bas pressé en montée : il l'aurait lancée au sommet, l'attaque l'en empêche
				local rising = Fighter.step(airborne(20), input({ down = true }), NOVICE, STAGE)
				T.expect(rising.body.vy > 0, "encore en montée")
				local state = Fighter.step(rising, input({ attack = true, down = true }), NOVICE, STAGE)
				state = run(state, input({ down = true }), 20)
				T.expect(state.moveId ~= nil and not state.body.fastFalling, "pas de chute rapide au sommet")
			end
		)

		T.it("lance la chute rapide après l'attaque si bas est pressé sur ses derniers ticks, pas avant", function()
			local duration = Moves.duration(MOVES.AirBack)
			for _, case in { { 10, false }, { duration - 3, false }, { duration - 2, true }, { duration, true } } do
				local state = airborne(0)
				state.body.y += 40
				state.moveId = Slots.AirBack
				for tick = 1, duration + 2 do
					state = Fighter.step(state, input({ down = tick >= case[1] }), NOVICE, STAGE)
					T.expect(tick > duration or not state.body.fastFalling, "jamais pendant l'attaque")
				end
				T.expectEqual(state.moveId, nil)
				T.expectEqual(state.body.fastFalling, case[2], "bas pressé au tick " .. case[1])
			end
		end)
	end)

	T.describe("Fighter : coups portés", function()
		T.it("ne touche que pendant la fenêtre active du coup", function()
			local move = MOVES.GroundNeutral
			local victim = target("cible", 2.5, 0)
			local state = Fighter.step(standing(0, 0), ATTACK, NOVICE, STAGE)
			for tick = 1, Moves.duration(move) - 1 do
				local strikes = Fighter.detectHits(state, NOVICE, { victim })
				local active = Moves.phase(move, tick) == Moves.Phases.Active
				T.expectEqual(#strikes, if active then 1 else 0, "tick " .. tick)
				if active then
					T.expectEqual(strikes[1].id, "cible")
					T.expectEqual(strikes[1].hit, move.hit)
				end
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			T.expectEqual(#Fighter.detectHits(state, NOVICE, { victim }), 0, "coup terminé")
		end)

		T.it("touche du côté du regard seulement", function()
			local tick = MOVES.TiltForward.startup + 1
			local right = midMove(0, 0, 1, Slots.TiltForward, tick)
			local left = midMove(0, 0, -1, Slots.TiltForward, tick)
			T.expectEqual(#Fighter.detectHits(right, NOVICE, { target("devant", 4, 0) }), 1)
			T.expectEqual(#Fighter.detectHits(right, NOVICE, { target("derrière", -4, 0) }), 0)
			T.expectEqual(#Fighter.detectHits(left, NOVICE, { target("derrière", -4, 0) }), 1)
		end)

		T.it("chaque coup du kit touche là où son rôle l'annonce", function()
			local cases = {
				{ Slots.GroundNeutral, 0, target("à distance", 6.8, 0) },
				-- Collée à lui, la jambe la touche en passant ; puis elle va la chercher loin
				{ Slots.TiltForward, 0, target("collée", 0, 0) },
				{ Slots.TiltForward, 0, target("loin", 5.6, 0), 9 },
				{ Slots.TiltUp, 0, target("devant", 5.5, 0) },
				{ Slots.TiltUp, 0, target("au-dessus", 0.5, 8), 7 },
				{ Slots.TiltUp, 0, target("dans son dos", -2.8, 0), 12 },
				{ Slots.TiltDown, 0, target("loin au ras du sol", 5, 0), 10 },
				{ Slots.DashAttack, 0, target("sous lui", 0, 0) },
				{ Slots.LedgeAttack, 0, target("devant", 4, 0) },
				{ Slots.LedgeAttack, 0, target("au-dessus", 2, 6), 7 },
				{ Slots.AirNeutral, 10, target("derrière", -2.5, 9) },
				{ Slots.AirNeutral, 10, target("devant", 2.5, 9) },
				{ Slots.AirForward, 10, target("devant", 4, 10) },
				-- Les genoux devant lui, puis les pieds loin derrière
				{ Slots.AirBack, 10, target("au contact, devant", 3, 10) },
				{ Slots.AirBack, 10, target("derrière", -6, 10), 12 },
				-- Devant lui, au-dessus, puis derrière
				{ Slots.AirUp, 10, target("devant", 5, 10) },
				{ Slots.AirUp, 10, target("au-dessus", 1, 17.5), 7 },
				{ Slots.AirUp, 10, target("derrière", -3.5, 14), 11 },
				{ Slots.AirDown, 10, target("dessous", 0, 4.2) },
				{ Slots.AirDown, 10, target("devant, plus bas", 5.6, 6), 13 },
			}
			for _, case in cases do
				local slot, y, victim = case[1], case[2], case[3]
				local state = midMove(0, y, 1, slot, case[4] or MOVES[slot].startup + 1)
				T.expectEqual(#Fighter.detectHits(state, NOVICE, { victim }), 1, slot .. " sur une cible " .. victim.id)
			end
			-- Et pas ailleurs : le coup haut ne touche pas devant au ras du sol, le balayage ne touche pas en l'air
			local up = midMove(0, 0, 1, Slots.TiltUp, MOVES.TiltUp.startup + MOVES.TiltUp.active)
			T.expectEqual(#Fighter.detectHits(up, NOVICE, { target("devant", 4, 0) }), 0)
			local sweep = midMove(0, 0, 1, Slots.TiltDown, MOVES.TiltDown.startup + 1)
			T.expectEqual(#Fighter.detectHits(sweep, NOVICE, { target("en l'air", 2, 2.7) }), 0)
		end)

		T.it("les coups aériens horizontaux atteignent une cible debout pendant le bas d'un saut", function()
			-- Hauteurs des pieds pendant un saut court : appui d'un tick, puis touche relâchée
			-- `most` : pieds au plus haut pour que le tick donné touche encore, comme dans la référence
			local heights = {}
			local state = Fighter.step(standing(0, 0), JUMP, NOVICE, STAGE)
			for _ = 1, 120 do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				if not state.body.grounded then
					-- Plus haut, les pieds passent la tête de la cible
					if state.body.y <= NOVICE.hurtboxes.Standing.height + 0.3 then
						table.insert(heights, state.body.y)
					end
				elseif #heights > 0 then
					break
				end
			end
			T.expect(#heights > 10, "saut court simulé")
			local cases = {
				{ Slots.AirNeutral, target("devant", 2, 0), 3, 4.3 },
				{ Slots.AirNeutral, target("derrière", -2, 0), 36, 4.5 },
				{ Slots.AirForward, target("devant", 5, 0), 12, 3.8 },
				{ Slots.AirForward, target("devant", 4, 0), 15, 4.5 },
				{ Slots.AirBack, target("derrière", -4, 0), 12, 3.6 },
			}
			for _, case in cases do
				local slot, victim, most = case[1], case[2], case[4]
				for _, height in heights do
					if height > most then
						continue
					end
					local attacker = midMove(0, height, 1, slot, case[3])
					T.expectEqual(
						#Fighter.detectHits(attacker, NOVICE, { victim }),
						1,
						string.format("%s, pieds à %.2f studs", slot, height)
					)
				end
			end
		end)

		T.it("ne touche qu'une fois chaque cible par coup, et fige l'attaquant à l'impact", function()
			local move = MOVES.AirNeutral
			local first, second = target("un", 2, 9), target("deux", -2, 9)
			local state = midMove(0, 10, 1, Slots.AirNeutral, move.startup + 1)
			local strikes = Fighter.detectHits(state, NOVICE, { first })
			T.expectEqual(#strikes, 1)
			local hitlag = Knockback.hitlag(strikes[1].hit.damage, TUNING)
			state = Fighter.registerHit(state, "un", hitlag)
			T.expectEqual(#Fighter.detectHits(state, NOVICE, { first }), 0, "déjà touchée")
			T.expectEqual(#Fighter.detectHits(state, NOVICE, { first, second }), 1, "une autre cible reste touchable")

			local frozen = state
			state = run(state, NEUTRAL, hitlag, function(_, after)
				T.expectEqual(after.moveTick, frozen.moveTick, "le coup n'avance pas")
				T.expectEqual(after.body.y, frozen.body.y, "le corps ne bouge pas")
			end)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expectEqual(state.moveTick, frozen.moveTick + 1, "le coup reprend après l'arrêt sur image")
			T.expect(state.body.y ~= frozen.body.y, "le corps repart")
			T.expectEqual(#Fighter.detectHits(state, NOVICE, { first }), 0, "toujours une seule fois")
		end)

		T.it("oublie les cibles touchées au coup suivant", function()
			local state = Fighter.step(standing(0, 0), ATTACK, NOVICE, STAGE)
			state = Fighter.registerHit(state, "cible", 0)
			state = run(state, NEUTRAL, Moves.duration(MOVES.GroundNeutral))
			state = Fighter.step(state, ATTACK, NOVICE, STAGE)
			T.expectEqual(state.moveSeq, 2)
			T.expectEqual(state.struck.cible, nil)
		end)
	end)

	T.describe("Fighter : éjection", function()
		local LAUNCH = blow(30, 40, 20, 4)

		T.it("fige la cible le temps de l'arrêt sur image, puis l'éjecte", function()
			local state = Fighter.applyHit(standing(0, 0), LAUNCH)
			T.expectEqual(state.name, States.Tumble)
			state = run(state, NEUTRAL, LAUNCH.hitlag - 1, function(_, after)
				T.expectEqual(after.body.x, 0)
				T.expectEqual(after.body.y, 0)
				T.expect(after.body.grounded, "encore au sol pendant l'arrêt sur image")
				T.expectEqual(after.name, States.Tumble)
			end)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expect(not state.body.grounded, "éjectée à la fin de l'arrêt sur image")
			T.expectNear(state.body.pushX, LAUNCH.vx, 1e-9)
			T.expectNear(state.body.pushY, LAUNCH.vy, 1e-9)
			T.expect(state.body.vx == 0 and state.body.vy == 0, "son élan est effacé")
			T.expectEqual(state.hitstun, LAUNCH.hitstun)
			T.expectEqual(state.body.x, 0, "le vol commence au tick suivant")
		end)

		T.it("part tout de suite sans arrêt sur image", function()
			local state = Fighter.applyHit(standing(0, 0), blow(30, 40, 20))
			T.expect(not state.body.grounded)
			T.expectEqual(state.hitstun, 20)
			T.expectEqual(state.pending, nil)
		end)

		T.it("n'a aucun contrôle pendant l'étourdissement, puis le retrouve", function()
			local state = Fighter.applyHit(standing(0, 0), blow(30, 60, 20))
			local mash = input({ jump = true, attack = true, down = true })
			local ticks = 0
			for tick = 1, 20 do
				-- Appuis répétés : relâché un tick sur deux
				state = Fighter.step(state, if tick % 2 == 0 then mash else NEUTRAL, NOVICE, STAGE)
				ticks += 1
				T.expectEqual(state.name, States.Tumble, "tick " .. tick)
				T.expectEqual(state.moveId, nil, "pas de coup")
				T.expectEqual(state.body.airJumpsLeft, STATS.airJumps, "pas de saut en l'air")
				T.expect(not state.body.fastFalling, "pas de chute rapide")
			end
			T.expectEqual(state.hitstun, 0)
			state = run(state, NEUTRAL, CombatConfig.ATTACK_BUFFER_TICKS)
			state = Fighter.step(state, input({ attack = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.AirNeutral, "contrôle rendu")
		end)

		T.it("interrompt le coup en cours de la cible", function()
			local state = Fighter.step(standing(0, 0), ATTACK, NOVICE, STAGE)
			state = Fighter.applyHit(state, LAUNCH)
			T.expectEqual(state.moveId, nil)
			state = run(state, NEUTRAL, LAUNCH.hitlag + 3)
			T.expectEqual(state.moveId, nil)
			T.expectEqual(state.name, States.Tumble)
		end)

		T.it("tombe comme d'habitude pendant l'étourdissement, la poussée à part", function()
			local state = Fighter.step(Fighter.applyHit(standing(0, 0), blow(60, 50, 40)), NEUTRAL, NOVICE, STAGE)
			T.expectNear(state.body.vy, -STATS.gravity * DT)
			T.expectEqual(state.body.vx, 0)
			T.expect(state.body.pushX < 60 and state.body.pushX > 58, "poussée usée")
		end)

		T.it("ignore la direction tenue pendant l'étourdissement, regard compris", function()
			-- Cette méthode permet de donner l'état d'une cible à la fin de son étourdissement avec une direction tenue.
			local function flown(held)
				return run(Fighter.applyHit(standing(0, 0), blow(20, 60, 40)), held, 40).body
			end
			local neutral = flown(NEUTRAL)
			for _, held in { LEFT, RIGHT } do
				local body = flown(held)
				T.expectEqual(body.x, neutral.x)
				T.expectEqual(body.facing, -1, "tourné vers l'attaquant, il le reste")
			end
		end)

		-- Hors du sol du stage : rien n'arrête la chute pendant plus de 130 studs
		local CLEAR_X, CLEAR_Y = 60, 80

		T.it("ne change pas de vitesse verticale d'un coup à la fin de l'étourdissement (issue #24)", function()
			-- Au plus par tick : la gravité (1,88 studs/s), ou l'usure de la poussée (1,33 stud/s)
			local most = STATS.gravity * DT + 1.34
			local hit = MOVES.AirDown.hit
			for percent = 0, 150, 10 do
				local launch = Knockback.launch(hit, Knockback.percentAfter(percent, hit), STATS.weight, 1, 1, TUNING)
				local state = Fighter.applyHit(Fighter.newState(CLEAR_X, CLEAR_Y, 1, NOVICE, STAGE), launch)
				state = run(state, NEUTRAL, launch.hitlag)
				local fastest = 0
				for _ = 1, launch.hitstun + 20 do
					local _, before = Movement.velocity(state.body)
					state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
					T.expect(not state.body.grounded, "pas de sol sous la chute")
					local _, after = Movement.velocity(state.body)
					fastest = math.max(fastest, -after)
					T.expect(
						math.abs(after - before) <= most,
						string.format("%d %% : %.2f studs/s en un tick", percent, after - before)
					)
				end
				T.expect(fastest > STATS.maxFallSpeed, "plus vite qu'une chute ordinaire")
				T.expectNear(state.body.vy, -STATS.maxFallSpeed, 1e-6, "revenu à la chute maximale")
				T.expectEqual(state.body.pushY, 0)
			end
		end)

		T.it("se pose et finit son étourdissement au sol quand elle y arrive lentement", function()
			local state = Fighter.applyHit(standing(0, 0), blow(12, 14, 60))
			state = runUntil(state, RIGHT, function(s)
				return s.body.grounded
			end, 40)
			T.expectEqual(state.name, States.Stunned)
			T.expect(state.hitstun > 0, "encore étourdie")
			state = runUntil(state, input({ moveX = 1, run = true, jump = true }), function(s)
				T.expect(s.body.grounded, "ne saute pas")
				T.expect(s.body.vx == 0 and s.body.pushX <= 12, "ne repart pas")
				return s.hitstun == 0
			end, 60)
			state = run(state, RIGHT, 20)
			-- Direction tenue depuis le vol : pas un coup sec, il se retourne puis marche
			T.expect(state.body.vx > 0 and state.name == States.Walk, "contrôle rendu au sol")
		end)

		T.it("sort des limites à haut pourcentage et y perd une vie, pas à bas pourcentage", function()
			local hit = MOVES.TiltForward.hit
			-- Cette méthode permet de rejouer le coup d'élan sur une cible au repos à mi-chemin du bord droit, à un
			-- pourcentage donné, et de dire si elle sort des limites.
			local function knockedOut(percent: number): boolean
				local after = Knockback.percentAfter(percent, hit)
				local launch = Knockback.launch(hit, after, STATS.weight, 1, 1, TUNING)
				local state = Fighter.applyHit(standing(EDGE / 2, 0, -1), launch)
				for _ = 1, 600 do
					state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
					if StageGeometry.isOutsideBlastZone(STAGE, state.body.x, state.body.y) then
						return true
					end
				end
				return false
			end
			T.expect(not knockedOut(0), "à 0 % la cible reste en jeu")
			T.expect(knockedOut(150), "à 150 % elle sort des limites")

			local match = Match.join(Match.join(Match.new(CombatConfig.LIVES), "attaquant"), "cible")
			if knockedOut(150) then
				match = Match.loseLife(match, "cible")
			end
			T.expectEqual(Match.livesOf(match, "cible"), CombatConfig.LIVES - 1)
			T.expectEqual(Match.livesOf(match, "attaquant"), CombatConfig.LIVES)
		end)

		T.it("éjecte plus loin une cible plus abîmée ou plus légère", function()
			local hit = MOVES.TiltForward.hit
			-- Cette méthode permet de mesurer jusqu'où va une cible pendant son étourdissement, selon son
			-- pourcentage et son poids.
			local function reach(percent: number, weight: number): number
				local launch = Knockback.launch(hit, Knockback.percentAfter(percent, hit), weight, 1, 1, TUNING)
				local start = standing(1 - EDGE, 0)
				return run(Fighter.applyHit(start, launch), NEUTRAL, launch.hitlag + launch.hitstun).body.x
					- start.body.x
			end
			local previous = 0
			for _, percent in { 0, 50, 100, 150 } do
				local distance = reach(percent, STATS.weight)
				T.expect(distance > previous, string.format("%d %% : %.1f studs", percent, distance))
				previous = distance
			end
			T.expect(reach(80, 70) > reach(80, 100), "cible légère")
			T.expect(reach(80, 130) < reach(80, 100), "cible lourde")
		end)
	end)
end
