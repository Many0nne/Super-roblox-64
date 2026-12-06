-- Choix de l'animation d'un combattant en fonctions pures : état du mouvement + vitesse au sol + jeu d'animations
-- -> piste à jouer, vitesse de lecture, fondu. Aucun accès à l'Animator : Client.AnimationController applique le
-- résultat, les tests Lune le vérifient. Voir docs/animations.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Animations.Types)

type AnimationSet = Types.AnimationSet

-- Ce qu'il faut jouer pour un état. `switch` : la piste change (fondu de `fade` secondes) ; sinon la piste en cours
-- continue et seule sa vitesse de lecture est ajustée. `syncPhase` : la nouvelle piste reprend le cycle de la
-- précédente au lieu de repartir du début.
export type Step = {
	clip: string,
	rate: number,
	fade: number,
	switch: boolean,
	syncPhase: boolean,
}

local AnimationPlayback = {}

-- Cette méthode permet de calculer la vitesse de lecture d'une piste lorsque la vitesse au sol du personnage est
-- connue : calée sur cette vitesse pour une piste de déplacement (les pieds ne glissent pas), fixe sinon.
function AnimationPlayback.rate(
	set: AnimationSet,
	clip: Types.Clip,
	entry: Types.StateAnimation,
	groundSpeed: number
): number
	local natural = clip.groundSpeed
	if natural then
		return math.clamp(math.abs(groundSpeed) / natural, set.minRate, set.maxRate)
	end
	return entry.rate or 1
end

-- Cette méthode permet de décider ce que joue un combattant lorsque son état du mouvement est connu : la piste de
-- l'état (ou la piste en cours si l'état n'en impose pas), sa vitesse de lecture, et s'il faut changer de piste.
-- Retourne nil quand il n'y a rien à changer (état sans animation, ou rien à garder).
function AnimationPlayback.next(set: AnimationSet, playing: string?, stateName: string, groundSpeed: number): Step?
	local entry = set.states[stateName]
	if not entry then
		return nil
	end
	local name = entry.clip or playing
	local clip = if name then set.clips[name] else nil
	if not name or not clip then
		return nil
	end
	local previous = if playing then set.clips[playing] else nil
	local switch = name ~= playing
	return {
		clip = name,
		rate = AnimationPlayback.rate(set, clip, entry, groundSpeed),
		fade = entry.fade or set.fade,
		switch = switch,
		syncPhase = switch and previous ~= nil and clip.cycle ~= nil and previous.cycle == clip.cycle,
	}
end

-- Cette méthode permet de lister les incohérences d'un jeu d'animations lorsqu'il est enregistré : état du
-- mouvement sans animation, piste inconnue, vitesse au sol ou bornes de lecture invalides. Liste vide : jeu valide.
function AnimationPlayback.validate(set: AnimationSet, stateNames: { [string]: string }): { string }
	local problems = {}
	if set.fade < 0 then
		table.insert(problems, "fondu négatif")
	end
	if set.minRate <= 0 or set.maxRate < set.minRate then
		table.insert(problems, "bornes de vitesse de lecture invalides")
	end
	for name, clip in set.clips do
		if not string.match(clip.id, "^rbxassetid://%d+$") then
			table.insert(problems, "piste " .. name .. " : identifiant d'asset invalide")
		end
		if clip.groundSpeed and clip.groundSpeed <= 0 then
			table.insert(problems, "piste " .. name .. " : vitesse au sol nulle ou négative")
		end
	end
	for _, stateName in stateNames do
		local entry = set.states[stateName]
		if not entry then
			table.insert(problems, "état " .. stateName .. " : aucune animation")
		elseif entry.clip and not set.clips[entry.clip] then
			table.insert(problems, "état " .. stateName .. " : piste inconnue " .. entry.clip)
		end
	end
	for stateName in set.states do
		local known = false
		for _, name in stateNames do
			known = known or name == stateName
		end
		if not known then
			table.insert(problems, "état inconnu du mouvement : " .. stateName)
		end
	end
	table.sort(problems)
	return problems
end

return AnimationPlayback
