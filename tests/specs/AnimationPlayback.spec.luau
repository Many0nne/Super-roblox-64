-- Vérifie le choix des animations (Shared.AnimationPlayback) avec le jeu du premier personnage (chaque état du
-- mouvement a sa propre piste, la marche et la course sont lues à la vitesse du personnage) et avec le jeu provisoire
-- DefaultR15, qui partage ses pistes entre états (freinage sur la course ralentie, préparation sur la piste de saut).
return function(T, Loader)
	local loader = Loader.new()
	local AnimationPlayback = loader:require("src/shared/AnimationPlayback")
	local Animations = loader:require("src/shared/Animations")
	local Characters = loader:require("src/shared/Characters")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Movement = loader:require("src/shared/Movement")
	local MovementConfig = loader:require("src/shared/MovementConfig")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local STATS = NOVICE.movement
	local SET = Animations[NOVICE.animationSet]
	local DEFAULT = Animations.DefaultR15
	local STAGE = Stages.Main
	local States = Movement.States

	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false }
	local RIGHT = { moveX = 1, run = true, jump = false, down = false }
	local LEFT = { moveX = -1, run = true, jump = false, down = false }
	local WALK = { moveX = 1, run = false, jump = false, down = false }
	local JUMP = { moveX = 0, run = false, jump = true, down = false }
	local DOWN = { moveX = 0, run = false, jump = false, down = true }

	-- État d'origine et ticks passés dans l'état en cours, suivis comme Client.AnimationController le fait (pistes
	-- d'entrée), et s'il y est entré dos à son regard (variante arrière) ; remis à zéro par `standing`
	local scenario = { from = nil :: string?, ticks = 0, age = 0, backward = false }

	-- Cette méthode permet de rejouer un scénario de mouvement en suivant l'animation choisie à chaque tick lorsqu'un
	-- test vérifie un enchaînement ; `onTick` reçoit l'état du mouvement et ce que la logique demande de jouer.
	-- `set` : le jeu d'animations, celui du premier personnage par défaut.
	local function play(state, playing: string?, input, ticks: number, onTick: ((any, any) -> ())?, set: any?)
		for _ = 1, ticks do
			local previousName = state.name
			state = Movement.step(state, input, STATS, STAGE)
			local entered = AnimationPlayback.isEntering(previousName, scenario.age, state.name, state.ticksInState)
			scenario.age = state.ticksInState
			if entered then
				scenario.from = previousName
				scenario.ticks = 0
				scenario.backward = AnimationPlayback.isBackward(state.vx, state.facing)
			end
			scenario.ticks += 1
			local step = AnimationPlayback.next(
				set or SET,
				playing,
				state.name,
				state.vx,
				entered,
				scenario.from,
				(scenario.ticks - 1) * MovementConfig.TICK_DURATION,
				scenario.backward
			)
			if step then
				playing = step.clip
			end
			if onTick then
				onTick(state, step)
			end
		end
		return state, playing
	end

	-- Cette méthode permet de créer un combattant au repos, touches relâchées, lorsqu'un test démarre un scénario.
	local function standing(x: number)
		scenario.from = nil
		scenario.ticks = 0
		scenario.age = 0
		scenario.backward = false
		return Movement.step(Movement.newState(x, 0, 1, STATS, STAGE), NEUTRAL, STATS, STAGE)
	end

	T.describe("Animations, registre", function()
		T.it("donne une animation valide à chaque état du mouvement et du combat, dans chaque jeu", function()
			for name, set in Animations do
				local problems = AnimationPlayback.validate(set, Fighter.States)
				T.expectEqual(#problems, 0, name .. " : " .. table.concat(problems, " ; "))
			end
		end)

		T.it("signale un état sans animation, une piste inconnue et une vitesse au sol invalide", function()
			local broken = {
				fade = 0.1,
				minRate = 0.4,
				maxRate = 3,
				clips = { Walk = { id = "rbxassetid://1", groundSpeed = 0 } },
				states = {
					Idle = { clip = "Absente" },
					Glide = { clip = "Walk" },
					Skid = { clip = "Walk", keepCycle = true },
				},
			}
			local names = { Idle = "Idle", Run = "Run", Skid = "Skid" }
			local problems = table.concat(AnimationPlayback.validate(broken, names), " ; ")
			T.expect(string.find(problems, "état Skid : keepCycle sur une piste sans famille", 1, true), problems)
			T.expect(string.find(problems, "état Run : aucune animation", 1, true), problems)
			T.expect(string.find(problems, "état Idle : piste inconnue Absente", 1, true), problems)
			T.expect(string.find(problems, "piste Walk : vitesse au sol", 1, true), problems)
			T.expect(string.find(problems, "état inconnu du mouvement : Glide", 1, true), problems)
		end)

		T.it(
			"donne à chaque état de déplacement du premier personnage sa propre piste, d'un asset distinct",
			function()
				local ids = {}
				for _, name in
					{
						States.Idle,
						States.Walk,
						States.Run,
						States.Skid,
						States.JumpSquat,
						States.Jump,
						States.AirJump,
						States.Fall,
						States.FastFall,
						States.Land,
					}
				do
					local clipName = SET.states[name].clip
					T.expectEqual(clipName, name)
					local id = SET.clips[clipName].id
					T.expectEqual(ids[id], nil, name .. " partage son asset avec " .. tostring(ids[id]))
					ids[id] = name
				end
			end
		)

		T.it("donne à toutes les pistes du premier personnage un asset distinct (réplication)", function()
			local owners = {}
			for name, clip in SET.clips do
				T.expectEqual(owners[clip.id], nil, name .. " partage son asset avec " .. tostring(owners[clip.id]))
				owners[clip.id] = name
			end
		end)

		T.it("rattache chaque personnage à un jeu d'animations enregistré", function()
			for id, character in Characters do
				T.expect(Animations[character.animationSet] ~= nil, id .. " : jeu " .. character.animationSet)
			end
		end)
	end)

	T.describe("AnimationPlayback.rate", function()
		T.it("lit la marche à vitesse 1, et la course sans que le pied glisse, aux vitesses du personnage", function()
			-- Recul du pied posé dans la piste de course publiée (tools/build-animations.luau) : il ne change pas avec le
			-- personnage, sinon les pieds patinent
			T.expectNear(SET.clips.Run.groundSpeed, 34.41, 0.01)
			for clipName, case in { Walk = { STATS.walkSpeed, 1 }, Run = { STATS.runSpeed, STATS.runSpeed / 34.41 } } do
				local clip = SET.clips[clipName]
				local rate = AnimationPlayback.rate(SET, clip, SET.states[clipName], case[1])
				-- Cadence voulue (docs/animations.md, « Cadence des jambes ») : changer une vitesse du personnage sans
				-- reprendre la piste la ferait dériver
				T.expectNear(rate, case[2], 0.01, clipName)
				T.expect(rate > 0.85, clipName .. " : jambes au ralenti")
				T.expect(rate > SET.minRate and rate < SET.maxRate, clipName .. " : vitesse de lecture bornée")
			end
		end)

		T.it("suit la vitesse quel que soit le sens du déplacement", function()
			local clip = SET.clips.Run
			local forward = AnimationPlayback.rate(SET, clip, SET.states.Run, 30)
			T.expectNear(AnimationPlayback.rate(SET, clip, SET.states.Run, -30), forward)
			T.expectNear(forward, 30 / clip.groundSpeed)
		end)

		T.it("borne la vitesse de lecture à l'arrêt et aux très grandes vitesses", function()
			local clip = SET.clips.Run
			T.expectEqual(AnimationPlayback.rate(SET, clip, SET.states.Run, 0), SET.states.Run.minRate)
			T.expectEqual(AnimationPlayback.rate(SET, clip, SET.states.Run, 1000), SET.maxRate)
			T.expectEqual(AnimationPlayback.rate(SET, SET.clips.Walk, SET.states.Walk, 0), SET.minRate)
		end)

		T.it("garde une vitesse de lecture fixe pour les pistes sans déplacement", function()
			T.expectEqual(AnimationPlayback.rate(SET, SET.clips.Idle, SET.states.Idle, 24), 1)
			T.expectEqual(AnimationPlayback.rate(SET, SET.clips.FastFall, SET.states.FastFall, 24), 1)
			T.expectEqual(
				AnimationPlayback.rate(DEFAULT, DEFAULT.clips.Fall, DEFAULT.states.FastFall, 24),
				DEFAULT.states.FastFall.rate
			)
		end)
	end)

	T.describe("AnimationPlayback.next", function()
		T.it("lance la piste de l'état quand rien ne joue, avec le fondu de l'état", function()
			local step = AnimationPlayback.next(SET, nil, States.Idle, 0)
			T.expectEqual(step.clip, "Idle")
			T.expectEqual(step.switch, true)
			T.expectEqual(step.syncPhase, false)
			T.expectEqual(step.fade, SET.states.Idle.fade)
		end)

		T.it("prend le fondu du jeu quand l'état n'en donne pas", function()
			T.expectEqual(AnimationPlayback.next(SET, "Idle", States.Walk, 5).fade, SET.fade)
		end)

		T.it("ne relance pas la piste tant que l'état garde la même", function()
			local step = AnimationPlayback.next(SET, "Run", States.Run, STATS.runSpeed)
			T.expectEqual(step.clip, "Run")
			T.expectEqual(step.switch, false)
		end)

		T.it("passe de la marche à la course en gardant la phase du cycle", function()
			local step = AnimationPlayback.next(SET, "Walk", States.Run, STATS.runSpeed)
			T.expectEqual(step.clip, "Run")
			T.expectEqual(step.switch, true)
			T.expectEqual(step.syncPhase, true)
			T.expectEqual(AnimationPlayback.next(SET, "Idle", States.Run, STATS.runSpeed).syncPhase, false)
		end)

		T.it(
			"garde la marche ou la course en cours pendant un freinage, ralentie avec le personnage (keepCycle)",
			function()
				for _, clipName in { "Run", "Walk" } do
					local step = AnimationPlayback.next(DEFAULT, clipName, States.Skid, 12, true)
					T.expectEqual(step.clip, clipName)
					T.expectEqual(step.switch, false)
					T.expectEqual(step.restart, false)
					T.expectNear(step.rate, 12 / DEFAULT.clips[clipName].groundSpeed)
				end
			end
		)

		T.it("pose la piste de freinage du premier personnage, quelle que soit la piste en cours", function()
			for _, playing in { "Run", "Walk", "Idle", "Fall" } do
				local step = AnimationPlayback.next(SET, playing, States.Skid, 12, true)
				T.expectEqual(step.clip, "Skid")
				T.expectEqual(step.switch, true)
				T.expectEqual(step.rate, 1)
			end
		end)

		T.it("freine sur la course ralentie quand la piste en cours n'est pas un déplacement", function()
			-- Atterrissage avec de l'élan sans direction tenue : ni la pose de repos ni la chute ne glissent au sol
			for _, playing in { "Idle", "Fall" } do
				local step = AnimationPlayback.next(DEFAULT, playing, States.Skid, 15, true)
				T.expectEqual(step.clip, "Run")
				T.expectEqual(step.switch, true)
				T.expectEqual(step.syncPhase, false)
				T.expectNear(step.rate, 15 / DEFAULT.clips.Run.groundSpeed)
			end
			T.expectEqual(AnimationPlayback.next(DEFAULT, nil, States.Skid, 15, true).clip, "Run")
		end)

		T.it("enchaîne préparation et saut sur la même piste, et distingue le saut en l'air", function()
			T.expectEqual(AnimationPlayback.next(DEFAULT, "Idle", States.JumpSquat, 0, true).clip, "Jump")
			local jump = AnimationPlayback.next(DEFAULT, "Jump", States.Jump, 0, true)
			T.expectEqual(jump.switch, false)
			T.expectEqual(jump.restart, false)
			local airJump = AnimationPlayback.next(DEFAULT, "Jump", States.AirJump, 0, true)
			T.expectEqual(airJump.switch, true)
			T.expect(airJump.clip ~= "Jump", "le saut en l'air a sa propre piste")
		end)

		T.it("relance la piste de saut quand un nouveau saut commence alors qu'elle joue encore", function()
			local entering = AnimationPlayback.next(DEFAULT, "Jump", States.JumpSquat, 0, true)
			T.expectEqual(entering.switch, false)
			T.expectEqual(entering.restart, true)
			-- Seulement à l'entrée dans l'état, pas aux images suivantes
			T.expectEqual(AnimationPlayback.next(DEFAULT, "Jump", States.JumpSquat, 0, false).restart, false)
			T.expectEqual(AnimationPlayback.next(DEFAULT, "Jump", States.JumpSquat, 0).restart, false)
			-- Un changement de piste part déjà du début : pas de relance en plus
			T.expectEqual(AnimationPlayback.next(DEFAULT, "Idle", States.JumpSquat, 0, true).restart, false)
			-- Saut depuis le rebord puis saut : la piste n'est relancée qu'une fois
			local ledge = AnimationPlayback.next(SET, "Jump", Fighter.States.LedgeJump, 0, true)
			T.expectEqual(ledge.restart, true)
			T.expectEqual(AnimationPlayback.next(SET, "Jump", States.Jump, 0, true).restart, false)
		end)

		T.it("ne change rien pour un état inconnu", function()
			T.expectEqual(AnimationPlayback.next(SET, "Idle", "Inconnu", 0), nil)
		end)
	end)

	T.describe("Animations, enchaînements du mouvement", function()
		T.it("ne change pas de piste pendant un demi-tour en course (DefaultR15)", function()
			local state, playing = play(standing(-20), nil, RIGHT, 40, nil, DEFAULT)
			T.expectEqual(playing, "Run")
			local skidTicks, switches = 0, 0
			state = play(state, playing, LEFT, 40, function(current, step)
				if current.name == States.TurnRun then
					skidTicks += 1
				end
				if step.switch then
					switches += 1
				end
				T.expectEqual(step.clip, "Run")
			end, DEFAULT)
			T.expect(skidTicks > 0, "le demi-tour de course a son état")
			T.expectEqual(switches, 0)
			T.expectEqual(state.name, States.Run)
			T.expectNear(state.vx, -STATS.runSpeed)
		end)

		-- Cette méthode permet de lister les pistes jouées pendant un scénario, sans répéter celle qui continue.
		local function clipsOf(steps: { { any } }): string
			local state, playing, clips = standing(-20), nil, {}
			for _, step in steps do
				state, playing = play(state, playing, step[1], step[2], function(current, shown)
					local label = current.name .. ":" .. shown.clip
					if clips[#clips] ~= label then
						table.insert(clips, label)
					end
				end)
			end
			return table.concat(clips, " ")
		end

		T.it(
			"se retient pendant un demi-tour de course, bascule en se retournant, et ne relance pas cette piste",
			function()
				local restarts = 0
				local state, playing = play(standing(-20), nil, RIGHT, 30)
				play(state, playing, LEFT, 40, function(_, step)
					if step.restart then
						restarts += 1
					end
				end)
				T.expectEqual(restarts, 0)
				T.expectEqual(
					clipsOf({ { RIGHT, 30 }, { LEFT, 40 } }),
					"Dash:RunStart Run:Run TurnRun:Skid TurnRun:TurnRun Run:TurnRun Run:Run"
				)
			end
		)

		T.it("se retient puis se redresse quand un départ va à son terme, comme après un freinage", function()
			T.expectEqual(
				clipsOf({ { RIGHT, 4 }, { NEUTRAL, 40 } }),
				"Dash:RunStart Dash:Skid Idle:SkidRecover Idle:Idle"
			)
			T.expectEqual(
				clipsOf({ { RIGHT, 30 }, { NEUTRAL, 40 } }),
				"Dash:RunStart Run:Run Skid:Skid Idle:SkidRecover Idle:Idle"
			)
		end)

		T.it("rejoue le départ relancé avant la fin du précédent (revue de #122)", function()
			T.expectEqual(
				clipsOf({ { RIGHT, 1 }, { NEUTRAL, 19 }, { RIGHT, 1 }, { NEUTRAL, 10 } }),
				"Dash:RunStart Dash:Skid Dash:RunStart"
			)
			T.expectEqual(AnimationPlayback.isEntering("Dash", 0.3, "Dash", 0), true)
			T.expectEqual(AnimationPlayback.isEntering("Dash", 0.3, "Dash", 0.3), false, "image sans nouveau tick")
			T.expectEqual(AnimationPlayback.isEntering("Idle", 0, "Dash", 0), true)
		end)

		T.it("pivote debout d'où qu'il vienne, sauf en plein départ (revue de #122)", function()
			for _, from in { "Idle", "Walk", "Land", "Skid", "Attack", "ShieldDrop", "AttackLand", "GetUp", "Stunned" } do
				T.expectEqual(AnimationPlayback.next(SET, "Idle", "Turn", 0, true, from, 0).clip, "Idle", from)
			end
			T.expectEqual(AnimationPlayback.next(SET, "RunStart", "Turn", 0, true, "Dash", 0).clip, "Skid")
		end)

		T.it("change de piste aux ticks que donnent les stats du personnage", function()
			local TICKS = MovementConfig.TICK_RATE
			T.expectNear(SET.states.Dash.late.at * TICKS, STATS.dashTicks, 1e-6)
			-- La bascule commence avec le pivot affiché, au plus tard quand le regard se retourne
			local at, flip = SET.states.TurnRun.late.at * TICKS, STATS.turnRunFlipTick - 1
			T.expect(at <= flip and at >= flip - MovementConfig.TURN_LEAD_TICKS, "bascule à " .. at)
			T.expect(SET.states.Turn.leads.Dash.duration * TICKS >= STATS.turnTicks - 1)
		end)

		T.it("se retient entre deux départs inversés, pivote debout depuis le repos", function()
			T.expectEqual(
				clipsOf({ { RIGHT, 8 }, { LEFT, 8 }, { RIGHT, 6 } }),
				"Dash:RunStart Turn:Skid Dash:RunStart Turn:Skid Dash:RunStart"
			)
			T.expectEqual(
				clipsOf({ { { moveX = -1, run = false, jump = false, down = false }, 13 } }),
				"Turn:Idle Walk:Walk"
			)
		end)

		T.it("cale la vitesse de lecture sur la vitesse réelle à chaque tick de marche et de course", function()
			for clipName, input in { Walk = WALK, Run = RIGHT } do
				local clip = SET.clips[clipName]
				local minRate = SET.states[clipName].minRate or SET.minRate
				local cycled = 0
				play(standing(-20), nil, input, 60, function(current, step)
					-- Pendant le départ de course, la piste d'entrée joue à vitesse 1
					if step.clip ~= clipName then
						T.expectEqual(step.clip, "RunStart")
						return
					end
					cycled += 1
					local expected = math.clamp(math.abs(current.vx) / clip.groundSpeed, minRate, SET.maxRate)
					T.expectNear(step.rate, expected)
				end)
				T.expect(cycled > 40, clipName .. " : le cycle joue après la piste d'entrée")
			end
		end)

		T.it(
			"joue une piste à chaque tick d'un saut, d'un saut en l'air, d'une chute rapide et d'un atterrissage",
			function()
				local seen = {}
				-- Cette méthode permet de noter la piste jouée par état lorsque le scénario avance d'un tick.
				local function note(current, step)
					T.expect(step ~= nil, "aucune animation pour l'état " .. current.name)
					seen[current.name] = step.clip
				end
				local state, playing = play(standing(0), nil, JUMP, 20, note)
				state, playing = play(state, playing, NEUTRAL, 2, note)
				state, playing = play(state, playing, JUMP, 40, note)
				state, playing = play(state, playing, DOWN, 60, note)
				play(state, playing, NEUTRAL, 10, note)
				for _, name in
					{
						States.JumpSquat,
						States.Jump,
						States.AirJump,
						States.Fall,
						States.FastFall,
						States.Land,
						States.Idle,
					}
				do
					T.expectEqual(seen[name], name)
				end
			end
		)
	end)
	T.describe("AnimationPlayback, variante arrière", function()
		local SYNTHETIC = {
			fade = 0.1,
			minRate = 0.4,
			maxRate = 3,
			clips = {
				Rest = { id = "rbxassetid://1" },
				Hop = { id = "rbxassetid://2" },
				HopBack = { id = "rbxassetid://3" },
				Start = { id = "rbxassetid://4" },
			},
			states = {
				Idle = { clip = "Rest" },
				Jump = {
					clip = "Hop",
					backClip = "HopBack",
					fade = 0.05,
					restart = true,
					leads = { Walk = { clip = "Start", duration = 0.1 } },
				},
			},
		}

		T.it("reconnaît un déplacement dos au regard, dans les deux sens, pas un résidu de vitesse", function()
			T.expectEqual(AnimationPlayback.isBackward(-20, 1), true)
			T.expectEqual(AnimationPlayback.isBackward(20, -1), true)
			T.expectEqual(AnimationPlayback.isBackward(20, 1), false)
			T.expectEqual(AnimationPlayback.isBackward(-20, -1), false)
			T.expectEqual(AnimationPlayback.isBackward(0, 1), false)
			T.expectEqual(AnimationPlayback.isBackward(-0.5, 1), false)
		end)

		T.it("joue la variante arrière avec les réglages de l'état, et la garde tant qu'il dure", function()
			local step = AnimationPlayback.next(SYNTHETIC, "Rest", "Jump", 20, true, "Idle", 0, true)
			T.expectEqual(step.clip, "HopBack")
			T.expectEqual(step.switch, true)
			T.expectEqual(step.fade, 0.05)
			T.expectEqual(
				AnimationPlayback.next(SYNTHETIC, "HopBack", "Jump", 20, false, "Idle", 0.2, true).switch,
				false
			)
			-- Un second saut arrière pendant que la piste joue encore la relance
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "HopBack", "Jump", 20, true, "Jump", 0, true).restart, true)
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "Rest", "Jump", 20, true, "Idle", 0, false).clip, "Hop")
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "Rest", "Jump", 20, true, "Idle", 0).clip, "Hop")
		end)

		T.it("laisse la piste d'entrée passer avant la variante", function()
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "Rest", "Jump", 20, true, "Walk", 0, true).clip, "Start")
			T.expectEqual(
				AnimationPlayback.next(SYNTHETIC, "Start", "Jump", 20, false, "Walk", 0.2, true).clip,
				"HopBack"
			)
		end)

		T.it(
			"reprend une piste là où elle en serait quand un coup aérien finit pendant la montée d'un saut",
			function()
				-- Aucun coup aérien du kit n'est assez court pour finir avant le sommet : ceux-ci le sont
				local character = table.clone(NOVICE)
				character.moves = table.clone(NOVICE.moves)
				for _, slot in { "AirForward", "AirBack" } do
					character.moves[slot] = table.clone(NOVICE.moves[slot])
					character.moves[slot].active, character.moves[slot].recovery = 4, 12
				end
				for _, moveX in { -1, 1 } do
					local state = Fighter.newState(0, 0, 1, character, STAGE)
					local playing: string? = nil
					local returned = 0
					local airTicks = 0
					for tick = 1, 60 do
						airTicks += if state.body.grounded then 0 else 1
						-- Saut haut, coup aérien au deuxième tick en l'air : il finit avant le sommet
						local held = {
							moveX = if tick > 1 then moveX else 0,
							run = true,
							jump = tick > 1,
							down = false,
							attack = airTicks == 2,
						}
						local previousName = state.name
						state = Fighter.step(state, held, character, STAGE)
						if state.name ~= previousName then
							local age = if state.body.name == state.name then state.body.ticksInState else 0
							local step = AnimationPlayback.next(
								SET,
								playing,
								state.name,
								math.abs(state.body.vx),
								true,
								previousName,
								0,
								AnimationPlayback.isBackward(state.body.vx, state.body.facing),
								age * MovementConfig.TICK_DURATION
							)
							playing = step.clip
							if state.name == States.Jump and previousName == States.JumpSquat then
								T.expectEqual(step.offset, 0)
							elseif state.name == States.Jump then
								returned += 1
								T.expectEqual(previousName, Fighter.States.AirAttack)
								-- Le tour de la piste arrière dure 23 images : il est passé
								T.expect(step.offset > 23 / 60, "reprise à " .. step.offset .. " s")
							end
						end
					end
					T.expectEqual(returned, 1)
				end
			end
		)

		T.it("laisse finir un mouvement qui ne se coupe pas, seulement dans un état qui attend", function()
			local set = table.clone(SYNTHETIC)
			set.clips = table.clone(SYNTHETIC.clips)
			set.clips.HopBack = { id = "rbxassetid://3", finish = 0.4 }
			set.states = { Fall = { clip = "Rest", waits = true }, Land = { clip = "Start" } }
			local waiting = AnimationPlayback.next(set, "HopBack", "Fall", 0, true, "Jump", 0, false, 0, 0.27)
			T.expectEqual(waiting.clip, "HopBack")
			T.expectEqual(waiting.switch, false)
			T.expectEqual(waiting.restart, false)
			local done = AnimationPlayback.next(set, "HopBack", "Fall", 0, false, "Jump", 0.14, false, nil, 0.41)
			T.expectEqual(done.clip, "Rest")
			T.expectEqual(done.switch, true)
			T.expectEqual(
				AnimationPlayback.next(set, "HopBack", "Land", 0, true, "Jump", 0, false, 0, 0.27).clip,
				"Start"
			)
			T.expectEqual(AnimationPlayback.next(set, "Hop", "Fall", 0, true, "Jump", 0, false, 0, 0.27).clip, "Rest")
		end)

		T.it(
			"laisse finir le salto arrière du premier personnage quand la touche relâchée écourte la montée",
			function()
				local clip = SET.clips.JumpBack
				T.expect(clip.finish ~= nil, "le salto ne se coupe pas")
				for _, stateName in { States.Fall, States.FastFall } do
					local step =
						AnimationPlayback.next(SET, "JumpBack", stateName, 20, true, States.Jump, 0, true, 0, 16 / 60)
					T.expectEqual(step.clip, "JumpBack", stateName)
				end
				T.expectEqual(
					AnimationPlayback.next(SET, "JumpBack", States.Land, 20, true, States.Fall, 0, true, 0, 16 / 60).clip,
					"Land"
				)
			end
		)

		T.it("ne décale ni une piste d'entrée, ni une piste qui continue", function()
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "Rest", "Jump", 20, true, "Walk", 0, false, 0.4).offset, 0)
			T.expectEqual(
				AnimationPlayback.next(SYNTHETIC, "Hop", "Jump", 20, false, "Idle", 0.4, false, 0.4).offset,
				0
			)
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "Rest", "Jump", 20, true, "Idle", 0).offset, 0)
		end)

		T.it("joue la variante arrière d'une piste d'entrée, avec les réglages de celle-ci", function()
			local set = table.clone(SYNTHETIC)
			set.states = {
				Jump = {
					clip = "Hop",
					leads = {
						Walk = { clip = "Start", backClip = "HopBack", duration = 0.1, fade = 0.02, release = 0.06 },
					},
				},
			}
			local step = AnimationPlayback.next(set, "Rest", "Jump", 20, true, "Walk", 0, true)
			T.expectEqual(step.clip, "HopBack")
			T.expectEqual(step.fade, 0.02)
			T.expectEqual(AnimationPlayback.next(set, "Rest", "Jump", 20, true, "Walk", 0, false).clip, "Start")
			local released = AnimationPlayback.next(set, "HopBack", "Jump", 20, false, "Walk", 0.2, true)
			T.expectEqual(released.clip, "Hop")
			T.expectEqual(released.fade, 0.06)
			set.states.Jump.leads.Walk.backClip = "Absente"
			local problems = table.concat(AnimationPlayback.validate(set, { Jump = "Jump", Walk = "Walk" }), " ; ")
			T.expect(
				string.find(problems, "entrée depuis Walk : variante arrière inconnue Absente", 1, true),
				problems
			)
		end)

		T.it("ne change rien pour un jeu sans variante", function()
			for stateName, entry in DEFAULT.states do
				T.expectEqual(entry.backClip, nil)
				local forward = AnimationPlayback.next(DEFAULT, nil, stateName, 12, true, "Idle", 0, false)
				local back = AnimationPlayback.next(DEFAULT, nil, stateName, 12, true, "Idle", 0, true)
				for key, value in forward do
					T.expectEqual(back[key], value, stateName .. "." .. key)
				end
			end
		end)

		T.it("signale une variante arrière inconnue", function()
			local broken = table.clone(SYNTHETIC)
			broken.states = { Jump = { clip = "Hop", backClip = "Absente" } }
			local problems = table.concat(AnimationPlayback.validate(broken, { Jump = "Jump" }), " ; ")
			T.expect(string.find(problems, "état Jump : variante arrière inconnue Absente", 1, true), problems)
		end)

		-- Cette méthode permet de relever les pistes jouées par état lorsqu'un scénario enchaîne un saut puis un saut en
		-- l'air avec une direction tenue (`moveX`, le personnage regarde vers +X).
		local function jumpClips(moveX: number)
			local seen = {}
			-- Cette méthode permet de noter toutes les pistes jouées par état lorsque le scénario avance d'un tick.
			local function note(current, step)
				seen[current.name] = seen[current.name] or {}
				seen[current.name][step.clip] = true
			end
			local hold = { moveX = moveX, run = true, jump = true, down = false }
			local release = { moveX = moveX, run = true, jump = false, down = false }
			local state, playing = play(standing(0), nil, hold, 20, note)
			state, playing = play(state, playing, release, 2, note)
			play(state, playing, hold, 20, note)
			return seen
		end

		T.it(
			"donne au premier personnage ses sauts arrière, au sol et en l'air, sans mélange avec les sauts avant",
			function()
				local back = jumpClips(-1)
				T.expect(back.Jump.JumpBack, "saut arrière au sol")
				T.expectEqual(back.Jump.Jump, nil)
				T.expect(back.AirJump.AirJumpBack, "saut arrière en l'air")
				T.expectEqual(back.AirJump.AirJump, nil)
				for _, moveX in { 0, 1 } do
					local forward = jumpClips(moveX)
					T.expect(forward.Jump.Jump, "saut avant ou sur place")
					T.expectEqual(forward.Jump.JumpBack, nil)
					T.expect(forward.AirJump.AirJump, "saut en l'air avant ou sur place")
					T.expectEqual(forward.AirJump.AirJumpBack, nil)
				end
			end
		)
	end)

	T.describe("AnimationPlayback, pistes d'entrée", function()
		local LEAD = { clip = "Start", duration = 0.15, fade = 0.02, release = 0.08 }
		local SYNTHETIC = {
			fade = 0.1,
			minRate = 0.4,
			maxRate = 3,
			clips = {
				Idle = { id = "rbxassetid://1" },
				Run = { id = "rbxassetid://2", groundSpeed = 20 },
				Start = { id = "rbxassetid://3" },
				Land = { id = "rbxassetid://4" },
			},
			states = {
				Idle = { clip = "Idle", fade = 0.15, fadeFrom = { Land = 0 } },
				Run = { clip = "Run", minRate = 0.75, leads = { Idle = LEAD } },
				Land = { clip = "Land" },
			},
		}

		T.it("joue la piste d'entrée en arrivant depuis l'état prévu, avec son fondu, à vitesse 1", function()
			local step = AnimationPlayback.next(SYNTHETIC, "Idle", "Run", 10, true, "Idle", 0)
			T.expectEqual(step.clip, "Start")
			T.expectEqual(step.switch, true)
			T.expectEqual(step.fade, LEAD.fade)
			T.expectEqual(step.rate, 1)
			T.expectEqual(step.syncPhase, false)
		end)

		T.it("tient la piste d'entrée toute sa durée, puis relâche vers la piste de l'état", function()
			local holding = AnimationPlayback.next(SYNTHETIC, "Start", "Run", 15, false, "Idle", 0.1)
			T.expectEqual(holding.clip, "Start")
			T.expectEqual(holding.switch, false)
			local released = AnimationPlayback.next(SYNTHETIC, "Start", "Run", 20, false, "Idle", 0.16)
			T.expectEqual(released.clip, "Run")
			T.expectEqual(released.switch, true)
			T.expectEqual(released.fade, LEAD.release)
			T.expectNear(released.rate, 1)
		end)

		T.it("ne joue pas de piste d'entrée depuis un autre état ni sans origine connue", function()
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "Land", "Run", 20, true, "Land", 0).clip, "Run")
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "Idle", "Run", 20, true).clip, "Run")
		end)

		T.it("relance la piste d'entrée quand l'état recommence alors qu'elle joue encore", function()
			local step = AnimationPlayback.next(SYNTHETIC, "Start", "Run", 0, true, "Idle", 0)
			T.expectEqual(step.switch, false)
			T.expectEqual(step.restart, true)
		end)

		T.it("prend le fondu propre à l'état d'origine quand il y en a un", function()
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "Land", "Idle", 0, true, "Land", 0).fade, 0)
			T.expectEqual(AnimationPlayback.next(SYNTHETIC, "Run", "Idle", 0, true, "Run", 0).fade, 0.15)
		end)

		T.it("borne la vitesse de lecture au minimum propre à l'état", function()
			local step = AnimationPlayback.next(SYNTHETIC, "Run", "Run", 2, false, "Idle", 1)
			T.expectEqual(step.rate, 0.75)
		end)

		T.it("signale une piste d'entrée ou un fondu par origine incohérents", function()
			local broken = table.clone(SYNTHETIC)
			broken.states = {
				Idle = { clip = "Idle", fadeFrom = { Glide = 0.1 } },
				Run = {
					clip = "Run",
					minRate = 0,
					leads = { Glide = LEAD, Idle = { clip = "Absente", duration = 0 } },
				},
				Land = { clip = "Land" },
			}
			local names = { Idle = "Idle", Run = "Run", Land = "Land" }
			local problems = table.concat(AnimationPlayback.validate(broken, names), " ; ")
			T.expect(string.find(problems, "entrée depuis Glide : état d'origine inconnu", 1, true), problems)
			T.expect(string.find(problems, "entrée depuis Idle : piste inconnue Absente", 1, true), problems)
			T.expect(string.find(problems, "entrée depuis Idle : durée ou fondu invalide", 1, true), problems)
			T.expect(string.find(problems, "fondu depuis Glide", 1, true), problems)
			T.expect(string.find(problems, "état Run : vitesse de lecture minimale invalide", 1, true), problems)
		end)

		T.it(
			"laisse continuer une piste d'entrée qui joue déjà quand elle est la suite de l'état d'avant",
			function()
				local set = table.clone(SYNTHETIC)
				local lead = table.clone(LEAD)
				lead.continues = true
				set.states = { Run = { clip = "Run", leads = { Idle = lead } } }
				T.expectEqual(AnimationPlayback.next(set, "Start", "Run", 0, true, "Idle", 0).restart, false)
				T.expectEqual(AnimationPlayback.next(set, "Idle", "Run", 0, true, "Idle", 0).switch, true)
			end
		)

		T.it("passe à la suite d'un état qui dure, et signale une suite invalide", function()
			local set = table.clone(SYNTHETIC)
			set.states = { Run = { clip = "Run", late = { clip = "Start", at = 0.2, fade = 0.05 } } }
			T.expectEqual(AnimationPlayback.next(set, "Run", "Run", 20, false, "Idle", 0.1).clip, "Run")
			local step = AnimationPlayback.next(set, "Run", "Run", 20, false, "Idle", 0.2)
			T.expectEqual(step.clip, "Start")
			T.expectEqual(step.switch, true)
			T.expectEqual(step.fade, 0.05)
			T.expectEqual(AnimationPlayback.next(set, "Start", "Run", 20, false, "Idle", 0.3).switch, false)
			set.states.Run.late.clip = "Absente"
			local problems = table.concat(AnimationPlayback.validate(set, { Run = "Run" }), " ; ")
			T.expect(string.find(problems, "état Run : suite invalide", 1, true), problems)
		end)

		T.it("pose une remontée avant la garde après un freinage ou une réception", function()
			T.expectEqual(AnimationPlayback.next(SET, "Skid", States.Idle, 0, true, States.Skid, 0).clip, "SkidRecover")
			T.expectEqual(AnimationPlayback.next(SET, "Land", States.Idle, 0, true, States.Land, 0).clip, "LandRecover")
			T.expectEqual(
				AnimationPlayback.next(SET, "LandRecover", States.Idle, 0, false, States.Land, 0.2).clip,
				"Idle"
			)
		end)
	end)
end
