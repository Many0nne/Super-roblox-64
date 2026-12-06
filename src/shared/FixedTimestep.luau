-- Horloge à pas fixe en fonctions pures : convertit le temps des images (variable) en ticks de simulation (fixes)
-- et donne la fraction de tick restante, qui sert à afficher une position interpolée entre deux ticks.
local FixedTimestep = {}

-- Cette méthode permet de savoir combien de ticks simuler lorsqu'une image de durée dt arrive : elle retourne ce
-- nombre et le temps restant à reporter. Au-delà de maxTicks (image très longue), le retard est abandonné plutôt
-- que rattrapé d'un coup.
function FixedTimestep.advance(
	accumulator: number,
	dt: number,
	tickDuration: number,
	maxTicks: number
): (number, number)
	local total = accumulator + dt
	-- 1e-9 : une image d'exactement un tick ne doit pas en perdre un sur un arrondi
	local ticks = math.floor(total / tickDuration + 1e-9)
	if ticks > maxTicks then
		return maxTicks, 0
	end
	return ticks, math.max(total - ticks * tickDuration, 0)
end

-- Cette méthode permet de donner la fraction du tick en cours (0 à 1) lorsque l'on interpole la position affichée
-- entre l'état précédent et l'état courant de la simulation.
function FixedTimestep.alpha(accumulator: number, tickDuration: number): number
	return math.clamp(accumulator / tickDuration, 0, 1)
end

return FixedTimestep
