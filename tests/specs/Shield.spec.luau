-- Vérifie le bouclier (issue #146, règles de la référence) : coup bloqué, usure et recharge, bulle et ce qui en dépasse
-- (Shared.Combat.Shield), garde vue par le serveur, et simulation du combattant qui le tient (Shared.Combat.Fighter) : levée, baisse,
-- sorties, figement, casse. Le serveur entier est dans ShieldServer.spec.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local DownConfig = loader:require("src/shared/DownConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Projectile = loader:require("src/shared/Combat/Projectile")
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
	local Outcomes = Shield.Outcomes

	-- Plateforme traversable du stage
	local LOW, LOW_X
	for _, platform in STAGE.platforms do
		if platform.passThrough and not LOW then
			LOW, LOW_X = platform.rect, (platform.rect.left + platform.rect.right) / 2
		end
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

	-- Cette méthode permet de créer un combattant au repos au milieu du sol, ou en `x`, `y`, lorsqu'un test démarre un scénario.
	local function standing(x: number?, y: number?)
		return run(Fighter.newState(x or 0, y or 0, 1, NOVICE, STAGE), NEUTRAL, 1)
	end

	-- Cette méthode permet de créer un combattant qui tient son bouclier depuis `ticks` ticks (10 par défaut).
	local function shielding(ticks: number?)
		return run(standing(), SHIELD, ticks or 10)
	end

	-- Cette méthode permet de compter les ticks passés dans chaque état jusqu'à ce qu'il soit libre.
	local function tally(state, inputs: (number, any) -> any)
		local counts = {}
		for tick = 1, 2000 do
			state = Fighter.step(state, inputs(tick, state), NOVICE, STAGE)
			if state.shieldBreak == 0 and state.name == States.Idle then
				return counts, state, tick
			end
			counts[state.name] = (counts[state.name] or 0) + 1
		end
		error("jamais libre", 2)
	end

	local DIRECT = MOVES.GroundNeutral.hit
	local HEAVY = MOVES.TiltForward.hit

	T.describe("Shield : coup bloqué", function()
		T.it("reprend les valeurs de la référence", function()
			T.expectEqual(STATS, ShieldConfig.STATS)
			local expected = {
				max = 55,
				drainTicks = 16,
				regenTicks = 10,
				stunBase = 4,
				stunPerDamage = 1.62,
				entryTicks = 3,
				coverTicks = 8,
				dropLag = 11,
				breakReserve = 30,
				dizzyBase = 400,
				dizzyMin = 90,
				mashTicks = 4,
			}
			for name, value in expected do
				T.expectEqual(STATS[name], value, name)
			end
			-- 70 et 2 unités par image ; bulle de 260 unités, taille du modèle comprise
			T.expectNear(STATS.breakSpeed, 48.86, 0.01)
			T.expectNear(STATS.pushPerTick, 1.396, 0.001)
			T.expectNear(ShieldConfig.BUBBLE.radius, 3.388, 0.001)
		end)

		T.it(
			"retire ses dégâts, fige 4 + 1,62 × dégâts et pousse d'autant, à l'opposé de l'attaquant",
			function()
				for damage, stun in { [2] = 8, [10] = 21, [13] = 26, [17] = 32, [19] = 35 } do
					local block = Shield.block({ damage = damage, push = HEAVY.push }, STATS.max, 1, TUNING)
					T.expectEqual(block.stun, stun, damage .. " points")
					T.expectNear(block.shield, STATS.max - damage)
					T.expectNear(block.vx, (4 + 1.62 * damage) * STATS.pushPerTick)
					T.expect(not block.broken)
				end
				local block = Shield.block(HEAVY, STATS.max, 1, TUNING)
				T.expectEqual(block.hitlag, 9, "la pause commune")
				T.expectNear(
					Shield.block(HEAVY, STATS.max, -1, TUNING).vx,
					-block.vx,
					1e-9,
					"poussé de l'autre côté"
				)
				T.expectNear(
					Shield.block(MOVES.DashAttack.hit, 55, 1, TUNING).shield,
					55 - 13,
					1e-9,
					"un point en plus"
				)
			end
		)

		T.it("casse à zéro, sans recul : sonné 490 ticks moins le pourcentage, 90 au moins", function()
			for percent, ticks in { [0] = 490, [50] = 440, [150] = 340, [399] = 91, [400] = 90, [999] = 90 } do
				local block = Shield.block(HEAVY, HEAVY.damage, 1, TUNING, percent)
				T.expect(block.broken)
				T.expectEqual(block.stun, ticks, percent .. " %")
				T.expectEqual(block.shield, STATS.breakReserve)
				T.expectEqual(block.vx, 0)
			end
			T.expect(not Shield.block(HEAVY, HEAVY.damage + 1, 1, TUNING).broken, "un point reste")
		end)

		T.it("lit une annonce écrite par le serveur, et la fait vivre", function()
			local kind, value, _, more = Shield.parseAnnouncement("12:up:37.50:35")
			T.expectEqual(kind, ShieldConfig.KIND_UP)
			T.expectNear(value :: number, 37.5)
			T.expectEqual(more, 35)
			for _, wrong in { "", "12:up", "up:3:4" } do
				T.expectEqual(Shield.parseAnnouncement(wrong), nil)
			end
			T.expectEqual(Shield.parseAnnouncement(nil), nil)
			-- Rien ne s'use pendant le figement ; ensuite, un point tous les 16 ticks, au moment où il tombe chez son auteur
			local held = 5
			local announced = Shield.announcedReserve(40, held, STATS)
			for elapsed, reserve in { [0] = 40, [35] = 40, [45] = 40, [46] = 39, [61] = 39, [62] = 38 } do
				local _, shown, frozen = Shield.shown(ShieldConfig.KIND_UP, announced, 35, elapsed, STATS)
				T.expectEqual(shown, reserve, "après " .. elapsed)
				T.expectEqual(frozen, math.max(35 - elapsed, 0))
			end
			local broken, left, dizzyIn = Shield.shown(ShieldConfig.KIND_BREAK, 600, 110, 100, STATS)
			T.expectEqual(broken, ShieldConfig.KIND_BREAK)
			T.expectEqual(left, 500)
			T.expectEqual(dizzyIn, 10)
			T.expectEqual(Shield.shown(ShieldConfig.KIND_BREAK, 600, 110, 600, STATS), nil, "finie")
		end)
	end)

	T.describe("Shield : bulle et ce qui en dépasse", function()
		-- Cette méthode permet de savoir sous quelle réserve une boîte, penchée ou non, dépasse de la bulle d'un combattant aux pieds en 0, 0.
		local function threshold(rect, facing: number): number
			local x, y = (rect.left + rect.right) / 2, (rect.bottom + rect.top) / 2
			local tilt = rect.tilt
				or {
					cos = 1,
					sin = 0,
					halfWidth = (rect.right - rect.left) / 2,
					halfHeight = (rect.top - rect.bottom) / 2,
				}
			for reserve = STATS.max, 1, -1 do
				local bubble = Shield.bubble(0, 0, facing, reserve, STATS)
				for _, side in { -1, 1 } do
					for _, up in { -1, 1 } do
						local u, v = side * tilt.halfWidth, up * tilt.halfHeight
						local cx, cy = x + u * tilt.cos - v * tilt.sin, y + u * tilt.sin + v * tilt.cos
						if (cx - bubble.x) ^ 2 + (cy - bubble.y) ^ 2 > bubble.radius ^ 2 then
							return reserve
						end
					end
				end
			end
			return 0
		end

		T.it("suit la réserve : 3,39 studs pleine, 2,82 à 41 points, 2,39 à 30, 35 % du rayon vide", function()
			for reserve, radius in { [55] = 3.39, [41] = 2.83, [30] = 2.39, [15] = 1.79 } do
				T.expectNear(Shield.radius(reserve, STATS), radius, 0.01, reserve .. " points")
			end
			T.expectNear(Shield.radius(0, STATS), ShieldConfig.BUBBLE.radius * 0.35)
			T.expectNear(Shield.radius(-5, STATS), ShieldConfig.BUBBLE.radius * 0.35)
			local right, left = Shield.bubble(3, 1, 1, 55, STATS), Shield.bubble(3, 1, -1, 55, STATS)
			T.expectNear(right.x - 3, 0.391, 0.001, "un peu devant lui")
			T.expectNear(left.x - 3, -0.391, 0.001)
			T.expectNear(right.y - 1, 2.541, 0.001)
		end)

		T.it(
			"contient tout le corps en garde quand elle est pleine, puis laisse sortir les jambes, puis la tête",
			function()
				-- Réserves (points) sous lesquelles sortent la première jambe, l'autre, puis la tête ; la référence : 41, 35, 30
				local expected = { Novice = { 48, 41, 25 }, Chud = { 50, 43, 32 } }
				for id, wanted in expected do
					for _, facing in { 1, -1 } do
						local box = Hitboxes.hurtbox(Characters[id].hurtboxes, Hitboxes.Postures.Guarding, facing)
						local rects = Hitboxes.hurtRects(0, 0, box)
						T.expectEqual(#rects, 10, "dix boîtes, bras compris")
						local legs = { threshold(rects[8], facing), threshold(rects[10], facing) }
						table.sort(legs)
						local text = string.format(
							"%s : jambes %d et %d, tête %d",
							id,
							legs[2],
							legs[1],
							threshold(rects[2], facing)
						)
						T.expectNear(legs[2], wanted[1], 1, text)
						T.expectNear(legs[1], wanted[2], 1, text)
						T.expectNear(threshold(rects[2], facing), wanted[3], 1, text)
						for index, rect in rects do
							T.expect(
								threshold(rect, facing) <= 51,
								id .. " : boîte " .. index .. " sort d'une bulle presque pleine"
							)
						end
					end
				end
			end
		)

		T.it("suit le geste : la garde tenue, puis le corps tassé pendant un figement", function()
			local state = run(standing(), SHIELD, 20)
			local guard = Fighter.hurtbox(state, NOVICE)
			T.expectEqual(guard, Hitboxes.hurtbox(NOVICE.hurtboxes, "Guarding", 1))
			state = Fighter.applyBlock(state, Shield.block(HEAVY, state.shield, 1, TUNING))
			T.expectEqual(Fighter.hurtbox(state, NOVICE), Hitboxes.hurtbox(NOVICE.hurtboxes, "Blocking", 1))
			T.expect(Fighter.hurtbox(state, NOVICE).right < guard.right - 0.3, "rejeté en arrière")
		end)

		T.it("bloque tout ce qui la touche, même ce qui touche aussi le corps ; sinon le corps seul compte", function()
			local box = Hitboxes.hurtbox(NOVICE.hurtboxes, Hitboxes.Postures.Guarding, 1)
			local rects = Hitboxes.hurtRects(0, 0, box)
			-- Cette méthode permet de placer une petite zone ronde.
			local function zone(x: number, y: number, radius: number)
				return { shape = "circle", x = x, y = y, radius = radius, halfWidth = 0, halfHeight = 0 }
			end
			local foot, chest, far = zone(-0.9, 0.05, 0.15), zone(-1.5, 2, 0.8), zone(-9, 0, 1)
			local full = Shield.bubble(0, 0, 1, 55, STATS)
			local worn = Shield.bubble(0, 0, 1, 20, STATS)
			T.expectEqual(Shield.judge({ foot }, rects, full), Outcomes.Blocked)
			T.expectEqual(Shield.judge({ foot }, rects, worn), Outcomes.Struck, "le pied dépasse")
			T.expectEqual(Shield.judge({ foot }, rects, nil), Outcomes.Struck, "sans bouclier")
			local outcome, rank = Shield.judge({ foot, chest }, rects, worn)
			T.expectEqual(outcome, Outcomes.Blocked, "une seule zone sur la bulle suffit")
			T.expectEqual(rank, 2)
			T.expectEqual(Shield.judge({ far }, rects, worn), nil)
			T.expect(Shield.pierces({ foot }, rects, worn))
			T.expect(not Shield.pierces({ foot, chest }, rects, worn))
			T.expect(not Shield.pierces({ far }, rects, worn), "hors de portée : le doute profite au bouclier")
			-- À moins de PIERCE_MARGIN de la bulle, l'attaquant voit un coup porté, le serveur le bloque
			local gap = math.sqrt((-0.9 - worn.x) ^ 2 + (0.05 - worn.y) ^ 2) - worn.radius - 0.05
			T.expectEqual(Shield.judge({ zone(-0.9, 0.05, gap) }, rects, worn), Outcomes.Struck)
			T.expect(not Shield.pierces({ zone(-0.9, 0.05, gap) }, rects, worn), "au ras de la bulle")
		end)

		T.it("se touche par une boule, pas un cube : la zone d'un membre ne l'atteint pas par ses coins", function()
			local bubble = Shield.bubble(0, 0, 1, 55, STATS)
			local reach = (bubble.radius + 1) / math.sqrt(2)
			local function cube(offset: number)
				local x, y = bubble.x - reach - offset, bubble.y + reach + offset
				return { shape = "cube", x = x, y = y, radius = 1, margin = 0, halfWidth = 0, halfHeight = 0 }
			end
			T.expectEqual(Shield.judge({ cube(-0.01) }, {}, bubble), Outcomes.Blocked)
			T.expectEqual(Shield.judge({ cube(0.01) }, {}, bubble), nil)
			T.expect(Hitboxes.crosses(cube(0.1), bubble), "un cube y toucherait par le coin")
		end)

		T.it(
			"juge un coup au tick où il a touché, et à la tolérance d'un coup porté autour de l'horloge du serveur",
			function()
				-- Zone qui monte : elle passe sur la bulle, puis au-dessus de la tête, qui dépasse
				local path = {}
				for tick = 1, 20 do
					path[tick] = { 0, 2.5 + tick * 0.2 }
				end
				local hitbox = { shape = "cube", x = 0, y = 2.5, radius = 0.1, from = 11, to = 30, path = path }
				local move =
					{ id = "TiltForward", startup = 10, active = 20, recovery = 5, hitboxes = { hitbox }, hit = HEAVY }
				local bubble = { shape = "circle", x = 0, y = 2.5, radius = 1.5, halfWidth = 0, halfHeight = 0 }
				local rects = { { left = -1, right = 1, bottom = 0, top = 5 } }
				local function pierced(tick: unknown, clock: number, onGround: boolean): boolean
					return Shield.isPierced({
						move = move,
						hitbox = 1,
						tick = tick,
						clock = clock,
						x = 0,
						y = 0,
						facing = 1,
						onGround = onGround,
					}, rects, bubble)
				end
				T.expect(not pierced(14, 14, false), "encore sur la bulle")
				T.expect(pierced(20, 20, false), "au-dessus")
				T.expect(pierced(20, 14, false), "annonce vue six ticks trop tôt")
				T.expect(not pierced(30, 5, false), "trop loin de l'horloge : ramené au tick 17, sur la bulle")
				T.expect(not pierced(nil, 14, false), "sans tick, celui du serveur")
				T.expect(not pierced(0 / 0, 14, false))
				-- Au sol, il était déjà passé sur la bulle : bloqué à ce moment-là, quoi qu'annonce le client
				T.expect(not pierced(20, 20, true), "il avait touché la bulle avant")
			end
		)

		T.it("arrête la fusée et l'explosion au ras de la bulle", function()
			local Explosion = loader:require("src/shared/Combat/Explosion")
			local bubble = Shield.bubble(10, 0, -1, 55, STATS)
			local rects = Hitboxes.hurtRects(10, 0, Hitboxes.hurtbox(NOVICE.hurtboxes, "Guarding", -1))
			local rocket = Projectile.spawn(MOVES.SpecialNeutral.projectile, 0, 0, 1)
			rocket.x = bubble.x - bubble.radius - rocket.def.halfWidth + 0.1
			T.expect(not Projectile.meets(rocket, rects), "pas encore le corps")
			T.expect(Projectile.meets(rocket, rects, bubble))
			local x = bubble.x - bubble.radius - 1
			T.expect(not Explosion.reaches(x, bubble.y, 0.9, rects, nil, bubble))
			T.expect(Explosion.reaches(x, bubble.y, 1.1, rects, nil, bubble))
		end)

		T.it("ramène la place annoncée d'un attaquant près de ce que voit le serveur", function()
			T.expectNear(Shield.seenOffset(-3, -4, -3.5, 2.5), -3, 1e-9, "plausible")
			T.expectNear(Shield.seenOffset(9, -4, -3.5, 2.5), -1, 1e-9, "trop près")
			T.expectNear(Shield.seenOffset(-20, -4, -3.5, 2.5), -6.5, 1e-9, "trop loin")
			T.expectNear(Shield.seenOffset(nil, -4, -3.5, 2.5), -3.5, 1e-9, "rien d'annoncé")
			T.expectNear(Shield.seenOffset(0 / 0, -4, -3.5, 2.5), -3.5, 1e-9)
		end)
	end)

	T.describe("Shield : garde vue par le serveur", function()
		-- Cette méthode permet de monter une garde levée depuis l'heure 0.
		local function raised()
			local guard = Shield.newGuard(STATS, 0)
			Shield.raise(guard)
			return guard
		end

		T.it("perd un point tous les 16 ticks tenus et en regagne un tous les 10, sans dépasser le plein", function()
			local guard = raised()
			for now, reserve in { [15] = 55, [16] = 54, [31] = 54, [32] = 53, [160] = 45 } do
				T.expectEqual(Shield.advance(guard, now, STATS).reserve, reserve, "tick " .. now)
			end
			guard = Shield.advance(guard, 160, STATS)
			Shield.lower(guard)
			T.expectEqual(Shield.advance(guard, 169, STATS).reserve, 45)
			T.expectEqual(Shield.advance(guard, 170, STATS).reserve, 46)
			T.expectEqual(Shield.advance(guard, 99999, STATS).reserve, 55)
			-- Relevé, le compte repart : moins de 16 ticks tenus ne coûtent rien
			guard = Shield.advance(guard, 165, STATS)
			Shield.raise(guard)
			T.expectEqual(Shield.advance(guard, 180, STATS).reserve, 45)
		end)

		T.it("ne s'use pas pendant un figement", function()
			local guard = Shield.advance(raised(), 10, STATS)
			local block = Shield.block(HEAVY, guard.reserve, 1, TUNING)
			Shield.freeze(guard, block)
			local thawed = 10 + block.hitlag + block.stun
			T.expectEqual(guard.frozenUntil, thawed)
			T.expectEqual(Shield.advance(guard, thawed + 5, STATS).reserve, 55 - 13)
			T.expectEqual(Shield.advance(guard, thawed + 6, STATS).reserve, 55 - 14, "10 ticks avant, 6 après")
		end)

		T.it("retient quand elle s'est vidée, et laisse un point à celui qui la lâche à temps", function()
			local guard = Shield.advance(raised(), 879, STATS)
			T.expectEqual(guard.reserve, 1)
			T.expectEqual(guard.emptyAt, nil)
			guard = Shield.advance(guard, 884, STATS)
			T.expectEqual(guard.emptyAt, 880)
			T.expect(guard.up, "au serveur de la casser")
			Shield.lower(guard)
			T.expectEqual(guard.reserve, 1)
			T.expectEqual(guard.emptyAt, nil)
		end)

		T.it("suit le déroulé d'une casse, que les appuis écourtent à un rythme humain", function()
			local guard = Shield.advance(raised(), 100, STATS)
			Shield.shatter(guard, 100, 9, 60, 490, true, STATS)
			local kinds = DownConfig.Kinds
			for now, kind in { [100] = kinds.BreakFly, [168] = kinds.BreakFly, [169] = kinds.BreakCrash } do
				T.expectEqual(Shield.breakKind(guard, now), kind, "tick " .. now)
			end
			T.expectEqual(Shield.breakKind(guard, 195), kinds.BreakStand)
			T.expectEqual(Shield.breakKind(guard, 225), nil)
			T.expect(Shield.isShattering(guard, 224), "intangible jusqu'à ce qu'il soit relevé")
			T.expect(not Shield.isShattering(guard, 225))
			T.expectEqual(guard.brokenUntil, 225 + 490)
			T.expectEqual(Shield.advance(guard, 400, STATS).reserve, 30, "ni usure ni recharge")
			T.expectEqual(Shield.advance(guard, 725, STATS).reserve, 31, "puis elle se recharge")
			T.expect(not Shield.mash(guard, 200, 6, STATS), "pas encore sonné")
			-- Un client modifié envoie cent appuis par tick
			local counted = 0
			for now = 225, 325 do
				for _ = 1, 100 do
					counted += if Shield.mash(guard, now, 6, STATS) then 1 else 0
				end
			end
			T.expect(counted <= 100 / 2 + 7, counted .. " appuis comptés en 100 ticks")
		end)

		T.it("refuse un bouclier levé pendant un coup, une éjection reçue, une casse ou réserve vide", function()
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
			Shield.shatter(empty, 0, 0, 60, 90, true, STATS)
			ok, reason = HitValidation.checkShield(empty, 100, MOVES, nil, 0)
			T.expect(not ok)
			T.expectEqual(reason, Reasons.ShieldBroken)
		end)

		T.it("reste égale à la simulation du client : tenue, coups bloqués, relâchements", function()
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			local guard = Shield.newGuard(STATS, 0)
			for tick = 1, 3000 do
				local held = tick % 230 < 100
				local was = Fighter.isShielding(state)
				state = Fighter.step(state, if held then SHIELD else NEUTRAL, NOVICE, STAGE)
				guard = Shield.advance(guard, tick, STATS)
				local is = Fighter.isShielding(state)
				if is and not was then
					Shield.raise(guard)
				elseif was and not is then
					Shield.lower(guard)
				end
				if is and tick % 97 == 0 then
					local block = Shield.block(DIRECT, guard.reserve, 1, TUNING)
					Shield.freeze(guard, block)
					state = Fighter.applyBlock(state, block)
				end
				T.expect(state.shieldBreak == 0, "jamais cassé")
				T.expect(math.abs(state.shield - guard.reserve) <= 1, string.format("tick %d", tick))
			end
		end)
	end)

	T.describe("Fighter : bouclier", function()
		T.it("lève le bouclier au sol, immobile, et pas en l'air ; la boîte passe en garde", function()
			local state = run(standing(), SHIELD, 1)
			T.expectEqual(state.name, States.Shield)
			T.expect(Fighter.isShielding(state), "bulle dès le premier tick")
			T.expect(Fighter.bubble(state) ~= nil)
			T.expectEqual(Fighter.hurtbox(state, NOVICE), Hitboxes.hurtbox(NOVICE.hurtboxes, "Guarding", 1))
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
			T.expectEqual(Fighter.bubble(air), nil)
		end)

		T.it("use un point tous les 16 ticks tenus et en regagne un tous les 10", function()
			local state = run(standing(), SHIELD, 16)
			T.expectEqual(state.shield, 55)
			state = run(state, SHIELD, 1)
			T.expectEqual(state.shield, 54)
			state = run(state, SHIELD, 16 * 9)
			T.expectEqual(state.shield, 45)
			-- Un arrêt sur image ne compte pas
			state.hitlag = 40
			state = run(state, SHIELD, 40)
			T.expectEqual(state.shield, 45)
			state = run(state, NEUTRAL, 10)
			T.expectEqual(state.shield, 46)
			state = run(state, NEUTRAL, 90)
			T.expectEqual(state.shield, 55)
			-- Moins de 16 ticks à la fois : gratuit
			for _ = 1, 10 do
				state = run(state, SHIELD, 12)
				state = run(state, NEUTRAL, 15)
			end
			T.expectEqual(state.shield, 55)
		end)

		T.it("se baisse en 11 ticks sans action ni bulle", function()
			local state = shielding()
			local drop = 0
			state = run(state, input({ attack = true }), STATS.dropLag, function(s)
				drop += if s.name == States.ShieldDrop then 1 else 0
				T.expect(s.moveId == nil, "aucun coup pendant la baisse")
				T.expect(not Fighter.isShielding(s), "aucune protection pendant la baisse")
			end)
			T.expectEqual(drop, 11)
			-- Le coup ne part qu'une fois le bouclier baissé, sur un nouvel appui
			state = run(state, NEUTRAL, 1)
			state = run(state, input({ attack = true }), 1)
			T.expectEqual(state.name, States.Attack)
		end)

		T.it(
			"relâché aussitôt, met 3 ticks à se lever ; sa bulle tient 8 ticks en tout, baisse comprise",
			function()
				local state = run(standing(), SHIELD, 1)
				local names, covered = { [States.Shield] = 1 }, 1
				for _ = 1, 30 do
					state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
					names[state.name] = (names[state.name] or 0) + 1
					covered += if Fighter.isShielding(state) then 1 else 0
				end
				T.expectEqual(names[States.Shield], 3)
				T.expectEqual(names[States.ShieldDrop], 11)
				T.expectEqual(covered, 8)
				-- Frappé pendant ce début de baisse, il bloque, puis se baisse de nouveau
				state = run(run(standing(), SHIELD, 1), NEUTRAL, 5)
				T.expectEqual(state.name, States.ShieldDrop)
				T.expect(Fighter.isShielding(state))
				local block = Shield.block(DIRECT, state.shield, 1, TUNING)
				state = Fighter.applyBlock(state, block)
				state = run(state, NEUTRAL, block.hitlag + block.stun)
				T.expectEqual(state.name, States.ShieldStun)
				T.expectEqual(run(state, NEUTRAL, 1).name, States.ShieldDrop)
			end
		)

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

		T.it("descend d'une plateforme traversable d'un coup sec vers le bas, pas du sol, ni figé", function()
			local drop = input({ shield = true, down = true, downPressed = true })
			local state = run(standing(LOW_X, LOW.top), SHIELD, 10)
			T.expectEqual(state.name, States.Shield)
			local through = run(state, drop, 1)
			T.expect(not through.body.grounded, "il descend aussitôt")
			T.expect(not Fighter.isShielding(through))
			through = run(through, input({ shield = true, down = true }), 6)
			T.expect(through.body.y < LOW.top, "passé dessous")
			T.expectEqual(through.airDodgeTick, 0, "le bouclier déjà tenu ne lance pas d'esquive")
			T.expectEqual(run(shielding(), drop, 1).name, States.Shield, "sur le sol, il reste en garde")
			local block = Shield.block(HEAVY, state.shield, 1, TUNING)
			local frozen = run(Fighter.applyBlock(state, block), drop, block.hitlag + 2)
			T.expectEqual(frozen.name, States.ShieldStun)
			T.expect(frozen.body.grounded)
		end)

		T.it("encaisse un coup bloqué : pause, recul, figement sans usure ni action", function()
			local state = shielding()
			local block = Shield.block(HEAVY, state.shield, 1, TUNING)
			state = Fighter.applyBlock(state, block)
			T.expectEqual(state.name, States.ShieldStun)
			T.expectEqual(state.hitstun, 0)
			T.expect(state.pending == nil, "aucune éjection")
			local x = state.body.x
			-- Figé pendant l'arrêt sur image ; ni saut, ni roulade, ni saisie
			local everything = input({ shield = true, jump = true, attack = true, tapX = 1, moveX = 1 })
			state = run(state, everything, block.hitlag)
			T.expectEqual(state.body.x, x)
			local stunTicks = 0
			state = runUntil(state, SHIELD, function(s)
				if s.name == States.ShieldStun then
					stunTicks += 1
					T.expectEqual(s.shield, 42, "rien ne s'use")
					return false
				end
				return true
			end)
			T.expectEqual(stunTicks, 26)
			T.expectNear(state.body.x - x, 2.15, 0.02, "recul de la référence")
			T.expectEqual(state.name, States.Shield, "bouclier toujours levé")
		end)

		T.it("casse au bout de 880 ticks tenu : en l'air, écrasé, relevé, sonné 490 ticks", function()
			local state, ticks = runUntil(standing(), SHIELD, function(s)
				return s.shieldBreak > 0
			end)
			T.expectEqual(ticks, 881, "le premier tick ne compte pas")
			T.expectEqual(state.downKind, DownConfig.Kinds.BreakFly)
			T.expectEqual(state.shield, 30)
			local top, x = 0, state.body.x
			local counts, free, total = tally(state, function(_, s)
				top = math.max(top, s.body.y)
				-- Ni rattrapage, ni attaque de relevé, ni roulade : rien ne l'en sort
				T.expect(s.moveId == nil and s.downKind ~= DownConfig.Kinds.Tech)
				local sound = s.name == States.ShieldBreak or (s.downKind == nil and s.shieldBreak > 0)
				T.expectEqual(Fighter.isIntangible(s, NOVICE), not sound, s.name)
				return if s.downKind then input({ shieldTapped = true, attackPressed = true }) else NEUTRAL
			end)
			T.expectEqual(counts[States.Crash], 26)
			T.expectEqual(counts[States.GetUp], 30)
			T.expectEqual(counts[States.ShieldBreak], 490)
			T.expectNear(top, 11.5, 0.6, "hauteur du vol")
			T.expectNear(counts[States.TumbleFall], 61, 3, "durée du vol")
			T.expectEqual(free.body.x, x, "retombé où il était")
			T.expectNear(total, 607, 4)
			T.expectEqual(free.shield, 30, "réserve rendue")
		end)

		T.it("dure moins longtemps quand on est abîmé, et à chaque appui ou nouvelle direction", function()
			-- Cette méthode permet de compter les ticks sonnés d'une casse à ce pourcentage, avec ces entrées.
			local function dizzy(percent: number, inputs: ((number) -> any)?): number
				local block = Shield.block(HEAVY, 1, 1, TUNING, percent)
				local state = Fighter.applyBlock(shielding(), block)
				local counts = tally(state, function(_, s)
					return if inputs and s.name == States.ShieldBreak then inputs(s.ticksInState) else NEUTRAL
				end)
				return counts[States.ShieldBreak]
			end
			T.expectEqual(dizzy(0), 490)
			T.expectEqual(dizzy(50), 440)
			T.expectEqual(dizzy(150), 340)
			-- Huit appuis par seconde : 8,2 s deviennent 5,3 s
			local mashed = dizzy(0, function(tick)
				return input({ attack = tick % 8 < 4 })
			end)
			T.expectNear(mashed, 490 / (1 + 4 / 8), 4)
			local turned = dizzy(0, function(tick)
				return input({ moveX = if tick % 16 < 8 then 1 else -1 })
			end)
			T.expectNear(turned, mashed, 6, "chaque changement de côté")
			local held = dizzy(0, function()
				return input({ moveX = 1, jump = true, attack = true })
			end)
			T.expect(held >= 482, "tenir, ou sauter, n'écourte pas : " .. held)
			local again = dizzy(0, function(tick)
				return input({ moveX = if tick % 8 < 4 then 1 else 0 })
			end)
			T.expect(again >= 486, "le même côté ne compte qu'une fois : " .. again)
		end)

		T.it("sonné, se fait éjecter et mettre à terre comme un autre, et en sort", function()
			local block = Shield.block(HEAVY, 1, 1, TUNING, 0)
			local state = Fighter.applyBlock(shielding(), block)
			T.expectEqual(state.name, States.TumbleFall)
			local height = state.body.y
			state = run(state, NEUTRAL, block.hitlag)
			T.expectEqual(state.body.y, height, "figé pendant la pause du coup")
			state = runUntil(state, NEUTRAL, function(s)
				return s.name == States.ShieldBreak
			end, 200)
			state = Fighter.applyHit(state, blow(40, 30, 20))
			T.expectEqual(state.shieldBreak, 0)
			T.expectEqual(state.downKind, DownConfig.Kinds.Tumble)
			T.expectEqual(state.shield, STATS.breakReserve)
			state = runUntil(state, NEUTRAL, function(s)
				return s.name == States.Crash
			end, 200)
			T.expect(not Fighter.isIntangible(state, NOVICE), "écrasé par un coup, il se touche")
		end)

		T.it("casse près du bord sans tomber ni s'accrocher ; sous une plateforme, il retombe dessus", function()
			local edge = STAGE.platforms[1].rect.right
			local state = run(standing(edge - 0.2), SHIELD, 5)
			state.shield = 1
			state = Fighter.applyBlock(state, Shield.block(HEAVY, 1, 1, TUNING))
			local _, free = tally(state, function(_, s)
				T.expect(s.ledgePlatform == nil, "pas d'accroche")
				return NEUTRAL
			end)
			T.expect(free.body.grounded and free.body.x <= edge + 1)
			local under = run(standing(LOW_X), SHIELD, 5)
			under = Fighter.applyBlock(under, Shield.block(HEAVY, 1, 1, TUNING))
			local flight = Shield.flightTicks(STATS, NOVICE.movement, STAGE, LOW_X, 0)
			under = run(under, NEUTRAL, 9)
			local landed, ticks = runUntil(under, NEUTRAL, function(s)
				return s.body.grounded
			end, 200)
			T.expectNear(landed.body.y, LOW.top, 1e-6)
			T.expectEqual(ticks, flight, "le serveur prévoit le même vol")
		end)

		T.it("lâche le bouclier s'il glisse hors du bord", function()
			local edge = STAGE.platforms[1].rect.right
			local state = standing(edge + 0.3)
			state = Fighter.applyBlock(state, Shield.block(HEAVY, STATS.max, 1, TUNING))
			state = runUntil(state, SHIELD, function(s)
				return not s.body.grounded
			end, 60)
			T.expect(not Fighter.isShielding(state), "bouclier lâché en tombant")
			T.expectEqual(state.shieldStun, 0, "et libre")
		end)
	end)

	T.describe("Fighter : coup porté sur un bouclier", function()
		-- Cette méthode permet de donner la réserve la plus haute sous laquelle un coup au sol perce, à la meilleure distance ; 0 : jamais.
		local function pierceAt(slot: string): number
			local move = MOVES[slot]
			for reserve = STATS.max, 1, -1 do
				for x = -4, 14, 0.25 do
					for _, facing in { 1, -1 } do
						local box = Hitboxes.hurtbox(NOVICE.hurtboxes, "Guarding", facing)
						local target = { id = "B", x = x, y = 0, hurtbox = box }
						target.bubble = Shield.bubble(x, 0, facing, reserve, STATS)
						local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
						state.moveId, state.moveTick = slot, move.startup + 1
						local strike = Fighter.detectHits(state, NOVICE, { target })[1]
						if strike and not strike.blocked then
							return reserve
						end
					end
				end
			end
			return 0
		end

		T.it("ne perce jamais un bouclier plein, et le dit bloqué à l'attaquant", function()
			for _, slot in { "GroundNeutral", "TiltForward", "TiltDown", "SmashDown", "SmashForward" } do
				local reserve = pierceAt(slot)
				T.expect(reserve < 42, string.format("%s perce à %d points", slot, reserve))
			end
		end)

		T.it("une saisie passe au travers", function()
			local box = Hitboxes.hurtbox(NOVICE.hurtboxes, "Guarding", -1)
			local target = { id = "B", x = 3, y = 0, hurtbox = box, bubble = Shield.bubble(3, 0, -1, 55, STATS) }
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			state.moveId, state.moveTick = "Grab", MOVES.Grab.startup + 1
			T.expectEqual(Fighter.detectGrab(state, NOVICE, { target }), "B")
		end)
	end)
end
