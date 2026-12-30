-- Vérifie les règles du choix du personnage (issue #83) : ce qui se change tout de suite, ce qui attend, ce qui est retenu pour
-- la prochaine apparition, l'annulation, les demandes répétées, et l'état des boutons.
return function(T, Loader)
	local loader = Loader.new()
	local Choice = loader:require("src/shared/CharacterChoice")
	local Config = loader:require("src/shared/SelectionConfig")
	local Registry = loader:require("src/shared/CharacterRegistry")
	local Characters = loader:require("src/shared/Characters")
	local Phases, Verdicts, States = Choice.Phases, Choice.Verdicts, Choice.States

	-- Cette méthode permet de décrire un joueur que rien n'empêche de changer, sauf ce que `changes` remplace.
	local function situation(changes)
		local result = {
			phase = Phases.Contested,
			loading = false,
			inPlay = true,
			sinceSpawn = 10,
			percent = 0,
			engaged = false,
			occupation = nil,
			grounded = true,
		}
		for key, value in changes or {} do
			result[key] = value
		end
		return result
	end

	T.describe("Choix du personnage : règles", function()
		T.it("change tout de suite sur une vie intacte, au sol et libre", function()
			local choice, now = Choice.request(Choice.new("Novice"), "Chud", situation())
			T.expect(now)
			T.expectEqual(Choice.appear(choice).played, "Chud")
			T.expectEqual(Choice.appear(choice).requested, nil)
		end)

		T.it("retient la demande pour la prochaine apparition dès qu'il risque quelque chose", function()
			local cases = {
				{ "abîmé", { percent = 0.1 } },
				{ "coup ou prise donné ou reçu", { engaged = true } },
				{ "tenu, donc entamé", { engaged = true, occupation = "prise" } },
				{ "entamé et en l'air", { percent = 12, grounded = false } },
				{ "sorti des limites ou éliminé", { inPlay = false } },
				{ "éliminé, partie finie", { inPlay = false, phase = Phases.Ended } },
				{ "touché juste après son apparition", { sinceSpawn = 0, engaged = true } },
			}
			for _, case in cases do
				local choice, now = Choice.request(Choice.new("Novice"), "Chud", situation(case[2]))
				T.expectEqual(now, false, case[1])
				T.expectEqual(choice.played, "Novice", case[1])
				T.expectEqual(choice.requested, "Chud", case[1])
				-- Retenue pour de bon : redevenir libre ne l'applique pas, la prochaine apparition si
				local after, later = Choice.settle(choice, situation())
				T.expectEqual(later, false, case[1])
				T.expectEqual(after, choice, case[1])
				T.expectEqual(Choice.appear(choice).played, "Chud", case[1])
			end
		end)

		T.it("sur une vie intacte, attend le sol, la fin du coup, de l'objet ou du délai, puis change", function()
			local cases = {
				{ "en l'air", { grounded = false } },
				{ "coup dans le vide", { occupation = "coup en cours" } },
				{ "objet en vol", { occupation = "objet en vol" } },
				{ "bouclier levé", { occupation = "bouclier" } },
				{ "vient d'apparaître", { sinceSpawn = 0 } },
			}
			for _, case in cases do
				local choice, now = Choice.request(Choice.new("Novice"), "Chud", situation(case[2]))
				T.expectEqual(now, false, case[1])
				T.expect(choice.waiting, case[1])
				-- Rien n'a changé : elle attend toujours
				local still, again = Choice.settle(choice, situation(case[2]))
				T.expectEqual(again, false, case[1])
				T.expect(still.waiting, case[1])
				local _, applied = Choice.settle(still, situation())
				T.expect(applied, case[1])
				-- Premier coup donné ou reçu avant : prochaine vie, même une fois au sol et libre
				local held, late = Choice.settle(still, situation({ engaged = true, grounded = false }))
				T.expectEqual(late, false, case[1])
				T.expectEqual(held.waiting, false, case[1])
				T.expectEqual(held.requested, "Chud", case[1])
				local _, never = Choice.settle(held, situation())
				T.expectEqual(never, false, case[1])
				-- Tombé dans le vide avant d'avoir touché le sol : la vie est perdue, la demande vaut pour la suivante
				local fallen, saved = Choice.settle(still, situation({ inPlay = false, grounded = false }))
				T.expectEqual(saved, false, case[1])
				T.expectEqual(Choice.appear(fallen).played, "Chud", case[1])
				-- Annulée pendant l'attente : plus rien
				local cancelled = Choice.request(still, "Novice", situation(case[2]))
				local _, ghost = Choice.settle(cancelled, situation())
				T.expectEqual(ghost, false, case[1])
			end
		end)

		T.it("change tout de suite une fois la partie finie, même abîmé et en l'air", function()
			local ended = { phase = Phases.Ended, percent = 80, engaged = true, grounded = false }
			local _, now = Choice.request(Choice.new("Novice"), "Chud", situation(ended))
			T.expect(now)
		end)

		T.it("seul en jeu, change dès qu'il est posé et libre, même abîmé, jamais en tombant", function()
			local _, now = Choice.request(
				Choice.new("Novice"),
				"Chud",
				situation({ phase = Phases.Alone, percent = 40, engaged = true })
			)
			T.expect(now)
			local falling = situation({ phase = Phases.Alone, grounded = false })
			local choice, falls = Choice.request(Choice.new("Novice"), "Chud", falling)
			T.expectEqual(falls, false)
			choice, falls = Choice.settle(choice, falling)
			T.expectEqual(falls, false)
			choice, falls = Choice.settle(choice, situation({ phase = Phases.Alone }))
			T.expect(falls, "posé")
			-- Un adversaire arrive pendant qu'il attend, et le touche : retenu
			local waiting = Choice.request(Choice.new("Novice"), "Chud", falling)
			local held, late = Choice.settle(waiting, situation({ engaged = true }))
			T.expectEqual(late, false)
			T.expectEqual(held.waiting, false)
		end)

		T.it("en rafale : jamais deux changements sans temps de jeu entre les deux", function()
			-- 20 s de clics à chaque tick, alternés, chaque chargement durant 0,3 s
			local choice, spawnedAt, loadingUntil = Choice.new("Novice"), 0, -1
			local spawns, untouchable = {}, 0
			for tick = 1, 20 * 60 do
				local time = tick / 60
				local loading = time < loadingUntil
				if loading then
					untouchable += 1
					spawnedAt = time
				end
				local seen = situation({ loading = loading, sinceSpawn = time - spawnedAt })
				local now
				choice, now = Choice.request(choice, if tick % 2 == 0 then "Novice" else "Chud", seen)
				if not now then
					choice, now = Choice.settle(choice, seen)
				end
				if now then
					choice = Choice.appear(choice)
					table.insert(spawns, time)
					loadingUntil = time + 0.3
				end
			end
			T.expect(#spawns >= 2, "il change bien")
			for index = 2, #spawns do
				T.expect(spawns[index] - spawns[index - 1] >= Config.MIN_TIME_IN_PLAY + 0.25, "trop rapproché")
			end
			T.expect(untouchable / (20 * 60) < 0.2, "intouchable moins d'un cinquième du temps")
		end)

		T.it("une demande faite pendant le chargement est jugée une fois en jeu", function()
			local choice, now =
				Choice.request(Choice.new("Chud"), "Novice", situation({ loading = true, inPlay = false }))
			T.expectEqual(now, false)
			T.expect(choice.waiting)
			choice, now = Choice.settle(choice, situation({ sinceSpawn = Config.MIN_TIME_IN_PLAY - 0.1 }))
			T.expectEqual(now, false)
			choice, now = Choice.settle(choice, situation({ sinceSpawn = Config.MIN_TIME_IN_PLAY }))
			T.expect(now)
		end)

		T.it("se change et s'annule d'ici là ; une demande répétée ne fait rien", function()
			local busy = situation({ engaged = true })
			local pending = Choice.request(Choice.new("Novice"), "Chud", busy)
			local again, now = Choice.request(pending, "Chud", situation())
			T.expectEqual(again, pending, "répétée, même si la voie est libre")
			T.expectEqual(now, false)
			local other = Choice.request(pending, "Autre", busy)
			T.expectEqual(other.requested, "Autre")
			local cancelled, respawns = Choice.request(pending, "Novice", busy)
			T.expectEqual(cancelled.requested, nil)
			T.expectEqual(respawns, false)
			T.expectEqual(Choice.appear(cancelled).played, "Novice")
			-- Déjà joué, sans demande : rien
			local played = Choice.new("Novice")
			local same, moves = Choice.request(played, "Novice", situation())
			T.expectEqual(same, played)
			T.expectEqual(moves, false)
		end)
	end)

	T.describe("Choix du personnage : boutons", function()
		T.it("le bouton de la manette ne sert à rien d'autre", function()
			local Input = loader:require("src/shared/InputConfig")
			T.expect(Input.GAMEPAD_SELECT, "bouton défini")
			for action, keys in Input.GAMEPAD do
				T.expectEqual(table.find(keys, Input.GAMEPAD_SELECT), nil, action)
			end
		end)

		T.it("la touche du panneau des bots ne sert à rien d'autre, ni à la caméra de Roblox", function()
			local Input = loader:require("src/shared/InputConfig")
			local key = Input.BOT_PANEL_KEY
			T.expect(key, "touche définie")
			for action, keys in Input.KEYBOARD do
				T.expectEqual(table.find(keys, key), nil, action)
			end
			for _, taken in { "I", "O", "Comma", "Period" } do
				T.expect(key.Name ~= taken, taken)
			end
		end)

		T.it("distingue joué, demandé et disponible", function()
			T.expectEqual(Choice.stateOf("Novice", "Novice", nil), States.Played)
			T.expectEqual(Choice.stateOf("Chud", "Novice", nil), States.Available)
			T.expectEqual(Choice.stateOf("Chud", "Novice", "Chud"), States.Requested)
			T.expectEqual(Choice.stateOf("Novice", "Novice", "Chud"), States.Played)
		end)

		T.it("dit ce qu'attend une demande retenue : la prochaine vie, ou la prochaine partie", function()
			local Delays = Choice.Delays
			T.expectEqual(Choice.delayOf(3, true, false), Delays.NextLife)
			T.expectEqual(Choice.delayOf(2, true, false), Delays.NextLife)
			T.expectEqual(Choice.delayOf(1, true, false), Delays.NextMatch, "dernière vie")
			T.expectEqual(Choice.delayOf(1, false, false), Delays.NextLife, "entre deux vies, la dernière arrive")
			T.expectEqual(Choice.delayOf(0, false, false), Delays.NextMatch, "éliminé")
			T.expectEqual(Choice.delayOf(3, true, true), Delays.NextMatch, "partie finie")
			T.expectEqual(Choice.delayOf(-1, true, false), Delays.NextLife, "vies sans fin, à l'entraînement")
			T.expectEqual(Choice.delayOf(-1, false, false), Delays.NextLife, "sans fin, entre deux vies")
		end)

		T.it("un clic demande, annule, ou ne fait rien", function()
			T.expectEqual(Choice.clicked("Chud", "Novice", nil), "Chud")
			T.expectEqual(Choice.clicked("Chud", "Novice", "Chud"), "Novice", "annule")
			T.expectEqual(Choice.clicked("Novice", "Novice", "Chud"), "Novice", "annule aussi")
			T.expectEqual(Choice.clicked("Novice", "Novice", nil), nil)
		end)

		T.it("la manette fait le tour des personnages, le joué compris (annulation)", function()
			local ids = { "Novice", "Chud", "Autre" }
			T.expectEqual(Choice.following(ids, "Novice", nil), "Chud")
			T.expectEqual(Choice.following(ids, "Novice", "Chud"), "Autre")
			T.expectEqual(Choice.following(ids, "Novice", "Autre"), "Novice")
		end)

		T.it("propose tous les personnages du registre, celui par défaut d'abord, chacun avec sa vignette", function()
			local ids = Registry.ids()
			T.expectEqual(ids[1], "Novice")
			local count = 0
			for id, character in Characters do
				count += 1
				T.expect(table.find(ids, id) ~= nil, id)
				for _, shape in Registry.portrait(character) do
					T.expect(shape.player == true or (shape.color ~= nil and #shape.color == 3), id .. " : couleur")
					T.expect(math.min(shape.w, shape.h) >= 4, id .. " : trop fin pour se voir")
					local reach = if shape.rotation then math.sqrt(shape.w ^ 2 + shape.h ^ 2) / 2 else nil
					local halfW, halfH = reach or shape.w / 2, reach or shape.h / 2
					T.expect(shape.x - halfW >= 0 and shape.x + halfW <= 100, id .. " : déborde en largeur")
					T.expect(shape.y - halfH >= 0 and shape.y + halfH <= 100, id .. " : déborde en hauteur")
				end
			end
			T.expectEqual(#ids, count)
			-- Sans vignette, un personnage a quand même la sienne
			local plain = table.clone(Characters.Chud)
			plain.portrait = nil
			T.expect(#Registry.portrait(plain) > 0)
		end)
	end)
end
