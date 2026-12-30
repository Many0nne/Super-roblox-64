-- Vérifie la pause à l'impact et le décalage de la cible (issue #105), règles et simulation : la pause suit les dégâts infligés, la
-- cible se décale sans toucher à son éjection ; correction de la pause de l'attaquant.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Movement = loader:require("src/shared/Movement")
	local Nudge = loader:require("src/shared/Combat/Nudge")
	local Shield = loader:require("src/shared/Combat/Shield")
	local StrikePause = loader:require("src/shared/Combat/StrikePause")

	local STAGE = loader:require("src/shared/Stages").Main
	local NOVICE = Characters.Novice
	local HALF_WIDTH = NOVICE.movement.bodyHalfWidth
	local TUNING = CombatConfig.TUNING
	local DISTANCE = CombatConfig.PAUSE.nudgeDistance
	local LAUNCH = blow(30, 40, 20, 9)

	-- Cette méthode permet de donner les entrées d'un tick sans touche, avec un coup sec s'il y en a un.
	local function input(x: number?, y: number?, age: number?): any
		local nudge = if x then { x = x, y = y or 0, age = age or 1 } else nil
		return { moveX = 0, run = false, jump = false, down = false, attack = false, nudge = nudge }
	end

	-- Cette méthode permet de poser un combattant, au sol par défaut, puis de lui faire recevoir un coup.
	local function struck(x: number, y: number?, launch: any?)
		local state = Fighter.step(Fighter.newState(x, y or 0, 1, NOVICE, STAGE), input(), NOVICE, STAGE)
		return Fighter.applyHit(state, launch or LAUNCH)
	end

	-- Cette méthode permet de faire passer des ticks sans touche.
	local function wait(state, ticks: number)
		for _ = 1, ticks do
			state = Fighter.step(state, input(), NOVICE, STAGE)
		end
		return state
	end

	T.describe("Pause à l'impact : durée", function()
		T.it("garde la règle retenue le 2026-12-30 : 5 + dégâts / 3, partie entière", function()
			for damage, ticks in { [3] = 6, [9] = 8, [10] = 8, [12] = 9, [13] = 9, [15] = 10, [18] = 11, [25.2] = 13 } do
				T.expectEqual(Knockback.hitlag(damage, TUNING), ticks, "dégâts " .. damage)
			end
			T.expectEqual(Knockback.hitlag(5.5, TUNING), 6, "moitié à terre")
			T.expectNear(DISTANCE, 168 * 5.2 / 447, 1e-9, "168 unités")
		end)

		T.it("ne laisse aucune pause dans les coups des kits, sauf celle du petit coup du maintien", function()
			for id, character in Characters do
				for slot, move in character.moves do
					local hits = { move.hit, move.projectile and move.projectile.explosion.hit }
					for _, hitbox in move.hitboxes do
						table.insert(hits, hitbox.hit)
					end
					for _, hit in hits do
						T.expectEqual((hit :: any).hitlag, nil, id .. " " .. slot)
					end
				end
				T.expectEqual(character.moves.Grab.pummel.hitlag, 5, id)
			end
		end)

		T.it("donne la même pause au coup reçu et au coup bloqué", function()
			local hit = NOVICE.moves.TiltForward.hit
			T.expectEqual(Knockback.launch(hit, 50, 100, 1, 1, TUNING).hitlag, 9)
			T.expectEqual(Shield.block(hit, 50, 1, TUNING).hitlag, 9)
		end)

		T.it("n'attend pas d'un coup usé, sur une cible à terre, la pause d'un coup frais", function()
			local move = NOVICE.moves.AirForward
			-- 10 points pour sa partie faible : 8 usés, 4 à terre, donc 6 ticks au lieu de 8
			T.expectEqual(HitValidation.landingEnd(move, 0, 0, true, TUNING), move.startup + 2 + 6)
		end)
	end)

	T.describe("Pause à l'impact : décalage", function()
		T.it("déplace aussitôt la cible dans la direction donnée, les deux axes comptant en entier", function()
			for _, way in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 1, 1 }, { -0.7, 0.7 } } do
				local state = Fighter.step(struck(0), input(way[1], way[2]), NOVICE, STAGE)
				T.expectNear(state.body.x, way[1] * DISTANCE)
				T.expectNear(state.body.y, way[2] * DISTANCE)
				T.expectEqual(state.body.vx, 0)
				T.expectEqual(state.body.vy, 0)
			end
		end)

		T.it("ne change ni l'éjection, ni l'étourdissement, ni la durée de la pause", function()
			local plain, nudged = wait(struck(0), LAUNCH.hitlag), struck(0)
			for tick = 1, LAUNCH.hitlag do
				nudged = Fighter.step(nudged, input(if tick == 4 then -1 else nil, 1), NOVICE, STAGE)
			end
			for _, key in { "vx", "vy", "airJumpsLeft", "facing" } do
				T.expectEqual(nudged.body[key], plain.body[key], key)
			end
			T.expectEqual(nudged.hitstun, plain.hitstun)
			T.expectEqual(nudged.hitlag, 0)
			T.expectNear(nudged.body.x, -DISTANCE)
			T.expectNear(nudged.body.y, DISTANCE)
		end)

		T.it("s'arrête au dernier tick de la pause, et ne sert qu'à celui qui est touché", function()
			local state = wait(struck(0), LAUNCH.hitlag - 1)
			T.expectEqual(state.hitlag, 1)
			state = Fighter.step(state, input(1, 0), NOVICE, STAGE)
			T.expectEqual(state.body.x, 0, "dernier tick : l'éjection part")
			local block = { vx = 5, stun = 8, hitlag = 9, shield = 30, broken = false }
			local standing = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			T.expectEqual(
				Fighter.step(Fighter.applyBlock(standing, block), input(1), NOVICE, STAGE).body.x,
				0,
				"bloqué"
			)
			T.expectEqual(Fighter.step(Fighter.freeze(standing, 9), input(1), NOVICE, STAGE).body.x, 0, "attaquant")
		end)

		T.it("ignore un geste commencé avant l'impact", function()
			local early = Fighter.step(struck(0), input(1, 0, 2), NOVICE, STAGE)
			T.expectEqual(early.body.x, 0)
			local state = wait(struck(0), 1)
			T.expectNear(Fighter.step(state, input(1, 0, 2), NOVICE, STAGE).body.x, DISTANCE)
			T.expectEqual(Fighter.step(state, input(1, 0, 3), NOVICE, STAGE).body.x, 0)
		end)

		T.it("respecte sols, murs, dessous et plateformes traversables", function()
			local ground = STAGE.platforms[1].rect
			-- Vers le bas : posé, il y reste ; en l'air, il s'arrête sur le sol, sans s'y poser si le coup met à terre
			local low = Fighter.step(struck(0), input(1, -1), NOVICE, STAGE)
			T.expectEqual(low.body.y, ground.top)
			T.expectNear(low.body.x, DISTANCE)
			local air = Fighter.step(struck(0, 1), input(0, -1), NOVICE, STAGE)
			T.expectEqual(air.body.y, ground.top)
			T.expectEqual(air.body.grounded, false)
			T.expectEqual(wait(air, LAUNCH.hitlag).body.pushY > 0, true, "il part quand même")
			-- Contre le côté du bloc, et sous lui
			local x = ground.right + HALF_WIDTH + 1
			local wall = Fighter.step(struck(x, -8), input(-1, 0), NOVICE, STAGE)
			T.expectNear(wall.body.x, ground.right + HALF_WIDTH)
			local under = struck(0, ground.bottom - NOVICE.movement.bodyHeight - 1)
			T.expectNear(
				Fighter.step(under, input(0, 1), NOVICE, STAGE).body.y,
				ground.bottom - NOVICE.movement.bodyHeight
			)
			-- Plateforme traversable : retenu par le dessus, pas par le dessous
			local platform = STAGE.platforms[2].rect
			local middle = (platform.left + platform.right) / 2
			local on = Fighter.step(struck(middle, platform.top), input(0, -1), NOVICE, STAGE)
			T.expectEqual(on.body.y, platform.top)
			local below = struck(middle, platform.top - 1)
			local through = Fighter.step(below, input(0, 1), NOVICE, STAGE)
			T.expectNear(through.body.y, below.body.y + DISTANCE)
		end)

		T.it("quitte le sol vers le haut ou hors du bord, sans rien perdre", function()
			local edge = STAGE.platforms[1].rect.right
			local out = Fighter.step(struck(edge), input(1, 0), NOVICE, STAGE)
			T.expectEqual(out.body.grounded, false)
			T.expectEqual(out.body.airJumpsLeft, NOVICE.movement.airJumps)
			T.expectEqual(Fighter.step(struck(0), input(1, 0), NOVICE, STAGE).body.grounded, true)
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE).body
			local moved = Movement.displace(state, 0, 1, NOVICE.movement, STAGE)
			T.expectEqual(moved.grounded, false)
			T.expectEqual(state.grounded, true, "état d'origine intact")
		end)
	end)

	T.describe("Pause à l'impact : coup sec", function()
		T.it("au clavier : un appui par geste, l'autre axe s'il est tenu", function()
			T.expectEqual(Nudge.fromKeys(0, 0, 1, 1), nil, "tenir ne suffit pas")
			local side, diagonal = Nudge.fromKeys(-1, 0, 1, 0), Nudge.fromKeys(0, 1, 1, 1)
			T.expectEqual(side.x, -1, "l'appui l'emporte sur la touche opposée tenue")
			T.expectEqual(side.y, 0)
			T.expectEqual(diagonal.x, 1)
			T.expectEqual(diagonal.y, 1)
			T.expectEqual(diagonal.age, 1)
		end)

		-- Cette méthode permet de lire une suite de positions du stick et de donner les ticks où elle décale.
		local function read(positions: { { number } }): { number }
			local stick, ticks = Nudge.newStick(), {}
			for tick, position in positions do
				if Nudge.fromStick(stick, position[1], position[2]) then
					table.insert(ticks, tick)
				end
			end
			return ticks
		end

		T.it("au stick : donné d'un coup, assez loin, une fois par retour au centre", function()
			T.expectEqual(table.concat(read({ { 0, 0 }, { 1, 0 }, { 1, 0 }, { 1, 0 } }), " "), "2")
			T.expectEqual(table.concat(read({ { 0, 0 }, { 0.4, 0 }, { 0.6, 0 }, { 0.8, 0 } }), " "), "4", "3e tick")
			T.expectEqual(#read({ { 0, 0 }, { 0.4, 0 }, { 0.5, 0 }, { 0.6, 0 }, { 1, 0 } }), 0, "trop lent")
			T.expectEqual(#read({ { 0, 0 }, { 0.6, 0 }, { 0.6, 0 } }), 0, "pas assez loin")
			T.expectEqual(table.concat(read({ { 0, 0 }, { 0.5, 0.5 } }), " "), "2", "diagonale : 0,71 au total")
			T.expectEqual(table.concat(read({ { 1, 0 }, { 0, 0 }, { -1, 0 }, { 1, 0 } }), " "), "1 3 4")
			T.expectEqual(
				table.concat(read({ { 1, 0 }, { 1, 0 }, { 0.8, 0.5 } }), " "),
				"1 3",
				"l'autre axe, tenu à fond"
			)
		end)
	end)

	T.describe("Pause à l'impact : correction de l'attaquant", function()
		T.it("raccourcit la pause au plus long des coups qui la font", function()
			local pause = {}
			StrikePause.add(pause, 0, 1, 100, 9)
			StrikePause.add(pause, 9, 2, 100, 9)
			T.expectEqual(StrikePause.grant(pause, 1, 6, 103), 6, "l'autre coup tient encore")
			T.expectEqual(StrikePause.grant(pause, 2, 8, 103), 5)
			T.expectEqual(StrikePause.grant(pause, 2, 8, 120), 0, "arrivée après la fin")
			T.expectEqual(StrikePause.grant(pause, 3, 8, 103), nil)
			StrikePause.add(pause, 0, 4, 130, 9)
			T.expectEqual(StrikePause.grant(pause, 1, 6, 131), nil, "pause d'avant oubliée")
		end)

		T.it("garde le reste d'une pause qu'aucun coup n'explique", function()
			local pause = {}
			StrikePause.add(pause, 7, 1, 100, 9)
			T.expectEqual(StrikePause.grant(pause, 1, 5, 102), 5, "7 ticks étaient déjà en cours")
			StrikePause.add(pause, 5, nil, 102, 8)
			T.expectEqual(StrikePause.grant(pause, 1, 5, 103), 7, "un croisement l'a prolongée")
		end)

		T.it("ne rallonge rien, et ne touche pas à la pause d'un coup reçu", function()
			local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			state.hitlag = 5
			T.expectEqual(Fighter.shortenHitlag(state, 3).hitlag, 3)
			T.expectEqual(Fighter.shortenHitlag(state, 8).hitlag, 5)
			T.expectEqual(state.hitlag, 5, "état d'origine intact")
			T.expectEqual(Fighter.shortenHitlag(struck(0), 1).hitlag, LAUNCH.hitlag)
		end)

		T.it("une charge allonge la pause : dégâts chargés", function()
			local hit = Moves.chargedHit(NOVICE.moves.SmashUp.hit, CombatConfig.SMASH_CHARGE_MAX_TICKS)
			T.expectEqual(Knockback.hitlag(hit.damage, TUNING), 13)
		end)
	end)
end
