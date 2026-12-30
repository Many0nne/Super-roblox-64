-- Tremblements de l'image (issue #120), relevés dans la décompilation publique de Super Smash Bros. (Nintendo 64) ; aucun code
-- repris. Longueurs dans ses unités (Shared.ReferenceScale), durées en images de 1/60 s. Voir docs/effects.md, « Tremblement ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ReferenceScale = require(ReplicatedStorage.Shared.ReferenceScale)

return {
	-- Force de chaque évènement. Un coup ordinaire n'en a pas, même fort
	Forces = table.freeze({
		-- Coup vers le bas qui fait rebondir une cible au sol
		Bounce = 0,
		-- Corps qui s'écrase au sol, projection
		Crash = 1,
		Throw = 1,
		-- Bouclier brisé, sortie des limites par un côté ou par le bas
		ShieldBreak = 2,
		Exit = 2,
	}),
	-- Images entre deux points d'une courbe ; entre eux, la valeur va tout droit
	STEP_TICKS = 2,
	-- Points de chaque force : décalage vertical puis horizontal
	CURVES = {
		-- stylua: ignore
		[0] = {
			{ 0, 0 }, { 27, 0 }, { -21, 0 }, { 27, 0 }, { -21, 0 }, { 27, 0 }, { -21, 0 }, { 27, 0 }, { -21, 0 }, { 0, 0 },
		},
		-- stylua: ignore
		[1] = {
			{ 0, 0 }, { 96.3, 0 }, { -74.2, 27.5 }, { 50.5, -39.4 }, { 0.1, 49.2 }, { -17.5, -37.2 }, { 28, 21.6 }, { -27.1, -11.8 },
			{ 24.4, 0 }, { -17.2, 7 }, { 11.2, -8.6 }, { 0, 10.1 }, { -3.4, -7.3 }, { 5.4, 4 }, { -5, -2.1 }, { 0, 0 },
		},
		-- stylua: ignore
		[2] = {
			{ 0, 0 }, { 160.5, 0 }, { -123.6, 54.9 }, { 84.1, -78.9 }, { 0.1, 98.4 }, { -30.6, -78.2 }, { 51.9, 48 }, { -53.1, -27.8 },
			{ 50.8, 0 }, { -38.2, 18.6 }, { 26.7, -24.6 }, { -0.1, 30.9 }, { -9.5, -24.3 }, { 16.3, 14.7 }, { -16.7, -8.2 }, { 0, 0 },
		},
	} :: { [number]: { { number } } },
	-- Distance de la caméra (studs) au-delà de laquelle le décalage grandit avec elle : il garde sa taille à l'écran
	FAR_DISTANCE = ReferenceScale.length(6500),
}
