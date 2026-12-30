-- Éjection écrite à la main, pour les tests qui ne partent pas d'un coup du kit : vitesse de départ (studs/s), étourdissement et
-- arrêt sur image (ticks) voulus. Chargé par Loader:require, rend une fonction qui reçoit le contexte de chargement du test.
return function(loader)
	local Ejection = loader:require("src/shared/Combat/Ejection")
	local EjectionConfig = loader:require("src/shared/EjectionConfig")
	local MovementConfig = loader:require("src/shared/MovementConfig")
	local speedOfOne = EjectionConfig.STUDS_PER_UNIT * MovementConfig.TICK_RATE

	-- Cette méthode permet de décrire une éjection de vitesse `vx`, `vy` ; l'étourdissement suit la force s'il n'est pas donné.
	return function(vx: number, vy: number, hitstun: number?, hitlag: number?)
		local launch = Ejection.launch({
			force = math.sqrt(vx * vx + vy * vy) / speedOfOne,
			angle = math.deg(math.atan2(vy, math.abs(vx))),
			direction = if vx < 0 then -1 else 1,
		}, false, hitlag or 0)
		launch.hitstun = hitstun or launch.hitstun
		return launch
	end
end
