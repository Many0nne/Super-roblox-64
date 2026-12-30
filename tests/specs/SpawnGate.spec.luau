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
		function player.GetPropertyChangedSignal()
			return presenceChanged
		end
		function player.LoadCharacterWithHumanoidDescriptionAsync()
			local character, root, humanoid = newInstance("Model"), newInstance("Part"), newInstance("Humanoid")
			root.Size, root.AssemblyMass = Vector3.new(2, 2, 1), 10
			-- Là où Roblox charge un personnage : au-dessus des limites
			root.Position = Vector3.new(0, 106.2, 0)
			function root.SetNetworkOwner(_, owner)
				root.owner = owner
			end
			humanoid.HipHeight, humanoid.RigType = 2, "R15"
			character.children = { HumanoidRootPart = root, Humanoid = humanoid }
			function character.PivotTo(_, cframe)
				root.Position = cframe.Position
			end
			player.Character = character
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
			Workspace = { Gravity = 196.2 },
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
					MatchService = "src/server/MatchService",
				},
			},
		})
		local nothing = function() end
		local Characters = loader:require("src/shared/Characters")
		loader.cache["src/server/CharacterService.luau"] = {
			start = function(source)
				world.situation = source.situation
			end,
			take = function()
				return Characters.Novice
			end,
			forget = nothing,
		}
		loader.cache["src/server/CombatService.luau"] = {
			register = function()
				world.joined += 1
			end,
			startLife = nothing,
			setCharacter = nothing,
			shield = nothing,
			isEngaged = nothing,
			occupation = nothing,
		}
		loader.cache["src/server/EffectsService.luau"] = { knockOut = nothing }
		loader.cache["src/server/MatchService.luau"] = {
			join = nothing,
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
		function world.announce(model)
			remotes[1].OnServerEvent.fire(player, model)
		end
		-- Cette méthode permet de recevoir une position du client : le moteur l'ignore si la racine n'est pas à lui.
		function world.receive(x, y)
			local root = player.Character.children.HumanoidRootPart
			if root.owner == player and not root.Anchored then
				root.Position = Vector3.new(x, y, 0)
			end
		end
		function world.connect()
			player.Presence = Presences.Connected
			presenceChanged.fire()
		end
		function world.restart()
			restart()
		end
		if not silent then
			world.announce(nil)
		end
		world.player = player
		world.timeout = loader:require("src/shared/GameConfig").DRIVE_TIMEOUT
		return world
	end

	T.describe("Apparition : le serveur face à un client lent", function()
		local OUT_X = Loader.new():require("src/shared/Stages").Main.blastZone.left - 1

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

		T.it("partie relancée juste après une vie perdue : un seul chargement, et le client prend la main", function()
			local world = newWorld("Connected")
			world.announce(world.player.Character)
			world.receive(OUT_X, 0)
			world.wait(0.3)
			T.expectEqual(world.losses, 1)
			world.restart()
			local character = world.player.Character
			world.announce(character)
			local root = character.children.HumanoidRootPart
			T.expectEqual(root.Anchored, false, "libéré dès l'annonce")
			world.wait(3)
			T.expectEqual(world.player.Character, character, "pas rechargé")
			T.expectEqual(root.Anchored, false)
			-- Et la vie suivante se perd comme les autres
			world.receive(OUT_X, 0)
			world.wait(1.5)
			T.expectEqual(world.losses, 2)
			T.expect(world.player.Character ~= character, "réapparu")
		end)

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
end
