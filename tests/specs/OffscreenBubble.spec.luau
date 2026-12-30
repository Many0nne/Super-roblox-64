-- Vérifie la bulle d'un combattant hors de l'image : quand elle apparaît et disparaît, sa place, sa taille (mesurée sur la vidéo
-- de référence), sa flèche, l'interface évitée, et l'entrée en scène.
return function(T, Loader)
	local loader = Loader.new()
	local OffscreenBubble = loader:require("src/shared/OffscreenBubble")
	local ReferenceScale = loader:require("src/shared/ReferenceScale")
	local CONFIG = loader:require("src/shared/BubbleConfig")
	local LIMITS = loader:require("src/shared/Stages/MainStage").blastZone

	local FRAME = { x = 0, y = 0, halfHeight = 20 }
	local WIDE = 16 / 9

	-- Cette méthode permet de décrire un écran lorsqu'un test en a besoin ; marges de la place libre : gauche, droite, haut, bas.
	local function screenOf(width: number, height: number, left: number?, right: number?, top: number?, bottom: number?)
		return {
			width = width,
			height = height,
			free = { left = left or 0, right = width - (right or 0), top = top or 0, bottom = height - (bottom or 0) },
		}
	end
	local REFERENCE = screenOf(300, 220)
	local SCREENS = {
		{ name = "16:9", screen = screenOf(1920, 1080, 0, 0, 58, 102) },
		{ name = "2,40", screen = screenOf(1728, 720, 0, 0, 58, 102) },
		{ name = "tablette", screen = screenOf(1179, 819, 0, 0, 58, 102) },
		{ name = "petit téléphone", screen = screenOf(799, 359, 47, 47, 58, 123) },
	}

	-- Cette méthode permet de donner les pieds d'un combattant lorsque le test raisonne sur le milieu de son corps.
	local function feetAt(x: number, y: number)
		return { x = x, y = y - CONFIG.BODY }
	end

	-- Cette méthode permet de vérifier que la bulle et sa flèche tiennent dans la place libre lorsqu'un test en pose une.
	local function expectFits(bubble, screen, label: string)
		local room, free = CONFIG.ROOM * bubble.unit - 0.001, screen.free
		T.expect(
			bubble.x - room >= free.left
				and bubble.x + room <= free.right
				and bubble.y - room >= free.top
				and bubble.y + room <= free.bottom,
			string.format("%s : bulle en %.0f ; %.0f, place %.0f", label, bubble.x, bubble.y, room)
		)
	end

	T.describe("OffscreenBubble.isOut", function()
		T.it("attend que le corps entier ait passé le bord, de chaque côté", function()
			local halfWidth = FRAME.halfHeight * WIDE
			for _, side in { -1, 1 } do
				T.expect(
					not OffscreenBubble.isOut(feetAt(side * halfWidth, 0), FRAME, WIDE, false, CONFIG),
					"à moitié visible"
				)
				T.expect(
					not OffscreenBubble.isOut(feetAt(0, side * 20), FRAME, WIDE, false, CONFIG),
					"à moitié visible"
				)
				-- La moitié d'un corps debout fait 2,6 studs : à 3 du bord, il n'en reste rien
				T.expect(OffscreenBubble.isOut(feetAt(side * (halfWidth + 3), 0), FRAME, WIDE, false, CONFIG), "sorti")
				T.expect(OffscreenBubble.isOut(feetAt(0, side * 23), FRAME, WIDE, false, CONFIG), "sorti")
			end
		end)

		T.it("ne clignote pas pour un corps qui tremble sur le bord", function()
			local changes, out = 0, false
			for index = 1, 60 do
				local y = 20 + CONFIG.INWARD + (if index % 2 == 0 then 0.2 else -0.2)
				local now = OffscreenBubble.isOut(feetAt(0, y), FRAME, WIDE, out, CONFIG)
				changes += if now ~= out then 1 else 0
				out = now
			end
			T.expectEqual(changes, 1)
			T.expect(not OffscreenBubble.isOut(feetAt(0, 21), FRAME, WIDE, true, CONFIG), "revenu")
		end)
	end)

	T.describe("OffscreenBubble.size", function()
		T.it("suit le zoom et s'arrête à 3", function()
			-- Cette méthode permet de donner la taille de la bulle lorsque la demi-hauteur du cadre est donnée en unités.
			local function sizeAt(units: number)
				local frame = { x = 0, y = 0, halfHeight = ReferenceScale.length(units) }
				return OffscreenBubble.size(frame, REFERENCE, CONFIG)
			end
			T.expectNear(sizeAt(3666.7), 1, 0.001)
			T.expectNear(sizeAt(1833.3), 2, 0.001)
			T.expectNear(sizeAt(861), 3, 0.001)
		end)

		T.it("se réduit quand la place libre manque", function()
			local screen = screenOf(800, 220, 0, 0, 60, 100)
			T.expectNear(OffscreenBubble.size({ x = 0, y = 0, halfHeight = 11 }, screen, CONFIG), 1.5, 0.001)
		end)
	end)

	T.describe("OffscreenBubble.place", function()
		T.it("pose la bulle à la place mesurée sur la vidéo", function()
			-- Bulle de gauche à 280,1 s : centre à 100,5 points à gauche du milieu, 36 au-dessus, diamètre de 49,6
			local frame = { x = 0, y = 0, halfHeight = ReferenceScale.length(3666.7 / 2.225) }
			local studs = frame.halfHeight / 110
			local feet = { x = -201 * studs, y = 72 * studs - CONFIG.AIM }
			local bubble = OffscreenBubble.place(feet, frame, REFERENCE, CONFIG)
			T.expectNear(bubble.x - 150, -100.5, 0.1)
			T.expectNear(bubble.y - 110, -36, 0.1)
			T.expectNear(2 * CONFIG.RING_RADIUS * bubble.unit, 49.6, 0.5)
		end)

		T.it("reste sur la ligne du centre au combattant, flèche dans le même sens", function()
			for _, at in { { -90, 10 }, { 60, 60 }, { 5, -50 }, { 0, 70 }, { 80, 0 } } do
				local feet = { x = at[1], y = at[2] - CONFIG.AIM }
				local bubble = OffscreenBubble.place(feet, FRAME, REFERENCE, CONFIG)
				local expected = math.atan2(-at[2], at[1])
				T.expectNear(math.atan2(bubble.y - 110, bubble.x - 150), expected, 0.001)
				T.expectNear(bubble.angle, expected, 0.001)
			end
		end)

		T.it("tient dans la place libre de chaque écran, tout autour du cadre", function()
			for _, case in SCREENS do
				for _, halfHeight in { 10, 17, 35, 60 } do
					local frame = { x = 12, y = 6, halfHeight = halfHeight }
					for degrees = 0, 355, 5 do
						local angle = math.rad(degrees)
						local feet = { x = 12 + 150 * math.cos(angle), y = 6 + 150 * math.sin(angle) }
						local bubble = OffscreenBubble.place(feet, frame, case.screen, CONFIG)
						expectFits(bubble, case.screen, case.name .. " " .. degrees .. "°")
					end
				end
			end
		end)

		T.it("glisse sans saut quand le combattant fait le tour", function()
			for _, case in SCREENS do
				local previous = nil
				for step = 0, 720 do
					local angle = math.rad(step / 2)
					local feet = { x = 80 * math.cos(angle), y = 80 * math.sin(angle) }
					local bubble = OffscreenBubble.place(feet, { x = 0, y = 0, halfHeight = 25 }, case.screen, CONFIG)
					if previous then
						local moved = math.sqrt((bubble.x - previous.x) ^ 2 + (bubble.y - previous.y) ^ 2)
						T.expect(moved < case.screen.width * 0.02, string.format("%s : saut de %.0f", case.name, moved))
					end
					previous = bubble
				end
			end
		end)

		T.it("vise le combattant depuis une bulle écartée des panneaux", function()
			local screen = SCREENS[4].screen
			local bubble = OffscreenBubble.place({ x = 0, y = -60 }, FRAME, screen, CONFIG)
			T.expectNear(bubble.x, screen.width / 2, 0.001)
			T.expectNear(bubble.angle, math.pi / 2, 0.001)
			T.expectNear(bubble.y + CONFIG.ROOM * bubble.unit, screen.free.bottom, 0.001)
		end)
	end)

	T.describe("OffscreenBubble.update", function()
		-- Cette méthode permet d'avancer la mémoire d'une image lorsqu'un test suit des combattants.
		local function update(memory, fighters, now: number)
			return OffscreenBubble.update(memory, fighters, FRAME, REFERENCE, LIMITS, now, CONFIG)
		end

		T.it("montre chaque combattant sorti, et l'oublie quand il quitte le jeu", function()
			local memory = {}
			update(memory, { a = feetAt(0, 0), b = feetAt(5, 0), c = feetAt(9, 0) }, 0)
			local bubbles = update(memory, { a = feetAt(-60, 0), b = feetAt(60, 0), c = feetAt(9, 0) }, 0.1)
			T.expect(bubbles.a ~= nil and bubbles.b ~= nil and bubbles.c == nil, "deux sortis, un visible")
			T.expect(bubbles.a.x < bubbles.b.x, "chacun de son côté")
			bubbles = update(memory, { b = feetAt(60, 0) }, 0.2)
			T.expect(bubbles.a == nil and memory.a == nil, "hors limites : oublié")
		end)

		T.it("ne montre pas un combattant chargé au-dessus des limites avant d'être posé", function()
			local memory = {}
			for frame = 0, 240 do
				T.expect(update(memory, { a = { x = 0, y = 100 } }, frame / 60).a == nil, "chargement")
			end
			T.expect(update(memory, { a = feetAt(0, 0) }, 4.1).a == nil, "posé")
			T.expect(update(memory, { a = feetAt(0, 40) }, 4.2).a ~= nil, "sorti ensuite")
		end)

		T.it("laisse la caméra rejoindre un combattant qui apparaît, puis le montre s'il reste dehors", function()
			local memory = {}
			T.expect(update(memory, { a = feetAt(50, 0) }, 0).a == nil, "la caméra arrive")
			T.expect(update(memory, { a = feetAt(50, 0) }, 0.5).a == nil, "la caméra arrive")
			T.expect(update(memory, { a = feetAt(50, 0) }, 1.1).a ~= nil, "partie rejointe en cours")
		end)
	end)
end
