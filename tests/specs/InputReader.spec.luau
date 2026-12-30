-- Vérifie la lecture des touches (Client.InputReader) pour le bouclier pressé juste avant le sol (issue #96) : un appui plus
-- court qu'un tick compte, une seule fois, et évite la récupération. Clavier simulé.
return function(T, Loader)
	-- Cette méthode permet de monter un lecteur d'entrées avec un clavier simulé lorsqu'un test commence.
	local function keyboard()
		local held, began = {}, nil
		local loader
		loader = Loader.new({
			UserInputService = {
				InputBegan = {
					Connect = function(_, callback)
						began = callback
					end,
				},
				IsKeyDown = function(_, key)
					return held[key.Name] == true
				end,
				IsGamepadButtonDown = function()
					return false
				end,
				GetGamepadConnected = function()
					return false
				end,
				GetFocusedTextBox = function()
					return nil
				end,
			},
		})
		local reader = loader:require("src/client/InputReader")
		reader.start()
		local self = { reader = reader, loader = loader }
		-- Cette méthode permet d'enfoncer une touche.
		function self.press(key, gameProcessed: boolean?)
			held[key.Name] = true
			began({ UserInputType = Enum.UserInputType.Keyboard, KeyCode = key }, gameProcessed == true)
		end
		-- Cette méthode permet de relâcher une touche.
		function self.release(key)
			held[key.Name] = nil
		end
		return self
	end

	T.describe("InputReader : coup sec (issue #105)", function()
		T.it("donne un décalage par appui frais, avec l'autre direction tenue, jamais pour Espace", function()
			local keys = keyboard()
			keys.press(Enum.KeyCode.D)
			local first, held = keys.reader.read(), keys.reader.read()
			T.expectEqual(first.nudge.x, 1)
			T.expectEqual(first.nudge.y, 0)
			T.expectEqual(held.nudge, nil, "tenue")
			keys.press(Enum.KeyCode.Z)
			local diagonal = keys.reader.read()
			T.expectEqual(diagonal.nudge.x, 1)
			T.expectEqual(diagonal.nudge.y, 1)
			keys.press(Enum.KeyCode.Space)
			T.expectEqual(keys.reader.read().nudge, nil, "Espace")
			keys.release(Enum.KeyCode.Z)
			keys.press(Enum.KeyCode.S)
			keys.release(Enum.KeyCode.S)
			T.expectEqual(keys.reader.read().nudge.y, -1, "appui plus court qu'un tick")
			keys.press(Enum.KeyCode.LeftShift)
			keys.press(Enum.KeyCode.Q)
			T.expectEqual(keys.reader.read().nudge, nil, "touche de marche : direction douce")
		end)

		T.it("ne déclenche ni saut, ni chute rapide, ni descente de plateforme une fois la pause finie", function()
			for _, name in { "Z", "S", "D", "Q" } do
				local keys = keyboard()
				local loader = keys.loader
				local Fighter = loader:require("src/shared/Combat/Fighter")
				local novice = loader:require("src/shared/Characters").Novice
				local stage = loader:require("src/shared/Stages").Test
				local tuning = loader:require("src/shared/CombatPresets").tuning({ pause = "C" })
				local top = stage.platforms[2].rect.top
				local state = Fighter.newState(-19, top, 1, novice, stage)
				state = Fighter.step(state, keys.reader.read(), novice, stage, tuning)
				state = Fighter.applyHit(state, { vx = 2, vy = 15, hitstun = 14, hitlag = 9 })
				state = Fighter.step(state, keys.reader.read(), novice, stage, tuning)
				keys.press(Enum.KeyCode[name])
				for tick = 1, 70 do
					state = Fighter.step(state, keys.reader.read(), novice, stage, tuning)
					local at = name .. ", tick " .. tick .. " : " .. state.name
					T.expect(not string.find(state.name, "Jump") and state.name ~= "FastFall", at)
					T.expect(state.body.y >= top or math.abs(state.body.x + 19) > 8, "descendu, " .. at)
					T.expectEqual(state.body.airJumpsLeft, novice.movement.airJumps, at)
				end
			end
		end)
	end)

	T.describe("InputReader : bouclier", function()
		T.it("retient un appui plus court qu'un tick, une seule fois", function()
			local keys = keyboard()
			keys.press(Enum.KeyCode.L)
			keys.release(Enum.KeyCode.L)
			local first, second = keys.reader.read(), keys.reader.read()
			T.expectEqual(first.shield, false, "déjà relâché")
			T.expectEqual(first.shieldTapped, true)
			T.expectEqual(second.shieldTapped, false, "consommé")
		end)

		T.it("ne répète pas l'appui d'une touche tenue, et ignore le chat et les autres touches", function()
			local keys = keyboard()
			keys.press(Enum.KeyCode.L)
			local first, second = keys.reader.read(), keys.reader.read()
			T.expect(first.shield and first.shieldTapped)
			T.expect(second.shield and not second.shieldTapped, "tenu")
			keys.release(Enum.KeyCode.L)
			keys.press(Enum.KeyCode.L, true)
			keys.press(Enum.KeyCode.J)
			local third = keys.reader.read()
			T.expectEqual(third.shieldTapped, false)
			T.expectEqual(third.attackPressed, true)
		end)

		T.it("évite la récupération d'une attaque aérienne, du clavier à l'atterrissage", function()
			for _, tapped in { true, false } do
				local keys = keyboard()
				local loader = keys.loader
				local Fighter = loader:require("src/shared/Combat/Fighter")
				local novice = loader:require("src/shared/Characters").Novice
				local stage = loader:require("src/shared/Stages").Test
				local move = novice.moves.AirUp
				local state = Fighter.newState(0, stage.platforms[1].rect.top + 0.1, 1, novice, stage)
				state.body.grounded = false
				state.body.vy = -30
				state.moveId, state.moveTick = "AirUp", move.landingWindow.from - 1
				if tapped then
					keys.press(Enum.KeyCode.L)
					keys.release(Enum.KeyCode.L)
				end
				state = Fighter.step(state, keys.reader.read(), novice, stage)
				T.expect(state.body.grounded, "posé")
				T.expectEqual(state.landingLag, if tapped then 0 else move.landingLag)
			end
		end)
	end)
end
