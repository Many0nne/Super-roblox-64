-- Premier personnage : polyvalent, valeurs réglées pour ce jeu et le stage de test (plateformes à 12 et 22 studs).
-- Repères : le saut haut seul atteint la plateforme basse, saut haut + saut en l'air atteignent la plus haute.
-- Les valeurs mesurées (hauteurs, durées) sont dans docs/movement.md ; `lune run tools/measure-movement.luau` les recalcule.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Characters.Types)

local Novice: Types.Character = {
	id = "Novice",
	movement = {
		walkSpeed = 10,
		runSpeed = 24,
		groundAcceleration = 208,
		groundDeceleration = 176,
		turnDeceleration = 320,

		airMaxSpeed = 19,
		airAcceleration = 88,
		airDeceleration = 24,

		-- Gravité modérée : le saut haut dure près d'une seconde. Les vitesses de saut en découlent, pour des
		-- hauteurs de 13,4 (haut), 5,5 (court) et 11,5 studs (en l'air)
		gravity = 120,
		maxFallSpeed = 45,
		fastFallSpeed = 70,

		jumpSquatTicks = 3,
		jumpSpeed = 57.8,
		shortHopSpeed = 37.4,
		jumpReleaseSpeed = 16,
		airJumpSpeed = 53.5,
		airJumps = 1,

		landingTicks = 4,

		-- Rig R15 en blocs vu de profil : 1 stud d'épaisseur, 5,2 studs de haut (mesuré en jeu)
		bodyHalfWidth = 0.5,
		bodyHeight = 5.2,

		weight = 100,
	},
	-- Animations provisoires : pistes R15 par défaut de Roblox (docs/animations.md)
	animationSet = "DefaultR15",
}

return Novice
