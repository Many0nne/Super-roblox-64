-- Format commun des jeux d'animations : des données simples, lues par Shared.AnimationPlayback (choix de la piste
-- et de sa vitesse de lecture) et par Client.AnimationController (lecture sur l'Animator du personnage).
-- Remplacer une animation = changer une ligne d'un jeu ; la logique ne change pas. Voir docs/animations.md.

-- Une piste : l'asset à lire. Le bouclage vient de l'asset lui-même (le régler par script ne se réplique pas).
export type Clip = {
	-- Identifiant de l'asset, "rbxassetid://…"
	id: string,
	-- Vitesse au sol (studs/s) à laquelle le pied d'appui ne glisse pas quand la piste est lue à vitesse 1. Présente :
	-- la vitesse de lecture suit la vitesse réelle du personnage. Absente : piste sans déplacement.
	groundSpeed: number?,
	-- Famille de cycles en phase (même pied au même instant du cycle) : passer d'une piste à une autre de la même
	-- famille reprend le cycle là où il en était, au lieu de repartir du début
	cycle: string?,
}

-- Ce que joue un état du mouvement.
export type StateAnimation = {
	-- Nom de la piste (clé de `clips`)
	clip: string,
	-- Durée (secondes) du fondu vers cette piste ; par défaut celle du jeu
	fade: number?,
	-- Vitesse de lecture des pistes sans `groundSpeed` ; 1 par défaut
	rate: number?,
	-- Vrai : si la piste en cours est de la même famille de cycles que `clip`, elle continue au lieu de laisser la
	-- place à `clip` (freinage, demi-tour : la marche ou la course se poursuit, ralentie)
	keepCycle: boolean?,
	-- Vrai : entrer dans l'état relance la piste du début, même si elle joue déjà (nouveau saut)
	restart: boolean?,
}

export type AnimationSet = {
	-- Durée (secondes) du fondu entre deux pistes quand l'état n'en donne pas
	fade: number,
	-- Bornes de la vitesse de lecture des pistes calées sur la vitesse au sol
	minRate: number,
	maxRate: number,
	clips: { [string]: Clip },
	-- Correspondance état du mouvement (Movement.States) -> animation
	states: { [string]: StateAnimation },
}

return {}
