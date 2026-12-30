-- Vérifie le combattant simulé par le serveur (issue #145), commun au mannequin de Studio et aux bots : il entre en jeu, joue ses
-- entrées, annonce ses coups, sort des limites et réapparaît une seule fois, plusieurs à la fois. Services et corps simulés.
return function(T, Loader)
	-- Cette méthode permet de monter le module avec des services qui notent ce qu'on leur demande.
	local function newWorld()
		local world =
			{ now = 100, delays = {}, moves = {}, tags = {}, knockOuts = 0, held = {}, respawns = true, shields = 0 }
		local loader = Loader.new({
			CollectionService = {
				AddTag = function(_, model)
					world.tags[model] = true
				end,
				RemoveTag = function(_, model)
					world.tags[model] = nil
				end,
			},
			Players = {
				CreateHumanoidModelFromDescriptionAsync = function()
					local model = { attributes = {} }
					local root = {
						Size = { Y = 2 },
						IsA = function(_, class)
							return class == "BasePart"
						end,
						SetNetworkOwner = function() end,
					}
					function model.SetAttribute(_, name, value)
						model.attributes[name] = value
					end
					function model.GetAttribute(_, name)
						return model.attributes[name]
					end
					function model.GetDescendants()
						return {}
					end
					function model.FindFirstChild(_, name)
						return if name == "HumanoidRootPart"
							then root
							elseif name == "SpawnShield" then model.shield
							else nil
					end
					function model.FindFirstChildOfClass()
						return { HipHeight = 2 }
					end
					function model.Destroy()
						model.destroyed = true
					end
					return model
				end,
			},
			RunService = {
				IsStudio = function()
					return false
				end,
			},
			Workspace = {
				GetServerTimeNow = function()
					return world.now
				end,
			},
		}, {
			task = {
				delay = function(_, callback)
					table.insert(world.delays, callback)
				end,
			},
			os = {
				clock = function()
					return world.now
				end,
			},
			script = {
				Parent = {
					CombatService = "src/server/CombatService",
					EffectsService = "src/server/EffectsService",
					MatchService = "src/server/MatchService",
					RebirthService = "src/server/RebirthService",
					RigBuilder = "src/server/RigBuilder",
				},
			},
		})
		local nothing = function() end
		loader.cache["src/server/CombatService.luau"] = setmetatable({
			targetsFor = function()
				return {}
			end,
			blockedLedges = function()
				return {}
			end,
			newUse = function()
				return {}
			end,
			announceMove = function(model, slot)
				table.insert(world.moves, { model = model, slot = slot })
			end,
			shield = function(model, duration)
				world.shields += 1
				model.shield = {
					duration = duration,
					Destroy = function()
						model.shield = nil
					end,
				}
			end,
			reset = function(id)
				world.held[id] = nil
			end,
			ledge = function(combatant, kind)
				world.held[combatant.id] = kind == "Hang" or nil
				combatant.model():SetAttribute("CombatLedge", "1:" .. kind)
			end,
		}, {
			__index = function()
				return nothing
			end,
		})
		loader.cache["src/server/EffectsService.luau"] = { knockOut = nothing, motion = nothing }
		loader.cache["src/server/MatchService.luau"] = {
			join = nothing,
			leave = nothing,
			knockOut = function()
				world.knockOuts += 1
				return world.respawns
			end,
		}
		loader.cache["src/server/RigBuilder.luau"] = { description = nothing, dress = nothing, prepare = nothing }
		loader.cache["src/shared/TrackPlayer.luau"] = { begin = nothing, update = nothing }
		local ServerFighter = loader:require("src/server/ServerFighter")
		local stage = loader:require("src/shared/Stages").Main
		world.ServerFighter, world.stage = ServerFighter, stage
		-- Cette méthode permet de faire entrer un combattant qui joue les entrées données par `think` ; `bare` : sans protection une fois
		-- parti de son socle.
		function world.add(slot: number, think, bare: boolean?)
			local fighter = ServerFighter.new({
				id = "Bot" .. slot,
				name = "Bot " .. slot,
				modelName = "Bot" .. slot,
				color = "bleu",
				order = slot,
				stage = stage,
				spawn = stage.spawnPoints[slot],
				character = loader:require("src/shared/Characters").Novice,
				think = think or nothing,
				leavesBare = function()
					return bare == true
				end,
			})
			ServerFighter.join(fighter, true)
			return fighter
		end
		return world
	end

	T.describe("Combattant simulé par le serveur", function()
		T.it("joue ses entrées et annonce ses coups, sans gêner les autres", function()
			local world = newWorld()
			local attacker = world.add(1, function(_, input, tick)
				input.attackPressed = tick == 5
			end)
			local still = world.add(2)
			for _ = 1, 20 do
				world.ServerFighter.update(attacker, 1 / 60)
				world.ServerFighter.update(still, 1 / 60)
			end
			T.expectEqual(#world.moves, 1)
			T.expectEqual(world.moves[1].model, attacker.model)
			T.expectEqual(world.moves[1].slot, "GroundNeutral")
			T.expectEqual(still.state.moveSeq, 0)
			T.expect(world.tags[attacker.model] and world.tags[still.model])
		end)

		-- Cette méthode permet de faire perdre une vie à un combattant, puis de le faire revenir.
		local function lose(world, fighter)
			world.ServerFighter.place(fighter, 0, world.stage.blastZone.bottom - 1)
			for _ = 1, 10 do
				world.ServerFighter.update(fighter, 1 / 60)
			end
		end

		T.it("sort des limites une seule fois, puis revient protégé sur un socle", function()
			local world = newWorld()
			local fighter = world.add(2)
			lose(world, fighter)
			T.expectEqual(world.knockOuts, 1)
			T.expect(not world.tags[fighter.model], "hors de l'image")
			world.delays[1]()
			T.expect(world.tags[fighter.model])
			T.expectEqual(fighter.state.rebirthTick, 0)
			T.expect(fighter.model.shield, "protégé")
			T.expect(fighter.model:GetAttribute("Rebirth"), "les clients montrent son socle")
			world.ServerFighter.update(fighter, 1 / 60)
			T.expectEqual(world.knockOuts, 1, "le socle part du bord des limites")
		end)

		T.it("parti de son socle : protégé 2 s en vraie partie, plus du tout à l'entraînement", function()
			for _, bare in { false, true } do
				local world = newWorld()
				local fighter = world.add(2, function(_, input)
					input.down = true
				end, bare)
				lose(world, fighter)
				world.delays[1]()
				for _ = 1, 110 do
					world.ServerFighter.update(fighter, 1 / 60)
				end
				T.expectEqual(fighter.state.rebirthTick, nil)
				T.expectEqual(fighter.model:GetAttribute("Rebirth"), nil)
				T.expectEqual(fighter.model:GetAttribute("ExitPoint"), nil)
				local shield = fighter.model.shield
				T.expectEqual(shield and shield.duration, if bare then nil else 2)
			end
		end)

		T.it("remis en jeu depuis le panneau pendant son retour : à sa place, sans protection", function()
			local world = newWorld()
			local fighter = world.add(2)
			lose(world, fighter)
			world.delays[1]()
			world.ServerFighter.respawn(fighter, false)
			T.expectEqual(fighter.model.shield, nil)
			T.expectEqual(fighter.state.rebirthTick, nil)
			T.expectEqual(fighter.state.body.x, world.stage.spawnPoints[2].x)
			T.expectEqual(fighter.model:GetAttribute("Rebirth"), nil)
		end)

		T.it("oublie une réapparition en retard : partie relancée ou combattant retiré", function()
			local world = newWorld()
			local fighter = world.add(2)
			world.ServerFighter.place(fighter, 0, world.stage.blastZone.bottom - 1)
			world.ServerFighter.update(fighter, 1 / 60)
			world.ServerFighter.respawn(fighter, false)
			world.ServerFighter.place(fighter, 3, 0)
			world.delays[1]()
			T.expectEqual(fighter.state.body.x, 3, "pas remis à son départ")

			world.ServerFighter.place(fighter, 0, world.stage.blastZone.bottom - 1)
			world.ServerFighter.update(fighter, 1 / 60)
			world.ServerFighter.destroy(fighter)
			world.delays[2]()
			T.expect(fighter.model.destroyed and not world.tags[fighter.model])
		end)

		T.it("remis en jeu pendant qu'il pend au rebord, il le rend et n'y paraît plus", function()
			for _, again in { "respawn", "place" } do
				local world = newWorld()
				local fighter = world.add(2)
				local edge = world.stage.platforms[1].rect.right
				world.ServerFighter.place(fighter, edge + 1, -3)
				for _ = 1, 10 do
					world.ServerFighter.update(fighter, 1 / 60)
				end
				T.expectEqual(world.held.Bot2, true, "il pend")
				if again == "respawn" then
					world.ServerFighter.respawn(fighter, false)
				else
					world.ServerFighter.place(fighter, 0, 0)
				end
				T.expectEqual(world.held.Bot2, nil, again .. " : rebord rendu")
				T.expectEqual(fighter.model:GetAttribute("CombatLedge"), "", again)
			end
		end)

		T.it("éliminé, attend la partie suivante hors de l'image", function()
			local world = newWorld()
			world.respawns = false
			local fighter = world.add(2)
			world.ServerFighter.place(fighter, 0, world.stage.blastZone.bottom - 1)
			world.ServerFighter.update(fighter, 1 / 60)
			world.delays[1]()
			T.expect(fighter.eliminated and not world.tags[fighter.model])
			world.ServerFighter.respawn(fighter, false)
			T.expect(world.tags[fighter.model] and not fighter.eliminated)
		end)
	end)
end
