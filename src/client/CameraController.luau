-- Caméra de combat : vue de profil fixe, perpendiculaire au plan, qui cadre tous les combattants présents.
-- Le calcul du cadre est dans Shared.CameraSubjects et Shared.CameraFraming (fonctions pures) ; ce module relève les
-- combattants et applique le cadre à la caméra.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CameraConfig = require(Shared.CameraConfig)
local CameraFraming = require(Shared.CameraFraming)
local CameraSubjects = require(Shared.CameraSubjects)
local CombatConfig = require(Shared.CombatConfig)
local DefenseConfig = require(Shared.DefenseConfig)
local DownConfig = require(Shared.DownConfig)
local GameConfig = require(Shared.GameConfig)
local LedgeConfig = require(Shared.LedgeConfig)
local ShieldConfig = require(Shared.ShieldConfig)
local Types = require(Shared.Stages.Types)

local HudController = require(script.Parent.HudController)

local CameraController = {}

local RENDER_STEP_NAME = "CombatCamera"
-- Annonces du serveur sur le modèle qui disent un combattant occupé tant qu'elles ne sont pas vides. L'état nommé
-- (MoveState) ne convient pas : seul le client qui simule un personnage le connaît
local BUSY_ATTRIBUTES = {
	CombatConfig.MOVE_ATTRIBUTE,
	DefenseConfig.GRAB_ATTRIBUTE,
	DownConfig.ATTRIBUTE,
	LedgeConfig.ATTRIBUTE,
	ShieldConfig.ATTRIBUTE,
}

-- Cette méthode permet de savoir si un combattant est occupé (coup, garde, prise, rebord, au sol) lorsqu'il est relevé.
local function isBusy(model: Instance): boolean
	for _, name in BUSY_ATTRIBUTES do
		local value = model:GetAttribute(name)
		if value ~= nil and value ~= "" then
			return true
		end
	end
	return false
end

-- Cette méthode permet de relever chaque combattant présent (centre du corps, regard, occupation) lorsque le cadre est
-- recalculé ; les modèles sans HumanoidRootPart (en cours de chargement ou détruits) sont ignorés.
local function sightFighters(): { [any]: CameraSubjects.Sighting }
	local sightings = {}
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		local root = model:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and model:IsDescendantOf(Workspace) then
			sightings[model] = {
				x = root.Position.X,
				y = root.Position.Y,
				facing = if root.CFrame.LookVector.X < 0 then -1 else 1,
				busy = isBusy(model),
			}
		end
	end
	return sightings
end

-- Cette méthode permet de prendre le contrôle de la caméra pour la durée de la partie lorsque le client a reçu
-- le stage : à chaque image, elle cadre les combattants, lisse le mouvement et place la caméra de profil.
function CameraController.start(stage: Types.Stage)
	local state: CameraFraming.State? = nil
	local memory: CameraSubjects.Memory = {}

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

		local bounds, viewport = stage.cameraBounds, camera.ViewportSize
		local subjects = CameraSubjects.update(memory, sightFighters(), bounds, os.clock(), CameraConfig)
		local hudShare = HudController.COVERED_HEIGHT / viewport.Y
		local target = CameraFraming.computeTarget(subjects, bounds, viewport.X / viewport.Y, CameraConfig, hudShare)

		local current = if state
			then CameraFraming.step(state, target, dt, CameraConfig)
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
