-- Registre des stages, indexé par `Stage.id`. Ajouter un stage = ajouter son module ici.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MainStage = require(ReplicatedStorage.Shared.Stages.MainStage)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local Stages: { [string]: Types.Stage } = {
	[MainStage.id] = MainStage,
}

return Stages
