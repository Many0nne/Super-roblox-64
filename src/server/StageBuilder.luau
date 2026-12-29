-- Construit les pièces d'un stage à partir de sa table de données (blocs unis, ancrés, dans le plan de combat).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local StageBuilder = {}

-- Cette méthode permet de convertir une couleur RVB (0-255) des données du stage en Color3.
local function toColor(rgb: { number }): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

-- Cette méthode permet de retirer la baseplate et les SpawnLocation d'origine de la place lorsque le stage
-- est construit : ils ne servent plus et gêneraient le combat.
local function clearDefaultPlaceContent()
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end
	for _, child in Workspace:GetChildren() do
		if child:IsA("SpawnLocation") then
			child:Destroy()
		end
	end
end

-- Cette méthode permet de créer le bloc d'une plateforme lorsque le stage est construit ; les plateformes
-- traversables portent un attribut que le déplacement lit pour les laisser passer par le bas.
local function buildPlatform(stage: Types.Stage, platform: Types.Platform): Part
	local rect = platform.rect
	local part = Instance.new("Part")
	part.Name = platform.name
	part.Anchored = true
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Color = toColor(if platform.passThrough then stage.visual.passThroughColor else stage.visual.solidColor)
	part.Size = Vector3.new(rect.right - rect.left, rect.top - rect.bottom, stage.visual.depth)
	part.Position = Vector3.new(
		(rect.left + rect.right) / 2,
		(rect.bottom + rect.top) / 2,
		GameConfig.PLANE_Z + StageGeometry.centerDepth(stage.visual)
	)
	part:SetAttribute(GameConfig.PASS_THROUGH_ATTRIBUTE, platform.passThrough)
	return part
end

-- Cette méthode permet de construire le stage dans Workspace lorsque le serveur démarre ; elle refuse un stage
-- incohérent et retourne le dossier créé, marqué de l'identifiant du stage pour les clients.
function StageBuilder.build(stage: Types.Stage): Folder
	local problems = StageGeometry.validate(stage)
	if #problems > 0 then
		error(string.format("Stage %s invalide : %s", stage.id, table.concat(problems, " ; ")))
	end

	clearDefaultPlaceContent()

	local folder = Instance.new("Folder")
	folder.Name = GameConfig.STAGE_FOLDER
	folder:SetAttribute(GameConfig.STAGE_ID_ATTRIBUTE, stage.id)
	for _, platform in stage.platforms do
		buildPlatform(stage, platform).Parent = folder
	end
	folder.Parent = Workspace
	return folder
end

return StageBuilder
