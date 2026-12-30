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
