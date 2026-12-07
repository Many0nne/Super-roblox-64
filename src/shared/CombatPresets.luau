-- Préréglages de combat à comparer en jeu (outil de debug, Studio seulement) : chaque groupe fait varier un réglage
-- global (Types.Tuning) le temps de choisir. Le préréglage en cours de chaque groupe est un attribut de Workspace,
-- écrit par le serveur : il s'applique à tous. Client.Debug.PresetSwitcher les affiche et les fait défiler ;
-- `lune run tools/measure-combat.luau Novice groupe=B` les mesure. Aucun groupe n'est déclaré quand tous les choix
-- sont faits : l'outil reste alors éteint. Voir docs/combat.md, « Comparer des réglages ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local DefenseConfig = require(ReplicatedStorage.Shared.DefenseConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

-- Cette méthode permet de composer une variante d'une table de réglages lorsqu'un préréglage en change quelques
-- valeurs : copie de la table en place, valeurs remplacées.
local function variant(base: { [string]: any }, changes: { [string]: any }): any
	local copy = table.clone(base)
	for key, value in changes do
		copy[key] = value
	end
	return copy
end

-- Prises (issue #30), à comparer en jeu. A : réglages en place (Shared.DefenseConfig.GRAB). B : prise forte (plus
-- de portée, maintien plus long, matraquage moins efficace, projections plus fortes). C : prise faible.
local GRAB_B = variant(DefenseConfig.GRAB, {
	rangeScale = 1.3,
	holdBase = 90,
	holdPerPercent = 1.8,
	holdMax = 420,
	mashTicks = 4,
	throwScale = 1.25,
})
local GRAB_C = variant(DefenseConfig.GRAB, {
	rangeScale = 0.75,
	holdBase = 40,
	holdPerPercent = 0.8,
	holdMax = 200,
	mashTicks = 8,
	throwScale = 0.8,
})

-- Esquives (issue #30). A : réglages en place (Shared.DefenseConfig.DODGE). B : généreuses (plus longtemps
-- intangible, esquive aérienne plus longue et plus loin). C : strictes.
local DODGE_B = variant(DefenseConfig.DODGE, {
	rollIntangibleScale = 1.35,
	airIntangible = 30,
	airDuration = 48,
	airDistance = 10,
})
local DODGE_C = variant(DefenseConfig.DODGE, {
	rollIntangibleScale = 0.65,
	airIntangible = 16,
	airDuration = 36,
	airDistance = 4.5,
})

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
	-- Choix déjà faits et reportés dans CombatConfig.TUNING (force d'éjection × 0,8 et arrêt sur image × 1, choix
	-- de l'utilisateur du 2026-12-06) et dans Shared.ShieldConfig (bouclier « équilibré », même date). En cours de
	-- comparaison : prises et esquives (issue #30), touches dans Client.Debug.PresetSwitcher (COMBAT_KEYS). Une fois
	-- la lettre choisie, reporter ses valeurs dans Shared.DefenseConfig (et le kit si un facteur n'est plus 1), puis
	-- retirer le groupe et sa touche. Un préréglage remplace un nombre de Types.Tuning, ou une table entière.
	groups = {
		{
			id = "grab",
			title = "Prises",
			attribute = "GrabPreset",
			default = "A",
			presets = {
				{
					id = "A",
					label = "équilibrée : portée du kit, maintien 1 s à 0 % et 3 s à 100 %, projections du kit",
					overrides = {},
				},
				{
					id = "B",
					label = "forte : portée × 1,3, maintien 1,5 s à 0 % et 4,5 s à 100 %, matraquage moins efficace, projections × 1,25",
					overrides = { grab = GRAB_B },
				},
				{
					id = "C",
					label = "faible : portée × 0,75, maintien 0,67 s à 0 % et 2 s à 100 %, matraquage plus efficace, projections × 0,8",
					overrides = { grab = GRAB_C },
				},
			},
		},
		{
			id = "dodge",
			title = "Esquives",
			attribute = "DodgePreset",
			default = "A",
			presets = {
				{
					id = "A",
					label = "équilibrées : roulade intangible 14 ticks, esquive aérienne intangible 24 ticks sur 7 studs",
					overrides = {},
				},
				{
					id = "B",
					label = "généreuses : roulade intangible 19 ticks, esquive aérienne intangible 30 ticks sur 10 studs",
					overrides = { dodge = DODGE_B },
				},
				{
					id = "C",
					label = "strictes : roulade intangible 9 ticks, esquive aérienne intangible 16 ticks sur 4,5 studs",
					overrides = { dodge = DODGE_C },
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
