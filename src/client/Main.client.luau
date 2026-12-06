-- Point d'entrée du client : démarre la caméra, les contrôles et l'interface.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Stages = require(Shared.Stages)

local CameraController = require(script.Parent.CameraController)
local DummyControls = require(script.Parent.Debug.DummyControls)
local MovementController = require(script.Parent.MovementController)
local MovementProbe = require(script.Parent.Debug.MovementProbe)

-- Le serveur construit le stage et l'identifie par un attribut du dossier
local stageFolder = Workspace:WaitForChild(GameConfig.STAGE_FOLDER)
local stage = Stages[stageFolder:GetAttribute(GameConfig.STAGE_ID_ATTRIBUTE)]

CameraController.start(stage)
MovementController.start(stage)

-- Outils de debug : jamais dans le jeu publié
if RunService:IsStudio() then
	MovementProbe.start()
	task.spawn(DummyControls.start)
end
