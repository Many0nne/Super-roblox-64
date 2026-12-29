-- Couleur à donner à une pièce Neon pour que l'écran montre celle qu'on veut. Relevé en jeu le 2026-12-29, à refaire si
-- l'éclairage ou le bloom de la place change (docs/characters.md, « Pièges »). Les couleurs fixes du modèle sont converties à la
-- publication (tools/publish), celle du joueur à l'affichage.
local NeonColor = {}

-- Ce que l'écran montre (0 à 255) pour un gris Neon de 0, STEP, 2 × STEP… Au-delà de MAX, le bloom entoure le personnage d'un
-- halo
local STEP, MAX = 0.04, 0.61
local CURVE = { 10, 10, 10, 11, 16, 26, 41, 63, 90, 120, 153, 181, 203, 220, 232, 241, 250 }

-- Cette méthode permet de convertir un canal (0 à 1) lorsqu'une couleur est convertie : la courbe relevée, lue à l'envers.
function NeonColor.channel(value: number): number
	local wanted = value * 255
	for index = 2, #CURVE do
		local below, above = CURVE[index - 1], CURVE[index]
		if wanted <= above and above > below then
			local ratio = math.max(wanted - below, 0) / (above - below)
			return math.min((index - 2 + ratio) * STEP, MAX)
		end
	end
	return MAX
end

-- Cette méthode permet de donner la couleur Neon qui s'affiche comme `color` lorsqu'une pièce est peinte.
function NeonColor.of(color: Color3): Color3
	return Color3.new(NeonColor.channel(color.R), NeonColor.channel(color.G), NeonColor.channel(color.B))
end

return NeonColor
