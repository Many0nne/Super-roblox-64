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
				{ Actions.Level, "Impossible", "Bot2" },
				{ Actions.Level, "Hard" },
				{ Actions.Character, "Inconnu", "Bot2" },
				{ Actions.Character, "Chud", 2 },
				{ Actions.Percent, 999 },
				{ Actions.Percent, "50" },
				{ Actions.Percent, 0 / 0 },
			}
			for index, request in wrong do
				T.expect(not BotRules.isValid(request[1], request[2], request[3]), "demande " .. index)
			end
			for _, request in
				{
					{ Actions.Add, "Chud" },
					{ Actions.Remove, "Bot2" },
					{ Actions.Clear },
					{ Actions.Behavior, "Fight" },
					{ Actions.Level, "Hard", "Bot2" },
					{ Actions.Character, "Chud", "Bot2" },
					{ Actions.Percent, 150 },
					{ Actions.Reset },
				}
			do
				T.expect(BotRules.isValid(request[1], request[2], request[3]), request[1])
			end
		end)

		T.it("n'accepte rien d'un joueur qui n'est pas seul", function()
			for _, action in Actions do
				T.expect(not BotRules.isAllowed(action, { alone = false, bots = 0 }), action)
			end
		end)

		T.it("limite à trois bots", function()
			T.expect(BotRules.isAllowed(Actions.Add, { alone = true, bots = 2 }))
			T.expect(not BotRules.isAllowed(Actions.Add, { alone = true, bots = 3 }))
			T.expect(BotRules.isAllowed(Actions.Clear, { alone = true, bots = 3 }))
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
			T.expectEqual(BotRules.freeSlot({ true }, 4, 4), 4, "celle qu'on a touchée")
			for _, wanted in { 1, 0, 9, 2.5, 0 / 0 } do
				T.expectEqual(BotRules.freeSlot({ true }, 4, wanted), nil, "prise ou absente : rien")
			end
			T.expectEqual(BotRules.nameOf("Novice", {}), "Bot Novice")
			T.expectEqual(BotRules.nameOf("Novice", { ["Bot Novice"] = true }), "Bot Novice 2")
			T.expectEqual(BotRules.modeOf(0, "Fight", false), BotRules.Modes.Solo)
			T.expectEqual(BotRules.modeOf(0, "Idle", false), BotRules.Modes.Solo)
			T.expectEqual(BotRules.modeOf(0, "Idle", true), BotRules.Modes.Training, "seul à l'entraînement")
			T.expectEqual(BotRules.modeOf(2, "Walk", false), BotRules.Modes.Training)
			T.expectEqual(BotRules.modeOf(1, "Fight", true), BotRules.Modes.Match)
		end)

		T.it("en combat ils se battent ; à l'entraînement, ils gardent leur geste", function()
			T.expectEqual(BotRules.behaviorFor(false, "Walk"), "Fight")
			T.expectEqual(BotRules.behaviorFor(true, "Fight"), "Idle")
			T.expectEqual(BotRules.behaviorFor(true, "Jump"), "Jump")
		end)

		T.it("offre un point d'apparition à chacun : trois bots et le joueur", function()
			local stage = loader:require("src/shared/Stages").Main
			T.expect(#stage.spawnPoints >= BotConfig.MAX_BOTS + 1)
		end)
	end)

	T.describe("Bots : panneau", function()
		-- Cette méthode permet de décrire l'état publié lorsqu'un test veut les lignes du panneau.
		local function state(count: number, behavior: string)
			return { count = count, behavior = behavior, percent = 50 }
		end

		T.it("n'envoie que des demandes que le serveur connaît, et mène à la sélection", function()
			for count = 0, 3 do
				for _, behavior in BotConfig.BEHAVIOR_ORDER do
					local openers = 0
					for _, row in BotMenu.rows(state(count, behavior)) do
						for _, item in row.items do
							openers += if item.opens then 1 else 0
							T.expect(
								item.opens or BotRules.isValid(item.action, item.value),
								row.title .. " : " .. item.text
							)
						end
					end
					T.expectEqual(openers, 1)
				end
			end
		end)

		T.it("montre le réglage en cours, et lui seul", function()
			for _, row in BotMenu.rows(state(1, "Shield")) do
				local selected = {}
				for _, item in row.items do
					if item.selected then
						table.insert(selected, item.text)
					end
				end
				local expected = ({ ACTION = "Se protège", ["DÉGÂTS"] = "50 %" })[row.title]
				T.expectEqual(table.concat(selected, ","), expected, row.title)
			end
			T.expectEqual(
				BotMenu.rows(state(0, "Idle"))[2].items[2].enabled,
				false,
				"sans bot, pas de dégâts à donner"
			)
		end)

		T.it("se parcourt à la croix sans jamais viser un bouton absent", function()
			local rows = BotMenu.rows(state(3, "Fight"))
			local focus = { row = 1, item = 6 }
			for index = 1, 60 do
				focus = BotMenu.move(rows, focus, if index % 3 == 0 then 1 else 0, if index % 3 == 0 then 0 else 1)
				T.expect(rows[focus.row] and rows[focus.row].items[focus.item], "pas " .. index)
			end
			T.expectEqual(BotMenu.move(rows, { row = 1, item = 1 }, -1, 0).item, 6, "la ligne boucle")
			T.expectEqual(BotMenu.clamp(rows, { row = 4, item = 9 }).item, 6)
		end)

		T.it("tient dans sa bande et sur un petit téléphone, avec des boutons de 44 points", function()
			local lean = loader:require("src/shared/ShapeGeometry").lean
			for _, compact in { false, true } do
				local rows = BotMenu.rows(state(3, "Fight"))
				local layout = BotMenu.layout(rows, compact)
				for index, line in layout.items do
					local before = layout.titles[index].x
					for rank, place in line do
						T.expect(place.x > before, "dans l'ordre")
						T.expect(
							not compact or (place.height >= 44 and place.width - lean(place.height) >= 44),
							rows[index].items[rank].text
						)
						local edge = layout.band.width - lean(place.y)
						T.expect(place.x + place.width < edge, rows[index].items[rank].text .. " : dehors")
						before = place.x + place.width - 2 * lean(place.height)
					end
				end
				if compact then
					T.expect(layout.band.width <= 697, "largeur " .. layout.band.width)
					T.expect(layout.band.height <= 106, "hauteur " .. layout.band.height)
				end
			end
		end)
	end)

	T.describe("Barre du haut", function()
		T.it("tient toujours dans sa largeur, les deux boutons séparés", function()
			for width = 120, 1900, 7 do
				local layout = TopbarLayout.fit(width, 52)
				local used = 2 * TopbarLayout.EDGE_MARGIN + TopbarLayout.BUTTON_GAP + layout.bots + layout.change
				T.expect(used <= width, width .. " : " .. used)
			end
		end)

		T.it("donne les noms sur un grand écran, des vignettes de 44 points au moins sur un téléphone", function()
			local layout = TopbarLayout.fit(1500, 52)
			T.expectEqual(layout.named, true)
			T.expectEqual(layout.height, 44)
			local small = TopbarLayout.fit(330, 52)
			T.expectEqual(small.named, false)
			T.expect(small.bots >= 44 and small.change >= 44)
		end)
	end)
end
