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
		local world = { blocked = false, tree = {} }
		local SIGNALS = { "Activated", "MouseEnter", "MouseLeave", "Pressed", "Released", "ChildAdded", "ChildRemoved" }
		-- Cette méthode permet de créer une instance simulée : propriétés libres, attributs, enfants, signaux.
		local function newInstance(class: string)
			local instance = { attributes = {}, AbsoluteSize = { X = 1600, Y = 700 }, changed = {} }
			for _, name in SIGNALS do
				instance[name] = newSignal()
			end
			instance.AttributeChanged = newSignal()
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
			function instance.FireServer() end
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
			return { Lerp = newInstance }
		end
		local value = { new = newValue, fromOffset = newValue, fromScale = newValue, fromRGB = newValue }
		local loader = Loader.new(
			{ Players = { LocalPlayer = newInstance("Player") }, UserInputService = world.input },
			{
				Instance = { new = newInstance },
				Enum = Enum,
				UDim2 = value,
				UDim = value,
				Color3 = value,
				Vector2 = value,
				task = { delay = function() end },
				typeof = typeof,
				script = {
					Parent = {
						InputReader = "src/client/InputReader",
						InterfaceKit = "src/client/InterfaceKit",
						SelectButton = "src/client/SelectButton",
					},
				},
			}
		)
		local storage = loader.game:GetService("ReplicatedStorage")
		local wait = storage.WaitForChild
		storage.WaitForChild = function(self, name)
			return world[name] or wait(self, name)
		end
		loader.services.ReplicatedStorage = storage
		loader.cache["src/client/InputReader.luau"] = {
			setBlocked = function(blocked)
				world.blocked = blocked
			end,
		}
		loader.cache["src/client/SelectButton.luau"] = {
			onHold = function(callback)
				world.holdSelect = callback
			end,
		}
		world.TrainingBots:SetAttribute("Available", true)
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
			return world.find("Panel").Visible
		end
		return world
	end

	T.describe("Panneau des bots", function()
		T.it("fermé par l'arrivée d'un joueur, il ne se rouvre pas de lui-même et rend la manette", function()
			local world = newWorld()
			world.holdSelect()
			T.expectEqual(world.isShown(), true)
			T.expectEqual(world.blocked, true, "la manette pilote le panneau")
			world.TrainingBots:SetAttribute("Available", false)
			T.expectEqual(world.isShown(), false)
			T.expectEqual(world.blocked, false)
			world.TrainingBots:SetAttribute("Available", true)
			T.expectEqual(world.isShown(), false, "seul de nouveau : il reste fermé")
			T.expectEqual(world.blocked, false)
			world.holdSelect()
			T.expectEqual(world.isShown(), true, "et s'ouvre au premier appui")
		end)

		T.it("ne dit le départ des bots qu'à celui qui les avait demandés, pas à celui qui arrive", function()
			for _, asked in { true, false } do
				local world = newWorld()
				if asked then
					world.holdSelect()
					world.find("+ Novice").Activated.fire()
				end
				world.TrainingBots:SetAttribute("Available", false)
				world.TrainingBots:SetAttribute("Evicted", 1)
				T.expectEqual(world.find("Notice").Visible, asked)
			end
		end)

		T.it("ne s'ouvre pas en cachette quand il n'y a pas droit", function()
			local world = newWorld()
			world.TrainingBots:SetAttribute("Available", false)
			world.holdSelect()
			world.TrainingBots:SetAttribute("Available", true)
			T.expectEqual(world.isShown(), false)
		end)
	end)
end
