-- Vérifie l'éjection aux règles de la référence (issue #112, Shared.Combat.Ejection) et qu'elle ne change rien tant qu'elle n'est
-- pas choisie : force, étourdissement, angle, poussée qui s'use à part (Movement), murs, plafonds, bords, et serveur.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local CombatPresets = loader:require("src/shared/CombatPresets")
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
	local STAGE = Stages.Test
	local A = CombatPresets.tuning({ ejection = "A" })
	local B = CombatPresets.tuning({ ejection = "B" })
	-- Studs/s pour une unité par image
	local SPEED = 5.2 / 399 * 60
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

	-- Cette méthode permet de faire une éjection de la référence, sans arrêt sur image.
	local function blow(force: number, angle: number, direction: number?)
		local impulse = { force = force, angle = angle, direction = direction or 1 }
		local vx, vy = Ejection.aim(impulse, false)
		return { vx = vx, vy = vy, hitstun = Ejection.hitstun(force), hitlag = 0, impulse = impulse }
	end

	-- Cette méthode permet de lister tout ce qu'inflige un kit.
	local function hitsOf(character)
		local hits = {}
		for slot, move in character.moves do
			if move.hit then
				hits[slot] = move.hit
			end
			for index, hitbox in move.hitboxes do
				if hitbox.hit then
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

	T.describe("Ejection : réglage A, inchangé", function()
		T.it("reste le réglage par défaut", function()
			T.expectEqual(CombatConfig.TUNING.ejection, EjectionConfig.Rules.Current)
			T.expectEqual(CombatPresets.group("ejection").default, "A")
			T.expectEqual(CombatPresets.tuning({}).ejection, EjectionConfig.Rules.Current)
			T.expectEqual(A.ejection, EjectionConfig.Rules.Current)
			T.expectEqual(B.ejection, EjectionConfig.Rules.Reference)
		end)

		T.it("garde la formule et le vol d'avant, sans poussée", function()
			for slot, hit in hitsOf(NOVICE) do
				for _, percent in { 0, 60, 140 } do
					local launch = Knockback.launch(hit, percent, 100, 1, 1, A, true)
					local speed = Knockback.speed(hit, percent, 100, A)
					T.expectNear(math.sqrt(launch.vx ^ 2 + launch.vy ^ 2), speed, 1e-9, slot)
					T.expectEqual(launch.hitstun, Knockback.hitstun(hit, speed), slot)
					T.expectEqual(launch.impulse, nil, slot)
				end
			end
			-- Vol recalculé à la main : gravité allégée, frottement, aucune poussée
			local state = Fighter.applyHit(at(0, 40, SKY), { vx = 60, vy = 50, hitstun = 30, hitlag = 0 }, A)
			local vx, vy = 60, 50
			for _ = 1, 30 do
				state = Fighter.step(state, NEUTRAL, NOVICE, SKY, A)
				vx -= CombatConfig.TUMBLE_DRAG / 60
				vy -= STATS.gravity * CombatConfig.TUMBLE_GRAVITY_SCALE / 60
				T.expectNear(state.body.vx, vx, 1e-9)
				T.expectNear(state.body.vy, vy, 1e-9)
				T.expectEqual(state.body.pushX, 0)
				T.expectEqual(state.body.pushY, 0)
			end
			T.expect(state.launched and not state.pushed, "élan d'éjection à l'ancienne")
		end)
	end)

	T.describe("Ejection : force, étourdissement, angle", function()
		T.it("donne une éjection de la référence à tous les coups des deux kits", function()
			for id, character in Characters do
				local count = 0
				for slot, hit in hitsOf(character) do
					T.expect(hit.push ~= nil, id .. "." .. slot .. " sans éjection de la référence")
					count += 1
				end
				T.expect(count >= 20, id .. " : " .. count .. " coups")
			end
		end)

		T.it("calcule la force d'après le pourcentage, les dégâts, la croissance et la base", function()
			local moves = NOVICE.moves
			-- Direct à 0 % : p = 3 ; ((0,3 + 0,45) × 1,4 + 18) × 0,5 + 8
			T.expectNear(Ejection.force(moves.GroundNeutral.hit, 3, 100), 17.525)
			-- Coup d'élan à 100 % : p = 113 ; (11,3 + 73,45) × 1,4 + 18 + 10
			T.expectNear(Ejection.force(moves.TiltForward.hit, 113, 100), 146.65)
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
			local launch = Knockback.launch(hit, 113, 100, 1, 1, B, true)
			T.expectNear(math.sqrt(launch.vx ^ 2 + launch.vy ^ 2), 146.65 * SPEED, 1e-9)
			T.expectEqual(launch.hitstun, 78)
			T.expectEqual(launch.hitlag, Knockback.hitlag(hit.damage, B))
			T.expectEqual(Ejection.hitstun(0.5), 1)
			T.expectEqual(Ejection.hitstun(60), 32)
		end)

		T.it("ne dépend que d'une conversion : la changer change toutes les vitesses, rien d'autre", function()
			local other = Loader.new()
			other:require("src/shared/EjectionConfig").STUDS_PER_UNIT = 5.2 / 447
			local rescaled = other:require("src/shared/Combat/Ejection")
			local ratio = 399 / 447
			for slot, hit in hitsOf(NOVICE) do
				local before = Ejection.launch(hit, 60, 100, 1, 1, 0, true)
				local after = rescaled.launch(hit, 60, 100, 1, 1, 0, true)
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

		T.it("garde le côté de chaque coup", function()
			for slot, hit in hitsOf(NOVICE) do
				for _, facing in { 1, -1 } do
					for _, side in { 1, -1 } do
						local before = Knockback.launch(hit, 50, 100, facing, side, A)
						local after = Knockback.launch(hit, 50, 100, facing, side, B)
						T.expect(before.vx * after.vx > 0, slot .. " change de côté")
						T.expect(before.vy * after.vy > 0, slot .. " change de sens")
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
				local state = Fighter.applyHit(at(0, 0, SKY), blow(force, 361), B)
				T.expectEqual(state.hitstun, 78)
				for tick = 1, 78 do
					state = Fighter.step(state, NEUTRAL, NOVICE, SKY, B)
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
			state = Fighter.applyHit(state, blow(50, 0), B)
			T.expectEqual(state.body.vx, 0)
			T.expectEqual(state.body.vy, 0)
			T.expectNear(state.body.pushX, 50 * SPEED)
		end)

		T.it("ne dévie pas le vol d'un étourdi qui tient une direction, puis la lui rend", function()
			local function fly(input, ticks)
				local state = Fighter.applyHit(at(0, 0, SKY), blow(50, 70), B)
				for _ = 1, ticks do
					state = Fighter.step(state, input, NOVICE, SKY, B)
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
			T.expect(not held.launched and not held.fallExcess, "plus d'élan d'éjection à l'ancienne")
		end)

		T.it("garde la poussée quand il saute, et l'efface au rebord, dans une prise et au coup suivant", function()
			local state = Fighter.applyHit(at(0, 0, SKY), blow(50, 70), B)
			state.hitstun = 0
			local jump = { moveX = 0, run = false, jump = true, down = false, jumpPressed = true }
			local jumped = Fighter.step(state, jump, NOVICE, SKY, B)
			T.expectEqual(jumped.body.airJumpsLeft, state.body.airJumpsLeft - 1)
			T.expect(jumped.body.pushX > 0 and jumped.body.vy > 50, "le saut s'ajoute à la poussée")

			local held = Fighter.applyHeld(state, 3, 0, 1, 60)
			T.expectEqual(held.body.pushX, 0)
			T.expectEqual(held.body.pushY, 0)
			T.expectEqual(Fighter.beginHold(state, "cible").body.pushX, 0)

			local again = Fighter.applyHit(state, blow(20, 0, -1), B)
			T.expectNear(again.body.pushX, -20 * SPEED)
			T.expectEqual(again.body.pushY, 0)
			local before = Fighter.applyHit(state, { vx = 10, vy = 20, hitstun = 5, hitlag = 0 }, A)
			T.expectEqual(before.body.pushX, 0, "réglage changé en plein vol")
			T.expect(not before.pushed)

			local ledge = at(41.5, -3)
			ledge.body.pushX = -1
			ledge.body.vy = -10
			ledge = Fighter.step(ledge, NEUTRAL, NOVICE, STAGE, B)
			T.expectEqual(ledge.name, States.LedgeHang)
			T.expectEqual(ledge.body.pushX, 0)
		end)
	end)

	T.describe("Ejection : stage", function()
		T.it("fait glisser au sol une cible trop peu poussée, qui tombe si elle sort du bord", function()
			local state = Fighter.applyHit(at(0, 0), blow(30, 361), B)
			T.expectEqual(state.name, States.Stunned)
			local last = state.body.pushX
			T.expectNear(last, 30 * SPEED)
			for _ = 1, Ejection.hitstun(30) do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
				T.expect(state.body.grounded, "reste au sol")
				T.expectEqual(state.name, States.Stunned)
				-- Adhérence 1,5 × frottement 4 × 0,25
				T.expectNear(last - state.body.pushX, 1.5 * SPEED, 1e-9)
				last = state.body.pushX
			end
			T.expect(state.body.x > 1, "a glissé")
			T.expectEqual(state.hitstun, 0)

			local edge = Fighter.applyHit(at(39.5, 0), blow(31, 361), B)
			local fell = false
			for _ = 1, 16 do
				edge = Fighter.step(edge, NEUTRAL, NOVICE, STAGE, B)
				fell = fell or edge.name == States.Tumble
			end
			T.expect(fell and edge.body.y < 0, "tombe du bord, encore étourdi")
		end)

		T.it("figé, n'est pas montré en l'air s'il va glisser", function()
			local launch = blow(30, 361)
			launch.hitlag = 5
			local state = Fighter.applyHit(at(0, 0), launch, B)
			for _ = 1, 5 do
				T.expectEqual(state.name, States.Stunned)
				T.expectEqual(state.body.x, 0)
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
			end
			T.expectNear(state.body.pushX, 30 * SPEED)
			launch = blow(40, 361)
			launch.hitlag = 5
			T.expectEqual(Fighter.applyHit(at(0, 0), launch, B).name, States.Tumble)
			-- La direction se décide à l'impact : soulevée pendant l'arrêt sur image, la cible garde la sienne
			launch = blow(30, 361)
			launch.hitlag = 1
			state = Fighter.applyHit(at(0, 0), launch, B)
			state.body = Movement.launch(state.body, 0, 0)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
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
			local state = Fighter.applyHit(at(0, 0), blow(59, -70), B)
			T.expectEqual(state.name, States.Stunned)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
			T.expect(state.body.grounded and state.body.x > 0)
			T.expectEqual(Fighter.applyHit(at(0, 0), blow(100, -70), B).downKind, DownConfig.Kinds.Tumble)
		end)

		T.it("met à terre à partir de 60, et ne rebondit jamais en dessous", function()
			T.expect(Downed.knocksDown(blow(60, 45)))
			T.expect(not Downed.knocksDown(blow(59.9, 45)))
			local state = Fighter.applyHit(at(0, 8), blow(59, -90), B)
			local ticks = 0
			while state.hitstun > 0 do
				local flying = not state.body.grounded
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
				T.expect(flying or state.body.grounded, "a rebondi")
				ticks += 1
			end
			T.expect(state.body.grounded)
			T.expectEqual(ticks, Ejection.hitstun(59))
			local crash = Fighter.applyHit(at(0, 0), blow(70, 45), B)
			for _ = 1, 200 do
				crash = Fighter.step(crash, NEUTRAL, NOVICE, STAGE, B)
				if crash.name == States.Crash then
					break
				end
			end
			T.expectEqual(crash.name, States.Crash)
			T.expect(crash.body.pushX >= 0 and crash.body.pushY == 0)
		end)

		T.it("arrête la poussée contre un mur et sous un plafond, pas à travers une plateforme", function()
			local wall = stageOf({ { left = 5, right = 10, bottom = -50, top = 100 } })
			local state = Fighter.applyHit(at(0, 0, wall), blow(100, 45), B)
			for _ = 1, 10 do
				state = Fighter.step(state, NEUTRAL, NOVICE, wall, B)
			end
			T.expectNear(state.body.x, 4.5)
			T.expectEqual(state.body.pushX, 0)
			T.expect(state.body.pushY > 0, "la montée continue")

			local ceiling = stageOf({ { left = -20, right = 20, bottom = 12, top = 14 } })
			state = Fighter.applyHit(at(0, 0, ceiling), blow(100, 80), B)
			for _ = 1, 10 do
				state = Fighter.step(state, NEUTRAL, NOVICE, ceiling, B)
				T.expect(state.body.y + STATS.bodyHeight <= 12 + 1e-6, "traverse le plafond")
			end
			T.expectEqual(state.body.pushY, 0)
			T.expect(state.body.pushX > 0 and state.body.vy < 0, "retombe, toujours poussé de côté")

			local thin = stageOf({ { left = -20, right = 20, bottom = 10.5, top = 12, passThrough = true } })
			state = Fighter.applyHit(at(0, 0, thin), blow(100, 90), B)
			local top = 0
			for _ = 1, 200 do
				state = Fighter.step(state, NEUTRAL, NOVICE, thin, B)
				top = math.max(top, state.body.y)
				if state.body.grounded then
					break
				end
			end
			T.expect(top > 15, "monte à travers")
			T.expectEqual(state.body.y, 12, "et s'y pose en retombant")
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
					local state = Fighter.applyHit(at(0, 0, box), blow(force, angle), B)
					for _ = 1, 12 do
						state = Fighter.step(state, NEUTRAL, NOVICE, box, B)
						local x, y = state.body.x, state.body.y
						local inside = math.abs(x) <= 29.5 + 1e-6 and y >= -30 - 1e-6 and y <= 24.8 + 1e-6
						T.expect(inside, string.format("force %d, %d° : sorti en %.1f, %.1f", force, angle, x, y))
					end
				end
			end
		end)

		T.it("s'arrête au bord en roulant, sans poussée en attente", function()
			local state = at(39.8, 0)
			state.downKind = DownConfig.Kinds.RollBack
			state.downDirection = 1
			state.body.pushX = 20
			for _ = 1, 30 do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
				T.expect(state.body.grounded, "tombe du bord")
			end
			T.expectEqual(state.body.pushX, 0)
		end)
	end)

	T.describe("Ejection : décalage pendant la pause", function()
		-- Cette méthode permet de faire passer la pause d'un coup en se décalant une fois au tick `when`.
		local function paused(x: number, y: number, launch, nudge, when: number?)
			launch.hitlag = 8
			local state = Fighter.applyHit(at(x, y), launch, B)
			local names = {}
			for tick = 1, 8 do
				local input = table.clone(NEUTRAL)
				if nudge and tick == (when or 3) then
					input.nudge = { x = nudge[1], y = nudge[2], age = 1 }
				end
				table.insert(names, state.name)
				state = Fighter.step(state, input, NOVICE, STAGE, B)
			end
			return state, names
		end

		T.it("ne change ni la force, ni la direction, ni l'étourdissement", function()
			for _, force in { 20, 40, 100 } do
				for _, height in { 0, 20 } do
					local plain = paused(0, height, blow(force, 361))
					for _, nudge in { { 0, 1 }, { 1, 0 }, { -1, 1 }, { 1, -1 } } do
						local moved = paused(0, height, blow(force, 361), nudge)
						local label = string.format("force %d, hauteur %d, %d ; %d", force, height, nudge[1], nudge[2])
						T.expect(moved.body.x ~= plain.body.x or moved.body.y ~= plain.body.y, label .. " : décalé")
						T.expectEqual(moved.body.pushX, plain.body.pushX, label)
						T.expectEqual(moved.body.pushY, plain.body.pushY, label)
						T.expectEqual(moved.hitstun, plain.hitstun, label)
						T.expectEqual(moved.downKind, plain.downKind, label)
					end
				end
			end
		end)

		T.it("décalée vers le haut, une cible trop peu poussée part à plat, retombe et finit de glisser", function()
			local plain = paused(0, 0, blow(30, 361))
			local state, names = paused(0, 0, blow(30, 361), { 0, 1 })
			T.expect(plain.body.grounded and not state.body.grounded)
			T.expectNear(state.body.y, CombatConfig.PAUSE.nudgeDistance)
			-- La direction est celle de l'impact, au sol : à plat, pas les 43° d'une cible en l'air
			T.expectNear(state.body.pushX, 30 * SPEED)
			T.expectEqual(state.body.pushY, 0)
			for _, name in names do
				T.expectEqual(name, States.Stunned, "un seul nom pendant la pause")
			end
			local top, landed = state.body.y, false
			for _ = 1, Ejection.hitstun(30) do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
				top = math.max(top, state.body.y)
				landed = landed or state.body.grounded
			end
			T.expectNear(top, CombatConfig.PAUSE.nudgeDistance, 1e-9, "ne monte pas plus haut")
			T.expect(landed and state.body.x > 1, "posée, elle glisse encore")
		end)

		T.it("décalée hors du bord, elle tombe avec sa poussée", function()
			local state = paused(39.8, 0, blow(20, 361), { 1, 0 })
			T.expect(not state.body.grounded)
			T.expectNear(state.body.pushX, 20 * SPEED)
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
			T.expectEqual(state.name, States.Tumble)
			T.expect(state.body.y < 0)
		end)

		T.it("ne donne pas de second geste gratuit à une cible qui quitte le sol", function()
			-- Un geste vieux de 3 ticks au 2e tick de la pause date d'avant l'impact, qu'elle soit au sol ou non
			local launch = blow(30, 361)
			launch.hitlag = 8
			local state = Fighter.applyHit(at(0, 0), launch, B)
			local up = table.clone(NEUTRAL)
			up.nudge = { x = 0, y = 1, age = 1 }
			state = Fighter.step(state, up, NOVICE, STAGE, B)
			local ticks = state.ticksInState
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
			T.expectEqual(state.ticksInState, ticks + 1, "la pause se compte depuis l'impact")
		end)
	end)

	T.describe("Ejection : client et serveur", function()
		T.it("donne le même vol quelle que soit la situation vue par le serveur", function()
			local hit = NOVICE.moves.GroundNeutral.hit
			for _, height in { 0, 20 } do
				local seen = {}
				for _, grounded in { true, false } do
					local sent = Knockback.launch(hit, 60, 100, 1, 1, B, grounded)
					local received = table.clone(sent)
					received.impulse = Ejection.parse(table.clone(sent.impulse))
					local state = Fighter.applyHit(at(0, height), received, B)
					for _ = 1, 20 do
						state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
					end
					table.insert(seen, state)
				end
				T.expectEqual(seen[1].body.x, seen[2].body.x)
				T.expectEqual(seen[1].body.y, seen[2].body.y)
				T.expectEqual(seen[1].name, seen[2].name)
			end
			T.expectEqual(Ejection.parse(nil), nil)
			T.expectEqual(Ejection.parse({ force = 3 }), nil)
		end)

		T.it("prévoit assez bien la chute d'un corps qui culbute pour choisir son côté", function()
			local wrong, count = 0, 0
			for _, angle in { 42.5, 80, 86 } do
				for force = 61, 105, 1 do
					local state = Fighter.applyHit(at(0, 0), blow(force, angle), B)
					local guess = nil
					repeat
						state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, B)
						local body = state.body
						if not body.grounded and guess == nil then
							local height = StageGeometry.heightAbove(STAGE, body.x, body.y, 0.5)
							local gravity, cap = Downed.fallOf(STATS, state.hitstun > 0, true)
							local _, vy = Movement.velocity(body)
							local left = Downed.ticksToGround(height, vy, gravity, cap)
							if left < DownConfig.SETTLE_TICKS then
								guess = Downed.isProne(state.tumbleTick + left, state.tumbleSpin)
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
			server.CombatConfig.TUNING.ejection = EjectionConfig.Rules.Reference
			local attacker, target = server.join("a", "Novice", 0), server.join("b", "Novice", 2)
			server.percents.b = 100
			attacker.send("start", "TiltForward", 1)
			server.run(15)
			attacker.send("hit", target.model, 1)
			local launch = target.launch
			T.expectNear(launch.impulse.force, 146.65)
			T.expectEqual(launch.hitstun, 78)
			T.expectEqual(target.model.attributes[DownConfig.ATTRIBUTE] ~= nil, true, "mis à terre")
			local stun = launch.hitlag + launch.hitstun
			T.expectEqual(tonumber(string.match(target.model.attributes.CombatStun, ":(%d+)$")), stun)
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
				server.CombatConfig.TUNING.ejection = EjectionConfig.Rules.Reference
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
			server.CombatConfig.TUNING.ejection = EjectionConfig.Rules.Reference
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
			T.expectNear(launch.impulse.force, 124.401)
			T.expectEqual(launch.hitstun, 66)
			local held = Fighter.applyHeld(at(0, 0), 2, 0, -1, 60)
			local state = Fighter.applyHit(held, launch, B)
			T.expectEqual(state.pending, nil, "il part au tick même")
			T.expectNear(state.body.pushX, 124.401 * SPEED * math.cos(math.rad(45)))
			T.expectNear(state.body.pushY, 124.401 * SPEED * math.sin(math.rad(45)))
			T.expectEqual(state.hitstun, 66)
		end)

		T.it("projette avec les dégâts pleins, un coup usé moins fort", function()
			local hit = NOVICE.moves.ThrowForward.hit
			local fresh = Knockback.launch(hit, 59, 100, 1, 1, B, false)
			-- ((5,9 + 26,55) × 1,4 + 18) × 0,7 + 80
			T.expectNear(fresh.impulse.force, 124.401)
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
