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
		-- Heure du client, et autres annonces du serveur sur la cible
		local now, announced = 100, {}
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
					return now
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
			return if name == rootHeight then 0 elseif name == downAttribute then down else announced[name]
		end
		local Fighter = loader:require("src/shared/Combat/Fighter")
		local novice = loader:require("src/shared/Characters").Novice
		local stage = loader:require("src/shared/Stages").Main
		local controller = loader:require("src/client/CombatController")
		controller.start(stage)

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
		-- Cette méthode permet de faire passer `ticks` ticks (fractions comprises) à l'horloge du client.
		function self.wait(ticks: number)
			now += ticks / 60
		end
		-- Cette méthode permet d'annoncer quelque chose sur la cible, puis de lire sa boîte telle que ce client la voit.
		function self.announce(name: string, value: any)
			announced[name] = value
		end
		function self.seen()
			return controller.seenHurtbox(target)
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
		-- Cette méthode permet de donner tout ce que le client a annoncé, un message par ligne.
		function self.messages(): string
			local lines = {}
			for _, message in sent do
				local words = {}
				for _, word in message do
					table.insert(words, if type(word) == "table" then word.Name else tostring(word))
				end
				table.insert(lines, table.concat(words, " "))
			end
			return table.concat(lines, "\n")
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

	T.describe("Smash : ce qu'annonce son client", function()
		T.it("annonce le départ puis le coup porté, et rien de plus, attaque tenue ou tapée", function()
			for _, case in { { tapX = 1, moveX = 1 }, { tapUp = true }, { tapDown = true } } do
				local told = {}
				for _, held in { false, true } do
					local c = client(0)
					c.place(true)
					local keys = table.clone(case)
					keys.attack = true
					c.step(true, keys)
					for _ = 1, 100 do
						c.step(false, { attack = held })
					end
					table.insert(told, c.messages())
				end
				T.expectEqual(told[2], told[1])
				local actions = {}
				for line in string.gmatch(told[1], "[^\n]+") do
					table.insert(actions, string.match(line, "^%a+"))
				end
				T.expectEqual(table.concat(actions, " "), "start hit")
			end
		end)
	end)

	T.describe("Boîte touchée : client qui vise", function()
		T.it("suit un smash annoncé, à des ticks qui ne sont pas des nombres entiers", function()
			for _, id in { "Chud", "Novice" } do
				for _, slot in { "SmashForward", "SmashUp", "SmashDown" } do
					local c = client(0)
					c.announce("CharacterId", id)
					local rest, moved = c.seen(), false
					c.announce("CombatMove", "1:" .. slot)
					for _ = 1, 90 do
						c.wait(0.7)
						local box = c.seen()
						moved = moved or math.abs(box.left - rest.left) > 0.2
					end
					T.expect(moved, id .. " " .. slot .. " : sa boîte suit son geste")
				end
			end
		end)

		T.it("vise la posture annoncée par le serveur, selon le regard affiché", function()
			-- Coup, distance des pieds, annonce, regard de la cible, touche
			local cases = {
				{ "up", 2.5, nil, 1, true },
				{ "up", 2.5, "1:Tumble:1", 1, true },
				{ "up", 2.5, "1:Crash:1", 1, false },
				{ "up", 2.5, "1:Crash:0", -1, false },
				{ "down", 6.8, nil, -1, false },
				{ "down", 6.8, "1:Crash:1", -1, true },
				{ "down", 6.8, "1:Crash:1", 1, false },
				{ "down", 6.8, "1:Crash:0", 1, true },
				{ "down", 6.8, "1:Crash:0", -1, false },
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

	T.describe("Croisement jugé après coup : client de la cible", function()
		-- Cette méthode permet de recevoir un coup, puis sa reprise `late` ticks plus tard ; rend le client.
		local function undone(late: number)
			local c = client(0)
			for _ = 1, 3 do
				c.step()
			end
			c.x = c.state.body.x
			c.receive("launch", 80, 45, -1, 5)
			for _ = 1, late do
				c.step()
			end
			c.receive("rebound", nil, 5, 8, 10, "GroundNeutral", 1)
			c.step()
			return c
		end

		T.it("remplace l'éjection par le recul, reçue avant, dans la même image, ou déjà partie", function()
			for late = 0, 10 do
				local c = undone(late)
				T.expectEqual(c.state.name, "Rebound", late .. " ticks après")
				T.expectEqual(c.state.pending, nil)
				T.expectEqual(c.state.downKind, nil)
				T.expectNear(c.state.body.y, 0, 1e-6, late .. " ticks : au sol")
				T.expectNear(c.state.body.x, c.x, 0.05, late .. " ticks : où il a été touché")
				T.expectEqual(c.state.body.facing, 1)
			end
		end)

		T.it("laisse voler celui qui est parti depuis longtemps", function()
			T.expect(undone(16).state.name ~= "Rebound")
		end)
	end)
end
