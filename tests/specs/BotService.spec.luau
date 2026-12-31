-- Vérifie le serveur des bots d'entraînement (issue #145) avec des combattants simulés : qui peut en demander et combien, l'arrivée d'un
-- autre joueur, la partie qui se joue, et ce que devient la partie en cours (Server.MatchService, chargé en vrai).
return function(T, Loader)
	-- Cette méthode permet de monter le service : joueurs, horloge et créations de corps se pilotent à la main.
	local function newWorld()
		local world = {
			now = 100,
			players = {},
			handler = nil,
			delays = {},
			loading = {},
			fighters = {},
			added = nil,
			removing = nil,
			playing = {},
			entries = {},
			frame = nil,
		}
		-- Cette méthode permet de créer une instance simulée : attributs, enfants, signaux des remotes.
		local function newInstance(class: string)
			local instance = setmetatable({ ClassName = class, attributes = {}, children = {} }, {
				__newindex = function(self, key, value)
					rawset(self, key, value)
					if key == "Name" and class == "Configuration" and not world.entries[value] then
						-- La première est celle du bot ; la suivante, son entrée dans la partie
						world.entries[value] = self
					end
				end,
			})
			function instance.SetAttribute(_, name, value)
				instance.attributes[name] = value
			end
			function instance.GetAttribute(_, name)
				return instance.attributes[name]
			end
			function instance.Destroy()
				instance.destroyed = true
			end
			instance.OnServerEvent = {
				Connect = function(_, callback)
					world.handler = callback
				end,
			}
			return instance
		end
		local loader = Loader.new({
			CollectionService = {
				GetTagged = function()
					return {}
				end,
			},
			Players = {
				GetPlayers = function()
					return world.players
				end,
				PlayerAdded = {
					Connect = function(_, callback)
						world.added = callback
					end,
				},
				PlayerRemoving = {
					Connect = function(_, callback)
						world.removing = callback
					end,
				},
			},
			RunService = {
				Heartbeat = {
					Connect = function(_, callback)
						world.frame = callback
					end,
				},
				IsStudio = function()
					error("les bots ne doivent pas dépendre de Studio")
				end,
			},
			Workspace = {
				GetAttribute = function()
					return nil
				end,
				GetServerTimeNow = function()
					return world.now
				end,
			},
		}, {
			os = {
				clock = function()
					return world.now
				end,
			},
			debug = { profilebegin = function() end, profileend = function() end },
			task = {
				spawn = function(callback, ...)
					coroutine.wrap(callback)(...)
				end,
				defer = function(callback)
					callback()
				end,
				delay = function(time, callback)
					table.insert(world.delays, { at = world.now + time, callback = callback })
				end,
			},
			Instance = { new = newInstance },
			script = {
				Parent = {
					BotSight = "src/server/Bots/BotSight",
					Parent = {
						FighterSpawner = "src/server/FighterSpawner",
						MatchService = "src/server/MatchService",
						ServerFighter = "src/server/ServerFighter",
					},
				},
			},
		})
		local match = loader:require("src/server/MatchService")
		world.match = match
		loader.cache["src/server/Bots/BotSight.luau"] = {
			all = function()
				return {}
			end,
			others = function()
				return {}
			end,
		}
		loader.cache["src/server/FighterSpawner.luau"] = {
			slotOf = function()
				return if world.unseated then nil else 1
			end,
			othersInside = function(player)
				local count = 0
				for other in world.playing do
					count += if other ~= player then 1 else 0
				end
				return count
			end,
			isPlaying = function(player)
				return world.playing[player] == true
			end,
			onCrowd = function(callback)
				world.crowd = callback
			end,
			onEntered = function(callback)
				world.entered = callback
			end,
			slotColor = function()
				return "couleur"
			end,
		}
		loader.cache["src/server/ServerFighter.luau"] = {
			new = function(options)
				if world.slow then
					-- Le corps se charge : la création attend que le test la libère
					table.insert(world.loading, coroutine.running())
					coroutine.yield()
				end
				if world.broken then
					return nil
				end
				local fighter = { id = options.id, options = options, character = options.character, respawns = 0 }
				world.fighters[options.id] = fighter
				return fighter
			end,
			join = function(fighter, counted)
				fighter.inGame = true
				match.join(fighter.id, fighter.options.name, fighter.options.color, counted, fighter.options.order)
				fighter.options.onPlaced()
			end,
			respawn = function(fighter)
				fighter.respawns += 1
				fighter.options.onPlaced()
			end,
			destroy = function(fighter)
				world.fighters[fighter.id] = nil
				if fighter.inGame then
					match.leave(fighter.id)
				end
			end,
			update = function() end,
		}
		match.start()
		loader:require("src/server/Bots/BotService").start(loader:require("src/shared/Stages").Main)

		-- Cette méthode permet de faire arriver un joueur au menu.
		function world.arrive(id: string)
			local player = { Name = id, attributes = {} }
			function player.SetAttribute(_, name, value)
				player.attributes[name] = value
			end
			table.insert(world.players, player)
			world.added(player)
			return player
		end
		-- Cette méthode permet de faire entrer un joueur dans la partie, comme Server.FighterSpawner.
		function world.enter(player, intent: string)
			world.crowd(player, intent)
			match.join(player.Name, player.Name, "bleu", true)
			world.playing[player] = true
			world.entered(player)
		end
		-- Cette méthode permet de ramener un joueur au menu, comme Server.FighterSpawner.
		function world.exit(player)
			world.playing[player] = nil
			world.crowd(player, nil)
			local others = next(world.playing) ~= nil
			match.leave(player.Name, others)
			if not others then
				match.startOver()
			end
		end
		-- Cette méthode permet de faire arriver un joueur, qui entre aussitôt dans la partie, à l'entraînement.
		function world.join(id: string)
			local player = world.arrive(id)
			world.enter(player, "Training")
			return player
		end
		-- Cette méthode permet d'envoyer une demande d'un client, qui peut attendre un chargement.
		function world.ask(player, action, value, detail)
			coroutine.wrap(world.handler)(player, action, value, detail)
		end
		-- Cette méthode permet de laisser passer du temps : les délais échus se déclenchent.
		function world.wait(seconds: number)
			world.now += seconds
			local due = world.delays
			world.delays = {}
			for _, entry in due do
				if entry.at <= world.now then
					entry.callback()
				else
					table.insert(world.delays, entry)
				end
			end
		end
		-- Cette méthode permet de compter les bots en vie lorsqu'un test vérifie un ajout ou un retrait.
		function world.count(): number
			local count = 0
			for _ in world.fighters do
				count += 1
			end
			return count
		end
		return world
	end

	T.describe("Bots : serveur", function()
		T.it("ajoute jusqu'à trois bots, pas un de plus, et les retire", function()
			local world = newWorld()
			local player = world.join("Seul")
			for _ = 1, 5 do
				world.ask(player, "add", "Novice")
			end
			T.expectEqual(world.count(), 3)
			T.expect(
				world.fighters.Bot2 and world.fighters.Bot3 and world.fighters.Bot4,
				"la place du joueur est gardée"
			)
			world.ask(player, "remove", "Bot3")
			T.expectEqual(world.count(), 2)
			world.ask(player, "clear")
			T.expectEqual(world.count(), 0)
		end)

		T.it("compte les bots en cours de création", function()
			local world = newWorld()
			local player = world.join("Seul")
			world.slow = true
			for _ = 1, 6 do
				world.ask(player, "add", "Chud")
			end
			T.expectEqual(#world.loading, 3)
			for _, thread in world.loading do
				coroutine.resume(thread)
			end
			T.expectEqual(world.count(), 3)
		end)

		T.it("retirer le seul bot en jeu n'annule pas celui qui se charge encore", function()
			local world = newWorld()
			local player = world.join("Seul")
			world.ask(player, "add", "Novice")
			world.slow = true
			world.ask(player, "add", "Chud")
			world.ask(player, "remove", "Bot2")
			T.expectEqual(world.count(), 0)
			coroutine.resume(world.loading[1])
			T.expectEqual(world.count(), 1)
			T.expect(world.fighters.Bot3, "le Chud est entré")
			T.expectEqual(world.match.knockOut("Seul"), true)
			T.expect(world.match.isPlaying(), "à l'entraînement")
		end)

		T.it("ignore une rafale de demandes", function()
			local world = newWorld()
			local player = world.join("Seul")
			for _ = 1, 500 do
				world.ask(player, "percent", 50)
			end
			world.ask(player, "add", "Novice")
			T.expectEqual(world.count(), 0)
			world.wait(2)
			world.ask(player, "add", "Novice")
			T.expectEqual(world.count(), 1)
		end)

		T.it("retire les bots à l'arrivée d'un autre joueur, même en création, et n'en crée plus", function()
			local world = newWorld()
			local player = world.join("Premier")
			world.ask(player, "add", "Novice")
			world.slow = true
			world.ask(player, "add", "Novice")
			local second = world.join("Second")
			T.expectEqual(world.count(), 0)
			coroutine.resume(world.loading[1])
			T.expectEqual(world.count(), 0, "la création en cours n'aboutit pas")
			world.slow = false
			world.ask(player, "add", "Novice")
			world.ask(second, "add", "Novice")
			T.expectEqual(world.count(), 0)
			T.expectEqual(world.match.phase(), "Contested", "une partie normale à deux")
			world.exit(second)
			world.players = { player }
			world.removing(second)
			world.wait(6)
			world.ask(player, "add", "Novice")
			T.expectEqual(world.count(), 1, "seul de nouveau")
		end)

		T.it("rend le pourcentage choisi à chaque réapparition, à l'entraînement", function()
			local world = newWorld()
			local player = world.join("Seul")
			world.ask(player, "add", "Novice")
			world.ask(player, "percent", 100)
			T.expectEqual(world.match.percent("Bot2"), 100)
			T.expectEqual(world.match.percent("Seul"), 0)
			world.match.knockOut("Bot2")
			world.fighters.Bot2.options.onPlaced()
			T.expectEqual(world.match.percent("Bot2"), 100)
			world.match.setPercent("Seul", 80)
			world.ask(player, "reset")
			T.expectEqual(world.match.percent("Bot2") + world.match.percent("Seul"), 0)
		end)
	end)

	T.describe("Bots : au menu et en jeu", function()
		T.it("choisis au menu, ils n'entrent en jeu qu'avec leur joueur, et en sortent avec lui", function()
			local world = newWorld()
			local player = world.arrive("Seul")
			world.ask(player, "add", "Novice")
			world.ask(player, "add", "Chud")
			T.expectEqual(world.count(), 0, "personne ne joue encore")
			world.enter(player, "Combat")
			T.expectEqual(world.count(), 2)
			T.expectEqual(world.match.phase(), "Contested", "en combat, ils se battent")
			world.match.knockOut("Seul")
			world.exit(player)
			T.expectEqual(world.count(), 0)
			T.expect(world.match.isPlaying(), "personne n'est déclaré vainqueur")
			world.enter(player, "Training")
			T.expectEqual(world.count(), 2, "toujours choisis")
			T.expectEqual(world.match.phase(), "Alone", "à l'entraînement, plus rien ne compte")
		end)

		T.it("un joueur au menu ne chasse pas les bots d'un autre ; entré, si", function()
			local world = newWorld()
			local first = world.join("Premier")
			world.ask(first, "add", "Novice")
			local second = world.arrive("Second")
			T.expectEqual(world.count(), 1)
			T.expectEqual(first.attributes.BotsAllowed, true)
			T.expectEqual(second.attributes.BotsAllowed, false)
			world.ask(second, "clear")
			T.expectEqual(world.count(), 1, "ce ne sont pas les siens")
			world.enter(second, "Combat")
			T.expectEqual(world.count(), 0)
			T.expectEqual(first.attributes.BotsAllowed, false)
			T.expectEqual(world.match.phase(), "Contested")
		end)

		T.it(
			"des bots préparés au menu disparaissent si un autre joueur entre d'abord, qui joue à sa façon",
			function()
				local world = newWorld()
				local first, second = world.arrive("Premier"), world.arrive("Second")
				world.ask(first, "add", "Novice")
				world.enter(second, "Training")
				T.expectEqual(world.count(), 0)
				T.expectEqual(first.attributes.BotsAllowed, false)
				T.expectEqual(world.match.knockOut("Second"), true)
				T.expectEqual(world.match.phase(), "Alone", "seul à l'entraînement")
				world.enter(first, "Combat")
				T.expectEqual(world.match.phase(), "Contested", "à deux, ce n'est plus un entraînement")
			end
		)

		T.it("un double clic n'ajoute qu'un bot, et rien tant que le jeu du joueur charge", function()
			local world = newWorld()
			local player = world.arrive("Seul")
			world.unseated = true
			world.ask(player, "add", "Chud", 2)
			T.expectEqual(world.entries.Bot2, nil)
			world.unseated = false
			world.ask(player, "add", "Chud", 2)
			world.ask(player, "add", "Chud", 2)
			world.enter(player, "Combat")
			T.expectEqual(world.count(), 1)
		end)

		T.it("celui qui reste seul retrouve ce qu'il avait choisi au menu", function()
			for intent, phase in { Combat = "Contested", Training = "Alone" } do
				local world = newWorld()
				local first = world.join("Premier")
				local second = world.arrive("Second")
				world.enter(second, intent)
				world.exit(first)
				world.ask(second, "add", "Novice", 2)
				T.expectEqual(world.count(), 1)
				T.expectEqual(world.match.phase(), phase, intent)
			end
		end)

		T.it("seul de nouveau à l'entraînement, il n'y perd plus de vie dès la partie suivante", function()
			local world = newWorld()
			world.join("Premier")
			local second = world.arrive("Second")
			world.enter(second, "Combat")
			world.exit(second)
			world.wait(6)
			for _ = 1, 4 do
				T.expectEqual(world.match.knockOut("Premier"), true)
			end
			T.expect(world.match.round() > 0, "celui qui attendait a pu entrer")
		end)

		T.it("ce que le panneau a réglé n'est pas défait par le bot suivant", function()
			local world = newWorld()
			local player = world.arrive("Seul")
			world.enter(player, "Combat")
			world.ask(player, "behavior", "Walk")
			world.ask(player, "add", "Novice")
			T.expectEqual(world.match.phase(), "Alone", "il marche, il ne se bat pas")
		end)

		T.it("un corps qui ne charge pas ne prive pas les autres de bots", function()
			local world = newWorld()
			local player, other = world.join("Seul"), world.arrive("Autre")
			world.broken = true
			world.ask(player, "add", "Novice")
			world.exit(player)
			T.expectEqual(other.attributes.BotsAllowed, true)
		end)

		T.it("à l'entraînement sans bot, on ne perd pas de vie ; en combat, si", function()
			for intent, survives in { Training = true, Combat = false } do
				local world = newWorld()
				world.enter(world.arrive("Seul"), intent)
				local alive = true
				for _ = 1, 3 do
					alive = world.match.knockOut("Seul")
				end
				T.expectEqual(alive, survives, intent)
			end
		end)

		T.it("change le personnage et le niveau d'un seul bot", function()
			local world = newWorld()
			local player = world.join("Seul")
			world.ask(player, "add", "Novice")
			world.ask(player, "add", "Novice")
			world.ask(player, "character", "Chud", "Bot2")
			T.expectEqual(world.fighters.Bot2.character.id, "Chud")
			T.expectEqual(world.fighters.Bot3.character.id, "Novice")
			world.ask(player, "level", "Hard", "Bot3")
			T.expectEqual(world.entries.Bot3.attributes.Level, "Hard")
			T.expectEqual(world.entries.Bot2.attributes.Level, "Medium")
			world.ask(player, "character", "Chud", "Bot9")
			T.expectEqual(world.count(), 2)
		end)

		T.it("changer d'adversaire en plein combat commence une autre partie, sans vainqueur", function()
			local world = newWorld()
			local player = world.arrive("Seul")
			world.ask(player, "add", "Novice")
			world.enter(player, "Combat")
			world.match.setPercent("Seul", 90)
			world.match.knockOut("Bot2")
			world.ask(player, "character", "Chud", "Bot2")
			T.expect(world.match.isPlaying())
			T.expectEqual(world.match.percent("Seul"), 0)
			T.expectEqual(world.match.knockOut("Bot2"), true)
			T.expectEqual(world.match.knockOut("Bot2"), true, "trois vies")
			T.expectEqual(world.match.knockOut("Bot2"), false)
		end)

		T.it("son joueur parti pendant qu'il se charge, un bot n'entre pas", function()
			local world = newWorld()
			local player = world.arrive("Seul")
			world.ask(player, "add", "Novice")
			world.slow = true
			world.enter(player, "Combat")
			world.exit(player)
			for _, thread in world.loading do
				coroutine.resume(thread)
			end
			T.expectEqual(world.count(), 0)
			world.players = {}
			world.removing(player)
			T.expectEqual(next(world.fighters), nil)
		end)
	end)

	T.describe("Bots : partie en cours", function()
		T.it("entraînement : personne ne perd de vie et la partie ne finit pas", function()
			local world = newWorld()
			local player = world.join("Seul")
			world.ask(player, "add", "Novice")
			for _ = 1, 10 do
				T.expectEqual(world.match.knockOut("Seul"), true)
				T.expectEqual(world.match.knockOut("Bot2"), true)
			end
			T.expect(world.match.isPlaying())
			T.expectEqual(world.match.phase(), "Alone", "changer de personnage reste immédiat")
		end)

		T.it("« se bat » : une vraie partie commence, avec un vainqueur, puis une autre", function()
			local world = newWorld()
			local player = world.join("Seul")
			world.match.setPercent("Seul", 60)
			world.ask(player, "add", "Novice")
			world.ask(player, "behavior", "Fight")
			T.expectEqual(world.fighters.Bot2.respawns, 1, "tout le monde réapparaît")
			T.expectEqual(world.match.percent("Seul"), 0)
			T.expectEqual(world.match.phase(), "Contested")
			T.expectEqual(world.match.knockOut("Bot2"), true)
			T.expectEqual(world.match.knockOut("Bot2"), true)
			T.expectEqual(world.match.knockOut("Bot2"), false, "éliminé")
			T.expect(not world.match.isPlaying())
			world.wait(5)
			T.expect(world.match.isPlaying())
			T.expectEqual(world.fighters.Bot2.respawns, 2)
		end)

		T.it("revenir à l'entraînement ou tout retirer relance celui qui était éliminé, une seule fois", function()
			for _, request in { { "behavior", "Idle" }, { "clear" } } do
				local world = newWorld()
				local player = world.join("Seul")
				local restarts = 0
				world.match.onRestart(function()
					restarts += 1
				end)
				world.ask(player, "add", "Novice")
				world.ask(player, "behavior", "Fight")
				restarts = 0
				for _ = 1, 3 do
					world.match.knockOut("Seul")
				end
				T.expect(not world.match.isPlaying())
				world.wait(1)
				world.ask(player, request[1], request[2])
				T.expect(world.match.isPlaying(), request[1])
				T.expect(world.match.isActive("Seul"))
				T.expectEqual(restarts, 1)
				world.wait(10)
				T.expectEqual(restarts, 1, "la relance prévue ne compte plus")
			end
		end)

		T.it("revenir à l'entraînement donne aux bots le pourcentage affiché", function()
			local world = newWorld()
			local player = world.join("Seul")
			world.ask(player, "behavior", "Fight")
			world.ask(player, "add", "Novice")
			world.match.setPercent("Bot2", 87)
			world.match.setPercent("Seul", 40)
			world.ask(player, "behavior", "Idle")
			T.expectEqual(world.match.percent("Bot2"), 0)
			T.expectEqual(world.match.percent("Seul"), 40, "celui du joueur reste")
		end)

		T.it("retirer trois bots qui se battent ne désigne pas de vainqueur", function()
			local world = newWorld()
			local player = world.join("Seul")
			world.ask(player, "behavior", "Fight")
			for _ = 1, 3 do
				world.ask(player, "add", "Novice")
			end
			for _ = 1, 3 do
				world.match.knockOut("Bot3")
			end
			world.ask(player, "clear")
			T.expect(world.match.isPlaying())
		end)
	end)
end
