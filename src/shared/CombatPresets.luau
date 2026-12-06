-- Préréglages de combat à comparer en jeu (outil de debug, Studio seulement) : chaque groupe fait varier un réglage
-- global (Types.Tuning) le temps de choisir. Le préréglage en cours de chaque groupe est un attribut de Workspace,
-- écrit par le serveur : il s'applique à tous. Client.Debug.PresetSwitcher les affiche et les fait défiler ;
-- `lune run tools/measure-combat.luau Novice knockback=B` les mesure. Voir docs/combat.md, « Comparer des réglages ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Un préréglage : sa lettre, ce qu'il change en une phrase (affichée à l'écran), et les réglages qu'il remplace.
export type Preset = {
	id: string,
	label: string,
	overrides: { [string]: number },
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
	groups = {
		{
			id = "knockback",
			title = "Force d'éjection",
			attribute = "KnockbackPreset",
			default = "A",
			presets = {
				{ id = "A", label = "réglage retenu (× 0,8)", overrides = {} },
				{
					id = "B",
					label = "éjection plus forte (× 1) : le premier réglage, les vies partent plus vite",
					overrides = { knockbackScale = 1 },
				},
				{
					id = "C",
					label = "éjection plus faible (× 0,65) : il faut plus de dégâts pour sortir quelqu'un",
					overrides = { knockbackScale = 0.65 },
				},
			},
		},
		{
			id = "hitlag",
			title = "Arrêt sur image",
			attribute = "HitlagPreset",
			default = "A",
			presets = {
				{ id = "A", label = "réglage retenu (3 à 8 images selon le coup)", overrides = {} },
				{ id = "B", label = "aucun arrêt sur image", overrides = { hitlagScale = 0 } },
				{ id = "C", label = "arrêt marqué (× 2 : 6 à 16 images)", overrides = { hitlagScale = 2 } },
			},
		},
	} :: { Group },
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
-- Une lettre absente ou inconnue laisse le réglage en place.
function CombatPresets.tuning(selection: { [string]: unknown }): Types.Tuning
	local tuning = table.clone(CombatConfig.TUNING) :: any
	for _, group in CombatPresets.groups do
		local preset = CombatPresets.find(group, selection[group.id])
		if preset then
			for key, value in preset.overrides do
				tuning[key] = value
			end
		end
	end
	return tuning
end

return CombatPresets
