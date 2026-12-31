-- Taille et place du HUD de combat selon l'écran, en fonctions pures. Réglages : Shared.HudConfig. Voir docs/interface.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HudConfig = require(ReplicatedStorage.Shared.HudConfig)

-- Forme du HUD (clé de HudConfig.Styles) et son échelle
export type Layout = { style: string, scale: number }

local HudLayout = {}

-- Cette méthode permet de donner la largeur de la rangée lorsqu'elle porte `count` blocs, avant sa mise à l'échelle.
function HudLayout.rowWidth(style: string, count: number): number
	local blocks = HudConfig.Styles[style]
	return count * blocks.width + math.max(count - 1, 0) * blocks.gap
end

-- Cette méthode permet de mettre une forme à l'échelle lorsque l'écran change : selon sa hauteur, sans dépasser sa largeur.
local function scaleOf(style: string, width: number, height: number, count: number): number
	local scale = HudConfig.Styles[style].scale
	local room = (width - 2 * HudConfig.SIDE_MARGIN) / HudLayout.rowWidth(style, count)
	return math.min(math.clamp(height / scale.height, scale.min, scale.max), room)
end

-- Cette méthode permet de choisir la forme et la taille du HUD lorsque l'écran ou le nombre de combattants change (`width`, `height` : la
-- place hors encoches). Téléphone, ou fenêtre trop étroite pour la grande forme : la petite.
function HudLayout.fit(width: number, height: number, count: number): Layout
	local seats = math.max(count, HudConfig.SEATS)
	local full = scaleOf("Full", width, height, seats)
	local small = math.min(width, height) < HudConfig.COMPACT_BELOW or full < HudConfig.Styles.Full.scale.min
	if not small then
		return { style = "Full", scale = full }
	end
	return { style = "Compact", scale = math.max(scaleOf("Compact", width, height, seats), 0.1) }
end

-- Cette méthode permet de retrouver la place d'un joueur (1 à 4) d'après sa couleur (RVB, 0-255) lorsqu'on dessine son emblème ; nil pour
-- un combattant qui n'en a pas (mannequin de mesure).
function HudLayout.seat(red: number, green: number, blue: number): number?
	for index, color in GameConfig.PLAYER_COLORS do
		local distance = math.max(math.abs(color[1] - red), math.abs(color[2] - green), math.abs(color[3] - blue))
		if distance < 1 then
			return index
		end
	end
	return nil
end

-- Cette méthode permet de donner la largeur approchée du pourcentage lorsqu'on place le point autour duquel il grossit.
function HudLayout.percentWidth(style: string, whole: number): number
	local percent = HudConfig.Styles[style].percent
	local digits = #tostring(math.floor(math.max(whole, 0)))
	return digits * percent.digitWidth + percent.decimalWidth
end

return HudLayout
