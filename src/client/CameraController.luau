-- Caméra de combat : vue de profil fixe, perpendiculaire au plan, qui cadre tous les combattants présents.
-- Le calcul du cadre est dans Shared.CameraFraming (fonctions pures) ; ce module l'applique à la caméra.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CameraConfig = require(Shared.CameraConfig)
local CameraFraming = require(Shared.CameraFraming)
local GameConfig = require(Shared.GameConfig)
local Types = require(Shared.Stages.Types)

local CameraController = {}

local RENDER_STEP_NAME = "CombatCamera"

-- Cette méthode permet de relever la position (centre du corps) de chaque combattant présent lorsque le cadre
-- est recalculé ; les modèles sans HumanoidRootPart (en cours de chargement ou détruits) sont ignorés.
local function collectFighterPoints(): { CameraFraming.Point }
	local points = {}
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		local root = model:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and model:IsDescendantOf(Workspace) then
			table.insert(points, { x = root.Position.X, y = root.Position.Y })
		end
	end
	return points
end

-- Cette méthode permet de donner le cadre d'attente (vue d'ensemble des points d'apparition) lorsqu'aucun
-- combattant n'a encore été cadré.
local function overviewFrame(stage: Types.Stage, aspect: number): CameraFraming.Frame
	local points = {}
	for _, spawn in stage.spawnPoints do
		table.insert(points, { x = spawn.x, y = spawn.y })
	end
	return CameraFraming.computeTarget(points, stage.cameraBounds, aspect, CameraConfig) :: CameraFraming.Frame
end

-- Cette méthode permet de prendre le contrôle de la caméra pour la durée de la partie lorsque le client a reçu
-- le stage : à chaque image, elle cadre les combattants, lisse le mouvement et place la caméra de profil.
function CameraController.start(stage: Types.Stage)
	local state: CameraFraming.State? = nil
	local lastTarget: CameraFraming.Frame? = nil

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		local camera = Workspace.CurrentCamera
		if not camera or camera.ViewportSize.Y <= 0 then
			return
		end
		-- Les scripts de caméra par défaut ne pilotent pas une caméra Scriptable : ni rotation ni zoom du joueur
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		camera.FieldOfView = CameraConfig.FIELD_OF_VIEW

		local bounds = stage.cameraBounds
		local aspect = camera.ViewportSize.X / camera.ViewportSize.Y
		-- Sans combattant (réapparition en cours), la caméra garde son dernier cadre
		local target = CameraFraming.computeTarget(collectFighterPoints(), bounds, aspect, CameraConfig)
			or lastTarget
			or overviewFrame(stage, aspect)
		lastTarget = target

		local current = if state
			then CameraFraming.step(state, target, dt, bounds, aspect, CameraConfig)
			else CameraFraming.newState(target)
		state = current

		local frame = current.frame
		local distance = CameraFraming.distance(frame.halfHeight, CameraConfig.FIELD_OF_VIEW)
		local focus = Vector3.new(frame.x, frame.y, GameConfig.PLANE_Z)
		camera.CFrame = CFrame.lookAt(focus + Vector3.new(0, 0, distance), focus)
		camera.Focus = CFrame.new(focus)
	end)
end

return CameraController
