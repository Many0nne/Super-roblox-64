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

-- Piste d'entrée : jouée à la place de la piste de l'état pendant ses premiers instants, quand on y arrive depuis un
-- état donné (départ de course, remontée après une réception). Elle pose une pose franche dès la première image et la
-- tient, au lieu d'un simple fondu d'une pose à l'autre.
export type Lead = {
	-- Nom de la piste (clé de `clips`)
	clip: string,
	-- Durée (secondes) pendant laquelle elle remplace la piste de l'état
	duration: number,
	-- Durée (secondes) du fondu vers la piste d'entrée ; par défaut celui de l'état
	fade: number?,
	-- Durée (secondes) du fondu de la piste d'entrée vers celle de l'état ; par défaut celui de l'état
	release: number?,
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
	-- Pistes d'entrée, par état d'origine
	leads: { [string]: Lead }?,
	-- Durée (secondes) du fondu vers la piste de l'état, par état d'origine ; remplace `fade` pour ces origines
	fadeFrom: { [string]: number }?,
	-- Vitesse de lecture minimale d'une piste calée sur la vitesse au sol ; par défaut `minRate` du jeu
	minRate: number?,
}

-- Pistes d'un coup, à la place de sa pose provisoire (Client.PoseController). Une image = un tick de la simulation :
-- l'image 0 est le premier tick de la préparation, et la lecture suit la simulation (arrêt sur image compris).
export type MoveAnimation = {
	-- Nom de la piste (clé de `clips`), et sa durée en ticks : préparation + fenêtre active + récupération du coup
	clip: string,
	ticks: number,
	-- Durée (secondes) du fondu vers cette piste, par défaut celle du jeu ; et de celui vers la piste qui la suit, par
	-- défaut celui de l'état d'arrivée (court si la piste finit sur la pose qui suit)
	fade: number?,
	release: number?,
	-- Smash : piste bouclée tenue pendant la charge, et fondu vers elle
	charge: string?,
	chargeFade: number?,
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
	-- Coups qui ont leur piste, par emplacement du kit ; un coup absent garde sa pose provisoire
	moves: { [string]: MoveAnimation }?,
}

return {}
