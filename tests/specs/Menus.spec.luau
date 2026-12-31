-- Vérifie les écrans du menu (issue #161) sans les dessiner : enchaînement, déplacement de la sélection, contenu de la sélection, place de
-- chaque bouton sur toutes les tailles d'écran, touches affichées et poses montrées.
return function(T, Loader)
	local loader = Loader.new(nil, { utf8 = utf8 })
	local BotConfig = loader:require("src/shared/Bots/BotConfig")
	local BotRules = loader:require("src/shared/Bots/BotRules")
	local Characters = loader:require("src/shared/Characters")
	local CommandSheet = loader:require("src/shared/Menus/CommandSheet")
	local FocusMap = loader:require("src/shared/Menus/FocusMap")
	local InputConfig = loader:require("src/shared/InputConfig")
	local MenuConfig = loader:require("src/shared/Menus/MenuConfig")
	local MenuFlow = loader:require("src/shared/Menus/MenuFlow")
	local MenuLayout = loader:require("src/shared/Menus/MenuLayout")
	local Places = loader:require("src/shared/Menus/SelectionPlaces")
	local ShapeGeometry = loader:require("src/shared/ShapeGeometry")
	local Showcase = loader:require("src/shared/Menus/Showcase")
	local IDS = MenuLayout.characters()

	-- Cette méthode permet de décrire la sélection lorsqu'un test la remplit.
	local function scene(bots: number, options)
		local settings = options or {}
		local list = {}
		for index = 1, bots do
			table.insert(list, {
				id = "Bot" .. index + 1,
				seat = index + 1,
				name = "Bot Novice " .. index,
				character = IDS[index % #IDS + 1],
				level = "Hard",
			})
		end
		return {
			me = {
				seat = settings.seat or 1,
				name = "Joueur_au_nom_long_20",
				character = "Novice",
				requested = settings.requested,
				delay = settings.delay,
				inside = settings.inside == true,
				waiting = settings.waiting == true,
			},
			players = settings.players or {},
			bots = list,
			allowed = settings.allowed ~= false,
			fights = settings.fights ~= false,
			seats = 4,
		}
	end

	T.describe("Menus : enchaînement", function()
		local OUT, IN = { inside = false, trainable = true }, { inside = true, trainable = true }

		T.it("arrivée : menu, « Combat » sélectionné, puis sélection et jeu en deux appuis", function()
			local state, request = MenuFlow.new(), nil
			T.expectEqual(state.screen, "Menu")
			T.expectEqual(state.focus, "Combat")
			state, request = MenuFlow.activate(state, state.focus, OUT)
			T.expectEqual(state.screen, "Select")
			T.expectEqual(request, nil, "rien n'est encore demandé")
			state, request = MenuFlow.activate(state, state.focus, OUT)
			T.expectEqual(state.screen, nil)
			T.expectEqual(request.action, "play")
			T.expectEqual(request.intent, "Combat")
		end)

		T.it("« Entraînement » demande un entraînement, seulement si personne d'autre ne joue", function()
			local state, request = MenuFlow.activate(MenuFlow.new(), "Training", OUT)
			state, request = MenuFlow.activate(state, "Play", OUT)
			T.expectEqual(request.intent, "Training")
			state = MenuFlow.activate(MenuFlow.new(), "Training", { inside = false, trainable = false })
			T.expectEqual(state.screen, "Menu")
		end)

		T.it("en jeu : « Changer » ouvre et referme sans rien demander, « Menu » quitte la partie", function()
			local state, request = { screen = nil, intent = "Combat" }, nil
			state = MenuFlow.toggle(state, IN)
			T.expectEqual(state.screen, "Select")
			T.expectEqual(MenuFlow.toggle(state, IN).screen, nil)
			local resumed
			resumed, request = MenuFlow.activate(state, "Play", IN)
			T.expectEqual(resumed.screen, nil)
			T.expectEqual(request, nil, "déjà en jeu")
			state, request = MenuFlow.activate(state, "Menu", IN)
			T.expectEqual(state.screen, "Menu")
			T.expectEqual(request.action, "leave")
		end)

		T.it("au menu, « Changer » ne fait rien, et « Menu » ne demande rien au serveur", function()
			local state = MenuFlow.new()
			T.expectEqual(MenuFlow.toggle(state, OUT), state)
			state = MenuFlow.activate(state, "Training", OUT)
			local back, request = MenuFlow.activate(state, "Menu", OUT)
			T.expectEqual(back.screen, "Menu")
			T.expectEqual(back.focus, "Training")
			T.expectEqual(request, nil)
		end)

		T.it("« Retour » ne s'annonce que là où il fait quelque chose", function()
			local state = MenuFlow.new()
			T.expectEqual(MenuFlow.canGoBack(state), false)
			T.expectEqual(MenuFlow.back(state, OUT), state)
			local commands = MenuFlow.activate(state, "Commands", OUT)
			T.expectEqual(MenuFlow.canGoBack(commands), true)
			T.expectEqual(MenuFlow.back(commands, OUT).focus, "Commands")
			local selection = MenuFlow.activate(state, "Combat", OUT)
			T.expectEqual(MenuFlow.back(selection, OUT).screen, "Menu")
			T.expectEqual(MenuFlow.back(selection, IN).screen, nil, "en jeu : retour au jeu")
		end)
	end)

	T.describe("Menus : contenu de la sélection", function()
		T.it("range chacun à sa place, et ferme les places libres quand on n'est pas seul", function()
			local places = Places.places(scene(2, { seat = 1 }))
			T.expectEqual(places[1].kind, "Me")
			T.expectEqual(places[2].kind, "Bot")
			T.expectEqual(places[2].level, "Hard")
			T.expectEqual(places[4].kind, "Free")
			local other = { { seat = 1, name = "Autre", character = "Chud" } }
			places = Places.places(scene(2, { seat = 2, allowed = false, players = other }))
			T.expectEqual(places[1].kind, "Player")
			T.expectEqual(places[2].kind, "Me")
			T.expectEqual(places[3].kind, "Closed", "plus de bots")
		end)

		T.it("dit où en est le joueur, et montre le personnage demandé", function()
			-- Cette méthode permet de lire la place du joueur local lorsqu'un test change sa situation.
			local function mine(options)
				return Places.places(scene(0, options))[1]
			end
			T.expectEqual(mine({}).status, "PRÊT")
			T.expectEqual(mine({ inside = true }).status, "EN JEU")
			T.expectEqual(mine({ inside = true, requested = "Chud" }).status, "DANS UN INSTANT")
			T.expectEqual(mine({ inside = true, requested = "Chud" }).character, "Chud")
			T.expectEqual(mine({ inside = true, requested = "Chud", delay = "NextLife" }).status, "PROCHAINE VIE")
			T.expectEqual(mine({ inside = true, requested = "Chud", delay = "NextMatch" }).status, "PROCHAINE PARTIE")
			T.expectEqual(mine({ inside = true, waiting = true }).status, "PROCHAINE PARTIE")
		end)

		T.it("à l'entraînement, le niveau ne se choisit pas", function()
			T.expectEqual(Places.places(scene(1, { fights = false }))[2].level, nil)
		end)

		T.it("n'envoie que des demandes que le serveur accepte", function()
			local full = scene(3, { fights = true })
			local canvas = MenuLayout.canvas({ x = 0, y = 0, width = 1920, height = 1080 }, false)
			for bots = 0, 3 do
				local current = scene(bots)
				local layout = MenuLayout.selection(canvas, Places.places(current), IDS)
				for _, list in { layout.items, layout.extras } do
					for _, item in list do
						local request = Places.request(item.id, current)
						if request and request.bot then
							T.expect(BotRules.isValid(request.action, request.value, request.detail), item.id)
						elseif request then
							T.expect(Characters[request.value] ~= nil, item.id)
						end
					end
				end
			end
			T.expectEqual(Places.request("remove:Bot3", full).action, BotConfig.Actions.Remove)
			T.expectEqual(Places.request("level:Bot2", full).value, "Easy", "après le plus dur, le plus facile")
			T.expectEqual(Places.request("easier:Bot2", full).value, "Medium")
			T.expectEqual(Places.request("level:Bot9", full), nil, "bot parti entre-temps")
			T.expectEqual(Places.request("Play", full), nil)
		end)

		T.it("choisir le personnage joué annule la demande", function()
			local waiting = scene(0, { inside = true, requested = "Chud" })
			T.expectEqual(Places.request("pick:Novice", waiting).value, "Novice")
			T.expectEqual(Places.request("pick:Novice", scene(0)), nil)
			T.expectEqual(Places.request("pick:Chud", scene(0)).value, "Chud")
		end)

		T.it("ajoute d'abord un autre personnage que le sien", function()
			local request = Places.request("add:4", scene(0))
			T.expectEqual(request.value, "Chud")
			T.expectEqual(request.detail, 4, "à la place touchée")
		end)
	end)

	-- Écrans essayés : zone sûre, et doigt
	local SCREENS = {
		{ "petit téléphone", 705, 338, true, 47 },
		{ "iPhone 16 Pro", 734, 372, true, 59 },
		{ "grand téléphone", 830, 410, true, 48 },
		{ "tablette 4:3", 1024, 768, true, 0 },
		{ "tablette 1180", 1180, 820, true, 0 },
		{ "petite tablette", 960, 600, true, 0 },
		{ "720p", 1280, 720, false, 0 },
		{ "portable", 1366, 768, false, 0 },
		{ "portable tactile", 1536, 864, true, 0 },
		{ "fenêtre basse", 1600, 700, false, 0 },
		{ "1080p", 1920, 1080, false, 0 },
		{ "très large", 2560, 1080, false, 0 },
		{ "4K", 3840, 2160, false, 0 },
	}

	-- Cette méthode permet de donner la mise en page de base lorsqu'un écran est essayé.
	local function canvasOf(case)
		return MenuLayout.canvas({ x = case[5], y = 0, width = case[2], height = case[3] }, case[4])
	end

	-- Cette méthode permet de contrôler des boutons lorsqu'un écran est essayé : dans l'image, sans se recouvrir, assez grands au doigt, hors des
	-- boutons de Roblox.
	local function checkItems(case, canvas, items, label: string, extras)
		local name = case[1] .. ", " .. label
		local roblox = MenuLayout.ROBLOX_BUTTONS
		for index, item in items do
			local what = name .. ", " .. item.id
			T.expect(item.x >= -1 and item.y >= -1, what .. " : dehors")
			T.expect(item.x + item.width <= canvas.width + 1, what .. " : dehors à droite")
			T.expect(item.y + item.height <= canvas.height + 1, what .. " : dehors en bas")
			if case[4] then
				local side = math.min(item.width, item.height) * canvas.scale
				-- La figure d'un bot s'active comme son nom : c'est elle que vise le doigt
				for _, extra in extras or {} do
					if extra.id == item.id then
						side = math.max(side, math.min(extra.width, extra.height) * canvas.scale)
					end
				end
				T.expect(side >= 43.9, string.format("%s : %.1f points", what, side))
			end
			local underRoblox = item.x * canvas.scale < roblox.width and item.y * canvas.scale < roblox.height
			T.expect(not underRoblox, what .. " : sous les boutons de Roblox")
			for other = index + 1, #items do
				local second = items[other]
				-- Deux bandes biaisées voisines partagent leurs pointes
				local shared = ShapeGeometry.lean(math.min(item.height, second.height)) + 1
				local overX = math.min(item.x + item.width, second.x + second.width) - math.max(item.x, second.x)
				local overY = math.min(item.y + item.height, second.y + second.height) - math.max(item.y, second.y)
				T.expect(overX <= shared or overY <= 1, what .. " et " .. second.id .. " se recouvrent")
			end
		end
	end

	-- Cette méthode permet de contrôler que tous les boutons s'atteignent aux flèches lorsqu'un écran est essayé, depuis chacun d'eux.
	local function checkReach(items, label: string)
		for _, start in items do
			local seen, queue = { [start.id] = true }, { start.id }
			while #queue > 0 do
				local id = table.remove(queue) :: string
				for _, way in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
					local reached = FocusMap.move(items, id, way[1], way[2]) :: string
					if not seen[reached] then
						seen[reached] = true
						table.insert(queue, reached)
					end
				end
			end
			for _, item in items do
				T.expect(seen[item.id], label .. " : " .. item.id .. " hors d'atteinte depuis " .. start.id)
			end
		end
	end

	T.describe("Menus : mise en page", function()
		T.it("menu : tient partout, quel que soit le choix sélectionné", function()
			for _, case in SCREENS do
				local canvas = canvasOf(case)
				for _, selected in { "Combat", "Training", "Commands" } do
					for _, trainable in { true, false } do
						local layout = MenuLayout.menu(canvas, selected, trainable)
						checkItems(case, canvas, layout.items, "menu")
						checkReach(layout.items, case[1])
						T.expect(layout.note.x + layout.note.width <= canvas.width, "joueurs en jeu")
						-- Le titre reste dans l'image et au-dessus des choix
						local bottom = layout.title.y + 2 * 0.92 * layout.title.size
						T.expect(bottom <= layout.choices[1].band.y + 1, case[1] .. " : titre sur les choix")
						for _, choice in layout.choices do
							-- Un choix ne mord pas sur le champ du personnage dessiné
							local edge = layout.right - ShapeGeometry.lean(choice.band.y + choice.band.height)
							T.expect(choice.band.x >= edge - 1, case[1] .. " : " .. choice.id .. " sur le champ blanc")
						end
					end
				end
			end
		end)

		T.it("sélection : tient partout, avec 0 à 3 bots, à deux, en jeu, et toute place du joueur", function()
			for _, case in SCREENS do
				local canvas = canvasOf(case)
				local cases = {}
				for bots = 0, 3 do
					table.insert(cases, scene(bots))
					table.insert(cases, scene(bots, { fights = false, inside = true }))
				end
				table.insert(cases, scene(0, { seat = 4, inside = true, requested = "Chud", delay = "NextMatch" }))
				table.insert(
					cases,
					scene(
						0,
						{ seat = 3, allowed = false, players = { { seat = 1, name = "Autre", character = "Chud" } } }
					)
				)
				for index, current in cases do
					local places = Places.places(current)
					local layout = MenuLayout.selection(canvas, places, IDS)
					local label = "sélection " .. index
					checkItems(case, canvas, layout.items, label, layout.extras)
					checkReach(layout.items, case[1] .. ", " .. label)
					for rank, spot in layout.places do
						for _, band in
							{
								spot.name or false,
								spot.status or false,
								spot.level or false,
								spot.remove or false,
								spot.add or false,
							}
						do
							if band then
								local what = string.format("%s, %s, place %d", case[1], label, rank)
								T.expect(band.y + band.height <= layout.top + 0.5, what .. " : sur le bandeau du bas")
								T.expect(band.x >= 0 and band.x + band.width <= canvas.width + 1, what .. " : dehors")
								local right = spot.left + layout.column - ShapeGeometry.lean(band.y)
								T.expect(
									rank == #layout.places
										or band.x + band.width <= right + ShapeGeometry.lean(band.height) + 2,
									what .. " : déborde sur la voisine"
								)
							end
						end
					end
					T.expect(layout.menu.y + layout.menu.height <= canvas.height, case[1] .. " : bouton Menu")
				end
			end
		end)

		T.it("sélection : accepte un registre bien plus grand, jusqu'à douze personnages", function()
			local many = {}
			for index = 1, 12 do
				many[index] = "Personnage" .. index
			end
			for _, case in SCREENS do
				local canvas = canvasOf(case)
				local layout = MenuLayout.selection(canvas, Places.places(scene(3)), many)
				T.expectEqual(#layout.cells, 12)
				local last = layout.cells[12].band
				T.expect(
					last.x + last.width <= layout.strip.x + layout.strip.width + 1,
					case[1] .. " : dépasse la bande"
				)
				checkReach(layout.items, case[1])
			end
		end)

		T.it("commandes : toutes les lignes tiennent, « Retour » assez grand au doigt", function()
			local rows = CommandSheet.rows()
			for _, case in SCREENS do
				local canvas = canvasOf(case)
				local layout = MenuLayout.commands(canvas, #rows)
				checkItems(case, canvas, layout.items, "commandes")
				local last = layout.rows[#rows]
				T.expect(last.y + last.height <= canvas.height, case[1])
				T.expect(
					layout.note.y - layout.note.size / 2 >= last.y + last.height,
					case[1] .. " : note sur la dernière ligne"
				)
				T.expect(
					layout.title.x * canvas.scale >= MenuLayout.ROBLOX_BUTTONS.width,
					case[1] .. " : titre sous Roblox"
				)
				local back = layout.back
				for index, header in layout.headers do
					local free = header.x + header.width <= back.x
						or header.y >= back.y + back.height
						or back.y >= header.y + header.height
					T.expect(free, case[1] .. " : « Retour » sur l'en-tête " .. index)
				end
				T.expect(last.x >= 0, case[1])
				T.expect(layout.title.size * canvas.scale >= 15, case[1] .. " : titre illisible")
			end
		end)
	end)

	T.describe("Menus : sélection aux flèches", function()
		T.it("va au plus proche, revient par l'autre bord en hauteur, et pas sur les côtés", function()
			local items = MenuLayout.menu(canvasOf(SCREENS[11]), "Combat", true).items
			T.expectEqual(FocusMap.move(items, "Combat", 0, 1), "Training")
			T.expectEqual(FocusMap.move(items, "Combat", 0, -1), "Commands")
			T.expectEqual(FocusMap.move(items, "Commands", 0, 1), "Combat")
			T.expectEqual(FocusMap.move(items, "Training", 1, 0), "Training")
			T.expectEqual(FocusMap.move(items, nil, 0, 1), "Combat", "rien de sélectionné")
		end)

		T.it("sélection : on longe les personnages jusqu'à « Jouer », et chaque ligne de bots", function()
			for _, case in SCREENS do
				local canvas = canvasOf(case)
				local free = MenuLayout.selection(canvas, Places.places(scene(0)), IDS).items
				T.expectEqual(
					FocusMap.move(free, "Play", -1, 0),
					if canvas.compact then "Menu" else "pick:" .. IDS[#IDS],
					case[1]
				)
				local id = "pick:" .. IDS[1] :: string?
				for _ = 1, #IDS + (if canvas.compact then 1 else 0) do
					id = FocusMap.move(free, id, 1, 0)
				end
				T.expectEqual(id, "Play", case[1])
				T.expectEqual(FocusMap.move(free, "add:2", 1, 0), "add:3", case[1])
				local full = MenuLayout.selection(canvas, Places.places(scene(3)), IDS).items
				T.expectEqual(FocusMap.move(full, "level:Bot2", 1, 0), "remove:Bot2", case[1])
				T.expectEqual(FocusMap.move(full, "remove:Bot2", 1, 0), "level:Bot3", case[1])
				T.expectEqual(FocusMap.move(full, "character:Bot2", 0, 1), "level:Bot2", case[1])
				-- « Menu » quitte la partie : on n'y tombe pas en descendant d'un bot
				local calm = MenuLayout.selection(canvas, Places.places(scene(3, { fights = false })), IDS).items
				for _, items in { full, calm } do
					for _, prefix in { "character:Bot", "level:Bot", "remove:Bot" } do
						for bot = 2, 4 do
							local from = prefix .. bot
							if FocusMap.find(items, from) then
								T.expect(FocusMap.move(items, from, 0, 1) ~= "Menu", case[1] .. " : " .. from)
							end
						end
					end
				end
			end
		end)

		T.it("un bot ajouté reçoit la sélection, jamais sur ce qui le retire", function()
			for _, case in SCREENS do
				local canvas = canvasOf(case)
				for _, fights in { true, false } do
					local before = MenuLayout.selection(canvas, Places.places(scene(0)), IDS).items
					local after = MenuLayout.selection(canvas, Places.places(scene(3, { fights = fights })), IDS).items
					for seat = 2, 4 do
						local add = "add:" .. seat
						local kept = FocusMap.keep(after, FocusMap.find(before, add), add, nil) :: string
						T.expect(
							kept == "character:Bot" .. seat or kept == "level:Bot" .. seat,
							case[1] .. " : " .. kept
						)
					end
				end
			end
		end)

		T.it("un bot retiré laisse la sélection au plus près", function()
			local canvas = canvasOf(SCREENS[11])
			local before = MenuLayout.selection(canvas, Places.places(scene(1)), IDS).items
			local after = MenuLayout.selection(canvas, Places.places(scene(0)), IDS).items
			local kept = FocusMap.keep(after, FocusMap.find(before, "remove:Bot2"), "remove:Bot2", "Play")
			T.expectEqual(kept, "add:2")
			T.expectEqual(FocusMap.keep(after, nil, "Play", nil), "Play")
			T.expectEqual(FocusMap.keep(after, nil, "disparu", "Play"), "Play")
		end)
	end)

	T.describe("Menus : commandes affichées", function()
		-- Cette méthode permet de réunir toutes les touches du jeu lorsqu'on vérifie celles de l'écran.
		local function known()
			local codes = {
				[InputConfig.SELECTION_KEY.Name] = true,
				[InputConfig.BOT_PANEL_KEY.Name] = true,
				[InputConfig.GAMEPAD_SELECT.Name] = true,
			}
			for _, device in { InputConfig.KEYBOARD, InputConfig.GAMEPAD } do
				for _, list in device do
					for _, code in list do
						codes[code.Name] = true
					end
				end
			end
			return codes
		end

		T.it("chaque touche montrée est bien celle d'une action, et chaque action est montrée", function()
			local codes, shown = known(), {}
			for _, row in CommandSheet.rows() do
				T.expect(#row.keyboard > 0 and #row.gamepad > 0, row.title)
				for _, list in { row.keyboard, row.gamepad } do
					for _, part in list do
						if part.code then
							T.expect(codes[part.code.Name], row.title .. " : " .. part.code.Name)
							shown[part.code.Name] = true
						end
					end
				end
			end
			for name, keys in InputConfig.KEYBOARD do
				T.expect(shown[keys[1].Name], "clavier : " .. name)
			end
			for _, name in { "jump", "attack", "special", "shield", "grab" } do
				for _, button in InputConfig.GAMEPAD[name] do
					T.expect(shown[button.Name], "manette : " .. button.Name)
				end
			end
		end)

		T.it("donne les lettres d'un clavier QWERTY, et ne dit pas que le coup fort se charge", function()
			T.expectEqual(CommandSheet.alternates(), "Clavier QWERTY : A pour Q, W pour Z, ; pour M")
			for _, row in CommandSheet.rows() do
				for _, list in { row.keyboard, row.gamepad } do
					for _, part in list do
						T.expect(not string.find(string.lower(part.text), "charg"), row.title)
					end
				end
			end
		end)

		T.it("ouvrir la sélection et le panneau des bots ne prend aucune touche du combat", function()
			for _, list in InputConfig.KEYBOARD do
				T.expect(not table.find(list, InputConfig.SELECTION_KEY))
				T.expect(not table.find(list, InputConfig.BOT_PANEL_KEY))
			end
			T.expect(InputConfig.SELECTION_KEY ~= InputConfig.BOT_PANEL_KEY)
		end)
	end)

	T.describe("Menus : personnages montrés", function()
		local Drawings = loader:require("src/shared/Drawings")

		T.it("chaque pose choisie existe dans les gestes du personnage", function()
			for id, character in Characters do
				for _, menu in { true, false } do
					local choice = Showcase.choice(character, menu)
					if choice and character.drawings then
						local track = Drawings[character.drawings].tracks[choice.track]
						T.expect(track and track.frames[choice.at], id .. " : " .. choice.track)
					elseif choice then
						local move = character.moves[choice.track]
						local found = false
						for _, key in move.animation.keys do
							found = found or key.at == choice.at
						end
						T.expect(found, id .. " : " .. choice.track .. " " .. choice.at)
					end
				end
			end
		end)

		T.it("un personnage sans pose choisie se montre quand même", function()
			local joints = Showcase.joints(Characters.Novice, nil)
			T.expect(joints.Root ~= nil and joints.LeftShoulder ~= nil)
			local set = Drawings.Chud
			T.expectEqual(Showcase.drawing(set, nil), set.poses[set.tracks.Idle.frames[1]])
			T.expectEqual(Showcase.drawing(set, { track = "Inconnue", at = 5 }), set.poses[set.tracks.Idle.frames[1]])
		end)

		T.it("attend les pièces d'un corps, pas ce que Roblox n'envoie pas", function()
			-- Cette méthode permet de créer un corps simulé d'après les classes de ses descendants.
			local function body(classes)
				return {
					GetDescendants = function()
						local list = {}
						for index, class in classes do
							list[index] = {
								IsA = function(_, name)
									return name == class
								end,
							}
						end
						return list
					end,
				}
			end
			T.expectEqual(
				Showcase.pieceCount(body({ "BasePart", "Camera", "Attachment", "Status", "JointInstance" })),
				3
			)
		end)

		T.it("les personnages du menu sont au registre", function()
			T.expect(Characters[MenuConfig.COVER.left] and Characters[MenuConfig.COVER.middle])
		end)
	end)
end
