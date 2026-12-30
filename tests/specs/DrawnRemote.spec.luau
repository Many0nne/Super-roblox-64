-- Vérifie ce qu'un client déduit d'un combattant simulé ailleurs (Shared.Drawn.Remote) : coup, charge, arrêt sur image,
-- riposte, coup reçu, bouclier, prise, rebord, esquive, déplacement ; et qu'il choisit les mêmes dessins que le client qui le
-- simule, à partir des seules annonces du serveur.
return function(T, Loader)
	local loader = Loader.new()
	local Animations = loader:require("src/shared/Animations")
	local Characters = loader:require("src/shared/Characters")
	local Choice = loader:require("src/shared/Drawn/Choice")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Drawings = loader:require("src/shared/Drawings")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Remote = loader:require("src/shared/Drawn/Remote")
	local Stages = loader:require("src/shared/Stages")

	local CHUD, SET = Characters.Chud, Drawings.Chud
	local States = Fighter.States
	local TUNING = CombatConfig.TUNING
	local _, stage = next(Stages)

	-- Cette méthode permet de suivre un combattant au repos, posé au sol, lorsqu'un test commence ; `announce` écrit un
	-- attribut comme le serveur, `run` fait passer des ticks et rend la dernière vue.
	local function watch(character: any?)
		local signals = { base = States.Idle, backwards = false, grounded = true }
		local state = Remote.new()
		local stamp = 0
		local self = { signals = signals }
		function self.run(ticks: number)
			local view
			for _ = 1, ticks do
				view = Remote.step(state, signals, character or CHUD, TUNING)
			end
			return view
		end
		function self.announce(name: string, value: string?)
			stamp += 1
			signals[name] = if value then stamp .. ":" .. value else ""
		end
		self.run(1)
		return self
	end

	T.describe("Combattant distant dessiné", function()
		T.it("déroule un coup annoncé, puis revient au déplacement", function()
			local fighter = watch()
			fighter.announce("move", "TiltForward")
			local view = fighter.run(1)
			T.expectEqual(view.name, States.Attack)
			T.expectEqual(view.moveId, "TiltForward")
			T.expectEqual(view.moveTick, 1)
			T.expectEqual(fighter.run(14).moveTick, 15)
			T.expectEqual(fighter.run(40).name, States.Idle)
		end)

		T.it("fige le coup le temps de l'arrêt sur image annoncé", function()
			local fighter = watch()
			fighter.announce("move", "TiltForward")
			fighter.run(15)
			fighter.announce("freeze", "8")
			local view = fighter.run(1)
			local tick = view.moveTick
			T.expectEqual(view.frozen, true)
			T.expectEqual(fighter.run(7).moveTick, tick)
			T.expectEqual(fighter.run(3).moveTick, tick + 2)
		end)

		T.it("garde la charge vue quand le smash part, puis se fige avec elle", function()
			local fighter = watch()
			fighter.announce("move", "SmashForward:Charge")
			local view = fighter.run(32)
			T.expectEqual(view.charging, true)
			T.expectEqual(view.charge, 32)
			fighter.announce("move", "SmashForward")
			view = fighter.run(1)
			T.expectEqual(view.charging, false)
			T.expectEqual(view.moveTick, 1)
			T.expectNear(view.charge, 32, 1)
			-- Une charge jamais relâchée ne dure pas toujours
			fighter.announce("move", "SmashUp:Charge")
			T.expectEqual(fighter.run(90).name, States.Idle)
		end)

		T.it("fait attendre la riposte la fin de son arrêt sur image", function()
			local fighter = watch()
			fighter.announce("move", "SpecialDown")
			fighter.run(8)
			fighter.announce("move", "SpecialDown:Riposte:6")
			local view = fighter.run(1)
			T.expectEqual(view.riposting, true)
			T.expectEqual(view.moveTick, 1)
			T.expectEqual(fighter.run(6).moveTick, 1)
			T.expectEqual(fighter.run(1).moveTick, 2)
		end)

		T.it("sépare l'arrêt sur image de l'étourdissement d'un coup reçu, qui coupe le coup en cours", function()
			local fighter = watch()
			fighter.announce("move", "TiltForward")
			fighter.run(3)
			fighter.announce("freeze", "6")
			fighter.announce("stun", "26")
			local view = fighter.run(1)
			T.expectEqual(view.name, States.Tumble)
			T.expectEqual(view.hitstun, 20)
			T.expectEqual(view.frozen, true)
			T.expectEqual(fighter.run(10).name, States.Stunned)
			fighter.signals.grounded = false
			T.expectEqual(fighter.run(1).name, States.Tumble)
			fighter.signals.grounded = true
			T.expectEqual(fighter.run(20).name, States.Idle)
		end)

		T.it(
			"lit le recul d'une attaque annulée : pause, glisse, puis la suite ; un coup reçu ou le bord y met fin",
			function()
				-- Cette méthode permet de montrer un combattant dont le Coup d'élan vient d'être annulé.
				local function clashed()
					local fighter = watch()
					fighter.announce("move", "TiltForward")
					fighter.run(15)
					fighter.announce("move", nil)
					fighter.announce("rebound", "9:26")
					return fighter
				end
				local fighter = clashed()
				local view = fighter.run(1)
				T.expectEqual(view.name, States.Rebound)
				T.expectEqual(view.rebound, 26)
				T.expect(view.frozen and view.moveId == nil, "figé, coup abandonné")
				T.expectEqual(fighter.run(9).frozen, false)
				T.expectEqual(fighter.run(24).name, States.Rebound)
				T.expectEqual(fighter.run(3).name, States.Idle)
				fighter = clashed()
				fighter.run(12)
				fighter.announce("stun", "20")
				T.expectEqual(fighter.run(1).name, States.Stunned)
				T.expectEqual(fighter.run(20).name, States.Idle, "le recul ne reprend pas")
				fighter = clashed()
				fighter.run(12)
				fighter.signals.grounded, fighter.signals.base = false, States.Fall
				T.expectEqual(fighter.run(1).name, States.Fall)
			end
		)

		T.it("lit le bouclier : levé, coup bloqué, baissé, cassé", function()
			local fighter = watch()
			fighter.announce("shield", "up:50.00")
			T.expectEqual(fighter.run(5).name, States.Shield)
			fighter.announce("freeze", "9")
			fighter.announce("shield", "up:37.00:35")
			T.expectEqual(fighter.run(1).name, States.ShieldStun)
			T.expectEqual(fighter.run(33).name, States.ShieldStun, "pause, puis figement")
			T.expectEqual(fighter.run(3).name, States.Shield)
			fighter.announce("shield", nil)
			T.expectEqual(fighter.run(1).name, States.ShieldDrop)
			T.expectEqual(fighter.run(TUNING.shield.dropLag).name, States.Idle)
			fighter.announce("shield", "up:20.00")
			fighter.run(3)
			fighter.announce("shield", nil)
			fighter.signals.base = States.JumpSquat
			T.expectEqual(fighter.run(1).name, States.JumpSquat, "un saut sort du bouclier sans le baisser")
			fighter.signals.base = States.Idle
			-- Cassé : il vole, s'écrase et se relève comme mis à terre, puis il est sonné jusqu'à la fin annoncée
			fighter.announce("shield", "break:250.00:100")
			fighter.announce("down", "BreakFly:0")
			fighter.signals.grounded = false
			T.expectEqual(fighter.run(40).name, States.TumbleFall)
			fighter.signals.grounded = true
			fighter.announce("down", "BreakCrash:0")
			T.expectEqual(fighter.run(26).name, States.Crash)
			fighter.announce("down", "BreakStand:0")
			T.expectEqual(fighter.run(30).name, States.GetUp)
			fighter.announce("down", nil)
			T.expectEqual(fighter.run(1).name, States.ShieldBreak)
			T.expectEqual(fighter.run(150).name, States.ShieldBreak)
			T.expectEqual(fighter.run(5).name, States.Idle)
		end)

		T.it("lit une prise : saisie, maintien, petit coup, libération ou projection", function()
			local fighter = watch()
			fighter.announce("move", "Grab")
			T.expectEqual(fighter.run(8).name, States.Grab)
			fighter.announce("grab", "Hold")
			T.expectEqual(fighter.run(1).name, States.Hold)
			fighter.announce("move", "Pummel")
			local view = fighter.run(3)
			T.expectEqual(view.name, States.Pummel)
			T.expectEqual(view.pummelTick, 3)
			T.expectEqual(fighter.run(20).name, States.Hold)
			fighter.announce("grab", nil)
			T.expectEqual(fighter.run(1).name, States.GrabRelease)
			fighter.run(30)
			fighter.announce("grab", "Hold")
			fighter.run(5)
			fighter.announce("move", "ThrowForward")
			fighter.run(5)
			fighter.announce("grab", nil)
			view = fighter.run(1)
			T.expectEqual(view.name, States.Throw)
			T.expectEqual(view.moveId, "ThrowForward")
			local prey = watch()
			prey.announce("grab", "Held")
			T.expectEqual(prey.run(4).name, States.Held)
		end)

		T.it("lit le rebord, et l'attaque de remontée dès son annonce", function()
			local fighter = watch()
			fighter.signals.grounded = false
			fighter.signals.base = States.Fall
			fighter.announce("ledge", "Hang:60:1:-1")
			T.expectEqual(fighter.run(120).name, States.LedgeHang)
			fighter.announce("ledge", "Attack:24:1:-1")
			local view = fighter.run(10)
			T.expectEqual(view.name, States.LedgeClimb)
			T.expectEqual(view.ledgeAttack, true)
			fighter.announce("move", "LedgeAttack")
			fighter.signals.grounded = true
			T.expectEqual(fighter.run(1).moveId, "LedgeAttack")
		end)

		T.it("montre la récupération d'un coup aérien quand elle est annoncée, et seulement alors", function()
			local fighter = watch()
			fighter.announce("move", "AirNeutral")
			fighter.signals.grounded = false
			T.expectEqual(fighter.run(6).name, States.AirAttack)
			fighter.signals.grounded = true
			T.expectEqual(fighter.run(1).name, States.Idle, "atterrissage ordinaire")
			fighter.announce("move", "AirNeutral")
			fighter.signals.grounded = false
			fighter.signals.base = States.Fall
			fighter.run(6)
			-- L'annonce devance le corps affiché : il finit de tomber, puis récupère
			fighter.announce("landing", "10")
			fighter.announce("move", nil)
			T.expectEqual(fighter.run(2).name, States.Fall)
			fighter.signals.grounded = true
			fighter.signals.base = States.Idle
			T.expectEqual(fighter.run(10).name, States.AttackLand, "comptée depuis le sol")
			T.expectEqual(fighter.run(1).name, States.Idle, "finie")
			fighter.announce("landing", "10")
			T.expectEqual(fighter.run(10).name, States.AttackLand, "déjà au sol")
			T.expectEqual(fighter.run(1).name, States.Idle)
			fighter.announce("landing", "10")
			T.expectEqual(fighter.run(2).name, States.AttackLand)
			fighter.announce("landing", "0")
			T.expectEqual(fighter.run(1).name, States.Idle, "écourtée au bord")
			fighter.signals.grounded, fighter.signals.base = false, States.Fall
			fighter.announce("landing", "40")
			fighter.run(CombatConfig.LANDING_WAIT_TICKS + 1)
			fighter.signals.grounded, fighter.signals.base = true, States.Idle
			T.expectEqual(fighter.run(1).name, States.Idle, "sol jamais vu à temps : oubliée")
			fighter.announce("landing", "10")
			fighter.run(2)
			fighter.announce("move", "GroundNeutral")
			T.expectEqual(fighter.run(1).name, States.Attack, "un coup y met fin")
			local signals = { landing = "9:40", base = States.Idle, grounded = true }
			T.expectEqual(Remote.step(Remote.new(), signals, CHUD, TUNING).name, States.Idle, "pas rejouée")
		end)

		T.it("oublie la récupération d'un combattant saisi, la garde s'il monte encore à l'écran", function()
			local prey = watch()
			prey.announce("landing", "40")
			T.expectEqual(prey.run(5).name, States.AttackLand)
			prey.announce("grab", "Held")
			T.expectEqual(prey.run(1).name, States.Held)
			local fighter = watch()
			fighter.signals.grounded, fighter.signals.base = false, States.Jump
			fighter.announce("landing", "30")
			T.expectEqual(fighter.run(4).name, States.Jump)
			fighter.signals.grounded, fighter.signals.base = true, States.Idle
			T.expectEqual(fighter.run(30).name, States.AttackLand)
			T.expectEqual(fighter.run(1).name, States.Idle)
		end)

		T.it("passe à la récupération quand une esquive touche le sol", function()
			local fighter = watch()
			fighter.announce("move", "AirDodgeDirected")
			-- Annonce arrivée avant que ses pieds ne quittent le sol chez ce client : ce n'est pas un atterrissage
			T.expectEqual(fighter.run(1).name, States.AirDodge)
			fighter.signals.grounded = false
			fighter.run(10)
			fighter.signals.grounded = true
			T.expectEqual(fighter.run(1).name, States.DodgeLand)
		end)

		T.it("suit la chute impuissante et n'invente pas de coup en arrivant en cours de partie", function()
			local fighter = watch()
			fighter.signals.grounded = false
			fighter.signals.base = States.Fall
			fighter.signals.helpless = true
			T.expectEqual(fighter.run(1).name, States.Helpless)
			fighter.signals.helpless = nil
			fighter.signals.grounded = true
			fighter.signals.base = States.Idle
			T.expectEqual(fighter.run(1).name, States.AttackLand, "il se reçoit")
			T.expectEqual(fighter.run(20).name, States.Idle)
			local signals =
				{ move = "8:TiltUp", stun = "9:40", shield = "7:up:30.00", base = States.Idle, grounded = true }
			local view = Remote.step(Remote.new(), signals, CHUD, TUNING)
			T.expectEqual(view.name, States.Shield)
			signals.shield = ""
			view = Remote.step(Remote.new(), signals, CHUD, TUNING)
			T.expectEqual(view.name, States.Idle)
		end)

		T.it("déduit repos, chute et réception de ses pieds sans Animator (mannequin)", function()
			local fighter = watch()
			fighter.signals.base = nil
			T.expectEqual(fighter.run(3).name, States.Idle)
			fighter.signals.grounded = false
			T.expectEqual(fighter.run(3).name, States.Fall)
			fighter.signals.grounded = true
			T.expectEqual(fighter.run(1).name, States.Land)
			T.expectEqual(fighter.run(CHUD.movement.landingTicks + 1).name, States.Idle)
		end)

		T.it("reconnaît chaque état de déplacement à la piste de son Animator", function()
			local set = Animations[CHUD.animationSet]
			local known = Remote.movementTracks(set)
			for _, name in { "Idle", "Walk", "Run", "Skid", "JumpSquat", "Jump", "AirJump", "Fall", "FastFall", "Land" } do
				T.expectEqual(known[set.clips[name].id].state, name)
			end
			T.expectEqual(known[set.clips.JumpBack.id].backwards, true)
			T.expectEqual(known[set.clips.JumpBack.id].state, "Jump")
			T.expectEqual(known[set.clips.TurnRun.id].state, "TurnRun")
			T.expectEqual(known[set.clips.RunStart.id].state, "Dash")
			T.expectEqual(known[set.clips.LandRecover.id].state, "Idle")
			T.expectEqual(known[set.clips.LandRecover.id].via, "Land")
			T.expectEqual(known[set.clips.SkidRecover.id].via, nil, "plusieurs origines")
		end)

		T.it(
			"montre chez les autres la relance d'un demi-tour de course et un départ relancé (revue de #122)",
			function()
				local set = Animations[CHUD.animationSet]
				local known = Remote.movementTracks(set)
				local fighter, memory = watch(), Choice.newMemory()
				-- Cette méthode permet de faire jouer une piste à l'Animator de l'autre joueur, `ticks` ticks, et de rendre le dernier dessin.
				local function plays(clip: string, ticks: number): string
					local movement = known[set.clips[clip].id]
					fighter.signals.base, fighter.signals.via = movement.state, movement.via
					fighter.signals.late = movement.late
					local shown
					for _ = 1, ticks do
						shown = Choice.next(memory, fighter.run(1), SET, CHUD.movement)
					end
					return shown.track .. shown.frame
				end
				plays("Run", 20)
				T.expectEqual(plays("Skid", 15), "Skid12", "il freine")
				T.expectEqual(plays("TurnRun", 1), "RunStart1", "il repart dès que la piste arrive")
				T.expectEqual(plays("TurnRun", 9), "RunStart10")
				T.expectEqual(string.sub(plays("Run", 1), 1, 3), "Run")
				T.expectEqual(plays("RunStart", 14), "RunStart14")
				T.expectEqual(plays("Skid", 6), "Skid6")
				T.expectEqual(plays("RunStart", 1), "RunStart1", "départ relancé")
			end
		)

		T.it(
			"voit un départ relancé à la piste qui repart du début, même sans autre piste entre les deux (revue de #122)",
			function()
				local fighter, memory = watch(), Choice.newMemory()
				-- Cette méthode permet de faire passer `ticks` ticks, piste du départ à `position` secondes, et de rendre le dernier dessin.
				local function at(position: number, ticks: number): string
					fighter.signals.position = position
					local shown
					for _ = 1, ticks do
						shown = Choice.next(memory, fighter.run(1), SET, CHUD.movement)
					end
					return shown.track .. shown.frame
				end
				fighter.signals.base = States.Dash
				T.expectEqual(at(0.02, 4), "RunStart4")
				at(0.12, 8)
				T.expectEqual(at(0.22, 6), "Skid4")
				-- Image de rendu lente : la même lecture vaut pour 4 ticks, le dessin ne repart qu'une fois
				T.expectEqual(at(0.03, 4), "RunStart4", "relancé")
				T.expectEqual(at(0.09, 4), "RunStart8")
				-- Une autre piste, ou aucune position lue : rien à relancer
				fighter.signals.base = States.Skid
				T.expectEqual(at(0.01, 2), "Skid2")
				fighter.signals.position = nil
				T.expectEqual(Choice.next(memory, fighter.run(1), SET, CHUD.movement).frame, 3)
			end
		)

		T.it("montre un demi-tour en course dont le freinage est passé entre deux images", function()
			local fighter = watch()
			fighter.signals.base = States.Run
			fighter.run(30)
			fighter.signals.via = States.Skid
			T.expectEqual(fighter.run(1).name, States.Skid)
			T.expectEqual(fighter.run(1).name, States.Run)
			T.expectEqual(fighter.run(20).name, States.Run)
			-- Freinage vu : il n'est pas rejoué
			fighter.signals.via = nil
			fighter.signals.base = States.Skid
			fighter.run(5)
			fighter.signals.base, fighter.signals.via = States.Idle, States.Skid
			T.expectEqual(fighter.run(1).name, States.Idle)
		end)
	end)

	T.describe("Mêmes dessins des deux côtés", function()
		-- Cette méthode permet de jouer un coup chez celui qui le simule et chez celui qui le regarde, et de compter les
		-- ticks où ils montrent un autre dessin.
		local function compare(press: { [string]: any }, chargeTicks: number): (number, number)
			local state = Fighter.newState(0, stage.spawnPoints[1].y, 1, CHUD, stage, TUNING)
			local fighter = watch()
			local mine, theirs = Choice.newMemory(), Choice.newMemory()
			local announcedSeq, released = state.moveSeq, true
			local differences, total = 0, 0
			for tick = 1, 100 do
				local input =
					{ moveX = 0, run = false, jump = false, down = false, up = false, attack = false, shield = false }
				if tick <= math.max(chargeTicks, 1) then
					for key, value in press do
						input[key] = value
					end
				end
				state = Fighter.step(state, input, CHUD, stage, TUNING)
				if state.moveId and state.moveSeq ~= announcedSeq then
					announcedSeq = state.moveSeq
					local chargeable = CHUD.moves[state.moveId].chargeable
					fighter.announce("move", state.moveId .. (if chargeable then ":Charge" else ""))
					released = not chargeable
				end
				if state.moveId and not released and not state.charging then
					fighter.announce("move", state.moveId)
					released = true
				end
				local a = Choice.next(mine, Choice.viewOf(state), SET, CHUD.movement)
				local b = Choice.next(theirs, fighter.run(1), SET, CHUD.movement)
				total += 1
				if Choice.poseOf(SET, a) ~= Choice.poseOf(SET, b) then
					differences += 1
				end
			end
			return differences, total
		end

		T.it("sur un coup simple, un smash chargé et le Truth Nuke, à deux ticks près par changement", function()
			local cases = {
				{ { attack = true }, 1 },
				{ { attack = true, up = true, tapUp = true }, 1 },
				{ { attack = true, up = true, tapUp = true }, 40 },
				{ { special = true }, 1 },
				{ { special = true, down = true }, 1 },
			}
			for index, case in cases do
				local differences, total = compare(case[1], case[2])
				T.expect(
					total == 100 and differences <= 6,
					"cas " .. index .. " : " .. differences .. " ticks différents"
				)
			end
		end)
	end)
end
