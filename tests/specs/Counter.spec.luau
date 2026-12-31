-- Vérifie le contre (issue #75) en fonctions pures, avec le Chud : données, dégâts rendus, fenêtre au tick près, riposte
-- (sens, dégâts, portée, intangibilité), ralentissement en l'air, fenêtre vue par le serveur et refus. Le serveur entier
-- est vérifié dans CounterServer.spec.luau.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Counter = loader:require("src/shared/Combat/Counter")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Shield = loader:require("src/shared/Combat/Shield")
	local Stages = loader:require("src/shared/Stages")

	local CHUD = Characters.Chud
	local NOVICE = Characters.Novice
	local STAGE = Stages.Main
	local SOL = STAGE.platforms[1].rect
	local Slots = Moves.Slots
	local SLOT = Slots.SpecialDown
	local MOVE = CHUD.moves[SLOT]
	local DEF = MOVE.counter
	local RIPOSTE = DEF.riposte
	local TUNING = CombatConfig.TUNING
	local TOLERANCE = CombatConfig.START_TOLERANCE_TICKS
	local Reasons = HitValidation.Reasons
	local FIRST, LAST = MOVE.startup + 1, MOVE.startup + MOVE.active

	-- Cette méthode permet de composer les entrées d'un tick : tout est relâché sauf ce que `held` précise.
	local function input(held: { [string]: any }?)
		local result =
			{ moveX = 0, run = false, jump = false, down = false, up = false, attack = false, special = false }
		for key, value in held or {} do
			result[key] = value
		end
		return result
	end

	local NEUTRAL = input()
	local COUNTER = input({ down = true, special = true })

	-- Cette méthode permet d'avancer un combattant de plusieurs ticks avec les mêmes entrées.
	local function run(state, held, ticks: number, character: any?)
		for _ = 1, ticks do
			state = Fighter.step(state, held, character or CHUD, STAGE)
		end
		return state
	end

	-- Cette méthode permet de créer un combattant au repos, touches relâchées.
	local function idle(x: number, y: number?, facing: number?, character: any?)
		return run(Fighter.newState(x, y or 0, facing or 1, character or CHUD, STAGE), NEUTRAL, 1, character)
	end

	-- Cette méthode permet de lancer le contre et de l'amener à son tick `tick`.
	local function counterAt(state, tick: number)
		return run(Fighter.step(state, COUNTER, CHUD, STAGE), NEUTRAL, tick - 1)
	end

	T.describe("Contre : données", function()
		T.it("garde les durées sur lesquelles les dessins sont calés", function()
			T.expectEqual(table.concat({ MOVE.startup, MOVE.active, MOVE.recovery }, "/"), "5/24/14")
			T.expectEqual(table.concat({ RIPOSTE.startup, RIPOSTE.active, RIPOSTE.recovery }, "/"), "4/4/18")
		end)

		T.it("signale un contre incohérent", function()
			local broken = table.clone(CHUD.moves)
			local move = table.clone(MOVE)
			move.hit = { damage = 1, push = { angle = 0, growth = 100, base = 1 } }
			local riposte = table.clone(RIPOSTE)
			riposte.hitboxes = {}
			riposte.startup = 0
			riposte.pose = { Tail = { 0, 0, 0 } }
			move.counter = {
				damageScale = 0.5,
				minDamage = 10,
				maxDamage = 5,
				air = { gravityScale = 2, maxFallSpeed = 0, brake = -1 },
				riposte = riposte,
			}
			broken[SLOT] = move
			-- Hors des spéciaux
			broken.GroundNeutral = table.clone(broken.GroundNeutral)
			broken.GroundNeutral.counter = DEF
			local problems = table.concat(Moves.validate(broken), " ; ")
			for _, expected in
				{
					"SpecialDown : un contre n'a ni coup",
					"SpecialDown : dégâts rendus invalides",
					"SpecialDown : ralentissement en l'air invalide",
					"SpecialDown riposte : durées invalides",
					"SpecialDown riposte : elle ne frappe pas",
					"SpecialDown riposte : articulation inconnue Tail",
					"GroundNeutral : contre réservé aux spéciaux",
					"GroundNeutral riposte : attendue comme un coup simple",
				}
			do
				T.expect(string.find(problems, expected, 1, true) ~= nil, "problème attendu : " .. expected)
			end
			local nested = table.clone(CHUD.moves)
			nested[SLOT] = table.clone(MOVE)
			nested[SLOT].counter = table.clone(DEF)
			nested[SLOT].counter.riposte = MOVE
			T.expect(#Moves.validate(nested) > 0, "une riposte n'est pas un contre")
		end)

		T.it("rend les dégâts × 1,3, 8 au moins, 30 au plus", function()
			T.expectNear(Counter.returned(13, DEF), 16.9)
			T.expectEqual(Counter.returned(3, DEF), 8, "minimum")
			T.expectEqual(Counter.returned(25.2, DEF), 30, "maximum")
			local hit = Counter.riposteHit(RIPOSTE.hit, 16.9)
			T.expectEqual(hit.damage, 16.9)
			T.expectEqual(hit.push, RIPOSTE.hit.push)
			T.expect(RIPOSTE.hit.damage ~= 16.9, "les données du kit ne changent pas")
		end)

		T.it("éjecte surtout à l'horizontale, plus loin quand la cible est abîmée ou le coup reçu fort", function()
			local function launch(damage: number, percent: number)
				local hit = Counter.riposteHit(RIPOSTE.hit, damage)
				return Knockback.launch(hit, Knockback.percentAfter(percent, hit), 100, 1, 1, TUNING)
			end
			local weak, hurt, strong = launch(8, 0), launch(8, 100), launch(30, 0)
			T.expect(weak.vx > weak.vy * 1.4, "surtout horizontale")
			T.expect(hurt.vx > weak.vx * 1.4, "croît avec le pourcentage")
			T.expect(strong.vx > weak.vx * 1.4, "croît avec le coup reçu")
		end)
	end)

	T.describe("Contre : fenêtre et riposte", function()
		T.it("n'encaisse que pendant sa fenêtre, au tick près, au sol comme en l'air", function()
			for _, start in { idle(0), idle(0, 60) } do
				T.expect(not Fighter.isCountering(counterAt(start, FIRST - 1), CHUD), "tick d'avant")
				T.expect(Fighter.isCountering(counterAt(start, FIRST), CHUD), "premier tick")
				T.expect(Fighter.isCountering(counterAt(start, LAST), CHUD), "dernier tick")
				T.expect(not Fighter.isCountering(counterAt(start, LAST + 1), CHUD), "tick d'après")
			end
			T.expect(not Fighter.isCountering(idle(0), CHUD), "au repos")
		end)

		T.it("ne frappe pas de lui-même et laisse une ouverture une fois raté", function()
			local state = idle(0)
			local target = { id = "cible", x = 1.5, y = 0, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes) }
			state = Fighter.step(state, COUNTER, CHUD, STAGE)
			for _ = 2, Moves.duration(MOVE) do
				T.expectEqual(#Fighter.detectHits(state, CHUD, { target }), 0)
				state = Fighter.step(state, NEUTRAL, CHUD, STAGE)
			end
			T.expectEqual(state.moveId, nil, "fini")
			local missed = counterAt(idle(0), LAST + 1)
			T.expect(not Fighter.isIntangible(missed, CHUD), "vulnérable")
			missed = run(missed, input({ attack = true }), MOVE.recovery - 2)
			T.expectEqual(missed.moveId, SLOT, "aucune action pendant la récupération")
		end)

		T.it("riposte vers l'attaquant après l'arrêt sur image, avec les dégâts donnés", function()
			local state = Fighter.applyCounter(counterAt(idle(0), 12), CHUD, SLOT, -1, 16.9, 8)
			T.expectEqual(state.body.facing, -1, "tourné vers l'attaquant")
			T.expect(not Fighter.isCountering(state, CHUD), "la riposte n'encaisse plus")
			state = run(state, NEUTRAL, 8)
			T.expectEqual(state.moveTick, 0, "figé pendant l'arrêt sur image")
			local target = { id = "attaquant", x = -3, y = 0, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes) }
			for tick = 1, Moves.duration(RIPOSTE) do
				state = Fighter.step(state, NEUTRAL, CHUD, STAGE)
				local strikes = Fighter.detectHits(state, CHUD, { target })
				local active = tick > RIPOSTE.startup and tick <= RIPOSTE.startup + RIPOSTE.active
				T.expectEqual(#strikes, if active then 1 else 0, "tick " .. tick)
				if active then
					T.expectEqual(strikes[1].hit.damage, 16.9)
				end
			end
			T.expectEqual(state.moveId, nil)
			T.expectEqual(state.riposte, nil, "plus de riposte ensuite")
			state = counterAt(state, FIRST)
			T.expect(Fighter.isCountering(state, CHUD), "un nouveau contre est un contre")
		end)

		T.it("ne touche que ce qui est à portée", function()
			local state = run(Fighter.applyCounter(counterAt(idle(0), 12), CHUD, SLOT, 1, 10, 0), NEUTRAL, 5)
			local function reaches(x: number, y: number): boolean
				local target = { id = "t", x = x, y = y, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes) }
				return #Fighter.detectHits(state, CHUD, { target }) > 0
			end
			T.expect(reaches(1, 0) and reaches(4.9, 0), "de près")
			T.expect(reaches(2, 3), "un attaquant en l'air")
			T.expect(not reaches(6, 0), "tireur trop loin")
			-- Tourné vers lui, un corps tend son bras de garde à 2,4 studs
			T.expect(not reaches(-3, 0), "dans son dos")
		end)

		T.it("est intangible jusqu'à la fin de la fenêtre active de la riposte, puis se punit", function()
			local state = Fighter.applyCounter(counterAt(idle(0), 12), CHUD, SLOT, 1, 10, 6)
			local safe = 0
			while Fighter.isIntangible(state, CHUD) do
				safe += 1
				state = Fighter.step(state, NEUTRAL, CHUD, STAGE)
			end
			T.expectEqual(safe, Counter.riposteIntangible(RIPOSTE, 6) + 1, "arrêt sur image, préparation et actif")
			T.expectEqual(state.moveTick, RIPOSTE.startup + RIPOSTE.active + 1)
			-- Touché pendant sa récupération : éjecté comme d'habitude, la riposte est abandonnée
			state = Fighter.applyHit(state, blow(30, 10, 12))
			T.expectEqual(state.riposte, nil)
			T.expectEqual(state.moveId, nil)
			T.expectEqual(state.name, Fighter.States.Tumble)
		end)

		T.it("riposte même si la fenêtre a fini chez le client, mais pas accroché ni pris dans une prise", function()
			local late = Fighter.applyCounter(idle(0), CHUD, SLOT, -1, 10, 4)
			T.expectEqual(late.riposte, 10, "le serveur décide")
			local held = Fighter.applyHeld(idle(0), 0, 0, 1, 60)
			T.expectEqual(Fighter.applyCounter(held, CHUD, SLOT, 1, 10, 4), held, "tenu : rien")
			local other = idle(0, 0, 1, NOVICE)
			T.expectEqual(Fighter.applyCounter(other, NOVICE, SLOT, 1, 10, 4), other, "sans contre au kit : rien")
		end)

		T.it("laisse passer la saisie, qui l'interrompt", function()
			local grabber = idle(-2)
			grabber = Fighter.step(grabber, input({ grab = true }), CHUD, STAGE)
			grabber = run(grabber, NEUTRAL, CHUD.moves.Grab.startup)
			local countering = counterAt(idle(0), 12)
			local target = { id = "c", x = countering.body.x, y = 0, hurtbox = Hitboxes.hurtbox(CHUD.hurtboxes) }
			T.expectEqual((Fighter.detectGrab(grabber, CHUD, { target })), "c")
			local held = Fighter.applyHeld(countering, 0, 0, -1, 60)
			T.expect(not Fighter.isCountering(held, CHUD), "tenu, il ne contre plus")
		end)
	end)

	T.describe("Contre : en l'air et au bord", function()
		-- Cette méthode permet de faire tomber un combattant pendant `ticks` ticks, avec ou sans contre, depuis la vitesse
		-- donnée ; retourne l'état final et la hauteur maximale.
		local function fall(countering: boolean, vx: number, vy: number, ticks: number)
			local state = idle(0, 60)
			state.body.vx = vx
			state.body.vy = vy
			local top = state.body.y
			for tick = 1, ticks do
				local held = if countering and tick == 1 then COUNTER else NEUTRAL
				state = Fighter.step(state, held, CHUD, STAGE)
				top = math.max(top, state.body.y)
			end
			return state, top
		end

		T.it("ralentit la chute et amortit l'élan pendant la fenêtre", function()
			local drift, drop = CHUD.movement.jumpDriftSpeed, -CHUD.movement.maxFallSpeed
			local with, without = fall(true, drift, drop, LAST), fall(false, drift, drop, LAST)
			T.expectNear(with.body.vy, -DEF.air.maxFallSpeed, 1e-6, "chute plafonnée")
			T.expect(with.body.y > without.body.y + 8, "tombe moins bas")
			T.expect(math.abs(with.body.vx) < 1, "élan amorti")
			T.expect(without.body.vx > 15, "élan gardé sans contre")
			-- Après la fenêtre, la chute reprend
			T.expect(run(with, NEUTRAL, MOVE.recovery).body.vy < -20)
		end)

		T.it("ne fait jamais monter", function()
			for _, vy in { 64, 30, 5, 0, -20 } do
				local _, with = fall(true, 0, vy, 60)
				local _, without = fall(false, 0, vy, 60)
				T.expect(with <= without + 1e-9, "sommet identique ou plus bas, parti à " .. vy)
			end
		end)

		T.it("ne fait jamais monter non plus un combattant qu'une éjection pousse encore", function()
			for _, case in { { -70, 60 }, { -40, 39 }, { -30, 25 }, { -5, 40 }, { 20, 30 }, { -96, 80 }, { -20, -60 } } do
				-- Cette méthode permet de suivre la hauteur de sa chute, avec ou sans contre.
				local function heights(countering: boolean)
					local state = idle(0, 60)
					state.body.vy, state.body.pushY = case[1], case[2]
					local list = {}
					for tick = 1, 40 do
						state = Fighter.step(state, if countering and tick == 1 then COUNTER else NEUTRAL, CHUD, STAGE)
						list[tick] = state.body.y
					end
					return list
				end
				local with, without = heights(true), heights(false)
				local label = string.format("vitesse %d, poussée %d", case[1], case[2])
				T.expect(
					math.max(60, table.unpack(with)) <= math.max(60, table.unpack(without)) + 1e-9,
					label .. " : sommet"
				)
				local falling = false
				for tick = 2, #with do
					falling = falling or with[tick] < with[tick - 1]
					T.expect(not falling or with[tick] <= with[tick - 1] + 1e-9, label .. " : remonte au tick " .. tick)
				end
			end
		end)

		T.it("ne ralentit qu'une fois par passage en l'air, rendu au sol et par un coup reçu", function()
			local state = fall(true, 0, -10, Moves.duration(MOVE) + 1)
			T.expectEqual(state.moveId, nil)
			state = counterAt(state, LAST)
			T.expect(Fighter.isCountering(state, CHUD), "le second contre encaisse")
			T.expectNear(state.body.vy, -CHUD.movement.maxFallSpeed, 1e-6, "mais tombe à pleine vitesse")
			local hit = Fighter.applyHit(state, blow(0, 0, 1))
			T.expectEqual(hit.counterAirSeq, 0, "rendu par un coup reçu")
			local countered = Fighter.applyCounter(state, CHUD, SLOT, 1, 10, 0)
			T.expect(countered.counterAirSeq ~= 0, "pas rendu par un contre réussi")
			while not state.body.grounded do
				state = Fighter.step(state, NEUTRAL, CHUD, STAGE)
			end
			T.expectEqual(state.counterAirSeq, 0, "rendu au sol")
		end)

		T.it("au bord : glissé dans le vide, il continue, ralenti, et ne s'accroche qu'une fois fini", function()
			local state = idle(SOL.right - 0.2, SOL.top)
			state.body.vx = 34
			state = Fighter.step(state, COUNTER, CHUD, STAGE)
			local left = false
			for tick = 2, LAST do
				state = Fighter.step(state, NEUTRAL, CHUD, STAGE)
				left = left or not state.body.grounded
				T.expectEqual(state.moveId, SLOT, "tick " .. tick)
			end
			T.expect(left, "sorti du bord")
			T.expect(state.counterAirSeq == state.moveSeq, "chute ralentie")
			T.expectEqual(state.ledgePlatform, nil, "pas d'accroche pendant le contre")
		end)
	end)

	T.describe("Contre : vu par le serveur", function()
		local READY = Shield.newGuard(TUNING.shield, 0)

		T.it("ouvre la même fenêtre que la simulation, pour le modèle qui l'a ouverte", function()
			local window = Counter.window(100, SLOT, MOVE, "modèle")
			T.expect(not Counter.isOpen(window, 100 + MOVE.startup - 0.1, "modèle"), "préparation")
			T.expect(Counter.isOpen(window, 100 + MOVE.startup, "modèle"))
			T.expect(Counter.isOpen(window, 100 + LAST, "modèle"))
			T.expect(not Counter.isOpen(window, 100 + LAST + 0.1, "modèle"), "récupération")
			T.expect(not Counter.isOpen(window, 110, "autre modèle"), "réapparu entre-temps")
			T.expect(not Counter.isOpen(nil, 110, "modèle"))
		end)

		T.it("annoncé à la limite de la tolérance, il n'encaisse pas plus tôt ni plus souvent", function()
			local total = Moves.duration(MOVE)
			-- Dix annonces, chacune aussi tôt que le serveur l'accepte après la précédente
			local announced, from = 0, 0
			local previousEnd = Counter.window(from, SLOT, MOVE, "m").to
			for _ = 1, 10 do
				announced += total - TOLERANCE
				T.expect(HitValidation.checkStart(CHUD.moves, SLOT, SLOT, total - TOLERANCE), "accepté")
				local earliest = HitValidation.counterEarliest(READY, CHUD.moves, SLOT, SLOT, from)
				from = math.max(announced, earliest)
				local window = Counter.window(from, SLOT, MOVE, "m")
				T.expectEqual(window.from - previousEnd, MOVE.recovery + MOVE.startup, "l'ouverture reste entière")
				previousEnd = window.to
			end
			T.expect(not HitValidation.checkStart(CHUD.moves, SLOT, SLOT, total - TOLERANCE - 1), "plus tôt : refusé")
		end)

		T.it("n'attend rien quand il remplace le spécial neutre pressé juste avant", function()
			T.expect(HitValidation.checkStart(CHUD.moves, SLOT, Slots.SpecialNeutral, 1))
			T.expectEqual(HitValidation.counterEarliest(READY, CHUD.moves, SLOT, Slots.SpecialNeutral, 99), -math.huge)
		end)

		T.it("refuse un contre étourdi, bouclier cassé, derrière le bouclier ou au rebord", function()
			local function check(changes: { [string]: any }, now: number, onLedge: boolean?)
				local guard = table.clone(READY)
				for key, value in changes do
					guard[key] = value
				end
				return HitValidation.checkCounter(guard, now, onLedge == true)
			end
			T.expect(check({}, 100), "libre : accepté")
			local ok, reason = check({ stunnedUntil = 200 }, 200 - TOLERANCE - 1)
			T.expectEqual(ok, false)
			T.expectEqual(reason, Reasons.ShieldStunned)
			T.expect(check({ stunnedUntil = 200 }, 200 - TOLERANCE), "à la tolérance")
			ok, reason = check({ brokenUntil = 200 }, 100)
			T.expectEqual(ok, false)
			T.expectEqual(reason, Reasons.ShieldBroken)
			ok, reason = check({ up = true }, 100)
			T.expectEqual(ok, false)
			T.expectEqual(reason, Reasons.Shielding)
			ok, reason = check({}, 100, true)
			T.expectEqual(ok, false)
			T.expectEqual(reason, Reasons.OnLedge)
			-- Accepté dans la tolérance, il ne protège pas pendant l'étourdissement
			local guard = table.clone(READY)
			guard.stunnedUntil = 200
			T.expectEqual(HitValidation.counterEarliest(guard, CHUD.moves, SLOT, nil, 0), 200)
		end)

		T.it("donne à la riposte sa durée et ses zones, pour ce que le serveur juge ensuite", function()
			local kit = Counter.kitDuring(CHUD.moves, SLOT, true)
			T.expectEqual(kit[SLOT], RIPOSTE)
			T.expectEqual(kit.TiltForward, CHUD.moves.TiltForward)
			T.expectEqual(Counter.kitDuring(CHUD.moves, SLOT, true), kit, "en cache")
			T.expectEqual(Counter.kitDuring(CHUD.moves, SLOT, false), CHUD.moves)
			local total = Moves.duration(RIPOSTE)
			T.expect(not HitValidation.checkStart(kit, SLOT, SLOT, total - TOLERANCE - 1), "riposte en cours")
			T.expect(HitValidation.checkStart(kit, SLOT, SLOT, total))
			local ok, reason = HitValidation.checkHit(MOVE, 1, 10, 1, 0, 0, 2, 0, Hitboxes.hurtbox(NOVICE.hurtboxes))
			T.expectEqual(ok, false, "un contre ne porte aucun coup")
			T.expectEqual(reason, Reasons.UnknownHitbox)
		end)

		T.it("s'annonce aux autres clients : fenêtre, puis riposte intangible", function()
			local text = Counter.announcement(SLOT, 8)
			local slot, suffix = string.match("12:" .. text, "^%d+:([^:]+):?(.*)$")
			T.expectEqual(slot, SLOT)
			T.expectEqual(Counter.parseSuffix(suffix), 8)
			T.expectEqual(Counter.parseSuffix("Charge"), nil)
			T.expectEqual(Counter.parseSuffix(nil), nil)
			local function status(ending: string?, ticks: number): string
				local countering, intangible = Counter.remoteStatus(CHUD.moves, SLOT, ending, ticks)
				return tostring(countering) .. "," .. tostring(intangible)
			end
			T.expectEqual(status("", MOVE.startup - 1), "false,false")
			T.expectEqual(status("", MOVE.startup), "true,false")
			T.expectEqual(status("", LAST), "false,false")
			T.expectEqual(status(suffix, 0), "false,true")
			T.expectEqual(status(suffix, 8 + RIPOSTE.startup + RIPOSTE.active), "false,false")
			local countering = Counter.remoteStatus(NOVICE.moves, SLOT, "", 10)
			T.expectEqual(countering, false, "la bombe du Novice n'est pas un contre")
		end)
	end)
end
