-- Vérifie les attaques spéciales (issue #29, révision du kit) avec le premier personnage, sur le stage de test : choix
-- du spécial, gravity coil (saut très haut, frappe légère, redescente flottante en chute impuissante, recharge au sol,
-- au rebord ou sur un coup reçu), fusée (vol droit, explosion au contact, contre le stage ou en bout de portée), bombe
-- (posée ou lâchée, minuterie, une seule à la fois), explosion de zone (cibles, lanceur touché ou non, côté de
-- l'éjection), trajet rejoué par le serveur, et les préréglages de comparaison.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local CombatPresets = loader:require("src/shared/CombatPresets")
	local Explosion = loader:require("src/shared/Combat/Explosion")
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
	local LOW = STAGE.platforms[2].rect
	local States = Fighter.States
	local Slots = Moves.Slots
	local TUNING = CombatConfig.TUNING
	local ROCKET = MOVES[Slots.SpecialNeutral].projectile
	local BOMB = MOVES[Slots.SpecialDown].projectile
	local COIL = MOVES[Slots.SpecialUp]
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
	local DOWN_SPECIAL = input({ down = true, special = true })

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
	local function runUntil(state, held, condition: (any) -> boolean, limit: number?, tuning: any?)
		local max = limit or 600
		for index = 1, max do
			state = Fighter.step(state, held, NOVICE, STAGE, tuning)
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
	local function untilHelpless(state, tuning: any?)
		state = Fighter.step(state, UP_SPECIAL, NOVICE, STAGE, tuning)
		return runUntil(state, NEUTRAL, function(s)
			return s.name == States.Helpless
		end, nil, tuning)
	end

	-- Cette méthode permet de mesurer la hauteur gagnée au sommet du spécial haut, parti au repos haut en l'air.
	local function coilHeight(tuning: any?): number
		local start = floating(0, 60)
		local state = Fighter.step(start, UP_SPECIAL, NOVICE, STAGE, tuning)
		local apex = state.body.y
		for _ = 1, 120 do
			state = Fighter.step(state, NEUTRAL, NOVICE, STAGE, tuning)
			apex = math.max(apex, state.body.y)
		end
		return apex - start.body.y
	end

	-- Cette méthode permet de faire voler un objet jusqu'à sa fin lorsqu'un test regarde où et comment il finit.
	local function fly(p)
		while not p.ended do
			p = Projectile.step(p, STAGE)
		end
		return p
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
			T.expectEqual(downFacing, 1, "la bombe garde le regard")

			local ground = Fighter.step(standing(0), input({ special = true }), NOVICE, STAGE)
			T.expectEqual(ground.moveId, Slots.SpecialNeutral)
			local air = Fighter.step(floating(0, 60), DOWN_SPECIAL, NOVICE, STAGE)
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

	T.describe("Spéciaux : gravity coil", function()
		T.it("saute très haut, avec un contrôle horizontal léger pendant le saut", function()
			local gained = coilHeight()
			T.expect(gained > AIR_JUMP_HEIGHT * 1.5, string.format("bien plus haut qu'un saut en l'air : %.2f", gained))
			T.expect(gained < AIR_JUMP_HEIGHT * 2.5, string.format("sans sortir du cadre : %.2f", gained))

			-- Direction tenue pendant le saut imposé : il dérive, mais bien moins qu'en l'air (19 studs/s)
			local start = floating(0, 60)
			local last = COIL.motion[#COIL.motion].to
			local drifting = Fighter.step(start, input({ up = true, special = true, moveX = 1 }), NOVICE, STAGE)
			drifting = run(drifting, input({ moveX = 1 }), last - 1)
			local moved = drifting.body.x - start.body.x
			T.expect(moved > 0.5 and moved < 3, string.format("contrôle léger : %.2f studs", moved))
		end)

		T.it("saute plus ou moins haut selon le préréglage de hauteur", function()
			local heights = {}
			for _, letter in { "B", "A", "C" } do
				table.insert(heights, coilHeight(CombatPresets.tuning({ coilHeight = letter })))
			end
			T.expect(heights[1] < heights[2] and heights[2] < heights[3], "B < A < C")
			T.expect(heights[1] > AIR_JUMP_HEIGHT * 1.3, "même B monte nettement plus haut qu'un saut en l'air")
		end)

		T.it("frappe une fois, légèrement, au départ", function()
			local attacker = standing(0, 1)
			local target = standing(1.2, -1)
			local strikes = {}
			for _ = 1, Moves.duration(COIL) do
				attacker = Fighter.step(attacker, if attacker.moveSeq == 0 then UP_SPECIAL else NEUTRAL, NOVICE, STAGE)
				local body = target.body
				for _, strike in
					Fighter.detectHits(
						attacker,
						NOVICE,
						{ { id = "cible", x = body.x, y = body.y, hurtbox = NOVICE.hurtbox } }
					)
				do
					table.insert(strikes, attacker.moveTick)
					attacker = Fighter.registerHit(attacker, strike.id, 0, strike.group)
					T.expect(strike.hit.damage <= 8, "frappe légère")
				end
			end
			T.expectEqual(#strikes, 1, "une seule frappe")
			T.expect(strikes[1] <= COIL.startup + COIL.active, "au départ du saut")
			local launch = Knockback.launch(COIL.hit, Knockback.percentAfter(0, COIL.hit), STATS.weight, 1, 1, TUNING)
			T.expect(launch.vy > math.abs(launch.vx), "la cible part vers le haut")
		end)

		T.it("redescend en flottant, plus ou moins selon le préréglage de flottement", function()
			-- Chute impuissante : la vitesse de chute plafonne bien en dessous de celle d'une chute normale
			local state = untilHelpless(floating(0, 80))
			local slowest = 0
			for _ = 1, 90 do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
				slowest = math.min(slowest, state.body.vy)
			end
			T.expectEqual(state.name, States.Helpless)
			T.expectNear(slowest, -COIL.float.maxFallSpeed, 1e-6, "chute plafonnée par la redescente")
			T.expect(COIL.float.maxFallSpeed < STATS.maxFallSpeed / 2, "bien plus lente qu'une chute normale")

			-- Préréglages : C plane plus longtemps que A, A plus que B
			local fallTicks = {}
			for _, letter in { "B", "A", "C" } do
				local tuning = CombatPresets.tuning({ coilFloat = letter })
				local helpless = untilHelpless(floating(0, 40), tuning)
				local _, ticks = runUntil(helpless, NEUTRAL, function(s)
					return s.body.grounded
				end, 1200, tuning)
				table.insert(fallTicks, ticks)
			end
			T.expect(fallTicks[1] < fallTicks[2] and fallTicks[2] < fallTicks[3], "B < A < C")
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
			local state = untilHelpless(floating(0, 10))
			state = runUntil(state, NEUTRAL, function(s)
				return s.body.grounded
			end)
			T.expectEqual(state.name, States.AttackLand)
			T.expect(not state.helpless, "plus impuissant au sol")
			T.expectEqual(state.helplessSlot, nil)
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
			-- Juste à droite du bord droit, sous le sol : le coil remonte au-dessus du rebord, il s'y accroche en
			-- redescendant
			local state = floating(SOL.right + 1.5, SOL.top - 18, -1)
			state = Fighter.step(state, UP_SPECIAL, NOVICE, STAGE)
			state = runUntil(state, NEUTRAL, function(s)
				return s.name == States.LedgeHang
			end, 400)
			T.expect(not state.helpless, "plus impuissant au rebord")
			T.expectEqual(state.moveId, nil)
			-- Lâché, il peut relancer le spécial haut
			state = run(state, NEUTRAL, 10)
			state = Fighter.step(state, input({ down = true }), NOVICE, STAGE)
			state = run(state, NEUTRAL, 2)
			state = Fighter.step(state, UP_SPECIAL, NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SpecialUp, "spécial haut rendu par le rebord")
		end)
	end)

	T.describe("Spéciaux : fusée", function()
		T.it("part au tick prévu, devant le tireur, et une seule fois", function()
			local state = standing(0, -1)
			local launches = 0
			local previous = state
			for tick = 1, Moves.duration(MOVES[Slots.SpecialNeutral]) + 5 do
				state = Fighter.step(state, input({ special = tick == 1 }), NOVICE, STAGE)
				local slot, def = Fighter.projectileLaunch(previous, state, NOVICE)
				if def then
					launches += 1
					T.expectEqual(slot, Slots.SpecialNeutral)
					T.expectEqual(state.moveTick, ROCKET.spawnTick)
					local p = Projectile.spawn(def, state.body.x, state.body.y, state.body.facing)
					T.expect(p.x < state.body.x and p.vx < 0, "devant lui, vers -X")
				end
				previous = state
			end
			T.expectEqual(launches, 1)
		end)

		T.it("file droit, lentement, et explose en bout de portée", function()
			local p = fly(Projectile.spawn(ROCKET, 0, 0, 1))
			T.expectEqual(p.ended, Projectile.Ends.Lifetime)
			T.expect(Projectile.explodes(p), "explose")
			T.expectNear(p.y, ROCKET.y, 1e-6, "en ligne droite")
			T.expect(p.x > 25 and p.x < 40, string.format("portée : %.1f studs", p.x))
			T.expect(ROCKET.vx < STATS.runSpeed, "plus lente que la course")
			T.expect(
				ROCKET.y - ROCKET.halfHeight < NOVICE.hurtbox.height and ROCKET.y > 1,
				"à hauteur d'un adversaire debout"
			)
		end)

		T.it("explose au contact d'un combattant ou du stage", function()
			-- Un combattant devant : elle finit sur lui
			local p = Projectile.spawn(ROCKET, 0, 0, 1)
			local rect = Hitboxes.hurtRect(10, 0, NOVICE.hurtbox)
			while not p.ended and not Projectile.touches(p, rect) do
				p = Projectile.step(p, STAGE)
			end
			T.expect(p.ended == nil, "touché avant la fin")
			T.expect(p.x > 7 and p.x < 10, "au contact")
			p = Projectile.finish(p, Projectile.Ends.Hit)
			T.expect(Projectile.explodes(p), "explose sur lui")
			-- Tirée sous le sol vers le bloc : elle finit contre son côté
			local wall = fly(Projectile.spawn(ROCKET, SOL.left - 8, SOL.top - 6, 1))
			T.expectEqual(wall.ended, Projectile.Ends.Wall)
			T.expect(Projectile.explodes(wall), "explose contre le stage")
			T.expect(wall.x < SOL.left + 1, "contre le côté du bloc")
			-- Hors des limites : pas d'explosion
			local gone = Projectile.finish(p, Projectile.Ends.BlastZone)
			T.expect(not Projectile.explodes(gone), "rien hors des limites")
		end)

		T.it("va plus ou moins vite selon le préréglage, à portée égale", function()
			local ranges, speeds = {}, {}
			for _, letter in { "B", "A", "C" } do
				local tuning = CombatPresets.tuning({ rocketSpeed = letter })
				local def = Special.projectileDef(Slots.SpecialNeutral, ROCKET, tuning.special)
				table.insert(speeds, def.vx)
				table.insert(ranges, fly(Projectile.spawn(def, 0, 0, 1)).x)
			end
			T.expect(speeds[1] < speeds[2] and speeds[2] < speeds[3], "B < A < C")
			T.expect(math.abs(ranges[1] - ranges[2]) < 1 and math.abs(ranges[3] - ranges[2]) < 1, "même portée")
			T.expectEqual(
				Special.projectileDef(Slots.SpecialDown, BOMB, CombatPresets.tuning({ rocketSpeed = "C" }).special),
				BOMB,
				"la bombe n'est pas touchée"
			)
		end)
	end)

	T.describe("Spéciaux : bombe", function()
		T.it("se pose au sol et explose au bout de sa minuterie", function()
			local p = Projectile.spawn(BOMB, 0, 0, 1)
			local restingAt = nil
			while not p.ended do
				p = Projectile.step(p, STAGE)
				if p.resting and not restingAt then
					restingAt = p.age
				end
				if not p.ended then
					T.expect(p.age < BOMB.lifetime, "ne finit pas avant la minuterie")
				end
			end
			T.expect(restingAt ~= nil and restingAt <= 2, "posée tout de suite")
			T.expectEqual(p.ended, Projectile.Ends.Lifetime)
			T.expectEqual(p.age, BOMB.lifetime)
			T.expectNear(p.y - BOMB.halfHeight, SOL.top, 1e-6, "sur le sol")
			T.expectNear(p.x, BOMB.x, 1e-6, "pas bougé")
			T.expect(Projectile.explodes(p), "explose")
			local seconds = BOMB.lifetime * 1 / 60
			T.expect(seconds >= 1.8 and seconds <= 2.2, string.format("environ 2 s : %.2f s", seconds))
		end)

		T.it("lâchée en l'air, tombe et se pose (plateforme traversable comprise)", function()
			local p = Projectile.spawn(BOMB, -20, LOW.top + 8, 1)
			while not p.resting and not p.ended do
				p = Projectile.step(p, STAGE)
			end
			T.expect(p.resting, "posée")
			T.expectNear(p.y - BOMB.halfHeight, LOW.top, 1e-6, "sur la plateforme basse")
			T.expect(p.age < 40, "tombée vite")
			-- Pas de contact : un combattant sur son chemin ne la déclenche pas
			T.expect(not Projectile.touches(p, Hitboxes.hurtRect(p.x, LOW.top, NOVICE.hurtbox)), "pas de contact")
		end)

		T.it("une seule à la fois : le spécial bas ne repart qu'après l'explosion", function()
			local state = standing(0)
			state = Fighter.step(state, DOWN_SPECIAL, NOVICE, STAGE)
			state = run(state, NEUTRAL, Moves.duration(MOVES[Slots.SpecialDown]) + 2)
			T.expect(not Fighter.canSpecial(state, NOVICE, Slots.SpecialDown), "bombe en jeu")
			T.expect(Fighter.canSpecial(state, NOVICE, Slots.SpecialNeutral), "la fusée reste disponible")
			state = Fighter.step(state, DOWN_SPECIAL, NOVICE, STAGE)
			T.expectEqual(state.moveId, nil, "pas de deuxième bombe")
			-- Au bout de la minuterie (comptée depuis le départ de la bombe), il peut en poser une autre
			state = runUntil(state, NEUTRAL, function(s)
				return Fighter.canSpecial(s, NOVICE, Slots.SpecialDown)
			end, BOMB.lifetime)
			state = run(state, NEUTRAL, CombatConfig.SPECIAL_BUFFER_TICKS + 1)
			state = Fighter.step(state, DOWN_SPECIAL, NOVICE, STAGE)
			T.expectEqual(state.moveId, Slots.SpecialDown, "nouvelle bombe")
			-- Sortie des limites avant sa minuterie : le client la déclare finie, le spécial revient aussitôt
			state = run(state, NEUTRAL, Moves.duration(MOVES[Slots.SpecialDown]) + 2)
			T.expect(not Fighter.canSpecial(state, NOVICE, Slots.SpecialDown))
			state = Fighter.objectGone(state, Slots.SpecialDown)
			T.expect(Fighter.canSpecial(state, NOVICE, Slots.SpecialDown), "rendue")
		end)

		T.it("la minuterie ne compte pas tant que la bombe n'est pas partie", function()
			local state = Fighter.step(standing(0), DOWN_SPECIAL, NOVICE, STAGE)
			state = run(state, NEUTRAL, BOMB.spawnTick - 2)
			T.expect(Fighter.canSpecial(state, NOVICE, Slots.SpecialDown), "pas encore partie")
			-- Touché avant le départ : la bombe ne part pas, le spécial reste disponible
			state = Fighter.applyHit(state, { vx = 0, vy = 0, hitstun = 1, hitlag = 0 })
			state = run(state, NEUTRAL, 5)
			T.expect(Fighter.canSpecial(state, NOVICE, Slots.SpecialDown), "rien n'est parti")
		end)
	end)

	T.describe("Spéciaux : explosion de zone", function()
		T.it("touche les boîtes qui recoupent son cercle", function()
			local rect = Hitboxes.hurtRect(5, 0, NOVICE.hurtbox)
			local gap = rect.left
			T.expect(Explosion.touches(0, 1, gap + 0.1, rect), "bord de la boîte dans le rayon")
			T.expect(not Explosion.touches(0, 1, gap - 0.1, rect), "juste hors de portée")
			T.expect(Explosion.touches(0, 1, gap - 0.1, rect, 0.2), "rattrapé par la marge")
			-- Au-dessus de la tête : distance au coin
			local above = Hitboxes.hurtRect(0, 0, NOVICE.hurtbox)
			T.expect(Explosion.touches(0, NOVICE.hurtbox.height + 3, 3.1, above))
			T.expect(not Explosion.touches(0, NOVICE.hurtbox.height + 3, 2.9, above))
		end)

		T.it("touche son lanceur seulement si elle le doit (bombe oui, fusée non)", function()
			local candidates = {
				{ id = "lanceur", rect = Hitboxes.hurtRect(0, 0, NOVICE.hurtbox) },
				{ id = "proche", rect = Hitboxes.hurtRect(3, 0, NOVICE.hurtbox) },
				{ id = "loin", rect = Hitboxes.hurtRect(20, 0, NOVICE.hurtbox) },
			}
			local bomb = Explosion.targets(BOMB.explosion, 1.4, 0.8, candidates, "lanceur")
			T.expectEqual(table.concat(bomb, ","), "lanceur,proche", "la bombe touche aussi celui qui l'a posée")
			local rocket = Explosion.targets(ROCKET.explosion, 1.4, 0.8, candidates, "lanceur")
			T.expectEqual(table.concat(rocket, ","), "proche", "la fusée épargne le tireur")
		end)

		T.it("éjecte loin du centre, vers le haut", function()
			T.expectEqual(Explosion.side(0, 3, 1), 1)
			T.expectEqual(Explosion.side(0, -3, 1), -1)
			T.expectEqual(Explosion.side(0, 0, -1), -1, "pile au centre : sens de l'objet")
			for _, def in { ROCKET, BOMB } do
				local hit = def.explosion.hit
				T.expect(hit.away == true, def.label .. " : éjection loin du centre")
				local percent = Knockback.percentAfter(0, hit)
				local left = Knockback.launch(hit, percent, STATS.weight, 1, Explosion.side(0, -3, 1), TUNING)
				T.expect(left.vx < 0 and left.vy > 0, def.label .. " : à gauche du centre, part à gauche et en l'air")
			end
		end)
	end)

	T.describe("Spéciaux : trajet rejoué par le serveur", function()
		T.it("retrouve l'objet du lanceur à l'âge annoncé, ou à sa fin", function()
			local client = Projectile.spawn(ROCKET, 0, 0, 1)
			for _ = 1, 30 do
				client = Projectile.step(client, STAGE)
			end
			local replayed = Projectile.replay(ROCKET, 0, 0, 1, STAGE, 30)
			T.expectNear(replayed.x, client.x, 1e-9)
			T.expectEqual(replayed.age, 30)
			-- Au-delà de sa fin : l'objet s'arrête là où il a fini
			local bomb = Projectile.replay(BOMB, 0, 0, 1, STAGE, BOMB.lifetime + 50)
			T.expectEqual(bomb.age, BOMB.lifetime)
			T.expectEqual(bomb.ended, Projectile.Ends.Lifetime)
		end)
	end)

	T.describe("Spéciaux : données", function()
		T.it("garde des préréglages qui partent du réglage en place et ne touchent que les spéciaux", function()
			for _, id in { "coilHeight", "coilFloat", "rocketSpeed" } do
				local group = CombatPresets.group(id)
				T.expect(group ~= nil, id .. " déclaré")
				T.expectEqual(group.default, "A")
				for _, preset in group.presets do
					for key in preset.overrides do
						T.expectEqual(key, "special", id .. "." .. preset.id)
					end
				end
			end
			-- Trois groupes sur la même table : chacun garde son champ
			local all = CombatPresets.tuning({ coilHeight = "C", coilFloat = "B", rocketSpeed = "C" })
			T.expect(all.special.upRiseScale > 1, "hauteur")
			T.expect(all.special.floatFallScale > 1, "flottement")
			T.expect(all.special.neutralSpeedScale > 1, "vitesse")
			T.expectEqual(CombatConfig.TUNING.special.upRiseScale, 1, "réglage en place intact")
		end)

		T.it("valide le kit : chaque objet a son explosion, le coil sa redescente", function()
			T.expectEqual(#Moves.validate(MOVES), 0)
			T.expect(COIL.float ~= nil and COIL.helpless, "redescente flottante en chute impuissante")
			T.expect(ROCKET.contact and not ROCKET.rests, "fusée : contact")
			T.expect(BOMB.rests and BOMB.single and not BOMB.contact, "bombe : posée, une seule, sans contact")
			local broken = table.clone(MOVES)
			broken[Slots.SpecialDown] = table.clone(MOVES[Slots.SpecialDown])
			local def = table.clone(BOMB)
			def.explosion = nil
			broken[Slots.SpecialDown].projectile = def
			T.expect(#Moves.validate(broken) > 0, "objet sans explosion refusé")
		end)
	end)
end
