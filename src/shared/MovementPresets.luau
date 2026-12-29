-- Préréglages de mouvement à comparer en jeu (outil de debug, Studio seulement) : chaque préréglage remplace
-- quelques stats du personnage joué, le temps de choisir. Client.Debug.PresetSwitcher les applique à chaud ;
-- `lune run tools/measure-movement.luau Novice B` les mesure. Avec moins de deux préréglages, l'outil reste éteint.
-- Voir docs/movement.md, « Comparer des réglages en jeu ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)

type Stats = CharacterTypes.MovementStats

-- Un préréglage : sa lettre, ce qu'il change en une phrase (affichée à l'écran), et les stats qu'il remplace.
export type Preset = {
	id: string,
	label: string,
	overrides: { [string]: number },
}

local MovementPresets = {
	-- Ce que l'on compare, affiché avec le préréglage
	title = "Appui bref gauche/droite",
	-- Préréglage appliqué au démarrage : le réglage en place (aucune stat remplacée)
	default = "A",
	-- Pour comparer des variantes : ajouter B, C… avec les stats qu'elles remplacent, par exemple
	-- { id = "B", label = "saut plus haut", overrides = { jumpSpeed = 62 } }
	presets = {
		{
			id = "A",
			label = "réglage actuel, longue glisse",
			overrides = {},
		},
		{
			id = "B",
			label = "pas plus court",
			overrides = { dashReleaseDeceleration = 281.5 },
		},
		{
			id = "C",
			label = "petit pas",
			overrides = { dashReleaseDeceleration = 1126 },
		},
	} :: { Preset },
}

-- Cette méthode permet de retrouver un préréglage par sa lettre lorsqu'il est demandé (touche, attribut, outil de
-- mesure) ; retourne nil s'il n'existe pas.
function MovementPresets.find(id: string): Preset?
	for _, preset in MovementPresets.presets do
		if preset.id == id then
			return preset
		end
	end
	return nil
end

-- Cette méthode permet de donner la lettre du préréglage qui suit celui en cours lorsque la touche de l'outil est
-- pressée ; après le dernier, on revient au premier.
function MovementPresets.following(id: string?): string
	local presets = MovementPresets.presets
	for index, preset in presets do
		if preset.id == id then
			return presets[index % #presets + 1].id
		end
	end
	return presets[1].id
end

-- Cette méthode permet de calculer les stats d'un personnage sous un préréglage lorsqu'il est appliqué : une copie
-- des stats de base où les valeurs du préréglage remplacent les leurs. Les stats de base ne sont pas modifiées.
function MovementPresets.apply(base: Stats, preset: Preset): Stats
	local stats = table.clone(base) :: any
	for key, value in preset.overrides do
		stats[key] = value
	end
	return stats
end

return MovementPresets
