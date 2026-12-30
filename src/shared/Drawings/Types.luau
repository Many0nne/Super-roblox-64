-- Format d'un personnage dessiné : des pièces plates publiées une fois comme maillages, et des dessins en données (place de
-- chaque pièce, pistes image par image). Rien n'est interpolé d'un dessin à l'autre. Voir docs/characters.md, « Du modèle au
-- jeu ».

-- Pièce : un maillage publié. `owner` : la pièce du modèle dont elle vient (elle bouge avec) ; `center` : son centre dans le
-- repère du personnage au repos, `half` : sa demi-étendue ; `tint` : elle prend la couleur du joueur ; `free` : sans corps (bombe,
-- explosion, titre). `body` : partie du corps qu'elle montre (CORE : tronc ou tête ; sinon un membre, « LeftArm »...), `tip` : le bout de
-- ce membre ; un accessoire n'en a pas
export type Piece = {
	name: string,
	owner: string,
	center: { number },
	half: { number },
	body: string?,
	tip: boolean?,
	tint: string?,
	free: boolean?,
}

-- Dessin : place de chaque pièce montrée (hauteur, recul, angle en radians autour de l'axe latéral, puis allongement vers l'avant s'il ne vaut
-- pas 1) ; absente, elle est cachée
export type Pose = { [string]: { number } }

-- Piste : numéro du dessin de chaque image (60 par seconde) ; `mirrored` : images (de, à) montrées en miroir (coup qui frappe derrière
-- lui) ; `hooks` : images (de, à) où sa proie pend ailleurs qu'à `hook`, et où (avance, hauteur, avant miroir)
export type Track = { loop: boolean, frames: { number }, mirrored: { { number } }?, hooks: { { number } }? }

-- Pièce qui ne se montre qu'entre deux charges d'un smash (ticks, fin exclue ; sans fin : jusqu'au bout)
export type ChargeLevel = { part: string, fromTick: number, untilTick: number? }

-- Effets dessinés : objet en vol, explosion (un dessin après l'autre, durées en images), titre au-dessus de son centre
export type Objects = {
	bomb: string,
	blast: { { part: string, frames: number } },
	title: { part: string, above: number, frames: { number } },
}

-- Maillage publié : identifiant de l'asset, et empreinte de la géométrie envoyée (tools/publish)
export type Mesh = { id: number, hash: string }

export type Set = {
	pieces: { Piece },
	poses: { Pose },
	tracks: { [string]: Track },
	-- Piste d'entrée d'un état selon l'état d'origine (`*` : n'importe lequel)
	leads: { [string]: { [string]: string } },
	chargeLevels: { ChargeLevel },
	objects: Objects,
	-- Point où il tient sa proie, dans son repère (avance, hauteur)
	hook: { number },
	-- Pièce du dessin de la proie qui ne se montre que si celui qui la tient a un hameçon
	hookPart: string,
	-- Rayon de la plus petite bulle de bouclier qui le contient
	bubbleRadius: number,
	-- Maillages publiés, par nom de pièce
	meshes: { [string]: Mesh },
}

return { CORE = "Core" }
