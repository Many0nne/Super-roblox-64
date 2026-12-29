-- Vérifie la géométrie des stages : cohérence de chaque stage du registre et tests de position.
return function(T, Loader)
	local loader = Loader.new()
	local StageGeometry = loader:require("src/shared/StageGeometry")
	local Stages = loader:require("src/shared/Stages")

	T.describe("StageGeometry.heightAbove", function()
		T.it("donne la hauteur au-dessus du bloc le plus proche sous un point", function()
			local stage = Stages.Test
			T.expectEqual(StageGeometry.heightAbove(stage, 0, 3, 0), 3, "au-dessus du sol")
			T.expectEqual(StageGeometry.heightAbove(stage, -20, 13, 0), 1, "au-dessus de la plateforme, pas du sol")
			T.expectEqual(StageGeometry.heightAbove(stage, -20, 11, 0), 11, "sous la plateforme : le sol")
			T.expectEqual(StageGeometry.heightAbove(stage, 0, -0.05, 0), 0, "posé, à l'arrondi du réseau près")
			T.expectEqual(StageGeometry.heightAbove(stage, 40.3, 2, 0.5), 2, "le bord porte encore un demi-corps")
			T.expectEqual(StageGeometry.heightAbove(stage, 60, 2, 0.5), math.huge, "dans le vide")
		end)
	end)

	-- Cette méthode permet de fabriquer un stage minimal valide lorsqu'un test veut y introduire un défaut.
	local function validStage()
		return {
			id = "Spec",
			platforms = {
				{ name = "Sol", rect = { left = -10, right = 10, bottom = -2, top = 0 }, passThrough = false },
			},
			blastZone = { left = -50, right = 50, bottom = -30, top = 40 },
			cameraBounds = { left = -30, right = 30, bottom = -15, top = 25 },
			spawnPoints = { { x = 0, y = 0, facing = 1 } },
			visual = { depth = 10, front = 2, solidColor = { 0, 0, 0 }, passThroughColor = { 255, 255, 255 } },
		}
	end

	T.describe("StageGeometry", function()
		T.it("valide tous les stages du registre", function()
			local count = 0
			for id, stage in Stages do
				count += 1
				T.expectEqual(stage.id, id, "clé du registre")
				local problems = StageGeometry.validate(stage)
				T.expectEqual(#problems, 0, id .. " : " .. table.concat(problems, " ; "))
			end
			T.expect(count >= 1, "le registre contient au moins un stage")
		end)

		T.it("le stage de test a un sol plein et deux plateformes traversables à des hauteurs différentes", function()
			local solid, passThrough = {}, {}
			for _, platform in Stages.Test.platforms do
				table.insert(if platform.passThrough then passThrough else solid, platform)
			end
			T.expectEqual(#solid, 1)
			T.expectEqual(#passThrough, 2)
			T.expect(passThrough[1].rect.top ~= passThrough[2].rect.top, "hauteurs différentes")
			T.expectEqual(#Stages.Test.spawnPoints, 4, "4 points d'apparition")
		end)

		T.it(
			"garde la face avant des blocs au ras des combattants, pour ne pas cacher un corps suspendu (#90)",
			function()
				local DrawnConfig = loader:require("src/shared/DrawnConfig")
				for id, stage in Stages do
					local visual = stage.visual
					local front = StageGeometry.centerDepth(visual) + visual.depth / 2
					T.expectNear(front, visual.front, 1e-9, id .. " : face avant")
					T.expect(front <= 2, id .. " : pas plus avancée que le bras le plus proche de la caméra")
					T.expect(front >= DrawnConfig.SHADOW_WIDTH / 2, id .. " : porte les pieds et leur ombre")
				end
			end
		)

		T.it("signale une face avant derrière le plan de combat", function()
			local stage = validStage()
			stage.visual.front = 0
			T.expectEqual(#StageGeometry.validate(stage), 1)
		end)

		T.it("accepte un stage minimal valide", function()
			T.expectEqual(#StageGeometry.validate(validStage()), 0)
		end)

		T.it("signale un point d'apparition dans le vide", function()
			local stage = validStage()
			stage.spawnPoints[1].x = 20
			T.expectEqual(#StageGeometry.validate(stage), 1)
		end)

		T.it("signale un cadre de caméra qui dépasse des limites d'éjection", function()
			local stage = validStage()
			stage.cameraBounds.right = 60
			T.expectEqual(#StageGeometry.validate(stage), 1)
		end)

		T.it("signale un rectangle inversé et l'absence de sol plein", function()
			local stage = validStage()
			stage.blastZone.top = -40
			T.expect(#StageGeometry.validate(stage) >= 1, "rectangle inversé")

			stage = validStage()
			stage.platforms[1].passThrough = true
			T.expectEqual(#StageGeometry.validate(stage), 1, "aucun sol plein")
		end)

		T.it("détecte la sortie des limites d'éjection, bords compris à l'intérieur", function()
			local stage = validStage()
			T.expectEqual(StageGeometry.isOutsideBlastZone(stage, 0, 0), false)
			T.expectEqual(StageGeometry.isOutsideBlastZone(stage, 50, 40), false)
			T.expectEqual(StageGeometry.isOutsideBlastZone(stage, 50.1, 0), true)
			T.expectEqual(StageGeometry.isOutsideBlastZone(stage, -50.1, 0), true)
			T.expectEqual(StageGeometry.isOutsideBlastZone(stage, 0, -30.1), true)
			T.expectEqual(StageGeometry.isOutsideBlastZone(stage, 0, 40.1), true)
		end)
	end)
end
