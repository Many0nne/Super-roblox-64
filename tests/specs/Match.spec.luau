-- Vérifie les règles de la partie (Shared.Combat.Match) : vies, élimination, fin de partie, vainqueur, relance.
return function(T, Loader)
	T.describe("Match : abandon", function()
		local Match = Loader.new():require("src/shared/Combat/Match")
		T.it("donne la partie au dernier qui reste, seulement s'il est en vie et seul", function()
			local match = Match.join(Match.join(Match.new(1), "A"), "B")
			T.expectEqual(Match.forfeited(match), nil, "ils sont encore deux")
			T.expectEqual((Match.forfeited(Match.leave(match, "A")) :: any).winner, "B")
			T.expectEqual(Match.forfeited(Match.leave(Match.loseLife(match, "B"), "A")), nil)
			T.expectEqual(Match.forfeited(Match.new(1)), nil)
		end)
	end)

	local loader = Loader.new()
	local Match = loader:require("src/shared/Combat/Match")
	local CombatConfig = loader:require("src/shared/CombatConfig")

	local LIVES = CombatConfig.LIVES

	-- Cette méthode permet de créer une partie avec les combattants donnés lorsqu'un test démarre un scénario.
	local function matchOf(ids: { string })
		local match = Match.new(LIVES)
		for _, id in ids do
			match = Match.join(match, id)
		end
		return match
	end

	-- Cette méthode permet de retirer plusieurs vies à un combattant lorsqu'un test rejoue une partie.
	local function knockOut(match, id: string, times: number)
		for _ = 1, times do
			match = Match.loseLife(match, id)
		end
		return match
	end

	T.describe("Match", function()
		T.it("donne trois vies à chaque combattant", function()
			T.expectEqual(LIVES, 3)
			local match = matchOf({ "a", "b" })
			T.expectEqual(Match.livesOf(match, "a"), 3)
			T.expectEqual(Match.livesOf(match, "b"), 3)
			T.expectEqual(Match.livesOf(match, "inconnu"), 0)
			T.expectEqual(table.concat(match.order, ","), "a,b")
			T.expectEqual(Match.join(match, "a"), match, "rejoindre deux fois ne change rien")
		end)

		T.it("retire une vie par sortie des limites, jusqu'à l'élimination", function()
			local match = matchOf({ "a", "b" })
			match = Match.loseLife(match, "a")
			T.expectEqual(Match.livesOf(match, "a"), 2)
			T.expect(Match.isAlive(match, "a"))
			match = knockOut(match, "a", 2)
			T.expectEqual(Match.livesOf(match, "a"), 0)
			T.expect(not Match.isAlive(match, "a"), "éliminé")
			T.expectEqual(Match.loseLife(match, "a"), match, "un éliminé ne perd plus de vie")
			T.expectEqual(Match.loseLife(match, "inconnu"), match)
			T.expectEqual(Match.livesOf(match, "b"), 3)
		end)

		T.it("ne modifie jamais la partie qu'elle reçoit", function()
			local match = matchOf({ "a", "b" })
			local after = Match.loseLife(match, "a")
			T.expectEqual(Match.livesOf(match, "a"), 3)
			T.expectEqual(Match.livesOf(after, "a"), 2)
			local left = Match.leave(match, "b")
			T.expectEqual(#match.order, 2)
			T.expectEqual(#left.order, 1)
		end)

		T.it("à deux, le dernier en jeu gagne", function()
			local match = matchOf({ "a", "b" })
			T.expectEqual(Match.outcome(match), nil)
			match = knockOut(match, "b", 2)
			T.expectEqual(Match.outcome(match), nil, "il reste une vie à b")
			match = Match.loseLife(match, "b")
			local outcome = Match.outcome(match)
			T.expect(outcome ~= nil, "partie finie")
			T.expectEqual(outcome.winner, "a")
		end)

		T.it("à trois, la partie continue tant que deux combattants restent", function()
			local match = knockOut(matchOf({ "a", "b", "c" }), "a", 3)
			T.expectEqual(Match.outcome(match), nil)
			match = knockOut(match, "c", 3)
			T.expectEqual(Match.outcome(match).winner, "b")
		end)

		T.it("seul, la partie finit sans vainqueur quand il n'a plus de vie", function()
			local match = matchOf({ "a" })
			T.expectEqual(Match.outcome(match), nil)
			match = knockOut(match, "a", 2)
			T.expectEqual(Match.outcome(match), nil)
			match = Match.loseLife(match, "a")
			local outcome = Match.outcome(match)
			T.expect(outcome ~= nil, "partie finie")
			T.expectEqual(outcome.winner, nil)
			T.expectEqual(Match.outcome(Match.new(LIVES)), nil, "sans combattant, rien ne finit")
		end)

		T.it("donne la victoire au dernier quand l'autre quitte le jeu", function()
			local match = matchOf({ "a", "b", "c" })
			match = knockOut(match, "c", 3)
			T.expectEqual(Match.outcome(match), nil)
			match = Match.leave(match, "b")
			T.expectEqual(table.concat(match.order, ","), "a,c")
			T.expectEqual(Match.outcome(match).winner, "a")
			T.expectEqual(Match.leave(match, "inconnu"), match)
		end)

		T.it("relance la partie avec toutes les vies, y compris pour un arrivant en cours de partie", function()
			local match = knockOut(matchOf({ "a", "b" }), "a", 3)
			match = Match.join(match, "c")
			T.expectEqual(Match.livesOf(match, "c"), 3)
			T.expectEqual(Match.outcome(match), nil, "b et c restent en jeu")
			match = Match.restart(knockOut(match, "b", 1))
			for _, id in { "a", "b", "c" } do
				T.expectEqual(Match.livesOf(match, id), 3, id)
			end
			T.expectEqual(Match.outcome(match), nil)
		end)
	end)
end
