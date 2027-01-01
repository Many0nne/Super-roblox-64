-- Vérifie que le serveur retient, publie et applique le choix du personnage (issue #83) : demandes inconnues, joueur parti, touche
-- de Studio, et ce que le combat dit d'un joueur (prise, étourdissement, contre, objet en vol, vie entamée).
return function(T, Loader)
	local TICK = 1 / 60

	-- Cette méthode permet de monter le service seul : ses messages se déclenchent à la main, la situation est donnée.
	local function newService(inStudio: boolean)
		local handlers, heartbeat = {}, nil
		local loader = Loader.new({
			RunService = {
				IsStudio = function()
					return inStudio
				end,
				Heartbeat = {
					Connect = function(_, callback)
						heartbeat = callback
					end,
				},
			},
		}, {
			print = function() end,
			task = {
				spawn = function(callback, ...)
					callback(...)
				end,
			},
			Instance = {
				new = function()
					local remote = {}
					remote.OnServerEvent = {
						Connect = function(_, callback)
							handlers[remote.Name] = callback
						end,
					}
					return remote
				end,
			},
		})
		local service = loader:require("src/server/CharacterService")
		local world = { respawns = 0, handlers = handlers, service = service, loader = loader }
		world.situation = {
			phase = "Contested",
			loading = false,
			inPlay = true,
			sinceSpawn = 10,
			percent = 0,
			engaged = false,
			grounded = true,
		}
		service.start({
			situation = function()
				return world.situation
			end,
			respawn = function(player)
				world.respawns += 1
				world.appeared = service.take(player).id
			end,
		})
		world.heartbeat = function()
			heartbeat()
		end
		return world
	end

	-- Cette méthode permet de créer un joueur dont les attributs publiés se lisent.
	local function newPlayer()
		local player = { Name = "Joueur", Parent = {}, attributes = {} }
		function player.SetAttribute(_, name, value)
			player.attributes[name] = value
		end
		return player
	end

	T.describe("Choix du personnage : service", function()
		T.it("publie le personnage joué et la demande, puis l'applique à l'apparition et le garde", function()
			local world, player = newService(false), newPlayer()
			T.expectEqual(world.service.take(player).id, "Novice", "par défaut")
			T.expectEqual(player.attributes.CharacterPlayed, "Novice")
			world.situation.engaged = true
			world.handlers.CharacterChoice(player, "Chud")
			T.expectEqual(world.respawns, 0)
			T.expectEqual(player.attributes.CharacterPlayed, "Novice")
			T.expectEqual(player.attributes.CharacterRequested, "Chud")
			T.expectEqual(player.attributes.CharacterHeld, true)
			T.expectEqual(world.service.take(player).id, "Chud", "prochaine apparition")
			T.expectEqual(player.attributes.CharacterRequested, nil)
			T.expectEqual(player.attributes.CharacterHeld, nil)
			T.expectEqual(world.service.take(player).id, "Chud", "vies et parties suivantes")
		end)

		T.it("fait réapparaître tout de suite quand c'est permis, une seule fois", function()
			local world, player = newService(false), newPlayer()
			world.service.take(player)
			for _ = 1, 5 do
				world.handlers.CharacterChoice(player, "Chud")
			end
			T.expectEqual(world.respawns, 1)
			T.expectEqual(world.appeared, "Chud")
			T.expectEqual(player.attributes.CharacterPlayed, "Chud")
		end)

		T.it("rejuge à chaque image une demande arrivée trop tôt", function()
			local world, player = newService(false), newPlayer()
			world.service.take(player)
			world.situation.sinceSpawn = 0.2
			world.handlers.CharacterChoice(player, "Chud")
			world.heartbeat()
			T.expectEqual(world.respawns, 0)
			T.expectEqual(player.attributes.CharacterRequested, "Chud", "affichée comme demandée")
			world.situation.sinceSpawn = 2
			world.heartbeat()
			T.expectEqual(world.respawns, 1)
			world.heartbeat()
			T.expectEqual(world.respawns, 1)
		end)

		T.it("demandé en l'air : appliqué à l'atterrissage, ou retenu et publié au premier coup", function()
			for _, hit in { false, true } do
				local world, player = newService(false), newPlayer()
				world.service.take(player)
				world.situation.grounded = false
				world.handlers.CharacterChoice(player, "Chud")
				world.heartbeat()
				T.expectEqual(player.attributes.CharacterRequested, "Chud")
				T.expectEqual(player.attributes.CharacterHeld, nil, "elle ne vaut pas encore pour la prochaine vie")
				world.situation.engaged = hit
				world.heartbeat()
				T.expectEqual(player.attributes.CharacterHeld, if hit then true else nil)
				world.situation.grounded = true
				world.heartbeat()
				T.expectEqual(world.respawns, if hit then 0 else 1)
			end
		end)

		T.it("ignore ce qui n'est pas un personnage, et un joueur parti", function()
			local world, player = newService(false), newPlayer()
			world.service.take(player)
			for _, id in { "Inconnu", "", 3, true, {}, "novice" } :: { any } do
				world.handlers.CharacterChoice(player, id)
			end
			world.handlers.CharacterChoice(player, nil)
			T.expectEqual(world.respawns, 0)
			T.expectEqual(player.attributes.CharacterRequested, nil)
			-- Parti avec une demande qui attendait : oubliée, plus rien ne bouge
			world.situation.sinceSpawn = 0
			world.handlers.CharacterChoice(player, "Chud")
			player.Parent = nil
			world.service.forget(player)
			world.situation.sinceSpawn = 10
			world.heartbeat()
			world.handlers.CharacterChoice(player, "Chud")
			T.expectEqual(world.respawns, 0)
		end)

		T.it("au menu : publié dès l'arrivée, changé librement, sans apparition", function()
			local world, player = newService(false), newPlayer()
			world.service.settle(player)
			T.expectEqual(player.attributes.CharacterPlayed, "Novice")
			world.situation.outside, world.situation.inPlay = true, false
			world.handlers.CharacterChoice(player, "Chud")
			T.expectEqual(player.attributes.CharacterPlayed, "Chud")
			T.expectEqual(player.attributes.CharacterRequested, nil)
			T.expectEqual(world.respawns, 0)
		end)

		T.it("de retour au menu, une demande retenue devient son personnage", function()
			local world, player = newService(false), newPlayer()
			world.service.take(player)
			world.situation.engaged = true
			world.handlers.CharacterChoice(player, "Chud")
			world.service.settle(player)
			T.expectEqual(player.attributes.CharacterPlayed, "Chud")
			T.expectEqual(player.attributes.CharacterHeld, nil)
		end)
	end)

	T.describe("Choix du personnage : enjeu de la partie", function()
		T.it("pas commencée seul, disputée à deux, finie, puis relancée", function()
			local restart
			local loader = Loader.new({
				Workspace = {
					GetServerTimeNow = function()
						return 0
					end,
				},
			}, {
				task = {
					delay = function(_, callback)
						restart = callback
					end,
					spawn = function(callback)
						callback()
					end,
				},
				Instance = {
					new = function()
						local attributes = {}
						return {
							SetAttribute = function(_, name, value)
								attributes[name] = value
							end,
							GetAttribute = function(_, name)
								return attributes[name]
							end,
							Destroy = function() end,
						}
					end,
				},
			})
			local Match = loader:require("src/server/MatchService")
			Match.start()
			Match.join("A", "A", nil, true)
			T.expectEqual(Match.phase(), "Alone")
			Match.join("M", "Mannequin de mesure", nil, false)
			T.expectEqual(Match.phase(), "Alone", "hors partie")
			Match.join("B", "B", nil, true)
			T.expectEqual(Match.phase(), "Contested")
			for _ = 1, 3 do
				Match.knockOut("B")
			end
			T.expectEqual(Match.phase(), "Ended")
			restart()
			T.expectEqual(Match.phase(), "Contested")
			Match.leave("B")
			T.expectEqual(Match.phase(), "Alone", "il ne reste que lui")
		end)
	end)

	-- Cette méthode permet de monter le combat avec deux joueurs, A (Novice) et B (Chud), à 3 studs.
	local function newCombat()
		local world = { now = 100, percents = {} }
		local handler
		local event = {
			OnServerEvent = {
				Connect = function(_, callback)
					handler = callback
				end,
			},
			FireClient = function() end,
		}
		local signal = { Connect = function() end }
		local loader = Loader.new({
			CollectionService = {
				HasTag = function()
					return true
				end,
			},
			Players = { PlayerRemoving = signal },
			RunService = {
				Heartbeat = signal,
				IsStudio = function()
					return false
				end,
			},
			Workspace = { GetAttribute = function() end },
		}, {
			os = {
				clock = function()
					return world.now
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
		loader.cache["src/server/EffectsService.luau"] = { strike = function() end }
		loader.cache["src/server/MatchService.luau"] = {
			isActive = function()
				return true
			end,
			isPlaying = function()
				return true
			end,
			percent = function(id)
				return world.percents[id] or 0
			end,
			setPercent = function(id, percent)
				world.percents[id] = percent
			end,
			onRestart = function() end,
		}
		local Characters = loader:require("src/shared/Characters")
		world.service = loader:require("src/server/CombatService")
		world.service.start(loader:require("src/shared/Stages").Main)
		local function join(id, characterId, x)
			local fighter = { id = id }
			fighter.model = {
				isInstance = true,
				SetAttribute = function() end,
				GetAttribute = function() end,
				FindFirstChild = function() end,
				GetPivot = function()
					return { LookVector = { X = 1 } }
				end,
			}
			local nothing = function() end
			world.service.register({
				id = id,
				name = id,
				character = Characters[characterId],
				model = function()
					return fighter.model
				end,
				position = function()
					return x, 0
				end,
				launch = nothing,
				block = nothing,
				grabbed = nothing,
				release = nothing,
				ledgeRefused = nothing,
				countered = nothing,
			}, fighter)
			function fighter.send(...)
				handler(fighter, ...)
			end
			function fighter.occupation()
				return world.service.occupation(id, fighter)
			end
			function fighter.engaged()
				return world.service.isEngaged(id)
			end
			return fighter
		end
		function world.wait(ticks)
			world.now += ticks * TICK
		end
		return world, join("A", "Novice", 0), join("B", "Chud", 3)
	end

	T.describe("Choix du personnage : ce que le combat en dit", function()
		T.it("au repos, rien ne l'empêche ; un coup dans le vide, jusqu'à sa fin seulement", function()
			local world, a = newCombat()
			T.expectEqual(a.occupation(), nil)
			a.send("start", "GroundNeutral", -1)
			T.expectEqual(a.occupation(), "coup en cours")
			world.wait(90)
			T.expectEqual(a.occupation(), nil)
			T.expectEqual(a.engaged(), false, "personne n'a été touché")
		end)

		T.it("un smash occupe jusqu'au bout, pas au-delà", function()
			local world, a = newCombat()
			a.send("start", "SmashForward", -1)
			world.wait(50)
			T.expectEqual(a.occupation(), "coup en cours")
			world.wait(5)
			T.expectEqual(a.occupation(), nil)
		end)

		T.it("un coup porté entame la vie des deux, l'étourdissement occupe la cible", function()
			local world, a, b = newCombat()
			a.send("start", "GroundNeutral", 1)
			world.wait(4)
			a.send("hit", b.model, 1)
			T.expect(a.engaged() and b.engaged())
			T.expectEqual(b.occupation(), "étourdi")
			world.wait(300)
			T.expectEqual(b.occupation(), nil)
			T.expect(a.engaged() and b.engaged(), "la vie reste entamée")
			-- Changer de personnage (C) n'efface rien ; perdre une vie, si
			world.service.reset("B", b)
			T.expect(b.engaged())
			world.service.startLife("B")
			T.expectEqual(b.engaged(), false)
		end)

		T.it("bouclier levé, coup bloqué et contre entament aussi les deux vies", function()
			local world, a, b = newCombat()
			b.send("shield", "up")
			T.expectEqual(b.occupation(), "bouclier")
			a.send("start", "GroundNeutral", 1)
			world.wait(4)
			a.send("hit", b.model, 1)
			T.expectEqual(world.percents.B, nil, "bloqué")
			T.expect(a.engaged() and b.engaged())

			local other, c, d = newCombat()
			d.send("start", "SpecialDown", -1)
			T.expectEqual(d.occupation(), "coup en cours")
			other.wait(8)
			c.send("start", "GroundNeutral", 1)
			other.wait(4)
			c.send("hit", d.model, 1)
			T.expectEqual(other.percents.B, nil, "contré")
			T.expect(c.engaged() and d.engaged())
			T.expectEqual(d.occupation(), "coup en cours", "riposte")
		end)

		T.it("une prise tient le teneur comme sa cible", function()
			local world, a, b = newCombat()
			a.send("start", "Grab", 1)
			world.wait(7)
			a.send("grab", b.model, 1)
			T.expectEqual(a.occupation(), "prise")
			T.expectEqual(b.occupation(), "prise")
			T.expect(a.engaged() and b.engaged())
			-- Un des deux part : l'autre est libéré, sa vie reste entamée
			world.service.unregister("A", a)
			T.expect(b.occupation() ~= "prise")
			T.expect(b.engaged())
			T.expectEqual(a.engaged(), false, "oublié avec lui")
		end)

		T.it("un objet en vol retient son lanceur et les autres, jusqu'à sa disparition", function()
			local world, a, b = newCombat()
			a.send("start", "SpecialDown", 1)
			world.wait(70)
			T.expectEqual(a.occupation(), "objet en vol", "sa bombe est posée")
			T.expectEqual(b.occupation(), "objet en vol", "pas d'esquive en changeant")
			world.wait(200)
			T.expectEqual(a.occupation(), nil)
			T.expectEqual(b.occupation(), nil)
		end)
	end)
end
