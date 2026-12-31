-- Vérifie les prises et les esquives (issue #30) : règles pures (Shared.Combat.Defense), machine à états du teneur,
-- du tenu, de la roulade et de l'esquive aérienne (Shared.Combat.Fighter), contrôles du serveur
-- (Shared.Combat.HitValidation) et réglages retenus le 2026-12-07.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local CombatPresets = loader:require("src/shared/CombatPresets")
	local Defense = loader:require("src/shared/Combat/Defense")
	local DefenseConfig = loader:require("src/shared/DefenseConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local MOVES = NOVICE.moves
	local STAGE = Stages.Main
	local States = Fighter.States
	local Slots = Moves.Slots
	local TUNING = CombatConfig.TUNING
	local GRAB = TUNING.grab
	local DODGE = TUNING.dodge
	local Reasons = HitValidation.Reasons

	-- Cette méthode permet de composer des réglages qui changent quelques valeurs des prises ou des esquives lorsqu'un
	-- test vérifie un facteur (portée, intangibilité de la roulade) sans préréglage en place.
	local function tuningWith(group: string, changes: { [string]: any })
		local tuning = table.clone(TUNING)
		local stats = table.clone(TUNING[group])
		for key, value in changes do
			stats[key] = value
		end
		tuning[group] = stats
		return tuning
	end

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

	-- Cette méthode permet d'avancer un combattant de plusieurs ticks avec les mêmes entrées lorsqu'un test rejoue
	-- un scénario ; `onTick` reçoit l'état après chaque tick et son rang.
	local function run(state, held, ticks: number, onTick: ((any, number) -> ())?, tuning: any?)
		for index = 1, ticks do
			state = Fighter.step(state, held, NOVICE, STAGE, tuning)
			if onTick then
				onTick(state, index)
			end
		end
		return state
	end

	-- Cette méthode permet de créer un combattant au repos sur le sol, touches relâchées, lorsqu'un test démarre.
	local function standing(x: number, facing: number?)
		return run(Fighter.newState(x, 0, facing or 1, NOVICE, STAGE), NEUTRAL, 1)
	end

	-- Cette méthode permet de faire saisir un combattant jusqu'à la fenêtre active de sa saisie lorsqu'un test
	-- cherche ce qu'elle attrape ; `held` : touches tenues pendant la saisie.
	local function grabbing(x: number, held: { [string]: any }?)
		local state = standing(x)
		local press = table.clone(held or {})
		press.grab = true
		state = run(state, input(press), 1)
		T.expectEqual(state.name, States.Grab)
		return run(state, input(held), MOVES.Grab.startup)
	end

	-- Cette méthode permet de placer une cible au repos devant le teneur lorsqu'un test cherche ce qu'attrape une
	-- saisie.
	local function target(x: number, grabbable: boolean?)
		return {
			id = "cible",
			x = x,
			y = 0,
			hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes, nil, -1),
			grabbable = grabbable,
		}
	end

	-- Cette méthode permet d'obtenir un teneur qui tient sa cible, confirmation du serveur reçue, lorsqu'un test
	-- déroule le maintien.
	local function holding(limit: number?)
		local state = Fighter.beginHold(grabbing(0), "cible")
		-- Une image à tirer la cible, puis il est libre d'agir
		state = run(state, NEUTRAL, DefenseConfig.PULL_TICKS - 1)
		return Fighter.confirmHold(state, limit or 120)
	end

	T.describe("Defense : règles pures", function()
		T.it("allonge le maintien avec le pourcentage de la cible, jusqu'au plafond", function()
			T.expectEqual(Defense.holdLimit(0, GRAB), 90)
			T.expectEqual(Defense.holdLimit(100, GRAB), 270)
			T.expect(Defense.holdLimit(50, GRAB) < Defense.holdLimit(100, GRAB))
			T.expectEqual(Defense.holdLimit(999, GRAB), GRAB.holdMax)
		end)

		T.it("compte le matraquage au rythme permis, sans plus, et écourte d'autant le maintien", function()
			local hold = Defense.newHold("teneur", "cible", 1, 0, 180)
			-- MASH_BURST appuis d'avance, puis un tous les mashInterval ticks
			T.expect(Defense.mash(hold, 0, GRAB))
			T.expect(Defense.mash(hold, 0, GRAB))
			T.expect(not Defense.mash(hold, 0, GRAB), "trop vite")
			T.expect(Defense.mash(hold, GRAB.mashInterval, GRAB))
			T.expectEqual(Defense.releaseAt(hold), 180 - 3 * GRAB.mashTicks)
			-- Un client qui spamme ne gagne que la cadence permise
			for _ = 1, 100 do
				Defense.mash(hold, 40, GRAB)
			end
			T.expectEqual(hold.mashes, math.floor(40 / GRAB.mashInterval) + DefenseConfig.MASH_BURST)
		end)

		T.it("finit le maintien à son heure, sauf projection en route", function()
			local hold = Defense.newHold("teneur", "cible", 1, 100, 60)
			T.expect(not Defense.isOver(hold, 159))
			T.expect(Defense.isOver(hold, 160))
			hold.throwAt = 170
			T.expect(not Defense.isOver(hold, 165), "la projection annoncée part quand même")
		end)

		T.it("place la cible tenue devant son teneur", function()
			local x, y = Defense.anchor(3, 12, -1, MOVES.Grab.holdDistance)
			T.expectNear(x, 3 - MOVES.Grab.holdDistance)
			T.expectEqual(y, 12)
		end)

		T.it("multiplie portée de saisie et éjection des projections, sans toucher aux dégâts", function()
			local box = MOVES.Grab.hitboxes[1]
			T.expectEqual(Defense.grabHitbox(box, 1), box)
			local scaled = Defense.grabHitbox(box, 1.5)
			T.expectNear(scaled.x, box.x * 1.5)
			T.expectNear(scaled.radius, box.radius * 1.5)
			local wide = Defense.grabHitbox({ shape = "box", x = 1, y = 2, halfWidth = 1, halfHeight = 3 }, 1.5)
			T.expectNear(wide.halfWidth, 1.5)
			T.expectEqual(wide.halfHeight, 3)
			local hit = MOVES.ThrowBack.hit
			local stronger = Defense.throwHit(hit, { throwScale = 1.25 } :: any)
			T.expectNear(stronger.push.base, hit.push.base * 1.25)
			T.expectNear(stronger.push.growth, hit.push.growth * 1.25)
			T.expectEqual(hit.push.base, 70, "le kit n'est pas modifié")
			T.expectEqual(stronger.damage, hit.damage)
		end)

		T.it("allonge ou raccourcit l'intangibilité de la roulade sans changer sa durée", function()
			local roll = MOVES.DodgeRoll
			for _, scale in { 0.65, 1, 1.35 } do
				local startup, intangible, recovery = Defense.rollPhases(roll, { rollIntangibleScale = scale } :: any)
				T.expectEqual(startup + intangible + recovery, Moves.duration(roll))
				T.expectEqual(intangible, math.floor(roll.active * scale + 0.5))
			end
			local from, to = Defense.intangibleWindow(roll, DODGE)
			T.expectEqual(from, roll.startup + 1)
			T.expectEqual(to, roll.startup + roll.active)
			from, to = Defense.intangibleWindow(nil, DODGE)
			T.expectEqual(to - from + 1, DODGE.airIntangible)
		end)

		T.it("donne la direction de l'esquive aérienne sur huit directions, ou sur place", function()
			T.expectEqual(select(1, Defense.airDodgeDirection(0, false, false)), 0)
			local x, y = Defense.airDodgeDirection(1, false, false)
			T.expect(x == 1 and y == 0)
			x, y = Defense.airDodgeDirection(-0.6, true, false)
			T.expectNear(x, -math.sqrt(0.5))
			T.expectNear(y, math.sqrt(0.5))
			x, y = Defense.airDodgeDirection(0.1, false, true)
			T.expect(x == 0 and y == -1, "stick à peine incliné : vers le bas seulement")
		end)
	end)

	T.describe("Fighter : saisie", function()
		T.it("part de la touche de saisie, du bouclier + attaque et du bouclier + saisie", function()
			T.expectEqual(run(standing(0), input({ grab = true }), 1).moveId, Slots.Grab)
			local shield = run(standing(0), input({ shield = true }), 5)
			T.expectEqual(run(shield, input({ shield = true, attack = true }), 1).name, States.Grab)
			T.expectEqual(run(shield, input({ shield = true, grab = true }), 1).name, States.Grab)
			-- Bouclier et attaque pressés ensemble, sans bouclier levé avant
			T.expectEqual(run(standing(0), input({ shield = true, attack = true }), 1).name, States.Grab)
		end)

		T.it("ne saisit rien en l'air", function()
			local state = Fighter.newState(0, 30, 1, NOVICE, STAGE)
			state = run(state, input({ grab = true }), 1)
			T.expect(state.moveId == nil, "pas de saisie en l'air")
		end)

		T.it("attrape la cible la plus proche à portée, pas au-delà, pas une cible déjà prise", function()
			local state = grabbing(0)
			T.expect(Fighter.isIntangible(state, NOVICE) == false)
			local id = Fighter.detectGrab(state, NOVICE, { target(5.3) }, TUNING)
			T.expectEqual(id, "cible")
			T.expectEqual(Fighter.detectGrab(state, NOVICE, { target(5.5) }, TUNING), nil, "hors de portée")
			T.expectEqual(Fighter.detectGrab(state, NOVICE, { target(3, false) }, TUNING), nil, "déjà prise")
			local near = { id = "proche", x = 1.5, y = 0, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes) }
			T.expectEqual(Fighter.detectGrab(state, NOVICE, { target(3), near }, TUNING), "proche")
			-- Portée × 1,3 : la cible à 6 studs est prise
			local strong = tuningWith("grab", { rangeScale = 1.3 })
			T.expectEqual(Fighter.detectGrab(state, NOVICE, { target(6) }, strong), "cible")
		end)

		T.it("ne frappe pas : aucune cible touchée par la zone de saisie", function()
			T.expectEqual(#Fighter.detectHits(grabbing(0), NOVICE, { target(2) }), 0)
		end)

		T.it("rate : toute la récupération se fait, punissable, puis le combattant reprend la main", function()
			local state = standing(0)
			local grabTicks = 0
			state = run(state, input({ grab = true }), 1)
			state = run(state, NEUTRAL, Moves.duration(MOVES.Grab), function(s)
				if s.name == States.Grab then
					grabTicks += 1
				end
			end)
			T.expectEqual(grabTicks + 1, Moves.duration(MOVES.Grab))
			T.expectEqual(state.name, States.Idle)
		end)

		T.it("saisie refusée par le serveur : il lâche et finit la récupération", function()
			local state = Fighter.cancelHold(Fighter.beginHold(grabbing(0), "cible"), NOVICE)
			T.expectEqual(state.name, States.Grab)
			T.expect(state.holding == nil)
			state = run(state, NEUTRAL, MOVES.Grab.recovery)
			T.expect(state.moveId == nil, "récupération finie")
		end)

		T.it("saisie refusée alors qu'il projette déjà : la projection s'arrête aussi", function()
			for _, direction in { 1, -1 } do
				local state = run(Fighter.beginHold(grabbing(0), "cible"), NEUTRAL, 1)
				state = run(state, input({ moveX = direction }), 5)
				T.expectEqual(state.name, States.Throw)
				state = Fighter.cancelHold(state, NOVICE)
				T.expectEqual(state.name, States.Grab)
				T.expectEqual(state.moveId, Slots.Grab)
				state = run(state, NEUTRAL, MOVES.Grab.recovery)
				T.expect(state.moveId == nil, "récupération finie")
				T.expectEqual(state.body.facing, 1)
			end
			local jab = run(standing(0), input({ attack = true }), 1)
			T.expectEqual(Fighter.cancelHold(jab, NOVICE), jab, "un autre coup n'y est pour rien")
		end)

		T.it("oublie une attaque pressée pendant la saisie : pas de petit coup dès la prise", function()
			local state = run(standing(0), input({ grab = true }), 1)
			state = run(state, NEUTRAL, MOVES.Grab.startup - 2)
			state = run(state, input({ attack = true }), 1)
			state = run(state, NEUTRAL, 1)
			state = Fighter.beginHold(state, "cible")
			state = run(state, NEUTRAL, 6)
			T.expectEqual(state.name, States.Hold)
		end)
	end)

	T.describe("Fighter : maintien", function()
		T.it("tient, immobile, jusqu'à la confirmation ou la fin de la marge", function()
			local state = Fighter.beginHold(grabbing(0), "cible")
			T.expectEqual(state.name, States.Hold)
			local x = state.body.x
			state = run(state, NEUTRAL, DefenseConfig.HOLD_CONFIRM_TICKS)
			T.expectEqual(state.name, States.Hold)
			T.expectEqual(state.body.x, x)
			state = run(state, NEUTRAL, 1)
			T.expectEqual(state.name, States.GrabRelease, "sans confirmation, il lâche")
			-- Confirmé : il tient la durée du serveur plus la marge
			state = holding(50)
			state = run(state, NEUTRAL, 50 + DefenseConfig.HOLD_SAFETY_TICKS - DefenseConfig.PULL_TICKS)
			T.expectEqual(state.name, States.Hold)
		end)

		T.it("donne un petit coup à chaque appui, un à la fois, qui porte une seule fois", function()
			local pummel = MOVES.Grab.pummel
			local state = holding()
			local lands = 0
			local previous = state
			state = run(state, input({ attack = true }), 1)
			T.expectEqual(state.name, States.Pummel)
			-- Durée du petit coup, arrêt sur image compris
			for _ = 1, pummel.startup + pummel.active + pummel.recovery + pummel.hitlag do
				if Fighter.pummelLands(previous, state, NOVICE) then
					lands += 1
					state = Fighter.freeze(state, pummel.hitlag)
				end
				previous = state
				state = Fighter.step(state, input({ attack = true }), NOVICE, STAGE)
			end
			T.expectEqual(lands, 1, "un appui tenu ne relance pas le petit coup")
			T.expectEqual(state.name, States.Hold)
		end)

		T.it("n'agit qu'à la 8e image de la saisie, sans perdre l'attaque pressée avant", function()
			local held = Fighter.confirmHold(Fighter.beginHold(grabbing(0), "cible"), 120)
			-- Prise à la 6e image ; la 7e ne sert qu'à tirer
			local state = run(held, input({ moveX = 1 }), 1)
			T.expectEqual(state.name, States.Hold)
			T.expectEqual(run(state, input({ moveX = 1 }), 1).moveId, Slots.ThrowForward)
			state = run(held, input({ attack = true }), 1)
			T.expectEqual(state.name, States.Hold)
			state = run(state, NEUTRAL, 1)
			T.expectEqual(state.name, States.Pummel, "appui gardé")
			T.expectEqual(run(state, NEUTRAL, 20).name, States.Hold, "servi une fois")
		end)

		T.it("rend le lanceur intangible aux images de la référence", function()
			for direction, window in { [1] = { 4, 13 }, [-1] = { 4, 17 } } do
				local state = run(holding(), input({ moveX = direction }), 1)
				for tick = 1, 30 do
					local expected = state.moveId ~= nil and tick >= window[1] and tick <= window[2]
					T.expectEqual(Fighter.isIntangible(state, NOVICE), expected, direction .. " tick " .. tick)
					state = run(state, NEUTRAL, 1)
				end
			end
		end)

		T.it("frappe les autres avec le corps qu'il fait tourner, une fois chacun, jamais ce corps", function()
			local state = run(holding(), input({ moveX = -1 }), 1)
			local ticks = {}
			local others = { target(2) }
			for _, x in { -5, 5 } do
				table.insert(others, { id = x, x = x, y = 0, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes) })
			end
			for _ = 2, Moves.duration(MOVES.ThrowBack) do
				state = run(state, NEUTRAL, 1)
				for _, strike in Fighter.detectHits(state, NOVICE, others) do
					T.expectEqual(ticks[strike.id], nil, "déjà touché")
					T.expectEqual(strike.hit.damage, 10)
					ticks[strike.id] = state.moveTick
					state = Fighter.registerHit(state, strike.id, 0, strike.group)
				end
			end
			T.expectEqual(ticks.cible, nil)
			T.expectEqual(ticks[-5], 18, "d'abord dans le dos")
			T.expectEqual(ticks[5], 23, "puis devant")
		end)

		T.it("projette devant avec la direction du regard, derrière avec l'autre", function()
			local forward = run(holding(), input({ moveX = 1 }), 1)
			T.expectEqual(forward.name, States.Throw)
			T.expectEqual(forward.moveId, Slots.ThrowForward)
			T.expect(forward.holding == nil)
			local back = run(holding(), input({ moveX = -1 }), 1)
			T.expectEqual(back.moveId, Slots.ThrowBack)
			-- Projection arrière : il garde son regard pendant les tours, et fait face à sa cible dès qu'il la lâche
			local turning = run(back, NEUTRAL, MOVES.ThrowBack.startup - 1)
			T.expectEqual(turning.body.facing, 1)
			turning = run(turning, NEUTRAL, 1)
			T.expectEqual(turning.moveTick, MOVES.ThrowBack.startup + 1)
			T.expectEqual(turning.body.facing, -1)
			turning = run(turning, NEUTRAL, MOVES.ThrowBack.recovery + 1)
			T.expectEqual(turning.moveId, nil)
			T.expectEqual(turning.body.facing, -1, "une seule fois")
			-- La projection part au premier tick actif, une fois
			local previous, lands = forward, 0
			local state = forward
			for _ = 1, Moves.duration(MOVES.ThrowForward) do
				previous = state
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				if Fighter.throwLands(previous, state, NOVICE) then
					lands += 1
					T.expectEqual(state.moveTick, MOVES.ThrowForward.startup + 1)
				end
			end
			T.expectEqual(lands, 1)
		end)

		T.it(
			"ne projette pas avec la direction déjà tenue au moment de la saisie, tant qu'elle reste tenue",
			function()
				local state = Fighter.confirmHold(Fighter.beginHold(grabbing(0, { moveX = 1 }), "cible"), 120)
				state = run(state, input({ moveX = 1 }), 10)
				T.expectEqual(state.name, States.Hold)
				state = run(state, NEUTRAL, 1)
				state = run(state, input({ moveX = 1 }), 1)
				T.expectEqual(state.moveId, Slots.ThrowForward)
			end
		)

		T.it("lâche sa cible quand un tiers le frappe", function()
			local state = Fighter.applyHit(holding(), blow(20, 20, 20))
			T.expect(state.holding == nil)
			T.expectEqual(state.name, States.Tumble)
		end)
	end)

	T.describe("Fighter : tenu", function()
		-- Cette méthode permet de faire tenir un combattant devant son teneur lorsqu'un test déroule le maintien.
		local function held(limit: number)
			return Fighter.applyHeld(standing(5, -1), 2, 0, -1, limit)
		end

		T.it("est placé devant son teneur, tourné vers lui, et n'en bouge pas", function()
			local state = held(120)
			T.expectEqual(state.name, States.Held)
			T.expectEqual(state.body.x, 2)
			T.expectEqual(state.body.facing, -1)
			state = run(state, input({ moveX = 1, run = true, jump = true }), 20)
			T.expectEqual(state.name, States.Held)
			T.expectEqual(state.body.x, 2)
			T.expectEqual(state.body.y, 0)
		end)

		T.it("compte au plus un appui de matraquage tous les mashInterval ticks", function()
			local state = held(120)
			state = run(state, input({ attackPressed = true }), 12)
			T.expectEqual(state.mashSeq, 3, "appuis comptés aux ticks 1, 5 et 9")
			T.expectEqual(state.heldTicks, 120 - 12, "le serveur seul écourte la prise")
		end)

		T.it("reste tenu pendant une projection arrière lancée au dernier moment, même en matraquant", function()
			local state = held(90)
			for tick = 1, 90 + MOVES.ThrowBack.startup + 30 do
				state = Fighter.step(state, input({ attackPressed = tick % 4 == 0 }), NOVICE, STAGE)
				T.expectEqual(state.name, States.Held, "tick " .. tick)
			end
		end)

		T.it("se libère seul après la durée et la marge si le serveur ne dit rien", function()
			local state, ticks = held(30), 0
			while state.name == States.Held do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				ticks += 1
			end
			T.expectEqual(ticks, 30 + DefenseConfig.HOLD_SAFETY_TICKS + DefenseConfig.HELD_THROW_TICKS)
			T.expectEqual(state.name, States.GrabRelease)
		end)

		T.it("libéré par le serveur : écarté, sans contrôle le temps prévu, puis libre", function()
			local state = Fighter.applyRelease(held(120), GRAB.releaseSpeed, GRAB.releaseLag)
			T.expectEqual(state.name, States.GrabRelease)
			T.expect(not state.held)
			local x = state.body.x
			state = run(state, input({ attack = true }), GRAB.releaseLag)
			T.expect(state.body.x > x, "poussé loin du teneur")
			T.expect(state.moveId == nil, "aucune action pendant la libération")
			state = run(state, NEUTRAL, 2)
			T.expect(state.name ~= States.GrabRelease)
		end)

		T.it("touché par un tiers : éjecté normalement, plus tenu", function()
			local state = Fighter.applyHit(held(120), blow(30, 30, 20, 4))
			T.expect(not state.held)
			T.expectEqual(state.name, States.Tumble)
			state = run(state, NEUTRAL, 10)
			T.expect(state.body.x > 2, "parti avec l'éjection")
		end)

		T.it("un teneur libéré par le coup reçu par sa cible reprend la main aussitôt", function()
			local state = Fighter.applyRelease(holding(), 0, 0)
			T.expect(state.holding == nil)
			T.expect(state.name ~= States.GrabRelease)
			T.expectEqual(run(state, input({ attack = true }), 1).name, States.Attack)
		end)
	end)

	T.describe("Fighter : roulade", function()
		-- Cette méthode permet de lancer une roulade depuis le bouclier lorsqu'un test la déroule ; retourne l'état
		-- après tout son déroulé, le nombre de ticks intangibles et la distance parcourue.
		local function roll(x: number, direction: number, tuning: any?)
			local state = run(standing(x), input({ shield = true }), 5, nil, tuning)
			local start = state.body.x
			local intangible = 0
			state = run(state, input({ shield = true, moveX = direction, tapX = direction }), 1, nil, tuning)
			T.expectEqual(state.name, States.Roll)
			T.expectEqual(state.body.facing, -direction, "finit tourné vers son point de départ")
			if Fighter.isIntangible(state, NOVICE, tuning) then
				intangible += 1
			end
			local grounded = true
			state = run(state, input({ shield = true }), Moves.duration(MOVES.DodgeRoll) - 1, function(s)
				if Fighter.isIntangible(s, NOVICE, tuning) then
					intangible += 1
				end
				grounded = grounded and s.body.grounded
			end, tuning)
			T.expect(grounded, "reste au sol")
			return state, intangible, state.body.x - start
		end

		T.it(
			"part du bouclier avec une impulsion de côté, parcourt sa distance, intangible sa fenêtre active",
			function()
				local state, intangible, distance = roll(0, 1)
				T.expectEqual(intangible, MOVES.DodgeRoll.active)
				T.expectNear(distance, MOVES.DodgeRoll.travel, 1e-6)
				T.expectEqual(state.name, States.Roll, "le dernier tick appartient à la roulade")
				T.expectEqual(
					run(state, input({ shield = true }), 1).name,
					States.Shield,
					"bouclier tenu : il se relève"
				)
				local _, _, back = roll(0, -1)
				T.expectNear(back, -MOVES.DodgeRoll.travel, 1e-6)
			end
		)

		T.it("ne roule pas sans bouclier ni sans impulsion", function()
			T.expectEqual(run(standing(0), input({ moveX = 1, tapX = 1 }), 1).name ~= States.Roll, true)
			local held = run(standing(0), input({ shield = true }), 5)
			T.expectEqual(run(held, input({ shield = true, moveX = 1 }), 1).name, States.Shield)
		end)

		T.it("s'arrête au bord du sol au lieu d'en tomber", function()
			local edge = STAGE.platforms[1].rect.right
			local state = roll(edge - 3, 1)
			T.expect(state.body.grounded)
			T.expect(state.body.x <= edge + NOVICE.movement.bodyHalfWidth)
		end)

		T.it("suit le facteur d'intangibilité, durée totale inchangée", function()
			local _, generous = roll(0, 1, tuningWith("dodge", { rollIntangibleScale = 1.35 }))
			local _, strict = roll(0, 1, tuningWith("dodge", { rollIntangibleScale = 0.65 }))
			T.expectEqual(generous, 19)
			T.expectEqual(strict, 9)
		end)
	end)

	T.describe("Fighter : esquive aérienne", function()
		-- Cette méthode permet de lancer une esquive aérienne haut en l'air, au-delà du bord du stage (aucune
		-- plateforme sur la trajectoire) lorsqu'un test la déroule : `held` donne la direction tenue au moment de
		-- l'appui, `vx` l'élan horizontal du combattant juste avant, `x` sa position (60 par défaut ; au-dessus du
		-- centre du sol, 0, pour un test qui doit atterrir).
		local function dodge(held: { [string]: any }?, vx: number?, x: number?)
			local state = Fighter.newState(x or 60, 60, 1, NOVICE, STAGE)
			state = run(state, NEUTRAL, 1)
			local body = table.clone(state.body)
			body.vx = vx or 0
			state.body = body
			local press = table.clone(held or {})
			press.shield = true
			return run(state, input(press), 1)
		end

		T.it("part d'un appui sur le bouclier en l'air, parcourt sa distance dans la direction tenue", function()
			local state = dodge({ moveX = 1 })
			T.expectEqual(state.name, States.AirDodge)
			local x, y = state.body.x, state.body.y
			state = run(state, input({ shield = true }), DODGE.airTravel - 1)
			T.expectNear(state.body.x - x, DODGE.airDistance * (DODGE.airTravel - 1) / DODGE.airTravel, 1e-6)
			T.expectNear(state.body.y, y, 1e-6, "pas de gravité pendant le déplacement")
			-- Fin du trajet : une part de la vitesse reste, pas d'arrêt sec ; puis la dérive prend le relais
			local speed = DODGE.airDistance / DODGE.airTravel * 60
			T.expectNear(state.body.vx, speed * DODGE.airCarry, 1e-6, "vitesse gardée")
			T.expect(state.body.vx > 0 and state.body.vx < NOVICE.movement.airMaxSpeed, "sous la vitesse en l'air")
			local after = run(state, NEUTRAL, 1)
			T.expect(after.body.x > state.body.x, "il continue d'avancer")
			T.expect(after.body.vy < 0, "la gravité reprend")
			-- Direction tenue pendant la fin : la dérive agit comme d'habitude
			local held = run(state, input({ moveX = 1 }), 20)
			local free = run(state, NEUTRAL, 20)
			T.expect(held.body.x > free.body.x, "la direction tenue fait dériver")
			T.expectEqual(held.name, States.AirDodge, "toujours sans action")
		end)

		T.it("sur place : élan conservé, gravité normale, dérive avec la direction tenue", function()
			local state = dodge(nil, 15)
			T.expectEqual(state.name, States.AirDodge)
			T.expect(state.body.vx > 14, "l'élan n'est pas remis à zéro")
			local y = state.body.y
			local free = run(state, NEUTRAL, 20)
			T.expect(free.body.y < y - 1, "la gravité s'applique")
			T.expect(free.body.x > state.body.x + 4, "il continue sur son élan")
			local back = run(state, input({ moveX = -1 }), 20)
			T.expect(back.body.vx < free.body.vx - 5, "la direction tenue le freine, comme d'habitude en l'air")
			T.expectEqual(back.name, States.AirDodge)
		end)

		T.it("sur place : intangible sa fenêtre, aucune action pendant l'esquive, puis la main revient", function()
			local state = dodge()
			local intangible = if Fighter.isIntangible(state, NOVICE) then 1 else 0
			local jumps = state.body.airJumpsLeft
			state = run(state, input({ attackPressed = true, jumpPressed = true }), DODGE.airDuration - 1, function(s)
				if Fighter.isIntangible(s, NOVICE) then
					intangible += 1
				end
				T.expectEqual(s.name, States.AirDodge, "ni coup ni saut pendant l'esquive")
			end)
			T.expectEqual(intangible, DODGE.airIntangible)
			T.expectEqual(state.body.airJumpsLeft, jumps)
			-- Pas de chute impuissante (Ultimate) : au tick suivant, le combattant attaque
			state = run(state, input({ attackPressed = true }), 1)
			T.expectEqual(state.name, States.AirAttack)
		end)

		T.it("dirigée : même intangibilité, fin nettement plus longue sans action", function()
			T.expect(DODGE.airDirectedDuration >= DODGE.airDuration * 1.4, "fin dirigée nettement plus longue")
			local state = dodge({ moveX = -1 })
			local intangible = if Fighter.isIntangible(state, NOVICE) then 1 else 0
			state = run(state, input({ attackPressed = true }), DODGE.airDirectedDuration - 1, function(s)
				if Fighter.isIntangible(s, NOVICE) then
					intangible += 1
				end
				T.expectEqual(s.name, States.AirDodge, "aucune action pendant la fin d'une esquive dirigée")
			end)
			T.expectEqual(intangible, DODGE.airIntangible)
			state = run(state, input({ attackPressed = true }), 1)
			T.expectEqual(state.name, States.AirAttack)
		end)

		T.it("une seule par passage en l'air, rendue à l'atterrissage", function()
			local state = dodge(nil, 0, 0)
			state = run(state, NEUTRAL, DODGE.airDuration)
			T.expect(not state.body.grounded)
			state = run(state, input({ shield = true }), 1)
			T.expect(state.name ~= States.AirDodge, "deuxième esquive refusée en l'air")
			-- Le saut en l'air reste disponible
			state = run(state, input({ jumpPressed = true }), 1)
			T.expectEqual(state.name, States.AirJump)
			-- Au sol, puis en l'air de nouveau : l'esquive revient
			while not state.body.grounded do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			state = run(state, NEUTRAL, 2)
			state = run(state, input({ jump = true }), 6)
			T.expect(not state.body.grounded)
			state = run(state, input({ jump = true, shield = true }), 1)
			T.expectEqual(state.name, States.AirDodge)
		end)

		T.it("rendue par un coup reçu", function()
			local state = run(dodge(), NEUTRAL, DODGE.airDuration)
			state = Fighter.applyHit(state, blow(5, 30, 10))
			state = run(state, NEUTRAL, 10)
			T.expect(not state.body.grounded)
			state = run(state, input({ shield = true }), 1)
			T.expectEqual(state.name, States.AirDodge)
		end)

		T.it("finit au sol par la récupération d'esquive si elle touche le sol", function()
			local state = Fighter.newState(0, 3, 1, NOVICE, STAGE)
			state = run(state, NEUTRAL, 1)
			state = run(state, input({ shield = true }), 1)
			local landing = 0
			while state.name == States.AirDodge do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			while state.name == States.DodgeLand do
				landing += 1
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			T.expectEqual(landing, DODGE.airLandingLag)
			T.expect(state.body.grounded)
		end)

		T.it("demande un nouvel appui : un bouclier tenu depuis le sol ne lance rien en sautant", function()
			local state = run(standing(0), input({ shield = true }), 5)
			state = run(state, input({ shield = true, jump = true }), 10)
			T.expect(not state.body.grounded)
			T.expect(state.name ~= States.AirDodge)
		end)

		T.it("est interrompue par l'atterrissage", function()
			local state = Fighter.newState(0, 1, 1, NOVICE, STAGE)
			state = run(state, NEUTRAL, 1)
			state = run(state, input({ shield = true, down = true }), 1)
			state = run(state, NEUTRAL, 3)
			T.expectEqual(state.name, States.DodgeLand)
			T.expect(not Fighter.isIntangible(state, NOVICE), "plus intangible au sol")
		end)
	end)

	T.describe("HitValidation : prises et esquives", function()
		local grabMove = MOVES.Grab
		local hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes)

		T.it("accepte une saisie dans sa fenêtre et à portée, avec des marges plus serrées qu'un coup", function()
			local window = grabMove.startup + 1
			T.expect(HitValidation.checkGrab(grabMove, 1, window, 1, 0, 0, 3, 0, hurtbox, 1))
			local ok, reason = HitValidation.checkGrab(grabMove, 1, window, 1, 0, 0, 8.6, 0, hurtbox, 1)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.OutOfRange)
			-- Un coup du même allongement serait accepté : sa marge de portée est plus large
			T.expect(HitValidation.checkHit(MOVES.GroundNeutral, 1, 4, 1, 0, 0, 7, 0, hurtbox))
			ok, reason = HitValidation.checkGrab(grabMove, 1, 30, 1, 0, 0, 3, 0, hurtbox, 1)
			T.expectEqual(reason, Reasons.OutOfWindow)
			ok, reason = HitValidation.checkGrab(MOVES.GroundNeutral, 1, 4, 1, 0, 0, 3, 0, hurtbox, 1)
			T.expectEqual(reason, Reasons.NotGrab)
			T.expect(HitValidation.checkGrab(grabMove, 1, window, 1, 0, 0, 4, 0, hurtbox, 1))
			ok, reason = HitValidation.checkGrab(grabMove, 1, window, -1, 0, 0, 4, 0, hurtbox, 1)
			T.expectEqual(reason, Reasons.OutOfRange, "derrière le teneur")
		end)

		T.it("refuse un petit coup sans prise ou trop tôt après le précédent", function()
			local pummel = grabMove.pummel
			local ok, reason = HitValidation.checkPummel(nil, 0, pummel)
			T.expectEqual(reason, Reasons.NoHold)
			local hold = Defense.newHold("teneur", "cible", 1, 0, 120)
			T.expect(HitValidation.checkPummel(hold, 10, pummel))
			hold.lastPummel = 10
			ok, reason = HitValidation.checkPummel(hold, 15, pummel)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.PummelTooSoon)
			T.expect(HitValidation.checkPummel(hold, 25, pummel))
		end)

		T.it("refuse une esquive aérienne trop tôt après la précédente, ou pendant une éjection", function()
			local interval = HitValidation.airDodgeInterval(DODGE)
			T.expectEqual(interval, DODGE.airStartup + DODGE.airIntangible + DODGE.airLandingLag)
			local tolerance = CombatConfig.START_TOLERANCE_TICKS
			local ok, reason = HitValidation.checkAirDodge(100, 0, 100 - interval + tolerance + 1, DODGE, MOVES, nil, 0)
			T.expectEqual(reason, Reasons.AirDodgeTooSoon)
			T.expect(HitValidation.checkAirDodge(100, 0, 100 - interval + tolerance, DODGE, MOVES, nil, 0))
			ok, reason = HitValidation.checkAirDodge(100, 150, -math.huge, DODGE, MOVES, nil, 0)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.ShieldStunned)
		end)

		T.it("retient la fenêtre intangible d'une esquive acceptée", function()
			local window = HitValidation.dodgeWindow(1000, MOVES.DodgeRoll, DODGE)
			T.expect(not HitValidation.isIntangible(window, 1000 + MOVES.DodgeRoll.startup - 1))
			T.expect(HitValidation.isIntangible(window, 1000 + MOVES.DodgeRoll.startup))
			T.expect(HitValidation.isIntangible(window, 1000 + MOVES.DodgeRoll.startup + MOVES.DodgeRoll.active))
			T.expect(not HitValidation.isIntangible(window, 1001 + MOVES.DodgeRoll.startup + MOVES.DodgeRoll.active))
			T.expect(not HitValidation.isIntangible(nil, 1000))
		end)
	end)

	T.describe("Réglages retenus des prises et des esquives", function()
		T.it("garde le choix de l'utilisateur du 2026-12-07 : A, maintien de B, sans préréglage en place", function()
			T.expectEqual(GRAB, DefenseConfig.GRAB)
			T.expectEqual(DODGE, DefenseConfig.DODGE)
			T.expectEqual(GRAB.rangeScale, 1)
			T.expectEqual(GRAB.throwScale, 1)
			T.expectEqual(GRAB.mashTicks, 6)
			T.expectEqual(GRAB.holdBase, 90)
			T.expectEqual(GRAB.holdPerPercent, 1.8)
			T.expectEqual(GRAB.holdMax, 420)
			T.expectEqual(DODGE.rollIntangibleScale, 1)
			T.expectEqual(DODGE.airIntangible, 24)
			T.expectEqual(DODGE.airDistance, 7)
			T.expect(DODGE.airStartup + DODGE.airIntangible <= DODGE.airDuration, "intangibilité comprise")
			T.expectEqual(CombatPresets.group("grab"), nil, "groupes retirés une fois le choix fait")
			T.expectEqual(CombatPresets.group("dodge"), nil)
		end)
	end)
end
