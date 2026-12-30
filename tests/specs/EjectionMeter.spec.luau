-- Vérifie le relevé d'éjection (Shared.Combat.EjectionMeter) : suivi d'un combattant éjecté jusqu'au repos ou à la
-- sortie des limites, distances relevées, et ligne écrite par la sonde.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local EjectionMeter = loader:require("src/shared/Combat/EjectionMeter")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local StageGeometry = loader:require("src/shared/StageGeometry")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local STAGE = Stages.Test
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }
	local HIT = NOVICE.moves.TiltForward.hit

	-- Cette méthode permet de rejouer le coup d'élan sur une cible au repos au centre du sol, à un pourcentage
	-- donné, et de rendre le relevé de la sonde avec l'éjection calculée.
	local function measure(percent: number)
		local state = Fighter.step(Fighter.newState(0, 0, -1, NOVICE, STAGE), NEUTRAL, NOVICE, STAGE)
		local launch = Knockback.launch(
			HIT,
			Knockback.percentAfter(percent, HIT),
			NOVICE.movement.weight,
			1,
			1,
			CombatConfig.TUNING,
			true
		)
		local meter = EjectionMeter.new()
		EjectionMeter.begin(meter, state.body.x, state.body.y, launch, "essai")
		state = Fighter.applyHit(state, launch)
		for _ = 1, 2000 do
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			local outside = StageGeometry.isOutsideBlastZone(STAGE, state.body.x, state.body.y)
			local record = EjectionMeter.push(meter, state, outside)
			if record then
				return record, launch, meter
			end
		end
		error("relevé jamais terminé", 2)
	end

	T.describe("EjectionMeter", function()
		T.it("ne relève rien tant qu'aucun coup n'est reçu", function()
			local meter = EjectionMeter.new()
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			T.expectEqual(EjectionMeter.push(meter, state, false), nil)
		end)

		T.it("relève l'éjection jusqu'au repos de la cible", function()
			local record, launch, meter = measure(0)
			T.expect(not record.ko, "reste en jeu à 0 %")
			T.expectEqual(record.label, "essai")
			T.expectNear(record.speed, math.sqrt(launch.vx ^ 2 + launch.vy ^ 2), 1e-6)
			T.expectNear(record.angle, 42.5, 1e-6)
			T.expectEqual(record.hitstun, launch.hitstun)
			T.expect(record.dx > 4 and record.dy > 1, "partie vers l'avant et vers le haut")
			T.expect(record.distance >= record.dx and record.distance <= record.dx + record.dy)
			T.expectNear(record.restY, 0, 1e-6, "reposée sur le sol")
			T.expect(record.restX > 0 and record.restX <= record.dx + 1e-6)
			T.expect(record.ticks > launch.hitlag + launch.hitstun, "le relevé dure jusqu'au repos")
			T.expectEqual(meter.record, nil, "relevé clos")
		end)

		T.it("signale la sortie des limites", function()
			local record = measure(200)
			T.expect(record.ko, "sortie à 200 %")
			T.expect(record.distance > 60)
		end)

		T.it("mesure plus loin quand le pourcentage monte", function()
			local previous = 0
			for _, percent in { 0, 25, 50 } do
				local record = measure(percent)
				T.expect(not record.ko, percent .. " % : en jeu")
				T.expect(record.distance > previous, percent .. " %")
				previous = record.distance
			end
		end)

		T.it("écrit le relevé en une ligne", function()
			local rest = EjectionMeter.describe(measure(0), 1 / 60)
			T.expect(string.find(rest, "essai", 1, true) ~= nil)
			T.expect(string.find(rest, "repos à", 1, true) ~= nil)
			local out = EjectionMeter.describe(measure(200), 1 / 60)
			T.expect(string.find(out, "sorti des limites", 1, true) ~= nil)
		end)
	end)
end
