-- Vérifie le freinage d'un départ de course relâché avant sa fin (dashReleaseDeceleration, issue #80) : distances
-- d'un appui bref, dans les deux sens, et tout ce qui ne doit pas changer.
return function(T, Loader)
	local loader = Loader.new()
	local Movement = loader:require("src/shared/Movement")
	local MovementConfig = loader:require("src/shared/MovementConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Characters = loader:require("src/shared/Characters")
	local STAGE = loader:require("src/shared/Stages").Test

	local BASE = Characters.Novice.movement
	local DT = MovementConfig.TICK_DURATION
	local ABSENT = table.clone(BASE)
	ABSENT.dashReleaseDeceleration = nil

	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false }
	local RIGHT = { moveX = 1, run = true, jump = false, down = false }
	local LEFT = { moveX = -1, run = true, jump = false, down = false }
	local WALK = { moveX = 1, run = false, jump = false, down = false }
	local JUMP = { moveX = 0, run = false, jump = true, down = false }

	-- Cette méthode permet de donner les stats du premier personnage avec un autre freinage de départ relâché
	-- lorsqu'un test le compare.
	local function braking(deceleration: number)
		local stats = table.clone(BASE)
		stats.dashReleaseDeceleration = deceleration
		return stats
	end

	-- Cette méthode permet de créer un combattant au repos au milieu du sol lorsqu'un scénario commence.
	local function standing(stats)
		return Movement.step(Movement.newState(0, 0, 1, stats, STAGE), NEUTRAL, stats, STAGE)
	end

	-- Cette méthode permet de mesurer la distance d'un appui tenu `held` ticks, jusqu'à l'arrêt, lorsqu'il part de
	-- l'arrêt ; le signe suit la direction.
	local function tap(stats, input, held: number): number
		local state = standing(stats)
		local start = state.x
		for _ = 1, held do
			state = Movement.step(state, input, stats, STAGE)
		end
		for _ = 1, 300 do
			state = Movement.step(state, NEUTRAL, stats, STAGE)
			if state.vx == 0 then
				return state.x - start
			end
		end
		error("jamais arrêté")
	end

	-- Cette méthode permet de vérifier que deux réglages donnent le même déplacement, tick pour tick, lorsqu'on
	-- enchaîne les entrées de `script` ({ entrées, nombre de ticks }).
	local function expectSame(first, second, script: { { any } })
		local a, b = standing(first), standing(second)
		local tick = 0
		for _, step in script do
			for _ = 1, step[2] do
				tick += 1
				a = Movement.step(a, step[1], first, STAGE)
				b = Movement.step(b, step[1], second, STAGE)
				for _, key in { "x", "y", "vx", "vy", "facing", "name" } do
					T.expectEqual(b[key], a[key], key .. " au tick " .. tick)
				end
			end
		end
	end

	T.describe("Départ de course relâché", function()
		T.it("donne les distances mesurées du réglage retenu, à l'identique dans les deux sens", function()
			-- Studs pour 50, 83, 116, 233 et 500 ms (docs/movement.md, « Appui bref »)
			local distances = { 4.93, 6.33, 8.19, 15.15, 24.32 }
			for index, held in { 3, 5, 7, 14, 30 } do
				T.expectNear(tap(BASE, RIGHT, held), distances[index], 0.01, held .. " ticks")
				T.expectNear(tap(BASE, LEFT, held), -distances[index], 0.01, held .. " ticks à gauche")
			end
		end)

		T.it("va d'autant plus loin qu'on tient, sans reculer", function()
			for held = 2, BASE.dashTicks do
				T.expect(tap(BASE, RIGHT, held) > tap(BASE, RIGHT, held - 1), held .. " ticks")
			end
		end)

		T.it("garde le freinage de la course quand la stat est absente, nulle ou égale à lui", function()
			local same = braking(BASE.groundDeceleration)
			for _, held in { 3, 5, 7, 13 } do
				local script = { { RIGHT, held }, { NEUTRAL, 60 } }
				expectSame(ABSENT, braking(0), script)
				expectSame(ABSENT, same, script)
			end
		end)

		T.it("ne change ni la course, ni l'arrêt, ni le demi-tour, ni les sauts", function()
			local run = BASE.dashTicks + 10
			for _, stats in { BASE, braking(1126) } do
				expectSame(ABSENT, stats, { { RIGHT, run }, { NEUTRAL, 60 } })
				expectSame(ABSENT, stats, { { RIGHT, run }, { LEFT, run }, { NEUTRAL, 60 } })
				expectSame(ABSENT, stats, { { RIGHT, 5 }, { LEFT, 20 } })
				expectSame(ABSENT, stats, { { RIGHT, 5 }, { WALK, 20 } })
				-- Saut lancé depuis le départ, direction relâchée à l'appui : la préparation garde son freinage
				expectSame(ABSENT, stats, { { RIGHT, 5 }, { JUMP, 80 }, { NEUTRAL, 30 } })
			end
		end)

		T.it("garde le freinage quand le stick repasse par la marche en revenant au centre", function()
			local tilted = { moveX = 0.5, run = false, jump = false, down = false }
			local state = standing(BASE)
			for _ = 1, 5 do
				state = Movement.step(state, RIGHT, BASE, STAGE)
			end
			state = Movement.step(state, tilted, BASE, STAGE)
			local before = state.vx
			state = Movement.step(state, NEUTRAL, BASE, STAGE)
			T.expectNear(before - state.vx, BASE.dashReleaseDeceleration * DT, 1e-9)
			-- Tenue jusqu'à la vitesse de marche, l'inclinaison rend le freinage de la course lâchée
			for _ = 1, 40 do
				state = Movement.step(state, tilted, BASE, STAGE)
			end
			T.expectEqual(state.releaseBraking, 0)
		end)

		T.it("oublie le freinage dès une nouvelle direction, un saut ou l'arrêt", function()
			local stats = BASE
			local state = standing(stats)
			for _ = 1, 5 do
				state = Movement.step(state, RIGHT, stats, STAGE)
			end
			local released = Movement.step(state, NEUTRAL, stats, STAGE)
			T.expectNear(released.vx, stats.dashSpeed - 281.5 * DT, 1e-9)
			T.expectEqual(Movement.step(released, RIGHT, stats, STAGE).releaseBraking, 0)
			T.expectEqual(Movement.step(released, LEFT, stats, STAGE).releaseBraking, 0)
			T.expectEqual(Movement.step(released, JUMP, stats, STAGE).releaseBraking, 0)
			T.expectEqual(Movement.launch(released, 0, 30).releaseBraking, 0)
			for _ = 1, 30 do
				released = Movement.step(released, NEUTRAL, stats, STAGE)
			end
			T.expectEqual(released.vx, 0)
			T.expectEqual(released.releaseBraking, 0)
		end)

		T.it("laisse le freinage des coups et du bouclier à un combattant qui glisse encore", function()
			-- Plus fort que le freinage des actions, pour les distinguer
			local stats = braking(1126)
			local character = table.clone(Characters.Novice)
			character.movement = stats
			local idle = { moveX = 0, run = false, jump = false, down = false }
			for _, action in { { attack = true, attackPressed = true }, { shield = true } } do
				local state = Fighter.newState(0, 0, 1, character, STAGE)
				state = Fighter.step(state, idle, character, STAGE)
				for _ = 1, 5 do
					state = Fighter.step(state, RIGHT, character, STAGE)
				end
				state = Fighter.step(state, idle, character, STAGE)
				local input = table.clone(idle)
				for key, value in action do
					input[key] = value
				end
				local before = state.body.vx
				state = Fighter.step(state, input, character, STAGE)
				T.expectNear(before - state.body.vx, stats.actionDeceleration * DT, 1e-9, state.name)
				T.expectEqual(state.body.releaseBraking, 0, state.name)
			end
		end)
	end)
end
