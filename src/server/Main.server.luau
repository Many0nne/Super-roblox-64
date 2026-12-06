-- Point d'entrée du serveur : démarre les systèmes de jeu.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Stages = require(ReplicatedStorage.Shared.Stages)

local FighterSpawner = require(script.Parent.FighterSpawner)
local StageBuilder = require(script.Parent.StageBuilder)
local TestDummy = require(script.Parent.Debug.TestDummy)

local stage = Stages[GameConfig.DEFAULT_STAGE]

StageBuilder.build(stage)
FighterSpawner.start(stage)

-- Outils de debug : jamais dans le jeu publié
if RunService:IsStudio() then
	TestDummy.start(stage)
end
