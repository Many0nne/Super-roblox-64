-- Format commun des stages : des données simples dans le plan X/Y, lues par le serveur (construction des pièces),
-- la caméra (zone de suivi) et la simulation de mouvement (collisions, limites d'éjection).

-- Rectangle aligné sur les axes du plan de combat, en studs.
export type Rect = {
	left: number,
	right: number,
	bottom: number,
	top: number,
}

-- Bloc du stage. `passThrough` : on le traverse par le bas et on en descend avec la touche bas ; sinon il est plein.
export type Platform = {
	name: string,
	rect: Rect,
	passThrough: boolean,
}

-- Point d'apparition : position des pieds du combattant, et sens du regard (1 = vers +X, -1 = vers -X).
export type SpawnPoint = {
	x: number,
	y: number,
	facing: number,
}

-- Rendu des blocs (sans effet sur la simulation) : profondeur en Z, avancée de la face avant vers la caméra depuis le plan
-- de combat, et couleurs RVB (0-255).
export type Visual = {
	depth: number,
	front: number,
	solidColor: { number },
	passThroughColor: { number },
}

export type Stage = {
	id: string,
	platforms: { Platform },
	-- Un combattant qui sort de ce rectangle perd une vie
	blastZone: Rect,
	-- La caméra suit un combattant jusqu'à ce rectangle ; elle montre un peu au-delà (ses marges)
	cameraBounds: Rect,
	spawnPoints: { SpawnPoint },
	-- Point où s'arrête le socle d'un combattant qui revient après une vie perdue : ses pieds (Shared.RebirthConfig)
	rebirthPoint: { x: number, y: number },
	visual: Visual,
}

return {}
