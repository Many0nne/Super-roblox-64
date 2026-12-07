-- Vérifie les attaques spéciales (issue #29) avec le premier personnage, sur le stage de test : choix du spécial,
-- spécial haut (montée, contrôle léger, coups multiples, chute impuissante et recharge au sol, au rebord ou sur un
-- coup reçu), objet du spécial neutre (vol, chute au sol, trajet rejoué par le serveur), contre du spécial bas
-- (fenêtre, riposte), et les préréglages de comparaison.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local CombatPresets = loader:require("src/shared/CombatPresets")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Knockback = loader:require("src/shared/Combat/Knockback")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Projectile = loader:require("src/shared/Combat/Projectile")
	local Special = loader:require("src/shared/Combat/Special")
	local SpecialConfig = loader:require("src/shared/SpecialConfig")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local STATS = NOVICE.movement
	local MOVES = NOVICE.moves
	local STAGE = Stages.Test
	local SOL = STAGE.platforms[1].rect
	local States = Fighter.States
	local Slots = Moves.Slots
	local TUNING = CombatConfig.TUNING
	-- Hauteur gagnée par un saut en l'air (docs/movement.md)
	local AIR_JUMP_HEIGHT = 11.44

	-- Cette méthode permet de composer les entrées d'un tick lorsqu'un test décrit un scénario : tout est relâché
	-- sauf ce que `held` précise.
	local function input(held: { [string]: any }?)
		local result =
			{ moveX = 0, run = false, jump = false, down = false, up = false, attack = false, special = false }
		for key, value in held or {} do
			result[key] = value
		end
		return result
	end

	local NEUTRAL = input()
	local UP_SPECIAL = input({ up = true, special = true })

	-- Cette méthode permet d'avancer un combattant de plusieurs ticks avec les mêmes entrées lorsqu'un test rejoue
	-- un scénario.
	local function run(state, held, ticks: number, tuning: any?)
		for _ = 1, ticks do
			state = Fighter.step(state, held, NOVICE, STAGE, tuning)
		end
		return state
	end

	-- Cette méthode permet d'avancer un combattant jusqu'à ce qu'une condition soit vraie lorsqu'un test attend un
	-- événement ; retourne l'état et le nombre de ticks, et échoue après `limit` ticks.
	local function runUntil(state, held, condition: (any) -> boolean, limit: number?)
		local max = limit or 600
		for index = 1, max do
			state = Fighter.step(state, held, NOVICE, STAGE)
			if condition(state) then
				return state, index
			end
		end
		error("condition jamais atteinte en " .. max .. " ticks", 2)
	end

	-- Cette méthode permet de créer un combattant au repos, touches relâchées (la touche spéciale compte pour tenue à
	-- l'apparition), lorsqu'un test démarre un scénario au sol.
	local function standing(x: number, facing: number?)
		return run(Fighter.newState(x, 0, facing or 1, NOVICE, STAGE), NEUTRAL, 1)
	end

	-- Cette méthode permet de créer un combattant au repos haut en l'air, loin du stage, lorsqu'un test mesure un
	-- spécial sans sol ni rebord à portée.
	local function floating(x: number, y: number, facing: number?)
		return run(Fighter.newState(x, y, facing or 1, NOVICE, STAGE), NEUTRAL, 1)
	end

	-- Cette méthode permet de lancer le spécial haut puis de laisser tomber le combattant jusqu'à la chute impuissante
	-- lorsqu'un test part de cet état.
	local function untilHelpless(state)
		state = Fighter.step(state, UP_SPECIAL, NOVICE, STAGE)
		return runUntil(state, NEUTRAL, function(s)
			return s.name == States.Helpless
		end)
	end

	T.describe("Spéciaux : choix", function()
		T.it("donne haut, bas ou neutre selon les directions tenues, au sol comme en l'air", function()
			T.expectEqual(Moves.selectSpecial(0, false, false, 1), Slots.SpecialNeutral)
			T.expectEqual(Moves.selectSpecial(0, true, false, 1), Slots.SpecialUp)
			T.expectEqual(Moves.selectSpecial(0, false, true, 1), Slots.SpecialDown)
			-- Pas de spécial latéral : une direction de côté tourne le spécial neutre vers elle
			local slot, facing = Moves.selectSpecial(-1, false, false, 1)
			T.expectEqual(slot, Slots.SpecialNeutral)
			T.expectEqual(facing, -1)
			local _, upFacing = Moves.selectSpecial(-1, true, false, 1)
			T.expectEqual(upFacing, -1, "le spécial haut part tourné vers la direction tenue")
			local _, downFacing = Moves.selectSpecial(-1, false, true, 1)
			T.expectEqual(downFacing, 1, "le contre garde le regard")

			local ground = Fighter.step(standing(0), input({ special = true }), NOVICE, STAGE)
			T.expectEqual(ground.moveId, Slots.SpecialNeutral)
			local air = Fighter.step(floating(0, 60), input({ special = true, down = true }), NOVICE, STAGE)
			T.expectEqual(air.moveId, Slots.SpecialDown)
			T.expectEqual(air.name, States.AirAttack)
		end)

		T.it("donne le spécial haut quand haut suit la touche de près, et annule un saut en préparation", function()
			-- K puis Z un tick après : le spécial neutre devient le spécial haut, sans saut en l'air
			local state = Fighter.step(floating(0, 60), input({ special = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SpecialNeutral)
			state = Fighter.step(state, input({ special = true, up = true, jump = true, tapUp = true }), NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SpecialUp, "changé en spécial haut")
			T.expectEqual(state.body.airJumpsLeft, STATS.airJumps, "le saut en l'air n'est pas parti")
			T.expect(
				HitValidation.checkStart(MOVES, Slots.SpecialUp, Slots.SpecialNeutral, 1),
				"accepté par le serveur"
			)

			-- Z puis K pendant la préparation du saut : le spécial haut part du sol, le saut est annulé
			local squat = Fighter.step(standing(0), input({ jump = true, up = true }), NOVICE, STAGE)
			T.expectEqual(squat.name, States.JumpSquat)
			local up = Fighter.step(squat, input({ jump = true, up = true, special = true }), NOVICE, STAGE)
			T.expectEqual(up.moveId, Slots.SpecialUp)
			T.expectEqual(up.body.jumpSquat, 0, "saut annulé")
		end)
	end)

	T.describe("Spéciaux : spécial haut", function()
		T.it("monte un peu plus haut qu'un saut en l'air, avec un contrôle horizontal léger", function()
			local start = floating(0, 60)
			local state = Fighter.step(start, UP_SPECIAL, NOVICE, STAGE)
			local apex = state.body.y
			for _ = 1, 60 do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				apex = math.max(apex, state.body.y)
			end
			local gained = apex - start.body.y
			T.expect(gained > AIR_JUMP_HEIGHT, string.format("plus haut qu'un saut en l'air : %.2f", gained))
			T.expect(gained < AIR_JUMP_HEIGHT * 1.5, string.format("pas beaucoup plus : %.2f", gained))

			-- Direction tenue : il dérive, mais bien moins qu'en l'air (19 studs/s)
			local drifting = Fighter.step(start, input({ up = true, special = true, moveX = 1 }), NOVICE, STAGE)
			drifting = run(drifting, input({ moveX = 1 }), 28)
			local moved = drifting.body.x - start.body.x
			T.expect(moved > 1 and moved < 6, string.format("contrôle léger : %.2f studs", moved))
		end)

		T.it("monte plus ou moins haut selon le préréglage de hauteur", function()
			local heights = {}
			for _, letter in { "B", "A", "C" } do
				local tuning = CombatPresets.tuning({ upHeight = letter })
				local start = floating(0, 60)
				local state = Fighter.step(start, UP_SPECIAL, NOVICE, STAGE, tuning)
				local apex = state.body.y
				for _ = 1, 60 do
					state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, tuning)
					apex = math.max(apex, state.body.y)
				end
				table.insert(heights, apex - start.body.y)
			end
			T.expect(heights[1] < heights[2] and heights[2] < heights[3], "B < A < C")
			T.expect(heights[1] > AIR_JUMP_HEIGHT, "même B monte plus haut qu'un saut en l'air")
		end)

		T.it("finit en chute impuissante : ni saut, ni coup, ni spécial, ni esquive jusqu'au sol", function()
			local state = untilHelpless(floating(0, 60))
			local jumps = state.body.airJumpsLeft
			for _, held in
				{
					input({ jump = true }),
					input({ attack = true }),
					input({ special = true, up = true }),
					input({ shield = true }),
					input({ down = true }),
				}
			do
				state = Fighter.step(state, held, NOVICE, STAGE)
				T.expectEqual(state.name, States.Helpless)
				T.expectEqual(state.moveId, nil)
				T.expectEqual(state.airDodgeTick, 0)
				T.expect(not state.body.fastFalling, "pas de chute rapide")
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			T.expectEqual(state.body.airJumpsLeft, jumps, "saut en l'air gardé pour plus tard")
			-- Il dérive quand même avec la direction tenue
			local before = state.body.x
			state = run(state, input({ moveX = 1 }), 20)
			T.expect(state.body.x > before + 1, "dérive pendant la chute")
		end)

		T.it("recharge le spécial haut au sol, après une courte récupération", function()
			local state = untilHelpless(floating(0, 30))
			state = runUntil(state, NEUTRAL, function(s)
				return s.body.grounded
			end)
			T.expectEqual(state.name, States.AttackLand)
			T.expect(not state.helpless, "plus impuissant au sol")
			state = run(state, NEUTRAL, SpecialConfig.HELPLESS_LANDING_TICKS + 1)
			state = Fighter.step(state, UP_SPECIAL, NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SpecialUp, "spécial haut de nouveau disponible")
		end)

		T.it("recharge le spécial haut quand il subit un coup", function()
			local state = untilHelpless(floating(0, 60))
			state = Fighter.applyHit(state, { vx = 10, vy = 10, hitstun = 5, hitlag = 0 })
			T.expect(not state.helpless, "plus impuissant une fois touché")
			state = runUntil(state, NEUTRAL, function(s)
				return s.hitstun == 0
			end)
			state = Fighter.step(state, UP_SPECIAL, NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SpecialUp, "spécial haut de nouveau disponible en l'air")
		end)

		T.it("s'accroche au rebord en redescendant et y recharge le spécial haut", function()
			-- Sous le bord droit, tourné vers le stage : le spécial haut remonte jusqu'à portée du rebord
			local state = floating(SOL.right + 1.5, SOL.top - 18, -1)
			state = Fighter.step(state, input({ up = true, special = true, moveX = -1 }), NOVICE, STAGE)
			local rising = true
			state = runUntil(state, input({ moveX = -1 }), function(s)
				if s.body.vy > 0 then
					rising = true
				end
				return s.name == States.LedgeHang
			end, 200)
			T.expect(rising, "il est bien monté")
			T.expect(not state.helpless, "plus impuissant au rebord")
			T.expectEqual(state.moveId, nil)
			-- Lâché, il peut relancer le spécial haut
			state = run(state, NEUTRAL, 10)
			state = Fighter.step(state, input({ down = true }), NOVICE, STAGE)
			state = run(state, NEUTRAL, 2)
			state = Fighter.step(state, UP_SPECIAL, NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SpecialUp, "spécial haut rendu par le rebord")
		end)

		T.it("enchaîne ses coups multiples sur une cible au sol devant lui", function()
			local attacker = standing(0, 1)
			local target = standing(1.5, -1)
			local percent = 0
			local groups = {}
			for _ = 1, 60 do
				attacker = Fighter.step(attacker, if attacker.moveSeq == 0 then UP_SPECIAL else NEUTRAL, NOVICE, STAGE)
				target = Fighter.step(target, NEUTRAL, NOVICE, STAGE)
				local body = target.body
				for _, strike in
					Fighter.detectHits(
						attacker,
						NOVICE,
						{ { id = "cible", x = body.x, y = body.y, hurtbox = NOVICE.hurtbox } }
					)
				do
					percent = Knockback.percentAfter(percent, strike.hit)
					local launch = Knockback.launch(strike.hit, percent, STATS.weight, 1, 1, TUNING)
					attacker = Fighter.registerHit(attacker, strike.id, launch.hitlag, strike.group)
					target = Fighter.applyHit(target, launch)
					table.insert(groups, strike.group)
				end
			end
			T.expectEqual(table.concat(groups, ","), "1,2,3,4", "les quatre coups, chacun une fois")
			T.expectEqual(percent, 11)
		end)
	end)

	T.describe("Spéciaux : objet lancé", function()
		local DEF = MOVES[Slots.SpecialNeutral].projectile

		T.it("part au tick prévu, devant le lanceur, et une seule fois", function()
			local state = standing(0, -1)
			local launches = 0
			local previous = state
			for tick = 1, Moves.duration(MOVES[Slots.SpecialNeutral]) + 5 do
				state = Fighter.step(state, input({ special = tick == 1 }), NOVICE, STAGE)
				local def = Fighter.projectileLaunch(previous, state, NOVICE)
				if def then
					launches += 1
					T.expectEqual(state.moveTick, DEF.spawnTick)
					local p = Projectile.spawn(def, state.body.x, state.body.y, state.body.facing)
					T.expect(p.x < state.body.x and p.vx < 0, "devant lui, vers -X")
				end
				previous = state
			end
			T.expectEqual(launches, 1)
		end)

		T.it("vole en cloche, lentement, et disparaît en touchant le sol", function()
			local p = Projectile.spawn(DEF, 0, 0, 1)
			local apex, rising = p.y, false
			while not p.ended do
				local before = p.y
				p = Projectile.step(p, STAGE)
				rising = rising or p.y > before
				apex = math.max(apex, p.y)
			end
			T.expect(rising and apex > DEF.y + 1.5, "en cloche")
			T.expect(apex - DEF.halfHeight < NOVICE.hurtbox.height, "le sommet reste à hauteur d'un adversaire debout")
			T.expectEqual(p.ended, Projectile.Ends.Ground)
			T.expectNear(p.y - DEF.halfHeight, SOL.top, 1e-6, "posé sur le sol")
			T.expect(p.x > 8 and p.x < 20, string.format("portée moyenne : %.1f studs", p.x))
			T.expect(math.abs(DEF.vx) < STATS.runSpeed, "plus lent que la course")
		end)

		T.it("touche une cible sur son trajet, que le serveur retrouve en rejouant le trajet", function()
			local p = Projectile.spawn(DEF, 0, 0, 1)
			local rect = Hitboxes.hurtRect(6, 0, NOVICE.hurtbox)
			local hitAge = nil
			while not p.ended do
				p = Projectile.step(p, STAGE)
				if Projectile.touches(p, rect) then
					hitAge = p.age
					break
				end
			end
			T.expect(hitAge ~= nil, "la brique atteint une cible à 6 studs")
			local tolerance = CombatConfig.WINDOW_TOLERANCE_TICKS
			local margin = CombatConfig.RANGE_TOLERANCE
			T.expect(
				Projectile.reaches(DEF, 0, 0, 1, STAGE, hitAge - tolerance, hitAge + tolerance, rect, margin),
				"trajet rejoué : plausible"
			)
			local far = Hitboxes.hurtRect(-30, 0, NOVICE.hurtbox)
			T.expect(not Projectile.reaches(DEF, 0, 0, 1, STAGE, 0, 200, far, margin), "cible derrière : refusé")
			T.expect(
				not Projectile.reaches(DEF, 0, 0, 1, STAGE, hitAge + 60, hitAge + 80, rect, 0),
				"trop tard : l'objet est tombé"
			)
		end)

		T.it("n'arrête pas le lanceur en l'air : le spécial neutre dérive et continue au sol", function()
			local state = Fighter.step(floating(0, 3), input({ special = true }), NOVICE, STAGE)
			state = runUntil(state, NEUTRAL, function(s)
				return s.body.grounded
			end)
			T.expectEqual(state.moveId, Slots.SpecialNeutral, "toujours en train de lancer, posé")
			T.expectEqual(state.landingLag, 0)
		end)
	end)

	T.describe("Spéciaux : contre", function()
		local DOWN = MOVES[Slots.SpecialDown]
		local COUNTER = DOWN.counter

		T.it("contre pendant sa fenêtre seulement, réglée par le préréglage", function()
			local state = Fighter.step(standing(0), input({ special = true, down = true }), NOVICE, STAGE)
			local from, to = Special.counterWindow(DOWN, TUNING.special)
			T.expectEqual(from, DOWN.startup + 1)
			T.expectEqual(to, DOWN.startup + DOWN.active)
			local countering = {}
			while state.moveId do
				if Fighter.isCountering(state, NOVICE) then
					table.insert(countering, state.moveTick)
				end
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			T.expectEqual(countering[1], from)
			T.expectEqual(countering[#countering], to)
			T.expectEqual(#countering, DOWN.active)

			local strict = CombatPresets.tuning({ counterWindow = "C" })
			local generous = CombatPresets.tuning({ counterWindow = "B" })
			local _, strictTo = Special.counterWindow(DOWN, strict.special)
			local _, generousTo = Special.counterWindow(DOWN, generous.special)
			T.expect(strictTo < to and generousTo > to, "fenêtre plus courte (C), plus longue (B)")
			T.expect(generousTo <= Moves.duration(DOWN), "bornée par la durée du coup")
		end)

		T.it("riposte plus fort que le coup reçu, tourné vers l'attaquant, intangible le temps de frapper", function()
			T.expectEqual(Special.riposteHit(COUNTER, 3).damage, COUNTER.minDamage, "plancher")
			T.expectNear(Special.riposteHit(COUNTER, 13).damage, 13 * COUNTER.multiplier)
			T.expect(Special.riposteHit(COUNTER, 17).damage > 17, "plus fort que le coup reçu")

			local state = Fighter.step(standing(0, 1), input({ special = true, down = true }), NOVICE, STAGE)
			state = run(state, NEUTRAL, DOWN.startup + 2)
			T.expect(Fighter.isCountering(state, NOVICE), "dans la fenêtre")
			state = Fighter.applyCounter(state, NOVICE, -1)
			T.expectEqual(state.name, States.Riposte)
			T.expectEqual(state.body.facing, -1, "tourné vers l'attaquant")
			T.expectEqual(state.moveId, nil)
			local intangible = 0
			for _ = 1, Special.riposteDuration(COUNTER) do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				if Fighter.isIntangible(state, NOVICE) then
					intangible += 1
				end
			end
			T.expectEqual(intangible, COUNTER.startup + COUNTER.active)
			T.expectEqual(state.riposteSlot, nil, "riposte finie")
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			T.expectEqual(state.name, States.Idle)

			-- Hors contre, l'annonce du serveur ne fait rien
			local idle = standing(0)
			T.expectEqual(Fighter.applyCounter(idle, NOVICE, -1), idle)
		end)
	end)

	T.describe("Spéciaux : données", function()
		T.it("garde des préréglages qui partent du réglage en place et ne touchent que les spéciaux", function()
			for _, id in { "upHeight", "counterWindow" } do
				local group = CombatPresets.group(id)
				T.expect(group ~= nil, id .. " déclaré")
				for _, preset in group.presets do
					for key in preset.overrides do
						T.expectEqual(key, "special", id .. "." .. preset.id)
					end
				end
			end
			-- Deux groupes sur la même table : chacun garde son champ
			local both = CombatPresets.tuning({ upHeight = "C", counterWindow = "B" })
			T.expect(both.special.upRiseScale > 1 and both.special.counterWindowScale > 1, "les deux appliqués")
			T.expectEqual(CombatConfig.TUNING.special.upRiseScale, 1, "réglage en place intact")
		end)
	end)
end
