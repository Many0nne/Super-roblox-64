-- Préréglages de combat à comparer en jeu (outil de debug, Studio seulement) : chaque groupe fait varier un réglage
-- global (Types.Tuning) le temps de choisir. Le préréglage en cours de chaque groupe est un attribut de Workspace,
-- écrit par le serveur : il s'applique à tous. Client.Debug.PresetSwitcher les affiche et les fait défiler ;
-- `lune run tools/measure-combat.luau Novice groupe=B` les mesure. Aucun groupe n'est déclaré quand tous les choix
-- sont faits : l'outil reste alors éteint. Voir docs/combat.md, « Comparer des réglages ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Un préréglage : sa lettre, ce qu'il change en une phrase (affichée à l'écran), et les réglages qu'il remplace (un
-- nombre, ou une table entière comme les réglages du bouclier).
export type Preset = {
	id: string,
	label: string,
	overrides: { [string]: any },
}

-- Un groupe de préréglages : ce que l'on compare, l'attribut de Workspace qui porte la lettre en cours, la lettre
-- de départ (le réglage en place, qui ne remplace rien) et les variantes.
export type Group = {
	id: string,
	title: string,
	attribute: string,
	default: string,
	presets: { Preset },
}

local CombatPresets = {
	-- Aucun groupe en place : tous les choix ont été faits et reportés dans CombatConfig (pause à
	-- l'impact, 2026-12-30), Shared.EjectionConfig (éjection de la référence, choix de l'utilisateur, 2026-12-30), dans Shared.ShieldConfig (bouclier
	-- « équilibré », 2026-12-06), Shared.DefenseConfig (prises et esquives, 2026-12-07), Shared.LedgeConfig (rebord,
	-- 2026-12-07) et Shared.SpecialConfig (spéciaux du Novice, issue #29 : préréglage A des trois groupes, hauteur et
	-- flottement du coil, vitesse de la fusée, choix de l'utilisateur du 2026-12-07). Pour la prochaine question de
	-- ressenti, déclarer ici un groupe, par exemple :
	-- {
	-- 	id = "pause",
	-- 	title = "Pause à l'impact",
	-- 	attribute = "PausePreset",
	-- 	default = "A",
	-- 	presets = {
	-- 		{ id = "A", label = "réglage retenu", overrides = {} },
	-- 		{ id = "B", label = "pause plus longue", overrides = { hitlagScale = 1.5 } },
	-- 	},
	-- },
	-- puis lui donner une touche dans Client.Debug.PresetSwitcher (COMBAT_KEYS). Un préréglage remplace un nombre de
	-- Types.Tuning, ou des champs d'une table (`special = { upRiseScale = 1.1 }` : les champs non donnés restent).
	groups = {} :: { Group },
}

-- Cette méthode permet de retrouver un groupe par son identifiant lorsqu'un outil le demande ; nil s'il n'existe pas.
function CombatPresets.group(id: string): Group?
	for _, group in CombatPresets.groups do
		if group.id == id then
			return group
		end
	end
	return nil
end

-- Cette méthode permet de retrouver un préréglage d'un groupe par sa lettre lorsqu'il est demandé (touche,
-- attribut, outil de mesure) ; retourne nil s'il n'existe pas.
function CombatPresets.find(group: Group, id: unknown): Preset?
	for _, preset in group.presets do
		if preset.id == id then
			return preset
		end
	end
	return nil
end

-- Cette méthode permet de donner la lettre du préréglage qui suit celui en cours lorsque la touche du groupe est
-- pressée ; après le dernier, ou depuis une lettre inconnue, on revient au premier.
function CombatPresets.following(group: Group, id: unknown): string
	local presets = group.presets
	for index, preset in presets do
		if preset.id == id then
			return presets[index % #presets + 1].id
		end
	end
	return presets[1].id
end

-- Cette méthode permet de calculer les réglages globaux en vigueur lorsqu'un coup est résolu : ceux de
-- CombatConfig, où chaque groupe applique le préréglage désigné par `selection` (identifiant de groupe -> lettre).
-- Une lettre absente ou inconnue laisse le réglage en place. Un remplacement par une table ne change que les champs
-- qu'elle donne : deux groupes peuvent régler chacun un champ de la même table (`special`).
function CombatPresets.tuning(selection: { [string]: unknown }): Types.Tuning
	local tuning = table.clone(CombatConfig.TUNING) :: any
	for _, group in CombatPresets.groups do
		local preset = CombatPresets.find(group, selection[group.id])
		if preset then
			for key, value in preset.overrides do
				if type(value) == "table" and type(tuning[key]) == "table" then
					local merged = table.clone(tuning[key])
					for field, fieldValue in value do
						merged[field] = fieldValue
					end
					tuning[key] = merged
				else
					tuning[key] = value
				end
			end
		end
	end
	return tuning
end

return CombatPresets
