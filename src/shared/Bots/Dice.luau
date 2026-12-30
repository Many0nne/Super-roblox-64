-- Hasard des bots en fonctions pures (issue #145) : une suite tirée d'une graine, pour qu'un test rejoue exactement la même partie.
export type Dice = { seed: number }

local Dice = {}

-- Générateur de Park et Miller : tous ses produits tiennent exactement dans un nombre de Luau
local MULTIPLIER = 16807
local MODULUS = 2147483647

-- Cette méthode permet de créer un tirage lorsqu'un bot apparaît ; deux graines différentes donnent deux suites différentes.
function Dice.new(seed: number): Dice
	return { seed = math.floor(seed) % (MODULUS - 1) + 1 }
end

-- Cette méthode permet de tirer un nombre de 0 (compris) à 1 (exclu) lorsqu'un bot décide.
function Dice.roll(dice: Dice): number
	dice.seed = dice.seed * MULTIPLIER % MODULUS
	return (dice.seed - 1) / (MODULUS - 1)
end

-- Cette méthode permet de tirer un nombre entre deux bornes lorsqu'une durée ou une erreur varie.
function Dice.between(dice: Dice, low: number, high: number): number
	return low + (high - low) * Dice.roll(dice)
end

-- Cette méthode permet de tirer une option selon son poids lorsqu'un bot a plusieurs choix ; nil si aucun n'a de poids.
function Dice.pick(dice: Dice, weights: { [string]: number }): string?
	-- Ordre fixe : celui d'un dictionnaire peut changer d'une exécution à l'autre
	local names, total = {}, 0
	for name, weight in weights do
		table.insert(names, name)
		total += weight
	end
	if total <= 0 then
		return nil
	end
	table.sort(names)
	local at = Dice.roll(dice) * total
	for _, name in names do
		at -= weights[name]
		if at < 0 then
			return name
		end
	end
	return names[#names]
end

return Dice
