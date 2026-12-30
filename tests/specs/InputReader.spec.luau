-- Vérifie la lecture des touches (Client.InputReader) pour le bouclier pressé juste avant le sol (issue #96) : un appui plus
-- court qu'un tick compte, une seule fois, et évite la récupération. Clavier simulé.
return function(T, Loader)
	-- Cette méthode permet de monter un lecteur d'entrées avec un clavier simulé lorsqu'un test commence.
	local function keyboard()
		local held, buttons, began = {}, {}, nil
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
				IsGamepadButtonDown = function(_, _, button)
					return buttons[button.Name] == true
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
		-- Cette méthode permet d'enfoncer un bouton de la manette, puis de le relâcher.
		function self.pressButton(button)
			buttons[button.Name] = true
			began({ UserInputType = Enum.UserInputType.Gamepad1, KeyCode = button }, false)
		end
		function self.releaseButton(button)
			buttons[button.Name] = nil
		end
		return self
	end

	T.describe("InputReader : panneau parcouru à la manette (issue #145)", function()
		T.it("le bouton qui ferme le panneau ne lance rien, le suivant si", function()
			-- L'ordre des deux événements n'est pas garanti : le panneau se ferme avant ou après la lecture de l'appui
			for _, closesFirst in { true, false } do
				local keys = keyboard()
				local B = Enum.KeyCode.ButtonB
				keys.reader.setBlocked(true)
				keys.reader.read()
				if closesFirst then
					keys.reader.setBlocked(false)
					keys.pressButton(B)
				else
					keys.pressButton(B)
					keys.reader.setBlocked(false)
				end
				for _ = 1, 5 do
					local input = keys.reader.read()
					T.expect(not input.specialPressed and not input.special, "encore tenu")
				end
				-- Le panneau se redessine : cela ne rend pas la main plus tôt
				keys.reader.setBlocked(false)
				T.expect(not keys.reader.read().special, "redessiné")
				keys.releaseButton(B)
				T.expect(not keys.reader.read().specialPressed, "relâché")
				keys.pressButton(B)
				T.expectEqual(keys.reader.read().specialPressed, true, "nouvel appui")
			end
		end)

		T.it("un appui fait pendant que le panneau est ouvert n'est pas gardé pour après", function()
			local keys = keyboard()
			keys.reader.setBlocked(true)
			keys.pressButton(Enum.KeyCode.ButtonA)
			keys.releaseButton(Enum.KeyCode.ButtonA)
			keys.reader.setBlocked(false)
			T.expect(not keys.reader.read().jumpPressed)
		end)
	end)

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
				local blow = loader:require("tests/lib/Blow")(loader)
				local novice = loader:require("src/shared/Characters").Novice
				local stage = loader:require("src/shared/Stages").Main
				local low = stage.platforms[2].rect
				local top, middle = low.top, (low.left + low.right) / 2
				local state = Fighter.newState(middle, top, 1, novice, stage)
				state = Fighter.step(state, keys.reader.read(), novice, stage)
				state = Fighter.applyHit(state, blow(2, 15, 14, 9))
				state = Fighter.step(state, keys.reader.read(), novice, stage)
				keys.press(Enum.KeyCode[name])
				for tick = 1, 70 do
					state = Fighter.step(state, keys.reader.read(), novice, stage)
					local at = name .. ", tick " .. tick .. " : " .. state.name
					T.expect(not string.find(state.name, "Jump") and state.name ~= "FastFall", at)
					T.expect(
						state.body.y >= top or math.abs(state.body.x - middle) > (low.right - low.left) / 2,
						"descendu, " .. at
					)
					T.expectEqual(state.body.airJumpsLeft, novice.movement.airJumps, at)
				end
			end
		end)
	end)

	T.describe("InputReader : direction (issue #117)", function()
		T.it("suit la dernière touche pressée quand les deux sont tenues, et revient à l'autre", function()
			local keys = keyboard()
			keys.press(Enum.KeyCode.D)
			T.expectEqual(keys.reader.read().moveX, 1)
			keys.press(Enum.KeyCode.Q)
			T.expectEqual(keys.reader.read().moveX, -1)
			T.expectEqual(keys.reader.read().moveX, -1)
			keys.release(Enum.KeyCode.Q)
			local back = keys.reader.read()
			T.expectEqual(back.moveX, 1)
			T.expectEqual(back.tapX, 0, "pas une impulsion de smash")
			keys.release(Enum.KeyCode.D)
			local released = keys.reader.read()
			T.expectEqual(released.moveX, 0)
			T.expectEqual(released.heldX, 1, "encore tenue pour un demi-tour")
		end)

		T.it("marche toujours avec la touche de marche, sans jamais lancer de départ", function()
			local keys = keyboard()
			keys.press(Enum.KeyCode.LeftShift)
			keys.press(Enum.KeyCode.Q)
			keys.press(Enum.KeyCode.D)
			local first = keys.reader.read()
			T.expectEqual(first.moveX, 1)
			T.expectEqual(first.run, false)
			T.expectEqual(first.heldX, 0)
		end)

		T.it("lance un départ pour un appui plus court qu'un tick, et à chaque changement de touche", function()
			local keys = keyboard()
			local loader = keys.loader
			local Fighter = loader:require("src/shared/Combat/Fighter")
			local novice = loader:require("src/shared/Characters").Novice
			local stage = loader:require("src/shared/Stages").Main
			local state = Fighter.step(Fighter.newState(0, 0, 1, novice, stage), keys.reader.read(), novice, stage)
			keys.press(Enum.KeyCode.D)
			keys.release(Enum.KeyCode.D)
			state = Fighter.step(state, keys.reader.read(), novice, stage)
			T.expectEqual(state.name, "Dash")
			-- Touches qui se chevauchent de 2 ticks, puis séparées d'un blanc de 2 ticks
			for _, gap in { -2, 2 } do
				for _ = 1, 60 do
					state = Fighter.step(state, keys.reader.read(), novice, stage)
				end
				local starts = 0
				for index = 0, 9 do
					local now = if index % 2 == 0 then Enum.KeyCode.Q else Enum.KeyCode.D
					local other = if index % 2 == 0 then Enum.KeyCode.D else Enum.KeyCode.Q
					for tick = 0, 7 do
						if tick == 0 then
							keys.press(now)
						elseif gap < 0 and tick == -gap then
							keys.release(other)
						elseif gap > 0 and tick == 8 - gap then
							keys.release(now)
						end
						state = Fighter.step(state, keys.reader.read(), novice, stage)
						if state.name == "Dash" and state.body.groundTick == 1 then
							starts += 1
						end
					end
				end
				T.expectEqual(starts, 10, "blanc de " .. gap)
				keys.release(Enum.KeyCode.Q)
				keys.release(Enum.KeyCode.D)
			end
		end)

		T.it(
			"donne le coup vers le haut en départ et en course si haut précède l'attaque d'un ou deux ticks",
			function()
				for _, before in { 2, 7, 14, 30 } do
					for ahead = 0, 3 do
						local keys = keyboard()
						local loader = keys.loader
						local Fighter = loader:require("src/shared/Combat/Fighter")
						local novice = loader:require("src/shared/Characters").Novice
						local stage = loader:require("src/shared/Stages").Main
						local state = Fighter.newState(stage.platforms[1].rect.left + 5, 0, 1, novice, stage)
						-- Cette méthode permet de simuler un tick avec les touches du moment.
						local function tick()
							state = Fighter.step(state, keys.reader.read(), novice, stage)
						end
						tick()
						keys.press(Enum.KeyCode.D)
						for _ = 1, before do
							tick()
						end
						keys.press(Enum.KeyCode.Z)
						for _ = 1, ahead do
							tick()
						end
						keys.press(Enum.KeyCode.J)
						tick()
						local label = before .. " ticks de course, haut " .. ahead .. " ticks avant"
						if ahead == 0 then
							-- Au même tick, la référence lit l'attaque avant le saut
							local expected = if before < 5 then "SmashForward" else "DashAttack"
							T.expectEqual(state.moveId, expected, label)
						else
							T.expectEqual(state.moveId, "SmashUp", label)
							T.expect(state.body.grounded, label)
						end
					end
				end
			end
		)

		T.it("rend l'inclinaison du stick telle quelle, rien dans la zone morte", function()
			local x = 0
			local loader = Loader.new({
				UserInputService = {
					IsKeyDown = function()
						return false
					end,
					IsGamepadButtonDown = function()
						return false
					end,
					GetGamepadConnected = function()
						return true
					end,
					GetGamepadState = function()
						return { { KeyCode = Enum.KeyCode.Thumbstick1, Position = { X = x, Y = 0 } } }
					end,
					GetFocusedTextBox = function()
						return nil
					end,
				},
			})
			local reader = loader:require("src/client/InputReader")
			for tilt, expected in { [0.2] = 0, [0.5] = 0.5, [0.7] = 0.7, [1] = 1, [-0.6] = -0.6 } do
				x = tilt
				local read = reader.read()
				T.expectEqual(read.moveX, expected)
				T.expectEqual(read.run, true)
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
				local stage = loader:require("src/shared/Stages").Main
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
