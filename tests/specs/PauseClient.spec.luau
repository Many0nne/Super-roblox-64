-- Vérifie la pause de l'attaquant chez son client (Client.CombatController entier, issue #105) : il se fige sans attendre, puis suit
-- les durées que donne le serveur, sans écourter une autre pause ni prendre la réponse d'un coup pour celle d'un autre.
return function(T, Loader)
	local NEUTRAL = { moveX = 0, run = false, jump = false, down = false, attack = false }

	-- Cette méthode permet de monter le client d'un attaquant (Novice) face à une cible, lorsqu'un test joue le serveur.
	local function client(y: number)
		local receive, hook
		local sent = {}
		local remote = {
			FireServer = function(_, ...)
				table.insert(sent, { ... })
			end,
			OnClientEvent = {
				Connect = function(_, callback)
					receive = callback
				end,
			},
		}
		local folder = {
			GetAttribute = function()
				return "Playing"
			end,
		}
		local root = {
			Position = Vector3.new(500, 0, 0),
			IsA = function()
				return true
			end,
		}
		-- Regard de la cible, et ce que le serveur annonce d'elle au sol
		local facing, down = 1, nil
		local target = {
			Name = "Cible",
			GetPivot = function()
				return { LookVector = { X = facing } }
			end,
			FindFirstChild = function(_, name: string)
				return if name == "HumanoidRootPart" then root else nil
			end,
		}
		local own = {
			GetAttribute = function() end,
		}
		local loader = Loader.new({
			CollectionService = {
				GetTagged = function()
					return { own, target }
				end,
			},
			RunService = {
				IsStudio = function()
					return false
				end,
			},
			Workspace = {},
		}, {
			script = { Parent = { MovementController = "src/client/MovementController" } },
			os = {
				clock = function()
					return 100
				end,
			},
		})
		local storage = loader.game:GetService("ReplicatedStorage")
		local shared = storage.Shared
		storage.WaitForChild = function(_, name: string)
			return if name == "Shared" then shared else remote
		end
		storage.FindFirstChild = function()
			return folder
		end
		loader.services.ReplicatedStorage = storage
		loader.cache["src/client/MovementController.luau"] = {
			setLedgeBlocker = function() end,
			onFighterTick = function(callback)
				hook = callback
			end,
		}
		local rootHeight = loader:require("src/shared/MovementConfig").ROOT_HEIGHT_ATTRIBUTE
		local downAttribute = loader:require("src/shared/DownConfig").ATTRIBUTE
		target.GetAttribute = function(_, name: string)
			return if name == rootHeight then 0 elseif name == downAttribute then down else nil
		end
		local Fighter = loader:require("src/shared/Combat/Fighter")
		local novice = loader:require("src/shared/Characters").Novice
		local stage = loader:require("src/shared/Stages").Main
		loader:require("src/client/CombatController").start(stage)

		local self = { state = Fighter.newState(0, y, 1, novice, stage), kit = novice.moves }
		-- Cette méthode permet de faire passer un tick, avec un appui sur attaque et d'autres touches s'ils sont demandés.
		function self.step(attack: boolean?, keys: { [string]: any }?)
			local input = table.clone(NEUTRAL)
			input.attackPressed = attack == true
			for key, value in keys or {} do
				input[key] = value
			end
			local previous = self.state
			local current = Fighter.step(previous, input, novice, stage)
			self.state = hook(previous, current, own) or current
		end
		-- Cette méthode permet de lui faire tenir une cible.
		function self.hold()
			self.state = Fighter.confirmHold(Fighter.beginHold(self.state, target), 120)
		end
		-- Cette méthode permet de passer des ticks jusqu'à ce que le coup en cours soit au tick `at`.
		function self.reach(at: number)
			while self.state.moveTick < at do
				self.step()
			end
		end
		-- Cette méthode permet de compter les ticks de pause qui restent.
		function self.rest(): number
			local ticks = 0
			while self.state.hitlag > 0 do
				self.step()
				ticks += 1
			end
			return ticks
		end
		-- Cette méthode permet de mettre la cible à portée de l'attaquant, ou de l'en éloigner.
		function self.place(near: boolean, at: number?)
			root.Position = Vector3.new(if near then at or 2.5 else 500, self.state.body.y, 0)
		end
		-- Cette méthode permet de montrer la cible à terre (`value` : annonce du serveur), tournée vers `side`.
		function self.lay(value: string?, side: number)
			down, facing = value, side
		end
		-- Cette méthode permet de donner les coups portés annoncés, dans l'ordre.
		function self.hits()
			local list = {}
			for _, message in sent do
				if message[1] == "hit" then
					table.insert(list, message)
				end
			end
			return list
		end
		-- Cette méthode permet de recevoir un message du serveur.
		function self.receive(...)
			receive(...)
		end
		-- Cette méthode permet de répondre à un coup porté : il fige `ticks` ticks.
		function self.answer(hit, ticks: number)
			receive("pause", hit[4], ticks)
		end
		return self
	end

	-- Cette méthode permet de porter un Direct sur la cible.
	local function jab(c)
		c.place(true)
		c.step(true)
		while c.state.hitlag == 0 do
			c.step()
		end
	end

	T.describe("Boîte touchée : client qui vise", function()
		T.it("vise la posture annoncée par le serveur, selon le regard affiché", function()
			-- Coup, distance des pieds, annonce, regard de la cible, touche
			local cases = {
				{ "up", 2.5, nil, 1, true },
				{ "up", 2.5, "1:Tumble:1", 1, true },
				{ "up", 2.5, "1:Crash:1", 1, false },
				{ "up", 2.5, "1:Crash:0", -1, false },
				{ "down", 12.5, nil, -1, false },
				{ "down", 12.5, "1:Crash:1", -1, true },
				{ "down", 12.5, "1:Crash:1", 1, false },
				{ "down", 12.5, "1:Crash:0", 1, true },
				{ "down", 12.5, "1:Crash:0", -1, false },
			}
			for index, case in cases do
				local c = client(0)
				c.lay(case[3], case[4])
				c.place(true, case[2])
				c.step(true, { [case[1]] = true })
				for _ = 1, 30 do
					c.step()
				end
				T.expectEqual(#c.hits() > 0, case[5], "cas " .. index)
			end
		end)
	end)

	T.describe("Pause à l'impact : client", function()
		T.it("fige le teneur au petit coup du maintien, pas à une projection", function()
			for keys, ticks in { [{ attackPressed = true }] = 5, [{ moveX = 1 }] = 0 } do
				local c = client(0)
				c.hold()
				local most = 0
				for tick = 1, 14 do
					-- La première image ne sert qu'à tirer la cible
					c.step(false, if tick == 2 then keys else nil)
					most = math.max(most, c.state.hitlag)
				end
				T.expectEqual(most, ticks)
			end
		end)

		T.it("se fige d'après un coup frais, puis suit la durée du serveur", function()
			local c = client(0)
			jab(c)
			T.expectEqual(c.state.hitlag, 5)
			c.step()
			c.step()
			c.answer(c.hits()[1], 4)
			T.expectEqual(c.rest(), 2, "4 ticks en tout")
		end)

		T.it("n'écourte pas la pause d'un croisement pendant laquelle un coup touche", function()
			local c = client(60)
			c.step(true)
			c.reach(c.kit.AirNeutral.startup + 1)
			T.expectEqual(c.state.moveId, "AirNeutral")
			-- Une fusée croise l'attaque : 10 ticks de pause. La cible arrive au tick suivant
			c.receive("rebound", nil, 10, 0, 0, "AirNeutral")
			c.step()
			T.expectEqual(c.state.hitlag, 10)
			c.place(true)
			c.step()
			T.expectEqual(#c.hits(), 1)
			T.expectEqual(c.state.hitlag, 9)
			c.answer(c.hits()[1], 6)
			T.expectEqual(c.rest(), 9, "celle du croisement va à son terme")
		end)

		T.it("n'écourte pas la pause d'un croisement arrivée après le coup", function()
			local c = client(60)
			c.step(true)
			c.reach(c.kit.AirNeutral.startup)
			c.place(true)
			c.step()
			T.expectEqual(c.state.hitlag, 9)
			c.step()
			c.receive("rebound", nil, 6, 0, 0, "AirNeutral")
			c.step()
			T.expectEqual(c.state.hitlag, 7)
			c.answer(c.hits()[1], 6)
			T.expectEqual(c.rest(), 6)
		end)

		T.it("n'applique pas la réponse en retard d'un coup au suivant, même cible et même zone", function()
			local c = client(0)
			jab(c)
			c.rest()
			while c.state.moveId do
				c.step()
			end
			jab(c)
			T.expectEqual(#c.hits(), 2)
			c.answer(c.hits()[1], 3)
			c.step()
			T.expectEqual(c.state.hitlag, 4, "la réponse du premier Direct est ignorée")
			c.answer(c.hits()[2], 4)
			T.expectEqual(c.rest(), 3, "celle du second s'applique")
		end)
	end)
end
