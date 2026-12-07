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
	-- Choix déjà faits, reportés dans CombatConfig.TUNING (force d'éjection × 0,8 et arrêt sur image × 1, choix de
	-- l'utilisateur du 2026-12-06), Shared.ShieldConfig (bouclier « équilibré », même date), Shared.DefenseConfig
	-- (prises et esquives, 2026-12-07) et Shared.LedgeConfig (rebord, 2026-12-07). En comparaison : les spéciaux du
	-- Novice (issue #29, révision du kit du 2026-12-07), trois groupes. Chaque groupe a une touche dans
	-- Client.Debug.PresetSwitcher (COMBAT_KEYS). Un préréglage remplace un nombre de Types.Tuning, ou des champs d'une
	-- table (`special = { upRiseScale = 1.1 }`). Mesures de chaque lettre : `lune run tools/measure-specials.luau`.
	groups = {
		{
			id = "coilHeight",
			title = "Hauteur du gravity coil",
			attribute = "CoilHeightPreset",
			default = "A",
			presets = {
				{ id = "A", label = "très haut (+20,5 studs, saut en l'air : +11,4)", overrides = {} },
				{
					id = "B",
					label = "moins haut (+16,9 studs)",
					overrides = { special = { upRiseScale = 0.88 } },
				},
				{
					id = "C",
					label = "encore plus haut (+24,4 studs)",
					overrides = { special = { upRiseScale = 1.12 } },
				},
			},
		},
		{
			id = "coilFloat",
			title = "Flottement du gravity coil",
			attribute = "CoilFloatPreset",
			default = "A",
			presets = {
				{ id = "A", label = "flotte (chute plafonnée à 13 studs/s)", overrides = {} },
				{
					id = "B",
					label = "flotte peu (chute plafonnée à 18,2 studs/s)",
					overrides = { special = { floatFallScale = 1.4 } },
				},
				{
					id = "C",
					label = "plane (chute plafonnée à 9,8 studs/s)",
					overrides = { special = { floatFallScale = 0.75 } },
				},
			},
		},
		{
			id = "rocketSpeed",
			title = "Vitesse de la fusée",
			attribute = "RocketSpeedPreset",
			default = "A",
			presets = {
				{ id = "A", label = "lente (22 studs/s, course : 24)", overrides = {} },
				{
					id = "B",
					label = "très lente (15,4 studs/s)",
					overrides = { special = { neutralSpeedScale = 0.7 } },
				},
				{
					id = "C",
					label = "rapide (30,8 studs/s)",
					overrides = { special = { neutralSpeedScale = 1.4 } },
				},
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
