-- Mannequin de test (Studio seulement) : un deuxième « combattant » immobile, cadré par la caméra, que l'on déplace
-- par ses attributs (PlanePosition, Enabled) ou par les touches de debug du client, pour vérifier le cadrage.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local TestDummy = {}

-- Hauteur du centre du corps au-dessus des pieds (studs), comme un R15 standard
local ROOT_HEIGHT = 3
local BODY_COLOR = Color3.fromRGB(226, 88, 88)

-- Blocs de la silhouette : taille et position par rapport au centre du corps
local BODY_PARTS = {
	{ name = "Torso", size = Vector3.new(2, 2, 1), offset = Vector3.new(0, 0, 0) },
	{ name = "Head", size = Vector3.new(1.2, 1.2, 1.2), offset = Vector3.new(0, 1.6, 0) },
	{ name = "LeftArm", size = Vector3.new(1, 2, 1), offset = Vector3.new(-1.5, 0, 0) },
	{ name = "RightArm", size = Vector3.new(1, 2, 1), offset = Vector3.new(1.5, 0, 0) },
	{ name = "LeftLeg", size = Vector3.new(1, 2, 1), offset = Vector3.new(-0.5, -2, 0) },
	{ name = "RightLeg", size = Vector3.new(1, 2, 1), offset = Vector3.new(0.5, -2, 0) },
}

-- Cette méthode permet de créer un bloc ancré et sans collision du mannequin lorsque sa silhouette est assemblée.
local function createPart(name: string, size: Vector3, offset: Vector3, transparency: number): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Position = offset
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = BODY_COLOR
	part.Transparency = transparency
	return part
end

-- Cette méthode permet d'assembler le modèle du mannequin (silhouette de la taille d'un R15) lorsque le serveur
-- démarre dans Studio ; son HumanoidRootPart invisible est le point que la caméra cadre.
local function createModel(): Model
	local model = Instance.new("Model")
	model.Name = DebugConfig.DUMMY_NAME
	local root = createPart("HumanoidRootPart", Vector3.new(2, 2, 1), Vector3.zero, 1)
	root.Parent = model
	model.PrimaryPart = root
	for _, body in BODY_PARTS do
		createPart(body.name, body.size, body.offset, 0).Parent = model
	end
	return model
end

-- Cette méthode permet d'appliquer les attributs du mannequin (position, présence) à son modèle lorsqu'ils
-- changent : retiré, il devient invisible et la caméra ne le cadre plus.
local function apply(model: Model)
	local position = model:GetAttribute(DebugConfig.DUMMY_POSITION_ATTRIBUTE)
	local enabled = model:GetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE) == true
	if typeof(position) == "Vector2" then
		model:PivotTo(CFrame.new(position.X, position.Y, GameConfig.PLANE_Z))
	end
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and part ~= model.PrimaryPart then
			part.Transparency = if enabled then 0 else 1
		end
	end
	if enabled then
		CollectionService:AddTag(model, GameConfig.FIGHTER_TAG)
	else
		CollectionService:RemoveTag(model, GameConfig.FIGHTER_TAG)
	end
end

-- Cette méthode permet de traiter une demande de debug du client ("move" vers un point du plan, ou "toggle")
-- lorsqu'elle arrive par le RemoteEvent ; la position est bornée aux limites d'éjection du stage.
local function onRequest(model: Model, stage: Types.Stage, action: unknown, x: unknown, y: unknown)
	if action == "toggle" then
		local enabled = model:GetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE) == true
		model:SetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE, not enabled)
	elseif action == "move" and typeof(x) == "number" and typeof(y) == "number" and x == x and y == y then
		local zone = stage.blastZone
		model:SetAttribute(
			DebugConfig.DUMMY_POSITION_ATTRIBUTE,
			Vector2.new(math.clamp(x, zone.left, zone.right), math.clamp(y, zone.bottom, zone.top))
		)
	end
end

-- Cette méthode permet de créer le mannequin sur le dernier point d'apparition du stage et d'écouter ses
-- commandes lorsque le serveur démarre dans Studio.
function TestDummy.start(stage: Types.Stage)
	local spawn = stage.spawnPoints[#stage.spawnPoints]
	local model = createModel()
	model:SetAttribute(DebugConfig.DUMMY_POSITION_ATTRIBUTE, Vector2.new(spawn.x, spawn.y + ROOT_HEIGHT))
	model:SetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE, true)
	apply(model)
	model.AttributeChanged:Connect(function()
		apply(model)
	end)
	model.Parent = Workspace

	local remote = Instance.new("RemoteEvent")
	remote.Name = DebugConfig.DUMMY_REMOTE
	remote.OnServerEvent:Connect(function(_player, action, x, y)
		onRequest(model, stage, action, x, y)
	end)
	remote.Parent = ReplicatedStorage
end

return TestDummy
