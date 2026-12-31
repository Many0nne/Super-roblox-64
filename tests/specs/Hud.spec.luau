-- Vérifie les calculs du HUD de combat (issue #161) : taille selon l'écran (Shared.HudLayout), ce qui arrive à un combattant
-- (Shared.HudState) et mouvements du chiffre, qui revient toujours à sa place (Shared.HudMotion).
return function(T, Loader)
	local loader = Loader.new()
	local HudConfig = loader:require("src/shared/HudConfig")
	local HudLayout = loader:require("src/shared/HudLayout")
	local HudMotion = loader:require("src/shared/HudMotion")
	local HudState = loader:require("src/shared/HudState")
	local GameConfig = loader:require("src/shared/GameConfig")
	local BotConfig = loader:require("src/shared/Bots/BotConfig")
	local InterfaceConfig = loader:require("src/shared/InterfaceConfig")

	local MOTION = HudConfig.Motion
	local HIT_TIME = MOTION.HIT_RISE + MOTION.HIT_FALL

	-- Cette méthode permet de décrire un combattant lorsqu'un test en a besoin.
	local function fighter(percent: number, lives: number, training: boolean?)
		return { percent = percent, lives = lives, training = training == true }
	end

	T.describe("HudLayout", function()
		-- Largeur, hauteur, forme attendue, hauteur couverte au plus
		local SCREENS = {
			{ "1080p", 1920, 1080, "Full", 102 },
			{ "720p", 1280, 720, "Full", 102 },
			{ "petite fenêtre", 1288, 548, "Full", 90 },
			{ "tablette", 1180, 820, "Full", 102 },
			{ "petit téléphone", 705, 338, "Compact", 51 },
			{ "iPhone", 750, 372, "Compact", 56 },
			{ "téléphone debout", 360, 700, "Compact", 50 },
			{ "fenêtre étroite", 640, 700, "Compact", 65 },
		}
		for _, case in SCREENS do
			local name, width, height, style, most = table.unpack(case)
			T.it("tient à quatre sur un écran : " .. name, function()
				local layout = HudLayout.fit(width, height, 4)
				T.expectEqual(layout.style, style)
				local blocks = HudConfig.Styles[style]
				local covered = (blocks.height + blocks.bottom) * layout.scale
				T.expect(covered <= most, string.format("hauteur %.1f", covered))
				T.expect(HudLayout.rowWidth(style, 4) * layout.scale <= width, "largeur")
			end)
		end

		T.it("laisse libres les coins du bas d'un petit téléphone", function()
			local layout = HudLayout.fit(705, 338, 4)
			local side = (705 - HudLayout.rowWidth(layout.style, 4) * layout.scale) / 2
			T.expect(side >= 140, string.format("%.1f points", side))
		end)

		T.it("garde la même taille d'un combattant à quatre", function()
			local alone, four = HudLayout.fit(1100, 800, 1), HudLayout.fit(1100, 800, 4)
			T.expectEqual(alone.scale, four.scale)
		end)

		T.it("retrouve la place d'un joueur d'après sa couleur, aucune pour le mannequin", function()
			for index, color in GameConfig.PLAYER_COLORS do
				T.expectEqual(HudLayout.seat(color[1] + 0.4, color[2], color[3] - 0.4), index)
				T.expect(InterfaceConfig.PLAYER_SHAPES[index] ~= nil, "une forme par joueur")
			end
			T.expectEqual(HudLayout.seat(226, 88, 88), nil)
		end)

		T.it("place un numéro sur chaque forme, dans les deux tailles", function()
			for _, style in HudConfig.Styles do
				for _, shape in InterfaceConfig.PLAYER_SHAPES do
					T.expect(style.numbers[shape] ~= nil, shape)
				end
			end
		end)

		T.it("donne à la décimale une taille entière, la seule que Roblox accepte dans un texte enrichi", function()
			for name, style in HudConfig.Styles do
				T.expect(style.percent.decimalSize % 1 == 0, name)
			end
		end)

		T.it("garde un gros coup dans son bloc : trois chiffres, au plus fort du grossissement", function()
			for name, style in HudConfig.Styles do
				local width = HudLayout.percentWidth(name, 288)
				local grown = (MOTION.HIT_SCALE.max - 1) * (1 - MOTION.HIT_PIVOT) * width
				local right = style.percent.x + width + grown
				T.expect(right <= style.width + style.gap, string.format("%s : %.1f", name, right))
			end
		end)
	end)

	T.describe("HudState", function()
		local Statuses = HudState.Statuses
		T.it("donne l'état d'un combattant", function()
			T.expectEqual(HudState.status(fighter(0, 3)), Statuses.Playing)
			T.expectEqual(HudState.status(fighter(0, 1)), Statuses.LastLife)
			T.expectEqual(HudState.status(fighter(0, 0)), Statuses.Eliminated)
			T.expectEqual(HudState.status(fighter(0, -1, true)), Statuses.Training)
			T.expectEqual(HudState.status(fighter(0, -1)), Statuses.Uncounted)
		end)

		T.it("n'annonce rien à la première apparition ni quand la partie recommence", function()
			for _, events in { HudState.events(nil, fighter(80, 1)), HudState.events(fighter(0, 0), fighter(0, 3)) } do
				T.expect(
					not (events.damage or events.dropped or events.lostLife or events.lastLife or events.eliminated)
				)
			end
		end)

		T.it("annonce les dégâts, la vie perdue, la dernière vie et l'élimination", function()
			T.expectEqual(HudState.events(fighter(10, 3), fighter(28, 3)).damage, 18)
			T.expect(HudState.events(fighter(90, 3), fighter(0, 3)).dropped)
			local lost = HudState.events(fighter(0, 3), fighter(0, 2))
			T.expectEqual(lost.lostLife, 3)
			T.expect(not lost.lastLife and not lost.eliminated)
			T.expect(HudState.events(fighter(0, 2), fighter(0, 1)).lastLife)
			local out = HudState.events(fighter(0, 1), fighter(0, 0))
			T.expect(out.eliminated and not out.lastLife)
		end)

		T.it("ne prend pas pour un coup un pourcentage donné par le panneau des bots", function()
			for _, percent in BotConfig.PERCENTS do
				T.expectEqual(HudState.events(fighter(0, -1, true), fighter(percent, -1, true)).damage, nil)
			end
		end)

		T.it("ne prend pas l'entraînement pour une vie perdue", function()
			T.expectEqual(HudState.events(fighter(0, 3), fighter(0, -1, true)).lostLife, nil)
		end)
	end)

	T.describe("HudMotion", function()
		T.it("grossit selon la force du coup, puis revient exactement à sa taille et à sa place", function()
			local light, heavy = HudMotion.hit(nil, 1, 10), HudMotion.hit(nil, 25, 10)
			T.expectEqual(HudMotion.scale(light, 10 + MOTION.HIT_RISE), MOTION.HIT_SCALE.min)
			T.expectEqual(HudMotion.scale(heavy, 10 + MOTION.HIT_RISE), MOTION.HIT_SCALE.max)
			for _, punch in { light, heavy } do
				local after = 10 + HIT_TIME + 0.001
				T.expect(HudMotion.rested(punch, after))
				T.expectEqual(HudMotion.scale(punch, after), 1)
				local x, y = HudMotion.offset(punch, 50, after)
				T.expect(x == 0 and y == 0, "sans dérive")
			end
		end)

		T.it("ne grossit ni ne tremble sans fin sous des coups rapprochés", function()
			local punch, now = nil, 0
			for index = 1, 200 do
				punch = HudMotion.hit(punch, if index % 3 == 0 then 30 else 3, now)
				for step = 0, 3 do
					local at = now + step / 60
					local x, y = HudMotion.offset(punch, 60, at)
					T.expect(HudMotion.scale(punch, at) <= MOTION.HIT_SCALE.max + 1e-9, "échelle")
					T.expect(HudMotion.scale(punch, at) >= 1 - 1e-9, "échelle")
					T.expect(math.max(math.abs(x), math.abs(y)) <= MOTION.HIT_SHAKE.max + 1e-9, "tremblement")
				end
				now += 3 / 60
			end
			T.expectEqual(HudMotion.scale(punch, now + HIT_TIME), 1)
		end)

		T.it("part de l'échelle du moment : aucun saut quand un coup en suit un autre", function()
			local first = HudMotion.hit(nil, 18, 0)
			local before = HudMotion.scale(first, 0.1)
			T.expectEqual(HudMotion.scale(HudMotion.hit(first, 3, 0.1), 0.1), before)
		end)

		T.it("ne tremble en continu qu'au-dessus du seuil de danger", function()
			local x, y = HudMotion.offset(nil, MOTION.DANGER_PERCENT, 0.11)
			T.expect(x == 0 and y == 0, "au seuil")
			x, y = HudMotion.offset(nil, MOTION.DANGER_PERCENT + 1, 0.11)
			T.expect(x ~= 0 or y ~= 0, "au-dessus")
		end)

		T.it("donne la couleur des paliers et la garde au-delà du dernier", function()
			for _, step in HudConfig.PERCENT_COLORS do
				T.expectEqual(table.concat(HudMotion.color(step.percent), " "), table.concat(step.color, " "))
			end
			T.expectEqual(table.concat(HudMotion.color(999), " "), table.concat(HudMotion.color(250), " "))
			T.expectEqual(HudMotion.color(25)[3], (255 + 120) / 2)
		end)

		T.it("fait sauter la tête d'une vie perdue, puis la fait sortir du bloc", function()
			local _, start = HudMotion.fallingHead(5, 5)
			local _, finish = HudMotion.fallingHead(5, 5 + MOTION.HEAD_TIME)
			local highest = 0
			for step = 0, 40 do
				local _, y = HudMotion.fallingHead(5, 5 + step / 40 * MOTION.HEAD_TIME)
				highest = math.min(highest, y)
			end
			T.expect(math.abs(start) < 1e-9 and finish > 1.2 and highest < -0.1, "trajet")
		end)

		T.it("ramène le pourcentage à zéro et éteint l'éclair, même en mouvements réduits", function()
			T.expectEqual(HudMotion.count(137.5, 0, 0, 0), 137.5)
			T.expectEqual(HudMotion.count(137.5, 0, 0, MOTION.COUNT_TIME), 0)
			T.expectEqual(HudMotion.flash(0, 0.02, false), 1)
			T.expectNear(HudMotion.flash(0, MOTION.FLASH_HOLD + MOTION.FLASH_FADE, false), 0, 1e-9)
			T.expectEqual(HudMotion.flash(0, MOTION.REDUCED_FADE, true), 0)
		end)
	end)
end
