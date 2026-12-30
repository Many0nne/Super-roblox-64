-- Vérifie que le serveur entier (Server.CombatService) juge le contre (issue #75), en lui envoyant les messages que des
-- clients enverraient : coup et explosion contrés, juste avant et juste après la fenêtre, saisie, coup multiple, deux
-- contres, sa propre bombe, sortie du jeu, client qui triche. Services Roblox et horloge simulés.
return function(T, Loader)
	local TICK = 1 / 60

	-- Cette méthode permet de monter un serveur de combat simulé : son horloge avance à la main, ses messages aux clients
	-- et ses pourcentages se lisent.
	local function newServer()
		local server = { now = 100, sent = {}, percents = {}, active = {} }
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
				Heartbeat = signal,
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
		}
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
			local fighter = { id = id, model = model, x = x, y = 0, launches = 0, blocks = 0 }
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
		return server
	end

	-- Cette méthode permet de monter le cas courant : A (Novice, à gauche) face à B (Chud) à 3 studs.
	local function duel()
		local server = newServer()
		return server, server.join("A", "Novice", 0), server.join("B", "Chud", 3)
	end

	-- Cette méthode permet de faire frapper `target` par le Direct de `attacker` dans `ticks` ticks (3 au moins).
	local function jab(server, attacker, target, ticks: number?)
		server.wait((ticks or 4) - 4)
		attacker.send("start", "GroundNeutral", if target.x >= attacker.x then 1 else -1)
		server.wait(4)
		attacker.send("hit", target.model, 1)
	end

	T.describe("Atterrissage d'une attaque aérienne : serveur", function()
		T.it("annonce la récupération due et refuse ce qui la suit trop tôt", function()
			local server, a = duel()
			a.send("start", "AirDown", 1)
			server.wait(14)
			a.send("end", 14)
			T.expect(string.find(a.model.attributes.CombatLanding, "^%d+:14$") ~= nil, "annoncée")
			T.expectEqual(a.model.attributes.CombatMove, "")
			server.wait(5)
			a.send("start", "GroundNeutral", 1)
			T.expectEqual(a.model.attributes.CombatMove, "", "refusé pendant la récupération")
			server.wait(9)
			a.send("start", "GroundNeutral", 1)
			T.expect(string.find(a.model.attributes.CombatMove, ":GroundNeutral$") ~= nil, "accepté ensuite")
		end)

		T.it("laisse agir aussitôt après un atterrissage ordinaire, bouclier compris", function()
			local server, a = duel()
			a.send("start", "AirDown", 1)
			server.wait(3)
			a.send("end", 0)
			T.expectEqual(a.model.attributes.CombatLanding, nil, "rien à montrer")
			server.wait(1)
			a.send("shield", "up")
			T.expect(string.find(a.model.attributes.CombatShield or "", "up") ~= nil, "bouclier levé")
			a.send("start", "GroundNeutral", 1)
			T.expect(string.find(a.model.attributes.CombatMove, ":GroundNeutral$") ~= nil, "coup accepté")
		end)

		T.it("tient pour occupé jusqu'à la fin de la récupération, ni plus ni moins", function()
			local server, a = duel()
			-- Cette méthode permet de demander ce qui occupe ce joueur.
			local function occupation()
				return server.service.occupation("A", a)
			end
			a.send("start", "AirUp", 1)
			server.wait(6)
			a.send("end", 40, 6)
			server.wait(30)
			T.expectEqual(occupation(), "coup en cours", "plus longue que le coup")
			server.wait(11)
			T.expectEqual(occupation(), nil)
			a.send("start", "AirUp", 1)
			server.wait(2)
			a.send("end", 0, 2)
			server.wait(1)
			T.expectEqual(occupation(), nil, "atterrissage ordinaire : libre aussitôt")
		end)

		T.it("ne refuse pas la suite parce que l'annonce de l'atterrissage a pris du retard", function()
			local server, a = duel()
			a.send("start", "AirDown", 1)
			server.wait(24)
			a.send("end", 14, 14)
			server.wait(5)
			a.send("shield", "up")
			T.expect(string.find(a.model.attributes.CombatShield or "", "up") ~= nil, "levé au tick 29")
		end)

		T.it("accepte la suite dès que le bord a écourté la récupération", function()
			local server, a = duel()
			a.send("start", "AirDown", 1)
			server.wait(14)
			a.send("end", 14)
			server.wait(2)
			a.send("recovered")
			T.expect(string.find(a.model.attributes.CombatLanding, "^%d+:0$") ~= nil, "les autres la voient finir")
			server.wait(1)
			a.send("start", "GroundNeutral", 1)
			T.expect(string.find(a.model.attributes.CombatMove, ":GroundNeutral$") ~= nil, "coup accepté")
			-- Sans coup aérien posé, l'annonce ne fait rien
			local before = a.model.attributes.CombatLanding
			a.send("recovered")
			T.expectEqual(a.model.attributes.CombatLanding, before)
		end)

		T.it("n'accorde rien à un client qui annonce des atterrissages impossibles", function()
			local server, a, b = duel()
			-- Fini puis porté : un coup posé ne touche plus
			a.send("start", "AirForward", 1)
			server.wait(8)
			a.send("end", 0)
			a.send("hit", b.model, 1)
			T.expectEqual(b.launches, 0)
			-- Coup aérien répété à chaque tick, annoncé fini aussitôt : pas plus de coups que la durée réelle n'en permet
			server.wait(60)
			local ticks = 120
			for _ = 1, ticks do
				a.send("start", "AirForward", 1)
				a.send("hit", b.model, 1)
				a.send("end", 0, 1)
				a.send("recovered")
				server.wait(1)
			end
			-- 9 ticks : l'écart minimal accordé après une Fauchée avant l'issue #96
			local interval = 9 - server.CombatConfig.START_TOLERANCE_TICKS
			T.expect(b.launches <= ticks / interval, b.launches .. " coups en " .. ticks .. " ticks")
		end)
	end)

	T.describe("Contre : serveur", function()
		T.it(
			"encaisse un coup dans la fenêtre : ni dégâts, ni éjection, ni bouclier, et arme la riposte",
			function()
				local server, a, b = duel()
				b.send("start", "SpecialDown", 1)
				jab(server, a, b, 12)
				T.expectEqual(b.launches, 0)
				T.expectEqual(b.blocks, 0)
				T.expectEqual(server.percents.B, nil, "pourcentage inchangé")
				T.expectEqual(b.counter.facing, -1, "tourné vers l'attaquant")
				T.expectEqual(b.counter.damage, 8, "3 × 1,3, ramené au minimum")
				T.expectEqual(b.counter.hitlag, 3, "le même arrêt sur image que l'attaquant")
				T.expect(server.blockedEffect, "éclat d'un coup arrêté")
				T.expect(string.find(b.model.attributes.CombatMove, ":SpecialDown:Riposte:3$") ~= nil, "annoncé")
				-- La riposte : 5 ticks après l'arrêt sur image, jugée comme un autre coup
				server.wait(3 + 5)
				b.send("hit", a.model, 1)
				T.expectEqual(a.launches, 1)
				T.expectEqual(server.percents.A, 8)
				T.expect(a.launch.vx < 0, "éjecté du côté de l'attaquant")
				b.send("hit", a.model, 1)
				T.expectEqual(a.launches, 1, "une seule fois")
			end
		)

		T.it("laisse toucher juste avant et juste après la fenêtre", function()
			for _, tick in { 4, 30 } do
				local server, a, b = duel()
				b.send("start", "SpecialDown", 1)
				jab(server, a, b, tick)
				T.expectEqual(b.launches, 1, "touché au tick " .. tick)
				T.expectEqual(b.counter, nil)
				-- Interrompu : la fenêtre ne se rouvre pas
				jab(server, a, b, 16)
				T.expectEqual(b.launches, 2)
			end
		end)

		T.it("laisse passer la saisie", function()
			local server, a, b = duel()
			b.send("start", "SpecialDown", 1)
			server.wait(2)
			a.send("start", "Grab", 1)
			server.wait(7)
			a.send("grab", b.model, 1)
			T.expect(b.grabbed, "saisi pendant sa fenêtre")
			T.expectEqual(b.counter, nil)
		end)

		T.it("absorbe un projectile et se tourne vers le tireur ; la riposte ne l'atteint pas de loin", function()
			local server = newServer()
			local a, b = server.join("A", "Novice", 0), server.join("B", "Chud", 14)
			a.send("start", "SpecialNeutral", 1)
			server.wait(28)
			b.send("start", "SpecialDown", 1)
			server.wait(14)
			a.send("explode", "SpecialNeutral", 28, { b.model })
			T.expectEqual(b.launches, 0)
			T.expectNear(b.counter.damage, 11.7, 1e-9, "9 × 1,3")
			T.expectEqual(b.counter.facing, -1, "vers le tireur")
			server.wait(6 + 5)
			b.send("hit", a.model, 1)
			T.expectEqual(a.launches, 0, "hors de portée")
		end)

		T.it("ne laisse pas la suite d'un coup multiple interrompre la riposte", function()
			local server, a, b = duel()
			local c = server.join("C", "Novice", 4)
			b.send("start", "SpecialDown", 1)
			jab(server, a, b, 12)
			-- Un autre coup arrive pendant l'arrêt sur image, puis pendant la préparation
			jab(server, c, b, 5)
			T.expectEqual(b.launches, 0, "intangible")
			server.wait(3)
			b.send("hit", a.model, 1)
			T.expectEqual(a.launches, 1, "la riposte part quand même")
			-- Pendant sa récupération, elle se punit
			jab(server, c, b, 20)
			T.expectEqual(b.launches, 1)
		end)

		T.it("deux contres : rien tant que personne ne frappe, et une riposte se contre", function()
			local server = newServer()
			local a, b = server.join("A", "Chud", 0), server.join("B", "Chud", 3)
			local c = server.join("C", "Novice", 2)
			b.send("start", "SpecialDown", -1)
			jab(server, c, b, 10)
			T.expect(b.counter ~= nil, "B riposte")
			-- A avait ouvert le sien : la riposte de B lui revient
			a.send("start", "SpecialDown", 1)
			server.wait(8)
			b.send("hit", a.model, 1)
			T.expectEqual(a.launches, 0)
			T.expectNear(a.counter.damage, 8 * 1.3, 1e-9)
			server.wait(8 + 5)
			a.send("hit", b.model, 1)
			T.expectEqual(b.launches, 1, "B est en récupération : il ne peut pas contrer encore")
		end)

		T.it("ne contre pas sa propre bombe", function()
			local server = newServer()
			local character = table.clone(server.Characters.Chud)
			character.moves = table.clone(character.moves)
			character.moves.SpecialNeutral = table.clone(character.moves.SpecialNeutral)
			local bomb = table.clone(server.Characters.Novice.moves.SpecialDown.projectile)
			bomb.lifetime = 30
			character.moves.SpecialNeutral.projectile = bomb
			local b = server.join("B", "Chud", 0)
			b.combatant.character = character
			b.send("start", "SpecialNeutral", 1)
			server.wait(30)
			b.send("start", "SpecialDown", 1)
			server.wait(8)
			b.send("explode", "SpecialNeutral", 30, {})
			T.expectEqual(b.launches, 1, "blessé par sa bombe")
			T.expectEqual(b.counter, nil)
		end)

		T.it("oublie la riposte et la fenêtre d'un combattant sorti du jeu", function()
			local server, a, b = duel()
			b.send("start", "SpecialDown", 1)
			jab(server, a, b, 12)
			server.wait(8)
			b.model.tagged = false
			b.send("hit", a.model, 1)
			T.expectEqual(a.launches, 0, "sorti pendant sa riposte : elle ne touche plus")
			-- L'attaquant sorti du jeu n'est pas touché non plus
			local other, c, d = duel()
			d.send("start", "SpecialDown", 1)
			jab(other, c, d, 12)
			other.wait(8)
			other.active.A = false
			d.send("hit", c.model, 1)
			T.expectEqual(c.launches, 0)
			-- Changement de personnage pendant la fenêtre : plus de contre
			local third, e, f = duel()
			f.send("start", "SpecialDown", 1)
			third.wait(6)
			third.service.reset("B", f)
			jab(third, e, f, 5)
			T.expectEqual(f.launches, 1)
		end)

		T.it("ne donne rien à un client qui l'annonce sans cesse, trop tôt ou étourdi", function()
			local server, a, b = duel()
			-- Annoncé à chaque tick : seule la première annonce compte, la récupération reste ouverte
			for _ = 1, 34 do
				b.send("start", "SpecialDown", 1)
				server.wait(1)
			end
			a.send("start", "GroundNeutral", 1)
			for _ = 1, 4 do
				b.send("start", "SpecialDown", 1)
				server.wait(1)
			end
			a.send("hit", b.model, 1)
			T.expectEqual(b.launches, 1, "touché pendant sa récupération")
			-- Éjecté, il l'annonce aussitôt : refusé, le coup suivant touche
			b.send("end")
			b.send("start", "SpecialDown", 1)
			jab(server, a, b, 11)
			T.expectEqual(b.launches, 2, "étourdi : pas de contre")
			-- Une riposte que le serveur n'a pas lancée ne touche rien
			server.wait(120)
			b.send("start", "SpecialDown", -1)
			server.wait(10)
			b.send("hit", a.model, 1)
			T.expectEqual(a.launches, 0)
		end)

		T.it("enchaîné à la limite de la tolérance, il laisse la même ouverture qu'en jouant", function()
			local server, a, b = duel()
			-- Trois contres annoncés tous les 37 ticks au lieu de 43 : au 4e, la fenêtre a 18 ticks de retard sur l'annonce
			for _ = 1, 3 do
				b.send("start", "SpecialDown", 1)
				server.wait(37)
			end
			b.send("start", "SpecialDown", 1)
			jab(server, a, b, 18 + 4)
			T.expectEqual(b.launches, 1)
			T.expectEqual(b.counter, nil)
		end)

		T.it("frappe un mannequin qui contre, simulé par le serveur", function()
			local server, a, b = duel()
			b.combatant.countering = function()
				return "SpecialDown"
			end
			b.combatant.guard = function()
				return false, 50
			end
			b.combatant.intangible = function()
				return false
			end
			jab(server, a, b)
			T.expectEqual(b.launches, 0)
			T.expectEqual(b.counter.damage, 8)
			-- Et son projectile est contré comme celui d'un joueur
			local second, c, d = duel()
			d.send("start", "SpecialDown", 1)
			second.wait(10)
			local def = second.Characters.Novice.moves.SpecialNeutral.projectile
			local object = second.Projectile.spawn(def, c.x, c.y, 1)
			object.x = 2
			second.service.serverExplosion(c.combatant, "SpecialNeutral", object)
			T.expectEqual(d.launches, 0)
			T.expectNear(d.counter.damage, 11.7, 1e-9)
		end)
	end)

	T.describe("CombatService : bouclier usé jusqu'à casser", function()
		T.it("annonce la casse aux autres clients, même quand le serveur l'a déjà comptée", function()
			for _, late in { 0, 3, 12 } do
				local server = newServer()
				local a = server.join("a", "Novice", 0)
				local config = server.CombatConfig
				local stats = config.TUNING.shield
				a.send(config.ACTION_SHIELD, config.SHIELD_UP)
				local up = a.model.attributes.CombatShield
				T.expect(string.find(up, ":up:"), "levé : " .. tostring(up))
				server.now += (stats.max / stats.holdDrain + late) * TICK
				a.send(config.ACTION_SHIELD, config.SHIELD_BREAK)
				local broken = a.model.attributes.CombatShield
				local ticks = tonumber(string.match(broken, ":break:([%d%.]+)$"))
				T.expect(ticks, "cassé, message en retard de " .. late .. " ticks : " .. tostring(broken))
				T.expect(math.abs(ticks - (stats.breakStun - late)) < 1.5, "étourdissement restant : " .. ticks)
				a.send(config.ACTION_SHIELD, config.SHIELD_BREAK)
				T.expectEqual(a.model.attributes.CombatShield, broken, "annoncé une seule fois")
			end
		end)
	end)
end
