-- Vérifie le socle de réapparition côté client (issue #124) : l'ordre du serveur de le quitter, l'annonce du départ, le moment montré à
-- un joueur qui arrive en cours de route, et ce que le combat dit au serveur d'un combattant frappé ou saisi.
return function(T, Loader)
	-- Cette méthode permet de monter un client avec son combattant sur un socle, et un autre combattant distant (`other`).
	local function newClient()
		local client = { now = 50, server = 9000, sent = {} }
		local render, received
		local signal = { Connect = function() end }
		-- Cette méthode permet de créer un modèle simulé : attributs et racine.
		local function newModel(attributes: { [string]: any })
			local root = {
				IsA = function()
					return true
				end,
				Position = Vector3.zero,
			}
			local model = { attributes = attributes, root = root }
			function model.GetAttribute(_, name)
				return attributes[name]
			end
			function model.SetAttribute(_, name, value)
				attributes[name] = value
			end
			function model.FindFirstChild(_, name)
				return if name == "HumanoidRootPart" then root else nil
			end
			return model
		end
		local own = newModel({ SpawnPoint = Vector3.new(0, 96, 1), RootHeight = 3, Rebirth = "waiting" })
		local remote = {
			OnClientEvent = {
				Connect = function(_, callback)
					received = callback
				end,
			},
			FireServer = function(_, ...)
				table.insert(client.sent, { ... })
			end,
		}
		local loader = Loader.new({
			CollectionService = {
				HasTag = function()
					return true
				end,
			},
			Players = { LocalPlayer = { Character = own } },
			RunService = {
				BindToRenderStep = function(_, _, _, callback)
					render = callback
				end,
				IsStudio = function()
					return false
				end,
			},
			UserInputService = { InputBegan = signal },
			Workspace = {
				GetServerTimeNow = function()
					return client.server
				end,
				GetAttribute = function() end,
			},
		}, {
			os = {
				clock = function()
					return client.now
				end,
			},
			task = {
				spawn = function(callback)
					callback()
				end,
			},
			script = {},
		})
		local storage = loader.game:GetService("ReplicatedStorage")
		local find = storage.WaitForChild
		storage.WaitForChild = function(self, name)
			return if name == "FighterDriven" then remote else find(self, name)
		end
		loader.services.ReplicatedStorage = storage
		loader.globals.script.Parent = loader.game:GetService("StarterPlayer").StarterPlayerScripts.Client
		loader.cache["src/client/InputReader.luau"] = {
			start = function() end,
			clear = function() end,
			read = function()
				return { moveX = 0, run = false, jump = false, down = false }
			end,
		}
		local controller = loader:require("src/client/MovementController")
		client.display = loader:require("src/client/RebirthDisplay")
		controller.start(loader:require("src/shared/Stages").Main)
		client.controller, client.own, client.newModel = controller, own, newModel
		-- Cette méthode permet de faire passer des ticks, un par image.
		function client.run(ticks: number)
			for _ = 1, ticks do
				client.now += 1 / 60
				client.server += 1 / 60
				render(1 / 60 + 1e-6)
			end
		end
		function client.receive(...)
			received(...)
		end
		return client
	end

	T.describe("Socle de réapparition : client", function()
		T.it("le quitte quand le serveur le lui dit, même encore couché, et l'annonce une fois", function()
			local client = newClient()
			client.run(40)
			client.receive(client.newModel({}), "left")
			client.run(1)
			T.expect((client.controller.getState()).rebirthTick ~= nil, "un autre modèle ne compte pas")
			local before = #client.sent
			client.receive(client.own, "left")
			client.run(3)
			local state = client.controller.getState()
			T.expectEqual(state.rebirthTick, nil)
			T.expect(state.body.vy < 0, "il tombe")
			T.expectEqual(#client.sent, before + 1)
			T.expectEqual(client.sent[#client.sent][1], client.own)
			T.expectEqual(client.sent[#client.sent][2], "left")
		end)

		T.it(
			"montre un autre combattant depuis l'heure publiée s'il arrive, depuis l'annonce s'il l'a vu partir",
			function()
				local client = newClient()
				local standing = client.newModel({ Rebirth = client.server - 3 })
				T.expectNear(client.display.tickOf(standing), 180, 1e-6)
				client.run(30)
				T.expectNear(client.display.tickOf(standing), 210, 1e-6)
				local other = client.newModel({ Rebirth = "waiting" })
				T.expectEqual(client.display.tickOf(other), 0)
				-- L'annonce met 0,2 s à venir, comme le corps affiché
				other.attributes.Rebirth = client.server - 0.2
				T.expectNear(client.display.tickOf(other), 0, 1e-6)
				client.run(6)
				T.expectNear(client.display.tickOf(other), 6, 1e-6)
				other.attributes.Rebirth = nil
				T.expectEqual(client.display.tickOf(other), nil)
			end
		)
	end)

	T.describe("Socle de réapparition : coup ou prise appliqué", function()
		T.it("le serveur de combat nomme la cible d'un coup et d'une saisie, pas celle d'un coup bloqué", function()
			local newServer = Loader.new():require("tests/lib/CombatServer")(Loader)
			for _, case in { "coup", "saisie", "bloqué" } do
				local server = newServer()
				local struck = {}
				server.service.onStruck(function(id)
					table.insert(struck, id)
				end)
				local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", 2)
				local slot = if case == "saisie" then "Grab" else "GroundNeutral"
				if case == "bloqué" then
					b.send("shield", "up")
				end
				a.send("start", slot, 1)
				server.wait(server.Characters.Novice.moves[slot].startup + 1)
				a.send(if case == "saisie" then "grab" else "hit", b.model, 1)
				T.expectEqual(table.concat(struck, ","), if case == "bloqué" then "" else "B", case)
			end
		end)
	end)
end
