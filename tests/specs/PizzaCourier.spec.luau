-- Vérifie ce qui permet de jouer un personnage en modèle 3D : personnage réel d'un combattant, squelette, et pistes de
-- coup calées sur la simulation (Shared.CharacterRegistry, Shared.AnimationPlayback, données du Livreur de pizza).
return function(T, Loader)
	local loader = Loader.new()
	local AnimationPlayback = loader:require("src/shared/AnimationPlayback")
	local Animations = loader:require("src/shared/Animations")
	local CharacterRegistry = loader:require("src/shared/CharacterRegistry")
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local Fighter = loader:require("src/shared/Combat/Fighter")
	local FootPlant = loader:require("src/shared/FootPlant")
	local GameConfig = loader:require("src/shared/GameConfig")
	local Stages = loader:require("src/shared/Stages")

	local COURIER = Characters.PizzaCourier
	local SET = Animations[COURIER.animationSet]
	local TICK = 1 / 60

	-- Cette méthode permet de simuler un modèle de combattant lorsqu'un test n'a besoin que de son attribut.
	local function model(id: any)
		return {
			GetAttribute = function(_, name: string)
				return if name == CombatConfig.CHARACTER_ATTRIBUTE then id else nil
			end,
		}
	end

	T.describe("CharacterRegistry", function()
		T.it("donne le personnage écrit sur le modèle, celui par défaut sinon", function()
			T.expectEqual(CharacterRegistry.of(model("PizzaCourier")).id, "PizzaCourier")
			T.expectEqual(CharacterRegistry.of(model(nil)).id, GameConfig.DEFAULT_CHARACTER)
			T.expectEqual(CharacterRegistry.of(model("Inconnu")).id, GameConfig.DEFAULT_CHARACTER)
		end)

		T.it("refuse un identifiant inconnu ou d'un autre type", function()
			T.expectEqual(CharacterRegistry.find("Inconnu"), nil)
			T.expectEqual(CharacterRegistry.find(3), nil)
			T.expectEqual(CharacterRegistry.find({}), nil)
			T.expectEqual(CharacterRegistry.find("Novice"), Characters.Novice)
		end)

		T.it("passe par tous les personnages puis revient au premier", function()
			local seen, id, count = {}, GameConfig.DEFAULT_CHARACTER, 0
			repeat
				seen[id] = true
				id = CharacterRegistry.following(id)
				count += 1
			until id == GameConfig.DEFAULT_CHARACTER or count > 50
			for name in Characters do
				T.expect(seen[name], name .. " n'est jamais proposé")
			end
		end)
	end)

	T.describe("Modèles 3D", function()
		T.it("donne à chaque personnage une apparence ou un modèle, pas les deux", function()
			for id, character in Characters do
				T.expect((character.appearance ~= nil) ~= (character.model ~= nil), id)
			end
		end)

		T.it("décrit les 15 pièces du R15 et les accessoires, un parent avant ses enfants", function()
			local rig = COURIER.model.rig
			local known = { HumanoidRootPart = true }
			for _, piece in rig.parts do
				T.expect(known[piece.parent], piece.name .. " vient avant " .. piece.parent)
				T.expect(not known[piece.name], piece.name .. " en double")
				known[piece.name] = true
			end
			T.expectEqual(#rig.parts, 17)
			for _, name in { "Head", "LeftHand", "RightHand", "LeftFoot", "RightFoot", "Cap", "Bag" } do
				T.expect(known[name], name .. " absent")
			end
			for _, name in COURIER.model.playerColorParts do
				T.expect(known[name], "couleur du joueur sur une pièce inconnue : " .. name)
			end
		end)

		T.it("a un maillage publié pour chaque pièce, et une texture", function()
			local model3d = COURIER.model
			local missing = {}
			for _, piece in model3d.rig.parts do
				if not string.match(model3d.meshes[piece.name] or "", "^rbxassetid://[1-9]%d*$") then
					table.insert(missing, piece.name)
				end
			end
			T.expectEqual(table.concat(missing, ", "), "", "pièces sans maillage")
			T.expect(string.match(model3d.texture, "^rbxassetid://[1-9]%d*$"), "texture non publiée")
		end)

		T.it("affiche en jeu la texture déclarée, en superposition sur la couleur du joueur", function()
			local palette = Loader.readFile("src/shared/Characters/PizzaCourier/Palette.model.json")
			T.expectEqual(string.match(palette, '"ColorMap": "([^"]+)"'), COURIER.model.texture)
			T.expectEqual(string.match(palette, '"AlphaMode": "([^"]+)"'), "Overlay")
		end)

		T.it("pose les pieds au sol et le sommet de la casquette à 5,47 studs", function()
			local joints = { HumanoidRootPart = 0 }
			local low, high = math.huge, -math.huge
			for _, piece in COURIER.model.rig.parts do
				local y = joints[piece.parent] + piece.offset[2]
				joints[piece.name] = y
				low = math.min(low, y + piece.center[2] - piece.size[2] / 2)
				high = math.max(high, y + piece.center[2] + piece.size[2] / 2)
			end
			T.expectNear(low, -COURIER.model.rig.rootHeight, 0.001)
			T.expectNear(high - low, 5.465, 0.005)
		end)
	end)

	T.describe("FootPlant", function()
		local rig = COURIER.model.rig

		T.it("ne relève pas un corps dont les pieds sont au sol ou en l'air", function()
			-- Cette méthode permet de laisser toutes les articulations au repos lorsque les pieds sont à plat.
			local function rest()
				return nil
			end
			T.expectNear(FootPlant.lowest(rig, rest), 0, 1e-4)
			T.expectNear(FootPlant.lift(rig, rest), 0)
			-- Cette méthode permet de lever le bassin d'un stud lorsque le corps est en l'air.
			local function raised(joint: string)
				return if joint == "Root" then CFrame.new(0, 1, 0) else nil
			end
			T.expectNear(FootPlant.lowest(rig, raised), 1, 1e-4)
			T.expectNear(FootPlant.lift(rig, raised), 0)
		end)

		T.it("relève le corps de ce qui dépasse sous le sol, à la tolérance près", function()
			-- Cette méthode permet de baisser le bassin d'un demi-stud lorsque les pieds s'enfoncent.
			local function sunk(joint: string)
				return if joint == "Root" then CFrame.new(0, -0.5, 0) else nil
			end
			T.expectNear(FootPlant.lift(rig, sunk), 0.45, 1e-4)
			-- Cette méthode permet de baisser la pointe du pied droit lorsque c'est elle qui touche.
			local function pointed(joint: string)
				return if joint == "RightAnkle" then CFrame.Angles(math.rad(-40), 0, 0) else nil
			end
			T.expect(FootPlant.lift(rig, pointed) > 0.2, "pointe du pied non vue")
		end)
	end)

	T.describe("Pistes de coup", function()
		T.it("durent exactement le coup de chaque personnage, et couvrent la charge des smashes", function()
			for id, character in Characters do
				for slot, entry in Animations[character.animationSet].moves or {} do
					local move = character.moves[slot]
					T.expect(move, id .. " : piste d'un coup absent du kit, " .. slot)
					T.expectEqual(entry.ticks, move.startup + move.active + move.recovery, id .. "." .. slot)
					T.expectEqual(entry.charge ~= nil, move.chargeable == true, id .. "." .. slot .. " : charge")
				end
			end
		end)

		T.it("joue la charge puis la frappe, et rien pour un coup sans piste", function()
			T.expectEqual(AnimationPlayback.moveClip(SET, "SmashForward", true), "SmashForwardCharge")
			T.expectEqual(AnimationPlayback.moveClip(SET, "SmashForward", false), "SmashForward")
			T.expectEqual(AnimationPlayback.moveClip(SET, "SmashUp", false), nil)
			T.expectEqual(AnimationPlayback.moveClip(SET, nil, false), nil)
			T.expectEqual(AnimationPlayback.moveClip(Animations.Novice, "SmashForward", false), nil)
		end)

		T.it("relâche la frappe vers le repos avec son propre fondu, pas les autres coups", function()
			local step = AnimationPlayback.next(SET, "SmashForward", "Idle", 0, true, "Attack", 0)
			T.expectEqual(step.clip, "Idle")
			T.expectEqual(step.fade, SET.moves.SmashForward.release)
			local other = AnimationPlayback.next(SET, "Guard", "Idle", 0, true, "Attack", 0)
			T.expectEqual(other.fade, SET.states.Idle.fade)
		end)

		T.it("signale une piste de coup inconnue ou sans durée", function()
			local broken = table.clone(SET)
			broken.moves = { SmashUp = { clip = "Absente", ticks = 0 } }
			local problems = table.concat(AnimationPlayback.validate(broken, Fighter.States), " ; ")
			T.expect(string.find(problems, "coup SmashUp : piste inconnue Absente", 1, true), problems)
			T.expect(string.find(problems, "coup SmashUp : durée ou fondu invalide", 1, true), problems)
		end)

		T.it("place le premier tick sur l'image 0 et interpole entre deux ticks", function()
			T.expectNear(AnimationPlayback.moveTime(0, 1, 0.5), 0)
			T.expectNear(AnimationPlayback.moveTime(1, 1, 1), 0)
			T.expectNear(AnimationPlayback.moveTime(1, 2, 0.25), 0.25 * TICK)
			T.expectNear(AnimationPlayback.moveTime(16, 16, 0.7), 15 * TICK)
		end)

		T.it(
			"montre l'image d'impact au premier tick actif du smash, chargé ou non, et la tient à l'arrêt",
			function()
				for _, chargeTicks in { 0, 20 } do
					local neutral = { moveX = 0, run = false, jump = false, down = false }
					local state = Fighter.newState(0, 0, 1, COURIER, Stages.Test)
					state = Fighter.step(state, neutral, COURIER, Stages.Test)
					local start = table.clone(neutral)
					start.moveX = 1
					start.run = true
					start.attack = chargeTicks > 0
					start.attackPressed = true
					start.tapX = 1
					state = Fighter.step(state, start, COURIER, Stages.Test)
					T.expectEqual(state.moveId, "SmashForward")
					local held = table.clone(neutral)
					held.attack = true
					local impact, ticks = nil, 0
					while state.moveId == "SmashForward" and ticks < 200 do
						ticks += 1
						if not impact and #Fighter.activeShapes(state, COURIER) > 0 then
							local tick = state.moveTick - state.charge
							impact = AnimationPlayback.moveTime(tick, tick, 1) / TICK
							-- Coup porté : la simulation se fige, la piste aussi
							local frozen = Fighter.freeze(state, 5)
							for _ = 1, 4 do
								frozen = Fighter.step(frozen, neutral, COURIER, Stages.Test)
								T.expectEqual(frozen.moveTick, state.moveTick)
							end
						end
						state = Fighter.step(state, if ticks < chargeTicks then held else neutral, COURIER, Stages.Test)
					end
					T.expectNear(impact or -1, 15, 1e-6, "charge " .. chargeTicks)
				end
			end
		)
	end)

	T.describe("Jeu du Livreur", function()
		T.it("garde la garde du Novice sous les poses provisoires, et son repos à lui", function()
			T.expectEqual(SET.states.Attack.clip, "Guard")
			T.expectEqual(SET.states.Shield.clip, "Guard")
			T.expectEqual(SET.states.Idle.clip, "Idle")
			T.expectEqual(SET.clips.Guard.id, Animations.Novice.clips.Idle.id)
			T.expect(SET.clips.Idle.id ~= Animations.Novice.clips.Idle.id, "repos du Novice")
		end)

		T.it("ne modifie pas le jeu du Novice", function()
			T.expectEqual(Animations.Novice.states.Attack.clip, "Idle")
			T.expectEqual(Animations.Novice.moves, nil)
		end)
	end)
end
