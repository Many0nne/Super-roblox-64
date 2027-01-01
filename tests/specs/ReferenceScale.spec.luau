-- Vérifie l'échelle de la référence (Shared.ReferenceScale, issue #113) : les valeurs attendues en studs, les distances d'animation
-- agrandies comme le modèle, et qu'une seule constante commande tout ce qui est converti, sans toucher aux durées.
return function(T, Loader)
	-- Cette méthode permet de rassembler toutes les valeurs converties lorsqu'on les compare à une autre échelle ; `ratio` ne
	-- sert qu'à ce test : il multiplie la constante avant que les modules la lisent.
	local function world(ratio: number)
		local loader = Loader.new()
		local scale = loader:require("src/shared/ReferenceScale")
		scale.STUDS_PER_UNIT *= ratio
		local characters = loader:require("src/shared/Characters")
		return {
			scale = scale,
			characters = characters,
			combat = loader:require("src/shared/CombatConfig"),
			down = loader:require("src/shared/DownConfig"),
			camera = loader:require("src/shared/CameraConfig"),
			effects = loader:require("src/shared/EffectsConfig"),
			ejection = loader:require("src/shared/Combat/Ejection"),
			animations = loader:require("src/shared/Animations").Novice,
			stage = loader:require("src/shared/Stages").Main,
		}
	end

	T.describe("ReferenceScale", function()
		T.it("donne les valeurs attendues en studs", function()
			local now = world(1)
			for id, character in now.characters do
				local stats = character.movement
				T.expectEqual(stats.bodyHeight, now.scale.BODY_STUDS, id)
				for key, value in
					{
						walkSpeed = 16.8,
						runSpeed = 30.7,
						dashSpeed = 37.7,
						gravity = 100.5,
						maxFallSpeed = 30.7,
						fastFallSpeed = 48.9,
						airMaxSpeed = 20.9,
						turnRunDistance = 2.58,
					}
				do
					T.expectNear(stats[key], value, 0.06, id .. "." .. key)
				end
			end
			T.expectNear(now.combat.PAUSE.nudgeDistance, 1.95, 0.01)
			T.expectNear(now.scale.speed(60), 41.9, 0.05, "seuil de mise à terre")
		end)

		T.it("agrandit les distances des animations comme le modèle : les roulades au sol ne changent pas", function()
			local actions = world(1).down.ACTIONS
			T.expectNear(actions.RollForward.distance, 13.7, 0.05)
			T.expectNear(actions.RollBack.distance, 13.7, 0.05)
			T.expectNear(actions.TechForward.distance, 15.6, 0.05)
			T.expectNear(actions.TechBack.distance, 15.6, 0.05)
		end)

		T.it("commande seule toutes les valeurs converties, et aucune durée", function()
			local before, after = world(1), world(2)
			-- Cette méthode permet de vérifier qu'une valeur a suivi l'échelle.
			local function doubled(name: string, a: number, b: number)
				T.expectNear(b, a * 2, 1e-6, name)
			end
			-- Ce qui ne vient pas de la référence, ou se compte en images
			local fixed = { bodyHalfWidth = true, bodyHeight = true, weight = true, dashCarry = true, airJumps = true }
			for id, character in before.characters do
				for key, value in character.movement do
					local other = after.characters[id].movement[key]
					if fixed[key] or string.find(key, "Tick") or key == "turnRunPeak" then
						T.expectEqual(other, value, key)
					else
						doubled(id .. "." .. key, value, other)
					end
				end
				for _, slot in { "DashAttack", "TiltUp", "TiltDown", "LedgeAttack" } do
					local other = after.characters[id].moves[slot]
					local motion = character.moves[slot].motion
					if motion then
						doubled(slot .. " : avance", motion[3].vx, other.motion[3].vx)
					end
					-- Posée sur notre geste, une zone n'en suit pas l'échelle ; sa taille, si
					T.expectNear(other.hitboxes[1].y, character.moves[slot].hitboxes[1].y, 1e-6, slot .. " : place")
					doubled(slot .. " : rayon", character.moves[slot].hitboxes[1].radius, other.hitboxes[1].radius)
				end
			end
			for kind, action in before.down.ACTIONS do
				T.expectEqual(after.down.ACTIONS[kind].ticks, action.ticks, kind)
				if action.distance then
					doubled(kind, action.distance, after.down.ACTIONS[kind].distance)
				end
			end
			doubled("décalage", before.combat.PAUSE.nudgeDistance, after.combat.PAUSE.nudgeDistance)
			doubled("recul", before.combat.CLASH.reboundSpeedPerTick, after.combat.CLASH.reboundSpeedPerTick)
			doubled("éjection", (before.ejection.landed(1e6)), (after.ejection.landed(1e6)))
			for _, key in { "MARGIN_AHEAD", "MARGIN_BEHIND", "MIN_FRAME_HEIGHT", "LOWERING_FROM", "EMPTY_FRAME_HEIGHT" } do
				doubled(key, before.camera[key], after.camera[key])
			end
			for _, key in
				{ "STRIKE_MIN_SPEED", "STRIKE_MAX_SPEED", "LAND_MIN_SPEED", "LAND_MAX_SPEED", "TRAIL_MIN_SPEED" }
			do
				doubled(key, before.effects[key], after.effects[key])
			end
			doubled(
				"piste de marche",
				before.animations.clips.Walk.groundSpeed,
				after.animations.clips.Walk.groundSpeed
			)
			for _, zone in { "blastZone", "cameraBounds" } do
				for side, value in before.stage[zone] do
					doubled(zone .. "." .. side, value, after.stage[zone][side])
				end
			end
			for index, platform in before.stage.platforms do
				for _, side in { "left", "right", "top" } do
					doubled(platform.name, platform.rect[side], after.stage.platforms[index].rect[side])
				end
			end
		end)
	end)
end
