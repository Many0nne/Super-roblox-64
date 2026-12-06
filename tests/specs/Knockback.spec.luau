-- Vérifie les dégâts et l'éjection (Shared.Combat.Knockback) : pourcentage, vitesse selon le pourcentage et le
-- poids, direction, étourdissement, arrêt sur image, préréglages globaux et stats du vol d'éjection.
return function(T, Loader)
	local loader = Loader.new()
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local CombatPresets = loader:require("src/shared/CombatPresets")
	local Characters = loader:require("src/shared/Characters")

	-- Réglages neutres : les tests de la formule ne dépendent pas du réglage global retenu (CombatConfig.TUNING)
	local TUNING = { knockbackScale = 1, hitlagScale = 1 }
	local REFERENCE = CombatConfig.WEIGHT_REFERENCE
	local HIT = { damage = 10, angle = 30, baseKnockback = 40, knockbackGrowth = 50, hitlag = 6 }

	T.describe("Knockback", function()
		T.it("ajoute les dégâts au pourcentage, jusqu'au plafond", function()
			T.expectEqual(Knockback.percentAfter(0, HIT), 10)
			T.expectEqual(Knockback.percentAfter(87.5, HIT), 97.5)
			T.expectEqual(Knockback.percentAfter(CombatConfig.MAX_PERCENT - 3, HIT), CombatConfig.MAX_PERCENT)
		end)

		T.it("éjecte plus vite quand le pourcentage monte", function()
			T.expectNear(Knockback.speed(HIT, 0, REFERENCE, TUNING), 40)
			T.expectNear(Knockback.speed(HIT, 50, REFERENCE, TUNING), 65)
			T.expectNear(Knockback.speed(HIT, 100, REFERENCE, TUNING), 90)
			T.expectNear(Knockback.speed(HIT, 150, REFERENCE, TUNING), 115)
			local previous = -1
			for percent = 0, 300, 10 do
				local speed = Knockback.speed(HIT, percent, REFERENCE, TUNING)
				T.expect(speed > previous, "la vitesse croît avec le pourcentage")
				previous = speed
			end
		end)

		T.it("éjecte moins loin un personnage lourd, plus loin un léger", function()
			T.expectNear(Knockback.weightFactor(REFERENCE), 1)
			local heavy = Knockback.speed(HIT, 100, REFERENCE * 1.3, TUNING)
			local normal = Knockback.speed(HIT, 100, REFERENCE, TUNING)
			local light = Knockback.speed(HIT, 100, REFERENCE * 0.7, TUNING)
			T.expect(heavy < normal and normal < light, "ordre des poids")
			T.expectNear(heavy / normal, (1 / 1.3) ^ CombatConfig.WEIGHT_EXPONENT)
			T.expectNear(light / normal, (1 / 0.7) ^ CombatConfig.WEIGHT_EXPONENT)
			for percent = 0, 150, 50 do
				T.expect(
					Knockback.speed(HIT, percent, 130, TUNING) < Knockback.speed(HIT, percent, 80, TUNING),
					"à " .. percent .. " %"
				)
			end
		end)

		T.it("oriente l'éjection selon le regard de l'attaquant et l'angle du coup", function()
			local right = Knockback.launch(HIT, 100, REFERENCE, 1, 1, TUNING)
			T.expectNear(right.vx, 90 * math.cos(math.rad(30)), 1e-6)
			T.expectNear(right.vy, 90 * math.sin(math.rad(30)), 1e-6)
			local left = Knockback.launch(HIT, 100, REFERENCE, -1, 1, TUNING)
			T.expectNear(left.vx, -right.vx, 1e-6)
			T.expectNear(left.vy, right.vy, 1e-6)
			-- Angle au-delà de 90 degrés : la cible part derrière l'attaquant ; au-delà de 180, vers le bas
			local behind = table.clone(HIT)
			behind.angle = 150
			T.expect(Knockback.launch(behind, 0, REFERENCE, 1, 1, TUNING).vx < 0, "derrière l'attaquant")
			local down = table.clone(HIT)
			down.angle = 280
			T.expect(Knockback.launch(down, 0, REFERENCE, 1, 1, TUNING).vy < 0, "vers le bas")
		end)

		T.it("éjecte du côté de la cible pour un coup qui frappe tout autour", function()
			local around = table.clone(HIT)
			around.away = true
			T.expect(Knockback.launch(around, 0, REFERENCE, 1, -1, TUNING).vx < 0, "cible à gauche")
			T.expect(Knockback.launch(around, 0, REFERENCE, 1, 1, TUNING).vx > 0, "cible à droite")
			T.expect(Knockback.launch(around, 0, REFERENCE, -1, 1, TUNING).vx > 0, "regard ignoré")
		end)

		T.it("étourdit en proportion de la force, avec le supplément du coup", function()
			local base = CombatConfig.HITSTUN_BASE_TICKS
			local perSpeed = CombatConfig.HITSTUN_TICKS_PER_SPEED
			T.expectEqual(Knockback.hitstun(HIT, 0), base)
			T.expectEqual(Knockback.hitstun(HIT, 100), math.floor(base + 100 * perSpeed + 0.5))
			local stunning = table.clone(HIT)
			stunning.stun = 7
			T.expectEqual(Knockback.hitstun(stunning, 100), Knockback.hitstun(HIT, 100) + 7)
			local launch = Knockback.launch(HIT, 100, REFERENCE, 1, 1, TUNING)
			T.expectEqual(launch.hitstun, Knockback.hitstun(HIT, 90))
			T.expect(
				Knockback.launch(HIT, 150, REFERENCE, 1, 1, TUNING).hitstun > launch.hitstun,
				"plus de pourcentage, plus d'étourdissement"
			)
		end)

		T.it("applique la force d'éjection globale, celle retenue comme celle de chaque préréglage", function()
			local neutral = Knockback.speed(HIT, 100, REFERENCE, TUNING)
			T.expectNear(
				Knockback.speed(HIT, 100, REFERENCE, CombatConfig.TUNING),
				neutral * CombatConfig.TUNING.knockbackScale
			)
			local group = CombatPresets.group("knockback")
			local scales = {}
			for _, preset in group.presets do
				local tuning = CombatPresets.tuning({ knockback = preset.id })
				T.expectNear(Knockback.speed(HIT, 100, REFERENCE, tuning), neutral * tuning.knockbackScale)
				T.expect(not scales[tuning.knockbackScale], "deux préréglages de même force : " .. preset.id)
				scales[tuning.knockbackScale] = true
				-- Plus de force : plus d'étourdissement, le vol dure plus longtemps
				T.expect(
					Knockback.launch(HIT, 100, REFERENCE, 1, 1, tuning).hitstun
						== Knockback.hitstun(HIT, neutral * tuning.knockbackScale)
				)
			end
		end)

		T.it("applique les préréglages d'arrêt sur image", function()
			T.expectEqual(Knockback.hitlag(HIT, TUNING), 6)
			T.expectEqual(
				Knockback.hitlag(HIT, CombatPresets.tuning({ hitlag = "A" })),
				6 * CombatConfig.TUNING.hitlagScale
			)
			T.expectEqual(Knockback.hitlag(HIT, CombatPresets.tuning({ hitlag = "B" })), 0)
			T.expectEqual(Knockback.hitlag(HIT, CombatPresets.tuning({ hitlag = "C" })), 12)
		end)

		T.it("dérive les stats du vol d'éjection sans toucher à celles du personnage", function()
			local stats = Characters.Novice.movement
			local copy = table.clone(stats)
			local tumble = Knockback.tumbleStats(stats)
			local recovery = Knockback.recoveryStats(stats)
			T.expectNear(tumble.gravity, stats.gravity * CombatConfig.TUMBLE_GRAVITY_SCALE)
			T.expectEqual(tumble.airDeceleration, CombatConfig.TUMBLE_DRAG)
			T.expectEqual(tumble.airAcceleration, CombatConfig.TUMBLE_DRAG + CombatConfig.TUMBLE_CONTROL)
			T.expectEqual(recovery.airDeceleration, CombatConfig.TUMBLE_DRAG)
			T.expectEqual(recovery.gravity, stats.gravity)
			T.expectEqual(Knockback.tumbleStats(stats), tumble, "même table d'un appel à l'autre")
			for key, value in copy do
				T.expectEqual(stats[key], value, "stat du personnage modifiée : " .. key)
			end
		end)
	end)

	T.describe("CombatPresets", function()
		T.it("chaque groupe part du réglage en place et porte des préréglages cohérents", function()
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
						T.expectEqual(type(CombatConfig.TUNING[key]), "number", key .. " n'est pas un réglage")
						T.expectEqual(type(value), "number", key)
					end
				end
			end
		end)

		T.it("garde le réglage en place sans lettre ou avec une lettre inconnue", function()
			local before = table.clone(CombatConfig.TUNING)
			for key, value in before do
				T.expectEqual(CombatPresets.tuning({})[key], value)
				T.expectEqual(CombatPresets.tuning({ knockback = "Z", hitlag = 3 })[key], value)
			end
			-- Appliquer un préréglage ne modifie pas le réglage en place
			CombatPresets.tuning({ knockback = "B", hitlag = "C" })
			for key, value in before do
				T.expectEqual(CombatConfig.TUNING[key], value, "CombatConfig.TUNING modifié : " .. key)
			end
		end)

		T.it("passe au préréglage suivant et revient au premier après le dernier", function()
			for _, group in CombatPresets.groups do
				local presets = group.presets
				for index, preset in presets do
					T.expectEqual(CombatPresets.following(group, preset.id), presets[index % #presets + 1].id)
				end
				T.expectEqual(CombatPresets.following(group, nil), presets[1].id)
				T.expectEqual(CombatPresets.find(group, "inconnu"), nil)
			end
			T.expect(CombatPresets.group("knockback") ~= nil)
			T.expectEqual(CombatPresets.group("inconnu"), nil)
		end)
	end)
end
