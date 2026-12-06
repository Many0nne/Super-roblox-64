-- Vérifie le cadrage de la caméra : boîte englobante, marges, bornes de zoom, cadre du stage et lissage.
return function(T, Loader)
	local CameraFraming = Loader.new():require("src/shared/CameraFraming")

	local ASPECT = 16 / 9
	local BOUNDS = { left = -70, right = 70, bottom = -25, top = 55 }
	local CONFIG = {
		MIN_FRAME_HEIGHT = 30,
		MAX_FRAME_HEIGHT = 90,
		MARGIN_X = 12,
		MARGIN_TOP = 12,
		MARGIN_BOTTOM = 6,
		SMOOTH_TIME = 0.3,
	}

	-- Cette méthode permet de vérifier qu'un cadre ne montre rien au-delà des bornes lorsqu'un test le contrôle.
	local function expectInside(frame, bounds, aspect, label: string)
		local halfWidth = frame.halfHeight * aspect
		local eps = 1e-6
		T.expect(frame.x - halfWidth >= bounds.left - eps, label .. " : dépasse à gauche")
		T.expect(frame.x + halfWidth <= bounds.right + eps, label .. " : dépasse à droite")
		T.expect(frame.y - frame.halfHeight >= bounds.bottom - eps, label .. " : dépasse en bas")
		T.expect(frame.y + frame.halfHeight <= bounds.top + eps, label .. " : dépasse en haut")
	end

	-- Cette méthode permet de tirer des nombres pseudo-aléatoires reproductibles lorsqu'un test balaie des cas.
	local function makeRandom(seed: number)
		local value = seed
		return function(min: number, max: number): number
			value = (value * 1103515245 + 12345) % 2147483648
			return min + (max - min) * (value / 2147483648)
		end
	end

	T.describe("CameraFraming.computeTarget", function()
		T.it("retourne nil sans combattant", function()
			T.expectEqual(CameraFraming.computeTarget({}, BOUNDS, ASPECT, CONFIG), nil)
		end)

		T.it("garde le zoom minimal pour un combattant seul, décalé par les marges", function()
			local frame = CameraFraming.computeTarget({ { x = 5, y = 3 } }, BOUNDS, ASPECT, CONFIG)
			T.expectNear(frame.halfHeight, 15)
			T.expectNear(frame.x, 5)
			-- marge haute 12, marge basse 6 : le centre du cadre est 3 studs au-dessus du combattant
			T.expectNear(frame.y, 6)
		end)

		T.it("dézoome en largeur quand deux combattants s'éloignent, rezoome quand ils se rapprochent", function()
			local far = CameraFraming.computeTarget({ { x = -30, y = 3 }, { x = 30, y = 3 } }, BOUNDS, ASPECT, CONFIG)
			-- largeur utile 60 + 2 × 12 de marge = 84 studs
			T.expectNear(far.halfHeight, 84 / (2 * ASPECT))
			T.expectNear(far.x, 0)

			local near = CameraFraming.computeTarget({ { x = -4, y = 3 }, { x = 4, y = 3 } }, BOUNDS, ASPECT, CONFIG)
			T.expectNear(near.halfHeight, 15)
			T.expect(far.halfHeight > near.halfHeight, "plus loin = plus large")
		end)

		T.it("dézoome en hauteur quand un combattant monte", function()
			local frame = CameraFraming.computeTarget({ { x = 0, y = 3 }, { x = 2, y = 33 } }, BOUNDS, ASPECT, CONFIG)
			-- hauteur utile 30 + 12 + 6 de marges = 48 studs
			T.expectNear(frame.halfHeight, 24)
			T.expectNear(frame.y, (3 - 6 + 33 + 12) / 2)
		end)

		T.it("plafonne le dézoom au cadre du stage", function()
			local frame =
				CameraFraming.computeTarget({ { x = -68, y = 0 }, { x = 68, y = 50 } }, BOUNDS, ASPECT, CONFIG)
			-- 140 studs de large en 16:9 : 39,375 de demi-hauteur, sous les 45 de MAX_FRAME_HEIGHT / 2
			T.expectNear(frame.halfHeight, 140 / (2 * ASPECT))
			expectInside(frame, BOUNDS, ASPECT, "cadre maximal")
		end)

		T.it("plafonne le dézoom à MAX_FRAME_HEIGHT quand le stage est plus grand", function()
			local wide = { left = -500, right = 500, bottom = -300, top = 300 }
			local frame = CameraFraming.computeTarget({ { x = -400, y = 0 }, { x = 400, y = 0 } }, wide, ASPECT, CONFIG)
			T.expectNear(frame.halfHeight, 45)
		end)

		T.it("ne suit pas un combattant éjecté au-delà du cadre du stage", function()
			local frame = CameraFraming.computeTarget({ { x = 400, y = -300 } }, BOUNDS, ASPECT, CONFIG)
			expectInside(frame, BOUNDS, ASPECT, "combattant éjecté")
			T.expectNear(frame.x, BOUNDS.right - 15 * ASPECT)
			T.expectNear(frame.y, BOUNDS.bottom + 15)
		end)

		T.it("ne dépasse jamais le cadre du stage, quels que soient les positions et le ratio d'écran", function()
			local random = makeRandom(64)
			for case = 1, 500 do
				local aspect = random(0.4, 3.5)
				local points = {}
				for _ = 1, math.floor(random(1, 5)) do
					table.insert(points, { x = random(-150, 150), y = random(-100, 150) })
				end
				local frame = CameraFraming.computeTarget(points, BOUNDS, aspect, CONFIG)
				expectInside(frame, BOUNDS, aspect, "cas " .. case)
			end
		end)

		T.it("laisse le cadre du stage l'emporter sur le zoom minimal sur un écran très large", function()
			local narrow = { left = -20, right = 20, bottom = -25, top = 55 }
			local frame = CameraFraming.computeTarget({ { x = 0, y = 0 } }, narrow, 2, CONFIG)
			T.expectNear(frame.halfHeight, 10)
			expectInside(frame, narrow, 2, "écran large")
		end)
	end)

	T.describe("CameraFraming.step", function()
		local startFrame = CameraFraming.computeTarget({ { x = -10, y = 3 } }, BOUNDS, ASPECT, CONFIG)
		local farTarget =
			CameraFraming.computeTarget({ { x = -10, y = 3 }, { x = 30, y = 25 } }, BOUNDS, ASPECT, CONFIG)

		T.it("ne bouge pas quand le cadre est déjà sur la cible", function()
			local state =
				CameraFraming.step(CameraFraming.newState(startFrame), startFrame, 1 / 60, BOUNDS, ASPECT, CONFIG)
			T.expectNear(state.frame.x, startFrame.x)
			T.expectNear(state.frame.y, startFrame.y)
			T.expectNear(state.frame.halfHeight, startFrame.halfHeight)
		end)

		T.it("démarre sans à-coup quand la cible saute (réapparition)", function()
			local state =
				CameraFraming.step(CameraFraming.newState(startFrame), farTarget, 1 / 60, BOUNDS, ASPECT, CONFIG)
			local gap = farTarget.x - startFrame.x
			local moved = state.frame.x - startFrame.x
			T.expect(moved > 0, "le cadre part vers la cible")
			-- Départ à vitesse nulle : moins de 2 % de l'écart parcouru à la première image
			T.expect(moved < gap * 0.02, string.format("première image trop brusque : %.3f sur %.3f", moved, gap))
		end)

		T.it("rejoint la cible sans la dépasser et sans sortir du cadre du stage", function()
			local state = CameraFraming.newState(startFrame)
			local previousX, previousHalf = startFrame.x, startFrame.halfHeight
			for _ = 1, 180 do
				state = CameraFraming.step(state, farTarget, 1 / 60, BOUNDS, ASPECT, CONFIG)
				expectInside(state.frame, BOUNDS, ASPECT, "pendant le lissage")
				T.expect(state.frame.x >= previousX - 1e-9, "x avance sans revenir en arrière")
				T.expect(state.frame.halfHeight >= previousHalf - 1e-9, "le dézoom ne revient pas en arrière")
				T.expect(state.frame.x <= farTarget.x + 1e-6, "x ne dépasse pas la cible")
				T.expect(state.frame.halfHeight <= farTarget.halfHeight + 1e-6, "le zoom ne dépasse pas la cible")
				previousX, previousHalf = state.frame.x, state.frame.halfHeight
			end
			T.expectNear(state.frame.x, farTarget.x, 0.01)
			T.expectNear(state.frame.y, farTarget.y, 0.01)
			T.expectNear(state.frame.halfHeight, farTarget.halfHeight, 0.01)
		end)

		T.it("donne le même résultat en une image longue ou en plusieurs courtes", function()
			local long = CameraFraming.step(CameraFraming.newState(startFrame), farTarget, 0.1, BOUNDS, ASPECT, CONFIG)
			local short = CameraFraming.newState(startFrame)
			for _ = 1, 10 do
				short = CameraFraming.step(short, farTarget, 0.01, BOUNDS, ASPECT, CONFIG)
			end
			T.expectNear(long.frame.x, short.frame.x, 1e-6)
			T.expectNear(long.frame.halfHeight, short.frame.halfHeight, 1e-6)
		end)

		T.it("reste dans le cadre du stage pendant un lissage le long d'un bord", function()
			-- Du coin haut droit, zoom maximal, vers le coin bas gauche, zoom minimal
			local from =
				CameraFraming.computeTarget({ { x = -68, y = -20 }, { x = 68, y = 50 } }, BOUNDS, ASPECT, CONFIG)
			local to = CameraFraming.computeTarget({ { x = -68, y = -20 } }, BOUNDS, ASPECT, CONFIG)
			local state = CameraFraming.newState(from)
			for _ = 1, 240 do
				state = CameraFraming.step(state, to, 1 / 60, BOUNDS, ASPECT, CONFIG)
				expectInside(state.frame, BOUNDS, ASPECT, "le long du bord")
			end
			T.expectNear(state.frame.x, to.x, 0.05)
			T.expectNear(state.frame.halfHeight, to.halfHeight, 0.05)
		end)
	end)

	T.describe("CameraFraming.step, continuité", function()
		-- Cette méthode permet de relever la plus forte chute de vitesse d'une image à l'autre (en fraction de la
		-- vitesse précédente) lorsqu'un lissage est rejoué image par image : une butée se voit comme un à-coup.
		local function worstSpeedDrop(from, to, aspect: number): (number, number)
			local dt = 1 / 60
			local state = CameraFraming.newState(from)
			local previous = { x = 0, y = 0, halfHeight = 0 }
			local worst, worstFrame = 0, 0
			for index = 1, 240 do
				local before = state.frame
				state = CameraFraming.step(state, to, dt, BOUNDS, aspect, CONFIG)
				for _, axis in { "x", "y", "halfHeight" } do
					local speed = math.abs(state.frame[axis] - before[axis]) / dt
					-- Sous 2 studs/s le mouvement ne se voit plus : la fin du lissage n'est pas un à-coup
					if previous[axis] > 2 then
						local drop = (previous[axis] - speed) / previous[axis]
						if drop > worst then
							worst, worstFrame = drop, index
						end
					end
					previous[axis] = speed
				end
			end
			return worst, worstFrame
		end

		T.it("ne bute pas sur le bord du stage en se décalant et en rezoomant à la fois", function()
			-- Mannequin en haut à droite retiré, joueur au bord gauche du sol : la caméra part à gauche et se resserre
			for _, aspect in { 16 / 9, 2.4, 4 / 3 } do
				local from =
					CameraFraming.computeTarget({ { x = -38, y = 3 }, { x = 60, y = 50 } }, BOUNDS, aspect, CONFIG)
				local to = CameraFraming.computeTarget({ { x = -38, y = 3 } }, BOUNDS, aspect, CONFIG)
				local worst, frame = worstSpeedDrop(from, to, aspect)
				T.expect(
					worst < 0.2,
					string.format("ratio %.2f : la vitesse chute de %.0f %% à l'image %d", aspect, worst * 100, frame)
				)
			end
		end)
	end)

	T.describe("CameraFraming.distance", function()
		T.it("convertit la demi-hauteur du cadre en distance selon le champ de vision", function()
			T.expectNear(CameraFraming.distance(15, 90), 15)
			T.expectNear(CameraFraming.distance(15, 40), 15 / math.tan(math.rad(20)))
		end)
	end)

	T.describe("CameraConfig", function()
		T.it("a des bornes de zoom cohérentes", function()
			local CameraConfig = Loader.new():require("src/shared/CameraConfig")
			T.expect(CameraConfig.MIN_FRAME_HEIGHT > 0, "zoom minimal positif")
			T.expect(CameraConfig.MIN_FRAME_HEIGHT < CameraConfig.MAX_FRAME_HEIGHT, "min < max")
			T.expect(CameraConfig.FIELD_OF_VIEW > 0 and CameraConfig.FIELD_OF_VIEW < 120, "champ de vision")
		end)
	end)
end
