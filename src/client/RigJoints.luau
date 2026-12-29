-- Articulations d'un personnage, par nom : les AnimationConstraint du rig R15 (ou des Motor6D sur un ancien rig). Le corps
-- arrive chez le client pièce par pièce, parfois après le premier affichage : la liste se complète donc d'elle-même.
local RigJoints = {}

-- Cette méthode permet de ranger une articulation sous son nom lorsqu'elle est trouvée dans un modèle ; le reste est ignoré.
local function add(joints: { [string]: Instance }, instance: Instance)
	if instance:IsA("AnimationConstraint") or instance:IsA("Motor6D") then
		joints[instance.Name] = instance
	end
end

-- Cette méthode permet de suivre les articulations d'un modèle lorsqu'on va l'animer : rend une table tenue à jour, où celles
-- qui arrivent plus tard s'ajoutent, et où une articulation recréée remplace l'ancienne. À appeler une fois par modèle.
function RigJoints.track(model: Model): { [string]: Instance }
	local joints: { [string]: Instance } = {}
	model.DescendantAdded:Connect(function(instance: Instance)
		add(joints, instance)
	end)
	for _, descendant in model:GetDescendants() do
		add(joints, descendant)
	end
	return joints
end

return RigJoints
