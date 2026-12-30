-- Vérifie ce qu'inflige un coup (Shared.Combat.Knockback) : pourcentage, arrêt sur image, côté et sens de l'éjection, dégâts du
-- kit ; et la mécanique des préréglages. Les règles de l'éjection sont vérifiées dans Ejection.spec.
return function(T, Loader)
	local loader = Loader.new()
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local CombatPresets = loader:require("src/shared/CombatPresets")
	local ShieldConfig = loader:require("src/shared/ShieldConfig")
	local Characters = loader:require("src/shared/Characters")

	-- Réglages neutres : les tests ne dépendent pas de ceux en vigueur (CombatConfig.TUNING)
	local TUNING = { hitlagScale = 1 }
	local REFERENCE = CombatConfig.WEIGHT_REFERENCE
	local HIT = { damage = 10, push = { angle = 30, growth = 100, base = 40 } }

	T.describe("Knockback", function()
		T.it("ajoute les dégâts au pourcentage, jusqu'au plafond", function()
			T.expectEqual(Knockback.percentAfter(0, HIT), 10)
			T.expectEqual(Knockback.percentAfter(87.5, HIT), 97.5)
			T.expectEqual(Knockback.percentAfter(CombatConfig.MAX_PERCENT - 3, HIT), CombatConfig.MAX_PERCENT)
		end)

		T.it("oriente l'éjection selon le regard de l'attaquant et l'angle du coup", function()
			local right = Knockback.launch(HIT, 100, REFERENCE, 1, 1, TUNING)
			T.expectNear(right.vy / right.vx, math.tan(math.rad(30)), 1e-9)
			T.expect(right.vx > 0 and right.vy > 0)
			local left = Knockback.launch(HIT, 100, REFERENCE, -1, 1, TUNING)
			T.expectNear(left.vx, -right.vx, 1e-9)
			T.expectNear(left.vy, right.vy, 1e-9)
			-- Coup arrière : la cible part dans le dos de l'attaquant ; angle négatif : vers le bas
			local behind = { damage = 10, push = { angle = 30, growth = 100, base = 40, back = true } }
			T.expectNear(Knockback.launch(behind, 100, REFERENCE, 1, 1, TUNING).vx, -right.vx, 1e-9)
			local down = { damage = 10, push = { angle = -70, growth = 100, base = 40 } }
			T.expect(Knockback.launch(down, 0, REFERENCE, 1, 1, TUNING).vy < 0, "vers le bas")
		end)

		T.it("éjecte du côté de la cible pour un coup qui frappe tout autour", function()
			local around = table.clone(HIT)
			around.away = true
			T.expect(Knockback.launch(around, 0, REFERENCE, 1, -1, TUNING).vx < 0, "cible à gauche")
			T.expect(Knockback.launch(around, 0, REFERENCE, 1, 1, TUNING).vx > 0, "cible à droite")
			T.expect(Knockback.launch(around, 0, REFERENCE, -1, 1, TUNING).vx > 0, "regard ignoré")
		end)

		T.it("applique le réglage global d'arrêt sur image", function()
			T.expectEqual(Knockback.hitlag(HIT.damage, TUNING), 8)
			T.expectEqual(Knockback.hitlag(HIT.damage, CombatConfig.TUNING), 8 * CombatConfig.TUNING.hitlagScale)
			T.expectEqual(Knockback.hitlag(HIT.damage, { hitlagScale = 0 }), 0)
			T.expectEqual(Knockback.hitlag(HIT.damage, { hitlagScale = 2 }), 16)
		end)

		T.it("garde les réglages retenus par l'utilisateur le 2026-12-06", function()
			T.expectEqual(CombatConfig.TUNING.hitlagScale, 1)
			T.expectEqual(CombatConfig.TUNING.shield, ShieldConfig.STATS)
		end)

		T.it("aligne les dégâts du kit sur les ordres de grandeur du genre", function()
			local moves = Characters.Novice.moves
			-- Tilts 10 à 14, smashes 16 à 19 ; un smash fait plus de dégâts que le tilt de la même direction
			for _, slot in { "TiltForward", "TiltUp", "TiltDown" } do
				local damage = moves[slot].hit.damage
				T.expect(damage >= 10 and damage <= 14, slot .. " : " .. damage)
			end
			for _, slot in { "SmashForward", "SmashUp", "SmashDown" } do
				local damage = moves[slot].hit.damage
				T.expect(damage >= 16 and damage <= 19, slot .. " : " .. damage)
			end
			T.expect(moves.SmashForward.hit.damage > moves.TiltForward.hit.damage, "avant")
			T.expect(moves.SmashUp.hit.damage > moves.TiltUp.hit.damage, "haut")
			T.expect(moves.SmashDown.hit.damage > moves.TiltDown.hit.damage, "bas")
		end)
	end)

	T.describe("CombatPresets", function()
		-- Groupe d'essai : la mécanique des préréglages doit marcher même quand aucun groupe n'est déclaré (tous
		-- les choix de ressenti tranchés)
		local TEST_GROUP = {
			id = "essai",
			title = "Essai",
			attribute = "EssaiPreset",
			default = "A",
			presets = {
				{ id = "A", label = "en place", overrides = {} },
				{ id = "B", label = "pause plus longue", overrides = { hitlagScale = 1.5 } },
				{ id = "C", label = "autre bouclier", overrides = { shield = { max = 1 } } },
			},
		}

		-- Cette méthode permet de déclarer le groupe d'essai le temps d'un test lorsque la résolution des réglages
		-- est vérifiée, puis de rendre la liste des groupes telle quelle.
		local function withTestGroup(fn: () -> ())
			table.insert(CombatPresets.groups, TEST_GROUP)
			local ok, err = pcall(fn)
			table.remove(CombatPresets.groups, table.find(CombatPresets.groups, TEST_GROUP))
			if not ok then
				error(err, 0)
			end
		end

		T.it("chaque groupe déclaré part du réglage en place et porte des préréglages cohérents", function()
			local attributes = {}
			for _, group in CombatPresets.groups do
				T.expect(not attributes[group.attribute], "attribut en double : " .. group.attribute)
				attributes[group.attribute] = true
				T.expect(#group.presets >= 2, group.id .. " : rien à comparer")
				local first = CombatPresets.find(group, group.default)
				T.expect(first ~= nil, group.id .. " : préréglage de départ")
				T.expectEqual(next(first.overrides), nil, group.id .. " : le préréglage de départ ne remplace rien")
				local seen = {}
				for _, preset in group.presets do
					T.expect(not seen[preset.id], group.id .. " : lettre en double " .. preset.id)
					seen[preset.id] = true
					T.expect(#preset.label > 0, group.id .. "." .. preset.id .. " : libellé vide")
					for key, value in preset.overrides do
						local current = CombatConfig.TUNING[key]
						T.expect(current ~= nil, key .. " n'est pas un réglage")
						T.expectEqual(type(value), type(current), key)
						-- Table de réglages (bouclier, spéciaux) : seuls les champs donnés sont remplacés, des champs
						-- connus et du même type
						if type(current) == "table" then
							for name, field in value do
								T.expect(current[name] ~= nil, key .. "." .. name .. " inconnu")
								T.expectEqual(type(field), type(current[name]), key .. "." .. name)
							end
						end
					end
				end
			end
		end)

		T.it("donne le réglage en place sans groupe, sans lettre ou avec une lettre inconnue", function()
			local before = table.clone(CombatConfig.TUNING)
			for key, value in before do
				T.expectEqual(CombatPresets.tuning({})[key], value)
			end
			withTestGroup(function()
				for key, value in before do
					T.expectEqual(CombatPresets.tuning({})[key], value)
					T.expectEqual(CombatPresets.tuning({ essai = "Z" })[key], value)
					T.expectEqual(CombatPresets.tuning({ essai = 3 })[key], value)
				end
			end)
		end)

		T.it("applique le préréglage choisi sans toucher au réglage en place", function()
			local before = table.clone(CombatConfig.TUNING)
			withTestGroup(function()
				T.expectEqual(CombatPresets.tuning({ essai = "B" }).hitlagScale, 1.5)
				T.expectEqual(CombatPresets.tuning({ essai = "B" }).shield, before.shield)
				T.expectEqual(CombatPresets.tuning({ essai = "C" }).shield.max, 1)
			end)
			for key, value in before do
				T.expectEqual(CombatConfig.TUNING[key], value, "CombatConfig.TUNING modifié : " .. key)
			end
		end)

		T.it("passe au préréglage suivant et revient au premier après le dernier", function()
			local presets = TEST_GROUP.presets
			for index, preset in presets do
				T.expectEqual(CombatPresets.following(TEST_GROUP, preset.id), presets[index % #presets + 1].id)
			end
			T.expectEqual(CombatPresets.following(TEST_GROUP, nil), presets[1].id)
			T.expectEqual(CombatPresets.find(TEST_GROUP, "inconnu"), nil)
			T.expectEqual(CombatPresets.group("essai"), nil)
			withTestGroup(function()
				T.expectEqual(CombatPresets.group("essai"), TEST_GROUP)
			end)
		end)
	end)
end
