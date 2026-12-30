-- Caméra de combat : vue de profil fixe, perpendiculaire au plan, qui cadre tous les combattants présents.
-- Le calcul du cadre est dans Shared.CameraSubjects et Shared.CameraFraming (fonctions pures) ; ce module relève les
-- combattants et applique le cadre à la caméra.
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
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
local Quake = require(Shared.Quake)
local RebirthConfig = require(Shared.RebirthConfig)
local LedgeConfig = require(Shared.LedgeConfig)
local ShieldConfig = require(Shared.ShieldConfig)
local Types = require(Shared.Stages.Types)

local HudController = require(script.Parent.HudController)
local RebirthDisplay = require(script.Parent.RebirthDisplay)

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

-- Cadre montré à la dernière image
local shownFrame: CameraFraming.Frame? = nil
-- Tremblements en cours
local shakes: { Quake.Shake } = {}

-- Cette méthode permet de faire trembler l'image lorsqu'un évènement le demande (`force` : QuakeConfig.Forces). Rien si le joueur a
-- demandé à Roblox de réduire les mouvements.
function CameraController.quake(force: unknown)
	if not GuiService.ReducedMotionEnabled then
		Quake.add(shakes, force, os.clock())
	end
end

-- Cette méthode permet de donner le cadre montré lorsqu'un affichage s'y repère, sans le tremblement ; nil tant que la caméra n'a
-- rien cadré.
function CameraController.frame(): CameraFraming.Frame?
	return shownFrame
end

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
-- recalculé, par identifiant : il le garde en changeant de modèle, noté dans `models`. Sans HumanoidRootPart, il est ignoré ; au
-- début de sa descente sur un socle aussi : l'image reste sur son point de sortie, puis sur les autres.
local function sightFighters(models: { [any]: Instance }): { [any]: CameraSubjects.Sighting }
	local sightings = {}
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		local root = model:FindFirstChild("HumanoidRootPart")
		local reborn = RebirthDisplay.tickOf(model :: Model)
		local followed = not reborn or reborn >= RebirthConfig.FOLLOW_TICK
		if followed and root and root:IsA("BasePart") and model:IsDescendantOf(Workspace) then
			local key = model:GetAttribute(CombatConfig.COMBATANT_ATTRIBUTE) or model
			models[key] = model
			sightings[key] = {
				x = root.Position.X,
				y = root.Position.Y,
				facing = if root.CFrame.LookVector.X < 0 then -1 else 1,
				busy = reborn ~= nil or isBusy(model),
				scale = if reborn then RebirthConfig.CAMERA_SCALE else nil,
			}
		end
	end
	return sightings
end

-- Cette méthode permet de lire ce que le serveur dit des combattants suivis qui ne sont plus en jeu lorsque le cadre est
-- recalculé : point de sortie écrit sur leur dernier modèle, et entrée retirée de l'état de la partie.
local function readAbsences(
	models: { [any]: Instance },
	sightings: { [any]: CameraSubjects.Sighting }
): { [any]: CameraSubjects.Absence }
	local match = ReplicatedStorage:FindFirstChild(CombatConfig.MATCH_FOLDER)
	local absences = {}
	for key, model in models do
		if not sightings[key] then
			local exit = model:GetAttribute(GameConfig.EXIT_ATTRIBUTE)
			absences[key] = {
				exit = if typeof(exit) == "Vector2" then { x = exit.X, y = exit.Y } else nil,
				left = match ~= nil and typeof(key) == "string" and match:FindFirstChild(key) == nil,
			}
		end
	end
	return absences
end

-- Cette méthode permet de prendre le contrôle de la caméra pour la durée de la partie lorsque le client a reçu
-- le stage : à chaque image, elle cadre les combattants, lisse le mouvement et place la caméra de profil.
function CameraController.start(stage: Types.Stage)
	local state: CameraFraming.State? = nil
	local memory = CameraSubjects.newMemory()
	-- Dernier modèle vu de chaque combattant suivi
	local models: { [any]: Instance } = {}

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

		local sightings = sightFighters(models)
		local absences = readAbsences(models, sightings)
		local subjects = CameraSubjects.update(memory, sightings, absences, os.clock(), CameraConfig)
		for key in models do
			if not memory.tracks[key] then
				models[key] = nil
			end
		end

		local viewport = camera.ViewportSize
		local aspect, hudShare = CameraFraming.view(HudController.screen(), viewport.X, viewport.Y)
		local target = CameraFraming.computeTarget(subjects, stage.cameraBounds, aspect, CameraConfig, hudShare)

		local current = if state
			then CameraFraming.step(state, target, dt, CameraConfig)
			else CameraFraming.newState(target)
		state = current

		local frame = current.frame
		shownFrame = frame
		local distance = CameraFraming.distance(frame.halfHeight, CameraConfig.FIELD_OF_VIEW)
		-- Ajouté après le cadre : ni le lissage ni la bulle hors de l'image ne le voient
		local shakeX, shakeY = Quake.offset(shakes, os.clock(), distance)
		local focus = Vector3.new(frame.x + shakeX, frame.y + shakeY, GameConfig.PLANE_Z)
		camera.CFrame = CFrame.lookAt(focus + Vector3.new(0, 0, distance), focus)
		camera.Focus = CFrame.new(focus)
	end)
end

return CameraController
