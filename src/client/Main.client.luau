-- Point d'entrée du client : démarre la caméra, les contrôles et l'interface.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Stages = require(Shared.Stages)

local CameraController = require(script.Parent.CameraController)
local DummyControls = require(script.Parent.Debug.DummyControls)
local ProvisionalMovement = require(script.Parent.ProvisionalMovement)

-- Le serveur construit le stage et l'identifie par un attribut du dossier
local stageFolder = Workspace:WaitForChild(GameConfig.STAGE_FOLDER)
local stage = Stages[stageFolder:GetAttribute(GameConfig.STAGE_ID_ATTRIBUTE)]

CameraController.start(stage)

-- PROVISOIRE (issue #1) : déplacement de test, remplacé par le contrôleur sur mesure (issue #2)
ProvisionalMovement.start(stageFolder)

-- Outils de debug : jamais dans le jeu publié
if RunService:IsStudio() then
	task.spawn(DummyControls.start)
end
