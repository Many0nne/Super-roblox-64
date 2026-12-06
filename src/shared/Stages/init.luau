-- Registre des stages, indexé par `Stage.id`. Ajouter un stage = ajouter son module ici.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TestStage = require(ReplicatedStorage.Shared.Stages.TestStage)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local Stages: { [string]: Types.Stage } = {
	[TestStage.id] = TestStage,
}

return Stages
