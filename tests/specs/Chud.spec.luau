-- Vérifie le personnage Chud (issue #75) et le choix du personnage joué : kit sans rien du thème du Novice, coups vers le
-- haut qui ne touchent plus devant lui, Novice par défaut, registre et touche de debug.
return function(T, Loader)
	local loader = Loader.new()
	local CharacterRegistry = loader:require("src/shared/CharacterRegistry")
	local Characters = loader:require("src/shared/Characters")
	local CombatConfig = loader:require("src/shared/CombatConfig")
	local GameConfig = loader:require("src/shared/GameConfig")
	local Moves = loader:require("src/shared/Combat/Moves")

	local CHUD, NOVICE = Characters.Chud, Characters.Novice

	-- Cette méthode permet de simuler un modèle qui porte un attribut de personnage.
	local function model(id: any)
		return {
			GetAttribute = function(_, name: string)
				return if name == CombatConfig.CHARACTER_ATTRIBUTE then id else nil
			end,
		}
	end

	T.describe("Chud", function()
		T.it("a ses propres noms de coups et rien du thème du Novice", function()
			for slot, move in CHUD.moves do
				if slot ~= Moves.Slots.DodgeRoll then
					T.expect(move.label ~= NOVICE.moves[slot].label, slot .. " : nom du Novice")
				end
				T.expect(move.prop == nil, slot .. " : accessoire du Novice")
			end
			T.expectEqual(CHUD.moves.SpecialNeutral.projectile.visual.kind, "Nuke")
			T.expectEqual(CHUD.moves.SpecialDown.projectile, nil, "pas de bombe")
			T.expect(CHUD.moves.SpecialDown.counter ~= nil, "un contre")
			T.expect(CHUD.moves.SpecialUp.float ~= nil, "Chuddha redescend en flottant")
		end)

		T.it("ne touche plus devant lui avec « We're so back »", function()
			local smash = CHUD.moves.SmashUp
			T.expectEqual(#smash.hitboxes, 1)
			T.expect(smash.hitboxes[1].y > 6, "au-dessus de la tête")
		end)

		T.it(
			"a les durées, zones et déplacements du Novice pour les coups tirés de la référence (#128)",
			function()
				for _, slot in
					{ "GroundNeutral", "TiltForward", "TiltUp", "TiltDown", "DashAttack", "LedgeAttack", "GetUpAttack" }
				do
					local own, other = CHUD.moves[slot], NOVICE.moves[slot]
					for _, key in { "startup", "active", "recovery" } do
						T.expectEqual(own[key], other[key], slot .. " " .. key)
					end
					T.expectEqual(#own.hitboxes, #other.hitboxes, slot)
					for index, hitbox in own.hitboxes do
						for key, value in other.hitboxes[index] do
							if key ~= "hit" then
								T.expectEqual(hitbox[key], value, slot .. " zone " .. index .. " " .. key)
							end
						end
					end
					T.expectEqual(#(own.motion or {}), #(other.motion or {}), slot .. " avance")
				end
			end
		)
	end)

	T.describe("Personnage joué", function()
		T.it("est le Novice par défaut, sinon celui que le serveur a écrit sur le modèle", function()
			T.expectEqual(GameConfig.DEFAULT_CHARACTER, "Novice")
			T.expectEqual(CharacterRegistry.of(model(nil)), NOVICE)
			T.expectEqual(CharacterRegistry.of(model("Inconnu")), NOVICE)
			T.expectEqual(CharacterRegistry.of(model("Chud")), CHUD)
		end)

		T.it("refuse une demande inconnue ou mal formée, et la touche passe de l'un à l'autre", function()
			for _, id in { "Inconnu", 12, true, {} } do
				T.expectEqual(CharacterRegistry.find(id), nil)
			end
			T.expectEqual(CharacterRegistry.find("Chud"), CHUD)
			T.expectEqual(CharacterRegistry.following("Novice"), "Chud")
			T.expectEqual(CharacterRegistry.following("Chud"), "Novice")
		end)
	end)
end
