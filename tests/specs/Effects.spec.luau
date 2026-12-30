-- Vérifie les fonctions pures des effets visuels : quand un effet de déplacement part (Shared.EffectEvents, en
-- suivant la simulation du premier personnage), force et point d'un coup, contrôle des annonces d'un client, et
-- mouvement des blocs (Shared.EffectMotion).
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local EffectEvents = loader:require("src/shared/EffectEvents")
	local EffectMotion = loader:require("src/shared/EffectMotion")
	local EffectsConfig = loader:require("src/shared/EffectsConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local STAGE = Stages.Main
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false }
	local RIGHT = { moveX = 1, run = true, jump = false, down = false }
	local LEFT = { moveX = -1, run = true, jump = false, down = false }
	local WALK = { moveX = 1, run = false, jump = false, down = false }
	local JUMP = { moveX = 0, run = false, jump = true, down = false }

	-- Cette méthode permet de rejouer une suite d'entrées lorsqu'un test attend les effets qu'elle produit ; retourne
	-- les effets dans l'ordre, chacun avec le tick où il part, et l'état final.
	local function play(steps: { { input: any, ticks: number } }, from: any?)
		-- Un tick au repos : une direction déjà tenue à l'apparition ne lance pas de départ
		local state = from
			or Fighter.step(Fighter.newState(STAGE.spawnPoints[2].x, 0, 1, NOVICE, STAGE), NEUTRAL, NOVICE, STAGE)
		local events, tick = {}, 0
		for _, step in steps do
			for _ = 1, step.ticks do
				tick += 1
				local previous = state
				state = Fighter.step(state, step.input, NOVICE, STAGE)
				for _, event in EffectEvents.motion(previous, state, NOVICE.movement) do
					event.tick = tick
					table.insert(events, event)
				end
			end
		end
		return events, state
	end

	-- Cette méthode permet de résumer des effets par leur sorte et leur sens lorsqu'un test compare leur suite.
	local function summary(events): string
		local names = {}
		for _, event in events do
			table.insert(names, event.kind .. (if event.direction < 0 then "-" else "+"))
		end
		return table.concat(names, " ")
	end

	T.it("la course part avec un seul nuage, au premier tick", function()
		local events = play({ { input = NEUTRAL, ticks = 3 }, { input = RIGHT, ticks = 40 } })
		T.expectEqual(summary(events), "RunStart+")
		T.expectEqual(events[1].tick, 4)
	end)

	T.it("la marche ne fait pas de poussière", function()
		T.expectEqual(summary(play({ { input = WALK, ticks = 40 }, { input = NEUTRAL, ticks = 30 } })), "")
	end)

	T.it("se recevoir en pleine course ne refait pas un départ", function()
		local runJump = { moveX = 1, run = true, jump = true, down = false }
		local events =
			play({ { input = RIGHT, ticks = 20 }, { input = runJump, ticks = 5 }, { input = RIGHT, ticks = 80 } })
		T.expectEqual(summary(events), "RunStart+ Land+")
	end)

	T.it("l'éclat suit l'éjection réelle : petit coup et coup bloqué à l'opposé de l'attaquant", function()
		local aim = EffectEvents.strikeAim
		T.expectNear((aim(30, 30, 1, false)), math.pi / 4)
		T.expect((aim(5, -40, 1, false)) < 0)
		T.expectNear((aim(0, 0, -1, false)), math.pi)
		T.expectNear((aim(0, 0, 1, false)), 0)
		T.expectNear((aim(30, 30, -1, true)), math.pi)
	end)

	T.it("l'éclat de deux attaques qui se croisent grandit avec les dégâts et ne va dans aucun sens", function()
		T.expectNear(EffectEvents.clashScale(10), 1)
		T.expectNear(EffectEvents.clashScale(3), 0.65)
		T.expectNear(EffectEvents.clashScale(18), 2.2)
		local x, y, count = 0, 0, 0
		local at = { x = 0, y = 0, z = 0, scale = 1 }
		for _, particle in
			EffectMotion.build(EffectsConfig.RECIPES.Clash, at, function()
				return 0.5
			end)
		do
			x, y, count = x + particle.vx, y + particle.vy, count + 1
			local color = particle.color
			T.expect(math.max(color.R, color.G, color.B) - math.min(color.R, color.G, color.B) < 0.06, "blanc")
		end
		T.expect(count > 10 and math.abs(x) < 1e-6 and math.abs(y) < 1e-6, "sans direction")
	end)

	T.it("lâcher la course donne un seul freinage, vers l'avant", function()
		T.expectEqual(
			summary(play({ { input = RIGHT, ticks = 30 }, { input = NEUTRAL, ticks = 40 } })),
			"RunStart+ Brake+"
		)
	end)

	T.it("la réception part du côté où va vraiment le corps, élan et poussée d'une éjection compris", function()
		local state = Fighter.newState(0, 0.3, 1, NOVICE, STAGE)
		state.body.grounded = false
		state.body.vx, state.body.vy, state.body.pushX = 10, -30, -40
		T.expectEqual(summary(play({ { input = NEUTRAL, ticks = 1 } }, state)), "Land-")
	end)

	T.it("un départ inversé ne lève de la poussière qu'à chaque départ", function()
		T.expectEqual(
			summary(play({ { input = RIGHT, ticks = 8 }, { input = LEFT, ticks = 8 }, { input = RIGHT, ticks = 8 } })),
			"RunStart+ RunStart- RunStart+"
		)
	end)

	T.it("un demi-tour pousse la poussière dans l'ancien sens, puis repart dans le nouveau", function()
		T.expectEqual(
			summary(play({ { input = RIGHT, ticks = 30 }, { input = LEFT, ticks = 30 } })),
			"RunStart+ Turn+ RunStart-"
		)
	end)

	T.it("saut, saut en l'air et réception, dont la force suit la chute", function()
		local events = play({
			{ input = NEUTRAL, ticks = 1 },
			{ input = JUMP, ticks = 20 },
			{ input = NEUTRAL, ticks = 4 },
			{ input = JUMP, ticks = 3 },
			{ input = NEUTRAL, ticks = 120 },
		})
		T.expectEqual(summary(events), "AirJump+ Land+")
		T.expectEqual(events[2].y, STAGE.spawnPoints[2].y) -- posé sur la plateforme au-dessus du départ
		T.expect(events[2].strength > 0 and events[2].strength < 1)
	end)

	T.it(
		"rien pendant un arrêt sur image, une réception au bout d'une éjection, dont la force compte la poussée",
		function()
			local state = Fighter.newState(0, 30, 1, NOVICE, STAGE)
			state = Fighter.applyHit(state, blow(0, -80, 60, 6))
			local events = play({ { input = NEUTRAL, ticks = 40 } }, state)
			T.expect(#events >= 1)
			T.expectEqual(events[1].kind, "Land")
			T.expect(events[1].tick > 6)
			T.expectEqual(events[1].strength, 1)
		end
	)

	T.it("la force d'un coup va de 0 (Direct) à 1 (smash qui sort)", function()
		T.expectEqual(EffectEvents.strikeStrength(EffectsConfig.STRIKE_MIN_SPEED), 0)
		T.expectEqual(EffectEvents.strikeStrength(200), 1)
		T.expect(EffectEvents.strikeStrength(40) < EffectEvents.strikeStrength(70))
		T.expectEqual(EffectEvents.trailStrength(30), nil)
		T.expect(EffectEvents.trailStrength(80) ~= nil)
	end)

	T.it("l'éclat tombe dans la boîte de la cible, même si la zone est à côté", function()
		local hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes)
		for _, x in { -6, -1, 0, 1, 6 } do
			local shape = { shape = "circle", x = x, y = 3, radius = 1, halfWidth = 0, halfHeight = 0 }
			local dx, dy = EffectEvents.contact(shape, 0, 0, hurtbox, 1)
			T.expect(math.abs(dx) <= hurtbox.right)
			T.expect(dy >= 0 and dy <= hurtbox.height)
		end
		local dx = EffectEvents.contact(nil, 0, 0, hurtbox, 1)
		T.expectEqual(dx, hurtbox.left)
	end)

	T.it("une perte de vie se montre au bord du cadre, vers son centre", function()
		local view = { left = -30, right = 30, bottom = 0, top = 40 }
		local x, y, angle = EffectEvents.knockOutPoint(view, 120, 20)
		T.expectEqual(x, 30 - EffectsConfig.KNOCK_OUT_MARGIN)
		T.expectEqual(y, 20)
		T.expect(math.abs(math.abs(angle) - math.pi) < 1e-6)
	end)

	T.it("une perte de vie reste au même endroit de l'écran quand la caméra se resserre", function()
		local from = { left = -60, right = 60, bottom = 0, top = 50 }
		local to = { left = -10, right = 50, bottom = 5, top = 30 }
		local pose = { x = 60, y = 25, z = 0, roll = 0, tilt = 0, length = 4, thickness = 2 }
		local moved = EffectMotion.reframe(pose, from, to)
		T.expectNear(moved.x, 50)
		T.expectNear(moved.y, 17.5)
		T.expectNear(moved.length, 2)
		T.expectNear(moved.thickness, 1)
	end)

	T.it("le serveur refuse une annonce mal formée ou loin du combattant", function()
		local check = EffectEvents.checkMotion
		T.expect(check("RunStart", 1, 0, 1, 1, 0, 0) ~= nil)
		T.expectEqual(check("Inconnu", 1, 0, 1, 1, 0, 0), nil)
		T.expectEqual(check(nil, 1, 0, 1, 1, 0, 0), nil)
		T.expectEqual(check("RunStart", 0 / 0, 0, 1, 1, 0, 0), nil)
		T.expectEqual(check("RunStart", "1", 0, 1, 1, 0, 0), nil)
		T.expectEqual(check("RunStart", 1, 0, 1, math.huge, 0, 0), nil)
		T.expectEqual(check("RunStart", 90, 0, 1, 1, 0, 0), nil)
		T.expectEqual(check("RunStart", 1, 0, 1, 1, math.huge, math.huge), nil)
		T.expectEqual(check("RunStart", 1, 0, -7, 9, 0, 0).strength, 1)
		T.expectEqual(check("RunStart", 1, 0, -7, 9, 0, 0).direction, -1)
	end)

	T.it("le débit d'un client est limité, puis se recharge", function()
		local bucket = { tokens = EffectsConfig.MOTION_BURST, at = 0 }
		local accepted = 0
		for _ = 1, 50 do
			if EffectEvents.take(bucket, 0) then
				accepted += 1
			end
		end
		T.expectEqual(accepted, EffectsConfig.MOTION_BURST)
		T.expect(EffectEvents.take(bucket, 1))
	end)

	T.it("chaque effet se construit, s'éteint, et tient plusieurs fois dans le plafond de blocs", function()
		for name, layers in EffectsConfig.RECIPES do
			for _, strength in { 0, 0.5, 1 } do
				local at = { x = 0, y = 0, z = 0, angle = 0.5, strength = strength, scale = 1 }
				local particles = EffectMotion.build(layers, at, math.random)
				T.expect(#particles > 0, name)
				T.expect(#particles * 3 <= EffectsConfig.MAX_PARTS, name)
				for _, particle in particles do
					local pose = EffectMotion.sample(particle, 0)
					T.expect(pose and pose.thickness > 0 and pose.length > 0, name)
					T.expect(particle.duration < 1.5, name)
					T.expectEqual(EffectMotion.sample(particle, particle.duration), nil)
				end
			end
		end
	end)

	T.it("la poussière est presque pleine dès la première image et ne passe pas sous le sol", function()
		for _, name in { "RunStart", "Brake", "Turn", "Land" } do
			local at = { x = 0, y = 12, z = 0, direction = 1, strength = 1 }
			for _, particle in EffectMotion.build(EffectsConfig.RECIPES[name], at, math.random) do
				T.expect(EffectMotion.envelope(particle, 0) >= 0.5, name)
				for step = 0, 20 do
					local pose = EffectMotion.sample(particle, step / 60)
					if pose then
						T.expect(pose.y - pose.thickness / 2 >= 12 - 1e-6, name)
					end
				end
			end
		end
	end)

	T.it("le nuage du départ part derrière, dans les deux sens", function()
		for _, direction in { 1, -1 } do
			local at = { x = 5, y = 0, z = 0, direction = direction, strength = 1 }
			for _, particle in EffectMotion.build(EffectsConfig.RECIPES.RunStart, at, math.random) do
				T.expect((particle.x - 5) * direction < 0)
				T.expect(particle.vx * direction < 0)
			end
		end
	end)
end
