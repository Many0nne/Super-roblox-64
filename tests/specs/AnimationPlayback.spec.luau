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
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local STATS = NOVICE.movement
	local SET = Animations[NOVICE.animationSet]
	local DEFAULT = Animations.DefaultR15
	local STAGE = Stages.Test
	local States = Movement.States

	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false }
	local RIGHT = { moveX = 1, run = true, jump = false, down = false }
	local LEFT = { moveX = -1, run = true, jump = false, down = false }
	local WALK = { moveX = 1, run = false, jump = false, down = false }
	local JUMP = { moveX = 0, run = false, jump = true, down = false }
	local DOWN = { moveX = 0, run = false, jump = false, down = true }

	-- Cette méthode permet de rejouer un scénario de mouvement en suivant l'animation choisie à chaque tick lorsqu'un
	-- test vérifie un enchaînement ; `onTick` reçoit l'état du mouvement et ce que la logique demande de jouer.
	-- `set` : le jeu d'animations, celui du premier personnage par défaut.
	local function play(state, playing: string?, input, ticks: number, onTick: ((any, any) -> ())?, set: any?)
		for _ = 1, ticks do
			local previousName = state.name
			state = Movement.step(state, input, STATS, STAGE)
			local step = AnimationPlayback.next(set or SET, playing, state.name, state.vx, state.name ~= previousName)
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

		T.it("rattache chaque personnage à un jeu d'animations enregistré", function()
			for id, character in Characters do
				T.expect(Animations[character.animationSet] ~= nil, id .. " : jeu " .. character.animationSet)
			end
		end)
	end)

	T.describe("AnimationPlayback.rate", function()
		T.it("lit la marche et la course à la vitesse du personnage : le pied d'appui ne glisse pas", function()
			for clipName, speed in { Walk = STATS.walkSpeed, Run = STATS.runSpeed } do
				local clip = SET.clips[clipName]
				local rate = AnimationPlayback.rate(SET, clip, SET.states[clipName], speed)
				-- Recul du pied d'appui à cette vitesse de lecture, comparé à la vitesse au sol
				T.expectNear(rate * clip.groundSpeed, speed, 1e-9, clipName)
				T.expect(rate > SET.minRate and rate < SET.maxRate, clipName .. " : vitesse de lecture bornée")
			end
		end)

		T.it("suit la vitesse quel que soit le sens du déplacement", function()
			local clip = SET.clips.Run
			local forward = AnimationPlayback.rate(SET, clip, SET.states.Run, 12)
			T.expectNear(AnimationPlayback.rate(SET, clip, SET.states.Run, -12), forward)
			T.expectNear(forward, 12 / clip.groundSpeed)
		end)

		T.it("borne la vitesse de lecture à l'arrêt et aux très grandes vitesses", function()
			local clip = SET.clips.Run
			T.expectEqual(AnimationPlayback.rate(SET, clip, SET.states.Run, 0), SET.minRate)
			T.expectEqual(AnimationPlayback.rate(SET, clip, SET.states.Run, 1000), SET.maxRate)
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
				if current.name == States.Skid then
					skidTicks += 1
				end
				if step.switch then
					switches += 1
				end
				T.expectEqual(step.clip, "Run")
			end, DEFAULT)
			T.expect(skidTicks > 0, "le demi-tour passe par l'état de freinage")
			T.expectEqual(switches, 0)
			T.expectEqual(state.name, States.Run)
			T.expectNear(state.vx, -STATS.runSpeed)
		end)

		T.it(
			"freine sur la course ralentie quand un personnage sans temps d'atterrissage se pose avec de l'élan (DefaultR15)",
			function()
				-- Sans état d'atterrissage entre la chute et le freinage, la piste de chute ne doit pas continuer au sol
				local stats = table.clone(STATS)
				stats.landingTicks = 0
				local runJump = { moveX = 1, run = true, jump = true, down = false }
				local state = Movement.step(Movement.newState(-5, 0, 1, stats, STAGE), NEUTRAL, stats, STAGE)
				local playing: string? = nil
				local skidClips = {}
				for tick = 1, 150 do
					local input = if tick <= 20 then RIGHT elseif tick <= 30 then runJump else NEUTRAL
					local previousName = state.name
					state = Movement.step(state, input, stats, STAGE)
					local step =
						AnimationPlayback.next(DEFAULT, playing, state.name, state.vx, state.name ~= previousName)
					playing = step.clip
					if state.name == States.Skid then
						skidClips[step.clip] = true
					end
				end
				T.expect(skidClips.Run, "le freinage après l'atterrissage joue la course ralentie")
				T.expectEqual(skidClips.Fall, nil)
			end
		)

		T.it("pose la piste de freinage pendant un demi-tour en course, puis reprend la course", function()
			local state, playing = play(standing(-20), nil, RIGHT, 40)
			local skidClips = {}
			state, playing = play(state, playing, LEFT, 40, function(current, step)
				if current.name == States.Skid then
					skidClips[step.clip] = true
				end
			end)
			T.expect(skidClips.Skid, "le demi-tour joue la piste de freinage")
			T.expectEqual(skidClips.Run, nil)
			T.expectEqual(playing, "Run")
			T.expectEqual(state.name, States.Run)
		end)

		T.it("cale la vitesse de lecture sur la vitesse réelle à chaque tick de marche et de course", function()
			for clipName, input in { Walk = WALK, Run = RIGHT } do
				local clip = SET.clips[clipName]
				play(standing(-20), nil, input, 60, function(current, step)
					local expected = math.clamp(math.abs(current.vx) / clip.groundSpeed, SET.minRate, SET.maxRate)
					T.expectEqual(step.clip, clipName)
					T.expectNear(step.rate, expected)
				end)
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
end
