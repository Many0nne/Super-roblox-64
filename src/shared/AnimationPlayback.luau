-- Choix de l'animation d'un combattant en fonctions pures : état du mouvement + vitesse au sol + jeu d'animations
-- -> piste à jouer, vitesse de lecture, fondu. Aucun accès à l'Animator : Client.AnimationController applique le
-- résultat, les tests Lune le vérifient. Voir docs/animations.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Types = require(ReplicatedStorage.Shared.Animations.Types)

type AnimationSet = Types.AnimationSet

-- Ce qu'il faut jouer pour un état. `switch` : la piste change (fondu de `fade` secondes) ; sinon la piste en cours
-- continue et seule sa vitesse de lecture est ajustée. `syncPhase` : la nouvelle piste reprend le cycle de la
-- précédente au lieu de repartir du début. `restart` : la piste en cours repart du début.
export type Step = {
	clip: string,
	rate: number,
	fade: number,
	switch: boolean,
	syncPhase: boolean,
	restart: boolean,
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
		return math.clamp(math.abs(groundSpeed) / natural, entry.minRate or set.minRate, set.maxRate)
	end
	return entry.rate or 1
end

-- Cette méthode permet de donner le fondu vers la piste d'un état lorsqu'on y arrive depuis `from` : celui de
-- l'origine s'il est donné, sinon celui de l'état, sinon celui du jeu.
local function fadeInto(set: AnimationSet, entry: Types.StateAnimation, from: string?): number
	local byOrigin = if from and entry.fadeFrom then entry.fadeFrom[from] else nil
	return byOrigin or entry.fade or set.fade
end

-- Cette méthode permet de donner le fondu de sortie de la piste d'un coup lorsque c'est elle qui joue ; nil sinon.
local function moveRelease(set: AnimationSet, playing: string?): number?
	local moves: { [string]: Types.MoveAnimation } = set.moves or {}
	for _, entry in moves do
		if entry.clip == playing then
			return entry.release
		end
	end
	return nil
end

-- Cette méthode permet de décider ce que joue un combattant lorsque son état du mouvement est connu : la piste
-- d'entrée de l'état pendant ses premiers instants s'il en a une pour l'état d'origine, sinon la piste de l'état (ou
-- la piste en cours si l'état la laisse continuer), sa vitesse de lecture, et s'il faut changer de piste ou la
-- relancer. `entered` : l'état vient de commencer ; `from` : l'état précédent ; `elapsed` : secondes passées dans
-- l'état. Retourne nil pour un état sans animation.
function AnimationPlayback.next(
	set: AnimationSet,
	playing: string?,
	stateName: string,
	groundSpeed: number,
	entered: boolean?,
	from: string?,
	elapsed: number?
): Step?
	local entry = set.states[stateName]
	local target = if entry then set.clips[entry.clip] else nil
	if not entry or not target then
		return nil
	end
	local lead = if from and entry.leads then entry.leads[from] else nil
	if lead and set.clips[lead.clip] and (elapsed or 0) < lead.duration then
		local switch = lead.clip ~= playing
		return {
			clip = lead.clip,
			rate = 1,
			fade = lead.fade or fadeInto(set, entry, from),
			switch = switch,
			syncPhase = false,
			restart = not switch and entered == true,
		}
	end
	local name, clip = entry.clip, target
	local previous = if playing then set.clips[playing] else nil
	-- Freinage, demi-tour : la piste de déplacement en cours continue plutôt que de céder la place à celle de l'état
	if entry.keepCycle and playing and previous and previous.cycle ~= nil and previous.cycle == target.cycle then
		name, clip = playing, previous
	end
	local switch = name ~= playing
	return {
		clip = name,
		rate = AnimationPlayback.rate(set, clip, entry, groundSpeed),
		-- Au bout de la piste d'entrée, le fondu de relâche
		fade = if lead and lead.release then lead.release else moveRelease(set, playing) or fadeInto(set, entry, from),
		switch = switch,
		syncPhase = switch and previous ~= nil and clip.cycle ~= nil and previous.cycle == clip.cycle,
		restart = not switch and entered == true and entry.restart == true,
	}
end

-- Cette méthode permet de donner la piste d'un coup et son fondu lorsqu'un combattant le porte : celle de la charge tant
-- qu'il charge, sinon celle de la frappe. Nil si le coup n'a pas de piste : sa pose provisoire est jouée.
function AnimationPlayback.moveClip(set: AnimationSet, slot: string?, charging: boolean?): (string?, number)
	local entry = if slot and set.moves then set.moves[slot] else nil
	if not entry then
		return nil, 0
	elseif charging and entry.charge then
		return entry.charge, entry.chargeFade or set.fade
	end
	return entry.clip, entry.fade or set.fade
end

-- Cette méthode permet de donner la position de lecture (secondes) de la piste d'un coup lorsqu'une image est rendue :
-- ticks du coup, charge non comprise, au tick précédent et au tick en cours (0 : pas commencé), et fraction de tick
-- affichée. Le premier tick est l'image 0, et l'affichage suit celui de la position (Movement.interpolate).
function AnimationPlayback.moveTime(previousTick: number, currentTick: number, alpha: number): number
	local tick = previousTick + (currentTick - previousTick) * alpha
	return math.max(tick - 1, 0) * MovementConfig.TICK_DURATION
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
		if not string.match(clip.id, "^rbxassetid://[1-9]%d*$") then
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
		elseif not set.clips[entry.clip] then
			table.insert(problems, "état " .. stateName .. " : piste inconnue " .. tostring(entry.clip))
		elseif entry.keepCycle and set.clips[entry.clip].cycle == nil then
			table.insert(problems, "état " .. stateName .. " : keepCycle sur une piste sans famille de cycles")
		end
	end
	local known = {}
	for _, name in stateNames do
		known[name] = true
	end
	for stateName, entry in set.states do
		if not known[stateName] then
			table.insert(problems, "état inconnu du mouvement : " .. stateName)
		end
		for from, lead in entry.leads or {} do
			local where = "état " .. stateName .. ", entrée depuis " .. from
			if not known[from] then
				table.insert(problems, where .. " : état d'origine inconnu")
			end
			if not set.clips[lead.clip] then
				table.insert(problems, where .. " : piste inconnue " .. tostring(lead.clip))
			end
			if lead.duration <= 0 or (lead.fade or 0) < 0 or (lead.release or 0) < 0 then
				table.insert(problems, where .. " : durée ou fondu invalide")
			end
		end
		for from, fade in entry.fadeFrom or {} do
			if not known[from] or fade < 0 then
				table.insert(
					problems,
					"état " .. stateName .. ", fondu depuis " .. from .. " : origine inconnue ou fondu négatif"
				)
			end
		end
		if entry.minRate and (entry.minRate <= 0 or entry.minRate > set.maxRate) then
			table.insert(problems, "état " .. stateName .. " : vitesse de lecture minimale invalide")
		end
	end
	local moves: { [string]: Types.MoveAnimation } = set.moves or {}
	for slot, entry in moves do
		for _, name in { entry.clip, entry.charge or entry.clip } do
			if not set.clips[name] then
				table.insert(problems, "coup " .. slot .. " : piste inconnue " .. tostring(name))
			end
		end
		if entry.ticks <= 0 or math.min(entry.fade or 0, entry.release or 0, entry.chargeFade or 0) < 0 then
			table.insert(problems, "coup " .. slot .. " : durée ou fondu invalide")
		end
	end
	table.sort(problems)
	return problems
end

return AnimationPlayback
