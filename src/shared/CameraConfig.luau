-- Réglages de la caméra de combat. Le zoom s'exprime en hauteur de cadre : la hauteur, en studs, de la tranche du
-- plan de combat visible à l'écran (la distance de la caméra s'en déduit avec le champ de vision).
local CameraConfig = {
	-- Champ de vision vertical, en degrés. Bas pour limiter la déformation de perspective sur les bords.
	FIELD_OF_VIEW = 40,

	-- Hauteur de cadre la plus serrée : celle d'un combattant seul (un R15 fait environ 5,5 studs de haut)
	MIN_FRAME_HEIGHT = 30,
	-- Hauteur de cadre la plus large, si le cadre du stage en autorise autant
	MAX_FRAME_HEIGHT = 90,

	-- Marges autour des combattants, mesurées depuis le centre de leur corps (studs)
	MARGIN_X = 12,
	MARGIN_TOP = 12,
	MARGIN_BOTTOM = 6,

	-- Temps de lissage (secondes) : environ le temps mis pour rejoindre la cible. Un seul temps pour la position
	-- et le zoom : lissés à des rythmes différents, le cadre bute sur le bord du stage (cf. docs/stage-camera.md).
	SMOOTH_TIME = 0.3,
}

return CameraConfig
