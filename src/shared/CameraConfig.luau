-- Réglages de la caméra de combat, transposés de la référence (Super Smash Bros., Nintendo 64 ; issue #114). Les longueurs
-- sont écrites dans ses unités (Shared.ReferenceScale).
-- Relevé complet et écarts : docs/stage-camera.md, « Règles de la référence ».

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)

local length = ReferenceScale.length
-- Hauteur d'un combattant debout (studs)
local BODY = ReferenceScale.BODY_STUDS

local CameraConfig = {
	-- Champ de vision vertical, en degrés
	FIELD_OF_VIEW = 38,

	-- Hauteur de cadre la plus serrée (un combattant y fait 26 % de l'image) et la plus large
	MIN_FRAME_HEIGHT = length(1722),
	MAX_FRAME_HEIGHT = length(20660),

	-- Place gardée autour de chaque combattant, depuis le centre de son corps : devant son regard, derrière lui, et
	-- au-dessus comme en dessous. Multipliée par MARGIN_BY_COUNT
	MARGIN_AHEAD = length(1000),
	MARGIN_BEHIND = length(700),
	MARGIN_VERTICAL = length(700),
	-- Multiplicateur des marges selon le nombre de combattants cadrés ; au-delà du dernier rang, le dernier vaut
	MARGIN_BY_COUNT = { 1.5, 1.32, 1.16, 1 },

	-- Un combattant qui ne fait rien depuis REST_DELAY secondes prend moins de place : ses marges sont multipliées par
	-- REST_MARGIN_SCALE. Il est immobile tant qu'il reste à moins de REST_TOLERANCE studs du même point
	REST_DELAY = 2,
	REST_MARGIN_SCALE = 0.75,
	REST_TOLERANCE = 0.1,

	-- Cadre large : son centre descend vers le sol (y = 0) de cette part de sa hauteur. Rien tant que la plus grande
	-- demi-étendue (marges comprises) est sous LOWERING_FROM, tout à partir de LOWERING_TO
	LOWERING_SHARE = 0.1364,
	LOWERING_FROM = length(1000),
	LOWERING_TO = length(2000),

	-- Sans combattant à cadrer : hauteur du cadre, centré sur l'origine du stage
	EMPTY_FRAME_HEIGHT = length(4000),
	-- Durée (secondes) pendant laquelle le point de sortie d'un combattant éjecté reste cadré
	EXIT_HOLD = 0.75,
	-- Durée (secondes) pendant laquelle la place d'un combattant absent sans être éjecté (changement de personnage,
	-- chargement) reste cadrée ; le dernier cadre aussi, quand il ne reste personne. Au-delà, c'est une vraie absence
	ABSENCE_HOLD = 3,

	-- Retard (secondes) du cadre sur un mouvement régulier : le même pour la position et le zoom. Un resserrement attend
	-- en plus ZOOM_IN_DELAY, un élargissement part tout de suite
	SMOOTH_TIME = 0.16,
	ZOOM_IN_DELAY = 0.21,

	-- Propre à ce jeu : du centre du corps à la tête et aux pieds, que le cadre ne coupe pas et dégage des panneaux de vies ;
	-- place gardée au-dessus du plus haut quand il le fait
	HEAD = 0.5 * BODY,
	FEET = 0.56 * BODY,
	HUD_HEAD_ROOM = 1.75 * BODY,
}

return CameraConfig
