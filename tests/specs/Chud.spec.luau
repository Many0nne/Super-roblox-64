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

		T.it("ne touche plus devant lui avec l'écran ni « We're so back »", function()
			for _, slot in { "TiltUp", "SmashUp" } do
				T.expectEqual(#CHUD.moves[slot].hitboxes, 1, slot)
				T.expect(CHUD.moves[slot].hitboxes[1].y > 6, slot .. " : au-dessus de la tête")
			end
		end)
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
