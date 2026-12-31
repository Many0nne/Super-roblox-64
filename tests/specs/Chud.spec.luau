-- Vérifie le personnage Chud (issue #75) et le choix du personnage joué : kit sans rien du thème du Novice, coups au sol à lui (issue
-- #144), coups communs, équilibre des deux kits, Novice par défaut, registre et touche de debug.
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

		T.it(
			"a les durées et les zones du Novice pour les coups qu'ils partagent : relevé, prises, coups aériens",
			function()
				for _, slot in
					{
						"LedgeAttack",
						"GetUpAttack",
						"Grab",
						"ThrowForward",
						"ThrowBack",
						"AirNeutral",
						"AirForward",
						"AirBack",
						"AirUp",
						"AirDown",
					}
				do
					local own, other = CHUD.moves[slot], NOVICE.moves[slot]
					for _, key in { "startup", "active", "recovery" } do
						T.expectEqual(own[key], other[key], slot .. " " .. key)
					end
					T.expectEqual(#own.hitboxes, #other.hitboxes, slot)
					for index, hitbox in own.hitboxes do
						-- Même taille, mêmes images ; chacun la porte sur son membre ou son objet (issue #164)
						for _, key in { "shape", "radius", "from", "to", "group" } do
							local value = other.hitboxes[index][key]
							T.expectEqual(hitbox[key], value, slot .. " zone " .. index .. " " .. key)
						end
					end
				end
			end
		)

		T.it("ne copie aucun coup au sol ni smash du Novice, et reste à égalité avec lui (#144)", function()
			local slots = {
				"GroundNeutral",
				"TiltForward",
				"TiltUp",
				"TiltDown",
				"DashAttack",
				"SmashForward",
				"SmashUp",
				"SmashDown",
			}
			-- Cette méthode permet de donner les totaux d'un kit au sol : préparation, durée, dégâts.
			local function totals(kit): (number, number, number)
				local startup, length, damage = 0, 0, 0
				for _, slot in slots do
					startup += kit[slot].startup
					length += Moves.duration(kit[slot])
					damage += kit[slot].hit.damage
				end
				return startup, length, damage
			end
			for _, slot in slots do
				local own, other = CHUD.moves[slot], NOVICE.moves[slot]
				local same = own.startup == other.startup
					and own.active == other.active
					and own.recovery == other.recovery
				T.expect(not same, slot .. " : mêmes durées que le Novice")
			end
			local startup, length, damage = totals(CHUD.moves)
			local otherStartup, otherLength, otherDamage = totals(NOVICE.moves)
			-- Plus lent et plus fort, mais de peu : ni l'un ni l'autre ne gagne sur tout
			T.expect(startup > otherStartup and length > otherLength, "plus lent")
			T.expect(damage > otherDamage, "plus fort")
			T.expect(length < otherLength * 1.15 and damage < otherDamage * 1.15, "sans plus de 15 % d'écart")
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
