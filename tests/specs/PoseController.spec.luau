-- Vérifie ce qu'un client affiche d'un autre combattant (Client.PoseController), d'après les seules annonces du serveur :
-- coup joué à l'heure de son annonce, charge puis coup d'un même geste, attaque de remontée, coup interrompu, corps
-- incomplet. Le moteur est simulé : une horloge, un modèle articulé et ses attributs.
return function(T, Loader)
	local TICK = 1 / 60

	-- Cette méthode permet de monter une scène avec un seul combattant distant lorsqu'un test veut voir ce qu'il affiche.
	-- `hook` : mouvement du bassin d'un combattant pendu à un hameçon (Client.HookedPrey).
	-- `holder` : attributs d'un teneur placé devant lui, à sa distance de maintien, tourné vers +X.
	local function scene(missing: { [string]: boolean }?, hook: CFrame?, holder: { [string]: any }?)
		local clock = 100
		local step
		local draws = {}
		local parts = {}
		local holding
		local signal = { Connect = function() end }
		local loader
		loader = Loader.new({
			Players = { LocalPlayer = {} },
			UserInputService = {},
			AssetService = {},
			Workspace = {},
			RunService = {
				PreSimulation = {
					Connect = function(_, callback)
						step = callback
					end,
				},
				BindToRenderStep = function(_, _, priority, callback)
					table.insert(draws, { priority = priority, callback = callback })
					table.sort(draws, function(a, b)
						return a.priority < b.priority
					end)
				end,
				IsStudio = function()
					return false
				end,
			},
			CollectionService = {},
		}, {
			os = {
				clock = function()
					return clock
				end,
			},
			script = {},
		})
		local client = loader.game:GetService("StarterPlayer").StarterPlayerScripts.Client
		loader.globals.script.Parent = client
		local BodyPose = loader:require("src/shared/Combat/BodyPose")
		local CombatConfig = loader:require("src/shared/CombatConfig")
		local MoveAnimation = loader:require("src/shared/Combat/MoveAnimation")
		local novice = loader:require("src/shared/Characters").Novice
		local kit = novice.moves

		local attributes, joints, listeners = {}, {}, {}
		local function joint(name: string)
			local instance = { Name = name, C0 = CFrame.new(), Transform = CFrame.new(), applied = CFrame.new() }
			function instance.IsA(_, class: string)
				return class == "Motor6D"
			end
			joints[name] = instance
			return instance
		end
		-- Cette méthode permet de lire ce que montre une articulation : son `C0`, suivi aussitôt, puis le `Transform` du dernier pas de
		-- simulation. Écrit entre deux, celui-ci ne se voit pas encore.
		local function shownAt(name: string): CFrame
			return joints[name].C0 * joints[name].applied
		end
		local present = {}
		for _, name in CombatConfig.JOINTS do
			if not (missing and missing[name]) then
				table.insert(present, joint(name))
			end
		end
		local model = {
			GetAttribute = function(_, name: string)
				return attributes[name]
			end,
			GetDescendants = function()
				return present
			end,
			DescendantAdded = {
				Connect = function(_, listener)
					table.insert(listeners, listener)
				end,
			},
			FindFirstChild = function(_, name: string)
				return parts[name]
			end,
			AncestryChanged = signal,
		}
		loader.services.CollectionService.GetTagged = function()
			local root = parts.HumanoidRootPart
			if not holder or not root then
				return { model }
			end
			holding = holding
				or {
					root = {
						IsA = function()
							return true
						end,
						CFrame = CFrame.Angles(0, -math.pi / 2, 0),
						Position = root.Position - Vector3.new(kit.Grab.holdDistance, 0, 0),
						AssemblyLinearVelocity = Vector3.new(),
					},
					bone = {
						Name = "Root",
						C0 = CFrame.new(),
						Transform = CFrame.new(),
						IsA = function(_, class: string)
							return class == "Motor6D"
						end,
					},
					GetAttribute = function(_, name: string)
						return if name == "RootHeight" then holder[name] or 3 else holder[name]
					end,
					GetDescendants = function()
						return { holding.bone }
					end,
					DescendantAdded = signal,
					AncestryChanged = signal,
					FindFirstChild = function(_, name: string)
						return if name == "HumanoidRootPart" then holding.root else nil
					end,
				}
			return { holding, model }
		end
		if hook then
			loader:require("src/client/HookedPrey").rootOf = function()
				return hook
			end
		end
		loader:require("src/client/PoseController").start(loader:require("src/shared/Stages").Main)

		local self = { attributes = attributes, kit = kit }
		-- Cette méthode permet de faire passer le pas de simulation d'une image lorsqu'un test regarde ce qu'il laisse : l'Animator y
		-- remet chaque articulation au repos (ou à `under`), comme en jeu. `throttled` : ralenti par le moteur, il n'écrit rien.
		function self.simulate(under: CFrame?, throttled: boolean?)
			for _, each in joints do
				each.Transform = if throttled then each.Transform else under or CFrame.new()
			end
			step(TICK)
			for _, each in joints do
				each.applied = each.Transform
			end
		end
		-- Cette méthode permet de faire passer des images à 60 par seconde lorsqu'un test avance. Lu ensuite, le corps est celui de la
		-- dernière image dessinée.
		function self.advance(ticks: number)
			for _ = 1, ticks do
				self.simulate()
				for _, each in draws do
					each.callback(TICK)
				end
				clock += TICK
			end
		end
		-- Cette méthode permet de poser le combattant à une hauteur au-dessus du sol du stage lorsqu'un test en dépend.
		function self.place(height: number)
			local ground = loader:require("src/shared/Stages").Main.platforms[1].rect
			local rootHeight = 3
			attributes[loader:require("src/shared/MovementConfig").ROOT_HEIGHT_ATTRIBUTE] = rootHeight
			parts.HumanoidRootPart = {
				IsA = function()
					return true
				end,
				Position = Vector3.new((ground.left + ground.right) / 2, ground.top + rootHeight + height, 0),
				CFrame = CFrame.Angles(0, -math.pi / 2, 0),
				AssemblyLinearVelocity = Vector3.new(),
			}
		end
		function self.arrive(name: string)
			local added = joint(name)
			for _, listener in listeners do
				listener(added)
			end
		end
		-- Cette méthode permet de donner l'écart (degrés) entre l'image affichée et un tick d'un coup du kit.
		function self.gap(slot: string, tick: number, charge: number?, charging: boolean?, airborne: boolean?): number
			local animation = MoveAnimation.pick(kit[slot].animation, { air = airborne == true })
			local worst = 0
			for name, wanted in BodyPose.solve(MoveAnimation.sample(animation, tick, charge, charging), animation.legs) do
				local shown = shownAt(name)
				local _, _, _, xx, _, _, _, yy, _, _, _, zz = (shown:Inverse() * wanted):GetComponents()
				worst = math.max(worst, math.deg(math.acos(math.clamp((xx + yy + zz - 1) / 2, -1, 1))))
			end
			return worst
		end
		-- Cette méthode permet de donner l'écart (degrés) entre l'image affichée et un tick du geste d'un état.
		function self.stateGap(state: string, tick: number, flags: { [string]: boolean }?): number
			local animation = MoveAnimation.pick(novice.animations[state], flags or {})
			local worst = 0
			for name, wanted in BodyPose.solve(MoveAnimation.sample(animation, tick), animation.legs) do
				local _, _, _, xx, _, _, _, yy, _, _, _, zz = (shownAt(name):Inverse() * wanted):GetComponents()
				worst = math.max(worst, math.deg(math.acos(math.clamp((xx + yy + zz - 1) / 2, -1, 1))))
			end
			return worst
		end
		-- Cette méthode permet de faire voler le combattant à une vitesse et une hauteur données.
		function self.fly(vx: number, height: number)
			self.place(height)
			parts.HumanoidRootPart.AssemblyLinearVelocity = Vector3.new(vx, 0, 0)
		end
		-- Cette méthode permet de lire le mouvement du bassin affiché lorsqu'un test le compare.
		function self.pelvis(): CFrame
			return shownAt("Root")
		end
		-- Cette méthode permet de déplacer le corps affiché de `dx`, `dy` studs par tick lorsqu'un test le fait partir, vitesse
		-- montrée comprise. `still` : décalé pendant une pause, il n'en montre pas.
		function self.drift(dx: number, dy: number, ticks: number, still: boolean?)
			for _ = 1, ticks do
				local root = parts.HumanoidRootPart
				root.AssemblyLinearVelocity = if still then Vector3.new() else Vector3.new(dx, dy, 0) / TICK
				root.Position += Vector3.new(dx, dy, 0)
				self.advance(1)
			end
		end
		-- Cette méthode permet de déplacer le corps affiché avant la prochaine image, sans en dessiner une.
		function self.shift(dx: number, dy: number)
			parts.HumanoidRootPart.Position += Vector3.new(dx, dy, 0)
		end
		-- Cette méthode permet de faire tomber le corps affiché à `speed` studs/s pendant `ticks` ticks, vitesse montrée comprise.
		function self.fall(speed: number, ticks: number)
			for _ = 1, ticks do
				local root = parts.HumanoidRootPart
				root.AssemblyLinearVelocity = Vector3.new(0, -speed, 0)
				root.Position -= Vector3.new(0, speed * TICK, 0)
				self.advance(1)
			end
		end
		-- Cette méthode permet de porter le corps affiché à une hauteur lorsqu'un test rejoue ce que montre le réseau. Retourne la
		-- hauteur de son point le plus bas à l'image dessinée.
		function self.glide(height: number, vy: number): number
			local root = parts.HumanoidRootPart
			local ground = loader:require("src/shared/Stages").Main.platforms[1].rect
			root.Position = Vector3.new(root.Position.X, ground.top + 3 + height, 0)
			root.AssemblyLinearVelocity = Vector3.new(0, vy, 0)
			self.advance(1)
			return height + BodyPose.lowestBody(self.pose())
		end
		-- Cette méthode permet de tourner le modèle lorsqu'un test le fait se retourner.
		function self.face(side: number)
			parts.HumanoidRootPart.CFrame = CFrame.Angles(0, -side * math.pi / 2, 0)
		end
		-- Cette méthode permet de tourner le modèle du teneur lorsqu'un test le fait se retourner.
		function self.turnHolder(side: number)
			holding.root.CFrame = CFrame.Angles(0, -side * math.pi / 2, 0)
		end
		-- Cette méthode permet de retenir l'image affichée lorsqu'un test la compare à la suivante (`jump`, en degrés).
		function self.pose(): { [string]: CFrame }
			local shown = {}
			for name in joints do
				shown[name] = shownAt(name)
			end
			return shown
		end
		function self.jump(before: { [string]: CFrame }): number
			local worst = 0
			for name in joints do
				local _, _, _, xx, _, _, _, yy, _, _, _, zz = (before[name]:Inverse() * shownAt(name)):GetComponents()
				worst = math.max(worst, math.deg(math.acos(math.clamp((xx + yy + zz - 1) / 2, -1, 1))))
			end
			return worst
		end
		function self.rest(): number
			local worst = 0
			for name in joints do
				local _, _, _, xx, _, _, _, yy, _, _, _, zz = shownAt(name):GetComponents()
				worst = math.max(worst, math.deg(math.acos(math.clamp((xx + yy + zz - 1) / 2, -1, 1))))
			end
			return worst
		end
		return self
	end

	T.describe("PoseController : combattant distant", function()
		T.it("joue un coup au tick de son annonce, puis rend le corps à l'animation de fond", function()
			local s = scene()
			s.advance(5)
			s.attributes.CombatMove = "1:TiltForward"
			s.advance(15)
			T.expect(s.gap("TiltForward", 15) < 0.5, "frappe au 15e tick : " .. s.gap("TiltForward", 15))
			s.advance(30)
			T.expect(s.rest() < 0.5, "retour au repos : " .. s.rest())
		end)

		T.it("montre le coup dès l'image de son annonce, et le garde quand l'Animator repasse (issue #163)", function()
			local s = scene()
			s.advance(5)
			s.attributes.CombatMove = "1:TiltForward"
			s.advance(15)
			local shown = s.pose()
			T.expect(s.gap("TiltForward", 15) < 0.5, "image dessinée : " .. s.gap("TiltForward", 15))
			-- Plusieurs pas de simulation avant l'image suivante (fenêtre en arrière-plan)
			for step = 1, 3 do
				s.simulate(CFrame.Angles(0.5, 0, 0))
				T.expect(s.jump(shown) < 0.1, string.format("pas %d : pose de l'Animator visible", step))
			end
		end)

		T.it(
			"rend le corps à ce que l'Animator a écrit pendant le coup, pas à sa propre image (issue #163)",
			function()
				for _, throttled in { false, true } do
					local s = scene()
					s.advance(5)
					s.attributes.CombatMove = "1:TiltForward"
					s.advance(20)
					s.attributes.CombatMove = ""
					for _ = 1, 30 do
						s.advance(1)
						s.simulate(nil, throttled)
					end
					T.expect(s.rest() < 0.5, "repos retrouvé : " .. s.rest())
				end
			end
		)

		T.it("fige le coup à chaque impact annoncé, un par coup d'un coup multiple (issue #78)", function()
			local s = scene()
			-- Un arrêt d'avant le coup ne compte pas
			s.attributes.CombatFreeze = "1:9"
			s.advance(5)
			s.attributes.CombatMove = "2:AirDown"
			s.advance(10)
			T.expect(s.gap("AirDown", 10) < 0.5, "premier coup : " .. s.gap("AirDown", 10))
			for index = 0, 7 do
				local tick = 10 + 3 * index
				s.attributes.CombatFreeze = (3 + index) .. ":6"
				s.advance(4)
				T.expect(s.gap("AirDown", tick) < 25, "figé au tick " .. tick)
				-- Deux images de plus de pause, puis les trois qui mènent au coup suivant
				s.advance(if index < 7 then 5 else 2)
			end
			s.advance(4)
			T.expect(s.rest() > 0.5, "il joue encore, 48 ticks plus tard que sans toucher")
			s.advance(12)
			T.expect(s.rest() < 0.5, "puis il finit")
		end)

		T.it("ne fige pas moins un coup déjà figé, et reprend où il en était", function()
			local s = scene()
			s.advance(5)
			s.attributes.CombatMove = "1:TiltForward"
			s.advance(11)
			s.attributes.CombatFreeze = "2:9"
			s.advance(4)
			s.attributes.CombatFreeze = "3:2"
			s.advance(5)
			T.expect(s.gap("TiltForward", 11) < 4, "encore figé : " .. s.gap("TiltForward", 11))
			s.advance(6)
			T.expect(s.gap("TiltForward", 17) < 6, "reparti : " .. s.gap("TiltForward", 17))
		end)

		T.it("enchaîne la charge et le coup sans coupure", function()
			local s = scene()
			s.advance(5)
			s.attributes.CombatMove = "1:SmashForward:Charge"
			s.advance(31)
			T.expect(s.gap("SmashForward", 30, 30, true) < 0.5, "charge : " .. s.gap("SmashForward", 30, 30, true))
			s.attributes.CombatMove = "2:SmashForward"
			s.advance(1)
			T.expect(s.gap("SmashForward", 32, 31) < 0.5, "départ : " .. s.gap("SmashForward", 32, 31))
			s.advance(15)
			T.expect(s.gap("SmashForward", 47, 31) < 0.5, "frappe : " .. s.gap("SmashForward", 47, 31))
		end)

		T.it("joue l'attaque de remontée à l'heure, même annoncée avant la fin de la remontée", function()
			local s = scene()
			s.advance(5)
			s.attributes.CombatLedge = nil
			local ledge = Loader.new():require("src/shared/LedgeConfig")
			s.attributes[ledge.ATTRIBUTE] = "1:" .. ledge.Kinds.Attack .. ":20:"
			s.advance(17)
			T.expect(s.rest() > 30, "pose de remontée affichée")
			s.attributes.CombatMove = "1:LedgeAttack"
			s.advance(5)
			T.expect(s.gap("LedgeAttack", 5) < 0.5, "frappe au 5e tick : " .. s.gap("LedgeAttack", 5))
		end)

		T.it(
			"joue un coup utilisable partout au sol ou en l'air, et passe de l'un à l'autre à l'atterrissage",
			function()
				local s = scene()
				s.place(0)
				s.advance(5)
				s.attributes.CombatMove = "1:SpecialNeutral"
				s.advance(15)
				T.expect(s.gap("SpecialNeutral", 15) < 0.5, "au sol : " .. s.gap("SpecialNeutral", 15))
				s.advance(40)
				s.place(5)
				s.attributes.CombatMove = "2:SpecialNeutral"
				s.advance(10)
				local aloft = s.gap("SpecialNeutral", 10, nil, nil, true)
				T.expect(aloft < 0.5, "en l'air : " .. aloft)
				s.place(0)
				s.advance(1)
				T.expect(s.gap("SpecialNeutral", 11) > 1, "l'atterrissage passe par un fondu")
				s.advance(4)
				T.expect(s.gap("SpecialNeutral", 15) < 0.5, "posé, au tick du tir : " .. s.gap("SpecialNeutral", 15))
			end
		)

		T.it("montre le maintien dès la saisie, sans attendre la fin de son coup", function()
			local s = scene()
			s.place(0)
			s.advance(5)
			s.attributes.CombatMove = "1:Grab"
			s.advance(8)
			s.attributes.CombatGrab = "2:Hold"
			s.advance(4)
			T.expect(s.stateGap("Hold", 4) < 0.5, "maintien : " .. s.stateGap("Hold", 4))
			s.attributes.CombatGrab = ""
			s.advance(1)
			T.expect(s.stateGap("Hold", 5) > 5, "lâchée : il recule")
			s.advance(30)
			T.expect(s.rest() < 0.5, "puis rend la main : " .. s.rest())
		end)

		T.it("pend à l'hameçon de celui qui le tient, plutôt que son geste de cible tenue", function()
			local hook = CFrame.new(0, 1, 0) * CFrame.Angles(0.4, 0, 0)
			local s = scene(nil, hook)
			s.place(0)
			s.attributes.CombatGrab = "1:Held"
			s.advance(20)
			T.expect((s.pelvis().Position - hook.Position).Magnitude < 0.01, "le bassin suit l'hameçon")
			s.attributes.CombatGrab = ""
			s.advance(40)
			T.expect(s.rest() < 0.5, "puis il revient : " .. s.rest())
		end)

		T.it("distingue la roulade avant de l'arrière au demi-tour du modèle, malgré l'élan d'avant", function()
			local s = scene()
			s.place(0)
			s.fly(20, 0)
			s.advance(20)
			s.attributes.CombatMove = "1:DodgeRoll"
			s.advance(12)
			T.expect(s.gap("DodgeRoll", 12) < 0.5, "arrière, élan vers l'avant : " .. s.gap("DodgeRoll", 12))
			s.advance(40)
			s.attributes.CombatMove = "2:DodgeRoll"
			s.advance(2)
			s.face(-1)
			s.advance(10)
			T.expect(s.gap("DodgeRoll", 12) > 20, "avant : ce n'est pas la roulade arrière")
		end)

		T.it(
			"ne retourne pas une projection arrière quand le modèle fait demi-tour, un peu avant ou après elle",
			function()
				-- Cette méthode permet de jouer la projection d'un autre joueur dont le modèle se retourne au tick donné : où regarde le bassin.
				local function looks(turnAt: number?): { number }
					local s = scene()
					s.place(0)
					s.advance(30)
					s.attributes.CombatMove = "1:ThrowBack"
					local seen = {}
					for tick = 1, 60 do
						if tick == turnAt then
							s.face(-1)
						end
						s.advance(1)
						local root =
							CFrame.Angles(0, if turnAt and tick >= turnAt then math.pi / 2 else -math.pi / 2, 0)
						table.insert(seen, (root * s.pelvis()).LookVector.X)
					end
					return seen
				end
				local still = looks(nil)
				T.expect(still[60] < -0.7, "il finit tourné vers sa cible")
				for _, turnAt in { 43, 46, 51 } do
					for tick, look in looks(turnAt) do
						T.expectNear(look, still[tick], 0.02, "demi-tour au tick " .. turnAt .. ", image " .. tick)
					end
				end
			end
		)

		T.it("fond deux petits coups enchaînés l'un dans l'autre", function()
			local s = scene()
			s.place(0)
			s.attributes.CombatGrab = "1:Hold"
			s.advance(10)
			s.attributes.CombatMove = "2:Pummel"
			s.advance(8)
			local before = s.pose()
			s.attributes.CombatMove = "3:Pummel"
			s.advance(1)
			local jump = s.jump(before)
			T.expect(jump < 75, "pas de saut de pose : " .. jump)
		end)

		T.it("reçoit une esquive posée à quelques centièmes du sol", function()
			local s = scene()
			s.place(4)
			s.attributes.CombatMove = "1:AirDodge"
			s.advance(12)
			s.place(0.04)
			s.advance(4)
			T.expect(s.stateGap("DodgeLand", 4) < 0.5, "réception : " .. s.stateGap("DodgeLand", 4))
		end)

		T.it("montre un coup bloqué quand la réserve change bouclier levé", function()
			local s = scene()
			s.place(0)
			s.attributes.CombatShield = "1:up:50"
			s.advance(12)
			T.expect(s.stateGap("Shield", 12) < 0.5, "bouclier : " .. s.stateGap("Shield", 12))
			s.attributes.CombatShield = "2:up:38"
			s.advance(2)
			T.expect(s.stateGap("ShieldStun", 2) < 0.5, "repoussé : " .. s.stateGap("ShieldStun", 2))
			s.advance(30)
			T.expect(s.stateGap("Shield", 1) < 8, "bouclier encore levé")
		end)

		T.it(
			"montre toujours un coup reçu de face, quels que soient son regard et son élan d'avant (issue #130)",
			function()
				-- Élan affiché à l'annonce, puis éjection (studs par tick) : le regard annoncé lui est opposé
				for _, case in { { 0, 0.5 }, { 0, -0.5 }, { 0.4, -0.5 }, { -0.4, 0.5 } } do
					local s = scene()
					s.place(6)
					s.advance(5)
					s.attributes.CombatFreeze = "1:5"
					s.attributes.CombatStun = "2:25:" .. -math.sign(case[2])
					s.drift(case[1], 0, 6)
					s.drift(0, 0, 5)
					s.drift(case[2], 0, 6)
					local gap = s.stateGap("Tumble", 11, { air = true })
					T.expect(gap < 6, string.format("élan %.1f, éjection %.1f : %.1f", case[1], case[2], gap))
				end
			end
		)

		T.it("fait partir la culbute quand le corps affiché part, même longtemps après l'annonce", function()
			for _, late in { 0, 13 } do
				local s = scene()
				s.place(0)
				s.advance(5)
				s.attributes.CombatFreeze = "1:10"
				s.attributes.CombatDown = "3:Tumble:0"
				s.attributes.CombatStun = "2:40"
				s.advance(11 + late)
				local held = s.stateGap("Stunned", 11, { heavy = true })
				T.expect(held < 0.5, "figé jusqu'au départ, retard " .. late .. " : " .. held)
				s.drift(-0.6, 0.4, 20)
				local gap = s.stateGap("Tumble", 30, { heavy = true, air = true })
				T.expect(gap < 12, "en vol, retard " .. late .. " : " .. gap)
				-- Étourdissement fini, il culbute encore ; reparti par un saut, il est libre
				s.drift(-0.3, 0.05, 40)
				T.expect(s.rest() > 20, "culbute encore : " .. s.rest())
				s.attributes.CombatDown = ""
				s.advance(20)
				T.expect(s.rest() < 0.5, "puis libre : " .. s.rest())
			end
		end)

		T.it("ne prend pas pour son éjection le décalage d'une cible pendant la pause (issue #105)", function()
			-- Frappé de face, il se décale vers l'attaquant (en quatre images affichées), puis part à l'opposé
			local s = scene()
			s.place(6)
			s.advance(5)
			s.attributes.CombatFreeze = "1:9"
			s.attributes.CombatStun = "2:35"
			s.advance(12)
			s.drift(0.55, 0, 4, true)
			s.advance(4)
			local held = s.stateGap("Tumble", 10, { air = true })
			T.expect(held < 0.5, "encore sur l'impact : " .. held)
			s.drift(-0.5, 0.08, 8)
			local gap = s.stateGap("Tumble", 17, { air = true })
			T.expect(gap < 8, "parti en arrière, de face : " .. gap)
		end)

		T.it("lit l'éjection, pas le décalage, quand les deux s'affichent à la même image (issue #105)", function()
			-- Décalé au dernier tick de la pause vers l'attaquant, et déjà parti à l'opposé
			local s = scene()
			s.place(6)
			s.advance(5)
			s.attributes.CombatFreeze = "1:9"
			s.attributes.CombatStun = "2:35"
			s.advance(12)
			s.shift(Loader.new():require("src/shared/CombatConfig").PAUSE.nudgeDistance, 0)
			s.drift(-0.5, 0.08, 8)
			local gap = s.stateGap("Tumble", 17, { air = true })
			T.expect(gap < 8, "parti en arrière, de face : " .. gap)
		end)

		T.it("n'inverse pas le sens d'un coup presque vertical sur un tremblement du réseau", function()
			-- L'éjection monte, son corps affiché recule d'abord d'un rien
			local s = scene()
			s.place(3)
			s.advance(5)
			s.attributes.CombatFreeze = "1:3"
			s.attributes.CombatStun = "2:18:-1"
			s.advance(5)
			s.drift(-0.06, 0.15, 1)
			s.drift(0.03, 0.25, 8)
			local gap = s.stateGap("Tumble", 12, { air = true })
			T.expect(gap < 6, "de face : " .. gap)
		end)

		T.it(
			"projetée derrière, la cible tenue part de là où elle est quand son modèle se retourne (issue #130)",
			function()
				local holder = { CombatMove = "1:ThrowBack" }
				local s = scene(nil, nil, holder)
				s.place(0)
				s.face(-1)
				s.attributes.CombatGrab = "1:Held"
				-- Jusqu'au bout des tours : elle est au-dessus et derrière lui
				s.advance(45)
				-- Avance du bassin dans le monde, vers +X : le regard décide de son sens
				local before = s.pelvis().Position.Z
				T.expect(before < -0.5, "tirée vers son teneur : " .. before)
				s.face(1)
				holder.CombatMove = ""
				s.attributes.CombatGrab = ""
				s.attributes.CombatFreeze = "2:0"
				s.attributes.CombatDown = "3:Tumble:0"
				s.attributes.CombatStun = "4:50:1"
				s.advance(1)
				local after = -s.pelvis().Position.Z
				T.expect(math.abs(after - before) < 0.3, string.format("sans saut : %.2f puis %.2f", before, after))
			end
		)

		T.it(
			"garde la cible dans les mains du lanceur qui se retourne, jusqu'à l'arrivée de son éjection",
			function()
				local holder = { CombatMove = "1:ThrowBack" }
				local s = scene(nil, nil, holder)
				s.place(0)
				s.face(-1)
				s.attributes.CombatGrab = "1:Held"
				s.advance(45)
				local before = s.pelvis()
				-- Il fait demi-tour ; le message du serveur arrive une dizaine d'images après
				s.turnHolder(-1)
				for tick = 1, 12 do
					s.advance(1)
					local moved = (s.pelvis().Position - before.Position).Magnitude
					T.expect(moved < 0.3, string.format("image %d : sortie de ses mains de %.2f", tick, moved))
				end
			end
		)

		T.it(
			"dessine la cible dans les mains du lanceur, même vue encore là où elle a été attrapée (issue #133)",
			function()
				-- Cette méthode permet de jouer une projection arrière vue par un tiers lorsque la cible est affichée `late` studs trop loin.
				-- Rend l'avance de son bassin dans le monde à chaque image.
				local function watch(late: number, turned: boolean): { Vector3 }
					local s = scene(nil, nil, { CombatMove = "1:ThrowBack" })
					s.place(0)
					s.face(-1)
					s.attributes.CombatGrab = "1:Held"
					s.advance(1)
					s.shift(late, 0)
					if turned then
						-- Son modèle montre encore le regard d'avant la saisie
						s.turnHolder(-1)
					end
					local seen = {}
					for tick = 2, 45 do
						s.advance(1)
						local at = s.pelvis().Position
						seen[tick] = Vector3.new(late + at.Z, at.Y, 0)
					end
					return seen
				end
				local wanted = watch(0, false)
				for name, seen in { ["en retard"] = watch(2, false), ["lanceur vu de dos"] = watch(2, true) } do
					for tick, at in seen do
						local gap = (at - wanted[tick]).Magnitude
						T.expect(
							gap < 0.05,
							string.format("%s, image %d : %.2f studs hors de ses mains", name, tick, gap)
						)
					end
				end
			end
		)

		T.it(
			"ne ramène pas dans les mains du lanceur une cible qui s'envole avant l'annonce de sa fin de prise",
			function()
				local s = scene(nil, nil, { CombatMove = "1:ThrowBack" })
				s.place(0)
				s.face(-1)
				s.attributes.CombatGrab = "1:Held"
				s.advance(45)
				-- Le dernier pas compte : le bassin suit sa racine au lieu de rester entre les mains
				s.drift(-0.8, 0.4, 3)
				local before = s.pelvis().Position
				s.drift(-0.8, 0.4, 1)
				local moved = Vector3.new(-0.8, 0.4, 0)
					+ Vector3.new(s.pelvis().Position.Z - before.Z, s.pelvis().Position.Y - before.Y, 0)
				T.expect(moved.Magnitude > 0.2, "elle suit son éjection : " .. moved.Magnitude)
			end
		)

		T.it("montre l'impact d'un coup reçu pendant qu'il se redresse d'une culbute", function()
			local s = scene()
			s.place(0)
			s.advance(5)
			s.attributes.CombatFreeze = "1:4"
			s.attributes.CombatDown = "2:Tumble:0"
			s.attributes.CombatStun = "3:24:-1"
			s.advance(5)
			s.drift(0.5, 0.5, 26)
			-- Libre : son corps met 14 ticks à quitter la culbute, un second coup arrive au quatrième
			s.attributes.CombatDown = ""
			s.advance(4)
			T.expect(s.rest() > 20, "se redresse encore : " .. s.rest())
			s.attributes.CombatFreeze = "4:8"
			s.attributes.CombatStun = "5:30:-1"
			s.advance(2)
			local gap = s.stateGap("Tumble", 2, { air = true })
			T.expect(gap < 1, "sur l'impact dès la deuxième image : " .. gap)
		end)

		T.it("ne cache pas ce qu'il fait après l'étourdissement, même si son corps affiché vole encore", function()
			local s = scene()
			s.place(6)
			s.advance(5)
			s.attributes.CombatFreeze = "1:4"
			s.attributes.CombatStun = "2:20"
			s.advance(17)
			s.drift(-0.5, 0.3, 5)
			s.attributes.CombatMove = "3:AirForward"
			s.drift(-0.5, 0, 8)
			T.expect(s.gap("AirForward", 8) < 0.5, "coup aérien : " .. s.gap("AirForward", 8))
		end)

		T.it("montre la récupération annoncée d'un coup aérien, une fois posé, et rien sans annonce", function()
			local s = scene()
			s.place(4)
			s.advance(5)
			s.attributes.CombatMove = "1:AirForward"
			s.advance(6)
			s.place(0)
			s.attributes.CombatMove = ""
			s.advance(6)
			T.expect(s.rest() < 0.5, "atterrissage ordinaire : " .. s.rest())
			s.place(4)
			s.attributes.CombatMove = "2:AirForward"
			s.advance(8)
			s.attributes.CombatLanding = "3:20"
			s.attributes.CombatMove = ""
			s.advance(4)
			s.place(0)
			s.advance(4)
			T.expect(s.rest() > 5, "récupération montrée : " .. s.rest())
			s.advance(24)
			T.expect(s.rest() < 0.5, "finie : " .. s.rest())
			s.attributes.CombatLanding = "4:20"
			s.advance(4)
			T.expect(s.rest() > 5, "récupération montrée : " .. s.rest())
			s.attributes.CombatLanding = "5:0"
			s.advance(6)
			T.expect(s.rest() < 0.5, "écourtée au bord : " .. s.rest())
		end)

		T.it(
			"montre une esquive lancée au ras du sol, sa réception, et rien après une esquive finie en l'air",
			function()
				local s = scene()
				s.place(0)
				s.advance(5)
				s.attributes.CombatMove = "1:AirDodge"
				s.advance(2)
				s.place(4)
				s.advance(8)
				T.expect(s.stateGap("AirDodge", 10) < 0.5, "esquive : " .. s.stateGap("AirDodge", 10))
				s.place(0)
				s.advance(4)
				T.expect(s.stateGap("DodgeLand", 4) < 0.5, "réception : " .. s.stateGap("DodgeLand", 4))
				s.advance(30)
				s.place(8)
				s.attributes.CombatMove = "2:AirDodge"
				s.advance(75)
				s.place(0)
				s.advance(4)
				T.expect(s.rest() < 0.5, "réception ordinaire, longtemps après : " .. s.rest())
			end
		)

		T.it(
			"ne montre pas de récupération quand un coup ou le rebord met fin à une prise ou à une chute impuissante",
			function()
				local s = scene()
				s.place(0)
				s.attributes.CombatGrab = "1:Held"
				s.advance(10)
				s.attributes.CombatGrab = ""
				s.attributes.CombatStun = "2:10"
				s.advance(30)
				T.expect(s.rest() < 0.5, "projeté, puis libre : " .. s.rest())
				s.place(8)
				s.attributes.CombatHelpless = true
				s.advance(10)
				s.attributes.CombatHelpless = nil
				s.attributes.CombatLedge = "3:Climb:0:"
				s.advance(30)
				s.place(0)
				s.attributes.CombatLedge = ""
				s.advance(8)
				T.expect(s.rest() < 0.5, "remonté, puis libre : " .. s.rest())
			end
		)

		T.it("ne reprend pas un coup interrompu par un coup reçu", function()
			local s = scene()
			s.advance(5)
			s.attributes.CombatMove = "1:TiltForward"
			s.advance(12)
			s.attributes.CombatStun = "1:10"
			s.attributes.CombatMove = ""
			s.advance(30)
			T.expect(s.rest() < 0.5, "après l'étourdissement, repos : " .. s.rest())
		end)

		T.it("reste allongé tant que son relevé n'est pas annoncé, même en retard", function()
			local s = scene()
			s.place(0)
			s.advance(5)
			s.attributes.CombatDown = "4:Crash:1"
			s.advance(260)
			T.expect(s.rest() > 60, "couché : " .. s.rest())
			s.attributes.CombatDown = "5:Stand:1"
			s.advance(45)
			T.expect(s.rest() < 0.5, "relevé : " .. s.rest())
		end)

		T.it("ne s'enfonce pas dans le sol quand le réseau fait passer son corps dessous à l'atterrissage", function()
			for _, kind in { "Crash:0", "Crash:1", "Tech:0", "TechForward:0" } do
				local s = scene()
				s.place(0)
				s.advance(5)
				s.attributes.CombatFreeze = "1:4"
				s.attributes.CombatDown = "2:Tumble:0"
				s.attributes.CombatStun = "3:24"
				s.advance(5)
				s.drift(-0.5, 0.5, 24)
				s.fall(40, 10)
				s.attributes.CombatDown = "4:" .. kind
				-- Relevé à deux fenêtres : 2,1 studs sous le sol, puis il y revient ; une image dure deux fois plus que l'autre
				local worst = math.huge
				for _, at in { { 4.5, -45 }, { 3.7, -45 }, { 3, -45 }, { 2.2, -45 }, { 0.8, -45 }, { 0, -45 } } do
					worst = math.min(worst, s.glide(at[1], at[2]))
				end
				for _, at in { { -1, -34 }, { -2.1, -33 }, { -1, 5 }, { -0.3, 4 }, { 0, 0 }, { 0, 0 } } do
					worst = math.min(worst, s.glide(at[1], at[2]))
				end
				T.expect(worst > -0.3, string.format("%s : %.2f stud", kind, worst))
			end
		end)

		T.it("ne rejoue pas à celui qui arrive un relevé déjà fini, mais montre un allongé", function()
			local s = scene()
			s.place(0)
			s.attributes.CombatDown = "7:Stand:0"
			s.advance(4)
			T.expect(s.rest() < 0.5, "debout : " .. s.rest())
			local lying = scene()
			lying.place(0)
			lying.attributes.CombatDown = "7:Crash:1"
			lying.advance(12)
			T.expect(
				lying.stateGap("Downed", 12, { prone = true }) < 3,
				"couché : " .. lying.stateGap("Downed", 12, { prone = true })
			)
		end)

		T.it(
			"se met à plat du côté que le serveur a annoncé, même si la rotation affichée en prévoit un autre",
			function()
				-- Hauteurs de départ différentes : la rotation prévoit tantôt le ventre, tantôt le dos
				for rise = 12, 24, 4 do
					for side = 0, 1 do
						local s = scene()
						s.place(0)
						s.advance(5)
						s.attributes.CombatFreeze = "1:4"
						s.attributes.CombatDown = "2:Tumble:0"
						s.attributes.CombatStun = "3:24"
						s.advance(5)
						s.drift(-0.5, 0.5, rise)
						-- Il finit de tomber chez ce client, à 40 studs/s : l'annonce de l'écrasement est déjà là
						local ticks = math.floor(rise * 0.5 / (40 / 60)) - 3
						s.fall(40, ticks - 8)
						s.attributes.CombatDown = "4:Crash:" .. side
						s.fall(40, 8)
						local gap = s.stateGap("Crash", 1, { prone = side == 1 })
						T.expect(gap < 90, string.format("montée %d, côté %d : %.0f degrés", rise, side, gap))
					end
				end
			end
		)

		T.it("anime une articulation arrivée après le premier affichage", function()
			local s = scene({ RightHip = true, Neck = true })
			s.advance(5)
			s.arrive("RightHip")
			s.arrive("Neck")
			s.attributes.CombatMove = "1:TiltForward"
			s.advance(15)
			T.expect(s.gap("TiltForward", 15) < 0.5, "corps entier : " .. s.gap("TiltForward", 15))
		end)
	end)
end
