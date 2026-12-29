-- Vérifie les accessoires tenus pendant un coup (Shared.Combat.Props) et leur dessin (Client.PropDisplay) : un objet lancé
-- sort de la bouche de celui qui le tire, au bon tick, au sol comme en l'air ; les pièces sont rangées après le coup.
return function(T, Loader)
	local loader = Loader.new()
	local Body = loader:require("tests/lib/Body")
	local BodyPose = loader:require("src/shared/Combat/BodyPose")
	local Characters = loader:require("src/shared/Characters")
	local MoveAnimation = loader:require("src/shared/Combat/MoveAnimation")
	local MovementConfig = loader:require("src/shared/MovementConfig")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Props = loader:require("src/shared/Combat/Props")

	-- Cette méthode permet de donner la place d'un point de l'accessoire dans le monde à un tick d'un coup.
	local function at(move, animation, tick: number, forward: number)
		local prop = Props.get(move.prop)
		local frames = Body.place(BodyPose.solve(MoveAnimation.sample(animation, tick), animation.legs), Body.ROOT)
		for index, joint in Body.JOINTS do
			if joint[2] == prop.limb then
				local scale = Props.scale(prop, tick, Moves.duration(move))
				return (frames[index] * Props.offset(prop, { forward, 0, 0 }, scale)).Position
			end
		end
		error("pièce porteuse inconnue : " .. prop.limb)
	end

	T.describe("Props : lanceur d'un objet", function()
		for id, character in Characters do
			for slot, move in character.moves do
				local prop = Props.get(move.prop)
				local def = move.projectile
				if not prop or not def or not move.animation then
					continue
				end
				local half = def.visual.size[1] / 2
				local speed = def.vx * MovementConfig.TICK_DURATION
				for place, animation in
					{ ["au sol"] = move.animation, ["en l'air"] = MoveAnimation.pick(move.animation, { air = true }) }
				do
					local name = string.format("%s %s %s", id, slot, place)

					if prop.muzzle == 0 then
						T.it(name .. " : l'objet prend la place de celui qu'il tient", function()
							local held = at(move, animation, def.spawnTick - 1, 0)
							T.expect(math.abs(held.X - def.x) <= 0.2, "avance : " .. held.X)
							T.expect(math.abs(held.Y - def.y) <= 0.2, "hauteur : " .. held.Y)
							T.expect(math.abs(held.Z) <= 0.3, "côté : " .. held.Z)
						end)
						continue
					end

					T.it(
						name .. " : l'objet part dans l'axe du tube, et en sort avant que la bouche se lève",
						function()
							for _, tick in { def.spawnTick - 1, def.spawnTick } do
								local muzzle = at(move, animation, tick, prop.muzzle)
								local rear = at(move, animation, tick, -prop.muzzle)
								T.expect(math.abs(muzzle.Y - def.y) <= 0.05, "hauteur de la bouche : " .. muzzle.Y)
								T.expect(math.abs(rear.Y - def.y) <= 0.1, "tube à plat : " .. rear.Y)
								T.expect(math.abs(muzzle.Z - def.visual.side) <= 0.05, "côté : " .. muzzle.Z)
							end
							local out = false
							for age = 1, 6 do
								local muzzle = at(move, animation, def.spawnTick + age - 1, prop.muzzle)
								local x = def.x + speed * age
								out = out or x - half > muzzle.X
								T.expect(x + half > muzzle.X, "l'avant de l'objet dépasse de la bouche")
								if not out then
									T.expect(
										math.abs(muzzle.Y - def.y) <= 0.25,
										"bouche levée trop tôt, âge " .. age
									)
								end
							end
							T.expect(out, "l'objet est sorti du tube en 6 ticks")
						end
					)

					T.it(name .. " : le tube ne traverse pas le sol", function()
						for tick = 1, Moves.duration(move) do
							for _, forward in { -prop.muzzle, prop.muzzle } do
								local y = at(move, animation, tick, forward).Y
								T.expect(y >= 0.4, string.format("tick %d : bout du tube à %.2f", tick, y))
							end
						end
					end)
				end

				if prop.muzzle == 0 then
					continue
				end
				T.it(id .. " " .. slot .. " : chargé jusqu'au tir, flamme au tick du tir", function()
					-- Cette méthode permet de lister les pièces visibles à un tick lorsqu'un test les compare.
					local function visible(tick: number): { [string]: boolean }
						local seen = {}
						for _, placed in Props.layout(prop, tick, Moves.duration(move)) do
							seen[placed.part.name] = placed.visible
						end
						return seen
					end
					local before, shot = visible(def.spawnTick - 1), visible(def.spawnTick)
					T.expect(before.Loaded and not before.Flash, "avant le tir")
					T.expect(shot.Flash and not shot.Loaded, "au tir")
					T.expect(visible(def.spawnTick - 0.4).Loaded, "tick fractionnaire d'un combattant distant")
					T.expect(not visible(Moves.duration(move)).Tube, "rangé à la fin du coup")
				end)
			end
		end
	end)

	T.describe("PropDisplay", function()
		T.it("soude les pièces à la main, les range après le coup, ignore un accessoire inconnu", function()
			local display = Loader.new():require("src/client/PropDisplay")
			local model = Instance.new("Model")
			local hand = Instance.new("Part")
			hand.Name = "RightHand"
			hand.Parent = model
			display.show(model, "GravityCoil", 10, 36)
			T.expectEqual(#hand:GetChildren(), 0, "accessoire dessiné ailleurs")
			display.show(model, "RocketLauncher", 10, 36)
			local tube = hand:FindFirstChild("PropTube")
			T.expect(tube ~= nil and tube.Weld.Part0 == hand and tube.Massless, "tube soudé, sans masse")
			T.expect(hand:FindFirstChild("PropLoaded") ~= nil and not hand:FindFirstChild("PropFlash"), "chargé")
			display.show(model, "RocketLauncher", 15, 36)
			T.expect(hand:FindFirstChild("PropFlash") ~= nil and not hand:FindFirstChild("PropLoaded"), "tiré")
			display.show(model, nil, 0, 0)
			T.expectEqual(#hand:GetChildren(), 0, "rangé")
			display.show(model, "RocketLauncher", 10, 36)
			T.expect(hand:FindFirstChild("PropTube") == tube, "mêmes pièces au coup suivant")
		end)
	end)
end
