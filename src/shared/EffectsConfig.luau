-- Réglages des effets visuels (poussière des déplacements, éclats des coups, traînée, perte de vie) : des blocs
-- éphémères, dans le style des personnages en blocs. Un effet = une liste de couches ; une couche = un lot de blocs
-- lancés ensemble, décrit en données. Distances en studs, vitesses en studs/s, durées en secondes, angles en degrés
-- (0 : vers l'avant de l'effet, 90 : vers le haut). Voir docs/effects.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)

-- Intervalle dont chaque bloc tire sa valeur au hasard
export type Range = { number }

-- Lot de blocs d'un effet. Les champs « Gain » s'ajoutent à force 1 (proportionnels à la force de l'effet, 0 à 1).
export type Layer = {
	count: number,
	countGain: number?,
	-- Côté des blocs ; `stretch` : longueur le long de leur axe, en multiple du côté (1 : cube)
	size: Range,
	sizeGain: number?,
	stretch: Range?,
	-- Position de départ par rapport au point de l'effet : vers l'avant, vers le haut, vers la caméra
	x: Range?,
	y: Range?,
	z: Range?,
	-- Direction et vitesse de départ ; `drag` : temps au bout duquel l'élan est presque perdu (nil : jamais)
	angle: Range,
	speed: Range,
	speedGain: number?,
	drag: number?,
	gravity: number?,
	duration: Range,
	durationGain: number?,
	-- Rotation sur lui-même (degrés/s, sens tiré au hasard)
	spin: number?,
	-- Parts de la durée : fin de l'apparition, début de la disparition ; `birth` : taille à la première image
	grow: number?,
	hold: number?,
	birth: number?,
	colors: { Color3 },
	-- Couleurs à partir de STRONG_STRENGTH
	strongColors: { Color3 }?,
	neon: boolean?,
	-- Vrai : angles répartis régulièrement sur l'intervalle, au lieu d'être tirés au hasard
	even: boolean?,
	-- Vrai : le lot est doublé, l'autre moitié partant vers l'arrière
	mirrored: boolean?,
	-- Orientation : "tumble" (libre, par défaut), "along" (axe dans le sens du départ), "frame" (côté d'un cadre
	-- carré qui grandit : perpendiculaire au départ, assez long pour toucher ses voisins), "diamond" (sur la pointe)
	facing: string?,
	-- Vrai : le bloc garde sa longueur en disparaissant, seule son épaisseur diminue
	thin: boolean?,
	-- Vrai : le bloc ne descend pas sous le point de l'effet (sol)
	floor: boolean?,
	-- Vrai : ne tourne pas avec l'axe de l'effet (direction de l'éjection)
	fixed: boolean?,
	-- Force en dessous de laquelle la couche n'apparaît pas
	minStrength: number?,
	-- Vrai : prend la couleur donnée à l'effet (celle du combattant) au lieu de `colors`
	tinted: boolean?,
}

-- Poussière : trois crèmes en aplat. En néon assombri : le matériau ignore l'ombre (mate, elle se fond dans le sol
-- gris-bleu), et sous 165 environ il ne rayonne pas (au-dessus, on lit des étincelles)
local DUST = { Color3.fromRGB(162, 159, 150), Color3.fromRGB(146, 142, 132), Color3.fromRGB(126, 121, 111) }
local SKY = { Color3.fromRGB(96, 158, 176), Color3.fromRGB(150, 164, 168) }
-- Coups : assez vifs pour ressortir, assez sombres pour que le halo ne les délave pas en blanc
local CORE = { Color3.fromRGB(176, 174, 164) }
local SPARK = { Color3.fromRGB(214, 168, 36), Color3.fromRGB(190, 176, 96) }
local FIRE = { Color3.fromRGB(226, 92, 18), Color3.fromRGB(214, 44, 22), Color3.fromRGB(220, 160, 30) }
local GUARD = { Color3.fromRGB(54, 132, 196), Color3.fromRGB(104, 168, 196) }

local EffectsConfig = {
	-- Effets des déplacements, déduits de la simulation (Shared.EffectEvents) : départ de course, freinage,
	-- demi-tour, réception, saut en l'air
	Kinds = table.freeze({
		RunStart = "RunStart",
		Brake = "Brake",
		Turn = "Turn",
		Land = "Land",
		AirJump = "AirJump",
	}),

	-- Blocs affichés au plus en même temps : au-delà, le plus ancien est repris pour le nouveau
	MAX_PARTS = 240,

	-- Réseau. Coups et pertes de vie : RemoteEvent, serveur vers clients. Déplacements : UnreliableRemoteEvent, du
	-- client qui simule vers le serveur, qui contrôle et relaie aux autres (un nuage perdu ne se rattrape pas)
	REMOTE = "Effects",
	MOTION_REMOTE = "MotionEffects",
	ACTION_STRIKE = "strike",
	ACTION_KNOCK_OUT = "knockOut",
	ACTION_CLASH = "clash",
	ACTION_QUAKE = "quake",
	-- Effets de déplacement acceptés par joueur : débit moyen (par seconde), réserve, et écart toléré (studs) entre le
	-- point annoncé et le combattant vu par le serveur
	MOTION_RATE = 12,
	MOTION_BURST = 8,
	MOTION_MAX_DISTANCE = 25,

	-- Force d'un éclat (0 à 1) selon la vitesse d'éjection (studs/s ; en unités de la référence, comme l'éjection) : un Direct donne
	-- 17,5 unités, un smash qui sort 140 et plus
	STRIKE_MIN_SPEED = ReferenceScale.speed(19.2),
	STRIKE_MAX_SPEED = ReferenceScale.speed(134),
	-- Force à partir de laquelle un effet prend ses couleurs fortes
	STRONG_STRENGTH = 0.5,
	-- Hauteur de l'éclat d'un coup sans zone connue (projection, explosion), en part de la boîte touchée
	STRIKE_DEFAULT_HEIGHT = 0.55,

	-- Attaques qui se croisent (issue #97) : dégâts annulés pour lesquels l'éclat a la taille de sa recette, et ce que chaque
	-- point lui retire en dessous ou lui ajoute au-dessus (valeurs de la référence)
	CLASH_DAMAGE = 10,
	CLASH_SCALE_BELOW = 0.05,
	CLASH_SCALE_ABOVE = 0.15,

	-- Réception : vitesses de chute (studs/s) qui donnent la force 0 et la force 1 (chute rapide)
	LAND_MIN_SPEED = ReferenceScale.speed(25.6),
	LAND_MAX_SPEED = ReferenceScale.speed(70),

	-- Traînée d'un combattant éjecté : vitesse minimale (studs/s), vitesse de la force 1, distance entre deux bouffées
	TRAIL_MIN_SPEED = ReferenceScale.speed(54),
	TRAIL_MAX_SPEED = ReferenceScale.speed(134),
	TRAIL_SPACING = 2,
	-- Bouffées au plus par image et par combattant (image longue, téléportation)
	TRAIL_MAX_PER_FRAME = 4,

	-- Perte de vie : marge (studs) entre le bord de l'écran et le départ des blocs, distance (studs) devant la face avant
	-- du stage (derrière, le sol cacherait une chute par le bas), et hauteur de cadre pour laquelle les tailles sont
	-- données : plus large ou plus serré, l'effet garde la même taille à l'écran
	KNOCK_OUT_MARGIN = 1,
	KNOCK_OUT_FRONT = 5,
	KNOCK_OUT_FRAME_HEIGHT = 32,

	-- Couches de chaque effet. Poussière et fumée : version discrète, choix de l'utilisateur du 2026-12-29 parmi trois
	-- (docs/effects.md, « Choix retenu »)
	RECIPES = {
		-- Départ de course : un paquet de blocs chassé derrière le pied d'appui, plein dès la première image
		RunStart = {
			{
				count = 8,
				size = { 0.45, 1.013 },
				x = { -3.2, -0.4 },
				y = { 0.2, 1.1 },
				z = { -1.6, 1.8 },
				angle = { 122, 174 },
				speed = { 8, 34 },
				drag = 0.1,
				duration = { 0.204, 0.34 },
				spin = 200,
				colors = DUST,
				neon = true,
				floor = true,
			},
			{
				count = 4,
				size = { 0.24, 0.4 },
				x = { -1.4, -0.2 },
				y = { 0.3, 0.9 },
				z = { -1, 1.5 },
				angle = { 118, 155 },
				speed = { 20, 34 },
				gravity = 95,
				duration = { 0.26, 0.38 },
				spin = 500,
				colors = DUST,
				neon = true,
				floor = true,
			},
		},
		-- Freinage : poussière poussée devant le pied planté
		Brake = {
			{
				count = 5,
				size = { 0.375, 0.862 },
				x = { 0.8, 3.1 },
				y = { 0.2, 0.8 },
				z = { -1.6, 1.8 },
				angle = { 6, 50 },
				speed = { 8, 28 },
				drag = 0.1,
				duration = { 0.187, 0.306 },
				spin = 200,
				colors = DUST,
				neon = true,
				floor = true,
			},
		},
		-- Demi-tour : comme le freinage, en plus fourni ; le départ de course qui suit ajoute son paquet au même endroit
		Turn = {
			{
				count = 7,
				size = { 0.45, 1.013 },
				x = { 0.8, 3.5 },
				y = { 0.2, 1.2 },
				z = { -1.6, 1.8 },
				angle = { 8, 62 },
				speed = { 10, 34 },
				drag = 0.1,
				duration = { 0.204, 0.357 },
				spin = 200,
				colors = DUST,
				neon = true,
				floor = true,
			},
		},
		-- Réception : une gerbe de chaque côté, qui s'écarte ; plus haute et plus large après une chute rapide
		Land = {
			{
				count = 2.4,
				size = { 0.338, 0.712 },
				x = { 0.8, 2.3 },
				y = { 0.1, 0.5 },
				z = { -1.6, 1.8 },
				angle = { 4, 48 },
				speed = { 12, 30 },
				drag = 0.1,
				duration = { 0.17, 0.289 },
				spin = 200,
				colors = DUST,
				neon = true,
				floor = true,
				countGain = 2.4,
				sizeGain = 0.262,
				speedGain = 18,
				mirrored = true,
			},
		},
		-- Saut en l'air : une dalle claire apparaît sous les pieds et casse en deux sous l'appui
		AirJump = {
			{
				count = 1,
				size = { 0.42, 0.42 },
				stretch = { 3.8, 3.8 },
				x = { 0.85, 0.85 },
				y = { -0.25, -0.25 },
				angle = { -50, -50 },
				speed = { 9, 9 },
				gravity = 40,
				duration = { 0.3, 0.3 },
				spin = -260,
				colors = SKY,
				neon = true,
				facing = "flat",
				mirrored = true,
				birth = 1,
				hold = 0.35,
			},
			{
				count = 3,
				size = { 0.25, 0.45 },
				x = { 0.1, 1.2 },
				y = { -0.4, -0.2 },
				z = { -0.8, 0.8 },
				angle = { -80, -25 },
				speed = { 8, 18 },
				gravity = 50,
				duration = { 0.25, 0.36 },
				spin = 400,
				colors = SKY,
				mirrored = true,
			},
		},
		-- Coup porté : étoile de lames derrière les combattants (leurs silhouettes restent devant), cœur blanc au point
		-- touché, débris dans le sens de l'éjection ; un coup fort ajoute un cadre qui s'ouvre
		Strike = {
			{
				count = 1,
				size = { 0.8, 0.8 },
				sizeGain = 0.8,
				z = { 2, 2 },
				angle = { 0, 0 },
				speed = { 0, 0 },
				duration = { 0.09, 0.09 },
				durationGain = 0.06,
				colors = CORE,
				neon = true,
				facing = "diamond",
				fixed = true,
				birth = 1,
				hold = 0.4,
			},
			{
				count = 6,
				countGain = 6,
				size = { 0.24, 0.36 },
				sizeGain = 0.3,
				stretch = { 4.5, 7.5 },
				x = { 1.9, 1.9 },
				z = { -1.8, -1.8 },
				angle = { 0, 360 },
				speed = { 10, 16 },
				speedGain = 30,
				drag = 0.08,
				duration = { 0.13, 0.18 },
				durationGain = 0.12,
				colors = SPARK,
				strongColors = FIRE,
				neon = true,
				even = true,
				facing = "along",
				thin = true,
				birth = 1,
				hold = 0.35,
			},
			{
				count = 2,
				countGain = 8,
				size = { 0.25, 0.5 },
				sizeGain = 0.2,
				z = { -1, 1.5 },
				angle = { -38, 38 },
				speed = { 16, 34 },
				speedGain = 26,
				gravity = 70,
				duration = { 0.22, 0.36 },
				durationGain = 0.14,
				spin = 600,
				colors = SPARK,
				strongColors = FIRE,
				neon = true,
			},
			{
				count = 4,
				size = { 0.3, 0.3 },
				sizeGain = 0.15,
				z = { -2.2, -2.2 },
				angle = { 45, 405 },
				speed = { 60, 60 },
				drag = 0.09,
				duration = { 0.24, 0.24 },
				colors = CORE,
				neon = true,
				even = true,
				fixed = true,
				facing = "frame",
				thin = true,
				birth = 1,
				hold = 0.2,
				minStrength = 0.5,
			},
		},
		-- Coup bloqué : un cadre carré bleu qui s'ouvre devant la bulle, sans étoile, et des éclats renvoyés vers
		-- l'attaquant
		Block = {
			{
				count = 4,
				size = { 0.32, 0.32 },
				z = { 3.4, 3.4 },
				angle = { 0, 360 },
				speed = { 26, 26 },
				speedGain = 14,
				drag = 0.08,
				duration = { 0.2, 0.2 },
				durationGain = 0.08,
				colors = GUARD,
				neon = true,
				even = true,
				fixed = true,
				facing = "frame",
				thin = true,
				birth = 1,
				hold = 0.3,
			},
			{
				count = 1,
				size = { 0.7, 0.7 },
				sizeGain = 0.4,
				z = { 3.4, 3.4 },
				angle = { 0, 0 },
				speed = { 0, 0 },
				duration = { 0.1, 0.1 },
				colors = CORE,
				neon = true,
				facing = "flat",
				fixed = true,
				birth = 1,
				hold = 0.4,
			},
			{
				count = 4,
				countGain = 3,
				size = { 0.22, 0.4 },
				z = { 1, 3 },
				angle = { 140, 220 },
				speed = { 14, 28 },
				gravity = 60,
				duration = { 0.2, 0.32 },
				spin = 500,
				colors = GUARD,
				neon = true,
			},
		},
		-- Attaques qui se croisent : un éclat blanc sans direction, devant les combattants. Ni étoile colorée (coup porté) ni
		-- cadre (coup bloqué)
		Clash = {
			{
				count = 1,
				size = { 1.1, 1.1 },
				z = { 2.4, 2.4 },
				angle = { 0, 0 },
				speed = { 0, 0 },
				duration = { 0.16, 0.16 },
				colors = CORE,
				neon = true,
				facing = "diamond",
				birth = 1,
				hold = 0.35,
			},
			{
				count = 8,
				size = { 0.24, 0.24 },
				stretch = { 2.6, 4.2 },
				x = { 0.8, 0.8 },
				z = { 2.2, 2.2 },
				angle = { 0, 360 },
				speed = { 14, 14 },
				drag = 0.08,
				duration = { 0.2, 0.26 },
				colors = CORE,
				neon = true,
				even = true,
				facing = "along",
				thin = true,
				birth = 1,
				hold = 0.3,
			},
			{
				count = 6,
				size = { 0.16, 0.32 },
				z = { 1, 2.4 },
				angle = { 0, 360 },
				speed = { 10, 20 },
				gravity = 40,
				duration = { 0.2, 0.34 },
				spin = 500,
				colors = CORE,
				neon = true,
				even = true,
			},
		},
		-- Traînée : une bouffée tous les TRAIL_SPACING studs, laissée sur place
		Trail = {
			{
				count = 1,
				size = { 0.375, 0.675 },
				sizeGain = 0.375,
				x = { -0.6, 0.6 },
				y = { -1, 1 },
				z = { -1.6, -0.4 },
				angle = { 150, 210 },
				speed = { 1, 5 },
				duration = { 0.221, 0.357 },
				durationGain = 0.102,
				spin = 160,
				colors = DUST,
				neon = true,
				birth = 1,
				hold = 0.1,
			},
			{
				count = 1,
				size = { 0.3, 0.5 },
				x = { -0.4, 0.4 },
				y = { -0.8, 0.8 },
				z = { -1, 0.5 },
				angle = { 150, 210 },
				speed = { 4, 10 },
				duration = { 0.16, 0.26 },
				spin = 300,
				colors = FIRE,
				neon = true,
				birth = 1,
				hold = 0.1,
				minStrength = 0.5,
			},
		},
		-- Perte de vie : le combattant éclate en blocs à sa couleur, projetés du bord de l'écran vers le stage
		KnockOut = {
			{
				count = 34,
				size = { 0.6, 1.7 },
				x = { 0, 1 },
				y = { -2, 2 },
				z = { -2, 4 },
				angle = { -48, 48 },
				speed = { 14, 48 },
				drag = 0.4,
				gravity = 14,
				duration = { 0.65, 1.15 },
				spin = 420,
				colors = CORE,
				tinted = true,
				birth = 1,
				hold = 0.55,
			},
			{
				count = 9,
				size = { 0.5, 0.8 },
				stretch = { 7, 14 },
				x = { 1, 2 },
				z = { -3, -3 },
				angle = { -60, 60 },
				speed = { 34, 70 },
				drag = 0.16,
				duration = { 0.26, 0.42 },
				colors = CORE,
				neon = true,
				even = true,
				facing = "along",
				thin = true,
				birth = 1,
				hold = 0.3,
			},
			{
				count = 4,
				size = { 0.6, 0.6 },
				z = { -3.5, -3.5 },
				angle = { 0, 360 },
				speed = { 62, 62 },
				drag = 0.18,
				duration = { 0.42, 0.42 },
				colors = CORE,
				neon = true,
				even = true,
				fixed = true,
				facing = "frame",
				thin = true,
				birth = 1,
				hold = 0.25,
				tinted = true,
			},
		},
	} :: { [string]: { Layer } },
}

return EffectsConfig
