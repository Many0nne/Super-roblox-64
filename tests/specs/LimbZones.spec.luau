-- Vérifie les zones de frappe posées sur les membres (issue #164) : chacune suit le membre ou l'accessoire de son geste à chaque tick, à la
-- taille de la référence, et un coup de plus n'a besoin d'aucune boîte écrite à la main.
return function(T, Loader)
	local loader = Loader.new()
	local Characters = loader:require("src/shared/Characters")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local HitValidation = loader:require("src/shared/Combat/HitValidation")
	local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
	local Hurtbox = loader:require("src/shared/Combat/Hurtbox")
	local LimbZones = loader:require("src/shared/Combat/LimbZones")
	local Moves = loader:require("src/shared/Combat/Moves")
	local Reach = loader:require("src/shared/Bots/Reach")
	local ReferenceScale = loader:require("src/shared/ReferenceScale")
	local Stages = loader:require("src/shared/Stages")

	local NOVICE, STAGE = Characters.Novice, Stages.Main

	-- Cette méthode permet de donner le corps d'un personnage à un tick d'un coup.
	local function bodyAt(character, move, tick: number)
		return Hurtbox.bodyAt(character, {
			move = move,
			tick = tick,
			charge = 0,
			charging = false,
			riposting = false,
			flags = { air = move.air },
		})
	end

	T.describe("Zones posées sur les membres", function()
		T.it("chaque coup tiré de la référence porte ses zones sur un membre ou un accessoire", function()
			for id, character in Characters do
				for _, slot in Moves.ORDER do
					local move = character.moves[slot]
					-- Spéciaux : conçus pour ce jeu ; projection arrière : c'est la cible qui frappe
					if move and not move.anywhere and slot ~= "ThrowBack" then
						for index, hitbox in move.hitboxes do
							T.expect(hitbox.limb ~= nil and hitbox.shape == "cube", id .. " " .. slot .. " " .. index)
							T.expectEqual(#hitbox.path, hitbox.to - hitbox.from + 1, id .. " " .. slot)
						end
					end
				end
			end
		end)

		T.it("suit le poing du Direct et le pied de la Percée, tick par tick", function()
			for slot, limb in { GroundNeutral = "RightArm", AirUp = "RightLeg" } do
				local move = NOVICE.moves[slot]
				for _, tick in { move.startup + 1, move.startup + move.active } do
					local index = Moves.activeHitboxes(move, tick)[1]
					local zone = move.hitboxes[index]
					local want = LimbZones.along(bodyAt(NOVICE, move, tick).points[limb], zone.at)
					local x, y = Hitboxes.center(zone, tick)
					T.expectNear(x, want[1], 1e-6, slot .. " " .. tick)
					T.expectNear(y, want[2], 1e-6, slot .. " " .. tick)
				end
			end
		end)

		T.it("a la taille de la référence : poing du Direct, pied du Talon plongeant", function()
			T.expectNear(NOVICE.moves.GroundNeutral.hitboxes[1].radius, ReferenceScale.length(80), 1e-6)
			T.expectNear(NOVICE.moves.AirDown.hitboxes[1].radius, ReferenceScale.length(175), 1e-6)
		end)

		T.it("pose les zones d'un coup de plus sans place écrite : un membre, une taille", function()
			local character = table.clone(NOVICE)
			local move = table.clone(NOVICE.moves.GroundNeutral)
			move.hitboxes = { { shape = "cube", x = 0, y = 0, radius = 0.9, limb = "Arm" } }
			character.moves = { GroundNeutral = move }
			LimbZones.settle(character)
			local zone = move.hitboxes[1]
			T.expectEqual(zone.from, move.startup + 1, "toute sa fenêtre")
			local hand = bodyAt(NOVICE, NOVICE.moves.GroundNeutral, zone.from).points.RightArm[3]
			T.expectNear(zone.x, hand[1], 1e-6, "sur la main")
		end)

		T.it("place un point du membre : épaule, coude, main, et entre deux", function()
			local arm = { { 0, 4 }, { 1, 4 }, { 1, 3 } }
			for at, want in
				{
					[0] = { 0, 4 },
					[0.5] = { 0.5, 4 },
					[1] = { 1, 4 },
					[1.5] = { 1, 3.5 },
					[2] = { 1, 3 },
					[3] = { 1, 3 },
				}
			do
				local point = LimbZones.along(arm, at)
				T.expectNear(point[1], want[1], 1e-6, "place " .. at)
				T.expectNear(point[2], want[2], 1e-6, "place " .. at)
			end
		end)

		T.it("ce qui touche chez celui qui vise est accepté par le serveur, même décalé de 12 ticks", function()
			for id, character in Characters do
				for _, slot in Moves.ORDER do
					local move = character.moves[slot]
					if not move or not Moves.strikes(move) or Moves.THROWS[slot] then
						continue
					end
					local hurtbox = Hitboxes.hurtbox(character.hurtboxes, nil, -1)
					for tick = move.startup + 1, move.startup + move.active do
						local state = Fighter.newState(0, 0, 1, character, STAGE)
						state.moveId, state.moveTick = slot, tick
						for x = -8, 9 do
							local target = { id = "B", x = x, y = 0, hurtbox = hurtbox }
							for _, strike in Fighter.detectHits(state, character, { target }) do
								for _, late in { -12, 0, 12 } do
									local charge = if move.chargeable then 0 else nil
									local from, to = Moves.window(move, move.hitboxes[strike.hitbox])
									local ok, reason = HitValidation.checkHit(
										move,
										strike.hitbox,
										math.clamp(tick + late, from - 12, to + 12),
										1,
										0,
										0,
										x,
										0,
										hurtbox,
										charge
									)
									T.expect(
										ok,
										string.format("%s %s tick %d à %d : %s", id, slot, tick, x, tostring(reason))
									)
								end
							end
						end
					end
				end
			end
		end)

		T.it("les bots lisent les mêmes zones", function()
			local move = NOVICE.moves.TiltUp
			local strike = Reach.of(move)
			T.expect(#strike.zones > 2, "il voit le poing monter")
			for _, zone in strike.zones do
				local found = false
				for _, hitbox in move.hitboxes do
					local x, y = Hitboxes.center(hitbox, zone.at)
					found = found or (math.abs(x - zone.shape.x) < 1e-6 and math.abs(y - zone.shape.y) < 1e-6)
				end
				T.expect(found, "tick " .. zone.at)
			end
		end)
	end)
end
