-- Déplacement de la sélection dans un écran, en fonctions pures : à la croix, au stick ou aux flèches, on va au bouton le plus proche dans
-- la direction demandée. Les boutons sont des rectangles (Shared.Menus.MenuLayout). Voir docs/interface.md, « Menus ».

-- Bouton : son identifiant et son rectangle (coin haut gauche, taille). `guarded` : il coûte cher (quitter la partie), on n'y arrive de haut en
-- bas que s'il n'y a rien d'autre. `undoes` : il défait quelque chose (retirer un bot), la sélection n'y tombe jamais d'elle-même
export type Item = {
	id: string,
	x: number,
	y: number,
	width: number,
	height: number,
	guarded: boolean?,
	undoes: boolean?,
}

local FocusMap = {}

-- Un écart de travers compte plus qu'un écart dans la direction demandée
local AHEAD_WEIGHT, SIDE_WEIGHT = 1.5, 2
-- De côté, un bouton de la même ligne passe avant tous les autres, si loin soit-il ; un bouton gardé, après tous les autres
local LAST_RESORT = 1e5
-- De côté, écart de travers admis en part de l'écart demandé : on reste à peu près sur la même ligne
local SIDE_LIMIT = 0.5
-- Écart (points) sous lequel deux boutons sont tenus pour alignés
local ALIGNED = 4

-- Cette méthode permet de donner l'écart qui sépare deux intervalles lorsqu'on cherche si deux boutons se font face ; 0 s'ils se
-- recouvrent.
local function gap(from: number, size: number, otherFrom: number, otherSize: number): number
	return math.max(otherFrom - (from + size), from - (otherFrom + otherSize), 0)
end

-- Cette méthode permet de trouver un bouton par son identifiant lorsqu'il est sélectionné ou activé.
function FocusMap.find(items: { Item }, id: string?): Item?
	for _, item in items do
		if item.id == id then
			return item
		end
	end
	return nil
end

-- Cette méthode permet de changer de bouton lorsqu'une direction est demandée (`dx`, `dy` : -1, 0 ou 1) : le plus proche de ce côté. S'il
-- n'y en a pas, vers le haut ou le bas on revient par l'autre bord ; sur les côtés on ne bouge pas.
function FocusMap.move(items: { Item }, id: string?, dx: number, dy: number): string?
	local from = FocusMap.find(items, id)
	if not from then
		return if items[1] then items[1].id else nil
	end
	local limit = if dx ~= 0 then SIDE_LIMIT else math.huge
	local best, bestScore = nil, math.huge
	local farthest, farthestScore = nil, -math.huge
	for _, item in items do
		if item ~= from then
			local alongX = (item.x + item.width / 2) - (from.x + from.width / 2)
			local alongY = (item.y + item.height / 2) - (from.y + from.height / 2)
			local ahead = alongX * dx + alongY * dy
			local side = if dx ~= 0
				then gap(from.y, from.height, item.y, item.height)
				else gap(from.x, from.width, item.x, item.width)
			local offset = math.abs(if dx ~= 0 then alongY else alongX)
			local isLast = if dx ~= 0 then side > 0 else item.guarded == true
			local score = AHEAD_WEIGHT * ahead + SIDE_WEIGHT * side + 0.2 * offset + (if isLast then LAST_RESORT else 0)
			if ahead > ALIGNED and side <= limit * ahead and score < bestScore then
				best, bestScore = item.id, score
			elseif dy ~= 0 and ahead < -ALIGNED and -ahead - SIDE_WEIGHT * side > farthestScore then
				farthest, farthestScore = item.id, -ahead - SIDE_WEIGHT * side
			end
		end
	end
	return best or farthest or from.id
end

-- Cette méthode permet de garder un bouton sélectionné lorsque l'écran change sous lui : le même s'il existe encore, sinon le plus proche de
-- là où il était, sinon `fallback`.
function FocusMap.keep(items: { Item }, before: Item?, id: string?, fallback: string?): string?
	if FocusMap.find(items, id) then
		return id
	elseif not before then
		return if FocusMap.find(items, fallback) then fallback elseif items[1] then items[1].id else nil
	end
	local best, bestDistance = nil, math.huge
	for _, item in items do
		local dx = (item.x + item.width / 2) - (before.x + before.width / 2)
		local dy = (item.y + item.height / 2) - (before.y + before.height / 2)
		local distance = dx * dx + dy * dy
		if distance < bestDistance and not item.undoes and not item.guarded then
			best, bestDistance = item.id, distance
		end
	end
	return best
end

return FocusMap
