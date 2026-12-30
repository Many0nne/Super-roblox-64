-- Géométrie des stages en fonctions pures (aucun accès à workspace) : contrôles de cohérence et tests de position.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Stages.Types)

local StageGeometry = {}

-- Cette méthode permet de savoir si un point du plan est dans un rectangle (bords compris) lorsque l'on teste
-- une position de combattant ou un point d'apparition.
function StageGeometry.rectContains(rect: Types.Rect, x: number, y: number): boolean
	return x >= rect.left and x <= rect.right and y >= rect.bottom and y <= rect.top
end

-- Cette méthode permet de savoir si un rectangle en contient entièrement un autre lorsque l'on vérifie
-- l'emboîtement des zones d'un stage.
function StageGeometry.rectContainsRect(outer: Types.Rect, inner: Types.Rect): boolean
	return inner.left >= outer.left
		and inner.right <= outer.right
		and inner.bottom >= outer.bottom
		and inner.top <= outer.top
end

-- Cette méthode permet de savoir si un combattant a quitté les limites d'éjection lorsque le serveur décide
-- de le faire réapparaître.
function StageGeometry.isOutsideBlastZone(stage: Types.Stage, x: number, y: number): boolean
	return not StageGeometry.rectContains(stage.blastZone, x, y)
end

-- Cette méthode permet de trouver le bloc sur lequel repose un point (pieds posés sur le dessus) lorsque
-- l'on vérifie qu'un point d'apparition n'est pas dans le vide.
function StageGeometry.platformUnder(stage: Types.Stage, x: number, y: number): Types.Platform?
	for _, platform in stage.platforms do
		local rect = platform.rect
		if x >= rect.left and x <= rect.right and math.abs(y - rect.top) < 1e-6 then
			return platform
		end
	end
	return nil
end

-- Cette méthode permet de donner la hauteur d'un point au-dessus du dessus de bloc le plus proche sous lui (0 : posé) lorsque
-- l'on veut savoir ce qui reste de place sous des pieds ; `margin` élargit les blocs de chaque côté. Infinie dans le vide.
function StageGeometry.heightAbove(stage: Types.Stage, x: number, y: number, margin: number): number
	local height = math.huge
	for _, platform in stage.platforms do
		local rect = platform.rect
		-- Petite tolérance : des pieds posés, vus à travers le réseau, passent un peu sous le dessus du bloc
		if x >= rect.left - margin and x <= rect.right + margin and y >= rect.top - 0.1 then
			height = math.min(height, math.max(y - rect.top, 0))
		end
	end
	return height
end

-- Cette méthode permet de lister les incohérences d'un stage (liste vide = stage valide) lorsqu'un test ou
-- le serveur le charge : rectangles inversés, zones mal emboîtées, points d'apparition dans le vide.
function StageGeometry.validate(stage: Types.Stage): { string }
	local problems = {}
	-- Cette méthode permet de noter un problème lorsqu'une condition de cohérence n'est pas remplie.
	local function check(cond: boolean, message: string)
		if not cond then
			table.insert(problems, message)
		end
	end
	-- Cette méthode permet de refuser un rectangle vide ou inversé lorsqu'une zone du stage est contrôlée.
	local function checkRect(name: string, rect: Types.Rect)
		check(rect.left < rect.right and rect.bottom < rect.top, name .. " : rectangle vide ou inversé")
	end

	checkRect("blastZone", stage.blastZone)
	checkRect("cameraBounds", stage.cameraBounds)
	check(
		StageGeometry.rectContainsRect(stage.blastZone, stage.cameraBounds),
		"cameraBounds dépasse des limites d'éjection"
	)

	local solidCount = 0
	for _, platform in stage.platforms do
		checkRect(platform.name, platform.rect)
		check(
			StageGeometry.rectContainsRect(stage.cameraBounds, platform.rect),
			platform.name .. " : hors de la zone de suivi de la caméra"
		)
		if not platform.passThrough then
			solidCount += 1
		end
	end
	check(solidCount >= 1, "aucun sol plein")

	check(#stage.spawnPoints >= 1, "aucun point d'apparition")
	for index, spawn in stage.spawnPoints do
		check(
			StageGeometry.platformUnder(stage, spawn.x, spawn.y) ~= nil,
			string.format("point d'apparition %d : pas posé sur un bloc", index)
		)
		check(
			spawn.facing == 1 or spawn.facing == -1,
			string.format("point d'apparition %d : facing vaut 1 ou -1", index)
		)
	end

	local rebirth = stage.rebirthPoint
	check(
		StageGeometry.rectContains(stage.cameraBounds, rebirth.x, rebirth.y),
		"rebirthPoint : hors de la zone de suivi de la caméra"
	)
	for _, platform in stage.platforms do
		check(rebirth.y > platform.rect.top, "rebirthPoint : pas au-dessus de " .. platform.name)
	end

	check(stage.visual.depth > 0, "visual.depth doit être positif")
	check(
		stage.visual.front > 0 and stage.visual.front <= stage.visual.depth,
		"visual.front : la face avant passe devant le plan de combat, sans dépasser la profondeur du bloc"
	)
	return problems
end

-- Cette méthode permet de donner le centre en Z d'un bloc, depuis le plan de combat, lorsqu'il est construit : sa face
-- avant s'arrête à `front`, toute son épaisseur part derrière.
function StageGeometry.centerDepth(visual: Types.Visual): number
	return visual.front - visual.depth / 2
end

return StageGeometry
