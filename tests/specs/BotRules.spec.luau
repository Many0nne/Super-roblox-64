-- Vérifie ce que le serveur accepte d'un client pour les bots d'entraînement (issue #145), le contenu du panneau, et la place des
-- boutons dans la barre du haut.
return function(T, Loader)
	local loader = Loader.new()
	local BotConfig = loader:require("src/shared/Bots/BotConfig")
	local BotMenu = loader:require("src/shared/Bots/BotMenu")
	local BotRules = loader:require("src/shared/Bots/BotRules")
	local TopbarLayout = loader:require("src/shared/TopbarLayout")
	local Actions = BotConfig.Actions

	T.describe("Bots : demandes d'un client", function()
		T.it("refuse une action ou une valeur que l'écran ne propose pas", function()
			local wrong = {
				{ nil, nil },
				{ "explose", "Novice" },
				{ {}, {} },
				{ Actions.Add, "Inconnu" },
				{ Actions.Add, 3 },
				{ Actions.Add, nil },
				{ Actions.Remove, 1 },
				{ Actions.Behavior, "Danse" },
				{ Actions.Level, "Impossible" },
				{ Actions.Percent, 999 },
				{ Actions.Percent, "50" },
				{ Actions.Percent, 0 / 0 },
			}
			for index, request in wrong do
				T.expect(not BotRules.isValid(request[1], request[2]), "demande " .. index)
			end
			for _, request in
				{
					{ Actions.Add, "Chud" },
					{ Actions.Remove, "Bot2" },
					{ Actions.Clear },
					{ Actions.Behavior, "Fight" },
					{ Actions.Level, "Hard" },
					{ Actions.Percent, 150 },
					{ Actions.Reset },
				}
			do
				T.expect(BotRules.isValid(request[1], request[2]), request[1])
			end
		end)

		T.it("n'accepte rien d'un joueur qui n'est pas seul", function()
			for _, action in Actions do
				T.expect(not BotRules.isAllowed(action, { players = 2, bots = 0, loading = 0 }), action)
			end
		end)

		T.it("limite à trois bots, ceux en cours de création compris", function()
			T.expect(BotRules.isAllowed(Actions.Add, { players = 1, bots = 2, loading = 0 }))
			T.expect(not BotRules.isAllowed(Actions.Add, { players = 1, bots = 3, loading = 0 }))
			T.expect(not BotRules.isAllowed(Actions.Add, { players = 1, bots = 1, loading = 2 }))
			T.expect(BotRules.isAllowed(Actions.Clear, { players = 1, bots = 3, loading = 0 }))
		end)

		T.it("laisse passer une rafale puis un débit limité", function()
			local allowance, passes, accepted = nil, nil, 0
			for _ = 1, 100 do
				allowance, passes = BotRules.spend(allowance, 10)
				accepted += if passes then 1 else 0
			end
			T.expectEqual(accepted, BotConfig.REQUEST_BURST)
			for tick = 1, 600 do
				allowance, passes = BotRules.spend(allowance, 10 + tick / 60)
				accepted += if passes then 1 else 0
			end
			local most = BotConfig.REQUEST_BURST + 10 * BotConfig.REQUESTS_PER_SECOND
			T.expect(accepted <= most and accepted >= most - 1, "en 10 s : " .. accepted)
			allowance = BotRules.spend(allowance, 1000)
			T.expect(allowance.left <= BotConfig.REQUEST_BURST - 1, "le droit ne s'accumule pas")
		end)

		T.it("choisit la place, le nom et la partie", function()
			T.expectEqual(BotRules.freeSlot({ true, [3] = true }, 4), 2)
			T.expectEqual(BotRules.freeSlot({ true, true, true, true }, 4), nil)
			T.expectEqual(BotRules.nameOf("Novice", {}), "Bot Novice")
			T.expectEqual(BotRules.nameOf("Novice", { ["Bot Novice"] = true }), "Bot Novice 2")
			T.expectEqual(BotRules.modeOf(0, "Fight"), BotRules.Modes.Solo)
			T.expectEqual(BotRules.modeOf(2, "Walk"), BotRules.Modes.Training)
			T.expectEqual(BotRules.modeOf(1, "Fight"), BotRules.Modes.Match)
		end)

		T.it("offre un point d'apparition à chacun : trois bots et le joueur", function()
			local stage = loader:require("src/shared/Stages").Main
			T.expect(#stage.spawnPoints >= BotConfig.MAX_BOTS + 1)
		end)
	end)

	T.describe("Bots : panneau", function()
		-- Cette méthode permet de décrire l'état publié lorsqu'un test veut les lignes du panneau.
		local function state(count: number, behavior: string)
			local bots = {}
			for index = 1, count do
				table.insert(bots, { id = "Bot" .. index, character = "Novice" })
			end
			return { bots = bots, behavior = behavior, level = "Medium", percent = 50 }
		end

		T.it("n'envoie que des demandes que le serveur connaît", function()
			for count = 0, 3 do
				for _, behavior in BotConfig.BEHAVIOR_ORDER do
					for _, row in BotMenu.rows(state(count, behavior), { "Novice", "Chud" }) do
						for _, item in row.items do
							T.expect(BotRules.isValid(item.action, item.value), row.title .. " : " .. item.text)
						end
					end
				end
			end
		end)

		T.it("éteint l'ajout au troisième bot et ne montre le niveau que pour « se bat »", function()
			local rows = BotMenu.rows(state(3, "Idle"), { "Novice", "Chud" })
			T.expectEqual(#rows, 3)
			T.expectEqual(rows[1].items[1].enabled, false)
			T.expectEqual(#rows[1].items, 2 + 3 + 1)
			T.expectEqual(BotMenu.rows(state(1, "Fight"), { "Novice" })[3].title, "Niveau")
		end)

		T.it("montre le réglage en cours, et lui seul", function()
			for _, row in BotMenu.rows(state(1, "Shield"), { "Novice" }) do
				local selected = {}
				for _, item in row.items do
					if item.selected then
						table.insert(selected, item.text)
					end
				end
				local expected = ({ Bots = "", Action = "Se protège", ["Dégâts"] = "50 %" })[row.title]
				T.expectEqual(table.concat(selected, ","), expected, row.title)
			end
		end)

		T.it("se parcourt à la croix sans jamais viser un bouton absent", function()
			local rows = BotMenu.rows(state(3, "Fight"), { "Novice", "Chud" })
			local focus = { row = 1, item = 6 }
			for index = 1, 60 do
				focus = BotMenu.move(rows, focus, if index % 3 == 0 then 1 else 0, if index % 3 == 0 then 0 else 1)
				T.expect(rows[focus.row] and rows[focus.row].items[focus.item], "pas " .. index)
			end
			T.expectEqual(BotMenu.move(rows, { row = 1, item = 1 }, -1, 0).item, 6, "la ligne boucle")
			local fewer = BotMenu.clamp(BotMenu.rows(state(0, "Idle"), { "Novice" }), { row = 4, item = 5 })
			T.expectEqual(fewer.row, 3)
		end)
	end)

	T.describe("Barre du haut", function()
		T.it("tient toujours dans sa largeur, bouton des bots compris", function()
			for width = 120, 1900, 7 do
				for _, extra in { 0, 34 } do
					local layout = TopbarLayout.fit(width, 52, 2, extra)
					local used = 2 * TopbarLayout.EDGE_MARGIN + extra + 3 * layout.height + 2 * TopbarLayout.BUTTON_GAP
					used += if layout.named then 2 * TopbarLayout.NAME_WIDTH else 0
					used += if layout.botsNamed then TopbarLayout.BOTS_NAME_WIDTH else 0
					T.expect(used <= width, width .. " : " .. used)
				end
			end
		end)

		T.it("donne les noms sur un grand écran", function()
			local layout = TopbarLayout.fit(1500, 52, 2, 0)
			T.expect(layout.named and layout.botsNamed)
			T.expectEqual(layout.height, 44)
		end)
	end)
end
