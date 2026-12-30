-- Vérifie la règle de l'usure des coups (issue #104, Shared.Combat.Staleness) : facteur selon le rang, exécution en cours, file,
-- arrondi. Ce qu'en fait le serveur est dans StalenessServer.spec.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Staleness = loader:require("src/shared/Combat/Staleness")

	-- Cette méthode permet de monter une file lorsqu'on liste ses coups du plus ancien au plus récent (numéros 1, 2, 3…).
	local function queueOf(...)
		local queue = {}
		for number, slot in { ... } do
			queue = Staleness.push(queue, slot, number)
		end
		return queue
	end

	T.describe("Usure des coups : facteur", function()
		T.it("dépend du rang du même coup, le plus récent d'abord, et s'efface au cinquième", function()
			for _, case in
				{
					{ {}, 1 },
					{ { "A" }, 0.75 },
					{ { "A", "B" }, 0.82 },
					{ { "A", "B", "C" }, 0.89 },
					{ { "A", "B", "C", "D" }, 0.96 },
					{ { "A", "B", "C", "D", "E" }, 1 },
					{ { "B", "C" }, 1 },
				}
			do
				local queue = queueOf(table.unpack(case[1]))
				T.expectEqual(Staleness.factor(queue, "A", 99), case[2], table.concat(case[1], " "))
			end
		end)

		T.it("ne se cumule pas : seul le premier rang trouvé compte", function()
			T.expectEqual(Staleness.factor(queueOf("A", "A", "A", "A", "A"), "A", 99), 0.75)
			T.expectEqual(Staleness.factor(queueOf("A", "A", "A", "B"), "A", 99), 0.82)
		end)

		T.it("ignore la même exécution, sans rang si c'est la plus récente", function()
			T.expectEqual(Staleness.factor(queueOf("A"), "A", 1), 1)
			T.expectEqual(Staleness.factor(queueOf("A", "A"), "A", 2), 0.75, "la précédente garde le premier rang")
			T.expectEqual(Staleness.factor(queueOf("A", "B", "C", "D", "A"), "A", 5), 0.96, "cinquième entrée lue")
			T.expectEqual(Staleness.factor(queueOf("A", "A", "B"), "A", 2), 0.89, "plus ancienne, elle prend un rang")
		end)
	end)

	T.describe("Usure des coups : file", function()
		T.it("garde cinq coups, le plus récent en tête", function()
			local queue = queueOf("A", "B", "C", "D", "E", "F")
			T.expectEqual(#queue, 5)
			T.expectEqual(queue[1].slot, "F")
			T.expectEqual(queue[5].slot, "B")
		end)

		T.it("ne retient une exécution qu'une fois, sans modifier la file reçue", function()
			local queue = queueOf("A", "B")
			T.expectEqual(Staleness.push(queue, "A", 1), queue)
			T.expectEqual(#Staleness.push(queue, "A", 3), 3)
			T.expectEqual(#queue, 2)
		end)
	end)

	T.describe("Usure des coups : dégâts", function()
		T.it("arrondit au-dessus un coup usé, comme la référence", function()
			for _, case in { { 13, 10 }, { 10, 8 }, { 3, 3 }, { 17, 13 }, { 12, 9 }, { 16, 12 }, { 18, 14 } } do
				T.expectEqual(Staleness.damage(case[1], 0.75), case[2], case[1] .. " points")
			end
			T.expectEqual(Staleness.damage(50, 0.82), 41, "pas un point de trop par erreur de calcul")
		end)

		T.it("ne fait jamais plus que les dégâts pleins, décimales comprises", function()
			for tenth = 1, 400 do
				for _, factor in { 0.75, 0.82, 0.89, 0.96 } do
					T.expect(Staleness.damage(tenth / 10, factor) <= tenth / 10, tenth / 10 .. " × " .. factor)
				end
			end
			T.expectEqual(Staleness.damage(1.5, 0.96), 1.5)
		end)

		T.it("rend un coup frais tel quel, et ne touche jamais au kit", function()
			for id, character in Characters do
				for _, slot in Moves.filledSlots(character.moves) do
					local hit = character.moves[slot].hit
					if hit then
						local before = hit.damage
						T.expectEqual(Staleness.hit(hit, 1), hit, id .. " " .. slot)
						local worn = Staleness.hit(hit, 0.75)
						T.expect(worn ~= hit and hit.damage == before, "copie")
						T.expectEqual(worn.baseKnockback, hit.baseKnockback)
						T.expectEqual(worn.hitlag, hit.hitlag)
					end
				end
			end
			T.expectEqual(Staleness.damage(19.3, 1), 19.3, "charge frais : pas d'arrondi")
		end)
	end)
end
