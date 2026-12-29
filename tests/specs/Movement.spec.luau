-- Vérifie la simulation du déplacement (Shared.Movement) avec les stats du premier personnage, sur le stage de test :
-- vitesses au sol, sauts, chute rapide, plateformes traversables, bords, murs, et continuité du mouvement.
return function(T, Loader)
	local loader = Loader.new()
	local Movement = loader:require("src/shared/Movement")
	local MovementConfig = loader:require("src/shared/MovementConfig")
	local Characters = loader:require("src/shared/Characters")
	local Stages = loader:require("src/shared/Stages")

	local STATS = Characters.Novice.movement
	local STAGE = Stages.Test
	local DT = MovementConfig.TICK_DURATION
	local States = Movement.States

	-- Blocs du stage de test (index dans STAGE.platforms)
	local LOW = STAGE.platforms[2].rect
	local HIGH = STAGE.platforms[3].rect
	local FLOOR = STAGE.platforms[1].rect

	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false }
	local RIGHT = { moveX = 1, run = true, jump = false, down = false }
	local LEFT = { moveX = -1, run = true, jump = false, down = false }
	local JUMP = { moveX = 0, run = false, jump = true, down = false }
	local DOWN = { moveX = 0, run = false, jump = false, down = true }

	-- Cette méthode permet d'avancer la simulation de plusieurs ticks avec les mêmes entrées lorsqu'un test rejoue
	-- un scénario ; `onTick` reçoit l'état avant et après chaque tick.
	local function run(state, input, ticks: number, onTick: ((any, any, number) -> ())?)
		for index = 1, ticks do
			local before = state
			state = Movement.step(state, input, STATS, STAGE)
			if onTick then
				onTick(before, state, index)
			end
		end
		return state
	end

	-- Cette méthode permet d'avancer la simulation jusqu'à ce qu'une condition soit vraie lorsqu'un test attend un
	-- événement (atterrissage, sommet) ; retourne l'état et le nombre de ticks, et échoue après `limit` ticks.
	local function runUntil(state, input, condition: (any) -> boolean, limit: number?)
		local max = limit or 600
		for index = 1, max do
			state = Movement.step(state, input, STATS, STAGE)
			if condition(state) then
				return state, index
			end
		end
		error("condition jamais atteinte en " .. max .. " ticks", 2)
	end

	-- Cette méthode permet de créer un combattant au repos, touches relâchées, lorsqu'un test démarre un scénario.
	local function standing(x: number, y: number, facing: number?)
		return run(Movement.newState(x, y, facing or 1, STATS, STAGE), NEUTRAL, 1)
	end

	-- Cette méthode permet de rejouer un saut du sol (touche tenue `holdTicks` ticks) lorsqu'un test en mesure le
	-- profil : hauteur du sommet, ticks de préparation, ticks en l'air.
	local function jumpProfile(holdTicks: number, x: number?)
		local state = standing(x or 0, 0)
		local apex, squat, air = 0, 0, 0
		local tick = 0
		repeat
			tick += 1
			state = Movement.step(state, if tick <= holdTicks then JUMP else NEUTRAL, STATS, STAGE)
			if state.grounded then
				if air == 0 then
					squat += 1
				end
			else
				air += 1
				apex = math.max(apex, state.y)
			end
		until (state.grounded and air > 0) or tick > 600
		return { apex = apex, squatTicks = squat, airTicks = air, state = state }
	end

	-- Cette méthode permet de calculer le sommet attendu d'une impulsion verticale lorsque la gravité est intégrée
	-- tick par tick (vitesse mise à jour avant la position).
	local function expectedApex(speed: number): number
		return speed * speed / (2 * STATS.gravity) - speed * DT / 2
	end

	-- Cette méthode permet de calculer le nombre de ticks qu'il faut pour gagner ou perdre une vitesse à un taux
	-- constant lorsqu'un test vérifie une durée de mise en vitesse ou de freinage.
	local function ticksFor(speed: number, rate: number): number
		return math.ceil(speed / (rate * DT) - 1e-9)
	end

	-- Cette méthode permet de copier les stats du personnage en remplaçant quelques valeurs lorsqu'un test vérifie
	-- un réglage que le personnage n'utilise pas (pause de demi-tour, élan gardé au décollage).
	local function statsWith(overrides: { [string]: number })
		local stats = table.clone(STATS)
		for key, value in overrides do
			stats[key] = value
		end
		return stats
	end

	-- Personnage à inertie : la course accélère et les sauts gardent l'élan (stats de départ de course et de saut à 0)
	local LEGACY = {
		dashSpeed = 0,
		jumpDriftSpeed = 0,
		airJumpRelaunchSpeed = 0,
		jumpSquatDeceleration = 0,
		runSpeed = 24,
		walkSpeed = 10,
		groundAcceleration = 120,
		groundDeceleration = 120,
		turnDeceleration = 180,
	}

	-- Cette méthode permet d'avancer la simulation avec d'autres stats que celles du personnage lorsqu'un test
	-- vérifie une variante ; `onTick` reçoit l'état avant et après chaque tick.
	local function runWith(stats, state, input, ticks: number, onTick: ((any, any, number) -> ())?)
		for index = 1, ticks do
			local before = state
			state = Movement.step(state, input, stats, STAGE)
			if onTick then
				onTick(before, state, index)
			end
		end
		return state
	end

	T.describe("Movement, sol", function()
		T.it("apparaît posé sur le sol, au repos", function()
			local state = Movement.newState(-10, 0, 1, STATS, STAGE)
			T.expectEqual(state.grounded, true)
			T.expectEqual(state.platform, 1)
			T.expectEqual(state.name, States.Idle)
			T.expectEqual(Movement.newState(0, 5, -1, STATS, STAGE).name, States.Fall)
		end)

		T.it("atteint la vitesse de course et la garde", function()
			local state = run(standing(-30, 0), RIGHT, STATS.dashTicks)
			T.expectNear(state.vx, STATS.runSpeed)
			T.expectEqual(state.name, States.Run)
			local startX = state.x
			state = run(state, RIGHT, 30)
			T.expectNear(state.x - startX, STATS.runSpeed / 2, 1e-6, "distance en 0,5 s")
		end)

		T.it("part en course d'un coup, tient le départ, le freine, puis court", function()
			for _, input in { RIGHT, LEFT } do
				local side = input.moveX
				local state = standing(0, 0)
				for tick = 1, STATS.dashTicks do
					local before = state.vx * side
					state = Movement.step(state, input, STATS, STAGE)
					T.expectEqual(state.name, States.Run)
					local speed = state.vx * side
					if tick <= STATS.dashHoldTicks then
						T.expectNear(speed, STATS.dashSpeed, 1e-9, "départ tenu, tick " .. tick)
					elseif tick < STATS.dashTicks then
						T.expectNear(
							before - speed,
							STATS.dashDeceleration * DT,
							1e-9,
							"départ freiné, tick " .. tick
						)
					else
						T.expectNear(speed, STATS.runSpeed, 1e-9, "course au dernier tick du départ")
					end
				end
			end
		end)

		T.it("abandonne le départ de course quand la direction est relâchée, et peut en refaire un", function()
			local state = run(standing(0, 0), RIGHT, 3)
			state = Movement.step(state, NEUTRAL, STATS, STAGE)
			T.expectEqual(state.dash, 0)
			T.expectNear(
				state.vx,
				STATS.dashSpeed - STATS.dashReleaseDeceleration * DT,
				1e-9,
				"freinage du départ relâché"
			)
			state = run(state, NEUTRAL, 60)
			T.expectEqual(state.vx, 0)
			T.expectNear(Movement.step(state, LEFT, STATS, STAGE).vx, -STATS.dashSpeed)
		end)

		T.it("accélère sans départ de course quand le personnage n'en a pas", function()
			local stats = statsWith(LEGACY)
			local state = runWith(stats, standing(-30, 0), RIGHT, 1)
			T.expectNear(state.vx, stats.groundAcceleration * DT)
			state = runWith(stats, state, RIGHT, ticksFor(stats.runSpeed, stats.groundAcceleration) - 1)
			T.expectNear(state.vx, stats.runSpeed)
		end)

		T.it("marche à la vitesse de marche, dosée par l'inclinaison", function()
			local walk = { moveX = 1, run = false, jump = false, down = false }
			local state = run(standing(-30, 0), walk, 30)
			T.expectNear(state.vx, STATS.walkSpeed)
			T.expectEqual(state.name, States.Walk)
			T.expect(STATS.walkSpeed < STATS.runSpeed, "marche plus lente que course")

			local half = { moveX = -0.5, run = false, jump = false, down = false }
			state = run(standing(0, 0), half, 30)
			T.expectNear(state.vx, -STATS.walkSpeed / 2)
			T.expectEqual(state.facing, -1)
		end)

		T.it("ralentit de la course à la marche sans à-coup", function()
			local walk = { moveX = 1, run = false, jump = false, down = false }
			local state = run(standing(-30, 0), RIGHT, 30)
			run(state, walk, 30, function(before, after)
				T.expect(after.vx <= before.vx + 1e-9, "la vitesse ne remonte pas")
				T.expect(
					before.vx - after.vx <= STATS.groundDeceleration * DT + 1e-9,
					"freinage borné par groundDeceleration"
				)
				T.expect(after.vx >= STATS.walkSpeed - 1e-9, "ne passe pas sous la vitesse de marche")
			end)
		end)

		T.it("freine jusqu'à l'arrêt sans repartir en arrière", function()
			local state = run(standing(-30, 0), RIGHT, 30)
			local stopTicks = 0
			state = run(state, NEUTRAL, 60, function(_, after, index)
				T.expect(after.vx >= 0, "la vitesse ne change pas de signe")
				if after.vx > 0 then
					stopTicks = index
				end
			end)
			T.expectEqual(state.vx, 0)
			T.expectEqual(state.name, States.Idle)
			-- Le dernier tick où la vitesse est encore positive précède celui de l'arrêt
			T.expectEqual(stopTicks + 1, ticksFor(STATS.runSpeed, STATS.groundDeceleration), "ticks d'arrêt")
		end)

		T.it("fait demi-tour : se retourne tout de suite, perd son élan, puis repart", function()
			local state = run(standing(-30, 0), RIGHT, 30)
			local startX = state.x
			state = Movement.step(state, LEFT, STATS, STAGE)
			T.expectEqual(state.facing, -1)
			T.expectEqual(state.name, States.Skid)
			T.expect(state.vx > 0, "glisse encore vers la droite")
			local previousVx = state.vx
			local reversed, ticks = runUntil(state, LEFT, function(s)
				-- L'élan se perd au freinage du demi-tour ; une fois perdu, un départ de course repart dans l'autre sens
				if s.vx > 0 then
					T.expect(
						previousVx - s.vx <= STATS.turnDeceleration * DT + 1e-9,
						"freinage borné par turnDeceleration"
					)
				end
				previousVx = s.vx
				return s.vx <= -STATS.runSpeed
			end)
			T.expectEqual(reversed.name, States.Run)
			T.expect(reversed.x < startX + STATS.runSpeed, "le demi-tour ne glisse pas plus d'une seconde de course")
			local expected = ticksFor(STATS.runSpeed, STATS.turnDeceleration) + 1
			T.expect(
				math.abs(ticks + 1 - expected) <= 1,
				string.format("demi-tour complet en %d ticks, attendu %d", ticks + 1, expected)
			)
		end)

		T.it("reprend sa course quand le demi-tour est annulé avant l'arrêt", function()
			local state = run(standing(-30, 0), RIGHT, 30)
			state = run(state, LEFT, 2)
			T.expect(state.vx > 0, "glisse encore vers la droite")
			local before = state.vx
			state = Movement.step(state, RIGHT, STATS, STAGE)
			local gain = math.min(STATS.groundAcceleration * DT, STATS.runSpeed - before)
			T.expectNear(state.vx - before, gain, 1e-9, "accélère de nouveau vers la droite")
			T.expectEqual(state.name, States.Run)
		end)

		T.it("change de sens à la marche sans glisser comme en course", function()
			local walkRight = { moveX = 1, run = false, jump = false, down = false }
			local walkLeft = { moveX = -1, run = false, jump = false, down = false }
			local state = run(standing(0, 0), walkRight, 30)
			T.expectNear(state.vx, STATS.walkSpeed)
			local startX = state.x
			local farthest = startX
			local _, ticks = runUntil(state, walkLeft, function(s)
				farthest = math.max(farthest, s.x)
				T.expect(s.name ~= States.Skid, "pas de freinage affiché sous la vitesse de marche")
				return s.vx <= -STATS.walkSpeed
			end)
			local expected = ticksFor(STATS.walkSpeed, STATS.turnDeceleration)
				+ ticksFor(STATS.walkSpeed, STATS.groundAcceleration)
			T.expect(math.abs(ticks - expected) <= 1, string.format("%d ticks, attendu %d", ticks, expected))
			T.expect(farthest - startX < 1, string.format("%.2f stud de glisse à la marche", farthest - startX))
		end)
	end)

	T.describe("Movement, sauts", function()
		T.it("décolle après le délai d'impulsion", function()
			local state = standing(0, 0)
			for tick = 1, STATS.jumpSquatTicks do
				state = Movement.step(state, JUMP, STATS, STAGE)
				T.expectEqual(state.grounded, true, "tick " .. tick)
				T.expectEqual(state.name, States.JumpSquat)
			end
			state = Movement.step(state, JUMP, STATS, STAGE)
			T.expectEqual(state.grounded, false)
			T.expectEqual(state.name, States.Jump)
			T.expect(state.y > 0, "a quitté le sol")
		end)

		T.it("saute haut quand la touche est tenue", function()
			local profile = jumpProfile(600)
			T.expectNear(profile.apex, expectedApex(STATS.jumpSpeed), 0.01)
			T.expectEqual(profile.squatTicks, STATS.jumpSquatTicks)
			T.expect(profile.apex > LOW.top + 0.5, "le saut haut dépasse la plateforme basse")
			-- Ni sec ni flottant : entre 0,6 et 1,4 s en l'air
			local airTime = profile.airTicks * DT
			T.expect(airTime > 0.6 and airTime < 1.4, string.format("saut haut de %.2f s", airTime))
			T.expectEqual(profile.state.y, 0)
			T.expectEqual(profile.state.name, States.Land)
		end)

		T.it("saute court quand la touche est relâchée avant l'impulsion", function()
			local short = jumpProfile(1)
			local full = jumpProfile(600)
			T.expectNear(short.apex, expectedApex(STATS.shortHopSpeed), 0.01)
			T.expect(short.apex < full.apex * 0.6, "nettement plus bas que le saut haut")
			T.expect(short.airTicks < full.airTicks, "et plus bref")
		end)

		T.it("donne le saut court pour tout appui bref, même relâché après le décollage", function()
			-- Un appui au clavier dure 60 à 120 ms : il se relâche après l'impulsion (50 ms), jamais avant
			local short = jumpProfile(1).apex
			for hold = 2, 7 do
				local apex = jumpProfile(hold).apex
				T.expect(
					math.abs(apex - short) < 0.35,
					string.format("appui de %d ticks : %.2f studs, saut court %.2f", hold, apex, short)
				)
			end
		end)

		T.it("monte d'autant plus haut que la touche est tenue longtemps", function()
			local previous = jumpProfile(1).apex
			local full = jumpProfile(600).apex
			for hold = 2, 30 do
				local apex = jumpProfile(hold).apex
				-- 0,35 stud : la reprise de la trajectoire du saut court est calculée en continu, la simulation avance
				-- par ticks ; l'écart reste sous un tiers de stud
				T.expect(apex >= previous - 0.35, "tenue de " .. hold .. " ticks : hauteur en baisse")
				T.expect(apex <= full + 1e-9, "tenue de " .. hold .. " ticks : dépasse le saut haut")
				previous = apex
			end
			T.expectNear(previous, full, 1e-9, "tenue jusqu'au sommet = saut haut")
		end)

		T.it("donne un seul saut en l'air, rechargé à l'atterrissage", function()
			local state = runUntil(standing(0, 0), JUMP, function(s)
				return not s.grounded and s.vy <= 0
			end)
			local apex = state.y
			T.expectEqual(state.airJumpsLeft, 1)

			state = Movement.step(state, NEUTRAL, STATS, STAGE)
			state = Movement.step(state, JUMP, STATS, STAGE)
			T.expectEqual(state.name, States.AirJump)
			T.expectEqual(state.airJumpsLeft, 0)
			local top = runUntil(state, JUMP, function(s)
				return s.vy <= 0
			end)
			T.expectNear(top.y - apex, expectedApex(STATS.airJumpSpeed), 0.2)

			-- Troisième appui : plus de saut
			state = Movement.step(top, NEUTRAL, STATS, STAGE)
			state = Movement.step(state, JUMP, STATS, STAGE)
			T.expect(state.vy < 0, "pas de troisième saut")

			local landed = runUntil(state, NEUTRAL, function(s)
				return s.grounded
			end)
			T.expectEqual(landed.airJumpsLeft, STATS.airJumps)
		end)

		T.it("repart dans la direction tenue avec le saut en l'air, quand le personnage a une relance", function()
			local stats = statsWith({ airJumpRelaunchSpeed = STATS.airMaxSpeed })
			local state = run(standing(-20, 0), RIGHT, 30)
			state = runUntil(state, { moveX = 1, run = true, jump = true, down = false }, function(s)
				return not s.grounded and s.vy <= 0
			end)
			T.expect(state.vx > 0, "élan vers la droite")
			state = Movement.step(state, LEFT, stats, STAGE)
			state = Movement.step(state, { moveX = -1, run = true, jump = true, down = false }, stats, STAGE)
			T.expectEqual(state.name, States.AirJump)
			T.expectNear(state.vx, -stats.airJumpRelaunchSpeed)
			T.expectEqual(state.facing, 1, "saut en l'air arrière : le regard reste")
		end)

		T.it("recule au saut en l'air arrière sans jamais inverser sa vitesse d'un coup", function()
			-- Avec les stats du personnage : à contresens, la vitesse après le saut en l'air ne dépasse pas la relance
			-- du personnage, plus un tick de contrôle aérien
			local state = run(standing(-20, 0), RIGHT, 30)
			state = runUntil(state, { moveX = 1, run = true, jump = true, down = false }, function(s)
				return not s.grounded and s.vy <= 0
			end)
			state = Movement.step(state, LEFT, STATS, STAGE)
			state = Movement.step(state, { moveX = -1, run = true, jump = true, down = false }, STATS, STAGE)
			T.expectEqual(state.name, States.AirJump)
			T.expectEqual(state.facing, 1)
			T.expect(state.vx <= 0, "l'élan contraire est annulé")
			T.expect(
				-state.vx <= STATS.airJumpRelaunchSpeed + STATS.airAcceleration * DT + 1e-9,
				string.format("%.1f studs/s dans l'autre sens au tick du saut", -state.vx)
			)
		end)

		T.it("remplace l'élan par la direction tenue, au saut du sol comme au saut en l'air", function()
			-- En pleine course : la vitesse du décollage ne dépend que du stick (plus un tick de contrôle aérien)
			for _, tilt in { -1, -0.5, 0, 0.5, 1 } do
				local hold = { moveX = tilt, run = false, jump = true, down = false }
				local state = run(standing(-30, 0), RIGHT, 20)
				state = runUntil(state, hold, function(s)
					return not s.grounded
				end)
				local control = STATS.airAcceleration * DT + 1e-9
				local ground = string.format("saut du sol, stick à %.1f", tilt)
				T.expect(math.abs(state.vx - STATS.jumpDriftSpeed * tilt) <= control, ground)

				state = run(state, RIGHT, 20)
				T.expect(state.vx > 0, "élan vers la droite")
				state = Movement.step(state, hold, STATS, STAGE)
				T.expectEqual(state.name, States.AirJump)
				local air = string.format("saut en l'air, stick à %.1f", tilt)
				T.expect(math.abs(state.vx - STATS.airJumpRelaunchSpeed * tilt) <= control, air)
			end
		end)

		T.it("annule seulement l'élan contraire au saut en l'air quand la relance est nulle", function()
			local stats = statsWith(LEGACY)
			local leftJump = { moveX = -1, run = true, jump = true, down = false }
			local rightJump = { moveX = 1, run = true, jump = true, down = false }
			local state = runWith(stats, standing(-20, 0), RIGHT, 30)
			state = runWith(stats, state, rightJump, 30)
			T.expectEqual(state.grounded, false)
			local drifting = runWith(stats, state, RIGHT, 1)
			T.expect(drifting.vx > 0, "élan vers la droite")

			-- À contresens : l'élan est annulé, rien n'est donné dans l'autre sens au-delà du contrôle aérien d'un tick
			local reversed = Movement.step(drifting, leftJump, stats, STAGE)
			T.expectEqual(reversed.name, States.AirJump)
			T.expectNear(reversed.vx, -stats.airAcceleration * DT, 1e-9)

			-- Dans le sens de l'élan : il est gardé tel quel
			local kept = Movement.step(drifting, rightJump, stats, STAGE)
			T.expectEqual(kept.name, States.AirJump)
			T.expect(kept.vx >= drifting.vx - stats.airDeceleration * DT - 1e-9, "élan gardé dans le sens tenu")
		end)

		T.it(
			"garde l'élan de la course pendant la préparation du saut quand le freinage du décollage est nul",
			function()
				local kept = statsWith({ jumpSquatDeceleration = 0 })
				local braked = statsWith({ jumpSquatDeceleration = STATS.groundDeceleration })
				-- Direction relâchée, ou ramenée à la marche (stick qui revient, touche de marche) à l'appui sur saut :
				-- dans les deux cas seule la préparation freine, au taux du décollage
				local walkJump = { moveX = 1, run = false, jump = true, down = false }
				for _, case in { { stats = kept, loss = 0 }, { stats = braked, loss = STATS.groundDeceleration * DT } } do
					for _, input in { JUMP, walkJump } do
						local state = runWith(case.stats, standing(-30, 0), RIGHT, 30)
						T.expectNear(state.vx, STATS.runSpeed)
						state = runWith(case.stats, state, input, case.stats.jumpSquatTicks, function(before, after)
							T.expectEqual(after.name, States.JumpSquat)
							T.expectNear(before.vx - after.vx, case.loss, 1e-9, "perte par tick de préparation")
						end)
					end
				end
			end
		)

		T.it("dose la relance du saut en l'air selon l'inclinaison du stick", function()
			local stats = statsWith({ airJumpRelaunchSpeed = STATS.airMaxSpeed })
			-- Saut sur place sans direction, puis saut en l'air avec le stick à peine incliné, ou à fond
			local state = runUntil(standing(0, 0), JUMP, function(s)
				return not s.grounded and s.vy <= 0
			end)
			state = Movement.step(state, NEUTRAL, stats, STAGE)
			T.expectEqual(state.vx, 0)
			for _, tilt in { 0.2, 1 } do
				local jumped =
					Movement.step(state, { moveX = tilt, run = false, jump = true, down = false }, stats, STAGE)
				T.expectEqual(jumped.name, States.AirJump)
				T.expectNear(
					jumped.vx,
					stats.airJumpRelaunchSpeed * tilt,
					1e-9,
					string.format("stick incliné à %.1f : vitesse après le saut en l'air", tilt)
				)
			end
		end)

		T.it("saute du bord quand le saut est appuyé juste avant de quitter le bloc", function()
			local hold = { moveX = 1, run = true, jump = true, down = false }
			-- Appuis faits de plus en plus près du bord droit du sol, en pleine course
			for _, startX in { FLOOR.right - 3, FLOOR.right - 1.5, FLOOR.right - 1, FLOOR.right - 0.5, FLOOR.right } do
				local state = run(standing(FLOOR.right - 12, 0), RIGHT, 12)
				state = runUntil(state, RIGHT, function(s)
					return s.x >= startX
				end)
				T.expectEqual(state.grounded, true, "encore au sol à l'appui")
				local apex = 0
				run(state, hold, 40, function(_, after)
					apex = math.max(apex, after.y)
				end)
				T.expect(apex > 12, string.format("appui à x = %.1f : sommet de %.2f studs", state.x, apex))
			end
		end)

		T.it("ignore un appui que les entrées déclarent pris par l'interface, même touche tenue", function()
			local taken = { moveX = 0, run = false, jump = true, down = true, jumpPressed = false, downPressed = false }
			local state = run(standing(-20, LOW.top), taken, 10)
			T.expectEqual(state.grounded, true)
			T.expectEqual(state.y, LOW.top, "ne descend pas de la plateforme")
			T.expectEqual(state.name, States.Idle)

			local pressed = { moveX = 0, run = false, jump = true, down = false, jumpPressed = true }
			state = Movement.step(state, pressed, STATS, STAGE)
			T.expectEqual(state.name, States.JumpSquat)
		end)

		T.it("sert au sol un saut appuyé juste avant d'atterrir, quand le saut en l'air est déjà pris", function()
			local state = runUntil(standing(0, 0), JUMP, function(s)
				return not s.grounded
			end)
			state = Movement.step(state, NEUTRAL, STATS, STAGE)
			state = Movement.step(state, JUMP, STATS, STAGE)
			T.expectEqual(state.airJumpsLeft, 0)
			state = runUntil(state, NEUTRAL, function(s)
				return s.vy < 0 and s.y < 0.9
			end)
			state = Movement.step(state, JUMP, STATS, STAGE)
			local squat = runUntil(state, NEUTRAL, function(s)
				return s.grounded
			end, 5)
			squat = Movement.step(squat, NEUTRAL, STATS, STAGE)
			T.expectEqual(squat.name, States.JumpSquat)
		end)

		T.it("ne saute pas à l'apparition avec une touche déjà tenue", function()
			local state = run(Movement.newState(0, 0, 1, STATS, STAGE), JUMP, 10)
			T.expectEqual(state.grounded, true)
			T.expectEqual(state.name, States.Idle)
		end)

		T.it("atteint la plateforme basse d'un saut haut, la plus haute avec le saut en l'air", function()
			local hold = { moveX = 0, run = false, jump = true, down = false }
			local state = runUntil(standing(-20, 0), hold, function(s)
				return s.grounded and s.y > 0
			end)
			T.expectEqual(state.y, LOW.top)
			T.expectEqual(STAGE.platforms[state.platform].name, "PlateformeBasse")

			state = runUntil(standing(18, 0), hold, function(s)
				return not s.grounded and s.vy <= 0
			end)
			T.expect(state.y < HIGH.top, "le saut haut seul n'atteint pas la plateforme haute")
			state = Movement.step(state, NEUTRAL, STATS, STAGE)
			state = runUntil(state, hold, function(s)
				return s.grounded
			end)
			T.expectEqual(state.y, HIGH.top)
			T.expectEqual(STAGE.platforms[state.platform].name, "PlateformeHaute")
		end)
	end)

	T.describe("Movement, regard", function()
		local WINDOW = MovementConfig.BACK_JUMP_TURN_TICKS
		local BACK_WALK = { moveX = -1, run = false, jump = false, down = false }
		local BACK_JUMP = { moveX = -1, run = true, jump = true, down = false }

		-- Cette méthode permet d'avancer jusqu'au décollage, touches tenues, lorsqu'un test juge le regard d'un saut :
		-- il vérifie qu'il ne change plus dès que le saut se prépare.
		local function takeOff(state, input)
			local facing: number? = nil
			return runUntil(state, input, function(s)
				if s.name == States.JumpSquat then
					facing = facing or s.facing
					T.expectEqual(s.facing, facing, "regard fixe pendant la préparation")
				end
				return not s.grounded
			end, STATS.jumpSquatTicks + 1)
		end

		T.it("ne change jamais en l'air, quelle que soit la direction tenue", function()
			for _, facing in { 1, -1 } do
				local state = takeOff(standing(0, 0, facing), JUMP)
				for tick = 1, 400 do
					-- Direction qui alterne, sauts en l'air et chute rapide compris
					local input = {
						moveX = if tick // 7 % 2 == 0 then -facing else facing,
						run = true,
						jump = tick % 11 < 4,
						down = tick % 23 > 20,
					}
					state = Movement.step(state, input, STATS, STAGE)
					if state.grounded then
						break
					end
					T.expectEqual(state.facing, facing)
				end
			end
		end)

		T.it("se tourne au premier tick au sol quand la direction est tenue à l'atterrissage", function()
			local state = takeOff(standing(0, 0), JUMP)
			state = runUntil(state, LEFT, function(s)
				return s.grounded
			end)
			T.expectEqual(state.facing, 1, "encore le regard du saut au contact")
			T.expectEqual(Movement.step(state, LEFT, STATS, STAGE).facing, -1)
		end)

		T.it("donne un saut arrière quand arrière est pressé juste avant le saut", function()
			for _, hold in { LEFT, BACK_WALK } do
				for gap = 0, WINDOW do
					-- `gap` ticks entre le demi-tour et l'appui sur saut
					local state = if gap > 0 then run(standing(0, 0), hold, gap) else standing(0, 0)
					local x = state.x
					T.expectEqual(state.facing, if gap > 0 then -1 else 1)
					state = takeOff(state, { moveX = -1, run = hold.run, jump = true, down = false })
					T.expectEqual(state.facing, 1, "écart de " .. gap .. " ticks : regard d'avant le demi-tour")
					T.expect(state.vx < 0 and state.x < x, "il part en arrière")
				end
			end
		end)

		T.it("donne un saut arrière quand arrière est pressé pendant la préparation du saut", function()
			for delay = 1, STATS.jumpSquatTicks do
				local state = run(standing(0, 0), JUMP, delay)
				state = takeOff(state, BACK_JUMP)
				T.expectEqual(state.facing, 1, "arrière " .. delay .. " ticks après le saut")
				T.expect(state.vx < 0, "il part en arrière")
			end
		end)

		T.it("donne un saut avant après un demi-tour voulu", function()
			for _, hold in { LEFT, BACK_WALK } do
				local state = takeOff(run(standing(0, 0), hold, WINDOW + 1), BACK_JUMP)
				T.expectEqual(state.facing, -1)
				T.expect(state.vx < 0)
			end
		end)

		T.it("donne un saut avant depuis la course, même juste après un demi-tour", function()
			local running = run(standing(-20, 0), RIGHT, 30)
			T.expectEqual(takeOff(running, { moveX = 1, run = true, jump = true, down = false }).facing, 1)
			-- Demi-tour contre l'élan de la course : il est voulu, le saut part vers l'avant de l'autre côté
			local state = takeOff(run(running, LEFT, 2), BACK_JUMP)
			T.expectEqual(state.facing, -1)
			T.expect(state.vx < 0)
		end)

		T.it("n'annule rien quand la direction est revenue au regard de départ", function()
			for _, isRunning in { true, false } do
				local back = { moveX = -1, run = isRunning, jump = false, down = false }
				local forward = { moveX = 1, run = isRunning, jump = false, down = false }
				local state = run(run(standing(0, 0), back, 1), forward, 1)
				state = takeOff(state, { moveX = 1, run = isRunning, jump = true, down = false })
				T.expectEqual(state.facing, 1)
			end
		end)

		T.it("enchaîne les sauts arrière en tenant arrière, saut pressé juste avant ou après le sol", function()
			for offset = -MovementConfig.JUMP_BUFFER_TICKS + 1, WINDOW do
				local state = takeOff(standing(0, 0), BACK_JUMP)
				state.airJumpsLeft = 0
				local _, ticks = runUntil(state, LEFT, function(s)
					return s.grounded
				end)
				state = run(state, LEFT, ticks + offset)
				state = runUntil(state, BACK_JUMP, function(s)
					return s.name == States.JumpSquat
				end, MovementConfig.JUMP_BUFFER_TICKS + 1)
				T.expectEqual(takeOff(state, BACK_JUMP).facing, 1, "saut pressé " .. offset .. " ticks après le sol")
			end
		end)

		T.it("suit la même règle au stick, incliné peu à peu", function()
			local state = standing(0, 0)
			for _, tilt in { 0.2, 0.5, 1 } do
				state =
					Movement.step(state, { moveX = -tilt, run = tilt == 1, jump = false, down = false }, STATS, STAGE)
			end
			T.expectEqual(state.facing, -1)
			state = takeOff(state, BACK_JUMP)
			T.expectEqual(state.facing, 1)
			T.expect(state.vx < 0)
		end)
	end)

	T.describe("Movement, air", function()
		T.it("limite le contrôle aérien à airMaxSpeed", function()
			local hold = { moveX = 1, run = true, jump = true, down = false }
			local state = runUntil(standing(0, 0), JUMP, function(s)
				return not s.grounded
			end)
			local maxSpeed = 0
			-- Le temps d'atteindre airMaxSpeed depuis l'arrêt, puis quelques ticks de plus, toujours en l'air
			state = run(state, hold, ticksFor(STATS.airMaxSpeed, STATS.airAcceleration) + 3, function(before, after)
				maxSpeed = math.max(maxSpeed, after.vx)
				T.expect(
					after.vx - before.vx <= STATS.airAcceleration * DT + 1e-9,
					"accélération bornée par airAcceleration"
				)
			end)
			T.expectEqual(state.grounded, false)
			T.expectNear(maxSpeed, STATS.airMaxSpeed, 1e-6)
		end)

		T.it("change de sens en l'air progressivement, jamais d'un coup", function()
			local state = Movement.newState(0, 200, 1, STATS, STAGE)
			state = runUntil(state, RIGHT, function(s)
				return s.vx >= STATS.airMaxSpeed
			end)
			local _, ticks = runUntil(state, LEFT, function(s)
				return s.vx <= -STATS.airMaxSpeed
			end)
			-- Un tick d'écart au plus : la durée tombe juste, l'arrondi peut en ajouter un
			local expected = ticksFor(2 * STATS.airMaxSpeed, STATS.airAcceleration)
			T.expect(math.abs(ticks - expected) <= 1, string.format("%d ticks, attendu %d", ticks, expected))
			T.expect(
				STATS.airAcceleration < STATS.groundAcceleration,
				"le contrôle en l'air est plus faible que le contrôle au sol"
			)
		end)

		T.it(
			"garde l'élan d'un saut en course quand le personnage a de l'inertie, et le freine sans coupure",
			function()
				local stats = statsWith(LEGACY)
				stats.airMaxSpeed = 19
				local hold = { moveX = 1, run = true, jump = true, down = false }
				local state = runWith(stats, standing(-30, 0), RIGHT, 30)
				local worstDrop = 0
				-- Préparation du saut, puis quelques ticks en l'air : l'élan de la course est encore là
				state = runWith(stats, state, hold, stats.jumpSquatTicks + 6, function(before, after)
					worstDrop = math.max(worstDrop, before.vx - after.vx)
				end)
				T.expectEqual(state.grounded, false)
				T.expect(state.vx > stats.airMaxSpeed, "encore plus rapide que le contrôle aérien")
				-- Puis il revient à airMaxSpeed et s'y tient, toujours sans coupure, avant d'atterrir
				local bleed = ticksFor(stats.runSpeed - stats.airMaxSpeed, stats.airDeceleration)
				state = runWith(stats, state, hold, bleed, function(before, after)
					worstDrop = math.max(worstDrop, before.vx - after.vx)
				end)
				T.expectEqual(state.grounded, false)
				T.expectNear(state.vx, stats.airMaxSpeed)
				T.expect(worstDrop <= stats.airDeceleration * DT + 1e-9, "freinage borné par airDeceleration")
			end
		)

		T.it("plafonne la chute à maxFallSpeed", function()
			local state = Movement.newState(60, 60, 1, STATS, STAGE)
			state = run(state, NEUTRAL, 60)
			T.expectNear(state.vy, -STATS.maxFallSpeed)
			T.expectEqual(state.name, States.Fall)
		end)

		T.it("passe en chute rapide avec bas pendant la descente, pas pendant la montée", function()
			local state = runUntil(standing(0, 0), JUMP, function(s)
				return not s.grounded
			end)
			-- Bas appuyé puis relâché pendant la montée : rien
			state = Movement.step(state, { moveX = 0, run = false, jump = true, down = true }, STATS, STAGE)
			T.expect(state.vy > 0, "monte toujours")
			T.expectEqual(state.fastFalling, false)
			state = runUntil(state, JUMP, function(s)
				return s.vy <= 0
			end)
			T.expectEqual(state.name, States.Fall)

			local normal = select(
				2,
				runUntil(state, NEUTRAL, function(s)
					return s.grounded
				end)
			)
			local fast = Movement.step(state, DOWN, STATS, STAGE)
			T.expectEqual(fast.name, States.FastFall)
			T.expectNear(fast.vy, -STATS.fastFallSpeed)
			local landed, fastTicks = runUntil(fast, DOWN, function(s)
				return s.grounded
			end)
			T.expect(
				fastTicks + 1 < normal * 0.7,
				string.format("chute rapide %d ticks, normale %d", fastTicks, normal)
			)
			T.expectEqual(landed.fastFalling, false)
			T.expectEqual(landed.y, 0)
		end)

		T.it("déclenche la chute rapide au sommet si bas est appuyé en montée et tenu", function()
			local state = runUntil(standing(0, 0), JUMP, function(s)
				return not s.grounded
			end)
			local hold = { moveX = 0, run = false, jump = true, down = true }
			state = Movement.step(state, hold, STATS, STAGE)
			state = runUntil(state, hold, function(s)
				return s.vy <= 0
			end)
			T.expectEqual(state.name, States.FastFall)
		end)

		T.it("annule la chute rapide avec le saut en l'air", function()
			local state = runUntil(standing(0, 0), JUMP, function(s)
				return not s.grounded and s.vy <= 0
			end)
			state = Movement.step(state, DOWN, STATS, STAGE)
			T.expectEqual(state.fastFalling, true)
			state = Movement.step(state, { moveX = 0, run = false, jump = true, down = true }, STATS, STAGE)
			T.expectEqual(state.name, States.AirJump)
			T.expectEqual(state.fastFalling, false)
		end)
	end)

	T.describe("Movement, plateformes traversables", function()
		T.it("traverse la plateforme en montant, sans être freiné", function()
			local state = standing(-20, 0)
			local crossed = false
			runUntil(state, JUMP, function(s)
				return not s.grounded and s.vy <= 0
			end)
			state = run(state, JUMP, 40, function(before, after)
				if before.y < LOW.top and after.y >= LOW.top then
					crossed = true
					T.expectNear(before.vy - after.vy, STATS.gravity * DT, 1e-9, "seule la gravité agit")
				end
			end)
			T.expect(crossed, "le saut doit croiser le dessus de la plateforme")
		end)

		T.it("atterrit dessus en descendant, exactement sur le dessus", function()
			local state = runUntil(standing(-20, 0), JUMP, function(s)
				return s.grounded and s.y > 0
			end)
			T.expectEqual(state.y, LOW.top)
			T.expectEqual(state.vy, 0)
			T.expectEqual(state.name, States.Land)
			T.expectEqual(state.platform, 2)
			state = run(state, NEUTRAL, STATS.landingTicks)
			T.expectEqual(state.name, States.Idle)
			T.expectEqual(state.y, LOW.top)
		end)

		T.it("ne s'y pose pas quand le sommet du saut reste sous le dessus", function()
			-- Saut court sous la plateforme basse : les pieds restent sous le dessus, on retombe au sol
			local profile = jumpProfile(1, -20)
			T.expect(profile.apex < LOW.top, "le saut court n'atteint pas la plateforme")
			T.expectEqual(profile.state.y, 0)
		end)

		T.it("en descend avec bas, puis se pose sur le sol", function()
			local state = standing(-20, LOW.top)
			T.expectEqual(state.platform, 2)
			state = Movement.step(state, DOWN, STATS, STAGE)
			T.expectEqual(state.grounded, false)
			T.expectEqual(state.name, States.Fall)
			-- Bas toujours tenu : pas de chute rapide (l'appui a été fait au sol), pas de retour sur la plateforme
			local landed, ticks = runUntil(state, DOWN, function(s)
				return s.grounded
			end)
			T.expectEqual(landed.y, 0)
			T.expectEqual(landed.platform, 1)
			local expected = math.sqrt(2 * LOW.top / STATS.gravity) / DT
			T.expect(
				math.abs(ticks - expected) <= 2,
				string.format("chute normale : %d ticks, attendu %.1f", ticks, expected)
			)
		end)

		T.it("se repose dessus si l'on remonte au travers après en être descendu", function()
			local state = Movement.step(standing(-20, LOW.top), DOWN, STATS, STAGE)
			state = run(state, NEUTRAL, 6)
			T.expect(state.y < LOW.top, "sous la plateforme")
			state = Movement.step(state, JUMP, STATS, STAGE)
			T.expectEqual(state.name, States.AirJump)
			state = runUntil(state, NEUTRAL, function(s)
				return s.grounded
			end)
			T.expectEqual(state.y, LOW.top)
		end)

		T.it("reste sur le sol plein quand bas est appuyé", function()
			local state = run(standing(0, 0), DOWN, 10)
			T.expectEqual(state.grounded, true)
			T.expectEqual(state.y, 0)
		end)

		T.it("retombe sur la plateforme après une chute rapide, bas tenu", function()
			local state = runUntil(standing(-20, 0), JUMP, function(s)
				return not s.grounded and s.vy <= 0 and s.y > LOW.top
			end)
			state = runUntil(state, DOWN, function(s)
				return s.grounded
			end)
			T.expectEqual(state.y, LOW.top)
			state = run(state, DOWN, 20)
			T.expectEqual(state.y, LOW.top, "bas tenu depuis la chute ne fait pas redescendre")
		end)
	end)

	T.describe("Movement, bords et murs", function()
		T.it("tombe en marchant hors d'une plateforme, avec son saut en l'air", function()
			local state = standing(LOW.right - 3, LOW.top)
			local fell = runUntil(state, RIGHT, function(s)
				return not s.grounded
			end)
			T.expectEqual(fell.name, States.Fall)
			T.expectEqual(fell.y, LOW.top)
			T.expect(fell.x - STATS.bodyHalfWidth > LOW.right, "le corps a entièrement quitté la plateforme")
			T.expectEqual(fell.airJumpsLeft, STATS.airJumps)
			local landed = runUntil(fell, RIGHT, function(s)
				return s.grounded
			end)
			T.expectEqual(landed.y, 0)
		end)

		T.it("tombe du bord du sol sans être repoussé par le côté du bloc", function()
			local walk = { moveX = 1, run = false, jump = false, down = false }
			local state = run(standing(FLOOR.right - 10, 0), walk, 20)
			T.expectEqual(state.grounded, true, "encore au sol")
			local previousVx = state.vx
			state = run(state, walk, 40, function(before, after)
				T.expect(after.x > before.x, "x avance toujours")
				T.expect(after.x - before.x <= STATS.runSpeed * DT + 1e-9, "pas de saut de position en x")
				T.expect(math.abs(after.vx - previousVx) <= STATS.groundAcceleration * DT + 1e-9, "vitesse x continue")
				previousVx = after.vx
			end)
			T.expectEqual(state.grounded, false)
			T.expect(state.y < 0, "tombe sous le niveau du sol")
		end)

		T.it("bute contre le côté du sol plein quand on revient dessus par en dessous du bord", function()
			-- En chute juste à droite du sol (1 stud d'écart), sous son dessus, en poussant vers la gauche : le contrôle
			-- en l'air franchit cet écart avant que la chute ne fasse passer le corps sous le bloc
			local state = Movement.newState(FLOOR.right + STATS.bodyHalfWidth + 1, -2, -1, STATS, STAGE)
			state = run(state, LEFT, 18, function(_, after)
				T.expect(after.x - STATS.bodyHalfWidth >= FLOOR.right - 1e-9, "ne rentre pas dans le bloc")
			end)
			T.expectNear(state.x, FLOOR.right + STATS.bodyHalfWidth)
			T.expectEqual(state.vx, 0)
		end)

		T.it("bute sous le sol plein en sautant par en dessous", function()
			local state = Movement.newState(0, FLOOR.bottom - STATS.bodyHeight - 4, 1, STATS, STAGE)
			state = run(state, NEUTRAL, 1)
			state = Movement.step(state, JUMP, STATS, STAGE)
			T.expectEqual(state.name, States.AirJump)
			local top = state.y
			run(state, JUMP, 30, function(_, after)
				top = math.max(top, after.y)
				T.expect(after.y + STATS.bodyHeight <= FLOOR.bottom + 1e-9, "la tête ne rentre pas dans le bloc")
			end)
			T.expectNear(top, FLOOR.bottom - STATS.bodyHeight)
		end)

		T.it("se pose sur le bord du sol en revenant par au-dessus", function()
			local state = Movement.newState(FLOOR.right + 2, 4, -1, STATS, STAGE)
			state = runUntil(state, LEFT, function(s)
				return s.grounded
			end)
			T.expectEqual(state.y, 0)
			T.expectEqual(state.platform, 1)
		end)
	end)

	T.describe("Movement, continuité", function()
		-- Cette méthode permet de vérifier qu'un tick ne téléporte pas le corps et ne le laisse pas dans un bloc plein
		-- lorsqu'un scénario est rejoué : déplacement borné par les vitesses maximales, appui cohérent.
		local function expectSane(before, after, label: string)
			local maxX = math.max(STATS.runSpeed, STATS.dashSpeed, STATS.airMaxSpeed) * DT + 1e-6
			local maxY = math.max(STATS.jumpSpeed, STATS.airJumpSpeed, STATS.fastFallSpeed) * DT + 1e-6
			T.expect(math.abs(after.x - before.x) <= maxX, label .. " : saut de position en x")
			T.expect(math.abs(after.y - before.y) <= maxY, label .. " : saut de position en y")
			if after.grounded then
				local rect = STAGE.platforms[after.platform].rect
				T.expect(after.y == rect.top, label .. " : au sol mais pas sur le dessus du bloc")
				T.expect(
					after.x + STATS.bodyHalfWidth >= rect.left and after.x - STATS.bodyHalfWidth <= rect.right,
					label .. " : au sol hors du bloc"
				)
				T.expect(after.vy == 0, label .. " : vitesse verticale au sol")
			end
			for _, platform in STAGE.platforms do
				local rect = platform.rect
				if not platform.passThrough then
					local inside = after.x + STATS.bodyHalfWidth > rect.left + 1e-6
						and after.x - STATS.bodyHalfWidth < rect.right - 1e-6
						and after.y < rect.top - 1e-6
						and after.y + STATS.bodyHeight > rect.bottom + 1e-6
					T.expect(not inside, label .. " : corps dans le bloc " .. platform.name)
				end
			end
		end

		T.it("atterrit sans dépasser le dessus du bloc ni rebondir", function()
			local state = runUntil(standing(0, 0), JUMP, function(s)
				return not s.grounded and s.vy <= 0
			end)
			local landedAt = nil
			run(state, NEUTRAL, 60, function(before, after, index)
				T.expect(after.y >= 0, "ne passe jamais sous le dessus du sol")
				T.expect(after.y <= before.y + 1e-9, "ne remonte pas")
				if after.grounded and not landedAt then
					landedAt = index
					-- Le dernier pas avant le sol est plus court qu'un pas de chute : il s'arrête au contact
					T.expect(before.y - after.y <= STATS.maxFallSpeed * DT + 1e-9, "dernier pas borné")
				end
			end)
			T.expect(landedAt ~= nil, "doit atterrir")
		end)

		T.it("garde sa vitesse horizontale en atterrissant", function()
			local hold = { moveX = 1, run = true, jump = true, down = false }
			local state = run(standing(-35, 0), RIGHT, 20)
			state = runUntil(state, hold, function(s)
				return not s.grounded
			end)
			local previousVx = state.vx
			run(state, RIGHT, 80, function(_, after)
				T.expect(
					math.abs(after.vx - previousVx) <= STATS.groundAcceleration * DT + 1e-9,
					"vitesse x continue à l'atterrissage"
				)
				previousVx = after.vx
			end)
		end)

		T.it("ne téléporte jamais le corps et ne le laisse jamais dans un bloc, entrées au hasard", function()
			local seed = 64
			-- Cette méthode permet de tirer un nombre pseudo-aléatoire reproductible entre 0 et 1.
			local function random(): number
				seed = (seed * 1103515245 + 12345) % 2147483648
				return seed / 2147483648
			end
			for case = 1, 40 do
				local spawn = STAGE.spawnPoints[case % #STAGE.spawnPoints + 1]
				local state = Movement.newState(spawn.x, spawn.y, spawn.facing, STATS, STAGE)
				local input = NEUTRAL
				for tick = 1, 600 do
					-- Les entrées changent toutes les quelques ticks, comme un joueur
					if tick % 7 == 1 then
						local move = random()
						input = {
							moveX = if move < 0.4 then -1 elseif move < 0.8 then 1 else 0,
							run = random() < 0.7,
							jump = random() < 0.4,
							down = random() < 0.25,
						}
					end
					local before = state
					state = Movement.step(state, input, STATS, STAGE)
					expectSane(before, state, string.format("cas %d tick %d", case, tick))
				end
			end
		end)

		T.it("ne modifie pas l'état qu'elle reçoit", function()
			local state = standing(0, 0)
			local copy = table.clone(state)
			Movement.step(state, { moveX = 1, run = true, jump = true, down = true }, STATS, STAGE)
			for key, value in copy do
				T.expectEqual(state[key], value, "champ " .. key)
			end
		end)

		T.it("interpole la position affichée entre deux ticks", function()
			local before = standing(0, 0)
			local after = run(before, RIGHT, 5)
			local x, y = Movement.interpolate(before, after, 0.25)
			T.expectNear(x, before.x + (after.x - before.x) * 0.25)
			T.expectNear(y, 0)
		end)
	end)

	T.describe("Characters", function()
		T.it("a des stats de mouvement cohérentes pour chaque personnage", function()
			for id, character in Characters do
				local stats = character.movement
				T.expectEqual(character.id, id)
				-- Durées et compteurs peuvent valoir 0 (pas de préparation, pas de saut en l'air), comme le freinage du
				-- décollage et la relance du saut en l'air ; le reste est positif
				local wholeOrZero = { jumpSquatTicks = true, landingTicks = true, airJumps = true }
				local mayBeZero = {
					jumpSquatDeceleration = true,
					airJumpRelaunchSpeed = true,
					jumpDriftSpeed = true,
					dashSpeed = true,
				}
				for key, value in stats do
					if wholeOrZero[key] then
						T.expect(
							value >= 0 and value == math.floor(value),
							id .. "." .. key .. " : entier positif ou nul"
						)
					elseif mayBeZero[key] then
						T.expect(value >= 0, id .. "." .. key .. " : positif ou nul")
					else
						T.expect(value > 0, id .. "." .. key .. " doit être positif")
					end
				end
				T.expect(stats.walkSpeed < stats.runSpeed, id .. " : marche < course")
				T.expect(stats.shortHopSpeed < stats.jumpSpeed, id .. " : saut court < saut haut")
				T.expect(stats.maxFallSpeed < stats.fastFallSpeed, id .. " : chute < chute rapide")
				T.expect(
					stats.airJumpRelaunchSpeed <= stats.airMaxSpeed,
					id .. " : la relance du saut en l'air ne dépasse pas la vitesse max en l'air"
				)
				T.expect(
					stats.jumpSquatDeceleration <= stats.groundDeceleration,
					id .. " : la préparation du saut ne freine pas plus que le sol"
				)
				-- Un pas ne doit pas traverser une plateforme : le plus rapide reste sous 2 studs par tick
				T.expect(stats.fastFallSpeed * DT < 2, id .. " : chute rapide trop forte pour le pas de simulation")
			end
		end)
	end)
end
