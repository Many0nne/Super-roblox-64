-- Vérifie qui entre dans la partie, qui attend, et la place de chacun (Shared.Attendance, issue #161) : quitter puis revenir ne rend ni vie, ni
-- partie perdue.
return function(T, Loader)
	local Attendance = Loader.new():require("src/shared/Attendance")
	local States = Attendance.States

	-- Cette méthode permet de décrire la partie en cours lorsqu'un test la fixe.
	local function scene(round: number, contested: boolean, others: number)
		return { round = round, contested = contested, others = others }
	end

	T.describe("Présence : entrer et sortir", function()
		T.it("un joueur arrive au menu, puis entre tout de suite, même en cours de partie", function()
			local record = Attendance.new()
			T.expectEqual(record.state, States.Menu)
			T.expectEqual(Attendance.isInside(record), false)
			T.expectEqual(Attendance.isInside(nil), false)
			T.expectEqual(Attendance.play(record, scene(3, true, 2)).state, States.Playing)
		end)

		T.it("celui qui quitte une partie disputée attend la suivante, puis y entre", function()
			local record = Attendance.quit(Attendance.play(Attendance.new(), scene(3, false, 1)), scene(3, true, 1))
			T.expectEqual(record.state, States.Menu)
			record = Attendance.play(record, scene(3, false, 1))
			T.expectEqual(record.state, States.Waiting)
			T.expectEqual(Attendance.isInside(record), true)
			-- Sortir de l'attente et redemander n'y change rien
			record = Attendance.play(Attendance.quit(record, scene(3, false, 1)), scene(3, false, 1))
			T.expectEqual(record.state, States.Waiting)
			record = Attendance.restart(record)
			T.expectEqual(record.state, States.Playing)
			T.expectEqual(record.left, nil)
		end)

		T.it("n'attend pas une partie que plus personne ne joue, ni une autre que la sienne", function()
			local record = { state = States.Menu, left = 3 }
			T.expectEqual(Attendance.play(record, scene(3, false, 0)).state, States.Playing)
			T.expectEqual(Attendance.play(record, scene(4, true, 2)).state, States.Playing)
		end)

		T.it("quitter une partie finie ou pas commencée ne coûte rien", function()
			local record = Attendance.quit({ state = States.Playing }, scene(3, false, 1))
			T.expectEqual(Attendance.play(record, scene(3, true, 1)).state, States.Playing)
		end)

		T.it("se déconnecter ne l'efface pas", function()
			T.expectEqual(Attendance.play(Attendance.new(3), scene(3, true, 1)).state, States.Waiting)
		end)

		T.it("la relance laisse au menu ceux qui y sont", function()
			T.expectEqual(Attendance.restart({ state = States.Menu, left = 2 }).state, States.Menu)
			T.expectEqual(Attendance.restart({ state = States.Menu, left = 2 }).left, nil)
		end)
	end)

	T.describe("Présence : places", function()
		T.it("chacun garde la sienne tant qu'aucun joueur en jeu ne l'a", function()
			T.expectEqual(Attendance.seat(2, {}, { true, true }, 4, 3), 2)
			T.expectEqual(Attendance.seat(1, { true }, { true, true }, 4, 3), 3)
		end)

		T.it("celui qui arrive prend une place que personne n'a, sinon une que personne ne joue", function()
			T.expectEqual(Attendance.seat(nil, {}, { true, false, true }, 4, 3), 2)
			T.expectEqual(Attendance.seat(nil, { true, false, true }, { true, true, true, true }, 4, 5), 2)
		end)

		T.it("toutes jouées : à tour de rôle", function()
			local all = { true, true, true, true }
			T.expectEqual(Attendance.seat(nil, all, all, 4, 6), 2)
			T.expectEqual(Attendance.seat(3, all, all, 4, 6), 3)
		end)
	end)
end
