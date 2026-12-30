-- Échelle de la référence (Super Smash Bros., Nintendo 64) : la seule conversion de tout le dépôt. Toute valeur relevée là-bas
-- s'écrit dans ses unités et passe par ce module (issue #113). Le personnage moyen y mesure 399 unités dans son modèle, que le
-- jeu affiche agrandi de MODEL_SIZE : 447 à l'écran. Voir docs/movement.md, « Échelle de la référence ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)

local BODY_UNITS = 447
local BODY_STUDS = 5.2

local ReferenceScale = {
	-- Hauteur d'un combattant debout, là-bas et ici
	BODY_UNITS = BODY_UNITS,
	BODY_STUDS = BODY_STUDS,
	STUDS_PER_UNIT = BODY_STUDS / BODY_UNITS,
	-- Agrandissement du modèle : il compte aussi dans les distances que donnent les animations, pas dans les autres
	MODEL_SIZE = 1.12,
}

-- Cette méthode permet de convertir une longueur (unités) en studs lorsqu'elle vient des réglages de la référence.
function ReferenceScale.length(units: number): number
	return units * ReferenceScale.STUDS_PER_UNIT
end

-- Cette méthode permet de convertir une distance (unités) en studs lorsqu'elle vient d'une animation de la référence, qui suit la
-- taille du modèle.
function ReferenceScale.animated(units: number): number
	return ReferenceScale.length(units * ReferenceScale.MODEL_SIZE)
end

-- Cette méthode permet de convertir une vitesse (unités par image) en studs/s ; une image dure un tick.
function ReferenceScale.speed(unitsPerFrame: number): number
	return ReferenceScale.length(unitsPerFrame) * MovementConfig.TICK_RATE
end

-- Cette méthode permet de convertir une accélération ou un freinage (unités par image, par image) en studs/s².
function ReferenceScale.acceleration(unitsPerFrame: number): number
	return ReferenceScale.speed(unitsPerFrame) * MovementConfig.TICK_RATE
end

return ReferenceScale
