-- Point d'entrée du client : démarre la caméra, les contrôles, le combat, les animations, les personnages dessinés, le rendu
-- des boucliers et des spéciaux, les bulles des combattants hors de l'image, les effets visuels et l'interface.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Stages = require(Shared.Stages)

local AnimationController = require(script.Parent.AnimationController)
local AnimationProbe = require(script.Parent.Debug.AnimationProbe)
local BotPanel = require(script.Parent.BotPanel)
local BubbleDisplay = require(script.Parent.BubbleDisplay)
local CameraController = require(script.Parent.CameraController)
local CharacterPicker = require(script.Parent.CharacterPicker)
local CharacterSwitcher = require(script.Parent.Debug.CharacterSwitcher)
local CombatController = require(script.Parent.CombatController)
local DummyControls = require(script.Parent.Debug.DummyControls)
local DrawnFighters = require(script.Parent.DrawnFighters)
local DrawnMeshes = require(script.Parent.DrawnMeshes)
local EffectsController = require(script.Parent.EffectsController)
local HitboxDisplay = require(script.Parent.Debug.HitboxDisplay)
local HookedPrey = require(script.Parent.HookedPrey)
local HudController = require(script.Parent.HudController)
local MovementController = require(script.Parent.MovementController)
local MovementProbe = require(script.Parent.Debug.MovementProbe)
local PoseController = require(script.Parent.PoseController)
local PresetSwitcher = require(script.Parent.Debug.PresetSwitcher)
local RebirthDisplay = require(script.Parent.RebirthDisplay)
local ShieldDisplay = require(script.Parent.ShieldDisplay)
local SpecialDisplay = require(script.Parent.SpecialDisplay)
local StruckFacing = require(script.Parent.StruckFacing)

-- Avant d'attendre le stage : ce sont des téléchargements
DrawnMeshes.start()

-- Le serveur construit le stage et l'identifie par un attribut du dossier
local stageFolder = Workspace:WaitForChild(GameConfig.STAGE_FOLDER)
local stage = Stages[stageFolder:GetAttribute(GameConfig.STAGE_ID_ATTRIBUTE)]

StruckFacing.start()
CameraController.start(stage)
MovementController.start(stage)
AnimationController.start()
PoseController.start(stage)
DrawnFighters.start(stage)
HookedPrey.start()
RebirthDisplay.start()
ShieldDisplay.start()
SpecialDisplay.start(stage)
BubbleDisplay.start(stage)
-- Ils attendent ce que le serveur publie (RemoteEvent du combat, état de la partie) : sans bloquer le reste
task.spawn(CombatController.start, stage)
task.spawn(HudController.start)
task.spawn(CharacterPicker.start)
task.spawn(BotPanel.start)
task.spawn(EffectsController.start, stage)

-- Outils de debug : jamais dans le jeu publié
if RunService:IsStudio() then
	MovementProbe.start()
	AnimationProbe.start()
	HitboxDisplay.start()
	task.spawn(PresetSwitcher.start)
	task.spawn(DummyControls.start)
	task.spawn(CharacterSwitcher.start)
end
