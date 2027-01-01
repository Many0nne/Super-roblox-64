-- Un pied posé ne glisse pas (issue #144) : pendant un coup au sol, de chaque personnage, un pied au sol ne bouge pas de plus de 0,15 stud
-- d'un tick au suivant, avance du coup comprise. Exceptions, nommées ici une à une : la Ruée, un pas, un tour. Mesures :
-- `lune run tools/measure-footing.luau`.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local Footing = loader:require("tests/lib/Footing")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Shown = loader:require("tests/lib/Shown")

	-- Coups où il glisse ou tourne exprès : premier et dernier tick, et pourquoi
	local MOVING = {
		Novice = {
			DashAttack = { 1, 33, "la Ruée : il glisse sur la hanche jusqu'à l'arrêt" },
			ThrowBack = { 12, 46, "il tourne sur lui-même avec sa cible" },
			GetUpAttack = { 1, 19, "encore couché, il ramène ses jambes" },
		},
		Chud = {
			DashAttack = { 1, 57, "la Ruée : la chaise roule, puis il glisse sur le visage" },
			ThrowBack = { 1, 66, "il fait passer sa prise d'un côté à l'autre" },
			GetUpAttack = { 1, 25, "encore couché, puis il se retourne entre ses deux frappes" },
		},
	}
	-- Pas d'un personnage dessiné : il change de dessin d'un coup, le pied avec. Tick -> pied qui bouge ; l'autre ne bouge pas
	local STEPS = {
		Chud = {
			GroundNeutral = { [1] = "Right", [6] = "Left", [18] = "Left", [23] = "Right" },
			TiltForward = { [1] = "Right", [15] = "Left", [29] = "Left", [39] = "Right" },
			TiltDown = { [1] = "Right", [39] = "Right" },
			SmashForward = { [1] = "Right", [12] = "Left" },
			SmashUp = { [1] = "Right", [45] = "Right" },
			SmashDown = { [1] = "Right", [9] = "Left", [34] = "Left", [49] = "Right" },
			Grab = { [1] = "Right", [15] = "Right" },
			LedgeAttack = { [1] = "Right" },
			GetUpAttack = { [35] = "Right" },
			ThrowForward = { [1] = "Right", [14] = "Left", [21] = "Left", [27] = "Right" },
		},
	}

	-- Cette méthode permet de lister les coups au sol d'un personnage dont on voit le geste ou le dessin : les spéciaux, qui se lancent aussi
	-- en l'air, et la roulade, qui roule, n'en sont pas.
	local function grounded(character): { string }
		local slots = {}
		for _, slot in Moves.ORDER do
			local move = character.moves[slot]
			if move and not move.air and not move.anywhere and not move.travel then
				if move.animation or character.drawings then
					table.insert(slots, slot)
				end
			end
		end
		return slots
	end

	T.describe("Appui des pieds pendant un coup au sol", function()
		for id, character in Characters do
			local moving, steps = MOVING[id], STEPS[id] or {}
			for _, slot in grounded(character) do
				T.it(id .. " " .. slot .. " : un pied posé ne glisse pas", function()
					local free, step = moving[slot], steps[slot] or {}
					for index, row in Footing.trace(character, slot) do
						local tick = index - 1
						if free and tick >= free[1] and tick <= free[2] then
							continue
						end
						for side, foot in row.feet do
							T.expect(
								foot.slip <= Footing.SLIP or step[tick] == side,
								string.format("tick %d, pied %s : %.2f stud", tick, side, foot.slip)
							)
						end
					end
				end)
			end

			T.it(id .. " : n'avance d'un bloc que pendant la Ruée et l'attaque de remontée du Novice", function()
				for _, slot in grounded(character) do
					local far = 0
					for tick = 1, Moves.duration(character.moves[slot]) do
						far = math.max(far, math.abs(Moves.advance(character.moves[slot], tick)))
					end
					local allowed = slot == "DashAttack" or (id == "Novice" and slot == "LedgeAttack")
					T.expect(allowed or far < 1e-6, string.format("%s : %.2f studs", slot, far))
				end
			end)
		end

		T.it("voit un corps qui glisse sur ses pieds posés", function()
			local novice = table.clone(Characters.Novice)
			novice.moves = table.clone(novice.moves)
			local move = table.clone(novice.moves.TiltDown)
			-- Le défaut d'origine : 2,3 studs d'avance en cinq ticks, pieds au sol
			move.motion = { { from = 1, to = 5, vx = 2.3 / 5 * 60 } }
			novice.moves.TiltDown = move
			local worst = 0
			for _, row in Footing.trace(novice, "TiltDown") do
				worst = math.max(worst, row.feet.Left.slip)
			end
			T.expect(worst > 2.3 / 5 - 0.05, "glisse vue : " .. worst)
		end)

		T.it("laisse un pied rouler sur sa pointe : talon qui décolle, pointe fixe", function()
			local novice = Characters.Novice
			for index, row in Footing.trace(novice, "GroundNeutral") do
				if index > 2 and index < 7 then
					T.expect(row.feet.Right.down, "la pointe reste au sol au tick " .. index - 1)
				end
			end
		end)
	end)

	T.describe("Zones de frappe", function()
		-- Un dessin du Chud est jugé au trait près par tools/blender/build_chud.py (« zone de frappe couverte ») ; ici, d'après ses pièces
		for id, character in Characters do
			T.it(id .. " : ne touche jamais là où ni membre ni accessoire n'est dessiné", function()
				for _, slot in Moves.ORDER do
					local move = character.moves[slot]
					-- Projection arrière : c'est la cible qui frappe
					local judged = move and not move.anywhere and slot ~= "ThrowBack"
					if not judged or not (move.animation or character.drawings) then
						continue
					end
					for index, zone in move.hitboxes do
						for tick = zone.from, zone.to do
							local x, y = Hitboxes.center(zone, tick)
							local gap = Shown.gap(Shown.hulls(character, slot, tick), x, y)
							T.expect(
								gap <= 0.55,
								string.format("%s, zone %d, tick %d : à %.2f stud", slot, index, tick, gap)
							)
						end
					end
				end
			end)
		end

		T.it("voit une zone qui flotte dans le dos de celui qui frappe", function()
			-- Le défaut d'origine : une zone laissée derrière lui par un corps qui a avancé
			local hulls = Shown.hulls(Characters.Chud, "SmashForward", 12)
			T.expect(Shown.gap(hulls, -2.4, 2.2) > 0.55)
		end)
	end)

	T.describe("Corps en l'air", function()
		T.it("reste sur sa trajectoire : il ne se jette pas de plus d'un stud en une image vers la cible", function()
			for _, slot in { "AirUp", "AirDown" } do
				local before = 0
				for _, key in Characters.Novice.moves[slot].animation.keys do
					local at = key.pose.px or 0
					T.expect(math.abs(at - before) <= 1, string.format("%s, tick %d : %.2f", slot, key.at, at - before))
					before = at
				end
			end
		end)
	end)
end
