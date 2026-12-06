-- Premier personnage : polyvalent, valeurs réglées pour ce jeu et le stage de test (plateformes à 12 et 22 studs).
-- Repères : le saut haut seul atteint la plateforme basse, saut haut + saut en l'air atteignent la plus haute.
-- Les valeurs mesurées (hauteurs, durées) sont dans docs/movement.md ; `lune run tools/measure-movement.luau` les recalcule.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Characters.Types)

local Novice: Types.Character = {
	id = "Novice",
	movement = {
		walkSpeed = 13,
		runSpeed = 30,
		groundAcceleration = 260,
		groundDeceleration = 220,
		turnDeceleration = 400,

		airMaxSpeed = 24,
		airAcceleration = 110,
		airDeceleration = 30,

		gravity = 180,
		maxFallSpeed = 62,
		fastFallSpeed = 100,

		jumpSquatTicks = 3,
		jumpSpeed = 71,
		shortHopSpeed = 46,
		jumpReleaseSpeed = 20,
		airJumpSpeed = 66,
		airJumps = 1,

		landingTicks = 4,

		-- Rig R15 en blocs vu de profil : 1 stud d'épaisseur, 5,2 studs de haut (mesuré en jeu)
		bodyHalfWidth = 0.5,
		bodyHeight = 5.2,

		weight = 100,
	},
}

return Novice
