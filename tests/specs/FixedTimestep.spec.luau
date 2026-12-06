-- Vérifie l'horloge à pas fixe : nombre de ticks par image, et régularité du mouvement affiché (position
-- interpolée) quand la cadence des images ne tombe pas sur celle de la simulation.
return function(T, Loader)
	local FixedTimestep = Loader.new():require("src/shared/FixedTimestep")

	local TICK = 1 / 60
	local MAX_TICKS = 5

	T.describe("FixedTimestep.advance", function()
		T.it("simule un tick par image à 60 images par seconde", function()
			local accumulator = 0
			for _ = 1, 120 do
				local ticks
				ticks, accumulator = FixedTimestep.advance(accumulator, TICK, TICK, MAX_TICKS)
				T.expectEqual(ticks, 1)
			end
			T.expectNear(accumulator, 0, 1e-9)
		end)

		T.it("simule autant de ticks que de temps écoulé, quelle que soit la cadence des images", function()
			for _, fps in { 24, 30, 48, 75, 144, 240 } do
				local accumulator, total = 0, 0
				for _ = 1, fps * 2 do
					local ticks
					ticks, accumulator = FixedTimestep.advance(accumulator, 1 / fps, TICK, MAX_TICKS)
					total += ticks
				end
				T.expect(math.abs(total - 120) <= 1, string.format("%d images/s : %d ticks en 2 s", fps, total))
			end
		end)

		T.it("abandonne le retard d'une image très longue au lieu de le rattraper", function()
			local ticks, accumulator = FixedTimestep.advance(0, 2, TICK, MAX_TICKS)
			T.expectEqual(ticks, MAX_TICKS)
			T.expectEqual(accumulator, 0)
		end)
	end)

	T.describe("FixedTimestep, continuité de l'affichage", function()
		-- Cette méthode permet de mesurer l'écart maximal entre la vitesse affichée et la vitesse réelle lorsqu'un
		-- corps à vitesse constante est simulé à pas fixe et affiché par interpolation, image par image.
		local function worstSpeedError(frameTimes: { number }, speed: number): number
			local accumulator = 0
			local previous, current = 0, 0
			local lastShown: number? = nil
			local worst = 0
			local simulated = 0
			for _, dt in frameTimes do
				local ticks
				ticks, accumulator = FixedTimestep.advance(accumulator, dt, TICK, MAX_TICKS)
				for _ = 1, ticks do
					previous = current
					current += speed * TICK
				end
				simulated += ticks
				local shown = previous + (current - previous) * FixedTimestep.alpha(accumulator, TICK)
				-- L'affichage suit la simulation avec un tick de retard : la mesure commence une fois ce tick écoulé
				if simulated >= 2 then
					if lastShown then
						worst = math.max(worst, math.abs((shown - lastShown) / dt - speed))
					end
					lastShown = shown
				end
			end
			return worst
		end

		T.it("affiche une vitesse constante à toute cadence d'images régulière", function()
			for _, fps in { 30, 48, 60, 75, 144, 240 } do
				local frames = table.create(fps * 2, 1 / fps)
				local worst = worstSpeedError(frames, 30)
				T.expect(worst < 1e-6, string.format("%d images/s : écart de vitesse %.6f studs/s", fps, worst))
			end
		end)

		T.it("affiche une vitesse constante avec des images de durée irrégulière", function()
			local seed = 7
			local frames = {}
			for index = 1, 600 do
				seed = (seed * 1103515245 + 12345) % 2147483648
				-- Entre 4 et 30 ms : de 240 à 33 images par seconde, mélangées
				frames[index] = 0.004 + 0.026 * (seed / 2147483648)
			end
			local worst = worstSpeedError(frames, 30)
			T.expect(worst < 1e-6, string.format("écart de vitesse %.6f studs/s", worst))
		end)
	end)
end
