-- Vérifie le panneau des bots à l'écran (Client.BotPanel, issue #145) avec une interface simulée : il se ferme pour de bon quand le
-- joueur n'est plus seul, et ne rend la manette au combat qu'à ce moment-là.
return function(T, Loader)
	-- Cette méthode permet de créer un signal simulé : `fire` appelle ceux qui l'écoutent.
	local function newSignal()
		local signal = { callbacks = {} }
		function signal.Connect(_, callback)
			table.insert(signal.callbacks, callback)
		end
		function signal.fire(...)
			for _, callback in signal.callbacks do
				callback(...)
			end
		end
		return signal
	end

	-- Cette méthode permet de créer une énumération simulée : chaque valeur est la même à chaque lecture.
	local function newEnum()
		local known = {}
		return setmetatable({}, {
			__index = function(_, group)
				known[group] = known[group]
					or setmetatable({}, {
						__index = function(self, name)
							rawset(self, name, { Name = name })
							return self[name]
						end,
					})
				return known[group]
			end,
		})
	end

	-- Cette méthode permet de monter le panneau avec un serveur qui publie ce que veut le test.
	local function newWorld()
		local world = { blocked = false, tree = {}, buttons = {}, shown = {}, sent = {} }
		local SIGNALS = { "Activated", "MouseEnter", "MouseLeave", "Pressed", "Released", "ChildAdded", "ChildRemoved" }
		-- Cette méthode permet de créer une instance simulée : propriétés libres, attributs, enfants, signaux.
		local function newInstance(class: string)
			local instance = {
				attributes = {},
				AbsoluteSize = { X = 1600, Y = 700 },
				AbsolutePosition = { X = 0, Y = 0 },
				changed = {},
			}
			for _, name in SIGNALS do
				instance[name] = newSignal()
			end
			instance.AttributeChanged = newSignal()
			instance.attributeSignals = {}
			function instance.GetAttributeChangedSignal(_, name)
				instance.attributeSignals[name] = instance.attributeSignals[name] or newSignal()
				return instance.attributeSignals[name]
			end
			function instance.ClearAllChildren()
				for _, child in instance:GetChildren() do
					child.Parent = nil
				end
			end
			function instance.IsA(_, name)
				return name == class
			end
			function instance.GetAttribute(_, name)
				return instance.attributes[name]
			end
			function instance.SetAttribute(_, name, value)
				instance.attributes[name] = value
				instance.AttributeChanged.fire(name)
			end
			function instance.GetPropertyChangedSignal(_, name)
				instance.changed[name] = instance.changed[name] or newSignal()
				return instance.changed[name]
			end
			function instance.GetChildren()
				local children = {}
				for _, other in world.tree do
					if other.Parent == instance then
						table.insert(children, other)
					end
				end
				return children
			end
			function instance.FindFirstChild()
				return nil
			end
			function instance.WaitForChild(_, name)
				return world[name]
			end
			function instance.Destroy()
				instance.Parent = nil
			end
			function instance.FireServer(_, action, value)
				table.insert(world.sent, { action, value })
			end
			table.insert(world.tree, instance)
			return instance
		end
		local Enum = newEnum()
		world.PlayerGui, world.TrainingBots = newInstance("PlayerGui"), newInstance("Folder")
		world.TrainingBotRequest = newInstance("RemoteEvent")
		world.input = newInstance("UserInputService")
		world.input.InputBegan = newSignal()
		world.input.PreferredInput = Enum.PreferredInput.KeyboardAndMouse
		world.input.GetFocusedTextBox = function() end
		world.input.GetStringForKeyCode = function()
			return "R"
		end
		-- Cette méthode permet de créer une valeur simulée (taille, place, couleur) dont le test ne lit rien.
		local function newValue()
			local value = { Lerp = newInstance }
			-- Cette méthode permet de calculer avec une valeur simulée : le résultat ne se lit pas.
			local function same()
				return value
			end
			return setmetatable(value, { __add = same, __sub = same })
		end
		local value = { new = newValue, fromOffset = newValue, fromScale = newValue, fromRGB = newValue }
		world.player = newInstance("Player")
		-- Cette méthode permet de changer ce que le serveur publie sur le joueur.
		function world.publish(name, value)
			world.player.attributes[name] = value
			world.player.attributeSignals[name].fire()
		end
		local loader = Loader.new({ Players = { LocalPlayer = world.player }, UserInputService = world.input }, {
			Instance = { new = newInstance },
			Enum = Enum,
			UDim2 = value,
			UDim = value,
			Color3 = value,
			Vector2 = value,
			utf8 = utf8,
			task = { delay = function() end },
			typeof = typeof,
			script = {
				Parent = {
					InputReader = "src/client/InputReader",
					InterfaceShapes = "src/client/InterfaceShapes",
					SelectButton = "src/client/SelectButton",
					Menus = {
						MenuController = "src/client/Menus/MenuController",
						MenuKit = "src/client/Menus/MenuKit",
						TopbarButton = "src/client/Menus/TopbarButton",
					},
				},
			},
		})
		local storage = loader.game:GetService("ReplicatedStorage")
		local wait = storage.WaitForChild
		storage.WaitForChild = function(self, name)
			return world[name] or wait(self, name)
		end
		loader.services.ReplicatedStorage = storage
		loader.cache["src/client/InputReader.luau"] = {
			setBlocked = function(blocked, source)
				T.expectEqual(source, "Bots")
				world.blocked = blocked
			end,
		}
		loader.cache["src/client/Menus/MenuController.luau"] = {
			isOpen = function()
				return world.menu == true
			end,
			onChanged = function(callback)
				world.menuChanged = callback
			end,
			openSelection = function(byPad)
				world.selection = byPad
			end,
		}
		-- Le dessin ne compte pas ici : seuls les boutons, par leur texte
		local shape = { frame = {} }
		loader.cache["src/client/InterfaceShapes.luau"] = {
			holder = function(parent)
				local frame = newInstance("Frame")
				frame.Parent = parent
				return frame
			end,
			band = function()
				return shape
			end,
		}
		loader.cache["src/client/Menus/MenuKit.luau"] = {
			WHITE = newValue(),
			band = function(parent, _, text)
				world.shown[text] = parent
				return {
					frame = {},
					outline = { frame = {} },
					label = { Position = newValue() },
					paint = function() end,
				}
			end,
			text = function() end,
			arrow = function() end,
			hints = function() end,
			shade = function(color)
				return color
			end,
			hit = function(_, item, _, callback)
				world.buttons[item.id] = callback
			end,
		}
		loader.cache["src/client/Menus/TopbarButton.luau"] = {
			create = function(_, _, _, _, callback)
				world.clickBots = callback
				return { gui = newInstance("ScreenGui") }
			end,
			update = function(_, content)
				world.bar = content
			end,
		}
		loader.cache["src/client/SelectButton.luau"] = {
			onHold = function(callback)
				world.holdSelect = callback
			end,
		}
		world.player.attributes.BotsAllowed = true
		world.player.attributes.Attendance = "Playing"
		loader:require("src/client/BotPanel").start()
		-- Cette méthode permet de retrouver un élément de l'interface par son nom.
		function world.find(name: string)
			for _, instance in world.tree do
				if instance.Name == name and instance.Parent then
					return instance
				end
			end
			return nil
		end
		-- Cette méthode permet de savoir si le panneau se voit.
		function world.isShown(): boolean
			return world.find("Panel") ~= nil
		end
		return world
	end

	T.describe("Panneau des bots", function()
		T.it("fermé par l'arrivée d'un joueur, il ne se rouvre pas de lui-même et rend la manette", function()
			local world = newWorld()
			world.holdSelect()
			T.expectEqual(world.isShown(), true)
			T.expectEqual(world.blocked, true, "la manette pilote le panneau")
			world.publish("BotsAllowed", false)
			T.expectEqual(world.isShown(), false)
			T.expectEqual(world.bar.shown, false, "ni panneau, ni bouton")
			T.expectEqual(world.blocked, false)
			world.publish("BotsAllowed", true)
			T.expectEqual(world.isShown(), false, "seul de nouveau : il reste fermé")
			T.expectEqual(world.blocked, false)
			world.holdSelect()
			T.expectEqual(world.isShown(), true, "et s'ouvre au premier appui")
		end)

		T.it("ne dit le départ des bots qu'à celui qui en avait, pas à celui qui arrive", function()
			for _, had in { true, false } do
				local world = newWorld()
				world.TrainingBots:SetAttribute("Count", if had then 1 else 0)
				world.publish("BotsAllowed", false)
				world.TrainingBots:SetAttribute("Count", 0)
				world.TrainingBots:SetAttribute("Evicted", 1)
				T.expectEqual(world.shown["UN AUTRE JOUEUR ARRIVE : LES BOTS S'EN VONT"] ~= nil, had)
			end
		end)

		T.it("ne dit rien à celui qui avait retiré ses bots, ou quitté la partie", function()
			for _, case in { "retirés", "parti" } do
				local world = newWorld()
				world.TrainingBots:SetAttribute("Count", 1)
				if case == "retirés" then
					world.TrainingBots:SetAttribute("Count", 0)
				else
					world.publish("Attendance", "Menu")
				end
				world.publish("BotsAllowed", false)
				world.TrainingBots:SetAttribute("Evicted", 1)
				T.expectEqual(world.shown["UN AUTRE JOUEUR ARRIVE : LES BOTS S'EN VONT"], nil, case)
			end
		end)

		T.it("ne s'ouvre ni au menu, ni sans y avoir droit, ni derrière un écran", function()
			for _, case in { "Attendance", "BotsAllowed", "écran" } do
				local world = newWorld()
				if case == "écran" then
					world.menu = true
					world.menuChanged()
				else
					world.publish(case, if case == "Attendance" then "Menu" else false)
				end
				world.holdSelect()
				world.clickBots()
				T.expectEqual(world.isShown(), false, case)
				T.expectEqual(world.bar.shown, false, case)
			end
		end)

		T.it("envoie l'action et les dégâts, et mène à la sélection pour le reste", function()
			local world = newWorld()
			world.TrainingBots:SetAttribute("Count", 1)
			world.holdSelect()
			world.buttons["Se bat"]()
			world.buttons["100 %"]()
			T.expectEqual(world.sent[1][2], "Fight")
			T.expectEqual(world.sent[2][2], 100)
			world.buttons["Bots et niveau"]()
			T.expectEqual(#world.sent, 2, "rien au serveur")
			T.expectEqual(world.selection, true, "ouverte à la manette")
		end)
	end)
end
