-- Vérifie l'accroche au rebord (Shared.Combat.Ledge, Shared.Combat.Fighter) avec le premier personnage, sur le
-- stage du jeu : rebords d'un stage, détection de l'accroche (et ce qui l'empêche), chacune des façons de quitter
-- le rebord (remontée, saut, lâcher, attaque, roulade, lâcher forcé), intangibilité dégressive, rebord tenu qui ne
-- s'attrape pas (règle de Melee/Brawl), et ce que le serveur contrôle.
return function(T, Loader)
	local loader = Loader.new()
	local blow = loader:require("tests/lib/Blow")(loader)
	local Characters = loader:require("src/shared/Characters")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local CombatPresets = loader:require("src/shared/CombatPresets")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Ledge = loader:require("src/shared/Combat/Ledge")
	local LedgeConfig = loader:require("src/shared/LedgeConfig")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local STATS = NOVICE.movement
	local STAGE = Stages.Main
	local States = Fighter.States
	local LEDGE = CombatConfig.TUNING.ledge
	-- Bord droit du sol du stage ; on y pend à droite, tourné vers -X
	local SOL = STAGE.platforms[1].rect
	local RIGHT_LEDGE = Ledge.get(STAGE, 1, 1)
	local HANG_X, HANG_Y = Ledge.hangPosition(RIGHT_LEDGE, STATS)

	-- Cette méthode permet de composer les entrées d'un tick lorsqu'un test décrit un scénario : tout est relâché
	-- sauf ce que `held` précise.
	local function input(held: { [string]: any }?)
		local result =
			{ moveX = 0, run = false, jump = false, down = false, up = false, attack = false, shield = false }
		for key, value in held or {} do
			result[key] = value
		end
		return result
	end

	local NEUTRAL = input()
	local TOWARD_STAGE = input({ moveX = -1 })
	local AWAY = input({ moveX = 1 })
	local JUMP = input({ jump = true })
	local ATTACK = input({ attack = true })
	local SHIELD = input({ shield = true })
	local DOWN = input({ down = true })

	-- Cette méthode permet d'avancer un combattant de plusieurs ticks avec les mêmes entrées lorsqu'un test rejoue
	-- un scénario ; `onTick` reçoit l'état après chaque tick.
	local function run(state, held, ticks: number, onTick: ((any, number) -> ())?)
		for index = 1, ticks do
			state = Fighter.step(state, held, NOVICE, STAGE)
			if onTick then
				onTick(state, index)
			end
		end
		return state
	end

	-- Cette méthode permet d'avancer un combattant jusqu'à ce qu'une condition soit vraie lorsqu'un test attend un
	-- événement ; retourne l'état et le nombre de ticks, et échoue après `limit` ticks.
	local function runUntil(state, held, condition: (any) -> boolean, limit: number?)
		local max = limit or 900
		for index = 1, max do
			state = Fighter.step(state, held, NOVICE, STAGE)
			if condition(state) then
				return state, index
			end
		end
		error("condition jamais atteinte en " .. max .. " ticks", 2)
	end

	-- Cette méthode permet de savoir si un combattant vient de s'accrocher lorsqu'un test attend l'accroche.
	local function hanging(state): boolean
		return state.name == States.LedgeHang
	end

	-- Cette méthode permet d'accrocher un combattant au bord droit du sol lorsqu'un test part d'un combattant
	-- accroché : il tombe à 1,5 stud du bord, sans rien tenir ; retourne l'état au tick de l'accroche.
	local function hangingRight()
		local state = Fighter.newState(HANG_X + 1, 3, -1, NOVICE, STAGE)
		return (runUntil(state, NEUTRAL, hanging, 120))
	end

	-- Cette méthode permet de faire passer à un combattant accroché le temps de s'accrocher, sans rien tenir,
	-- lorsqu'un test veut une action possible au tick suivant.
	local function ready(state)
		return run(state, NEUTRAL, LedgeConfig.CATCH_TICKS)
	end

	-- Cette méthode permet de vérifier qu'un combattant ne s'accroche pas pendant `ticks` ticks lorsqu'un test
	-- décrit ce qui empêche l'accroche ; retourne l'état final.
	local function neverHangs(state, held, ticks: number, message: string)
		return run(state, held, ticks, function(after)
			T.expect(after.name ~= States.LedgeHang, message)
		end)
	end

	T.describe("Ledge : rebords du stage", function()
		T.it("donne les deux coins du dessus du sol, et rien aux plateformes traversables", function()
			local ledges = Ledge.list(STAGE)
			T.expectEqual(#ledges, 2)
			for _, ledge in ledges do
				T.expectEqual(ledge.platform, 1, "seul le sol plein a des rebords")
				T.expectEqual(ledge.y, SOL.top)
				T.expectEqual(ledge.x, if ledge.side < 0 then SOL.left else SOL.right)
			end
		end)

		T.it("ignore un coin qu'un autre bloc plein recouvre", function()
			local stage = table.clone(STAGE)
			stage.platforms = {
				{ name = "A", rect = { left = -20, right = 0, bottom = -10, top = 0 }, passThrough = false },
				{ name = "B", rect = { left = 0, right = 20, bottom = -10, top = 5 }, passThrough = false },
			}
			local keys = {}
			for _, ledge in Ledge.list(stage) do
				keys[Ledge.key(ledge)] = true
			end
			T.expect(keys["1:-1"], "bord gauche de A dégagé")
			T.expect(not keys["1:1"], "bord droit de A collé contre B")
			T.expect(keys["2:-1"], "bord gauche de B : il dépasse au-dessus de A")
			T.expect(keys["2:1"], "bord droit de B dégagé")
		end)

		T.it("place le corps accroché contre le bloc, la tête au-dessus du rebord", function()
			T.expectNear(HANG_X, SOL.right + STATS.bodyHalfWidth)
			T.expectNear(HANG_Y + STATS.bodyHeight, SOL.top + LedgeConfig.HANG_HEAD_ABOVE)
		end)
	end)

	T.describe("Ledge : détection de l'accroche", function()
		T.it("s'accroche seul en tombant près du bord d'un bloc plein, tourné vers le stage", function()
			local state = hangingRight()
			T.expectEqual(state.ledgePlatform, 1)
			T.expectEqual(state.ledgeSide, 1)
			T.expectNear(state.body.x, HANG_X)
			T.expectNear(state.body.y, HANG_Y)
			T.expectEqual(state.body.facing, -1)
			T.expectEqual(state.body.vx, 0)
			T.expectEqual(state.body.vy, 0)
			-- Accroché, il reste là
			local later = run(state, NEUTRAL, 30)
			T.expectEqual(later.name, States.LedgeHang)
			T.expectNear(later.body.x, HANG_X)
			T.expectNear(later.body.y, HANG_Y)
		end)

		T.it("s'accroche de chaque côté, et après être tombé du bord à pied", function()
			local left = Ledge.get(STAGE, 1, -1)
			local leftX = Ledge.hangPosition(left, STATS)
			local state = runUntil(Fighter.newState(leftX - 1, 2, 1, NOVICE, STAGE), NEUTRAL, hanging, 120)
			T.expectEqual(state.ledgeSide, -1)
			T.expectEqual(state.body.facing, 1)

			local walking = run(Fighter.newState(SOL.right - 2, 0, 1, NOVICE, STAGE), NEUTRAL, 1)
			-- Juste assez poussé pour tomber du bord : plus doucement il s'y arrête, l'élan l'emporte alors, il revient
			walking = runUntil(walking, input({ moveX = 0.75 }), function(s)
				return not s.body.grounded
			end)
			local caught = runUntil(walking, input({ moveX = -1 }), hanging, 60)
			T.expectEqual(caught.ledgeSide, 1)
		end)

		T.it("rend le saut en l'air et l'esquive aérienne à l'accroche", function()
			local state = Fighter.newState(HANG_X + 1, 3, -1, NOVICE, STAGE)
			local body = table.clone(state.body)
			body.airJumpsLeft = 0
			state.body = body
			state.airDodgeUsed = true
			state = runUntil(state, NEUTRAL, hanging, 120)
			T.expectEqual(state.body.airJumpsLeft, STATS.airJumps)
			T.expectEqual(state.airDodgeUsed, false)
		end)

		T.it("ne s'accroche pas en montant, bas tenu, trop loin, ni au bord d'une plateforme traversable", function()
			-- En montée le long du bord : rien tant qu'il monte
			local rising = Fighter.newState(HANG_X + 1, -12, -1, NOVICE, STAGE)
			local body = table.clone(rising.body)
			body.vy = 40
			rising.body = body
			run(rising, NEUTRAL, 30, function(after)
				if after.body.vy > 0 then
					T.expect(after.name ~= States.LedgeHang, "accroché en montant")
				end
			end)

			neverHangs(Fighter.newState(HANG_X + 1, 3, -1, NOVICE, STAGE), DOWN, 60, "accroché bas tenu")
			local far = HANG_X + LEDGE.reachOut + 1
			neverHangs(Fighter.newState(far, 3, -1, NOVICE, STAGE), NEUTRAL, 60, "accroché trop loin")

			local high = STAGE.platforms[3].rect
			local beside = Fighter.newState(high.right + 1, high.top + 3, -1, NOVICE, STAGE)
			neverHangs(beside, NEUTRAL, 60, "accroché à une plateforme traversable")
		end)

		T.it("s'accroche pendant une esquive aérienne, qui s'arrête", function()
			local state = Fighter.newState(HANG_X + 1, 1, -1, NOVICE, STAGE)
			state = run(state, NEUTRAL, 1)
			state = Fighter.step(state, input({ shield = true }), NOVICE, STAGE)
			T.expectEqual(state.name, States.AirDodge)
			state = runUntil(state, SHIELD, hanging, 60)
			T.expectEqual(state.airDodgeTick, 0)
		end)
	end)

	T.describe("Ledge : quitter le rebord", function()
		T.it("remonte vers le stage avec la direction du stage, et finit debout sur le bloc", function()
			local state = ready(hangingRight())
			local intangibleTicks = 0
			state = run(state, TOWARD_STAGE, LEDGE.climbTicks, function(after)
				if Fighter.isIntangible(after, NOVICE) then
					intangibleTicks += 1
				end
				T.expect(after.name == States.LedgeClimb, "remontée : " .. after.name)
			end)
			T.expectEqual(intangibleTicks, LEDGE.climbIntangible)
			T.expect(state.body.grounded, "posé sur le sol")
			T.expectEqual(state.body.platform, 1)
			T.expectNear(state.body.x, SOL.right - LedgeConfig.STAND_INSET)
			T.expectEqual(state.ledgePlatform, nil)
			state = run(state, NEUTRAL, 1)
			T.expectEqual(state.name, States.Idle)
		end)

		T.it("remonte aussi avec haut sans saut (stick), mais pas pendant le temps de s'accrocher", function()
			local state = hangingRight()
			state = run(state, input({ up = true }), LedgeConfig.CATCH_TICKS)
			T.expectEqual(state.name, States.LedgeHang, "rien pendant le temps de s'accrocher")
			state = run(state, input({ up = true }), 1)
			T.expectEqual(state.name, States.LedgeClimb)
		end)

		T.it("saute depuis le rebord : saut haut au-dessus du stage, saut en l'air gardé", function()
			local state = ready(hangingRight())
			state = run(state, JUMP, LedgeConfig.JUMP_TICKS, function(after)
				T.expectEqual(after.name, States.LedgeJump)
				T.expect(Fighter.isIntangible(after, NOVICE), "intangible en se hissant")
			end)
			T.expectEqual(state.ledgePlatform, nil)
			T.expectNear(state.body.y, SOL.top)
			T.expectEqual(state.body.vy, STATS.jumpSpeed)
			local top = state.body.y
			state = run(state, JUMP, 60, function(after)
				top = math.max(top, after.body.y)
			end)
			T.expect(top > SOL.top + 12, string.format("sommet à %.2f studs au-dessus du stage", top - SOL.top))
			T.expectEqual(state.body.airJumpsLeft, STATS.airJumps)
		end)

		T.it("lâche avec bas ou la direction opposée au stage, sans se raccrocher aussitôt", function()
			for _, held in { DOWN, AWAY } do
				local state = ready(hangingRight())
				state = run(state, held, 1)
				T.expectEqual(state.ledgePlatform, nil)
				T.expectEqual(state.name, States.Fall)
				T.expectEqual(state.body.airJumpsLeft, STATS.airJumps, "saut en l'air gardé")
				neverHangs(state, NEUTRAL, 90, "raccroché aussitôt après avoir lâché")
			end
		end)

		T.it(
			"lance l'attaque de remontée avec attaque : remontée intangible, puis le coup du kit qui touche",
			function()
				local state = ready(hangingRight())
				state = run(state, ATTACK, 1)
				T.expectEqual(state.name, States.LedgeClimb)
				state = run(state, NEUTRAL, LEDGE.attackClimbTicks - 1)
				T.expect(state.body.grounded, "remonté")
				T.expectEqual(state.moveId, Moves.Slots.LedgeAttack)
				T.expectEqual(state.body.facing, -1, "tourné vers le stage")
				local hits = {}
				local victim =
					{ id = "cible", x = state.body.x - 2.5, y = 0, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes) }
				state = run(state, NEUTRAL, 1)
				T.expectEqual(state.name, States.Attack)
				run(state, NEUTRAL, 10, function(after)
					for _, strike in Fighter.detectHits(after, NOVICE, { victim }) do
						table.insert(hits, strike)
					end
				end)
				T.expect(#hits > 0, "l'attaque de remontée touche devant elle")
				T.expect(LEDGE.attackIntangible >= LEDGE.attackClimbTicks, "remontée de l'attaque intangible")
			end
		)

		T.it("roule sur le stage avec le bouclier, intangible, et finit debout plus loin", function()
			local state = ready(hangingRight())
			local intangibleTicks = 0
			state = run(state, SHIELD, LEDGE.rollTicks, function(after)
				T.expectEqual(after.name, States.LedgeRoll)
				if Fighter.isIntangible(after, NOVICE) then
					intangibleTicks += 1
				end
			end)
			T.expectEqual(intangibleTicks, LEDGE.rollIntangible)
			T.expect(state.body.grounded, "posé sur le sol")
			T.expectNear(state.body.x, SOL.right - LEDGE.rollDistance)
		end)

		T.it("lâche de lui-même au bout du temps maximal accroché", function()
			local state = hangingRight()
			state = run(state, NEUTRAL, LEDGE.hangMax - 1)
			T.expectEqual(state.name, States.LedgeHang)
			state = run(state, NEUTRAL, 1)
			T.expectEqual(state.ledgePlatform, nil)
			T.expectEqual(state.name, States.Fall)
		end)
	end)

	T.describe("Ledge : intangibilité et abus du rebord", function()
		T.it("donne une intangibilité de plus en plus courte à chaque accroche sans repasser par le sol", function()
			local expected = LEDGE.hangIntangible
			for grabs = 1, 6 do
				T.expectEqual(Ledge.hangIntangible(grabs, LEDGE), math.max(expected, 0), "accroche " .. grabs)
				expected -= LEDGE.hangIntangibleStep
			end

			-- Première accroche : intangible le nombre de ticks prévu, accroche comprise
			local state = hangingRight()
			local ticks = 1
			state = runUntil(state, NEUTRAL, function(s)
				ticks += 1
				return not Fighter.isIntangible(s, NOVICE)
			end)
			T.expectEqual(ticks - 1, LEDGE.hangIntangible)

			-- Saut depuis le rebord, une pichenette vers l'extérieur (droit dessus, on retombe sur le coin du bloc),
			-- puis retombée sur le même rebord : deuxième accroche, plus courte
			state = ready(hangingRight())
			state = run(state, JUMP, LedgeConfig.JUMP_TICKS)
			state = run(state, AWAY, 3)
			state = runUntil(state, NEUTRAL, hanging, 300)
			T.expectEqual(state.ledgeGrabs, 2)
			T.expectEqual(state.ledgeIntangible, LEDGE.hangIntangible - LEDGE.hangIntangibleStep)
		end)

		T.it("remet le compte à zéro au sol et quand le combattant est touché", function()
			local state = ready(hangingRight())
			state = run(state, TOWARD_STAGE, LEDGE.climbTicks + 1)
			T.expectEqual(state.ledgeGrabs, 0, "au sol")

			state = hangingRight()
			T.expectEqual(state.ledgeGrabs, 1)
			state = Fighter.applyHit(state, blow(10, 10, 5))
			T.expectEqual(state.ledgeGrabs, 0, "touché")
			T.expectEqual(state.ledgePlatform, nil, "un coup arrache du rebord")
			T.expect(not Fighter.isIntangible(state, NOVICE), "plus intangible")
		end)

		T.it("ne s'accroche pas à un rebord tenu par un autre : il passe à côté et continue de tomber", function()
			local occupant = run(hangingRight(), NEUTRAL, 10)
			T.expectEqual(Fighter.heldLedge(occupant), "1:1")
			local blocked = { [Fighter.heldLedge(occupant) :: string] = true }
			local falling = Fighter.newState(HANG_X + 1, 3, -1, NOVICE, STAGE)
			local after = neverHangs(falling, input({ blockedLedges = blocked }), 40, "accroché à un rebord tenu")
			T.expect(after.body.y < HANG_Y - LEDGE.reachBelow, "il a continué de tomber")
			-- L'autre rebord reste libre
			local left = Ledge.get(STAGE, 1, -1)
			local leftX = Ledge.hangPosition(left, STATS)
			local other = runUntil(
				Fighter.newState(leftX - 1, 2, 1, NOVICE, STAGE),
				input({ blockedLedges = blocked }),
				hanging,
				120
			)
			T.expectEqual(other.ledgeSide, -1)
		end)

		T.it("reprend le rebord dès qu'un coup en a fait lâcher l'occupant, s'il est encore à portée", function()
			local occupant = run(hangingRight(), NEUTRAL, LEDGE.hangIntangible + 5)
			T.expect(not Fighter.isIntangible(occupant, NOVICE), "occupant plus intangible")
			-- Cette méthode permet de donner les rebords que l'occupant bloque lorsque l'arrivant avance d'un tick.
			local function blockedBy(state)
				local key = Fighter.heldLedge(state)
				return if key then { [key] = true } else {}
			end
			-- L'arrivant tombe juste au-dessus de la zone d'accroche, puis y entre sans pouvoir s'accrocher
			local arriving = Fighter.newState(HANG_X + 1, HANG_Y + LEDGE.reachAbove + 0.5, -1, NOVICE, STAGE)
			arriving = runUntil(arriving, input({ blockedLedges = blockedBy(occupant) }), function(state)
				return state.body.y < HANG_Y + LEDGE.reachAbove - 0.5
			end, 60)
			T.expectEqual(arriving.ledgePlatform, nil, "bloqué tant que l'occupant pend")

			-- Un coup fait lâcher l'occupant : le rebord se libère, l'arrivant, encore à portée, s'y accroche
			occupant = Fighter.applyHit(occupant, blow(-20, 20, 20))
			T.expectEqual(Fighter.heldLedge(occupant), nil, "l'occupant a lâché")
			arriving = Fighter.step(arriving, input({ blockedLedges = blockedBy(occupant) }), NOVICE, STAGE)
			T.expectEqual(arriving.name, States.LedgeHang, "rebord repris")
			T.expectEqual(arriving.ledgeGrabs, 1)
		end)

		T.it("libère le rebord dès que l'occupant commence à le quitter", function()
			local climbing = run(ready(hangingRight()), TOWARD_STAGE, 1)
			T.expectEqual(climbing.name, States.LedgeClimb)
			T.expectEqual(Fighter.heldLedge(climbing), nil)
		end)

		T.it(
			"lâche un rebord que le serveur refuse (déjà tenu), sans intangibilité ni raccroche aussitôt",
			function()
				local state = run(hangingRight(), NEUTRAL, 3)
				T.expectEqual(Fighter.applyLedgeRefused(state, 1, -1), state, "autre rebord : rien")
				local refused = Fighter.applyLedgeRefused(state, 1, 1)
				T.expectEqual(refused.name, States.Fall)
				T.expectEqual(refused.ledgePlatform, nil)
				T.expect(not Fighter.isIntangible(refused, NOVICE), "plus intangible")
				neverHangs(refused, NEUTRAL, 60, "raccroché aussitôt")
				local climbing = run(ready(hangingRight()), TOWARD_STAGE, 1)
				T.expectEqual(Fighter.applyLedgeRefused(climbing, 1, 1), climbing, "remontée commencée : rien")
			end
		)
	end)

	T.describe("Ledge : réglages retenus", function()
		T.it("garde le préréglage A, choisi par l'utilisateur le 2026-12-07, sans préréglage en place", function()
			T.expectEqual(LEDGE, LedgeConfig.LEDGE)
			T.expectEqual(LEDGE.reachOut, 2.5)
			T.expectEqual(LEDGE.reachAbove, 2.5)
			T.expectEqual(LEDGE.reachBelow, 3.5)
			T.expectEqual(LEDGE.hangIntangible, 60)
			T.expectEqual(LEDGE.hangIntangibleStep, 20)
			T.expectEqual(LEDGE.hangMax, 300)
			T.expectEqual(LEDGE.climbTicks, 30)
			T.expectEqual(LEDGE.rollTicks, 46)
			T.expectEqual(LEDGE.attackClimbTicks, 20)
			T.expectEqual(CombatPresets.group("ledge"), nil, "groupe du rebord retiré une fois le choix fait")
		end)
	end)

	T.describe("Ledge : contrôle du serveur", function()
		T.it("accepte une accroche près du rebord annoncé, refuse un rebord inconnu ou lointain", function()
			T.expect(Ledge.checkGrab(STAGE, 1, 1, HANG_X, HANG_Y, STATS) ~= nil, "accroche plausible")
			T.expect(Ledge.checkGrab(STAGE, 1, 1, HANG_X + 3, HANG_Y - 2, STATS) ~= nil, "retard de réplication")
			local _, unknown = Ledge.checkGrab(STAGE, 2, 1, HANG_X, HANG_Y, STATS)
			T.expect(unknown ~= nil, "plateforme traversable : pas de rebord")
			local _, far = Ledge.checkGrab(STAGE, 1, 1, 0, 0, STATS)
			T.expect(far ~= nil, "trop loin")
		end)

		T.it("annonce l'accroche, la façon de quitter le rebord et le lâcher, une fois chacun", function()
			local Kinds = LedgeConfig.Kinds
			-- Cette méthode permet de relever les annonces d'un scénario lorsqu'on rejoue des ticks.
			local function events(state, steps)
				local seen = {}
				for _, step in steps do
					for _ = 1, step[2] do
						local after = Fighter.step(state, step[1], NOVICE, STAGE)
						local kind, platform, side = Fighter.ledgeEvent(state, after)
						if kind then
							table.insert(seen, string.format("%s:%d:%d", kind, platform, side))
						end
						state = after
					end
				end
				return table.concat(seen, " ")
			end
			local start = Fighter.newState(HANG_X + 1, 3, -1, NOVICE, STAGE)
			T.expectEqual(
				events(start, { { NEUTRAL, 40 }, { TOWARD_STAGE, 40 } }),
				Kinds.Hang .. ":1:1 " .. Kinds.Climb .. ":1:1"
			)
			T.expectEqual(
				events(start, { { NEUTRAL, 40 }, { DOWN, 5 } }),
				Kinds.Hang .. ":1:1 " .. Kinds.Drop .. ":1:1"
			)
			T.expectEqual(
				events(start, { { NEUTRAL, 40 }, { ATTACK, 5 } }),
				Kinds.Hang .. ":1:1 " .. Kinds.Attack .. ":1:1"
			)
			-- Touché au rebord : c'est le serveur qui l'a décidé, rien à annoncer
			local hung = run(start, NEUTRAL, 40)
			local hit = Fighter.applyHit(hung, blow(10, 10, 10))
			T.expectEqual((Fighter.ledgeEvent(hung, hit)), nil)
		end)

		T.it("reconnaît des pieds posés sur un bloc", function()
			T.expect(Ledge.isGrounded(STAGE, 0, 0, STATS), "sur le sol")
			T.expect(
				Ledge.isGrounded(STAGE, STAGE.spawnPoints[2].x, STAGE.spawnPoints[2].y + 0.05, STATS),
				"sur la plateforme basse"
			)
			T.expect(not Ledge.isGrounded(STAGE, HANG_X, HANG_Y, STATS), "accroché")
			T.expect(not Ledge.isGrounded(STAGE, 0, 3, STATS), "en l'air")
		end)
	end)
end
