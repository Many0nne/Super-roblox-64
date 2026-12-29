-- Point d'entrée du serveur : démarre les systèmes de jeu.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Stages = require(ReplicatedStorage.Shared.Stages)

local CharacterService = require(script.Parent.Debug.CharacterService)
local CombatService = require(script.Parent.CombatService)
local EffectsService = require(script.Parent.EffectsService)
local FighterSpawner = require(script.Parent.FighterSpawner)
local MatchService = require(script.Parent.MatchService)
local PresetService = require(script.Parent.Debug.PresetService)
local StageBuilder = require(script.Parent.StageBuilder)
local TestDummy = require(script.Parent.Debug.TestDummy)

local stage = Stages[GameConfig.DEFAULT_STAGE]

StageBuilder.build(stage)
-- La partie et le combat d'abord : l'apparition des combattants s'y inscrit
MatchService.start()
EffectsService.start()
CombatService.start(stage)
FighterSpawner.start(stage)

-- Outils de debug : jamais dans le jeu publié
if RunService:IsStudio() then
	PresetService.start()
	TestDummy.start(stage)
	CharacterService.start(stage)
end
