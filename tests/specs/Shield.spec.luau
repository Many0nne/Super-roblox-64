-- Vérifie le bouclier : coup bloqué (Shared.Combat.Shield.block), réserve vue par le serveur (Guard), validation
-- d'un bouclier annoncé (HitValidation.checkShield), et la simulation du combattant qui le tient
-- (Shared.Combat.Fighter) : levé au sol seulement, usure, recharge, baisse, saut depuis le bouclier, figement et
-- poussée d'un coup bloqué, casse et étourdissement.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Shield = loader:require("src/shared/Combat/Shield")
	local ShieldConfig = loader:require("src/shared/ShieldConfig")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local MOVES = NOVICE.moves
	local STAGE = Stages.Main
	local States = Fighter.States
	local TUNING = CombatConfig.TUNING
	local STATS = TUNING.shield
	local Reasons = HitValidation.Reasons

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
	local SHIELD = input({ shield = true })

	-- Cette méthode permet d'avancer un combattant de plusieurs ticks avec les mêmes entrées lorsqu'un test rejoue
	-- un scénario ; `onTick` reçoit l'état après chaque tick.
	local function run(state, held, ticks: number, onTick: ((any, number) -> ())?)
		for index = 1, ticks do
			state = Fighter.step(state, held, NOVICE, STAGE)
			if onTick then
				onTick(state, index)
			end
		end
		return state
	end

	-- Cette méthode permet d'avancer un combattant jusqu'à ce qu'une condition soit vraie lorsqu'un test attend un
	-- événement ; retourne l'état et le nombre de ticks, et échoue après `limit` ticks.
	local function runUntil(state, held, condition: (any) -> boolean, limit: number?)
		for index = 1, limit or 2000 do
			state = Fighter.step(state, held, NOVICE, STAGE)
			if condition(state) then
				return state, index
			end
		end
		error("condition jamais atteinte", 2)
	end

	-- Cette méthode permet de créer un combattant au repos au milieu du sol lorsqu'un test démarre un scénario.
	local function standing()
		return run(Fighter.newState(0, 0, 1, NOVICE, STAGE), NEUTRAL, 1)
	end

	-- Cette méthode permet de créer un combattant qui tient son bouclier depuis quelques ticks lorsqu'un test le
	-- frappe ou le relâche.
	local function shielding()
		return run(standing(), SHIELD, 5)
	end

	local DIRECT = MOVES.GroundNeutral.hit
	local HEAVY = MOVES.TiltForward.hit

	T.describe("Shield : coup bloqué", function()
		T.it("retire les dégâts multipliés de la réserve, pousse à l'opposé de l'attaquant et fige", function()
			local block = Shield.block(HEAVY, STATS.max, 1, TUNING)
			T.expect(not block.broken)
			T.expectNear(block.shield, STATS.max - HEAVY.damage * STATS.damageScale)
			T.expectNear(block.vx, STATS.pushBase + STATS.pushPerDamage * HEAVY.damage)
			T.expectEqual(block.stun, math.floor(STATS.stunBase + STATS.stunPerDamage * HEAVY.damage + 0.5))
			T.expectEqual(block.hitlag, 9, "13 points")
			T.expectNear(Shield.block(HEAVY, STATS.max, -1, TUNING).vx, -block.vx, 1e-9, "poussé de l'autre côté")
			T.expect(
				Shield.block(HEAVY, STATS.max, 1, TUNING).vx > Shield.block(DIRECT, STATS.max, 1, TUNING).vx,
				"un coup plus fort pousse plus loin"
			)
		end)

		T.it("casse le bouclier quand la réserve tombe à zéro : étourdissement de casse, sans poussée", function()
			local block = Shield.block(HEAVY, HEAVY.damage * STATS.damageScale, 1, TUNING)
			T.expect(block.broken)
			T.expectEqual(block.shield, 0)
			T.expectEqual(block.stun, STATS.breakStun)
			T.expectEqual(block.vx, 0)
		end)

		T.it("donne une bulle qui suit la réserve, bornée", function()
			T.expectNear(Shield.radius(STATS.max, STATS), ShieldConfig.BUBBLE_MAX_RADIUS)
			T.expectNear(Shield.radius(0, STATS), ShieldConfig.BUBBLE_MIN_RADIUS)
			T.expectNear(Shield.radius(-5, STATS), ShieldConfig.BUBBLE_MIN_RADIUS)
			T.expect(Shield.radius(STATS.max / 2, STATS) < ShieldConfig.BUBBLE_MAX_RADIUS)
			T.expect(Shield.radius(STATS.max / 2, STATS) > ShieldConfig.BUBBLE_MIN_RADIUS)
		end)

		T.it("lit une annonce de bouclier écrite par le serveur", function()
			local kind, value = Shield.parseAnnouncement("12:up:37.50")
			T.expectEqual(kind, ShieldConfig.KIND_UP)
			T.expectNear(value :: number, 37.5)
			T.expectEqual(Shield.parseAnnouncement(""), nil)
			T.expectEqual(Shield.parseAnnouncement("12:up"), nil)
			T.expectEqual(Shield.parseAnnouncement(nil), nil)
		end)

		T.it("garde le réglage retenu par l'utilisateur le 2026-12-06 (préréglage A, équilibré)", function()
			T.expectEqual(STATS, ShieldConfig.STATS)
			T.expectEqual(STATS.max, 50)
			T.expectEqual(STATS.holdDrain, 0.12)
			T.expectEqual(STATS.regen, 0.08)
			T.expectEqual(STATS.damageScale, 1.2)
			T.expectEqual(STATS.breakStun, 150)
			T.expectEqual(STATS.breakRefill, 0.5)
			T.expectEqual(STATS.dropLag, 8)
		end)
	end)

	T.describe("Shield : réserve vue par le serveur", function()
		T.it("s'use levée, se recharge baissée, sans dépasser le plein", function()
			local guard = Shield.newGuard(STATS, 0)
			guard.up = true
			guard = Shield.advance(guard, 100, STATS)
			T.expectNear(guard.reserve, STATS.max - 100 * STATS.holdDrain)
			guard.up = false
			guard = Shield.advance(guard, 150, STATS)
			T.expectNear(guard.reserve, STATS.max - 100 * STATS.holdDrain + 50 * STATS.regen)
			guard = Shield.advance(guard, 100000, STATS)
			T.expectNear(guard.reserve, STATS.max)
		end)

		T.it("casse un bouclier tenu trop longtemps, même si le client ne l'a jamais baissé", function()
			local guard = Shield.newGuard(STATS, 0)
			guard.up = true
			local emptyAt = STATS.max / STATS.holdDrain
			guard = Shield.advance(guard, emptyAt + 10, STATS)
			T.expect(not guard.up, "bouclier tombé")
			T.expectEqual(guard.reserve, 0)
			T.expectNear(guard.brokenUntil, emptyAt + STATS.breakStun)
			local ok, reason = HitValidation.checkShield(guard, guard.at, MOVES, nil, 0)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.ShieldBroken)
			-- Après l'étourdissement, la réserve repart à la part prévue, puis se recharge
			guard = Shield.advance(guard, guard.brokenUntil + 10, STATS)
			T.expectNear(guard.reserve, STATS.max * STATS.breakRefill + 10 * STATS.regen)
			T.expect(HitValidation.checkShield(guard, guard.at, MOVES, nil, 0), "relevable après la casse")
		end)

		T.it("refuse un bouclier levé pendant un coup, une éjection reçue ou avec une réserve vide", function()
			local guard = Shield.newGuard(STATS, 0)
			guard = Shield.advance(guard, 10, STATS)
			T.expect(HitValidation.checkShield(guard, 10, MOVES, nil, 0), "au repos")
			local duration = MOVES.TiltForward.startup + MOVES.TiltForward.active + MOVES.TiltForward.recovery
			local tolerance = CombatConfig.START_TOLERANCE_TICKS
			local ok, reason = HitValidation.checkShield(guard, 10, MOVES, "TiltForward", duration - tolerance - 1)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.ShieldBusy)
			T.expect(HitValidation.checkShield(guard, 10, MOVES, "TiltForward", duration), "coup terminé")

			guard.stunnedUntil = 40
			ok, reason = HitValidation.checkShield(guard, 10, MOVES, nil, 0)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.ShieldStunned)
			T.expect(HitValidation.checkShield(guard, 40 - tolerance, MOVES, nil, 0), "à la tolérance")

			local empty = Shield.newGuard(STATS, 0)
			empty.reserve = 0
			ok, reason = HitValidation.checkShield(empty, 0, MOVES, nil, 0)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.ShieldEmpty)
		end)
	end)

	T.describe("Fighter : bouclier", function()
		T.it("lève le bouclier au sol, immobile, et pas en l'air", function()
			local state = run(standing(), SHIELD, 2)
			T.expectEqual(state.name, States.Shield)
			T.expect(Fighter.isShielding(state))
			-- En courant, il s'arrête en glissant
			local running = run(standing(), input({ moveX = 1, run = true }), 30)
			local x = running.body.x
			local stopped = runUntil(running, SHIELD, function(s)
				return s.body.vx == 0
			end)
			T.expectEqual(stopped.name, States.Shield)
			T.expect(stopped.body.x - x < 4, "glisse courte")
			-- En l'air : rien
			local air = runUntil(standing(), input({ jump = true }), function(s)
				return not s.body.grounded
			end)
			air = run(air, input({ jump = true, shield = true }), 5)
			T.expect(not air.body.grounded)
			T.expect(not Fighter.isShielding(air), "pas de bouclier en l'air")
		end)

		T.it("use la réserve bouclier levé et la recharge baissé", function()
			local state = run(standing(), SHIELD, 60)
			T.expectNear(state.shield, STATS.max - 60 * STATS.holdDrain, 1e-6)
			local low = state.shield
			state = run(state, NEUTRAL, 60)
			T.expectNear(state.shield, low + 60 * STATS.regen, 1e-6)
			state = run(state, NEUTRAL, 2000)
			T.expectEqual(state.shield, STATS.max)
		end)

		T.it("baisse le bouclier au relâchement : ni action ni protection pendant la baisse", function()
			local state = shielding()
			local dropTicks = 0
			state = run(state, input({ attack = true }), STATS.dropLag, function(s)
				if s.name == States.ShieldDrop then
					dropTicks += 1
				end
				T.expect(s.moveId == nil, "aucun coup pendant la baisse")
				T.expect(not Fighter.isShielding(s), "aucune protection pendant la baisse")
			end)
			T.expectEqual(dropTicks, STATS.dropLag)
			-- Le coup ne part qu'une fois le bouclier baissé, sur un nouvel appui
			state = run(state, NEUTRAL, 1)
			state = run(state, input({ attack = true }), 1)
			T.expectEqual(state.name, States.Attack)
		end)

		T.it("n'attaque pas derrière le bouclier : bouclier + attaque donne la saisie (issue #30)", function()
			local state = run(shielding(), input({ shield = true, attack = true }), 1)
			T.expectEqual(state.name, States.Grab)
			T.expectEqual(state.moveId, "Grab")
			T.expect(not Fighter.isShielding(state), "bouclier tombé")
		end)

		T.it("saute depuis le bouclier sans passer par la baisse", function()
			local state = shielding()
			state = run(state, input({ shield = true, jump = true }), 1)
			T.expect(not Fighter.isShielding(state), "bouclier tombé")
			T.expect(state.name ~= States.ShieldDrop, "pas de baisse")
			local airborne = runUntil(state, input({ shield = true, jump = true }), function(s)
				return not s.body.grounded
			end, 10)
			T.expect(airborne.body.vy > 0, "le saut est parti")
		end)

		T.it("casse quand la réserve se vide en le tenant : étourdi au sol, puis réserve à moitié", function()
			local holdTicks = math.ceil(STATS.max / STATS.holdDrain)
			local state, ticks = runUntil(standing(), SHIELD, function(s)
				return s.name == States.ShieldBreak
			end)
			T.expect(math.abs(ticks - holdTicks) <= 2, "cassé au bout de la réserve")
			T.expectEqual(state.shield, 0)
			local broken = 0
			state = runUntil(state, input({ shield = true, attack = true, moveX = 1 }), function(s)
				if s.name == States.ShieldBreak then
					broken += 1
					T.expect(s.body.grounded and s.body.vx == 0, "reste sur place")
					return false
				end
				return true
			end)
			T.expectEqual(broken + 1, STATS.breakStun, "étourdi le temps prévu")
			T.expect(math.abs(state.shield - STATS.max * STATS.breakRefill) < 1, "réserve rendue à moitié")
		end)

		T.it("encaisse un coup bloqué : arrêt sur image, poussée, figement, sans dégâts ni éjection", function()
			local state = shielding()
			local block = Shield.block(HEAVY, state.shield, 1, TUNING)
			state = Fighter.applyBlock(state, block)
			T.expectEqual(state.name, States.ShieldStun)
			T.expectEqual(state.hitstun, 0)
			T.expect(state.pending == nil, "aucune éjection")
			local x = state.body.x
			-- Figé pendant l'arrêt sur image
			state = run(state, SHIELD, block.hitlag)
			T.expectEqual(state.body.x, x)
			local stunTicks = 0
			state = runUntil(state, SHIELD, function(s)
				if s.name == States.ShieldStun then
					stunTicks += 1
					return false
				end
				return true
			end)
			T.expectEqual(stunTicks, block.stun)
			T.expect(state.body.x > x, "poussé à l'opposé de l'attaquant")
			T.expect(state.body.x - x < 3, "poussée légère")
			T.expectEqual(state.name, States.Shield, "bouclier toujours levé")
		end)

		T.it("casse sous un coup qui vide la réserve, puis se fait éjecter normalement si touché", function()
			local state = shielding()
			state.shield = 1
			local block = Shield.block(HEAVY, state.shield, 1, TUNING)
			state = Fighter.applyBlock(state, block)
			T.expectEqual(state.name, States.ShieldBreak)
			state = run(state, NEUTRAL, block.hitlag + 10)
			T.expectEqual(state.name, States.ShieldBreak)
			-- Touché pendant l'étourdissement : éjecté, et il en sort avec la réserve rendue
			state = Fighter.applyHit(state, blow(10, 20, 20))
			T.expectEqual(state.shieldBreak, 0)
			T.expectNear(state.shield, STATS.max * STATS.breakRefill)
		end)

		T.it("lâche le bouclier s'il glisse hors du bord", function()
			local edge = STAGE.platforms[1].rect.right
			local state = run(Fighter.newState(edge + 0.3, 0, 1, NOVICE, STAGE), NEUTRAL, 1)
			state = Fighter.applyBlock(state, Shield.block(HEAVY, STATS.max, 1, TUNING))
			state = runUntil(state, SHIELD, function(s)
				return not s.body.grounded
			end, 60)
			T.expect(not Fighter.isShielding(state), "bouclier lâché en tombant")
		end)
	end)
end
