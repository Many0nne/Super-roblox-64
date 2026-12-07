-- Préréglages de combat à comparer en jeu (outil de debug, Studio seulement) : chaque groupe fait varier un réglage
-- global (Types.Tuning) le temps de choisir. Le préréglage en cours de chaque groupe est un attribut de Workspace,
-- écrit par le serveur : il s'applique à tous. Client.Debug.PresetSwitcher les affiche et les fait défiler ;
-- `lune run tools/measure-combat.luau Novice groupe=B` les mesure. Aucun groupe n'est déclaré quand tous les choix
-- sont faits : l'outil reste alors éteint. Voir docs/combat.md, « Comparer des réglages ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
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

-- Accroche au rebord (issue #22), à comparer en jeu. A : réglages en place (Shared.LedgeConfig.LEDGE),
-- « équilibré ». B : généreux pour celui qui revient (portée plus grande, intangibilité plus longue, lâcher forcé
-- plus tard, remontée, roulade et attaque plus rapides). C : strict (l'inverse).
local LEDGE_B = variant(LedgeConfig.LEDGE, {
	reachOut = 3.5,
	reachAbove = 3.5,
	reachBelow = 5,
	hangIntangible = 80,
	hangIntangibleStep = 20,
	hangMax = 420,
	climbTicks = 22,
	climbIntangible = 18,
	rollTicks = 36,
	rollDistance = 9,
	rollIntangible = 28,
	attackClimbTicks = 14,
	attackIntangible = 18,
})
local LEDGE_C = variant(LedgeConfig.LEDGE, {
	reachOut = 1.5,
	reachAbove = 1.5,
	reachBelow = 2.5,
	hangIntangible = 40,
	hangIntangibleStep = 20,
	hangMax = 180,
	climbTicks = 40,
	climbIntangible = 32,
	rollTicks = 56,
	rollDistance = 7,
	rollIntangible = 44,
	attackClimbTicks = 28,
	attackIntangible = 30,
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
	-- Choix déjà faits et reportés dans CombatConfig.TUNING (force d'éjection × 0,8 et arrêt sur image × 1, choix de
	-- l'utilisateur du 2026-12-06), dans Shared.ShieldConfig (bouclier « équilibré », même date) et dans
	-- Shared.DefenseConfig (prises et esquives, 2026-12-07). En cours de comparaison : l'accroche au rebord (issue
	-- #22), touche V dans Client.Debug.PresetSwitcher (COMBAT_KEYS). Une fois la lettre choisie, reporter ses valeurs
	-- dans Shared.LedgeConfig.LEDGE, puis retirer le groupe et sa touche. Exemple de groupe :
	-- {
	-- 	id = "knockback",
	-- 	title = "Force d'éjection",
	-- 	attribute = "KnockbackPreset",
	-- 	default = "A",
	-- 	presets = {
	-- 		{ id = "A", label = "réglage retenu", overrides = {} },
	-- 		{ id = "B", label = "éjection plus forte", overrides = { knockbackScale = 1 } },
	-- 	},
	-- },
	-- puis lui donner une touche dans Client.Debug.PresetSwitcher (COMBAT_KEYS). Un préréglage remplace un nombre de
	-- Types.Tuning, ou une table entière (`shield`, partir d'une copie de ShieldConfig.STATS).
	groups = {
		{
			id = "ledge",
			title = "Rebord",
			attribute = "LedgePreset",
			default = "A",
			presets = {
				{
					id = "A",
					label = "équilibré : portée 2,5 studs, intangible 1 s puis -0,33 s par accroche, lâcher à 5 s, remontée 0,5 s",
					overrides = {},
				},
				{
					id = "B",
					label = "généreux : portée 3,5 studs, intangible 1,33 s puis -0,33 s, lâcher à 7 s, remontée 0,37 s, actions plus rapides",
					overrides = { ledge = LEDGE_B },
				},
				{
					id = "C",
					label = "strict : portée 1,5 stud, intangible 0,67 s puis -0,33 s, lâcher à 3 s, remontée 0,67 s, actions plus lentes",
					overrides = { ledge = LEDGE_C },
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
