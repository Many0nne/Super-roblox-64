-- Vérifie le stage du jeu (issue #10) : ses dimensions, celles d'un stage de la référence, ce qu'on y atteint avec chaque
-- personnage, et où l'on y apparaît.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local GameConfig = loader:require("src/shared/GameConfig")
	local StageGeometry = loader:require("src/shared/StageGeometry")
	local Stages = loader:require("src/shared/Stages")

	local STAGE = Stages[GameConfig.DEFAULT_STAGE]
	local FLOOR = STAGE.platforms[1].rect
	local UNIT = 5.2 / 447

	-- Cette méthode permet de composer les entrées d'un tick : tout est relâché sauf ce que `held` précise.
	local function input(held: { [string]: any }?)
		local result = { moveX = 0, run = false, jump = false, down = false, attack = false }
		for key, value in held or {} do
			result[key] = value
		end
		return result
	end

	-- Cette méthode permet de sauter sur place, touche tenue, puis en l'air au sommet si `double`, et de rendre le bloc où l'on se
	-- pose et la hauteur gagnée.
	local function jump(character, x: number, y: number, double: boolean)
		local state = Fighter.step(Fighter.newState(x, y, 1, character, STAGE), input(), character, STAGE)
		local top = y
		for tick = 1, 300 do
			local again = double and not state.body.grounded and state.body.vy <= 0 and state.body.airJumpsLeft > 0
			local held = input({ jump = true, jumpPressed = tick == 1 or again })
			state = Fighter.step(state, held, character, STAGE)
			top = math.max(top, state.body.y)
			if tick > 10 and state.body.grounded then
				break
			end
		end
		return state.body.platform, top - y
	end

	T.describe("Stage du jeu", function()
		T.it("a les dimensions relevées, converties à l'échelle", function()
			-- Cette méthode permet de comparer un rectangle du stage à ses bords relevés, en unités ; `bottom` nil : pas relevé.
			local function near(rect, left, right, bottom, top, name)
				T.expectNear(rect.left / UNIT, left, 1e-6, name)
				T.expectNear(rect.right / UNIT, right, 1e-6, name)
				T.expectNear(rect.top / UNIT, top, 1e-6, name)
				if bottom then
					T.expectNear(rect.bottom / UNIT, bottom, 1e-6, name)
				end
			end
			near(FLOOR, -2318, 2318, -1072, 0, "sol")
			near(STAGE.platforms[2].rect, -1841, -951, nil, 904, "gauche")
			near(STAGE.platforms[3].rect, 951, 1892, nil, 907, "droite")
			near(STAGE.platforms[4].rect, -570, 570, nil, 1542, "haute")
			near(STAGE.blastZone, -9000, 9000, -3500, 8300, "limites")
			near(STAGE.cameraBounds, -3900, 3900, -2000, 4000, "caméra")
			T.expectNear(FLOOR.right - FLOOR.left, 54, 0.1)
		end)

		T.it("laisse atteindre les plateformes basses au saut haut, la haute avec le saut en l'air", function()
			for id, character in Characters do
				for index = 2, 4 do
					local rect = STAGE.platforms[index].rect
					local x = (rect.left + rect.right) / 2
					local name = id .. ", " .. STAGE.platforms[index].name
					T.expectEqual(jump(character, x, 0, true), index, name .. " : double saut")
					T.expectEqual(
						(jump(character, x, 0, false)),
						if index == 4 then 1 else index,
						name .. " : saut haut"
					)
				end
				-- D'une plateforme basse, un saut haut dépasse la plus haute
				local _, height = jump(character, STAGE.spawnPoints[2].x, STAGE.spawnPoints[2].y, false)
				T.expect(STAGE.spawnPoints[2].y + height > STAGE.platforms[4].rect.top, id)
			end
		end)

		T.it("laisse descendre de chaque plateforme jusqu'au sol, bas pressé", function()
			for id, character in Characters do
				for index = 2, 4 do
					local spawn = STAGE.spawnPoints[if index == 2 then 2 elseif index == 3 then 4 else 3]
					local state =
						Fighter.step(Fighter.newState(spawn.x, spawn.y, 1, character, STAGE), input(), character, STAGE)
					T.expectEqual(state.body.platform, index)
					state = Fighter.step(state, input({ down = true, downPressed = true }), character, STAGE)
					for _ = 1, 90 do
						state = Fighter.step(state, input(), character, STAGE)
					end
					T.expectEqual(state.body.platform, 1, id .. ", " .. STAGE.platforms[index].name)
				end
			end
		end)

		T.it("fait commencer deux joueurs face à face, à distance raisonnable", function()
			local first, second = STAGE.spawnPoints[1], STAGE.spawnPoints[2]
			local gap = second.x - first.x
			T.expect(math.abs(gap) > 10 and math.abs(gap) < 25, string.format("%.1f studs", gap))
			T.expectEqual(first.facing, math.sign(gap), "le premier regarde le second")
			T.expectEqual(second.facing, -math.sign(gap), "le second regarde le premier")
		end)

		T.it("a un point d'apparition par couleur de joueur, chacun sur son bloc", function()
			T.expectEqual(#STAGE.spawnPoints, #GameConfig.PLAYER_COLORS)
			local seen = {}
			for index, spawn in STAGE.spawnPoints do
				local block = StageGeometry.platformUnder(STAGE, spawn.x, spawn.y)
				T.expect(block ~= nil and not seen[block], "point " .. index)
				seen[block] = true
			end
		end)

		T.it(
			"laisse une apparition au-dessus des limites hors du jeu : Roblox charge un personnage à 103 studs",
			function()
				T.expect(StageGeometry.isOutsideBlastZone(STAGE, 0, 100), "le contrôle attend que le client pilote")
			end
		)
	end)
end
