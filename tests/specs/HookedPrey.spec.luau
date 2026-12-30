-- Vérifie où pend la proie d'un personnage dessiné (Client.HookedPrey) : au point habituel, au bout du fil pendant une projection arrière
-- (issue #128), et toujours là quand son teneur se retourne, jusqu'à ce qu'elle parte.
return function(T, Loader)
	local HELD_AT = 2

	-- Cette méthode permet de placer un Chud en x = 0 et sa proie devant lui ; rend l'hameçon dans le monde (x, hauteur) pour un dessin.
	local function scene()
		local loader
		local models = {}
		loader = Loader.new({
			CollectionService = {
				GetTagged = function()
					return models
				end,
			},
			RunService = {},
			AssetService = {},
			Workspace = {},
		}, { script = {} })
		loader.globals.script.Parent = loader.game:GetService("StarterPlayer").StarterPlayerScripts.Client
		local MovementConfig = loader:require("src/shared/MovementConfig")
		local Choice = loader:require("src/shared/Drawn/Choice")
		local Characters = loader:require("src/shared/Characters")
		local set = loader:require("src/shared/Drawings").Chud
		-- Cette méthode permet de créer un combattant lorsqu'une scène en a besoin.
		local function model(id: string, x: number, side: number, grab: string)
			local attributes = { CharacterId = id, CombatGrab = grab, [MovementConfig.ROOT_HEIGHT_ATTRIBUTE] = 3 }
			local root = {
				Position = Vector3.new(x, 3, 0),
				CFrame = CFrame.Angles(0, -side * math.pi / 2, 0),
				IsA = function()
					return true
				end,
			}
			local result = { root = root }
			function result.GetAttribute(_, name: string)
				return attributes[name]
			end
			function result.FindFirstChild()
				return root
			end
			table.insert(models, result)
			return result
		end
		local holder = model("Chud", 0, 1, "1:Hold")
		local prey = model("Novice", HELD_AT, -1, "2:Held")
		loader:require("src/client/DrawnMeshes").get = function()
			return {}
		end
		local HookedPrey = loader:require("src/client/HookedPrey")
		local memory = Choice.newMemory()
		local self = { holder = holder, startup = Characters.Chud.moves.ThrowBack.startup }
		-- Cette méthode permet de montrer une image de la projection arrière, le modèle du teneur tourné vers `body`.
		function self.at(tick: number, body: number): (number, number)
			local view = {
				name = "Throw",
				grounded = true,
				moveId = "ThrowBack",
				moveTick = tick,
				charge = 0,
				charging = false,
				riposting = false,
				pummelTick = 0,
				frozen = false,
				hitstun = 0,
				ledgeAttack = false,
				backwards = false,
			}
			local shown = Choice.next(memory, view, set, Characters.Chud.movement)
			-- Le regard du dessin : il se retourne avec lui, quoi que montre le modèle
			local facing = if tick > self.startup then -1 else 1
			holder.root.CFrame = CFrame.Angles(0, -body * math.pi / 2, 0)
			local forward, height = Choice.hookOf(set, shown)
			HookedPrey.setHook(holder, forward * facing, height, Choice.preySide(shown, Characters.Chud.moves) * facing)
			local ahead, up = HookedPrey.hookOf(prey)
			return if ahead then HELD_AT - ahead else math.huge, up
		end
		return self
	end

	T.describe("Proie à l'hameçon", function()
		T.it("tourne au bout du fil, derrière puis devant son teneur", function()
			local s = scene()
			T.expectNear((s.at(5, 1)), 1.74, 0.01, "au point habituel")
			T.expect(s.at(19, 1) < -3, "derrière")
			T.expect(s.at(25, 1) > 3, "devant")
			T.expect(s.at(32, 1) < -3, "derrière")
		end)

		T.it(
			"reste au bout du fil quand il se retourne, avant comme après son modèle, tant qu'elle est tenue",
			function()
				local s = scene()
				local x, height = s.at(s.startup, 1)
				for tick = s.startup + 1, s.startup + 12 do
					for _, body in { 1, -1 } do
						local nowX, nowHeight = s.at(tick, body)
						T.expectNear(nowX, x, 0.01, "image " .. tick)
						T.expectNear(nowHeight, height, 0.01, "image " .. tick)
					end
				end
			end
		)
	end)
end
