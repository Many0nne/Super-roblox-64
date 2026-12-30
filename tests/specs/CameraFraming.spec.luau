-- Vérifie le cadrage de la caméra : règles de la référence (marges, bornes, repos, descente), cadres mesurés sur la vidéo,
-- place des panneaux de vies, et lissage. Réglages réels du jeu : ce sont eux que la référence fixe.
return function(T, Loader)
	local loader = Loader.new()
	local CameraFraming = loader:require("src/shared/CameraFraming")
	local CONFIG = loader:require("src/shared/CameraConfig")

	local STAGE = loader:require("src/shared/Stages").Main
	local EDGE = STAGE.platforms[1].rect.right

	local BODY = 5.2
	local WIDE = 16 / 9
	-- Écran de la référence : 300 × 220 points
	local REFERENCE = 15 / 11
	local ASPECTS = { REFERENCE, 4 / 3, WIDE, 2.09, 2.4 }
	local BOUNDS = { left = -70, right = 70, bottom = -25, top = 55 }
	local FAR = { left = -5000, right = 5000, bottom = -5000, top = 5000 }

	-- Cette méthode permet de décrire un combattant lorsqu'un test en place un.
	local function at(x: number, y: number, facing: number?, resting: boolean?)
		return { x = x, y = y, facing = facing or 1, resting = resting == true }
	end

	-- Cette méthode permet de décrire un combattant debout sur un point d'apparition du stage.
	local function stood(spawn)
		return at(spawn.x, spawn.y + 2.9, spawn.facing)
	end

	-- Cette méthode permet de vérifier une hauteur de cadre à 10 % près lorsqu'elle est comparée à la vidéo de référence.
	local function expectFrameHeight(frame, expected: number, label: string)
		local height = frame.halfHeight * 2
		T.expect(
			math.abs(height - expected) <= expected * 0.1,
			string.format("%s : %.1f studs, référence %.1f", label, height, expected)
		)
	end

	T.describe("CameraFraming.computeTarget, cadres de la référence", function()
		-- Écarts entre combattants relevés sur les images, à leur échelle (447 unités = 5,2 studs)
		T.it("côte à côte : un combattant fait 26 % de l'image", function()
			for _, aspect in ASPECTS do
				local frame = CameraFraming.computeTarget({ at(0, 3, 1), at(5, 3, -1, true) }, BOUNDS, aspect, CONFIG)
				expectFrameHeight(frame, BODY / 0.26, "côte à côte")
			end
		end)

		T.it("un en hauteur, un au sol : 18 %", function()
			for _, aspect in ASPECTS do
				local subjects = { at(0, 13.3, 1, true), at(7, 3, -1) }
				local frame = CameraFraming.computeTarget(subjects, BOUNDS, aspect, CONFIG)
				expectFrameHeight(frame, BODY / 0.18, "un en hauteur")
			end
		end)

		T.it("aux deux bouts : 12 % sur l'écran de la référence", function()
			local subjects = { at(-16.7, 12.9, -1, true), at(16.7, 3, 1) }
			local frame = CameraFraming.computeTarget(subjects, BOUNDS, REFERENCE, CONFIG)
			expectFrameHeight(frame, BODY / 0.12, "aux deux bouts")
		end)
	end)

	T.describe("CameraFraming.computeTarget", function()
		T.it("montre une vue d'ensemble de l'origine sans combattant", function()
			local frame = CameraFraming.computeTarget({}, BOUNDS, WIDE, CONFIG)
			T.expectNear(frame.x, 0)
			T.expectNear(frame.y, 0)
			T.expectNear(frame.halfHeight, CONFIG.EMPTY_FRAME_HEIGHT / 2)
		end)

		T.it("garde plus de place devant le regard que derrière", function()
			local right = CameraFraming.computeTarget({ at(5, 0, 1) }, BOUNDS, WIDE, CONFIG)
			local left = CameraFraming.computeTarget({ at(5, 0, -1) }, BOUNDS, WIDE, CONFIG)
			local shift = (CONFIG.MARGIN_AHEAD - CONFIG.MARGIN_BEHIND) * CONFIG.MARGIN_BY_COUNT[1] / 2
			T.expectNear(right.x, 5 + shift)
			T.expectNear(left.x, 5 - shift)
			T.expectNear(right.halfHeight, CONFIG.MARGIN_VERTICAL * CONFIG.MARGIN_BY_COUNT[1])
		end)

		T.it("réduit les marges à mesure que les combattants sont plus nombreux", function()
			local previous = math.huge
			local subjects = {}
			for count = 1, 5 do
				table.insert(subjects, at(0, 0))
				local height = CameraFraming.computeTarget(subjects, BOUNDS, WIDE, CONFIG).halfHeight
				T.expect(height <= previous, count .. " combattants : cadre pas plus large")
				previous = height
			end
		end)

		T.it("se resserre au plus près sur un combattant qui ne fait rien", function()
			local frame = CameraFraming.computeTarget({ at(0, 3, 1, true) }, BOUNDS, WIDE, CONFIG)
			T.expectNear(frame.halfHeight, CONFIG.MIN_FRAME_HEIGHT / 2)
		end)

		T.it("plafonne le dézoom à MAX_FRAME_HEIGHT", function()
			local frame = CameraFraming.computeTarget({ at(-900, 0), at(900, 0) }, FAR, WIDE, CONFIG)
			T.expectNear(frame.halfHeight, CONFIG.MAX_FRAME_HEIGHT / 2)
		end)

		T.it("ne suit pas un combattant au-delà de la zone de suivi", function()
			local inside = CameraFraming.computeTarget({ at(BOUNDS.right, BOUNDS.bottom) }, BOUNDS, WIDE, CONFIG)
			local outside = CameraFraming.computeTarget({ at(400, -300) }, BOUNDS, WIDE, CONFIG)
			T.expectNear(outside.x, inside.x)
			T.expectNear(outside.y, inside.y)
			T.expectNear(outside.halfHeight, inside.halfHeight)
		end)

		T.it("descend le centre d'un cadre large vers le sol, pas celui d'un cadre serré", function()
			local tight = CameraFraming.computeTarget({ at(0, 30, 1, true) }, FAR, WIDE, CONFIG)
			T.expectNear(tight.y, 30)
			local wide = CameraFraming.computeTarget({ at(-40, 30), at(40, 30) }, FAR, WIDE, CONFIG)
			T.expectNear(wide.y, 30 * (1 - CONFIG.LOWERING_SHARE))
		end)

		T.it(
			"garde tout combattant suivi en entier dans le cadre, quels que soient les positions et l'écran",
			function()
				local value = 64
				-- Cette méthode permet de tirer des nombres pseudo-aléatoires reproductibles lorsqu'un cas est composé.
				local function random(min: number, max: number): number
					value = (value * 1103515245 + 12345) % 2147483648
					return min + (max - min) * (value / 2147483648)
				end
				for case = 1, 500 do
					local aspect = random(1.3, 2.4)
					local subjects = {}
					for _ = 1, math.floor(random(1, 5)) do
						local facing = if random(0, 1) < 0.5 then -1 else 1
						local subject = at(random(-70, 70), random(-25, 55), facing, random(0, 1) < 0.5)
						table.insert(subjects, subject)
					end
					local frame = CameraFraming.computeTarget(subjects, BOUNDS, aspect, CONFIG, random(0, 0.35))
					for _, subject in subjects do
						local label = "cas " .. case
						T.expect(
							math.abs(subject.x - frame.x) + 1 <= frame.halfHeight * aspect,
							label .. " : de côté"
						)
						T.expect(subject.y + BODY / 2 <= frame.y + frame.halfHeight, label .. " : tête coupée")
						T.expect(subject.y - BODY / 2 >= frame.y - frame.halfHeight, label .. " : pieds coupés")
					end
				end
			end
		)
	end)

	T.describe("CameraFraming.computeTarget, panneaux de vies", function()
		-- Cette méthode permet de donner la part de l'écran sous les pieds du combattant le plus bas lorsqu'un cadre est jugé.
		local function shareUnderFeet(subjects, aspect: number, hudShare: number): number
			local frame = CameraFraming.computeTarget(subjects, BOUNDS, aspect, CONFIG, hudShare)
			local feet = math.huge
			for _, subject in subjects do
				feet = math.min(feet, subject.y - CONFIG.FEET)
			end
			return (feet - (frame.y - frame.halfHeight)) / (2 * frame.halfHeight)
		end

		T.it("laisse les pieds au-dessus des panneaux, du petit téléphone au grand écran", function()
			-- Part couverte : petit téléphone (marge de sécurité comprise), téléphones, fenêtre Studio, tablette, écran complet
			for _, hudShare in { 0.35, 0.3, 0.25, 0.19, 0.13, 0.09 } do
				for _, aspect in ASPECTS do
					local cases = {
						seul = { at(0, 2.9, 1, true) },
						proches = { at(0, 2.9), at(5, 2.9, -1) },
						plateformeBasse = { at(0, 2.9), stood(STAGE.spawnPoints[2]) },
						plateformeHaute = { at(12, 2.9), stood(STAGE.spawnPoints[3]) },
						bouts = { at(1 - EDGE, 2.9, -1), at(EDGE - 1, 2.9) },
					}
					for name, subjects in cases do
						local share = shareUnderFeet(subjects, aspect, hudShare)
						T.expect(
							share >= hudShare - 1e-6,
							string.format("%s, panneaux %.2f (%.2f) : pieds à %.3f", name, hudShare, aspect, share)
						)
					end
				end
			end
		end)

		T.it("ne change rien quand les pieds sont déjà dégagés", function()
			local subjects = { at(0, 3), at(10, 14.9, -1) }
			local without = CameraFraming.computeTarget(subjects, BOUNDS, WIDE, CONFIG)
			local with = CameraFraming.computeTarget(subjects, BOUNDS, WIDE, CONFIG, 102 / 1080)
			T.expectNear(with.y, without.y)
		end)
	end)

	T.describe("CameraFraming.step", function()
		local near = CameraFraming.computeTarget({ at(-10, 3) }, BOUNDS, WIDE, CONFIG)
		local far = CameraFraming.computeTarget({ at(-10, 3), at(50, 25) }, BOUNDS, WIDE, CONFIG)

		-- Cette méthode permet d'avancer un lissage vers une cible fixe lorsqu'un test le rejoue à une cadence donnée.
		local function run(state, target, seconds: number, rate: number)
			for _ = 1, math.round(seconds * rate) do
				state = CameraFraming.step(state, target, 1 / rate, CONFIG)
			end
			return state
		end

		T.it("ne bouge pas quand le cadre est déjà sur la cible", function()
			local state = CameraFraming.step(CameraFraming.newState(near), near, 1 / 60, CONFIG)
			T.expectNear(state.frame.x, near.x)
			T.expectNear(state.frame.y, near.y)
			T.expectNear(state.frame.halfHeight, near.halfHeight)
		end)

		T.it("rejoint la cible sans la dépasser, à l'élargissement comme au resserrement", function()
			for _, move in { { near, far }, { far, near } } do
				local from, to = move[1], move[2]
				local state = CameraFraming.newState(from)
				for _ = 1, 240 do
					local before = state.frame
					state = CameraFraming.step(state, to, 1 / 60, CONFIG)
					for _, axis in { "x", "y", "halfHeight" } do
						local sign = math.sign(to[axis] - from[axis])
						T.expect((state.frame[axis] - before[axis]) * sign >= -1e-9, axis .. " revient en arrière")
						T.expect((to[axis] - state.frame[axis]) * sign >= -1e-6, axis .. " dépasse la cible")
					end
				end
				T.expectNear(state.frame.x, to.x, 0.01)
				T.expectNear(state.frame.halfHeight, to.halfHeight, 0.01)
			end
		end)

		T.it("élargit plus vite qu'il ne resserre", function()
			local span = far.halfHeight - near.halfHeight
			local out = run(CameraFraming.newState(near), far, 0.3, 60)
			local back = run(CameraFraming.newState(far), near, 0.3, 60)
			local outShare = (out.frame.halfHeight - near.halfHeight) / span
			local backShare = (far.halfHeight - back.frame.halfHeight) / span
			T.expect(outShare > 0.85, string.format("élargi de %.0f %% en 0,3 s", outShare * 100))
			T.expect(backShare < 0.7, string.format("resserré de %.0f %% en 0,3 s", backShare * 100))
		end)

		T.it("suit un mouvement régulier avec le retard de la référence", function()
			-- 10 % de l'écart comblé par image à 60 images/s : 9 à 10 images de retard
			local state, speed, x = CameraFraming.newState({ x = 0, y = 0, halfHeight = 10 }), 40, 0
			for _ = 1, 120 do
				x += speed / 60
				state = CameraFraming.step(state, { x = x, y = 0, halfHeight = 10 }, 1 / 60, CONFIG)
			end
			local frames = (x - state.frame.x) / speed * 60
			T.expect(frames > 8.5 and frames < 10.5, string.format("retard de %.1f images", frames))
		end)

		T.it("donne le même cadre à 30, 60 et 144 images par seconde", function()
			for _, move in { { near, far }, { far, near } } do
				local slow = run(CameraFraming.newState(move[1]), move[2], 0.5, 30)
				local usual = run(CameraFraming.newState(move[1]), move[2], 0.5, 60)
				local fast = run(CameraFraming.newState(move[1]), move[2], 0.5, 144)
				for _, axis in { "x", "y", "halfHeight" } do
					T.expectNear(slow.frame[axis], usual.frame[axis], 0.5)
					T.expectNear(fast.frame[axis], usual.frame[axis], 0.5)
				end
			end
		end)

		T.it("n'a pas d'à-coup : la vitesse ne saute pas d'une image à l'autre", function()
			-- Le pire cas de la première version : partenaire éjecté en haut à droite, joueur au bord gauche. Aucune butée
			-- ne doit arrêter le cadre, et il part d'une vitesse nulle
			for _, aspect in { REFERENCE, WIDE, 2.4 } do
				local wide = CameraFraming.computeTarget({ at(-38, 3), at(60, 50) }, BOUNDS, aspect, CONFIG)
				local alone = CameraFraming.computeTarget({ at(-38, 3) }, BOUNDS, aspect, CONFIG)
				for _, move in { { wide, alone }, { alone, wide } } do
					local state = CameraFraming.newState(move[1])
					local previous = { x = 0, y = 0, halfHeight = 0 }
					for index = 1, 240 do
						local before = state.frame
						state = CameraFraming.step(state, move[2], 1 / 60, CONFIG)
						for _, axis in { "x", "y", "halfHeight" } do
							local moved = math.abs(state.frame[axis] - before[axis])
							local gap = math.abs(move[2][axis] - move[1][axis])
							T.expect(
								math.abs(moved - previous[axis]) <= gap * 0.03 + 1e-9,
								string.format("%s, ratio %.2f, image %d : à-coup", axis, aspect, index)
							)
							previous[axis] = moved
						end
					end
				end
			end
		end)

		T.it("garde en vue un saut haut qui part, sur tous les écrans", function()
			local stats = loader:require("src/shared/Characters/Novice").movement
			for _, aspect in ASPECTS do
				for _, others in { {}, { at(5, 2.9, -1, true) } } do
					local rest = table.clone(others)
					table.insert(rest, at(0, 2.9, 1, true))
					local state =
						CameraFraming.newState(CameraFraming.computeTarget(rest, BOUNDS, aspect, CONFIG, 0.35))
					local y, speed = 2.9, stats.jumpSpeed
					local airJumps = 1
					while speed > -stats.maxFallSpeed do
						speed -= stats.gravity / 60
						if speed <= 0 and airJumps > 0 then
							airJumps, speed = 0, stats.airJumpSpeed
						end
						y += speed / 60
						local subjects = table.clone(others)
						table.insert(subjects, at(0, y))
						local target = CameraFraming.computeTarget(subjects, BOUNDS, aspect, CONFIG, 0.35)
						state = CameraFraming.step(state, target, 1 / 60, CONFIG)
						local above = state.frame.y + state.frame.halfHeight - (y + BODY / 2)
						T.expect(above >= 0, string.format("ratio %.2f : tête coupée de %.2f studs", aspect, -above))
					end
				end
			end
		end)
	end)

	T.describe("CameraFraming.view", function()
		T.it("compte les marges de sécurité d'un téléphone dans l'image", function()
			-- Galaxy A06 relevé en jeu : 705 x 338 annoncés par ViewportSize, 799 x 359 dessinés
			local aspect, hudShare = CameraFraming.view({ width = 799, height = 359, covered = 123 }, 705, 338)
			T.expectNear(aspect, 799 / 359)
			T.expectNear(hudShare, 123 / 359)
		end)

		T.it("se rabat sur la zone sûre tant que le HUD n'est pas là", function()
			local aspect, hudShare = CameraFraming.view(nil, 1280, 720)
			T.expectNear(aspect, 16 / 9)
			T.expectEqual(hudShare, 0)
		end)
	end)

	T.describe("CameraFraming.distance", function()
		T.it("convertit la demi-hauteur du cadre en distance selon le champ de vision", function()
			T.expectNear(CameraFraming.distance(15, 90), 15)
			T.expectNear(CameraFraming.distance(15, 40), 15 / math.tan(math.rad(20)))
		end)
	end)
end
