-- Préréglages de combat (Studio seulement), côté serveur : tient dans des attributs de Workspace la lettre en cours
-- de chaque groupe de Shared.CombatPresets, et passe au suivant quand un client le demande par sa touche. Ces
-- attributs sont lus par Shared.CombatTuning au moment de résoudre un coup. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local CombatPresets = require(ReplicatedStorage.Shared.CombatPresets)
local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)

local PresetService = {}

-- Cette méthode permet de mettre chaque groupe sur son préréglage de départ et d'écouter les demandes des clients
-- lorsque le serveur démarre dans Studio.
function PresetService.start()
	for _, group in CombatPresets.groups do
		if not CombatPresets.find(group, Workspace:GetAttribute(group.attribute)) then
			Workspace:SetAttribute(group.attribute, group.default)
		end
	end

	local remote = Instance.new("RemoteEvent")
	remote.Name = DebugConfig.PRESET_REMOTE
	remote.OnServerEvent:Connect(function(_player, groupId)
		local group = if typeof(groupId) == "string" then CombatPresets.group(groupId) else nil
		if group then
			local following = CombatPresets.following(group, Workspace:GetAttribute(group.attribute))
			Workspace:SetAttribute(group.attribute, following)
			local preset = CombatPresets.find(group, following) :: CombatPresets.Preset
			print(string.format("[préréglage] %s : %s, %s", group.title, preset.id, preset.label))
		end
	end)
	remote.Parent = ReplicatedStorage
end

return PresetService
