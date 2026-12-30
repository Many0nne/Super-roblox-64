-- Choix de l'animation d'un combattant en fonctions pures : état du mouvement + vitesse au sol + jeu d'animations
-- -> piste à jouer, vitesse de lecture, fondu. Aucun accès à l'Animator : Client.AnimationController applique le
-- résultat, les tests Lune le vérifient. Voir docs/animations.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimationConfig = require(ReplicatedStorage.Shared.AnimationConfig)
local Types = require(ReplicatedStorage.Shared.Animations.Types)

type AnimationSet = Types.AnimationSet

-- Ce qu'il faut jouer pour un état. `switch` : la piste change (fondu de `fade` secondes) ; sinon la piste en cours
-- continue et seule sa vitesse de lecture est ajustée. `syncPhase` : la nouvelle piste reprend le cycle de la
-- précédente au lieu de repartir du début. `restart` : la piste en cours repart du début. `offset` : secondes déjà
-- écoulées d'une piste non bouclée, quand on revient dans un déplacement commencé plus tôt.
export type Step = {
	clip: string,
	rate: number,
	fade: number,
	switch: boolean,
	syncPhase: boolean,
	restart: boolean,
	offset: number,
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

-- Cette méthode permet de savoir si un combattant se déplace dos à son regard lorsqu'il entre dans un état :
-- `velocityX` est sa vitesse horizontale, `facing` son sens (1 ou -1).
function AnimationPlayback.isBackward(velocityX: number, facing: number): boolean
	return velocityX * facing <= -AnimationConfig.BACKWARD_SPEED
end

-- Cette méthode permet de savoir si l'état affiché vient de commencer lorsqu'une image est rendue : il a changé, ou il recommence
-- (départ relancé avant la fin du précédent), ce que dit l'âge du déplacement qui repart en arrière.
function AnimationPlayback.isEntering(
	previousName: string?,
	previousAge: number,
	stateName: string,
	age: number
): boolean
	return stateName ~= previousName or age < previousAge
end

-- Cette méthode permet de décider ce que joue un combattant lorsque son état du mouvement est connu : la piste
-- d'entrée de l'état pendant ses premiers instants s'il en a une pour l'état d'origine, sinon la piste de l'état (ou
-- la piste en cours si l'état la laisse continuer), sa vitesse de lecture, et s'il faut changer de piste ou la
-- relancer. `entered` : l'état vient de commencer ; `from` : l'état précédent ; `elapsed` : secondes passées dans
-- l'état ; `backward` : il y est entré dos à son regard, la variante arrière de l'état, ou de sa piste
-- d'entrée, remplace alors la piste.
-- `age` : secondes depuis que le déplacement en cours a commencé, plus grand que `elapsed` quand un coup l'a recouvert (un
-- coup aérien fini pendant la montée d'un saut) ; la piste est reprise là où elle en serait, elle ne rejoue pas son début.
-- `played` : position de lecture (secondes) de la piste en cours, pour laisser finir un mouvement qui ne se coupe pas.
-- Retourne nil pour un état sans animation.
function AnimationPlayback.next(
	set: AnimationSet,
	playing: string?,
	stateName: string,
	groundSpeed: number,
	entered: boolean?,
	from: string?,
	elapsed: number?,
	backward: boolean?,
	age: number?,
	played: number?
): Step?
	local entry = set.states[stateName]
	if not entry then
		return nil
	end
	local current = if playing then set.clips[playing] else nil
	if entry.waits and playing and current and played and played < (current.finish or 0) then
		return {
			clip = playing,
			rate = 1,
			fade = 0,
			switch = false,
			syncPhase = false,
			restart = false,
			offset = 0,
		}
	end
	local targetName = if backward and entry.backClip then entry.backClip else entry.clip
	local target = set.clips[targetName]
	if not target then
		return nil
	end
	local lead = if from and entry.leads then entry.leads[from] else nil
	local leadName = if lead then (if backward and lead.backClip then lead.backClip else lead.clip) else nil
	if lead and leadName and set.clips[leadName] and (elapsed or 0) < lead.duration then
		local switch = leadName ~= playing
		return {
			clip = leadName,
			rate = 1,
			fade = lead.fade or fadeInto(set, entry, from),
			switch = switch,
			syncPhase = false,
			restart = not switch and entered == true and not lead.continues,
			offset = lead.offset or 0,
		}
	end
	local late = entry.late
	if late and set.clips[late.clip] and (elapsed or 0) >= late.at then
		return {
			clip = late.clip,
			rate = 1,
			fade = late.fade or entry.fade or set.fade,
			switch = late.clip ~= playing,
			syncPhase = false,
			restart = false,
			offset = 0,
		}
	end
	local name, clip = targetName, target
	-- Freinage, demi-tour : la piste de déplacement en cours continue plutôt que de céder la place à celle de l'état
	if entry.keepCycle and playing and current and current.cycle ~= nil and current.cycle == target.cycle then
		name, clip = playing, current
	end
	local switch = name ~= playing
	return {
		clip = name,
		rate = AnimationPlayback.rate(set, clip, entry, groundSpeed),
		-- Au bout de la piste d'entrée, le fondu de relâche
		fade = if lead and lead.release then lead.release else fadeInto(set, entry, from),
		switch = switch,
		syncPhase = switch and current ~= nil and clip.cycle ~= nil and current.cycle == clip.cycle,
		restart = not switch and entered == true and entry.restart == true,
		offset = if switch and entered then age or 0 else 0,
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
		if clip.finish and clip.finish <= 0 then
			table.insert(problems, "piste " .. name .. " : durée à ne pas couper nulle ou négative")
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
		if entry.backClip and not set.clips[entry.backClip] then
			table.insert(problems, "état " .. stateName .. " : variante arrière inconnue " .. entry.backClip)
		end
		for from, lead in entry.leads or {} do
			local where = "état " .. stateName .. ", entrée depuis " .. from
			if not known[from] then
				table.insert(problems, where .. " : état d'origine inconnu")
			end
			if not set.clips[lead.clip] then
				table.insert(problems, where .. " : piste inconnue " .. tostring(lead.clip))
			end
			if lead.backClip and not set.clips[lead.backClip] then
				table.insert(problems, where .. " : variante arrière inconnue " .. lead.backClip)
			end
			if lead.duration <= 0 or (lead.fade or 0) < 0 or (lead.release or 0) < 0 then
				table.insert(problems, where .. " : durée ou fondu invalide")
			end
			if (lead.offset or 0) < 0 then
				table.insert(problems, where .. " : début négatif")
			end
		end
		local late = entry.late
		if late and (not set.clips[late.clip] or late.at <= 0 or (late.fade or 0) < 0) then
			table.insert(problems, "état " .. stateName .. " : suite invalide")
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
	table.sort(problems)
	return problems
end

return AnimationPlayback
