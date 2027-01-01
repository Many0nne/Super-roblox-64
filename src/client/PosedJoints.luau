-- Pose affichée d'un corps articulé, par-dessus son Animator. Le moteur n'applique `Transform` qu'à la physique, donc après le dessin de
-- l'image : la pose passe par `C0`, appliqué tout de suite. Au pas de simulation, elle repasse dans `Transform`, que l'Animator vient
-- d'écrire, et `C0` reprend sa place. Voir docs/combat.md, « Le corps et sa zone à la même image ».
local PosedJoints = {}

-- `joints` : articulations du corps, par nom (Client.RigJoints). Pour chaque articulation posée : ce que montre l'image (`image`), ce que
-- l'Animator avait écrit dessous (`under`), son `C0` au repos (`rest`), et le `Transform` laissé au dernier pas de simulation (`left`).
export type Layer = {
	joints: { [string]: Instance },
	image: { [string]: CFrame },
	under: { [string]: CFrame },
	rest: { [string]: CFrame },
	left: { [string]: CFrame },
}

-- Cette méthode permet de suivre la pose d'un corps lorsqu'on va l'animer. À appeler une fois par modèle.
function PosedJoints.new(joints: { [string]: Instance }): Layer
	return { joints = joints, image = {}, under = {}, rest = {}, left = {} }
end

-- Cette méthode permet de repartir de ce que montre l'Animator lorsqu'une nouvelle image commence.
function PosedJoints.begin(layer: Layer)
	table.clear(layer.image)
end

-- Cette méthode permet de lire une articulation lorsqu'on compose une image : la pose déjà écrite, sinon l'Animator ; nil si elle manque.
function PosedJoints.read(layer: Layer, name: string): CFrame?
	local joint = layer.joints[name] :: any
	return if joint then layer.image[name] or layer.under[name] or joint.Transform else nil
end

-- Cette méthode permet de poser une articulation lorsqu'on compose une image ; elle se voit après PosedJoints.show.
function PosedJoints.write(layer: Layer, name: string, transform: CFrame)
	local joint = layer.joints[name] :: any
	if joint then
		layer.under[name] = layer.under[name] or joint.Transform
		layer.rest[name] = layer.rest[name] or joint.C0
		layer.image[name] = transform
	end
end

-- Cette méthode permet de montrer l'image composée lorsqu'elle va être dessinée ; une articulation qui n'est plus posée revient à l'Animator.
function PosedJoints.show(layer: Layer)
	for name, rest in layer.rest do
		local joint = layer.joints[name] :: any
		-- Le moteur ajoute encore le `Transform` du dernier pas de simulation : il est retiré d'avance
		joint.C0 = rest * (layer.image[name] or layer.under[name]) * joint.Transform:Inverse()
	end
end

-- Cette méthode permet de garder l'image affichée lorsque l'Animator vient d'écrire, avant la physique : ce qu'il a écrit attend dessous.
-- Ralenti par le moteur, il n'écrit rien : ce qui attendait reste.
function PosedJoints.keep(layer: Layer)
	for name, rest in layer.rest do
		local joint = layer.joints[name] :: any
		local wrote = joint.Transform ~= layer.left[name]
		joint.C0 = rest
		if layer.image[name] then
			if wrote then
				layer.under[name] = joint.Transform
			end
			joint.Transform = layer.image[name]
			-- Relu : le moteur arrondit ce qu'on lui donne
			layer.left[name] = joint.Transform
		else
			if not wrote then
				joint.Transform = layer.under[name]
			end
			layer.under[name], layer.rest[name], layer.left[name] = nil, nil, nil
		end
	end
end

return PosedJoints
