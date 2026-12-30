-- Réglages d'affichage des personnages dessinés (Client.DrawnFighters, Client.DrawnMeshes). Distances en studs. Rien ici ne
-- change les règles du jeu. Voir docs/characters.md, « Du modèle au jeu ».
return {
	-- Matière sans ombrage : les blancs et les noirs restent francs quel que soit l'éclairage
	MATERIAL = Enum.Material.Neon,
	-- Un personnage dessiné est plat : deux d'entre eux au même endroit mêleraient leurs couches. Chacun a son plan, celui du
	-- joueur local devant ; écart entre deux plans (un personnage fait 0,53 d'épaisseur)
	DEPTH_STEP = 0.6,
	-- L'explosion passe devant les personnages
	BLAST_DEPTH = 0.6,
	-- Où attendent les pièces cachées : affichées loin sous le stage, elles restent en mémoire et reviennent sans délai
	PARK_HEIGHT = -5000,
	-- Maillages demandés en même temps au chargement (tous : une vague de plus coûte une image, longue au démarrage), essais
	-- pour chacun et attente entre deux (secondes)
	LOADERS = 128,
	LOAD_TRIES = 3,
	LOAD_RETRY_DELAY = 1,
	-- Pieds tenus pour posés à cette hauteur au plus, sans monter plus vite que cela (studs/s) : un combattant qui traverse une
	-- plateforme en sautant n'y est pas posé
	GROUND_TOLERANCE = 0.15,
	GROUND_MAX_RISE = 1,

	-- Ombre au sol : disque sombre sous le personnage, plus petit et plus pâle à mesure qu'il monte, absent au-delà de
	-- SHADOW_REACH et dans le vide
	SHADOW_COLOR = Color3.fromRGB(12, 16, 30),
	SHADOW_WIDTH = 2.6,
	SHADOW_DEPTH = 1.5,
	SHADOW_THICKNESS = 0.04,
	SHADOW_TRANSPARENCY = 0.55,
	SHADOW_REACH = 20,
	-- Part de sa taille gardée tout en haut
	SHADOW_MIN_SCALE = 0.45,

	-- Proie à l'hameçon : point de la poitrine où il se plante, depuis les hanches (avance, hauteur), hauteur des hanches
	-- debout, et bascule en arrière (degrés) d'un corps articulé et d'un corps d'une pièce (mannequin)
	HOOK_CHEST = { forward = 0.5, up = 1.1 },
	HOOK_HIP_HEIGHT = 2,
	HOOK_LEAN = 25,
	HOOK_LEAN_RIGID = 50,
	-- Écart au plus entre un combattant tenu et celui qui le tient
	HOOK_REACH = 5,
	-- Avance de l'hameçon devant sa proie (studs) à partir de laquelle il l'a fait passer derrière lui : elle est à 2 studs de son teneur
	HOOK_BEYOND = 2,
	-- Où un personnage dessiné pend à l'hameçon quand il est pris, dans son repère (tools/blender/chud_states.py, HOOKED_AT et le bout de fil)
	HOOK_USUAL = { 0.26, 2.92 },
}
