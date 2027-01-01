-- Vérifie l'éjection (issue #112, Shared.Combat.Ejection), aux règles de la référence : seuils de sortie et de mise à terre, force, étourdissement, angle, poussée qui s'use à part (Movement), murs, plafonds, bords, et serveur.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local DownConfig = loader:require("src/shared/DownConfig")
	local Downed = loader:require("src/shared/Combat/Downed")
	local Ejection = loader:require("src/shared/Combat/Ejection")
	local EjectionConfig = loader:require("src/shared/EjectionConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local Movement = loader:require("src/shared/Movement")
	local Moves = loader:require("src/shared/Combat/Moves")
	local StageGeometry = loader:require("src/shared/StageGeometry")
	local Stages = loader:require("src/shared/Stages")

	local States = Fighter.States
	local NOVICE = Characters.Novice
	local STATS = NOVICE.movement
	local STAGE = Stages.Main
	local TUNING = CombatConfig.TUNING
	-- Studs/s pour une unité par image
	local SPEED = 5.2 / 447 * 60
	-- Bord droit du sol
	local EDGE = Stages.Main.platforms[1].rect.right
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }
	local RIGHT = { moveX = 1, run = true, jump = false, down = false, attack = false }
	local LEFT = { moveX = -1, run = true, jump = false, down = false, attack = false }
	local SKY = table.clone(STAGE)
	SKY.platforms = {}

	-- Cette méthode permet de créer un stage fait de quelques blocs pleins ou traversables.
	local function stageOf(blocks)
		local stage = table.clone(STAGE)
		stage.platforms = {}
		for _, rect in blocks do
			table.insert(stage.platforms, { name = "Bloc", rect = rect, passThrough = rect.passThrough == true })
		end
		return stage
	end

	-- Cette méthode permet de créer un combattant au repos, posé ou en l'air, dont un tick est déjà passé.
	local function at(x: number, y: number, stage)
		return Fighter.newState(x, y, -1, NOVICE, stage or STAGE)
	end

	-- Cette méthode permet de faire une éjection de cette force, sans arrêt sur image.
	local function blow(force: number, angle: number, direction: number?)
		local impulse = { force = force, angle = angle, direction = direction or 1 }
		return Ejection.launch(impulse, false, 0)
	end

	-- Cette méthode permet de lister tout ce qu'inflige un kit.
	local function hitsOf(character)
		local hits = {}
		for slot, move in character.moves do
			if move.hit then
				hits[slot] = move.hit
			end
			-- Une ligne par force : les zones plus faibles d'un coup infligent toutes la même chose
			local seen = {}
			for index, hitbox in move.hitboxes do
				if hitbox.hit and not seen[hitbox.hit] then
					seen[hitbox.hit] = true
					hits[slot .. index] = hitbox.hit
				end
			end
			if move.projectile then
				hits[slot] = move.projectile.explosion.hit
			end
			if move.counter then
				hits[slot] = move.counter.riposte.hit
			end
		end
		return hits
	end

	T.describe("Ejection : seuils du kit", function()
		-- Cette méthode permet de dire si une cible inerte au centre du sol sort des limites lorsqu'elle prend ce coup.
		local function knockedOut(hit, percent: number): boolean
			local launch = Knockback.launch(hit, Knockback.percentAfter(percent, hit), 100, 1, 1, TUNING)
			local state = Fighter.applyHit(at(0, 0), launch)
			for _ = 1, 900 do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				if StageGeometry.isOutsideBlastZone(STAGE, state.body.x, state.body.y) then
					return true
				elseif state.body.grounded and state.hitstun == 0 and state.hitlag == 0 and state.body.pushX == 0 then
					return false
				end
			end
			return false
		end

		-- Cette méthode permet de donner le premier pourcentage (avant le coup) qui remplit une condition, 300 au plus.
		local function threshold(test: (number) -> boolean): number
			local low, high = 0, 301
			while low < high do
				local middle = (low + high) // 2
				if test(middle) then
					high = middle
				else
					low = middle + 1
				end
			end
			return low
		end

		T.it("met à terre et sort aux pourcentages de la référence, sur un stage à ses dimensions", function()
			-- Mise à terre, sortie (301 : jamais) ; mesures de tools/measure-ejection.luau
			local EXPECTED = {
				GroundNeutral = { 301, 301 },
				TiltForward = { 22, 65 },
				TiltUp = { 17, 135 },
				TiltDown = { 18, 69 },
				DashAttack = { 15, 61 },
				DashAttack2 = { 29, 82 },
				SmashForward = { 0, 27 },
				SmashUp = { 0, 73 },
				SmashDown = { 0, 52 },
				-- Sa seconde frappe, derrière lui
				SmashDown3 = { 2, 62 },
				AirNeutral = { 11, 51 },
				AirNeutral4 = { 36, 85 },
				AirForward = { 10, 46 },
				AirForward3 = { 40, 94 },
				AirBack = { 10, 46 },
				AirBack3 = { 40, 94 },
				AirUp = { 21, 149 },
				AirUp3 = { 33, 135 },
				AirDown = { 301, 301 },
				SpecialNeutral = { 20, 75 },
				SpecialUp = { 34, 301 },
				SpecialDown = { 17, 79 },
				-- Le corps que fait tourner la projection arrière
				ThrowBack1 = { 14, 81 },
				LedgeAttack = { 0, 301 },
				GetUpAttack = { 0, 301 },
			}
			-- Coups au sol et smashes du Chud, à lui (issue #144)
			local CHUD = {
				GroundNeutral = { 171, 301 },
				TiltForward = { 12, 45 },
				TiltUp = { 0, 301 },
				TiltDown = { 6, 187 },
				DashAttack = { 0, 65 },
				SmashForward = { 2, 34 },
				SmashUp = { 0, 73 },
				SmashDown = { 0, 24 },
			}
			-- Cette méthode permet de comparer les seuils d'un kit à ceux attendus.
			local function compare(character, thresholds)
				local hits = hitsOf(character)
				for slot, expected in thresholds do
					local hit = hits[slot]
					local down = threshold(function(percent)
						return Ejection.force(hit, Knockback.percentAfter(percent, hit), 100)
							>= EjectionConfig.KNOCKDOWN_FORCE
					end)
					T.expectEqual(down, expected[1], slot .. " met à terre")
					T.expectEqual(
						threshold(function(percent)
							return knockedOut(hit, percent)
						end),
						expected[2],
						slot .. " sort"
					)
				end
			end
			compare(NOVICE, EXPECTED)
			compare(Characters.Chud, CHUD)
		end)
	end)

	T.describe("Ejection : force, étourdissement, angle", function()
		T.it(
			"donne la même éjection aux coups que les deux kits partagent, pas à leurs coups au sol ni au contre",
			function()
				local novice, chud = hitsOf(NOVICE), hitsOf(Characters.Chud)
				local count = 0
				for slot, hit in novice do
					local category = Moves.CATEGORY_OF[slot]
					if
						slot ~= "SpecialDown"
						and chud[slot]
						and category ~= Moves.Categories.Ground
						and NOVICE.moves[slot]
					then
						for key, value in hit.push do
							T.expectEqual(chud[slot].push[key], value, slot .. "." .. key)
						end
						count += 1
					end
				end
				T.expect(count >= 11, count .. " coups")
			end
		)

		T.it("calcule la force d'après le pourcentage, les dégâts, la croissance et la base", function()
			local moves = NOVICE.moves
			-- Direct à 0 % : p = 2 ; ((0,2 + 0,2) × 1,4 + 18) × 0,5 + 8
			T.expectNear(Ejection.force(moves.GroundNeutral.hit, 2, 100), 17.28)
			-- Coup d'élan à 100 % : p = 113 ; (11,3 + 73,45) × 1,4 + 18 + 6
			T.expectNear(Ejection.force(moves.TiltForward.hit, 113, 100), 142.65)
			-- Montant à 100 % : p = 110 ; ((11 + 55) × 1,4 + 18) × 1,5
			T.expectNear(Ejection.force(moves.TiltUp.hit, 110, 100), 165.6)
			-- Forces fixes : (1 + 0,5 w) × 1,4 + 18, quel que soit le pourcentage
			for _, percent in { 0, 80, 300 } do
				T.expectNear(Ejection.force(moves.LedgeAttack.hit, percent, 100), 89.4)
				T.expectNear(Ejection.force(moves.GetUpAttack.hit, percent, 100), 82.4)
			end
			local huge = { damage = 100, push = { angle = 0, growth = 1000, base = 0 } }
			T.expectEqual(Ejection.force(huge, 999, 100), EjectionConfig.FORCE.max)
		end)

		T.it("ne fait porter le poids que sur la part en pourcentage", function()
			local hit = { damage = 10, push = { angle = 0, growth = 100, base = 20 } }
			local normal, heavy = Ejection.force(hit, 100, 100), Ejection.force(hit, 100, 200)
			T.expectNear(normal - 38, 84)
			T.expectNear(heavy - 38, 42)
		end)

		T.it("part à cette force, convertie, et étourdit force / 1,875 ticks", function()
			local hit = NOVICE.moves.TiltForward.hit
			local launch = Knockback.launch(hit, 113, 100, 1, 1, TUNING, true)
			T.expectNear(math.sqrt(launch.vx ^ 2 + launch.vy ^ 2), 142.65 * SPEED, 1e-9)
			T.expectEqual(launch.hitstun, 76)
			T.expectEqual(launch.hitlag, Knockback.hitlag(hit.damage, TUNING))
			T.expectEqual(Ejection.hitstun(0.5), 1)
			T.expectEqual(Ejection.hitstun(60), 32)
		end)

		T.it("ne dépend que d'une conversion : la changer change toutes les vitesses, rien d'autre", function()
			local other = Loader.new()
			other:require("src/shared/ReferenceScale").STUDS_PER_UNIT = 5.2 / 399
			local rescaled = other:require("src/shared/Combat/Ejection")
			local kit = other:require("src/shared/Combat/Knockback")
			local ratio = 447 / 399
			for slot, hit in hitsOf(NOVICE) do
				local before = Knockback.launch(hit, 60, 100, 1, 1, TUNING, true)
				local after = kit.launch(hit, 60, 100, 1, 1, TUNING, true)
				T.expectNear(after.vx, before.vx * ratio, 1e-9, slot)
				T.expectNear(after.vy, before.vy * ratio, 1e-9, slot)
				T.expectEqual(after.hitstun, before.hitstun, slot)
				T.expectEqual(rescaled.knocksDown(after.impulse), Ejection.knocksDown(before.impulse), slot)
			end
			for _, grounded in { true, false } do
				local x, y = Ejection.wear(100, 50, grounded)
				local rx, ry = rescaled.wear(100 * ratio, 50 * ratio, grounded)
				T.expectNear(rx, x * ratio, 1e-9)
				T.expectNear(ry, y * ratio, 1e-9)
			end
			T.expectNear(rescaled.landed(1e6), Ejection.landed(1e6) * ratio, 1e-9)
		end)

		T.it("choisit l'angle automatique selon la situation de la cible", function()
			T.expectEqual(Ejection.angle(361, 10, false), 43)
			T.expectEqual(Ejection.angle(361, 31.9, true), 0)
			T.expectEqual(Ejection.angle(361, 32, true), 1)
			T.expectEqual(Ejection.angle(361, 32.2, true), 42.5)
			T.expectEqual(Ejection.angle(361, 200, true), 42.5)
			T.expectEqual(Ejection.angle(86, 10, true), 86)
		end)

		T.it("envoie chaque coup du bon côté", function()
			for slot, hit in hitsOf(NOVICE) do
				for _, facing in { 1, -1 } do
					for _, side in { 1, -1 } do
						local launch = Knockback.launch(hit, 50, 100, facing, side, TUNING)
						local expected = if slot == "ThrowBack" then -facing else side
						T.expectEqual(math.sign(launch.vx), expected, slot)
						T.expectEqual(math.sign(launch.vy), if slot == "AirDown" then -1 else 1, slot)
					end
				end
			end
		end)
	end)

	T.describe("Ejection : vol", function()
		T.it(
			"suit la référence tick par tick : poussée usée le long de sa direction, chute normale à part",
			function()
				-- Recalcul indépendant, en unités et en images
				local force, angle = 146.65, math.rad(43)
				local px, py, x, y, fall = math.cos(angle) * force, math.sin(angle) * force, 0, 0, 0
				local state = Fighter.applyHit(at(0, 0, SKY), blow(force, 361))
				T.expectEqual(state.hitstun, 78)
				for tick = 1, 78 do
					state = Fighter.step(state, NEUTRAL, NOVICE, SKY)
					fall = math.max(fall - STATS.gravity / 60 / SPEED, -STATS.maxFallSpeed / SPEED)
					local way = math.atan2(py, px)
					px -= 1.7 * math.cos(way)
					py -= 1.7 * math.sin(way)
					x += px
					y += py + fall
					T.expectNear(state.body.x, x * SPEED / 60, 1e-6, "x au tick " .. tick)
					T.expectNear(state.body.y, y * SPEED / 60, 1e-6, "y au tick " .. tick)
					T.expectNear(state.body.vy, fall * SPEED, 1e-6, "chute au tick " .. tick)
				end
				T.expect(state.body.pushX > 0, "il reste de la poussée à la fin de l'étourdissement")
			end
		)

		T.it("efface l'élan d'avant", function()
			local state = at(0, 40, SKY)
			state.body.vx, state.body.vy = -30, -30
			state = Fighter.applyHit(state, blow(50, 0))
			T.expectEqual(state.body.vx, 0)
			T.expectEqual(state.body.vy, 0)
			T.expectNear(state.body.pushX, 50 * SPEED)
		end)

		T.it("ne dévie pas le vol d'un étourdi qui tient une direction, puis la lui rend", function()
			local function fly(input, ticks)
				local state = Fighter.applyHit(at(0, 0, SKY), blow(50, 70))
				for _ = 1, ticks do
					state = Fighter.step(state, input, NOVICE, SKY)
				end
				return state
			end
			local stun = Ejection.hitstun(50)
			T.expectEqual(fly(LEFT, stun).body.x, fly(NEUTRAL, stun).body.x)
			T.expectEqual(fly(RIGHT, stun).body.x, fly(NEUTRAL, stun).body.x)
			local free, held = fly(NEUTRAL, stun + 2), fly(LEFT, stun + 2)
			T.expect(held.body.vx < 0 and held.body.x < free.body.x, "déplacement en l'air normal ensuite")
			T.expectEqual(held.body.pushX, free.body.pushX, "la poussée continue de s'user à part")
			T.expect(held.body.pushX > 0, "il en reste")
		end)

		T.it("garde la poussée quand il saute, et l'efface au rebord, dans une prise et au coup suivant", function()
			local state = Fighter.applyHit(at(0, 0, SKY), blow(50, 70))
			state.hitstun = 0
			local jump = { moveX = 0, run = false, jump = true, down = false, jumpPressed = true }
			local jumped = Fighter.step(state, jump, NOVICE, SKY)
			T.expectEqual(jumped.body.airJumpsLeft, state.body.airJumpsLeft - 1)
			T.expect(
				jumped.body.pushX > 0 and jumped.body.vy > STATS.airJumpSpeed * 0.9,
				"le saut s'ajoute à la poussée"
			)

			local held = Fighter.applyHeld(state, 3, 0, 1, 60)
			T.expectEqual(held.body.pushX, 0)
			T.expectEqual(held.body.pushY, 0)
			T.expectEqual(Fighter.beginHold(state, "cible").body.pushX, 0)

			local again = Fighter.applyHit(state, blow(20, 0, -1))
			T.expectNear(again.body.pushX, -20 * SPEED)
			T.expectEqual(again.body.pushY, 0)

			local ledge = at(EDGE + 1.5, -3)
			ledge.body.pushX = -1
			ledge.body.vy = -10
			ledge = Fighter.step(ledge, NEUTRAL, NOVICE, STAGE)
			T.expectEqual(ledge.name, States.LedgeHang)
			T.expectEqual(ledge.body.pushX, 0)
		end)
	end)

	T.describe("Ejection : stage", function()
		T.it("fait glisser au sol une cible trop peu poussée, qui tombe si elle sort du bord", function()
			local state = Fighter.applyHit(at(0, 0), blow(30, 361))
			T.expectEqual(state.name, States.Stunned)
			local last = state.body.pushX
			T.expectNear(last, 30 * SPEED)
			for _ = 1, Ejection.hitstun(30) do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				T.expect(state.body.grounded, "reste au sol")
				T.expectEqual(state.name, States.Stunned)
				-- Adhérence 1,5 × frottement 4 × 0,25
				T.expectNear(last - state.body.pushX, 1.5 * SPEED, 1e-9)
				last = state.body.pushX
			end
			T.expect(state.body.x > 1, "a glissé")
			T.expectEqual(state.hitstun, 0)

			local edge = Fighter.applyHit(at(EDGE - 0.5, 0), blow(31, 361))
			local fell = false
			for _ = 1, 16 do
				edge = Fighter.step(edge, NEUTRAL, NOVICE, STAGE)
				fell = fell or edge.name == States.Tumble
			end
			T.expect(fell and edge.body.y < 0, "tombe du bord, encore étourdi")
		end)

		T.it("figé, n'est pas montré en l'air s'il va glisser", function()
			local launch = blow(30, 361)
			launch.hitlag = 5
			local state = Fighter.applyHit(at(0, 0), launch)
			for _ = 1, 5 do
				T.expectEqual(state.name, States.Stunned)
				T.expectEqual(state.body.x, 0)
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			T.expectNear(state.body.pushX, 30 * SPEED)
			launch = blow(40, 361)
			launch.hitlag = 5
			T.expectEqual(Fighter.applyHit(at(0, 0), launch).name, States.Tumble)
			-- La direction se décide à l'impact : soulevée pendant l'arrêt sur image, la cible garde la sienne
			launch = blow(30, 361)
			launch.hitlag = 1
			state = Fighter.applyHit(at(0, 0), launch)
			state.body = Movement.launch(state.body, 0, 0)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expectNear(state.body.pushX, 30 * SPEED)
			T.expectEqual(state.body.pushY, 0)
			T.expect(not state.body.grounded)
		end)

		T.it("renvoie vers le haut un coup vers le bas qui met à terre, à 80 %, et fait glisser sinon", function()
			local vx, vy = Ejection.aim({ force = 100, angle = -70, direction = 1 }, true)
			T.expectNear(vy, 100 * SPEED * math.sin(math.rad(70)) * 0.8)
			T.expectNear(vx, 100 * SPEED * math.cos(math.rad(70)))
			local _, weak = Ejection.aim({ force = 59, angle = -70, direction = 1 }, true)
			T.expectEqual(weak, 0, "reste au sol")
			local _, down = Ejection.aim({ force = 100, angle = -70, direction = 1 }, false)
			T.expect(down < 0, "en l'air, il part vers le bas")
			local state = Fighter.applyHit(at(0, 0), blow(59, -70))
			T.expectEqual(state.name, States.Stunned)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expect(state.body.grounded and state.body.x > 0)
			T.expectEqual(Fighter.applyHit(at(0, 0), blow(100, -70)).downKind, DownConfig.Kinds.Tumble)
		end)

		T.it("met à terre à partir de 60, et ne rebondit jamais en dessous", function()
			T.expectEqual(Fighter.applyHit(at(0, 0), blow(60, 45)).downKind, DownConfig.Kinds.Tumble)
			T.expectEqual(Fighter.applyHit(at(0, 0), blow(59.9, 45)).downKind, nil)
			local state = Fighter.applyHit(at(0, 8), blow(59, -90))
			local ticks = 0
			while state.hitstun > 0 do
				local flying = not state.body.grounded
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				T.expect(flying or state.body.grounded, "a rebondi")
				ticks += 1
			end
			T.expect(state.body.grounded)
			T.expectEqual(ticks, Ejection.hitstun(59))
			local crash = Fighter.applyHit(at(0, 0), blow(70, 45))
			for _ = 1, 200 do
				crash = Fighter.step(crash, NEUTRAL, NOVICE, STAGE)
				if crash.name == States.Crash then
					break
				end
			end
			T.expectEqual(crash.name, States.Crash)
			T.expect(crash.body.pushX >= 0 and crash.body.pushY == 0)
		end)

		T.it("arrête la poussée contre un mur et sous un plafond, pas à travers une plateforme", function()
			local wall = stageOf({ { left = 5, right = 10, bottom = -50, top = 100 } })
			local state = Fighter.applyHit(at(0, 0, wall), blow(100, 45))
			for _ = 1, 10 do
				state = Fighter.step(state, NEUTRAL, NOVICE, wall)
			end
			T.expectNear(state.body.x, 4.5)
			T.expectEqual(state.body.pushX, 0)
			T.expect(state.body.pushY > 0, "la montée continue")

			local ceiling = stageOf({ { left = -20, right = 20, bottom = 12, top = 14 } })
			state = Fighter.applyHit(at(0, 0, ceiling), blow(100, 80))
			for _ = 1, 10 do
				state = Fighter.step(state, NEUTRAL, NOVICE, ceiling)
				T.expect(state.body.y + STATS.bodyHeight <= 12 + 1e-6, "traverse le plafond")
			end
			T.expectEqual(state.body.pushY, 0)
			T.expect(state.body.pushX > 0 and state.body.vy < 0, "retombe, toujours poussé de côté")

			local thin = stageOf({ { left = -20, right = 20, bottom = 8.5, top = 10, passThrough = true } })
			state = Fighter.applyHit(at(0, 0, thin), blow(100, 90))
			local top = 0
			for _ = 1, 200 do
				state = Fighter.step(state, NEUTRAL, NOVICE, thin)
				top = math.max(top, state.body.y)
				if state.body.grounded then
					break
				end
			end
			T.expect(top > 12, "monte à travers")
			T.expectEqual(state.body.y, 10, "et s'y pose en retombant")
		end)

		T.it("ne traverse jamais un bloc, même à la force la plus haute", function()
			local box = stageOf({
				{ left = 30, right = 30.5, bottom = -40, top = 40 },
				{ left = -30.5, right = -30, bottom = -40, top = 40 },
				{ left = -30, right = 30, bottom = 30, top = 30.5 },
				{ left = -30, right = 30, bottom = -30.5, top = -30 },
			})
			for force = 100, EjectionConfig.FORCE.max, 80 do
				for angle = 0, 345, 15 do
					local state = Fighter.applyHit(at(0, 0, box), blow(force, angle))
					for _ = 1, 12 do
						state = Fighter.step(state, NEUTRAL, NOVICE, box)
						local x, y = state.body.x, state.body.y
						local inside = math.abs(x) <= 29.5 + 1e-6 and y >= -30 - 1e-6 and y <= 24.8 + 1e-6
						T.expect(inside, string.format("force %d, %d° : sorti en %.1f, %.1f", force, angle, x, y))
					end
				end
			end
		end)

		T.it("s'arrête au bord en roulant, sans poussée en attente", function()
			local state = at(EDGE - 0.2, 0)
			state.downKind = DownConfig.Kinds.RollBack
			state.downDirection = 1
			state.body.pushX = 20
			for _ = 1, 30 do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				T.expect(state.body.grounded, "tombe du bord")
			end
			T.expectEqual(state.body.pushX, 0)
		end)
	end)

	T.describe("Ejection : ce qui reste de la poussée au sol", function()
		-- Cette méthode permet de donner la distance qu'une poussée seule fait glisser au sol.
		local function glide(pushX: number): number
			local state, total = at(0, 0), 0
			state.body.pushX = pushX
			for _ = 1, 200 do
				state.body.pushX = (Ejection.wear(state.body.pushX, 0, true))
				total += state.body.pushX / 60
			end
			return total
		end

		T.it("s'ajoute aux roulades, dans un sens comme dans l'autre, et à l'écrasement", function()
			-- 1 200 et 1 050 unités dans les animations, agrandies comme le modèle
			local UNIT = 1.12 * 5.2 / 447
			for kind, distance in { TechForward = 1200 * UNIT, RollForward = 1050 * UNIT, Crash = 0 } do
				for _, pushX in { 0, 12, -12 } do
					local state = at(0, 0)
					state.downKind = DownConfig.Kinds[kind]
					state.downDirection = 1
					state.body.pushX = pushX
					for _ = 1, 26 + 14 do
						state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
					end
					T.expectNear(state.body.x, distance + glide(pushX), 0.01, kind .. " poussé à " .. pushX)
				end
			end
		end)

		T.it("est retenue au bord par une roulade sans être perdue : elle s'y use", function()
			local kinds = DownConfig.Kinds
			for _, kind in { kinds.TechBack, kinds.RollBack } do
				local state = at(EDGE + 0.4, 0)
				state.downKind = kind
				state.downDirection = -1
				state.body.pushX = 100
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				T.expect(state.body.grounded, kind .. " : tombe du bord")
				T.expectNear(state.body.pushX, 100 - EjectionConfig.GROUND_WEAR * SPEED, 1e-6, kind)
			end
			local dodge = at(EDGE + 0.4, 0)
			dodge.moveId, dodge.moveTick, dodge.rollDirection = Moves.Slots.DodgeRoll, 0, 1
			dodge.body.pushX = 10
			dodge = Fighter.step(dodge, NEUTRAL, NOVICE, STAGE)
			T.expect(dodge.body.grounded, "roulade du bouclier")
			T.expectNear(dodge.body.pushX, 10 - EjectionConfig.GROUND_WEAR * SPEED, 1e-6)
		end)

		T.it(
			"reste au blocage et au recul d'un croisement, qui ne changent que l'élan ; une casse part tout droit",
			function()
				local state = at(0, 0)
				state.body.vx, state.body.pushX = 9, 12
				local block = { vx = -5, stun = 10, hitlag = 0, shield = 20, broken = false }
				local blocked = Fighter.applyBlock(state, block)
				T.expectEqual(blocked.body.vx, -5)
				T.expectEqual(blocked.body.pushX, 12)
				block.broken = true
				local broken = Fighter.applyBlock(state, block)
				T.expectEqual(broken.body.vx, 0)
				T.expectEqual(broken.body.pushX, 0)
				local rebound = Fighter.applyRebound(state, NOVICE, "B", { hitlag = 1, ticks = 10, vx = -7 })
				rebound = Fighter.step(rebound, NEUTRAL, NOVICE, STAGE)
				T.expectEqual(rebound.body.vx, -7)
				T.expectEqual(rebound.body.pushX, 12)
			end
		)

		T.it("reste quand un spécial décolle du sol, comme dans un saut", function()
			local state = at(0, 0)
			state.moveId, state.moveTick = Moves.Slots.SpecialUp, 4
			state.body.pushX = 12
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expect(not state.body.grounded, "décollé")
			T.expect(state.body.pushX > 9, "poussée gardée")
		end)
	end)

	T.describe("Ejection : décalage pendant la pause", function()
		-- Cette méthode permet de faire passer la pause d'un coup en se décalant une fois au tick `when`.
		local function paused(x: number, y: number, launch, nudge, when: number?)
			launch.hitlag = 8
			local state = Fighter.applyHit(at(x, y), launch)
			local names = {}
			for tick = 1, 8 do
				local input = table.clone(NEUTRAL)
				if nudge and tick == (when or 3) then
					input.nudge = { x = nudge[1], y = nudge[2], age = 1 }
				end
				table.insert(names, state.name)
				state = Fighter.step(state, input, NOVICE, STAGE)
			end
			return state, names
		end

		T.it("ne change ni la force, ni la direction, ni l'étourdissement", function()
			for _, force in { 20, 40, 100 } do
				for _, height in { 0, 20 } do
					-- Vers le bas contre le sol, un coup de force moyenne ne décolle plus (StruckLook.spec)
					local plain = paused(0, height, blow(force, 361))
					for _, nudge in { { 1, 0 }, { -1, 1 }, { 1, -1 } } do
						local moved = paused(0, height, blow(force, 361), nudge)
						local label = string.format("force %d, hauteur %d, %d ; %d", force, height, nudge[1], nudge[2])
						T.expect(moved.body.x ~= plain.body.x or moved.body.y ~= plain.body.y, label .. " : décalé")
						T.expectEqual(moved.body.pushX, plain.body.pushX, label)
						if not (force == 40 and height == 0 and nudge[2] < 0) then
							T.expectEqual(moved.body.pushY, plain.body.pushY, label)
						end
						T.expectEqual(moved.hitstun, plain.hitstun, label)
						T.expectEqual(moved.downKind, plain.downKind, label)
					end
				end
			end
		end)

		T.it(
			"décalée vers le haut, une cible trop peu poussée reste au sol, un coup qui soulève la laisse monter",
			function()
				-- La référence ramène au sol, à chaque image, un combattant que le coup y laisse
				local plain = paused(0, 0, blow(30, 361))
				local state, names = paused(0, 0, blow(30, 361), { 0, 1 })
				T.expect(state.body.grounded)
				T.expectEqual(state.body.y, 0)
				T.expectEqual(state.body.pushX, plain.body.pushX)
				local side = paused(0, 0, blow(30, 361), { 1, 1 })
				T.expect(side.body.grounded)
				T.expectNear(side.body.x, CombatConfig.PAUSE.nudgeDistance, 1e-9, "de côté, elle se décale")
				for _, name in names do
					T.expectEqual(name, States.Stunned, "un seul nom pendant la pause")
				end
				local lifted = paused(0, 0, blow(40, 361), { 0, 1 })
				T.expectNear(lifted.body.y, CombatConfig.PAUSE.nudgeDistance)
				T.expect(lifted.body.pushY > 0)
			end
		)

		T.it("décalée hors du bord, elle tombe avec sa poussée", function()
			local state = paused(EDGE - 0.2, 0, blow(20, 361), { 1, 0 })
			T.expect(not state.body.grounded)
			T.expectNear(state.body.pushX, 20 * SPEED)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expectEqual(state.name, States.Tumble)
			T.expect(state.body.y < 0)
		end)

		T.it(
			"décalée jusqu'au sol, une cible touchée en l'air s'y pose et glisse si le coup ne met pas à terre",
			function()
				-- Règle de la référence : posée pendant la pause, elle ne garde que la part horizontale de sa poussée
				for _, force in { 20, 50 } do
					local plain = paused(0, 1.5, blow(force, 361))
					T.expect(plain.body.pushY > 0, "sans décalage, elle part vers le haut")
					local state = paused(0, 1.5, blow(force, 361), { 0, -1 })
					T.expect(state.body.grounded, "posée")
					T.expectEqual(state.body.y, 0)
					T.expectEqual(state.body.pushX, plain.body.pushX)
					T.expectEqual(state.body.pushY, 0)
					T.expectEqual(state.hitstun, plain.hitstun)
					T.expectEqual(state.body.airJumpsLeft, STATS.airJumps, "sauts rechargés")
					for _ = 1, state.hitstun do
						state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
						T.expect(state.body.grounded and state.name == States.Stunned, "glisse, étourdie")
					end
					T.expect(state.body.x > 0.5)
				end
			end
		)

		T.it("posée pendant la pause, elle y reste même redécalée vers le haut", function()
			local launch = blow(50, 361)
			launch.hitlag = 8
			local state = Fighter.applyHit(at(0, 1.5), launch)
			for tick = 1, 8 do
				local input = table.clone(NEUTRAL)
				if tick == 2 or tick == 5 then
					input.nudge = { x = 0, y = if tick == 2 then -1 else 1, age = 1 }
				end
				state = Fighter.step(state, input, NOVICE, STAGE)
			end
			T.expect(state.body.grounded and state.body.pushY == 0)
			T.expectNear(state.body.pushX, 50 * SPEED * math.cos(math.rad(43)))
		end)

		T.it("décalée jusqu'au sol par un coup qui met à terre, elle repart ; jamais arrêtée trop haut", function()
			local heavy = paused(0, 1.5, blow(80, 361), { 0, -1 })
			T.expect(not heavy.body.grounded and heavy.body.pushY > 0)
			local high = paused(0, 5, blow(50, 361), { 0, -1 })
			T.expect(not high.body.grounded and high.body.pushY > 0, "le sol est trop loin")
			-- Une plateforme traversable la reçoit aussi
			local thin = STAGE.platforms[2].rect
			local state = paused((thin.left + thin.right) / 2, thin.top + 1, blow(50, 361), { 0, -1 })
			T.expect(state.body.grounded and state.body.y == thin.top)
		end)

		T.it("compte la pause depuis l'impact, même quand la cible quitte le sol ou s'y pose", function()
			-- Sinon un geste commencé avant l'impact deviendrait valable
			for _, case in { { 0, 1 }, { 1.5, -1 } } do
				local launch = blow(50, 361)
				launch.hitlag = 8
				local state = Fighter.applyHit(at(0, case[1]), launch)
				local input = table.clone(NEUTRAL)
				input.nudge = { x = 0, y = case[2], age = 1 }
				state = Fighter.step(state, input, NOVICE, STAGE)
				local ticks = state.ticksInState
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				T.expectEqual(state.ticksInState, ticks + 1)
			end
		end)
	end)

	T.describe("Ejection : client et serveur", function()
		T.it("donne le même vol quelle que soit la situation vue par le serveur", function()
			local hit = NOVICE.moves.GroundNeutral.hit
			for _, height in { 0, 20 } do
				local seen = {}
				for _, grounded in { true, false } do
					local sent = Knockback.launch(hit, 60, 100, 1, 1, TUNING, grounded)
					-- Ce que porte le message : force, angle, côté, arrêt sur image
					local received = Ejection.launch(table.clone(sent.impulse), false, sent.hitlag)
					local state = Fighter.applyHit(at(0, height), received)
					for _ = 1, 20 do
						state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
					end
					table.insert(seen, state)
				end
				T.expectEqual(seen[1].body.x, seen[2].body.x)
				T.expectEqual(seen[1].body.y, seen[2].body.y)
				T.expectEqual(seen[1].name, seen[2].name)
			end
		end)

		T.it("prévoit assez bien la chute d'un corps qui culbute pour choisir son côté", function()
			local wrong, count = 0, 0
			for _, angle in { 42.5, 80, 86 } do
				for force = 61, 105, 1 do
					local state = Fighter.applyHit(at(0, 0), blow(force, angle))
					local guess = nil
					repeat
						state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
						local body = state.body
						if not body.grounded and guess == nil then
							local height = StageGeometry.heightAbove(STAGE, body.x, body.y, 0.5)
							local gravity, cap = Downed.fallOf(STATS, state.hitstun > 0)
							local _, vy = Movement.velocity(body)
							local left = Downed.ticksToGround(height, vy, gravity, cap)
							if left < DownConfig.SETTLE_TICKS then
								guess = Downed.isProne(state.tumbleTick + left)
							end
						end
					until state.name == States.Crash or state.body.y < -5
					if state.name == States.Crash then
						count += 1
						wrong += if guess ~= state.prone then 1 else 0
					end
				end
			end
			T.expect(count > 80, count .. " chutes")
			T.expect(wrong / count <= 0.05, string.format("%d prévisions fausses sur %d", wrong, count))
		end)

		T.it("est appliquée par le serveur à tout ce qui touche, et rend la main à l'heure", function()
			local server = Loader.new():require("tests/lib/CombatServer")(Loader)()
			local attacker, target = server.join("a", "Novice", 0), server.join("b", "Novice", 2)
			server.percents.b = 100
			attacker.send("start", "TiltForward", 1)
			server.run(15)
			attacker.send("hit", target.model, 1)
			local launch = target.launch
			T.expectNear(launch.impulse.force, 142.65)
			T.expectEqual(launch.hitstun, 76)
			T.expectEqual(target.model.attributes[DownConfig.ATTRIBUTE] ~= nil, true, "mis à terre")
			local stun = launch.hitlag + launch.hitstun
			T.expectEqual(tonumber(string.match(target.model.attributes.CombatStun, "^%d+:(%d+):")), stun)
			-- Encore étourdi : refusé ; à la fin : accepté
			target.send("down", "Free")
			server.run(stun - 20)
			T.expect(string.find(target.model.attributes[DownConfig.ATTRIBUTE], "Tumble") ~= nil, "encore étourdi")
			server.run(21)
			T.expectEqual(target.model.attributes[DownConfig.ATTRIBUTE], "", "libre à la fin de l'étourdissement")
			target.send("start", "AirNeutral", 1)
			T.expect(string.find(target.model.attributes.CombatMove or "", "AirNeutral") ~= nil, "coup accepté")
		end)

		T.it("ne refuse rien à la fin d'un étourdissement, pause usée et corrigée comprises", function()
			for _, percent in { 0, 60, 140 } do
				local server = Loader.new():require("tests/lib/CombatServer")(Loader)()
				local attacker, target = server.join("a", "Novice", 0), server.join("b", "Novice", 2)
				local move = NOVICE.moves.TiltForward
				-- Le second coup est usé : la vraie pause est plus courte que celle prévue par l'attaquant
				for index, pause in { 9, 8 } do
					server.percents.b = percent
					attacker.send("start", "TiltForward", 1)
					server.run(Moves.strikesFrom(move) - 1)
					attacker.send("hit", target.model, 1, index)
					local launch = target.launch
					T.expectEqual(target.launches, index, "coup accepté")
					T.expectEqual(launch.hitlag, pause)
					local answer = server.sent[#server.sent].args
					T.expectEqual(answer[1] .. answer[2] .. ":" .. answer[3], "pause" .. index .. ":" .. pause)
					T.expectEqual(launch.hitstun, Ejection.hitstun(launch.impulse.force))
					-- Il rejoue dès le tick où sa simulation le libère
					server.run(launch.hitlag + launch.hitstun)
					target.send("down", "Free")
					target.send("start", "AirNeutral", 1)
					T.expect(
						string.find(target.model.attributes.CombatMove or "", "AirNeutral") ~= nil,
						string.format("coup %d à %d %% : refusé", index, percent)
					)
					-- L'attaquant enchaîne à la fin de son coup, pause corrigée comprise
					server.run(math.max(Moves.duration(move) + pause - launch.hitlag - launch.hitstun, 0))
				end
			end
		end)

		T.it("projette sans pause, à la même force", function()
			local server = Loader.new():require("tests/lib/CombatServer")(Loader)()
			local holder, target = server.join("a", "Novice", 0), server.join("b", "Novice", 3)
			local kit = NOVICE.moves
			server.percents.b = 50
			holder.send("start", "Grab", 1)
			server.run(kit.Grab.startup)
			holder.send("grab", target.model, 1)
			holder.send("start", "ThrowForward", 1)
			server.run(kit.ThrowForward.startup + 1)
			local launch = target.launch
			T.expectEqual(launch.hitlag, 0)
			T.expectNear(launch.impulse.force, 135.132)
			T.expectEqual(launch.hitstun, 72)
			local held = Fighter.applyHeld(at(0, 0), 2, 0, -1, 60)
			local state = Fighter.applyHit(held, launch)
			T.expectEqual(state.pending, nil, "il part au tick même")
			T.expectNear(state.body.pushX, 135.132 * SPEED * math.cos(math.rad(45)))
			T.expectNear(state.body.pushY, 135.132 * SPEED * math.sin(math.rad(45)))
			T.expectEqual(state.hitstun, 72)
		end)

		T.it("projette avec les dégâts pleins, un coup usé moins fort", function()
			local hit = NOVICE.moves.ThrowForward.hit
			local fresh = Knockback.launch(hit, 62, 100, 1, 1, TUNING, false)
			-- ((6,2 + 37,2) × 1,4 + 18) × 0,7 + 80
			T.expectNear(fresh.impulse.force, 135.132)
			T.expectEqual(fresh.impulse.angle, 45)
			T.expect(Moves.THROWS.ThrowForward)
			local worn = table.clone(NOVICE.moves.TiltForward.hit)
			worn.damage = 10
			T.expect(
				Ejection.force(worn, 60, 100) < Ejection.force(NOVICE.moves.TiltForward.hit, 63, 100),
				"les dégâts usés entrent dans la force"
			)
		end)
	end)
end
