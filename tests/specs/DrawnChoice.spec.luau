-- Vérifie le choix du dessin d'un personnage dessiné (Shared.Drawn.Choice), avec les vraies données du Chud : piste et image
-- de chaque état, images tenues, pièces montrées selon la charge, explosion, et cohérence des données cuites.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local Choice = loader:require("src/shared/Drawn/Choice")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Downed = loader:require("src/shared/Combat/Downed")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Drawings = loader:require("src/shared/Drawings")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local LedgeConfig = loader:require("src/shared/LedgeConfig")
	local Placement = loader:require("src/shared/Drawn/Placement")

	local CHUD, SET = Characters.Chud, Drawings.Chud
	local States = Fighter.States

	-- Cette méthode permet de décrire ce que fait un combattant lorsqu'un test n'en précise qu'une partie.
	local function view(name: string, changes: { [string]: any }?)
		local result = {
			name = name,
			grounded = true,
			moveId = nil,
			moveTick = 1,
			charge = 0,
			charging = false,
			riposting = false,
			pummelTick = 0,
			frozen = false,
			hitstun = 0,
			ledgeAttack = false,
			backwards = false,
		}
		for key, value in changes or {} do
			result[key] = value
		end
		return result
	end

	-- Cette méthode permet de rester `ticks` ticks dans un état et de rendre le dernier dessin choisi.
	local function hold(memory, ticks: number, name: string, changes: { [string]: any }?)
		local shown
		for _ = 1, ticks do
			shown = Choice.next(memory, view(name, changes), SET, CHUD.movement)
		end
		return shown
	end

	-- Cette méthode permet de comparer un dessin choisi à celui attendu.
	local function expectShown(shown, track: string, frame: number)
		T.expectEqual(shown.track .. ":" .. shown.frame, track .. ":" .. frame)
	end

	T.describe("Choix du dessin", function()
		T.it("montre l'attaque de relevé derrière lui en miroir, puis devant lui (#128)", function()
			local move = CHUD.moves.GetUpAttack
			local memory = Choice.newMemory()
			for tick, mirrored in { [20] = true, [21] = true, [25] = false, [26] = false } do
				local x = Hitboxes.center(move.hitboxes[if tick <= 21 then 1 else 2], tick)
				T.expectEqual(x < 0, mirrored, "la zone est de ce côté au tick " .. tick)
				local shown =
					Choice.next(memory, view(States.Attack, { moveId = move.id, moveTick = tick }), SET, CHUD.movement)
				expectShown(shown, "GetUpAttack", tick)
				T.expectEqual(shown.mirrored, mirrored, "tick " .. tick)
			end
			local other = view(States.Attack, { moveId = "LedgeAttack", moveTick = 5 })
			T.expectEqual(Choice.next(memory, other, SET, CHUD.movement).mirrored, false, "les autres coups, jamais")
		end)

		T.it(
			"fait tourner sa proie là où elle frappe : en miroir derrière lui, l'hameçon dans la zone (#128)",
			function()
				local move = CHUD.moves.ThrowBack
				local memory = Choice.newMemory()
				for tick = 1, Moves.duration(move) - 1 do
					local seen = view(States.Throw, { moveId = move.id, moveTick = tick })
					local shown = Choice.next(memory, seen, SET, CHUD.movement)
					expectShown(shown, "ThrowBack", tick)
					local index = Moves.activeHitboxes(move, tick)[1]
					local forward, height = Choice.hookOf(SET, shown)
					if index then
						local zone = move.hitboxes[index]
						T.expectEqual(shown.mirrored, zone.x < 0, "côté au tick " .. tick)
						local gap = math.sqrt((forward - zone.x) ^ 2 + (height - zone.y) ^ 2)
						T.expect(gap < zone.radius + 0.6, string.format("tick %d : à %.1f stud", tick, gap))
					elseif tick < 18 then
						T.expectEqual(forward, SET.hook[1], "au point habituel")
					end
					T.expectEqual(
						Choice.preySide(shown, CHUD.moves),
						if tick > move.startup then -1 else 1,
						"tick " .. tick
					)
				end
			end
		)

		T.it("avance d'une image par tick, boucle, et tient la dernière image d'une piste finie", function()
			local memory = Choice.newMemory()
			local length = #SET.tracks.Fall.frames
			expectShown(hold(memory, 1, States.Fall), "Fall", 1)
			expectShown(hold(memory, length - 1, States.Fall), "Fall", length)
			expectShown(hold(memory, 1, States.Fall), "Fall", 1)
			local last = #SET.tracks.Skid.frames
			expectShown(hold(memory, last + 40, States.Skid), "Skid", last)
		end)

		T.it("ne bouge pas pendant un arrêt sur image", function()
			local memory = Choice.newMemory()
			hold(memory, 5, States.Run)
			local before = hold(memory, 1, States.Run)
			local after = hold(memory, 12, States.Run, { frozen = true })
			expectShown(after, before.track, before.frame)
		end)

		T.it("passe par la piste d'entrée selon l'état d'origine", function()
			local memory = Choice.newMemory()
			hold(memory, 10, States.Idle)
			expectShown(hold(memory, 1, States.Run), "RunStart", 1)
			expectShown(hold(memory, #SET.tracks.RunStart.frames, States.Run), "Run", 1)
			hold(memory, 3, States.LedgeHang)
			expectShown(hold(Choice.newMemory(), 1, States.LedgeHang), "LedgeCatch", 1)
			-- Un coup aérien reçu par le sol mène au repos comme une réception
			memory = Choice.newMemory()
			hold(memory, 4, States.AttackLand)
			expectShown(hold(memory, 1, States.Idle), "LandRecover", 1)
		end)

		T.it("fixe le sens d'un saut au décollage", function()
			local memory = Choice.newMemory()
			expectShown(hold(memory, 1, States.Jump, { backwards = true, grounded = false }), "JumpBack", 1)
			expectShown(hold(memory, 1, States.Jump, { grounded = false }), "JumpBack", 2)
			expectShown(hold(memory, 1, States.AirJump, { grounded = false }), "AirJump", 1)
		end)

		T.it("suit le tick du coup, la charge du smash, puis la frappe à cette charge", function()
			local memory = Choice.newMemory()
			local charging = { moveId = "SmashForward", charging = true, charge = 40 }
			expectShown(hold(memory, 1, States.Attack, charging), "SmashForwardCharge", 40)
			local shown = hold(memory, 1, States.Attack, { moveId = "SmashForward", charge = 40, moveTick = 17 })
			expectShown(shown, "SmashForward", 17)
			T.expectEqual(shown.charge, 39)
			expectShown(hold(memory, 1, States.Idle), "Idle", 1)
			expectShown(hold(memory, 1, States.Roll, { moveId = "DodgeRoll", moveTick = 9 }), "Roll", 9)
			local counter = { moveId = "SpecialDown", moveTick = 7 }
			expectShown(hold(memory, 1, States.Attack, counter), "CounterStance", 7)
			counter.riposting = true
			expectShown(hold(memory, 1, States.Attack, counter), "CounterHit", 7)
		end)

		T.it("tient le dessin d'un coup à son dernier tick, sans rien intercaler avant la suite", function()
			local memory = Choice.newMemory()
			hold(memory, 1, States.AirAttack, { moveId = "SpecialUp", moveTick = 33, grounded = false })
			expectShown(hold(memory, 1, States.AirAttack, { grounded = false }), "SpecialUp", 33)
			expectShown(hold(memory, 1, States.Helpless, { grounded = false }), "Helpless", 1)
		end)

		T.it("distingue petit et gros coup reçu, et continue la réaction au sol", function()
			local memory = Choice.newMemory()
			expectShown(hold(memory, 1, States.Tumble, { hitstun = 22 }), "HitLight", 1)
			memory = Choice.newMemory()
			expectShown(hold(memory, 1, States.Tumble, { hitstun = 40 }), "HitHeavy", 1)
			expectShown(hold(memory, 1, States.Stunned, { hitstun = 39 }), "HitHeavy", 2)
			memory = Choice.newMemory()
			expectShown(hold(memory, 17, States.Tumble, { hitstun = 40, grounded = false }), "Tumble", 1)
		end)

		T.it("étire le dessin d'une prise lâchée sur la durée du recul, sans bouger pendant la pause", function()
			local length = #SET.tracks.GrabRelease.frames
			for _, ticks in { 9, 34, 45 } do
				local memory = Choice.newMemory()
				expectShown(hold(memory, 8, States.Rebound, { frozen = true, rebound = ticks }), "GrabRelease", 1)
				local shown = hold(memory, ticks - 1, States.Rebound, { rebound = ticks })
				T.expectEqual(shown.track, "GrabRelease")
				T.expect(shown.frame >= length - 1, ticks .. " ticks : fini à l'image " .. shown.frame)
				expectShown(hold(memory, 1, States.Idle), "Idle", 1)
			end
		end)

		T.it("fait tenir toute la montée dans celle, plus courte, de l'attaque du rebord", function()
			local ticks = LedgeConfig.LEDGE.attackClimbTicks
			local shown = hold(Choice.newMemory(), ticks, States.LedgeClimb, { ledgeAttack = true })
			T.expect(shown.frame >= #SET.tracks.LedgeClimb.frames - 1, "montée coupée à l'image " .. shown.frame)
		end)

		T.it("montre départ, demi-tours et freinage avec les dessins existants (issue #117)", function()
			-- Cette méthode permet d'enchaîner des états (nom, ticks) et de relever la piste au dernier tick de chacun.
			local function follow(steps: { { any } }): string
				local memory, tracks = Choice.newMemory(), {}
				for _, step in steps do
					local shown = hold(memory, step[2], step[1], {})
					table.insert(tracks, shown.track .. shown.frame)
				end
				return table.concat(tracks, " ")
			end
			T.expectEqual(follow({ { "Idle", 3 }, { "Dash", 13 }, { "Run", 1 } }), "Idle4 RunStart13 Run1")
			-- Allé à son terme : il se retient, puis se redresse
			T.expectEqual(follow({ { "Dash", 22 }, { "Idle", 2 } }), "Skid8 SkidRecover2")
			T.expectEqual(follow({ { "Dash", 5 }, { "Turn", 5 }, { "Dash", 2 } }), "RunStart5 Skid5 RunStart2")
			T.expectEqual(follow({ { "Idle", 5 }, { "Turn", 11 } }), "Idle6 Idle1")
			T.expectEqual(follow({ { "Dash", 13 }, { "Run", 9 }, { "TurnRun", 16 } }), "RunStart13 Run9 Skid12")
			T.expectEqual(
				follow({ { "Dash", 13 }, { "Run", 9 }, { "TurnRun", 22 }, { "Run", 1 } }),
				"RunStart13 Run9 RunStart6 Run1"
			)
			T.expectEqual(
				follow({ { "Dash", 13 }, { "Run", 9 }, { "Skid", 23 }, { "Idle", 1 } }),
				"RunStart13 Run9 Skid12 SkidRecover1"
			)
		end)

		T.it("rejoue le départ relancé avant la fin du précédent (revue de #122)", function()
			local stage = select(2, next(loader:require("src/shared/Stages")))
			local neutral = { moveX = 0, run = true, jump = false, down = false }
			local right = { moveX = 1, run = true, jump = false, down = false }
			local state = Fighter.newState(0, stage.platforms[1].rect.top, 1, CHUD, stage)
			local memory, shown, restarted = Choice.newMemory(), nil, false
			for tick = 0, 30 do
				-- Départ au tick 1, lâché ; nouvel appui au 21e tick de ce départ
				state = Fighter.step(state, if tick == 1 or tick == 21 then right else neutral, CHUD, stage)
				shown = Choice.next(memory, Choice.viewOf(state), SET, CHUD.movement)
				if tick == 20 then
					T.expectEqual(shown.track, "Skid", "fin du premier départ")
				elseif tick >= 21 then
					T.expectEqual(state.name, "Dash")
					expectShown(shown, "RunStart", tick - 20)
					restarted = true
				end
			end
			T.expect(restarted)
		end)

		T.it("tire des stats le tick où un départ ou un demi-tour de course passe à son second dessin", function()
			local stats = table.clone(CHUD.movement)
			stats.dashTicks, stats.turnRunFlipTick = 5, 8
			for name, split in { Dash = 5, TurnRun = 7 } do
				local memory, tracks = Choice.newMemory(), {}
				for tick = 1, split + 1 do
					tracks[tick] = Choice.next(memory, view(name), SET, stats).track
				end
				T.expect(tracks[split] ~= tracks[split + 1], name)
				T.expectEqual(tracks[split], tracks[1], name)
			end
		end)

		T.it("donne un dessin à chaque état et à chaque coup du kit", function()
			for _, name in States do
				local shown = hold(Choice.newMemory(), 3, name, { pummelTick = 3 })
				T.expect(SET.poses[Choice.poseOf(SET, shown)] ~= nil, name)
				local ownTrack = name ~= States.Attack and name ~= States.AirAttack and name ~= States.Throw
				-- Mis à terre (issue #103) : dessins provisoires, empruntés
				local moving = name == States.Dash or name == States.Turn or name == States.TurnRun
				local borrowed = name == States.Grab or name == States.Rebound or moving or Downed.States[name] ~= nil
				-- Sur son socle (issue #124) : Choice.onRebirth donne un de ces états-là
				borrowed = borrowed or string.find(name, "^Rebirth") ~= nil
				if Downed.States[name] then
					T.expect(shown.track ~= "Idle", name .. " : debout")
				end
				T.expect(not ownTrack or SET.tracks[name] ~= nil or borrowed, name .. " : sans piste")
			end
			for slot in CHUD.moves do
				local shown = hold(Choice.newMemory(), 1, States.Attack, { moveId = slot })
				T.expect(shown.track ~= "Idle", slot .. " : sans piste")
			end
		end)
	end)

	T.describe("Pièces montrées", function()
		-- Cette méthode permet de lister les paliers montrés à une charge, parmi ceux d'un accessoire.
		local function levels(charge: number?, prefix: string): string
			local names = {}
			for _, level in SET.chargeLevels do
				local shown = { track = "SmashForward", frame = 17, charge = charge }
				if string.find(level.part, "^" .. prefix) and Choice.isVisible(SET, level.part, shown, false) then
					table.insert(names, level.part)
				end
			end
			return table.concat(names, " ")
		end

		T.it("montre les étages atteints par la charge", function()
			T.expectEqual(levels(0, "Chips"), "ChipsA")
			T.expectEqual(levels(29, "Chips"), "ChipsA ChipsB")
			T.expectEqual(levels(CombatConfig.SMASH_CHARGE_MAX_TICKS - 1, "Chips"), "ChipsA ChipsB ChipsC ChipsD")
			T.expectEqual(levels(29, "Surge"), "Surge")
			T.expectEqual(levels(30, "Surge"), "SurgeFull")
			T.expectEqual(levels(nil, "Chips"), "ChipsA ChipsB ChipsC ChipsD", "pendant la charge, le dessin décide")
		end)

		T.it("ne montre l'hameçon de la proie que si un hameçon la tient", function()
			local shown = { track = "Held", frame = 1 }
			T.expectEqual(Choice.isVisible(SET, SET.hookPart, shown, true), true)
			T.expectEqual(Choice.isVisible(SET, SET.hookPart, shown, false), false)
			T.expectEqual(Choice.isVisible(SET, "Head", shown, false), true)
		end)

		T.it("enchaîne les dessins de l'explosion, titre compris, puis finit", function()
			local name, titled = Choice.blastAt(SET.objects, 0)
			T.expectEqual(name, "Blast1")
			T.expectEqual(titled, false)
			name, titled = Choice.blastAt(SET.objects, 20)
			T.expectEqual(name, "Blast4")
			T.expectEqual(titled, true)
			T.expectEqual((Choice.blastAt(SET.objects, 45)), nil)
		end)
	end)

	T.describe("Données cuites du Chud", function()
		T.it("ne citent que des pièces et des dessins qui existent, chacune publiée", function()
			local owners, free = {}, {}
			for _, piece in SET.pieces do
				(if piece.free then free else owners)[piece.owner] = true
				T.expect(SET.meshes[piece.name] ~= nil, piece.name .. " : pas de maillage publié")
			end
			for index, pose in SET.poses do
				for owner in pose do
					T.expect(owners[owner], "dessin " .. index .. " : pièce inconnue " .. owner)
				end
			end
			for name, track in SET.tracks do
				for _, number in track.frames do
					T.expect(SET.poses[number] ~= nil, name .. " : dessin " .. number .. " absent")
				end
			end
			for _, level in SET.chargeLevels do
				T.expect(owners[level.part], level.part)
			end
			T.expect(owners[SET.hookPart], SET.hookPart)
			T.expect(free[SET.objects.bomb] and free[SET.objects.title.part], "bombe et titre")
			for _, step in SET.objects.blast do
				T.expect(free[step.part], step.part)
			end
		end)

		T.it("garde le personnage dans son plan et debout sur ses pieds", function()
			local pose = SET.poses[SET.tracks.Idle.frames[1]]
			local lowest, highest = math.huge, -math.huge
			for _, piece in SET.pieces do
				local at = Placement.piece(pose, piece)
				if at then
					T.expect(math.abs(at.Position.X) < 0.3, piece.name)
					lowest, highest = math.min(lowest, at.Position.Y), math.max(highest, at.Position.Y)
				end
			end
			T.expect(lowest > 0 and lowest < 0.5, "pieds à " .. lowest)
			T.expect(highest > 3 and highest < 5.4, "tête à " .. highest)
		end)
	end)

	T.describe("Placement", function()
		T.it("pâlit et réduit l'ombre avec la hauteur, l'efface dans le vide", function()
			local ground, solid = Placement.shadow(0)
			local high, pale = Placement.shadow(12)
			T.expectEqual(ground, 1)
			T.expect(high < ground and pale > solid, "plus petite et plus pâle")
			T.expectEqual((Placement.shadow(math.huge)), nil)
		end)

		T.it("allonge un accessoire depuis sa prise, sans déplacer ni déformer le reste (#144)", function()
			local piece = { name = "Fil", owner = "Fil", center = { 0, 3, -1.5 }, half = { 0.06, 0.5, 1.5 } }
			-- Cette méthode permet de donner jusqu'où vont les deux bouts de la pièce, comptés vers l'avant : le bout libre, puis celui qu'il tient.
			local function ends(pose): (number, number)
				local at = Placement.piece(pose, piece) :: CFrame
				local half = piece.half[3] * Placement.stretch(pose, piece)
				return -(at * Vector3.new(0, 0, -half)).Z, -(at * Vector3.new(0, 0, half)).Z
			end
			local tip, grip = ends({ Fil = { 0, 0, 0 } })
			local far, held = ends({ Fil = { 0, 0, 0, 1.5 } })
			T.expectNear(held, grip, 1e-5, "la prise ne bouge pas")
			T.expectNear(far - held, (tip - grip) * 1.5, 1e-5)
			-- Dans les vrais dessins, seuls des accessoires s'allongent
			for _, pose in SET.poses do
				for owner, at in pose do
					T.expect(at[4] == nil or string.find(owner, "^Crash") ~= nil, owner .. " allongé")
				end
			end
		end)

		T.it("amène la poitrine de la proie sur l'hameçon, quelle que soit sa bascule", function()
			for _, lean in { 0, 25, 50 } do
				local hips = Placement.hang(0.26, 2.92, lean)
				-- Poitrine, depuis les hanches (le rig regarde vers -Z), puis hauteur des hanches debout
				local chest = hips * Vector3.new(0, 1.1, -0.5)
				T.expectNear(-chest.Z, 0.26, 1e-4, "avance")
				T.expectNear(chest.Y + 2, 2.92, 1e-4, "hauteur")
			end
		end)
	end)
end
