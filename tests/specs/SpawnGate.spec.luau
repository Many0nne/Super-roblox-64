-- Vérifie qui juge un combattant qui vient d'apparaître, et quand (issue #64) : la règle pure, puis le serveur avec un faux
-- client lent, un client muet et un joueur dont l'appareil charge encore.
return function(T, Loader)
	T.describe("Apparition : qui juge les limites, et quand", function()
		local loader = Loader.new()
		local SpawnGate = loader:require("src/shared/SpawnGate")
		local GameConfig = loader:require("src/shared/GameConfig")
		local stage = loader:require("src/shared/Stages").Main

		T.it("ne coûte rien tant que le client ne pilote pas, où que soit le personnage", function()
			-- Relevé en jeu : y = 105,7 reçu d'un client lent 3,7 s après l'apparition, une vie perdue
			T.expectEqual(SpawnGate.judge(stage, 0, 105.7, 3.7, false), "Waiting")
			T.expectEqual(SpawnGate.judge(stage, 10, 3, GameConfig.DRIVE_TIMEOUT - 0.01, false), "Waiting")
		end)

		T.it("compte une sortie dès que le client pilote, même juste après l'apparition", function()
			T.expectEqual(SpawnGate.judge(stage, 10, 3, 0, true), "Playing")
			local zone = stage.blastZone
			for _, point in
				{ { 0, zone.top + 0.1 }, { 0, zone.bottom - 0.1 }, { zone.left - 0.1, 0 }, { zone.right + 0.1, 0 } }
			do
				T.expectEqual(SpawnGate.judge(stage, point[1], point[2], 0.05, true), "Out")
			end
		end)

		T.it("ne laisse pas un client muet en jeu sans limite, même posé dans le stage", function()
			T.expectEqual(SpawnGate.judge(stage, 10, 3, GameConfig.DRIVE_TIMEOUT, false), "Late")
			T.expectEqual(SpawnGate.judge(stage, 10, 3, GameConfig.DRIVE_TIMEOUT * 10, true), "Playing")
		end)
	end)

	-- Cette méthode permet de créer un signal simulé que le test déclenche lui-même.
	local function newSignal()
		local signal = { callbacks = {} }
		function signal.Connect(_, callback)
			table.insert(signal.callbacks, callback)
			return {
				Disconnect = function()
					table.remove(signal.callbacks, table.find(signal.callbacks, callback) :: number)
				end,
			}
		end
		signal.Once = signal.Connect
		function signal.fire(...)
			for _, callback in table.clone(signal.callbacks) do
				callback(...)
			end
		end
		return signal
	end

	-- Cette méthode permet de monter Server.FighterSpawner avec un seul joueur, une horloge et des délais tenus par le test.
	-- `silent` : le client ne s'est pas annoncé prêt.
	local function newWorld(presence: string, silent: boolean?)
		local world = { now = 100, losses = 0, joined = 0, delays = {}, situation = nil :: any }
		local heartbeat, added, removing, restart = newSignal(), newSignal(), newSignal(), nil
		local remotes, tags = {}, {}
		local Presences = { Loading = "Loading", Connected = "Connected" }

		-- Cette méthode permet de créer une instance simulée : attributs, enfants par nom, signaux.
		local function newInstance(class: string)
			local instance = { className = class, attributes = {}, children = {}, OnServerEvent = newSignal() }
			function instance.FireClient(_, _, ...)
				world.told = { ... }
			end
			instance.DescendantAdded, instance.Died = newSignal(), newSignal()
			function instance.IsA(_, name)
				return name == class or (name == "BasePart" and class == "Part")
			end
			function instance.FindFirstChild(_, name)
				return instance.children[name]
			end
			function instance.FindFirstChildOfClass(_, name)
				return instance.children[name]
			end
			function instance.GetDescendants()
				return {}
			end
			function instance.SetAttribute(_, name, value)
				instance.attributes[name] = value
			end
			function instance.GetAttribute(_, name)
				return instance.attributes[name]
			end
			function instance.Destroy() end
			if class == "RemoteEvent" then
				table.insert(remotes, instance)
			end
			return instance
		end

		local player = { UserId = 1, DisplayName = "Joueur", Parent = {}, Presence = Presences[presence] }
		local presenceChanged = newSignal()
		function player.SetAttribute(_, name, value)
			player[name] = value
		end
		function player.GetPropertyChangedSignal()
			return presenceChanged
		end
		function player.LoadCharacterWithHumanoidDescriptionAsync()
			local character, root, humanoid = newInstance("Model"), newInstance("Part"), newInstance("Humanoid")
			root.Size, root.AssemblyMass = Vector3.new(2, 2, 1), 10
			-- Là où Roblox charge un personnage : au-dessus des limites
			root.Position = Vector3.new(0, 106.2, 0)
			root.CFrame = CFrame.lookAt(Vector3.zero, Vector3.new(-1, 0, 0))
			function root.SetNetworkOwner(_, owner)
				root.owner = owner
			end
			humanoid.HipHeight, humanoid.RigType = 2, "R15"
			character.children = { HumanoidRootPart = root, Humanoid = humanoid }
			function character.PivotTo(_, cframe)
				root.Position = cframe.Position
			end
			player.Character = character
			if world.whileLoading then
				world.whileLoading()
			end
		end

		local loader = Loader.new({
			CollectionService = {
				AddTag = function(_, model)
					tags[model] = true
				end,
				RemoveTag = function(_, model)
					tags[model] = nil
				end,
				HasTag = function(_, model)
					return tags[model] == true
				end,
			},
			PhysicsService = {
				IsCollisionGroupRegistered = function()
					return true
				end,
				CollisionGroupSetCollidable = function() end,
			},
			Players = {
				PlayerAdded = added,
				PlayerRemoving = removing,
				GetPlayers = function()
					return { player }
				end,
			},
			RunService = { Heartbeat = heartbeat },
			Workspace = {
				Gravity = 196.2,
				GetServerTimeNow = function()
					return 5000 + world.now
				end,
			},
		}, {
			os = {
				clock = function()
					return world.now
				end,
			},
			task = {
				spawn = function(callback, ...)
					callback(...)
				end,
				delay = function(time, callback)
					table.insert(world.delays, { at = world.now + time, callback = callback })
				end,
			},
			typeof = function(value)
				return if type(value) == "table" and value.className then "Instance" else typeof(value)
			end,
			Instance = { new = newInstance },
			Enum = setmetatable({ PlayerPresence = Presences }, {
				__index = function()
					return setmetatable({}, {
						__index = function(_, name)
							return name
						end,
					})
				end,
			}),
			script = {
				Parent = {
					CharacterService = "src/server/CharacterService",
					RigBuilder = "src/server/RigBuilder",
					CombatService = "src/server/CombatService",
					EffectsService = "src/server/EffectsService",
					RebirthService = "src/server/RebirthService",
					MatchService = "src/server/MatchService",
				},
			},
		})
		local nothing = function() end
		local Characters = loader:require("src/shared/Characters")
		loader.cache["src/server/CharacterService.luau"] = {
			start = function(source)
				world.situation, world.respawn = source.situation, source.respawn
			end,
			take = function()
				return Characters.Novice
			end,
			settle = nothing,
			forget = nothing,
		}
		loader.cache["src/server/CombatService.luau"] = {
			reset = nothing,
			unregister = nothing,
			onStruck = function(callback)
				world.strike = callback
			end,
			actedSince = function(_, since)
				return world.actedAt ~= nil and world.actedAt > since
			end,
			register = function()
				world.joined += 1
			end,
			startLife = nothing,
			setCharacter = nothing,
			shield = function(_, duration)
				world.protectedUntil = world.now + duration
			end,
			isEngaged = nothing,
			occupation = nothing,
		}
		loader.cache["src/server/EffectsService.luau"] = { knockOut = nothing }
		loader.cache["src/server/MatchService.luau"] = {
			join = nothing,
			leave = function()
				world.left = (world.left or 0) + 1
			end,
			startOver = nothing,
			round = function()
				return 0
			end,
			phase = function()
				return "Contested"
			end,
			percent = function()
				return 0
			end,
			knockOut = function()
				world.losses += 1
				return true
			end,
			onRestart = function(callback)
				restart = callback
			end,
		}
		local spawner = loader:require("src/server/FighterSpawner")
		spawner.start(loader:require("src/shared/Stages").Main)

		-- Cette méthode permet de faire passer le temps : délais échus, puis une image serveur, dix fois par seconde.
		function world.wait(seconds)
			local stop = world.now + seconds
			while world.now < stop - 1e-6 do
				world.now += 0.1
				for index = #world.delays, 1, -1 do
					if world.delays[index].at <= world.now then
						table.remove(world.delays, index).callback()
					end
				end
				heartbeat.fire()
			end
		end
		-- Cette méthode permet de recevoir l'annonce du client : il pilote `model`.
		function world.announce(model, event)
			remotes[1].OnServerEvent.fire(player, model, event)
		end
		-- Cette méthode permet de recevoir une position du client : le moteur l'ignore si la racine n'est pas à lui.
		function world.receive(x, y)
			local root = player.Character.children.HumanoidRootPart
			if root.owner == player and not root.Anchored then
				root.Position = Vector3.new(x, y, 0)
			end
		end
		-- Cette méthode permet d'envoyer une demande du menu : jouer, ou quitter la partie.
		function world.ask(action, intent)
			remotes[2].OnServerEvent.fire(player, action, intent)
		end
		function world.connect()
			player.Presence = Presences.Connected
			presenceChanged.fire()
		end
		function world.restart()
			restart()
		end
		-- « Jouer » pressé dès l'arrivée : la demande attend que le jeu soit chargé
		remotes[2].OnServerEvent.fire(player, "play", "Combat")
		if not silent then
			world.announce(nil)
		end
		world.player = player
		world.loader = loader
		world.timeout = loader:require("src/shared/GameConfig").DRIVE_TIMEOUT
		return world
	end

	local OUT_X = Loader.new():require("src/shared/Stages").Main.blastZone.left - 1

	T.describe("Apparition : le serveur face à un client lent", function()
		T.it("tient le personnage à son point tant que le client ne le pilote pas, puis le lui donne", function()
			local world = newWorld("Connected")
			local root = world.player.Character.children.HumanoidRootPart
			world.wait(3.7)
			world.receive(0, 105.7)
			world.wait(1)
			T.expectEqual(world.losses, 0)
			T.expectEqual(root.Position.Y, 3)
			T.expectEqual(root.Anchored, true)
			world.announce(world.player.Character)
			T.expectEqual(root.Anchored, false)
			T.expectEqual(root.owner, world.player)
			world.wait(30)
			T.expectEqual(world.losses, 0)
		end)

		T.it(
			"compte une vraie sortie juste après l'annonce, une seule fois, et recommence à chaque apparition",
			function()
				local world = newWorld("Connected")
				for life = 1, 3 do
					local character = world.player.Character
					world.announce(character)
					T.expectEqual(character:GetAttribute("ExitPoint"), nil)
					world.receive(OUT_X, 0)
					world.wait(0.1)
					T.expectEqual(world.losses, life)
					-- La caméra des clients cadre ce point
					T.expectNear(character:GetAttribute("ExitPoint").X, OUT_X, 1e-3)
					world.wait(1.2)
					T.expect(world.player.Character ~= character, "réapparu")
					-- L'annonce de la vie d'avant ne vaut pas pour celle-ci
					world.announce(character)
					world.receive(OUT_X, 0)
					world.wait(1)
					T.expectEqual(world.losses, life)
				end
			end
		)

		T.it(
			"retire une vie à un client muet, qui ne peut pas repousser la limite en changeant de personnage",
			function()
				local world = newWorld("Connected")
				world.wait(world.timeout - 1)
				T.expectEqual(world.losses, 0)
				T.expectEqual(world.situation(world.player).loading, true)
				world.announce("autre chose")
				world.announce(nil)
				world.wait(1.2)
				T.expectEqual(world.losses, 1)
				world.wait(1.5 + world.timeout)
				T.expectEqual(world.losses, 2)
			end
		)

		T.it(
			"fait entrer un joueur une fois son client prêt et le jeu chargé, dans les deux ordres, pas avant",
			function()
				for _, silent in { false, true } do
					local world = newWorld(if silent then "Connected" else "Loading", silent)
					world.wait(60)
					world.restart()
					T.expectEqual(world.joined, 0)
					T.expectEqual(world.player.Character, nil)
					if silent then
						world.announce(nil)
					else
						world.connect()
					end
					T.expectEqual(world.joined, 1)
					local character = world.player.Character
					T.expect(character ~= nil)
					world.wait(world.timeout - 1)
					world.announce(nil)
					T.expectEqual(world.joined, 1)
					T.expectEqual(
						world.player.Character,
						character,
						"une annonce répétée ne fait pas réapparaître"
					)
					T.expectEqual(world.losses, 0)
				end
			end
		)
	end)

	T.describe("Apparition : du menu à la partie, et retour (issue #161)", function()
		T.it("quitter retire le corps et le combattant ; rejouer en donne un autre", function()
			local world = newWorld("Connected")
			local first = world.player.Character
			T.expectEqual(world.player.Attendance, "Playing")
			world.ask("leave")
			T.expectEqual(world.player.Attendance, "Menu")
			T.expectEqual(world.player.Character, nil)
			T.expectEqual(world.left, 1)
			world.ask("leave")
			T.expectEqual(world.left, 1, "déjà au menu")
			world.wait(40)
			T.expectEqual(world.losses, 0, "au menu, rien à perdre")
			world.ask("play", "Training")
			T.expectEqual(world.joined, 2)
			T.expect(world.player.Character ~= nil and world.player.Character ~= first)
		end)

		T.it("ignore une demande insensée", function()
			local world = newWorld("Connected")
			world.ask("leave")
			for _, request in { { "play" }, { "play", "Danse" }, { "play", 3 }, { "vole", "Combat" }, {} } do
				world.ask(request[1], request[2])
				T.expectEqual(world.player.Attendance, "Menu")
			end
		end)

		T.it("quitter pendant que son corps se charge ne laisse personne sur le stage", function()
			for _, returns in { false, true } do
				local world = newWorld("Connected")
				world.ask("leave")
				world.whileLoading = function()
					world.whileLoading = nil
					world.ask("leave")
					if returns then
						world.ask("play", "Combat")
					end
				end
				world.ask("play", "Combat")
				local character = world.player.Character
				T.expectEqual(character ~= nil, returns, "revenu entre-temps : un corps, un seul")
				T.expectEqual(world.player.Attendance, if returns then "Playing" else "Menu")
				if character then
					T.expectEqual(character.attributes.CombatantId, "Player1", "prêt à jouer")
				end
			end
		end)

		T.it("mourir puis quitter : le retour prévu n'a pas lieu", function()
			local world = newWorld("Connected")
			world.announce(world.player.Character)
			world.receive(OUT_X, 0)
			world.wait(0.1)
			T.expectEqual(world.losses, 1)
			world.ask("leave")
			world.wait(3)
			T.expectEqual(world.player.Character, nil)
			T.expectEqual(world.losses, 1)
		end)
	end)

	T.describe("Réapparition : le serveur, le socle et la protection (issues #124 et #93)", function()
		local stage = Loader.new():require("src/shared/Stages").Main
		local Rebirth = Loader.new():require("src/shared/RebirthConfig")
		local STAY = Rebirth.MAX_TICKS / 60
		local OVER = STAY + Rebirth.NETWORK_MARGIN + Rebirth.EVICTION_GRACE

		-- Cette méthode permet de faire perdre une vie au joueur, puis d'attendre qu'il soit revenu sur son socle.
		local function reborn()
			local world = newWorld("Connected")
			world.announce(world.player.Character)
			T.expectEqual(world.protectedUntil, nil, "première apparition : comme avant, sans protection")
			T.expectEqual(world.player.Character:GetAttribute("Rebirth"), nil)
			world.receive(0, stage.blastZone.bottom - 1)
			world.wait(1)
			return world, world.player.Character, world.player.Character.children.HumanoidRootPart
		end

		T.it("le pose en haut des limites, tourné comme à sa sortie, protégé dès l'apparition", function()
			local world, character, root = reborn()
			T.expectNear(root.Position.Y - 3, stage.blastZone.top, 1e-3)
			T.expectNear(root.Position.X, stage.rebirthPoint.x, 1e-3)
			T.expectEqual(character:GetAttribute("SpawnPoint").Z, -1)
			T.expectEqual(character:GetAttribute("Rebirth"), Rebirth.WAITING)
			T.expect(world.protectedUntil > world.now)
			world.announce(character)
			T.expectEqual(character:GetAttribute("Rebirth"), 5000 + world.now, "heure du départ, au serveur")
			world.wait(0.5)
			T.expectEqual(world.losses, 1, "le bord des limites ne coûte pas de vie sur le socle")
		end)

		T.it("un client lent garde tout son socle, puis 2 s depuis son départ", function()
			local world, character = reborn()
			world.wait(3.7)
			world.announce(character)
			T.expectNear(world.protectedUntil, world.now + OVER, 1e-6)
			world.receive(0, stage.rebirthPoint.y + 3)
			world.wait(4)
			world.announce(character, Rebirth.LEFT)
			T.expectNear(world.protectedUntil, world.now + 2, 1e-6)
			T.expectEqual(character:GetAttribute("Rebirth"), nil)
			local till = world.protectedUntil
			world.wait(1)
			world.announce(character, Rebirth.LEFT)
			world.announce(character)
			T.expectEqual(world.protectedUntil, till, "répéter l'annonce ne prolonge rien")
		end)

		T.it("un client modifié ne reste pas protégé : temps, écart ou coup lancé", function()
			for _, case in { "temps", "écart", "coup" } do
				local world, character = reborn()
				world.announce(character)
				local driven = world.now
				world.receive(0, stage.rebirthPoint.y + 3)
				world.wait(2)
				T.expect(character:GetAttribute("Rebirth") ~= nil, case)
				if case == "écart" then
					world.receive(20, 10)
				elseif case == "coup" then
					world.actedAt = world.now
				end
				world.wait(if case == "temps" then OVER else 0.2)
				T.expectEqual(character:GetAttribute("Rebirth"), nil, case)
				T.expect(world.protectedUntil <= driven + OVER + 0.2 + 2, case)
				T.expect(case == "temps" or world.protectedUntil <= driven + 2 + 0.3 + 2, case .. " : 2 s depuis là")
			end
		end)

		T.it("parti de son socle, ses sorties comptent de nouveau", function()
			local world, character = reborn()
			world.announce(character)
			world.receive(0, stage.blastZone.bottom - 1)
			world.wait(0.1)
			T.expectEqual(world.losses, 2)
		end)

		T.it("un client muet n'est plus protégé après le plafond et perd sa vie à la limite de temps", function()
			local world = reborn()
			T.expect(world.protectedUntil <= world.now + Rebirth.DRIVE_GRACE)
			world.wait(world.timeout + 0.2)
			T.expectEqual(world.losses, 2)
		end)

		T.it("une nouvelle partie reprend sur les points d'apparition, sans protection restante", function()
			local world, character = reborn()
			world.announce(character)
			world.protectedUntil = nil
			world.restart()
			local root = world.player.Character.children.HumanoidRootPart
			T.expectEqual(root.Position.Y, 3)
			T.expectEqual(world.player.Character:GetAttribute("Rebirth"), nil)
			T.expectEqual(world.protectedUntil, nil)
		end)

		T.it(
			"une partie relancée avant son retour, ou pendant son chargement, le fait commencer comme les autres",
			function()
				for _, loading in { false, true } do
					local world = newWorld("Connected")
					world.announce(world.player.Character)
					world.receive(0, stage.blastZone.bottom - 1)
					world.wait(0.1)
					if loading then
						world.whileLoading = function()
							world.whileLoading = nil
							world.restart()
						end
					else
						world.restart()
					end
					world.wait(2)
					local character = world.player.Character
					T.expectEqual(character.children.HumanoidRootPart.Position.Y, 3, "sur son point d'apparition")
					T.expectEqual(character:GetAttribute("Rebirth"), nil)
					T.expectEqual(world.protectedUntil, nil)
					-- Rendu au jeu : une sortie lui coûte une vie
					world.announce(character)
					world.receive(0, stage.blastZone.bottom - 1)
					world.wait(0.1)
					T.expectEqual(world.losses, 2)
				end
			end
		)

		T.it("oublié, il ne garde ni socle ni protection sur un modèle qui sert encore (mannequin)", function()
			local world, model = reborn()
			local service = world.loader:require("src/server/RebirthService")
			local removed = false
			model.children.SpawnShield = {
				Destroy = function()
					removed = true
				end,
			}
			service.begin("Dummy", model, stage)
			service.forget("Dummy")
			T.expectEqual(removed, true)
			T.expectEqual(model:GetAttribute("Rebirth"), nil)
			local returned = 0
			service.later("Dummy", function()
				returned += 1
			end)
			service.forget("Dummy")
			service.later("Dummy", function()
				returned += 10
			end)
			world.wait(2)
			T.expectEqual(returned, 10, "seul le retour de la dernière vie a lieu")
		end)

		T.it(
			"un appareil figé en haut n'y perd pas de vie : prévenu, il garde sa protection le temps d'obéir",
			function()
				local world, character, root = reborn()
				world.announce(character)
				-- Figé au bord des limites, un arrondi au-dessus
				world.receive(0, stage.blastZone.top + 3.01)
				world.wait(STAY + Rebirth.NETWORK_MARGIN - 0.2)
				T.expectEqual(world.told, nil)
				world.wait(0.4)
				T.expectEqual(world.told[1], character)
				T.expectEqual(world.told[2], Rebirth.LEFT)
				T.expect(world.protectedUntil > world.now)
				world.told = nil
				world.wait(Rebirth.EVICTION_GRACE)
				T.expectEqual(world.told, nil, "prévenu une seule fois")
				T.expectEqual(character:GetAttribute("Rebirth"), nil)
				world.wait(20)
				T.expectEqual(world.losses, 1, "encore vu sur le trajet")
				T.expect(world.protectedUntil < world.now, "mais plus protégé")
				world.receive(0, stage.blastZone.top + 9)
				world.wait(0.1)
				T.expectEqual(world.losses, 2, "hors du trajet, les limites comptent")
				T.expect(root ~= nil)
			end
		)

		T.it("frappé ou saisi sans protection, il perd son socle ; pas tant que son client ne pilote rien", function()
			local world, character = reborn()
			local id = character:GetAttribute("CombatantId")
			world.wait(Rebirth.DRIVE_GRACE + 1)
			world.strike(id)
			T.expectEqual(character:GetAttribute("Rebirth"), Rebirth.WAITING)
			world.announce(character)
			local till = world.protectedUntil
			world.strike(id)
			T.expectEqual(character:GetAttribute("Rebirth"), nil)
			T.expectEqual(world.protectedUntil, till, "sans rien y gagner")
		end)

		T.it("changer de personnage sur son socle le fait quitter : 2 s de protection au plus", function()
			local world, character = reborn()
			world.announce(character)
			T.expectEqual(world.situation(world.player).grounded, false, "le bouton attend le sol")
			world.respawn(world.player)
			T.expect(world.player.Character ~= character)
			T.expectEqual(world.player.Character.children.HumanoidRootPart.Position.Y, 3)
			T.expectNear(world.protectedUntil, world.now + 2, 1e-6)
		end)
	end)
end
