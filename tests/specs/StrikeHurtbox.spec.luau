-- Vérifie les boîtes touchées pendant un coup (issues #133, #164) : elles couvrent le corps affiché à chaque image de chaque coup, sans rien
-- ajouter là où il n'est pas, suivent le regard, et le serveur les tire du coup qu'il a accepté.
return function(T, Loader)
	local loader = Loader.new()
	local newServer = loader:require("tests/lib/CombatServer")(Loader)
	local Body = loader:require("tests/lib/Body")
	local BodyBoxes = loader:require("src/shared/Combat/BodyBoxes")
	local BodyPose = loader:require("src/shared/Combat/BodyPose")
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local DefenseConfig = loader:require("src/shared/DefenseConfig")
	local Drawings = loader:require("src/shared/Drawings")
	local EffectEvents = loader:require("src/shared/EffectEvents")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Hurtbox = loader:require("src/shared/Combat/Hurtbox")
	local MoveAnimation = loader:require("src/shared/Combat/MoveAnimation")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Placement = loader:require("src/shared/Drawn/Placement")
	local MoveTrack = loader:require("src/shared/Drawn/MoveTrack")
	local Projectile = loader:require("src/shared/Combat/Projectile")
	local Shown = loader:require("tests/lib/Shown")
	local Stages = loader:require("src/shared/Stages")
	local Stances = loader:require("src/shared/Characters/Novice/Stances")

	local NOVICE, CHUD, STAGE = Characters.Novice, Characters.Chud, Stages.Main
	local Slots = Moves.Slots
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false }
	local TRUNK = { Head = true, UpperTorso = true, LowerTorso = true, HeadBig = true }
	-- Ces deux-là partent d'un corps pendu ou allongé, intangible : leurs premières images ne se comparent pas à un corps debout
	local FROM_ELSEWHERE = { LedgeAttack = true, GetUpAttack = true }

	-- Jusqu'où la saisie du Novice prend, devant ses pieds
	local GRAB_ZONE = NOVICE.moves.Grab.hitboxes[1]
	local GRAB_REACH = GRAB_ZONE.x + GRAB_ZONE.radius
	local FRONT = NOVICE.hurtboxes.Standing.right

	-- Cette méthode permet de donner la boîte d'un combattant à un tick d'un coup.
	local function boxAt(character, slot: string, tick: number, facing: number?)
		local move = character.moves[slot]
		return Hurtbox.of(character, nil, facing or 1, {
			move = move,
			tick = tick,
			charge = 0,
			charging = false,
			riposting = false,
			flags = { air = move.air },
		})
	end

	-- Cette méthode permet d'agrandir une étendue (gauche, droite, bas, haut) d'un point.
	local function extend(span: { number }, x: number, y: number)
		span[1], span[2] = math.min(span[1], x), math.max(span[2], x)
		span[3], span[4] = math.min(span[3], y), math.max(span[4], y)
	end

	-- Cette méthode permet de dire de combien un corps affiché sort d'une boîte.
	local function overflow(box, span: { number }): number
		return math.max(box.left - span[1], span[2] - box.right, (box.bottom or 0) - span[3], span[4] - box.height)
	end

	-- Cette méthode permet de rejouer l'affichage d'un coup du Novice (fondu d'entrée, geste, retour) et de donner le pire débordement
	-- du tronc et de la tête hors de la boîte.
	local function noviceOverflow(slot: string): (number, number)
		local move = NOVICE.moves[slot]
		local animation = move.animation
		local stand = if move.air then BodyPose.solve(Stances.FALL, "air") else BodyPose.solve(Stances.GUARD, "ground")
		local fade = MoveAnimation.newFade()
		MoveAnimation.fade(fade, nil, stand, 1, 1)
		local worst, at = 0, 0
		for tick = 1, Moves.duration(move) - 1 do
			local target = BodyPose.solve(MoveAnimation.sample(animation, tick), animation.legs)
			local weight = MoveAnimation.weight(animation, tick, Moves.duration(move))
			for joint, transform in target do
				target[joint] = stand[joint]:Lerp(transform, weight)
			end
			local image = MoveAnimation.fade(fade, slot, target, animation.enter or MoveAnimation.ENTER_TICKS, 1)
			if animation.contact then
				image = MoveAnimation.onGround(image, 0, animation.contact, 0)
			elseif not move.air and animation.legs == "air" then
				image = MoveAnimation.aboveGround(image, 0, animation.whole)
			end
			local span = { math.huge, -math.huge, math.huge, -math.huge }
			for index, frame in Body.place(image, Body.ROOT) do
				if TRUNK[Body.JOINTS[index][2]] then
					for _, p in Body.outline(frame, Body.JOINTS[index][6]) do
						extend(span, p[1], p[2])
					end
				end
			end
			local over = overflow(boxAt(NOVICE, slot, tick), span)
			if over > worst and not (FROM_ELSEWHERE[slot] and tick <= MoveAnimation.ENTER_TICKS) then
				worst, at = over, tick
			end
		end
		return worst, at
	end

	T.describe("Boîte touchée pendant un coup", function()
		T.it("couvre le tronc et la tête du Novice à chaque image de chaque coup", function()
			for _, slot in Moves.ORDER do
				local move = NOVICE.moves[slot]
				if move and move.animation then
					local worst, at = noviceOverflow(slot)
					-- En l'air, le corps qui tombe est déjà plus haut que sa boîte debout
					local allowed = if move.air then 0.55 else 0.35
					T.expect(worst < allowed, string.format("%s dépasse de %.2f au tick %d", slot, worst, at))
				end
			end
		end)

		T.it("couvre le tronc et la tête du Chud à chaque image de chaque coup", function()
			local set = Drawings.Chud
			for _, slot in Moves.ORDER do
				local move = CHUD.moves[slot]
				if not move or not MoveTrack.at(set, slot, 1, 0, false, false) then
					continue
				end
				for tick = 1, Moves.duration(move) do
					local track, frame, mirrored = MoveTrack.at(set, slot, tick, 0, false, false)
					local pose = set.poses[set.tracks[track].frames[frame]]
					-- Une projection arrière le retourne une fois la cible lâchée ; le regard donné ici est celui d'avant
					local turned = Hurtbox.hasTurned(move, tick)
					local side = if mirrored ~= turned then 1 else -1
					local span = { math.huge, -math.huge, math.huge, -math.huge }
					for _, piece in set.pieces do
						local at = if TRUNK[piece.owner] then Placement.piece(pose, piece) else nil
						if at then
							for _, y in { -1, 1 } do
								for _, z in { -1, 1 } do
									local p = at * Vector3.new(0, y * piece.half[2], z * piece.half[3])
									extend(span, side * p.Z, p.Y)
								end
							end
						end
					end
					local over = overflow(boxAt(CHUD, slot, tick), span)
					T.expect(
						span[1] == math.huge or over < 0.01,
						string.format("%s dépasse de %.2f, %d", slot, over, tick)
					)
				end
			end
		end)

		T.it("expose les membres, des deux côtés, et reprend la garde une fois le coup fini", function()
			for _, id in { "Novice", "Chud" } do
				local character = Characters[id]
				local standing = character.hurtboxes.Standing
				local tick = Moves.strikesFrom(character.moves.GroundNeutral)
				local box = boxAt(character, Slots.GroundNeutral, tick)
				local mirrored = boxAt(character, Slots.GroundNeutral, tick, -1)
				local far = -math.huge
				for index, limb in box.limbs do
					far = math.max(far, limb.right)
					T.expectNear(mirrored.limbs[index].left, -limb.right, 1e-6)
				end
				-- Le Chud n'expose que sa main : la souris, elle, ne se touche pas
				T.expect(far > (if id == "Chud" then 2.3 else 4.8), id .. " : poing exposé, " .. far)
				T.expect(id == "Novice" or far < 2.8, "la souris ne se touche pas : " .. far)
				local after = boxAt(character, Slots.GroundNeutral, Moves.duration(character.moves.GroundNeutral) + 1)
				T.expectEqual(after, standing, id .. " : coup fini")
			end
			-- La référence : tronc et tête de 0,8 à 4,3 studs devant, poing à 5,1. Le nôtre, pied arrière planté (issue #144), penche plus qu'il
			-- n'avance
			local box = boxAt(NOVICE, Slots.GroundNeutral, 3)
			T.expect(
				box.left > -0.2 and box.right > 3 and box.right < 4.5,
				string.format("%.2f à %.2f", box.left, box.right)
			)
		end)

		T.it("ne laisse rien à toucher là où le corps n'est pas, en l'air comme au sol", function()
			-- Chaque boîte est serrée sur ses pièces : ses quatre bords passent à moins de 0,7 stud d'un contour affiché (corps en boule, au pire)
			for id, character in Characters do
				for _, slot in Moves.ORDER do
					local move = character.moves[slot]
					if
						not move
						or move.anywhere
						or (slot == "ThrowBack")
						or not (move.animation or character.drawings)
					then
						continue
					end
					for tick = move.startup + 1, move.startup + move.active do
						local hulls = Shown.hulls(character, slot, tick)
						for index, rect in Hitboxes.hurtRects(0, 0, boxAt(character, slot, tick)) do
							local x, y = (rect.left + rect.right) / 2, (rect.bottom + rect.top) / 2
							local tilt = rect.tilt
								or { cos = 1, sin = 0, halfWidth = rect.right - x, halfHeight = rect.top - y }
							for _, edge in
								{
									{ tilt.halfWidth, 0 },
									{ -tilt.halfWidth, 0 },
									{ 0, tilt.halfHeight },
									{ 0, -tilt.halfHeight },
								}
							do
								local gap = Shown.gap(
									hulls,
									x + edge[1] * tilt.cos - edge[2] * tilt.sin,
									y + edge[1] * tilt.sin + edge[2] * tilt.cos
								)
								T.expect(
									gap <= 0.7,
									string.format(
										"%s %s tick %d, boîte %d : à %.2f stud du corps",
										id,
										slot,
										tick,
										index,
										gap
									)
								)
							end
						end
					end
				end
			end
		end)

		T.it("fait toucher un attaquant qui plonge là où il ne l'était pas debout", function()
			local striker = Fighter.newState(0, 0, 1, NOVICE, STAGE)
			striker.moveId, striker.moveTick = Slots.TiltForward, 10
			local target = Fighter.newState(8, 0, -1, NOVICE, STAGE)
			-- Cette méthode permet de savoir si le Coup d'élan touche cette cible à 8 studs.
			local function lands(): boolean
				local box = Fighter.hurtbox(target, NOVICE)
				return #Fighter.detectHits(striker, NOVICE, { { id = "B", x = 8, y = 0, hurtbox = box } }) > 0
			end
			T.expect(not lands(), "au repos, hors de portée")
			target.moveId, target.moveTick = Slots.GroundNeutral, 3
			T.expect(lands(), "poing tendu, il s'expose")
		end)

		T.it("ne se saisit que par le corps, et se frappe aussi par le membre", function()
			local box = { left = -1, right = 1, height = 4, limbs = { { left = 1, right = 5, bottom = 1, top = 2 } } }
			-- B, tourné vers A, tend le bras jusqu'à lui ; son corps est 1 stud hors de portée de la saisie
			local gap = GRAB_REACH + 2
			local state = Fighter.newState(-gap, 0, 1, NOVICE, STAGE)
			state.moveId, state.moveTick = Slots.Grab, Moves.strikesFrom(NOVICE.moves.Grab)
			local arm = { left = -gap, right = -1, bottom = 0.5, top = 4 }
			local reaching = { id = "B", x = 0, y = 0, hurtbox = { left = -1, right = 1, height = 4, limbs = { arm } } }
			T.expectEqual(Fighter.detectGrab(state, NOVICE, { reaching }), nil, "le bras ne se saisit pas")
			reaching.x = -1.5
			T.expectEqual(Fighter.detectGrab(state, NOVICE, { reaching }), "B", "le corps, si")
			local zone = Hitboxes.place({ shape = "circle", x = 4.5, y = 1.5, radius = 0.4 }, 0, 0, 1)
			local rects = Hitboxes.hurtRects(0, 0, box)
			T.expectEqual(Hitboxes.struck(zone, rects), rects[2])
			local dx = EffectEvents.contact(zone, 0, 0, box, 1)
			T.expect(dx > 4, "l'éclat se pose sur le membre touché")
			local rocket = Projectile.spawn(NOVICE.moves.SpecialNeutral.projectile, 0, 0, 1)
			rocket.x, rocket.y = 4.5, 1.5
			T.expect(Projectile.meets(rocket, rects), "un objet le touche aussi")
			rocket.y = 3.5
			T.expect(not Projectile.meets(rocket, rects), "au-dessus du bras, à côté du corps")
		end)

		T.it("accepte une charge et un tick fractionnaires, pour les deux personnages", function()
			for _, character in { NOVICE, CHUD } do
				for _, slot in { Slots.SmashForward, Slots.SmashUp, Slots.SmashDown } do
					local move = character.moves[slot]
					for tick = 0.3, Moves.duration(move, 7.4) + 1, 0.45 do
						for _, charging in { true, false } do
							local moment = {
								move = move,
								tick = tick,
								charge = 7.4,
								charging = charging,
								riposting = false,
								flags = {},
							}
							local box = Hurtbox.of(character, nil, 1, moment)
							T.expect(box.right > box.left and box.height > 0, slot)
						end
					end
				end
			end
		end)

		T.it(
			"ne se retourne pas avec l'auteur d'une projection arrière, dont le geste garde le regard d'avant",
			function()
				local move = NOVICE.moves.ThrowBack
				for tick = move.startup - 2, move.startup + 6 do
					local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
					state.moveId, state.moveTick = Slots.ThrowBack, tick
					-- La simulation le retourne une fois la cible lâchée
					state.body.facing = if tick > move.startup then -1 else 1
					T.expectNear(
						Fighter.hurtbox(state, NOVICE).left,
						boxAt(NOVICE, Slots.ThrowBack, tick).left,
						1e-6,
						"tick " .. tick
					)
				end
			end
		)

		T.it("suit la charge d'un smash", function()
			local move = NOVICE.moves.SmashForward
			local moment = { move = move, tick = 60, charge = 60, charging = true, riposting = false, flags = {} }
			local charging = Hurtbox.of(NOVICE, nil, 1, moment)
			T.expect(charging.left < -1.8, "ramassé en arrière : " .. charging.left)
			moment.tick, moment.charging = 60 + move.startup + 2, false
			T.expect(Hurtbox.of(NOVICE, nil, 1, moment).right > 3, "puis abattu devant")
		end)
	end)

	T.describe("Boîte touchée pendant un coup : corps gardés", function()
		local SMASHES = { Slots.SmashForward, Slots.SmashUp, Slots.SmashDown }

		-- Cette méthode permet de donner le corps d'un smash du Novice tel qu'il est gardé.
		local function kept(move, tick: number, charge: number, charging: boolean)
			return Hurtbox.bodyAt(NOVICE, {
				move = move,
				tick = tick,
				charge = charge,
				charging = charging,
				riposting = false,
				flags = {},
			})
		end

		-- Cette méthode permet de recalculer ce corps sans rien garder ni ramener : le geste au tick et à la charge demandés.
		local function fresh(move, tick: number, charge: number, charging: boolean)
			local animation, rest = move.animation, NOVICE.stances.Standing.joints
			local entered = math.clamp(tick / (animation.enter or MoveAnimation.ENTER_TICKS), 0, 1)
			local weight = MoveAnimation.weight(animation, tick, Moves.duration(move, charge))
			return BodyBoxes.ofJoints(BodyBoxes.jointsAt(animation, tick, charge, charging, false, {
				from = rest,
				entered = MoveAnimation.EASES.smooth(entered),
				rest = rest,
				left = if charging then 1 else weight,
			}))
		end

		-- Cette méthode permet de vérifier que deux corps ont exactement les mêmes boîtes.
		local function expectSame(a, b, label: string)
			for _, part in { "core", "limbs" } do
				for index, rect in b.hurtbox[part] do
					local other = a.hurtbox[part][index]
					for _, side in { "left", "right", "bottom", "top" } do
						T.expectEqual(other[side], rect[side], label)
					end
					T.expectEqual(other.tilt and other.tilt.sin, rect.tilt and rect.tilt.sin, label)
				end
			end
		end

		T.it("n'en garde qu'un nombre borné, même si la charge ne finit jamais", function()
			for _, slot in SMASHES do
				local move = NOVICE.moves[slot]
				local bodies, count = {}, 0
				-- Cette méthode permet de compter les corps différents gardés.
				local function note(body)
					if not bodies[body] then
						bodies[body] = true
						count += 1
					end
				end
				for tick = 1, 3600 do
					note(kept(move, tick + 0.3, tick, true))
				end
				T.expect(count <= CombatConfig.SMASH_CHARGE_MAX_TICKS + 1, slot .. " en charge : " .. count)
				for charge = 0, CombatConfig.SMASH_CHARGE_MAX_TICKS do
					for tick = charge + 1, Moves.duration(move, charge) do
						note(kept(move, tick, charge, false))
					end
				end
				T.expect(count < 600, slot .. ", toutes les charges : " .. count)
			end
		end)

		T.it("rend le même corps que s'il était recalculé, à toute charge", function()
			for _, slot in SMASHES do
				local move = NOVICE.moves[slot]
				for _, charge in { 0, 1, 2, 7, 31, 60 } do
					-- Une charge annoncée peut dépasser de peu ce que le serveur a mesuré : ticks d'avant le geste compris
					for tick = math.max(charge - 3, 1), Moves.duration(move, charge) do
						local label = string.format("%s, charge %d, tick %d", slot, charge, tick)
						expectSame(kept(move, tick, charge, false), fresh(move, tick, charge, false), label)
					end
				end
				for tick = 1, 100, 3 do
					local label = string.format("%s en charge, tick %d", slot, tick)
					expectSame(kept(move, tick, tick, true), fresh(move, tick, tick, true), label)
				end
			end
		end)
	end)

	T.describe("Boîte touchée pendant un coup : serveur", function()
		-- Cette méthode permet de lire la boîte de B telle que le serveur la juge.
		local function boxOf(server)
			for _, target in server.service.targetsFor("A") do
				if target.id == "B" then
					return target.hurtbox
				end
			end
			error("B n'est pas une cible")
		end

		T.it("juge avec le coup qu'il a accepté, jusqu'à sa fin", function()
			local server = newServer()
			server.join("A", "Novice", 0)
			local b = server.join("B", "Novice", 6)
			b.facing = -1
			local rest = boxOf(server)
			b.send("start", "Inconnu", -1)
			T.expectEqual(boxOf(server).left, rest.left, "coup refusé : rien ne change")
			b.send("start", Slots.GroundNeutral, -1)
			server.wait(2)
			local exposed = boxOf(server)
			T.expect(exposed.left < -3 and #exposed.limbs > 0, "il plonge vers A")
			b.send("end", 0, 3)
			T.expectEqual(boxOf(server).left, rest.left, "interrompu, il se redresse")
			server.wait(20)
			b.send("start", Slots.GroundNeutral, -1)
			server.wait(18)
			T.expectEqual(boxOf(server).left, rest.left, "coup fini")
		end)

		T.it("accepte une saisie vue juste sur un corps qui plongeait, par le corps seulement", function()
			-- B vient d'interrompre son Coup d'élan (`dives`), 5 ticks après sa première frappe, ou n'a rien fait
			local dive = Moves.strikesFrom(NOVICE.moves.TiltForward) + 1
			local catch = Moves.strikesFrom(NOVICE.moves.Grab) - 1
			local function grabbed(distance: number, dives: boolean): boolean
				local server = newServer()
				local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", distance)
				b.facing = -1
				if dives then
					b.send("start", Slots.TiltForward, -1)
				end
				server.wait(math.max(dive + 4 - catch, 0))
				a.send("start", Slots.Grab, 1)
				server.wait(catch)
				if dives then
					b.send("end", 0, dive)
				end
				a.send("grab", b.model, 1)
				return b.grabbed == true
			end
			local reach = GRAB_REACH + DefenseConfig.GRAB_RANGE_TOLERANCE
			local diving = boxAt(NOVICE, Slots.TiltForward, dive + 1)
			local between = (FRONT + diving.right) / 2
			T.expect(not grabbed(reach + between, false), "debout, trop loin")
			T.expect(grabbed(reach + between, true), "il plongeait")
			-- Le plus loin où son tronc ou sa tête soient passés pendant le coup
			local far = 0
			for tick = 1, Moves.duration(NOVICE.moves.TiltForward) do
				far = math.max(far, boxAt(NOVICE, Slots.TiltForward, tick).right)
			end
			T.expect(not grabbed(reach + far + 0.3, true), "sa jambe ne se saisit pas : " .. far)
		end)

		T.it("garde les boîtes passées d'un attaquant aérien qui vient de se poser", function()
			local reach = NOVICE.moves.GroundNeutral.hitboxes[1].x
				+ NOVICE.moves.GroundNeutral.hitboxes[1].radius
				+ CombatConfig.RANGE_TOLERANCE
			local leg = 0
			-- Le coup de A arrive au tick `kick` + 3 de B, posé entre-temps : A a pu le voir 4 ticks plus tôt
			local kick = Moves.strikesFrom(NOVICE.moves.AirForward) + 3
			for _, limb in boxAt(NOVICE, Slots.AirForward, kick - 1).limbs do
				leg = math.max(leg, limb.right)
			end
			for distance, landed in { [reach + leg - 0.5] = 1, [reach + leg + 2] = 0 } do
				local server = newServer()
				local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", distance)
				b.facing, b.y = -1, 1
				b.send("start", Slots.AirForward, -1)
				server.wait(kick + 1)
				b.y = 0
				b.send("end", 0, kick + 1)
				a.send("start", Slots.GroundNeutral, 1)
				server.wait(1)
				a.send("hit", b.model, 1, 1)
				T.expectEqual(b.launches, landed, "à " .. distance)
			end
		end)

		T.it("suit le geste de celui qui projette, pas celui qui tient ou est tenu", function()
			local server = newServer()
			local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", 2.5)
			b.facing = -1
			a.send("start", Slots.Grab, 1)
			server.wait(NOVICE.moves.Grab.startup + 1)
			a.send("grab", b.model, 1)
			T.expect(b.grabbed, "saisi")
			-- Cette méthode permet de lire la boîte de A telle que le serveur la juge.
			local function boxOfA()
				for _, target in server.service.targetsFor("B") do
					if target.id == "A" then
						return target.hurtbox
					end
				end
				error("A n'est pas une cible")
			end
			T.expectNear(boxOfA().right, FRONT, 1e-6, "il tient")
			a.send("start", Slots.ThrowBack, 1)
			local move = NOVICE.moves.ThrowBack
			server.wait(math.floor(move.startup / 2))
			local expected = boxAt(NOVICE, Slots.ThrowBack, math.floor(move.startup / 2) + 1)
			T.expectNear(boxOfA().left, expected.left, 0.05, "il projette")
			T.expect(math.abs(expected.left - NOVICE.hurtboxes.Standing.left) > 0.1, "son corps bouge")
		end)

		T.it("ne refuse pas un coup vu juste sur un corps qui plongeait et s'est redressé depuis", function()
			local move, HIT = NOVICE.moves.GroundNeutral, 2
			local standing = Hitboxes.hurtbox(NOVICE.hurtboxes, nil, -1)
			local diving = boxAt(NOVICE, Slots.SmashForward, 17, -1)
			-- La cible regarde l'attaquant, bras de garde vers lui
			local reach = move.hitboxes[1].x + move.hitboxes[1].radius + CombatConfig.RANGE_TOLERANCE + 2.45
			-- Cette méthode permet de juger un Direct sur cette cible, `others` : ce que l'attaquant a pu voir d'elle.
			local function judge(x: number, others)
				return (HitValidation.checkHit(move, 1, HIT, 1, 0, 0, x, 0, standing, nil, 0, { others = others }))
			end
			T.expect(not judge(reach + 3), "redressé, trop loin")
			T.expect(judge(reach + 3, { { x = reach + 3, hurtbox = diving } }), "il plongeait : accepté")
			T.expect(not judge(reach + 8, { { x = reach + 8, hurtbox = diving } }), "pas plus loin que son corps")
		end)
	end)
end
