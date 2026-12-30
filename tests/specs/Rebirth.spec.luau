-- Vérifie la réapparition sur un socle (issue #124) : descente, moment où l'on peut agir, ce qui fait quitter le socle, protection
-- accordée par le serveur (issue #93), colonnes de plusieurs combattants, caméra et gestes montrés.
return function(T, Loader)
	local loader = Loader.new()
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local Rebirth = loader:require("src/shared/Combat/Rebirth")
	local CONFIG = loader:require("src/shared/RebirthConfig")
	local Characters = loader:require("src/shared/Characters")
	local ReferenceScale = loader:require("src/shared/ReferenceScale")
	local Gesture = loader:require("src/shared/Combat/Gesture")
	local Choice = loader:require("src/shared/Drawn/Choice")
	local TUNING = loader:require("src/shared/CombatConfig").TUNING
	local INVULNERABLE = loader:require("src/shared/CombatConfig").RESPAWN_INVULNERABILITY
	local STAGE = loader:require("src/shared/Stages").Main
	local NOVICE, CHUD = Characters.Novice, Characters.Chud
	local States = Fighter.States
	local TOP, HALO = STAGE.blastZone.top, STAGE.rebirthPoint.y

	-- Cette méthode permet de donner des entrées neutres, sauf celles que le test demande.
	local function keys(changes: { [string]: any }?)
		local input = { moveX = 0, run = false, jump = false, down = false }
		for name, value in changes or {} do
			input[name] = value
		end
		return input
	end

	-- Cette méthode permet de simuler `ticks` ticks avec les mêmes entrées.
	local function run(state, ticks: number, input: any?, character: any?)
		for _ = 1, ticks do
			state = Fighter.step(state, input or keys(), character or NOVICE, STAGE)
		end
		return state
	end

	-- Cette méthode permet de donner un combattant debout sur son socle, prêt à agir.
	local function ready(character: any?)
		local fighter = character or NOVICE
		return run(Fighter.newRebirth(0, -1, fighter, STAGE), CONFIG.READY_TICK, nil, fighter)
	end

	T.describe("Réapparition : descente", function()
		T.it("part du haut des limites et ralentit jusqu'au point de retour, en 90 ticks", function()
			local state = Fighter.newRebirth(0, -1, NOVICE, STAGE)
			T.expectEqual(state.body.y, TOP)
			T.expectEqual(state.body.facing, -1)
			-- Hauteurs de la référence, en unités : 8 300, puis le carré de ce qui reste de la descente, jusqu'à 2 526
			for tick = 1, 100 do
				state = run(state, 1)
				local left = math.max(90 - tick, 0)
				local units = 2526 + (8300 - 2526) / 8100 * left * left
				T.expectNear(state.body.y, ReferenceScale.length(units), 1e-6, "tick " .. tick)
			end
			T.expectNear(state.body.y, HALO, 1e-9)
			T.expectEqual(state.body.x, 0)
		end)

		T.it("donne au réseau la vitesse du socle", function()
			local before = run(Fighter.newRebirth(0, 1, NOVICE, STAGE), 20)
			local after = run(before, 1)
			T.expectNear(after.body.vy, (after.body.y - before.body.y) * 60, 1e-6)
		end)

		T.it("couché jusqu'au tick 75, relevé jusqu'au 105, puis debout", function()
			local state = Fighter.newRebirth(0, 1, NOVICE, STAGE)
			for tick = 1, 120 do
				state = run(state, 1)
				local expected = if tick <= 75
					then States.RebirthDown
					elseif tick <= 105 then States.RebirthStand
					else States.RebirthWait
				T.expectEqual(state.name, expected, "tick " .. tick)
			end
		end)
	end)

	T.describe("Réapparition : quitter le socle", function()
		local ACTIONS = {
			marche = { moveX = 1 },
			saut = { jump = true },
			bas = { down = true },
			attaque = { attack = true },
			saisie = { grab = true },
			bouclier = { shield = true },
			special = { special = true },
		}

		T.it("rien ne l'en fait partir avant qu'il soit debout", function()
			for name, action in ACTIONS do
				local state = Fighter.newRebirth(0, 1, NOVICE, STAGE)
				for _ = 1, CONFIG.READY_TICK do
					state = Fighter.step(state, keys(action), NOVICE, STAGE)
				end
				T.expectEqual(state.rebirthTick, CONFIG.READY_TICK, name)
			end
		end)

		T.it("debout, chaque action le fait tomber, son saut en l'air intact", function()
			for _, character in { NOVICE, CHUD } do
				for name, action in ACTIONS do
					local state = run(ready(character), 1, keys(action), character)
					T.expectEqual(state.rebirthTick, nil, name)
					T.expectEqual(state.name, States.Fall, name)
					T.expectEqual(state.body.airJumpsLeft, character.movement.airJumps, name)
					T.expectNear(state.body.y, HALO, 1e-9, name)
				end
			end
		end)

		T.it("une direction tenue pendant qu'il se relève le fait partir dès qu'il est debout", function()
			local state = run(Fighter.newRebirth(0, 1, NOVICE, STAGE), CONFIG.READY_TICK, keys({ moveX = -1 }))
			T.expectEqual(state.rebirthTick, CONFIG.READY_TICK)
			T.expectEqual(run(state, 1, keys({ moveX = -1 })).rebirthTick, nil)
		end)

		T.it("une touche tenue depuis la descente ne compte pas comme un appui", function()
			local held = keys({ attack = true, jump = true, special = true, grab = true })
			local state = run(Fighter.newRebirth(0, 1, NOVICE, STAGE), CONFIG.READY_TICK + 20, held)
			T.expect(state.rebirthTick ~= nil)
		end)

		T.it("le saut et l'attaque qui le font partir sont perdus, un spécial sort en l'air", function()
			local jumped = run(run(ready(), 1, keys({ jump = true })), 1, keys({ jump = true }))
			T.expect(jumped.body.vy < 0, "il tombe")
			local struck = run(run(ready(), 1, keys({ attack = true })), 5, keys({ attack = true }))
			T.expectEqual(struck.moveId, nil)
			local special =
				run(run(ready(), 1, keys({ special = true, up = true })), 1, keys({ special = true, up = true }))
			T.expectEqual(special.moveId, "SpecialUp")
		end)

		T.it("sans rien faire, le socle disparaît au tick 390 ; il se pose ensuite sur la plateforme haute", function()
			local state = run(Fighter.newRebirth(0, 1, NOVICE, STAGE), 389)
			T.expectEqual(state.rebirthTick, 389)
			state = run(state, 1)
			T.expectEqual(state.rebirthTick, nil)
			state = run(state, 120)
			T.expect(state.body.grounded)
			T.expectNear(state.body.y, STAGE.platforms[4].rect.top, 1e-6)
		end)

		T.it("touché sans protection (client resté muet), il en tombe", function()
			local Ejection = loader:require("src/shared/Combat/Ejection")
			local launch = Ejection.launch({ force = 80, angle = 45, direction = 1 }, false, 4)
			local state = Fighter.applyHit(run(Fighter.newRebirth(0, 1, NOVICE, STAGE), 20), launch, TUNING)
			T.expectEqual(state.rebirthTick, nil)
			T.expect(run(state, 6).hitstun > 0)
		end)
	end)

	T.describe("Réapparition : protection jugée par le serveur", function()
		local STAY = CONFIG.MAX_TICKS / 60

		T.it("court depuis la prise en main, pas depuis l'apparition", function()
			local guard = Rebirth.newGuard(0, 100)
			Rebirth.drive(guard, 103.7)
			T.expectNear(guard.protectedUntil, 103.7 + STAY + CONFIG.NETWORK_MARGIN + CONFIG.EVICTION_GRACE, 1e-9)
			Rebirth.leave(guard, 106)
			T.expectNear(guard.protectedUntil, 106 + INVULNERABLE, 1e-9)
		end)

		T.it("un client qui n'annonce rien n'est plus protégé après le plafond, ni s'il pilote ensuite", function()
			local guard = Rebirth.newGuard(0, 100)
			T.expectNear(guard.protectedUntil, 100 + CONFIG.DRIVE_GRACE, 1e-9)
			Rebirth.drive(guard, 100 + CONFIG.DRIVE_GRACE + 0.1)
			Rebirth.leave(guard, 100 + CONFIG.DRIVE_GRACE + 3)
			T.expectNear(guard.protectedUntil, 100 + CONFIG.DRIVE_GRACE, 1e-9)
		end)

		T.it("répéter une annonce ne prolonge rien", function()
			local guard = Rebirth.newGuard(0, 100)
			Rebirth.drive(guard, 101)
			local first = guard.protectedUntil
			Rebirth.drive(guard, 105)
			T.expectEqual(guard.protectedUntil, first)
			Rebirth.leave(guard, 105)
			Rebirth.leave(guard, 106)
			T.expectNear(guard.protectedUntil, 105 + INVULNERABLE, 1e-9)
		end)

		T.it("suit le trajet du socle, son bord compris, à la tolérance près", function()
			local guard = Rebirth.newGuard(0, 100)
			T.expectEqual(Rebirth.onPath(guard, STAGE, 0, TOP + 0.01), true, "bord même des limites")
			T.expectEqual(Rebirth.onPath(guard, STAGE, 0.2, HALO), true, "posé")
			T.expectEqual(Rebirth.onPath(guard, STAGE, 5, HALO), false, "de côté")
			T.expectEqual(Rebirth.onPath(guard, STAGE, 0, HALO - 5), false, "en dessous")
			T.expectEqual(Rebirth.onPath(guard, STAGE, 0, TOP + 5), false, "au-dessus")
		end)

		T.it("un client en retard est prévenu, puis perd son socle s'il n'obéit pas", function()
			local guard = Rebirth.newGuard(0, 100)
			T.expectEqual(Rebirth.isOverdue(guard, 200), false, "pas encore piloté")
			Rebirth.drive(guard, 100)
			local overdue = 100 + STAY + CONFIG.NETWORK_MARGIN
			T.expectEqual(Rebirth.isOverdue(guard, overdue - 0.01), false)
			T.expectEqual(Rebirth.isOverdue(guard, overdue + 0.01), true)
			T.expectEqual(Rebirth.isOver(guard, overdue + CONFIG.EVICTION_GRACE - 0.01), false)
			T.expectEqual(Rebirth.isOver(guard, overdue + CONFIG.EVICTION_GRACE + 0.01), true)
		end)

		T.it("mis dehors par le serveur à tout moment, il tombe de là où il est, son saut intact", function()
			local lying = run(Fighter.newRebirth(0, 1, NOVICE, STAGE), 40)
			local state = Fighter.leaveRebirth(lying)
			T.expectEqual(state.rebirthTick, nil)
			T.expectEqual(state.body.y, lying.body.y)
			T.expectEqual(state.body.airJumpsLeft, NOVICE.movement.airJumps)
			T.expect(run(state, 5).body.y < lying.body.y)
		end)
	end)

	T.describe("Réapparition : plusieurs à la fois", function()
		T.it("donne à chacun la première colonne libre, dans l'ordre de la référence", function()
			local columns = { 0, -1000, 1000, -2000 }
			local taken = {}
			for index, units in columns do
				local rank = Rebirth.freeRank(taken)
				T.expectEqual(rank, index)
				taken[rank] = true
				T.expectNear(Rebirth.column(STAGE, rank), ReferenceScale.length(units), 1e-9)
			end
			taken[2] = nil
			T.expectEqual(Rebirth.freeRank(taken), 2)
			T.expectEqual(Rebirth.column(STAGE, 5), Rebirth.column(STAGE, 1), "au-delà de quatre")
		end)
	end)

	T.describe("Réapparition : ce qui se voit", function()
		T.it("prend le geste allongé sur le ventre, puis le relevé entier, puis le repos", function()
			local memory = Gesture.newMemory()
			local state = Fighter.newRebirth(0, 1, NOVICE, STAGE)
			T.expectEqual(Gesture.ofState(state, memory, TUNING).key, States.Downed)
			state = run(state, 76)
			local moment = Gesture.ofState(state, memory, TUNING)
			T.expectEqual(moment.key, States.GetUp)
			T.expectEqual(moment.tick, 1)
			T.expectEqual(moment.duration, 30)
			T.expectEqual(moment.flags.prone, true)
			state = run(state, 30)
			T.expectEqual(Gesture.ofRebirth(state.rebirthTick), nil)
		end)

		T.it("un personnage dessiné est allongé, puis au repos, jamais en chute", function()
			local set = loader:require("src/shared/Drawings")[CHUD.drawings]
			local memory = Choice.newMemory()
			local state = Fighter.newRebirth(0, 1, CHUD, STAGE)
			for tick = 1, 200 do
				state = run(state, 1, nil, CHUD)
				local shown = Choice.next(memory, Choice.viewOf(state), set, CHUD.movement)
				T.expect(shown.track ~= "Fall", "tick " .. tick)
				T.expectEqual(shown.drop ~= nil, tick <= 83, "couché au tick " .. tick)
			end
		end)

		T.it("la caméra le serre à 0,6 fois ses marges", function()
			local CameraFraming = loader:require("src/shared/CameraFraming")
			local CameraConfig = loader:require("src/shared/CameraConfig")
			local other = { x = -40, y = 3, facing = -1, resting = false }
			-- Cette méthode permet de lire la place gardée devant le regard du combattant lorsque ses marges sont multipliées.
			local function left(scale: number?)
				local subject = { x = 0, y = HALO + 2.9, facing = 1, resting = false, scale = scale }
				local frame = CameraFraming.computeTarget({ subject, other }, STAGE.cameraBounds, 1, CameraConfig)
				return frame.x + frame.halfHeight
			end
			local ahead = CameraConfig.MARGIN_AHEAD * CameraConfig.MARGIN_BY_COUNT[2]
			T.expectNear(left(nil), ahead, 1e-6)
			T.expectNear(left(0.6), ahead * 0.6, 1e-6)
		end)

		T.it("le stage du jeu porte un point de retour valide", function()
			local StageGeometry = loader:require("src/shared/StageGeometry")
			T.expectEqual(#StageGeometry.validate(STAGE), 0)
			local wrong = table.clone(STAGE)
			wrong.rebirthPoint = { x = 0, y = 5 }
			T.expectEqual(#StageGeometry.validate(wrong), 3, "sous trois plateformes")
			wrong.rebirthPoint = { x = 0, y = STAGE.cameraBounds.top + 1 }
			T.expectEqual(#StageGeometry.validate(wrong), 1, "hors du suivi de la caméra")
		end)
	end)
end
