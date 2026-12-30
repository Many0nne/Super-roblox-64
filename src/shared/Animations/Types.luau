-- Format commun des jeux d'animations : des données simples, lues par Shared.AnimationPlayback (choix de la piste
-- et de sa vitesse de lecture) et par Client.AnimationController (lecture sur l'Animator du personnage).
-- Remplacer une animation = changer une ligne d'un jeu ; la logique ne change pas. Voir docs/animations.md.

-- Une piste : l'asset à lire. Le bouclage vient de l'asset lui-même (le régler par script ne se réplique pas).
export type Clip = {
	-- Identifiant de l'asset, "rbxassetid://…"
	id: string,
	-- Vitesse au sol (studs/s) à laquelle la piste est lue à vitesse 1. Présente : la vitesse de lecture suit la
	-- vitesse réelle du personnage. Égale au recul du pied d'appui, les pieds ne glissent pas ; plus haute, ils
	-- glissent mais les jambes tournent moins vite. Absente : piste sans déplacement.
	groundSpeed: number?,
	-- Famille de cycles en phase (même pied au même instant du cycle) : passer d'une piste à une autre de la même
	-- famille reprend le cycle là où il en était, au lieu de repartir du début
	cycle: string?,
	-- Durée (secondes) du mouvement à ne pas couper au début de la piste (un salto) : un état qui a `waits` la laisse
	-- jouer jusque-là avant de prendre la place
	finish: number?,
}

-- Piste d'entrée : jouée à la place de la piste de l'état pendant ses premiers instants, quand on y arrive depuis un
-- état donné (départ de course, remontée après une réception). Elle pose une pose franche dès la première image et la
-- tient, au lieu d'un simple fondu d'une pose à l'autre.
export type Lead = {
	-- Nom de la piste (clé de `clips`)
	clip: string,
	-- Variante arrière : piste jouée à la place de `clip` quand le combattant entre dans l'état en se déplaçant dos à
	-- son regard (demi-tour en course : il regarde déjà le nouveau sens et glisse encore dans l'ancien)
	backClip: string?,
	-- Durée (secondes) pendant laquelle elle remplace la piste de l'état
	duration: number,
	-- Durée (secondes) du fondu vers la piste d'entrée ; par défaut celui de l'état
	fade: number?,
	-- Durée (secondes) du fondu de la piste d'entrée vers celle de l'état ; par défaut celui de l'état
	release: number?,
	-- Secondes de la piste sautées au départ : n'en jouer que la fin (le redressement, sans la pose tenue)
	offset: number?,
	-- Vrai : si elle joue déjà (suite de l'état d'avant), elle continue au lieu de repartir du début
	continues: boolean?,
}

-- Suite d'un état qui dure : à partir de `at` secondes, `clip` remplace la piste de l'état.
export type Late = {
	clip: string,
	at: number,
	fade: number?,
}

-- Ce que joue un état du mouvement.
export type StateAnimation = {
	-- Nom de la piste (clé de `clips`)
	clip: string,
	-- Variante arrière : piste jouée à la place de `clip` quand le combattant entre dans l'état en se déplaçant dos à
	-- son regard (saut arrière). Le sens est lu à l'entrée et gardé tant que l'état dure. Absente : `clip` dans les
	-- deux sens
	backClip: string?,
	-- Durée (secondes) du fondu vers cette piste ; par défaut celle du jeu
	fade: number?,
	-- Vitesse de lecture des pistes sans `groundSpeed` ; 1 par défaut
	rate: number?,
	-- Vrai : si la piste en cours est de la même famille de cycles que `clip`, elle continue au lieu de laisser la
	-- place à `clip` (freinage, demi-tour : la marche ou la course se poursuit, ralentie)
	keepCycle: boolean?,
	-- Vrai : entrer dans l'état relance la piste du début, même si elle joue déjà (nouveau saut)
	restart: boolean?,
	-- Vrai : si la piste en cours a un `finish` qu'elle n'a pas atteint, elle continue jusque-là (chute après un saut
	-- écourté, dont la montée est plus courte que le salto)
	waits: boolean?,
	-- Pistes d'entrée, par état d'origine
	leads: { [string]: Lead }?,
	-- Suite de l'état passé un certain temps (demi-tour de course : il se retient, puis repart)
	late: Late?,
	-- Durée (secondes) du fondu vers la piste de l'état, par état d'origine ; remplace `fade` pour ces origines
	fadeFrom: { [string]: number }?,
	-- Vitesse de lecture minimale d'une piste calée sur la vitesse au sol ; par défaut `minRate` du jeu
	minRate: number?,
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
