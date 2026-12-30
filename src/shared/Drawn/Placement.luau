-- Où poser ce qui accompagne un personnage dessiné, en fonctions pures : place d'une pièce dans un dessin, ombre au sol, corps
-- d'une proie pendue à l'hameçon. Voir docs/characters.md, « Du modèle au jeu ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DrawnConfig = require(ReplicatedStorage.Shared.DrawnConfig)
local Types = require(ReplicatedStorage.Shared.Drawings.Types)

local Placement = {}

-- Cette méthode permet de donner la place d'une pièce dans le repère du personnage (pieds à l'origine) lorsqu'un dessin la
-- montre ; nil si elle y est cachée.
function Placement.piece(pose: Types.Pose, piece: Types.Piece): CFrame?
	local at = pose[piece.owner]
	if not at then
		return nil
	end
	local center = piece.center
	local stretch = Placement.stretch(pose, piece)
	return CFrame.new(0, at[1], at[2])
		* CFrame.Angles(at[3], 0, 0)
		* CFrame.new(center[1], center[2], center[3] * stretch)
end

-- Cette méthode permet de donner l'allongement d'une pièce dans sa longueur (1 : sa taille publiée) lorsqu'un dessin la montre : le fil de
-- la souris va jusqu'à sa cible sans que le personnage avance.
function Placement.stretch(pose: Types.Pose, piece: Types.Piece): number
	local at = pose[piece.owner]
	return at and at[4] or 1
end

-- Cette méthode permet de donner la taille (part de la taille au sol) et la transparence de l'ombre lorsque le personnage est à
-- `height` studs au-dessus d'un bloc ; nil trop haut ou dans le vide.
function Placement.shadow(height: number): (number?, number)
	if height >= DrawnConfig.SHADOW_REACH then
		return nil, 1
	end
	local rise = math.max(height, 0) / DrawnConfig.SHADOW_REACH
	local scale = 1 - (1 - DrawnConfig.SHADOW_MIN_SCALE) * rise
	return scale, DrawnConfig.SHADOW_TRANSPARENCY + (1 - DrawnConfig.SHADOW_TRANSPARENCY) * rise
end

-- Cette méthode permet de pendre un corps par la poitrine lorsqu'un hameçon le tient : `forward` et `height`, place de
-- l'hameçon devant ses pieds ; `lean`, bascule en arrière (degrés). Rend le mouvement du bassin autour des hanches.
function Placement.hang(forward: number, height: number, lean: number): CFrame
	local chest = DrawnConfig.HOOK_CHEST
	local angle = math.rad(lean)
	local chestForward = chest.forward * math.cos(angle) - chest.up * math.sin(angle)
	local chestUp = chest.forward * math.sin(angle) + chest.up * math.cos(angle)
	local up = height - DrawnConfig.HOOK_HIP_HEIGHT - chestUp
	-- Le rig regarde vers -Z
	return CFrame.new(0, up, chestForward - forward) * CFrame.Angles(angle, 0, 0)
end

return Placement
