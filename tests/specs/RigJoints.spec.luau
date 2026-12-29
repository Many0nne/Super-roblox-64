-- Vérifie le suivi des articulations d'un personnage (Client.RigJoints) : celles qui arrivent après le premier affichage ne sont
-- pas oubliées. Sans cela, un personnage relevé trop tôt garde une jambe ou la tête immobile pendant ses coups.
return function(T, Loader)
	local RigJoints = Loader.new():require("src/client/RigJoints")

	-- Cette méthode permet de simuler une instance (classe, nom) lorsqu'un test construit un corps.
	local function instance(class: string, name: string)
		return {
			Name = name,
			IsA = function(_, asked: string)
				return asked == class
			end,
		}
	end

	-- Cette méthode permet de simuler un modèle qui reçoit ses pièces au fil de l'eau lorsqu'un test le remplit.
	local function fakeModel(descendants)
		local listeners = {}
		return {
			GetDescendants = function()
				return descendants
			end,
			DescendantAdded = {
				Connect = function(_, listener)
					table.insert(listeners, listener)
				end,
			},
			arrive = function(added)
				for _, listener in listeners do
					listener(added)
				end
			end,
		}
	end

	T.describe("RigJoints", function()
		T.it("complète la liste quand le corps arrive en plusieurs fois", function()
			local waist = instance("AnimationConstraint", "Waist")
			local model = fakeModel({ waist, instance("Part", "UpperTorso") })
			local joints = RigJoints.track(model)
			T.expect(joints.Waist == waist, "articulation déjà là")
			T.expectEqual(joints.UpperTorso, nil, "une pièce n'est pas une articulation")
			T.expectEqual(joints.RightHip, nil)

			local hip = instance("AnimationConstraint", "RightHip")
			model.arrive(hip)
			model.arrive(instance("Part", "RightUpperLeg"))
			T.expect(joints.RightHip == hip, "articulation arrivée plus tard")
			T.expectEqual(joints.RightUpperLeg, nil)
		end)

		T.it("remplace une articulation recréée, et accepte un modèle sans articulation", function()
			local model = fakeModel({})
			local joints = RigJoints.track(model)
			T.expectEqual(next(joints), nil)
			local old, new = instance("Motor6D", "Neck"), instance("AnimationConstraint", "Neck")
			model.arrive(old)
			model.arrive(new)
			T.expect(joints.Neck == new, "la dernière arrivée compte")
		end)
	end)
end
