-- Vérifie les coups au sol, les smashes et les prises tirés de la référence (issue #128) : durées, dégâts, avance du corps et portée de chaque coup, tels
-- que le relevé les donne (docs/combat.md, « Zones posées sur les membres »), et ce qui en dépend dans les règles.
return function(T, Loader)
	local loader = Loader.new()
	local BodyPose = loader:require("src/shared/Combat/BodyPose")
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local DownConfig = loader:require("src/shared/DownConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local LedgeConfig = loader:require("src/shared/LedgeConfig")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Shield = loader:require("src/shared/Combat/Shield")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE = Characters.Novice
	local STAGE = Stages.Main
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }

	-- Préparation, fenêtre, fin ; dégâts ; première et dernière portée sur une cible debout (le Novice), de face, depuis l'appui (studs) ; avance finale du corps. Chacun a les
	-- siennes (issue #144) : docs/combat.md, « Chacun son modèle »
	local EXPECTED = {
		Novice = {
			GroundNeutral = { 1, 2, 14, 2, 1.1, 6.85, 0 },
			TiltForward = { 8, 7, 14, 13, -1.25, 6.75, 0 },
			TiltUp = { 4, 12, 25, 10, -2.75, 6.0, 0 },
			TiltDown = { 7, 8, 15, 11, -1.05, 5.1, 0 },
			DashAttack = { 7, 21, 12, 12, 1.75, 13.9, 11.7 },
			LedgeAttack = { 4, 6, 28, 6, 0.05, 8.05, 4.5 },
			GetUpAttack = { 19, 7, 23, 6, -6.15, 7.85, 0 },
			SmashForward = { 15, 5, 33, 17, 1.3, 9.75, 0 },
			SmashUp = { 6, 9, 44, 19, -2.95, 6.3, 0 },
			SmashDown = { 7, 15, 27, 16, -6.45, 6.9, 0 },
		},
		Chud = {
			GroundNeutral = { 5, 4, 14, 5, -1.2, 6.95, 0 },
			TiltForward = { 14, 6, 19, 18, -2.25, 7.35, 0 },
			TiltUp = { 4, 15, 15, 7, -2.2, 3.55, 0 },
			TiltDown = { 11, 8, 20, 12, -0.4, 7.95, 0 },
			DashAttack = { 4, 15, 38, 12, -0.15, 17.75, 15.1 },
			LedgeAttack = { 4, 6, 28, 6, -2.15, 6.75, 0 },
			GetUpAttack = { 19, 7, 23, 6, -6.5, 7.4, 0 },
			SmashForward = { 11, 4, 26, 18, -0.35, 8.25, 0 },
			SmashUp = { 15, 3, 41, 21, -1.6, 3.25, 0 },
			SmashDown = { 8, 15, 26, 16, -6.8, 8.35, 0 },
		},
	}

	-- Cette méthode permet de donner les écarts extrêmes où un coup touche une cible debout, déplacement du coup compris, et la place du
	-- corps à la fin.
	local function reach(slot: string, character): (number, number, number)
		local state = Fighter.step(Fighter.newState(0, 0, 1, character, STAGE), NEUTRAL, character, STAGE)
		state.moveId = slot
		local near, far = math.huge, -math.huge
		local x = 0
		for _ = 1, Moves.duration(character.moves[slot]) do
			state = Fighter.step(state, NEUTRAL, character, STAGE)
			x = state.body.x
			for step = -180, 360 do
				local at = step / 20
				local target = { id = "B", x = at, y = 0, hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes, nil, -1) }
				if #Fighter.detectHits(state, character, { target }) > 0 then
					near, far = math.min(near, at), math.max(far, at)
				end
			end
		end
		return near, far, x
	end

	T.describe("Coups au sol de la référence", function()
		for id, character in Characters do
			for slot, expected in EXPECTED[id] do
				T.it(id .. " " .. slot .. " : durées, dégâts, portée et avance du relevé", function()
					local move = character.moves[slot]
					T.expectEqual(move.startup, expected[1], id .. " préparation")
					T.expectEqual(move.active, expected[2], id .. " fenêtre")
					T.expectEqual(move.recovery, expected[3], id .. " fin")
					T.expectEqual(move.hit.damage, expected[4], id .. " dégâts")
					if move.motion then
						T.expectEqual(#move.motion, Moves.duration(move), id .. " : la piste couvre tout le coup")
					end
					local near, far, x = reach(slot, character)
					T.expectNear(near, expected[5], 0.15, "au plus près")
					T.expectNear(far, expected[6], 0.1, "au plus loin")
					T.expectNear(x, expected[7], 0.05, "avance du corps")
				end)
			end
		end

		T.it("saisit une image, à 5,4 studs, et projette aux images et aux dégâts de la référence", function()
			for id, character in Characters do
				local moves = character.moves
				for slot, expected in
					{ Grab = { 5, 1, 9 }, ThrowForward = { 13, 1, 13, 12, 80 }, ThrowBack = { 45, 1, 20, 16, 70 } }
				do
					local move = moves[slot]
					T.expectEqual(move.startup, expected[1], id .. " " .. slot)
					T.expectEqual(move.active, expected[2], id .. " " .. slot)
					T.expectEqual(move.recovery, expected[3], id .. " " .. slot)
					if move.hit then
						T.expectEqual(move.hit.damage, expected[4], id .. " " .. slot)
						T.expectEqual(move.hit.push.base, expected[5], id .. " " .. slot)
					end
				end
				-- Cible de face, par le tronc et la tête : le bras de garde ne se saisit pas
				local far = 0
				local state = Fighter.newState(0, 0, 1, character, STAGE)
				state.moveId, state.moveTick = "Grab", moves.Grab.startup + 1
				local hurtbox = Hitboxes.hurtbox(NOVICE.hurtboxes, nil, -1)
				for step = 0, 200 do
					local target = { id = "B", x = step / 20, y = 0, hurtbox = hurtbox }
					if Fighter.detectGrab(state, character, { target }) then
						far = step / 20
					end
				end
				T.expectNear(far, 5.25, 0.2, id .. " : portée de la saisie")
			end
		end)

		T.it("frappe devant puis derrière au smash bas, une fois de chaque côté, rien entre les deux", function()
			-- Dernière image devant, première derrière
			for id, spans in { Novice = { 12, 19 }, Chud = { 13, 21 } } do
				local character = Characters[id]
				local move = character.moves.SmashDown
				for tick = move.startup + 1, move.startup + move.active do
					local index = Moves.activeHitboxes(move, tick)[1]
					local quiet = tick > spans[1] and tick < spans[2]
					T.expectEqual(index == nil, quiet, id .. " tick " .. tick)
				end
				for x, expected in { [4] = 1, [-4] = 1 } do
					local state = Fighter.step(Fighter.newState(0, 0, 1, character, STAGE), NEUTRAL, character, STAGE)
					state.moveId = "SmashDown"
					local target = { id = "B", x = x, y = 0, hurtbox = Hitboxes.hurtbox(character.hurtboxes) }
					local count = 0
					for _ = 1, Moves.duration(move) do
						state = Fighter.step(state, NEUTRAL, character, STAGE)
						for _, strike in Fighter.detectHits(state, character, { target }) do
							count += 1
							state = Fighter.registerHit(state, strike.id, 0, strike.group)
						end
					end
					T.expectEqual(count, expected, id .. " cible à " .. x)
				end
			end
		end)

		T.it("laisse une roulade ou une esquive aérienne passer à travers un smash bas, au bon moment", function()
			for id, character in Characters do
				local move, dodge = character.moves.SmashDown, CombatConfig.TUNING.dodge
				T.expect(move.hitboxes[1].to - move.hitboxes[1].from < character.moves.DodgeRoll.active, id)
				T.expect(move.active < dodge.airIntangible, id .. " : l'esquive aérienne couvre les deux frappes")
			end
		end)

		T.it("affaiblit la Ruée après ses quatre premières images", function()
			local move = NOVICE.moves.DashAttack
			for tick, damage in { [8] = 12, [11] = 12, [12] = 10, [28] = 10 } do
				local index = Moves.activeHitboxes(move, tick)[1]
				T.expectEqual(Moves.hitOf(move, move.hitboxes[index]).damage, damage, "tick " .. tick)
			end
		end)

		T.it(
			"n'ajoute à la place vue d'un attaquant que l'avance pas encore vue, et rien s'il ne bouge pas",
			function()
				local moves = NOVICE.moves
				local box = { left = -1.1, right = 1.1, height = 4.8 }
				-- Cette méthode permet de juger un coup d'après ce que le serveur voit : place au départ, place maintenant, cible.
				local function judged(slot: string, tick: number, startX: number, seenX: number, targetX: number)
					return HitValidation.checkHit(moves[slot], 1, tick, 1, seenX, 0, targetX, 0, box, nil, startX)
				end
				local advance = Moves.advance(moves.DashAttack, 10)
				T.expectNear(advance, 6.18, 0.01)
				-- En retard (relevé en Studio) : il est à -0,1, vu à -11,4 et à -12,8 au départ ; cible à 2
				T.expectNear(HitValidation.unseenAdvance(moves.DashAttack, 10, 1, -12.8, -11.4), advance - 1.4, 1e-6)
				T.expect((judged("DashAttack", 10, -12.8, -11.4, 2)), "en retard : accepté")
				T.expect(not judged("DashAttack", 10, -12.8, -11.4, 5), "en retard, mais cible hors de portée")
				-- À jour : toute son avance est vue, seule la marge ordinaire reste
				T.expectEqual(HitValidation.unseenAdvance(moves.DashAttack, 10, 1, 0, advance), 0)
				T.expect((judged("DashAttack", 10, 0, advance, advance + 10)), "à jour : dans la marge")
				T.expect(not judged("DashAttack", 10, 0, advance, advance + 11), "à jour : rien de plus que la marge")
				-- Immobile : il annonce une Ruée sans bouger, à n'importe quel tick de sa fenêtre
				for tick = 8, 28 do
					local index = if tick <= 11 then 1 else 2
					local hit = HitValidation.checkHit(moves.DashAttack, index, tick, 1, 0, 0, 11, 0, box, nil, 0)
					T.expect(not hit, "immobile : tick " .. tick)
				end
				-- Trop peu vu pour le temps passé, ou dans l'autre sens
				T.expectEqual(
					HitValidation.unseenAdvance(moves.DashAttack, 28, 1, 0, 2),
					0,
					"un retard ne l'explique plus"
				)
				T.expectEqual(HitValidation.unseenAdvance(moves.DashAttack, 10, 1, 0, -3), 0, "il recule")
				T.expectNear(
					HitValidation.unseenAdvance(moves.DashAttack, 10, -1, 12.8, 11.4),
					advance - 1.4,
					1e-6,
					"vers la gauche"
				)
				T.expectEqual(
					HitValidation.unseenAdvance(moves.GroundNeutral, 2, 1, 0, 1),
					0,
					"un coup qui n'avance pas"
				)
				T.expectEqual(HitValidation.unseenAdvance(moves.TiltDown, 21, 1, 0, 1), 0, "sur place")
			end
		)

		T.it("perd le coup au sol dont l'avance le fait sortir du bord", function()
			local edge = STAGE.platforms[1].rect.right
			local state = Fighter.step(Fighter.newState(edge - 0.5, 0, 1, NOVICE, STAGE), NEUTRAL, NOVICE, STAGE)
			state.moveId = "DashAttack"
			for _ = 1, 6 do
				state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
			end
			T.expectEqual(state.moveId, nil)
			T.expect(not state.body.grounded, "il tombe")
		end)

		T.it(
			"retire un point de plus au bouclier avec le corps lancé, la Ruée et l'attaque de relevé seulement",
			function()
				local tuning = CombatConfig.TUNING
				for slot in EXPECTED.Novice do
					local hit = NOVICE.moves[slot].hit
					local extra = if slot == "DashAttack" or slot == "GetUpAttack" then 1 else 0
					local block = Shield.block(hit, 50, 1, tuning)
					T.expectNear(50 - block.shield, (hit.damage + extra) * tuning.shield.damageScale, 1e-9, slot)
				end
				local swung = NOVICE.moves.ThrowBack.hitboxes[1].hit
				T.expectNear(50 - Shield.block(swung, 50, 1, tuning).shield, 11 * tuning.shield.damageScale, 1e-9)
			end
		)

		T.it(
			"reste intangible jusqu'à la deuxième image de frappe au rebord, et jusqu'à la seconde frappe au relevé",
			function()
				local ledge = LedgeConfig.LEDGE
				T.expectEqual(ledge.attackIntangible, ledge.attackClimbTicks + NOVICE.moves.LedgeAttack.startup + 2)
				local down = DownConfig.ACTIONS.Attack
				T.expectEqual(down.ticks, Moves.duration(NOVICE.moves.GetUpAttack))
				T.expectEqual(down.intangible, NOVICE.moves.GetUpAttack.hitboxes[2].from - 1)
			end
		)

		T.it(
			"laisse le Direct devenir un smash au plus 2 ticks après, même parti, tant qu'il n'a rien touché",
			function()
				for late, changed in { [1] = true, [2] = true, [3] = false } do
					local state = Fighter.step(Fighter.newState(0, 0, 1, NOVICE, STAGE), NEUTRAL, NOVICE, STAGE)
					local press = table.clone(NEUTRAL)
					press.attack = true
					press.attackPressed = true
					state = Fighter.step(state, press, NOVICE, STAGE)
					for _ = 2, late do
						state = Fighter.step(state, NEUTRAL, NOVICE, STAGE)
					end
					local tap = table.clone(NEUTRAL)
					tap.moveX, tap.run, tap.tapX = 1, true, 1
					state = Fighter.step(state, tap, NOVICE, STAGE)
					T.expectEqual(state.moveId, if changed then "SmashForward" else "GroundNeutral", late .. " ticks")
				end
				-- Le serveur l'accepte avec la même marge qu'un autre départ
				local limit = CombatConfig.SMASH_LATE_TICKS + CombatConfig.START_TOLERANCE_TICKS
				local moves = NOVICE.moves
				T.expect((HitValidation.checkStart(moves, "SmashForward", "GroundNeutral", limit - 1, 0, false)))
				T.expect(
					not HitValidation.checkStart(moves, "SmashForward", "GroundNeutral", limit - 1, 0, true),
					"a touché"
				)
			end
		)
	end)

	T.describe("Membre allongé", function()
		T.it("garde ses pièces qui se recouvrent : aucun coup ne dépasse l'allongement permis", function()
			local limits = { rax = "ARM", lax = "ARM", rlx = "LEG", llx = "LEG" }
			for id, character in Characters do
				for slot, move in character.moves do
					for _, key in if move.animation then move.animation.keys else {} do
						for channel, limb in limits do
							local value = key.pose[channel] or 0
							local most = BodyPose[limb .. "_STRETCH_MAX"]
							T.expect(
								value >= 0 and value <= most,
								string.format("%s %s : %s %.2f", id, slot, channel, value)
							)
						end
					end
				end
			end
		end)

		T.it("avance la main et le pied d'autant, dans l'axe du membre", function()
			local plain, long =
				BodyPose.solve({ ra = 90, rt = 90 }, "air"),
				BodyPose.solve({ ra = 90, rt = 90, rax = 0.8, rlx = 0.5 }, "air")
			local arm = (long.RightShoulder.Position - plain.RightShoulder.Position).Magnitude
				+ (long.RightElbow.Position - plain.RightElbow.Position).Magnitude
			local leg = (long.RightHip.Position - plain.RightHip.Position).Magnitude
				+ (long.RightKnee.Position - plain.RightKnee.Position).Magnitude
			T.expectNear(arm, 0.8, 1e-5)
			T.expectNear(leg, 0.5, 1e-5)
			T.expectNear(long.RightShoulder.Position.Y, plain.RightShoulder.Position.Y, 1e-5, "bras à l'horizontale")
		end)
	end)
end
