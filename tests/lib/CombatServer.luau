-- Serveur de combat simulé (Server.CombatService entier) pour les tests : on lui envoie les messages que des clients
-- enverraient, et on lit ce qu'il en fait. Services Roblox et horloge simulés. Chargé par Loader:require, rend une fonction qui
-- reçoit le Loader et retourne de quoi monter un serveur.
return function(Loader)
	local TICK = 1 / 60

	-- Cette méthode permet de monter un serveur de combat simulé : son horloge avance à la main, ses messages aux clients
	-- et ses pourcentages se lisent. `pause` : lettre du préréglage de la pause à l'impact (issue #105), réglage en place sinon.
	return function(pause: string?)
		local server = { now = 100, sent = {}, percents = {}, active = {}, clashes = {} }
		local frames = {}
		local handler = nil
		local event = {
			OnServerEvent = {
				Connect = function(_, callback)
					handler = callback
				end,
			},
			FireClient = function(_, player, ...)
				table.insert(server.sent, { player = player, args = { ... } })
			end,
		}
		local signal = { Connect = function() end }
		local loader = Loader.new({
			CollectionService = {
				HasTag = function(_, model)
					return model.tagged
				end,
			},
			Players = { PlayerRemoving = signal },
			RunService = {
				Heartbeat = {
					Connect = function(_, callback)
						table.insert(frames, callback)
					end,
				},
				IsStudio = function()
					return false
				end,
			},
			Workspace = {
				GetAttribute = function()
					return nil
				end,
			},
		}, {
			os = {
				clock = function()
					return server.now
				end,
			},
			typeof = function(value)
				return if type(value) == "table" and value.isInstance then "Instance" else typeof(value)
			end,
			script = {
				Parent = { EffectsService = "src/server/EffectsService", MatchService = "src/server/MatchService" },
			},
			Instance = {
				new = function()
					return event
				end,
			},
		})
		local storage = loader.game:GetService("ReplicatedStorage")
		storage.FindFirstChild = function()
			return event
		end
		loader.services.ReplicatedStorage = storage
		loader.cache["src/server/EffectsService.luau"] = {
			strike = function(_, _, _, _, _, _, blocked)
				server.blockedEffect = blocked
			end,
			clash = function(x, y, damage)
				table.insert(server.clashes, { x = x, y = y, damage = damage })
			end,
		}
		loader.cache["src/server/MatchService.luau"] = {
			isActive = function(id)
				return server.active[id] ~= false
			end,
			isPlaying = function()
				return true
			end,
			percent = function(id)
				return server.percents[id] or 0
			end,
			setPercent = function(id, percent)
				server.percents[id] = percent
			end,
			onRestart = function(callback)
				server.restart = callback
			end,
		}
		if pause then
			local tuning = loader:require("src/shared/CombatPresets").tuning({ pause = pause })
			loader.cache["src/shared/CombatTuning.luau"] = {
				current = function()
					return tuning
				end,
			}
		end
		server.Characters = loader:require("src/shared/Characters")
		server.CombatConfig = loader:require("src/shared/CombatConfig")
		server.Moves = loader:require("src/shared/Combat/Moves")
		server.Projectile = loader:require("src/shared/Combat/Projectile")
		server.stage = loader:require("src/shared/Stages").Test
		server.service = loader:require("src/server/CombatService")
		server.service.start(server.stage)

		-- Cette méthode permet de faire entrer un joueur (`x` : ses pieds, posés au sol) avec son personnage.
		function server.join(id: string, characterId: string, x: number)
			local attributes = {}
			local model = {
				isInstance = true,
				tagged = true,
				attributes = attributes,
				SetAttribute = function(_, name, value)
					attributes[name] = value
				end,
				GetAttribute = function(_, name)
					return attributes[name]
				end,
				FindFirstChild = function()
					return nil
				end,
				GetPivot = function()
					return { LookVector = { X = 1 } }
				end,
			}
			local fighter = { id = id, model = model, x = x, y = 0, launches = 0, blocks = 0, rebounds = 0 }
			fighter.combatant = {
				id = id,
				name = id,
				character = server.Characters[characterId],
				model = function()
					return fighter.model
				end,
				position = function()
					return fighter.x, fighter.y
				end,
				launch = function(launch)
					fighter.launches += 1
					fighter.launch = launch
				end,
				block = function()
					fighter.blocks += 1
				end,
				grabbed = function()
					fighter.grabbed = true
				end,
				release = function() end,
				ledgeRefused = function() end,
				countered = function(slot, facing, damage, hitlag)
					fighter.counter = { slot = slot, facing = facing, damage = damage, hitlag = hitlag }
				end,
				rebound = function(opponent, rebound)
					fighter.rebounds += 1
					fighter.rebound = rebound
					fighter.opponent = opponent
				end,
				objectCancelled = function(slot, age)
					fighter.cancelled = { slot = slot, age = age }
				end,
			}
			server.service.register(fighter.combatant, fighter)
			-- Cette méthode permet d'envoyer un message de ce client.
			function fighter.send(action: string, ...)
				handler(fighter, action, ...)
			end
			return fighter
		end

		-- Cette méthode permet de faire passer `ticks` ticks.
		function server.wait(ticks: number)
			server.now += ticks * TICK
		end

		-- Cette méthode permet de faire passer `ticks` ticks avec une image serveur à chacun.
		function server.run(ticks: number)
			for _ = 1, ticks do
				server.wait(1)
				for _, frame in frames do
					frame(TICK)
				end
			end
		end

		-- Cette méthode permet de faire passer `ticks` ticks en une seule image serveur, comme sur un serveur chargé.
		function server.lag(ticks: number)
			server.wait(ticks)
			for _, frame in frames do
				frame(ticks * TICK)
			end
		end
		return server
	end
end
