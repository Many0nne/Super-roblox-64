-- Réglages globaux du combat en vigueur dans la partie en cours, pour le serveur comme pour le client : ceux de
-- CombatConfig, modifiés dans Studio par les préréglages de debug (attributs de Workspace, Shared.CombatPresets).
-- Ce module lit Workspace : il n'est pas chargé par les tests Lune.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CombatPresets = require(ReplicatedStorage.Shared.CombatPresets)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local CombatTuning = {}

-- Cette méthode permet de donner les réglages globaux à appliquer lorsqu'un coup est résolu : hors de Studio ceux
-- de CombatConfig, dans Studio ceux des préréglages désignés par les attributs de Workspace.
function CombatTuning.current(): Types.Tuning
	if not RunService:IsStudio() then
		return CombatConfig.TUNING
	end
	local selection = {}
	for _, group in CombatPresets.groups do
		selection[group.id] = Workspace:GetAttribute(group.attribute)
	end
	return CombatPresets.tuning(selection)
end

return CombatTuning
