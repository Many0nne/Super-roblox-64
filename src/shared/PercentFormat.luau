-- Mise en forme du pourcentage de dégâts en fonction pure : partie entière et décimale (au dixième le plus proche),
-- pour que le HUD affiche les petits coups non entiers (1,5 %). Voir docs/combat.md.
local PercentFormat = {}

-- Marge qui absorbe les erreurs de flottant (0,1 + 0,2 ; 12,05 stocké un peu en dessous) avant l'arrondi.
local EPSILON = 1e-6

-- Cette méthode permet de découper un pourcentage en partie entière et chiffre décimal lorsque le HUD l'affiche :
-- arrondi au dixième le plus proche (la moitié monte), jamais négatif.
function PercentFormat.split(percent: number): (number, number)
	local tenths = math.floor(math.max(percent, 0) * 10 + 0.5 + EPSILON)
	return tenths // 10, tenths % 10
end

return PercentFormat
