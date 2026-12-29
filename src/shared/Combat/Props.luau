-- Accessoires tenus pendant un coup (Types.Move.prop) : pièces en données et fonctions pures qui les placent à un tick donné,
-- lues par le client (Client.PropDisplay), les tests et les outils de rendu. Un accessoire n'est que du rendu. Voir
-- docs/combat.md, « Accessoires tenus ».
local Props = {}

-- Pièce d'un accessoire, dans son repère : x vers l'avant (la bouche d'un canon), y vers le haut, z vers la droite du porteur
export type Part = {
	name: string,
	-- "Cylinder" (couché sur x), "Ball" ou "Block"
	shape: string,
	size: { number },
	at: { number },
	color: { number },
	-- Pièce lumineuse (flamme)
	neon: boolean?,
	-- Ticks du coup pendant lesquels elle se voit (toute la durée par défaut)
	from: number?,
	to: number?,
}

export type Prop = {
	-- Pièce du corps qui le porte, et place de son centre quand le bras pointe devant soi à l'horizontale (avance, hauteur,
	-- côté droit, en studs, depuis le centre de cette pièce). Il suit ensuite la pièce : `rwr` l'incline.
	limb: string,
	grip: { number },
	-- Ticks pour apparaître (il grandit depuis la main) et pour disparaître à la fin du coup
	appear: number,
	vanish: number,
	-- Bouche : avance depuis le centre
	muzzle: number,
	parts: { Part },
}

export type Placed = { part: Part, size: Vector3, offset: CFrame, visible: boolean }

local GREY, DARK, BLUE = { 163, 162, 165 }, { 45, 46, 52 }, { 13, 105, 172 }

local PROPS: { [string]: Prop } = {
	-- Bombe du Novice entre ses mains, jusqu'au tick où l'objet du coup prend sa place (Client.SpecialDisplay)
	Bomb = {
		limb = "RightHand",
		grip = { 0.55, 0, -1.4 },
		appear = 3,
		vanish = 1,
		muzzle = 0,
		parts = {
			{
				name = "Body",
				shape = "Ball",
				size = { 1.6, 1.6, 1.6 },
				at = { 0, 0, 0 },
				color = { 27, 27, 30 },
				to = 8,
			},
			{
				name = "Spark",
				shape = "Ball",
				size = { 0.3, 0.3, 0.3 },
				at = { 0, 1.1, 0 },
				color = { 255, 230, 90 },
				neon = true,
				to = 8,
			},
		},
	},
	-- Lance-fusée du Novice, façon parties classiques à coups de briques : tube gris cerclé de bleu, viseur, fusée chargée
	-- dont le nez dépasse jusqu'au tick du tir, flamme à la bouche et souffle à l'arrière
	RocketLauncher = {
		limb = "RightHand",
		grip = { -0.55, 0.92, -0.15 },
		appear = 4,
		vanish = 5,
		muzzle = 1.7,
		parts = {
			{ name = "Tube", shape = "Cylinder", size = { 3.4, 0.86, 0.86 }, at = { 0, 0, 0 }, color = GREY },
			{ name = "Muzzle", shape = "Cylinder", size = { 0.4, 1.1, 1.1 }, at = { 1.5, 0, 0 }, color = BLUE },
			{ name = "Bore", shape = "Cylinder", size = { 0.04, 0.8, 0.8 }, at = { 1.7, 0, 0 }, color = DARK },
			{ name = "Ring", shape = "Cylinder", size = { 0.2, 0.98, 0.98 }, at = { 0.35, 0, 0 }, color = BLUE },
			{ name = "Exhaust", shape = "Cylinder", size = { 0.45, 1.14, 1.14 }, at = { -1.6, 0, 0 }, color = DARK },
			{ name = "Sight", shape = "Block", size = { 0.5, 0.26, 0.2 }, at = { 0.75, 0.52, 0 }, color = DARK },
			{
				name = "Loaded",
				shape = "Ball",
				size = { 0.7, 0.7, 0.7 },
				at = { 1.72, 0, 0 },
				color = BLUE,
				to = 14,
			},
			{
				name = "Flash",
				shape = "Cylinder",
				size = { 0.3, 1.5, 1.5 },
				at = { 1.72, 0, 0 },
				color = { 255, 214, 90 },
				neon = true,
				from = 15,
				to = 17,
			},
			{
				name = "BackblastCore",
				shape = "Cylinder",
				size = { 0.8, 0.9, 0.9 },
				at = { -2.2, 0, 0 },
				color = { 255, 214, 90 },
				neon = true,
				from = 15,
				to = 18,
			},
			{
				name = "Backblast",
				shape = "Cylinder",
				size = { 1.5, 0.5, 0.5 },
				at = { -2.9, 0, 0 },
				color = { 255, 150, 40 },
				neon = true,
				from = 15,
				to = 17,
			},
		},
	},
}

-- Cette méthode permet de retrouver un accessoire par son nom lorsqu'un coup en porte un ; nil s'il se dessine ailleurs.
function Props.get(name: string?): Prop?
	return if name then PROPS[name] else nil
end

-- Repère de la pièce qui porte -> repère de l'accessoire, bras pointé devant soi : le bout de la main (-Y) est l'avant, son
-- dessus (-Z) le haut
local FORWARD = CFrame.new(0, 0, 0, 0, 0, 1, -1, 0, 0, 0, -1, 0)

-- Cette méthode permet de donner la taille d'un accessoire (0 à 1) à un tick du coup lorsqu'il apparaît ou disparaît.
function Props.scale(prop: Prop, tick: number, duration: number): number
	local arriving = math.clamp(tick / prop.appear, 0, 1)
	local leaving = math.clamp((duration - tick) / prop.vanish, 0, 1)
	return math.min(1 - (1 - arriving) ^ 2, 1 - (1 - leaving) ^ 2)
end

-- Cette méthode permet de donner la place d'un point de l'accessoire dans le repère de la pièce qui le porte lorsqu'on y
-- accroche une pièce ou qu'on cherche sa bouche. `scale` : taille en cours.
function Props.offset(prop: Prop, at: { number }, scale: number): CFrame
	local grip = prop.grip
	return FORWARD
		* CFrame.new(grip[1] * scale, grip[2] * scale, grip[3] * scale)
		* CFrame.new(at[1] * scale, at[2] * scale, at[3] * scale)
end

-- Cette méthode permet de placer toutes les pièces d'un accessoire à un tick du coup lorsqu'une image est rendue.
function Props.layout(prop: Prop, tick: number, duration: number): { Placed }
	local scale = Props.scale(prop, tick, duration)
	local placed = {}
	for _, part in prop.parts do
		-- Un tick fractionnaire (combattant distant) appartient au tick entamé
		local whole = math.floor(tick)
		table.insert(placed, {
			part = part,
			size = Vector3.new(part.size[1], part.size[2], part.size[3]) * math.max(scale, 0.01),
			offset = Props.offset(prop, part.at, scale),
			visible = scale > 0.01 and whole >= (part.from or 0) and whole <= (part.to or math.huge),
		})
	end
	return placed
end

return Props
