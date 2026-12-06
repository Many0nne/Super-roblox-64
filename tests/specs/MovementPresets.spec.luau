-- Vérifie les préréglages de mouvement (Shared.MovementPresets) : données cohérentes avec les stats des
-- personnages, application sans effet de bord, et parcours des préréglages par la touche.
return function(T, Loader)
	local loader = Loader.new()
	local MovementPresets = loader:require("src/shared/MovementPresets")
	local Characters = loader:require("src/shared/Characters")

	T.describe("MovementPresets", function()
		T.it("ne remplace que des stats qui existent, par des nombres", function()
			local seen = {}
			for _, preset in MovementPresets.presets do
				T.expect(not seen[preset.id], "lettre en double : " .. preset.id)
				seen[preset.id] = true
				T.expect(#preset.label > 0, preset.id .. " : libellé vide")
				for id, character in Characters do
					for key, value in preset.overrides do
						T.expect(
							type(character.movement[key]) == "number",
							string.format("préréglage %s : %s n'est pas une stat de %s", preset.id, key, id)
						)
						T.expectEqual(type(value), "number", preset.id .. "." .. key)
					end
				end
			end
			T.expect(seen[MovementPresets.default], "le préréglage de départ existe")
		end)

		T.it("part du réglage en place : le préréglage de départ ne remplace rien", function()
			local preset = MovementPresets.find(MovementPresets.default)
			T.expect(preset ~= nil, "préréglage de départ")
			T.expectEqual(next(preset.overrides), nil, "le préréglage de départ est le réglage du personnage")
		end)

		T.it("applique un préréglage sur une copie des stats", function()
			local base = Characters.Novice.movement
			local copy = table.clone(base)
			local preset = { id = "Z", label = "essai", overrides = { groundAcceleration = 1, airJumps = 7 } }
			local stats = MovementPresets.apply(base, preset)
			T.expectEqual(stats.groundAcceleration, 1)
			T.expectEqual(stats.airJumps, 7)
			T.expectEqual(stats.runSpeed, base.runSpeed)
			for key, value in copy do
				T.expectEqual(base[key], value, "stat de base modifiée : " .. key)
			end
		end)

		T.it("passe au préréglage suivant et revient au premier après le dernier", function()
			local presets = MovementPresets.presets
			for index, preset in presets do
				T.expectEqual(MovementPresets.following(preset.id), presets[index % #presets + 1].id)
			end
			T.expectEqual(MovementPresets.following(nil), presets[1].id)
			T.expectEqual(MovementPresets.following("inconnu"), presets[1].id)
			T.expectEqual(MovementPresets.find("inconnu"), nil)
		end)
	end)
end
