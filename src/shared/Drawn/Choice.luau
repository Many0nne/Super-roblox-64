-- Choix du dessin d'un personnage dessiné, en fonctions pures : ce que fait le combattant à un tick -> piste, image et
-- pièces montrées. Même règle pour le joueur local (vue tirée de sa simulation) et pour les autres (vue déduite des annonces du
-- serveur, Shared.Drawn.Remote). Voir docs/characters.md, « Du modèle au jeu ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatTypes = require(ReplicatedStorage.Shared.Combat.Types)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local Downed = require(ReplicatedStorage.Shared.Combat.Downed)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local Rebirth = require(ReplicatedStorage.Shared.Combat.Rebirth)
local MoveTrack = require(ReplicatedStorage.Shared.Drawn.MoveTrack)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local Types = require(ReplicatedStorage.Shared.Drawings.Types)

local States = Fighter.States

-- Ce que fait un combattant à un tick
export type View = {
	-- État nommé (Fighter.States)
	name: string,
	grounded: boolean,
	-- Coup en cours (emplacement du kit), son tick sans la charge (1 : le premier), sa charge et si elle est en cours
	moveId: string?,
	moveTick: number,
	charge: number,
	charging: boolean,
	-- Le contre a pris : il riposte
	riposting: boolean,
	-- Tick du petit coup du maintien en cours (0 : aucun)
	pummelTick: number,
	-- Arrêt sur image : le dessin ne bouge pas
	frozen: boolean,
	-- Ticks d'étourdissement du coup reçu
	hitstun: number,
	-- La remontée du rebord mène à une attaque (elle est plus courte)
	ledgeAttack: boolean,
	-- Il va dos à son regard
	backwards: boolean,
	-- Durée (ticks) du recul en cours après une attaque annulée (issue #97)
	rebound: number?,
	-- Mis à terre : sur le ventre, et tick dans la situation (issue #103)
	prone: boolean?,
	downTick: number?,
	-- L'état recommence à ce tick sans avoir changé de nom (départ relancé)
	restarted: boolean?,
	-- Vu de loin, l'état en est déjà à sa suite : la piste qui l'annonce n'arrive qu'à ce moment
	late: boolean?,
}

-- Dessin choisi : piste, image (à partir de 1), ticks de charge qui décident des pièces montrées (nil : toutes), studs dont il
-- est descendu (un dessin fait pour le vol, posé au sol), et vrai s'il se montre en miroir (coup qui frappe derrière lui)
export type Shown = { track: string, frame: number, charge: number?, drop: number?, mirrored: boolean? }

-- Ce qu'il faut retenir d'un tick à l'autre : état affiché, état d'où il venait, ticks passés dedans, sens du saut, piste du
-- coup reçu, et dernier dessin du coup en cours
export type Memory = {
	state: string,
	origin: string?,
	ticks: number,
	backwards: boolean,
	hit: string,
	move: Shown?,
}

local Choice = {}

-- Vitesse vers l'arrière (studs/s) à partir de laquelle un saut est un saut arrière
Choice.BACK_SPEED = 1
-- Variante arrière d'un saut : son nom suivi de ce suffixe
local BACK_SUFFIX = "Back"
-- Coups reçus : ticks d'étourdissement jusqu'auxquels c'est un petit coup, et images du gros coup jouées en l'air avant de
-- tournoyer
local STRUCK = { [States.Tumble] = true, [States.Stunned] = true }
local LIGHT, HEAVY = "HitLight", "HitHeavy"
local LIGHT_HITSTUN, HEAVY_AIR_TICKS = 22, 16
-- Coup sans piste à lui : premier dessin de la piste la plus proche
local STAND_INS = { [States.Attack] = "Idle", [States.AirAttack] = "Fall" }
-- États dont la fin passe par la même transition qu'une réception
local LIKE_LANDING = { [States.AttackLand] = States.Land, [States.DodgeLand] = States.Land }
local JUMPS = { [States.Jump] = true, [States.AirJump] = true }

-- Recul après une attaque annulée (issue #97) : le dessin d'une prise lâchée (il part à reculons, puis se rattrape), étiré
local REBOUND_TRACK = States.GrabRelease

-- Départ et demi-tours (issue #117), aucun dessin à eux : le départ de course puis le freinage s'il va à son terme ; le freinage
-- pendant un demi-tour, puis le départ une fois retourné
local GROUND_TRACKS: { [string]: { first: string, second: string? } } = {
	[States.Dash] = { first = "RunStart", second = States.Skid },
	[States.Turn] = { first = States.Skid },
	[States.TurnRun] = { first = States.Skid, second = "RunStart" },
}

-- Mis à terre (issue #103), provisoire : aucun dessin à lui. Allongé : l'image couchée de sa culbute, posée au sol ; en roulant :
-- la roulade ; relevé et rattrapage : la réception d'un coup aérien
local LYING = {
	[false] = { track = States.Tumble, frame = 5, drop = 0.95 },
	[true] = { track = States.Tumble, frame = 17, drop = 1.5 },
}
local DOWN_TRACKS = {
	[States.GetUp] = States.AttackLand,
	[States.DownRoll] = States.Roll,
	[States.Tech] = States.AttackLand,
	[States.TechRoll] = States.Roll,
}
local DOWN_LENGTHS = {
	[States.GetUp] = DownConfig.ACTIONS.Stand.ticks,
	[States.DownRoll] = DownConfig.ACTIONS.RollForward.ticks,
	[States.Tech] = DownConfig.ACTIONS.Tech.ticks,
	[States.TechRoll] = DownConfig.ACTIONS.TechForward.ticks,
}
-- Part du relevé pendant laquelle il est encore couché
local STAND_LYING_TICKS = 8

-- Cette méthode permet de créer la mémoire d'un combattant lorsqu'il apparaît.
function Choice.newMemory(): Memory
	return { state = States.Idle, origin = nil, ticks = 0, backwards = false, hit = LIGHT, move = nil }
end

-- Cette méthode permet de montrer un combattant sur son socle de réapparition lorsqu'il y est depuis `tick` ticks : allongé, puis
-- relevé, puis au repos, les pieds posés. `view` : ce qu'il montrerait sans cela.
function Choice.onRebirth(view: View, tick: number): View
	local name, at = Rebirth.shown(tick)
	local shown = table.clone(view)
	shown.name, shown.downTick = name or States.Idle, at
	shown.prone, shown.grounded = true, true
	shown.moveId, shown.restarted = nil, false
	return shown
end

-- Cette méthode permet de tirer la vue du joueur local de sa simulation lorsqu'un tick vient d'être simulé.
function Choice.viewOf(state: Fighter.State): View
	local view: View = {
		name = state.name,
		grounded = state.body.grounded,
		moveId = state.moveId,
		moveTick = state.moveTick - state.charge,
		charge = state.charge,
		charging = state.charging,
		riposting = state.riposte ~= nil,
		pummelTick = state.pummelTick,
		frozen = state.hitlag > 0,
		hitstun = if state.pending then state.pending.hitstun else state.hitstun,
		ledgeAttack = state.ledgeAction == LedgeConfig.Kinds.Attack,
		backwards = state.body.vx * state.body.facing < -Choice.BACK_SPEED,
		rebound = state.reboundTotal,
		prone = state.prone,
		downTick = state.downTick,
		restarted = state.name == state.body.name and state.body.ticksInState == 0 and state.hitlag == 0,
	}
	return if state.rebirthTick then Choice.onRebirth(view, state.rebirthTick) else view
end

-- Cette méthode permet de donner les ticks passés dans un état au sol avant que son second dessin prenne la suite, d'après les stats
-- du personnage : fin du départ tenu, regard retourné.
local function groundSplit(name: string, stats: CharacterTypes.MovementStats): number
	return if name == States.Dash then stats.dashTicks else stats.turnRunFlipTick - 1
end

-- Cette méthode permet de donner le dessin d'un combattant mis à terre lorsqu'on n'en a pas de propre ; nil s'il ne l'est pas.
local function downShown(view: View, set: Types.Set): Shown?
	local name = view.name
	local track, tick = DOWN_TRACKS[name], view.downTick or 1
	local lying = name == States.Crash or name == States.Downed
	if lying or (name == States.GetUp and tick <= STAND_LYING_TICKS) then
		return LYING[view.prone == true]
	elseif not track or not set.tracks[track] then
		return nil
	end
	-- La piste s'étire sur la durée de l'état
	local length = #set.tracks[track].frames
	return { track = track, frame = math.clamp(math.ceil(tick * length / DOWN_LENGTHS[name]), 1, length) }
end

-- Cette méthode permet de borner une image à la longueur de sa piste lorsqu'on la choisit.
local function at(set: Types.Set, track: string, frame: number, charge: number?): Shown
	return { track = track, frame = math.clamp(frame, 1, #set.tracks[track].frames), charge = charge }
end

-- Cette méthode permet de donner où pend la proie d'un personnage dessiné (avance devant ses pieds, hauteur) lorsqu'il montre ce
-- dessin : au point habituel de l'hameçon, ou là où sa piste l'emmène, derrière lui si le dessin est en miroir.
function Choice.hookOf(set: Types.Set, shown: Shown): (number, number)
	local span = MoveTrack.spanAt(set.tracks[shown.track].hooks, shown.frame)
	local forward, height = set.hook[1], set.hook[2]
	if span then
		forward, height = span[3], span[4]
	end
	return if shown.mirrored then -forward else forward, height
end

-- Cette méthode permet de dire de quel côté de son regard un personnage dessiné a sa proie posée : devant (1), derrière (-1) une fois
-- retourné par sa projection arrière, tant que le serveur ne l'a pas fait partir.
function Choice.preySide(shown: Shown, moves: CombatTypes.MoveSet): number
	local throw = Moves.Slots.ThrowBack
	return if shown.track == throw and shown.frame > moves[throw].startup then -1 else 1
end

-- Cette méthode permet de choisir le dessin d'un coup qui a sa piste : l'image suit le tick du coup ; nil sinon.
local function moveShown(view: View, set: Types.Set): Shown?
	local moveId = view.moveId
	if not moveId then
		return nil
	end
	local track, frame, mirrored = MoveTrack.at(set, moveId, view.moveTick, view.charge, view.charging, view.riposting)
	if not track then
		return nil
	elseif view.charging then
		return { track = track, frame = frame }
	end
	return { track = track, frame = frame, charge = math.max(view.charge - 1, 0), mirrored = mirrored }
end

-- Cette méthode permet de tenir la mémoire à jour lorsque l'état change (origine, sens du saut, force du coup reçu) ou dure
-- d'un tick de plus, sauf pendant un arrêt sur image.
local function remember(memory: Memory, view: View)
	local name = view.name
	if STRUCK[name] and STRUCK[memory.state] then
		-- Il touche le sol ou décolle pendant le même coup reçu : la réaction continue
		memory.state = name
	end
	if name == memory.state then
		if view.restarted then
			memory.ticks = 0
		elseif not view.frozen then
			memory.ticks += 1
		end
		return
	end
	-- Après un coup, la suite repart comme depuis le repos
	memory.origin = LIKE_LANDING[memory.state] or (if STAND_INS[memory.state] then States.Idle else memory.state)
	memory.state = name
	memory.ticks = 0
	if STRUCK[name] then
		memory.hit = if view.hitstun <= LIGHT_HITSTUN then LIGHT else HEAVY
	end
	if JUMPS[name] then
		memory.backwards = view.backwards
	end
end

-- Cette méthode permet de choisir le dessin d'un tick lorsque l'on sait ce que fait le combattant ; à appeler une fois par
-- tick, `memory` retient le reste. `stats` : celles du personnage, dont dépendent les durées au sol.
function Choice.next(memory: Memory, view: View, set: Types.Set, stats: CharacterTypes.MovementStats): Shown
	local tracks = set.tracks
	local move = moveShown(view, set)
	if move then
		memory.state = if view.grounded then States.Attack else States.AirAttack
		memory.move = move
		return move
	end
	if view.name == Downed.States.TumbleFall then
		-- La culbute continue, étourdissement fini
		view = table.clone(view)
		view.name = States.Tumble
	end
	remember(memory, view)
	local name = view.name
	local down = downShown(view, set)
	if down then
		memory.move = nil
		return down
	end
	local finished = memory.move
	memory.move = nil
	if STAND_INS[name] then
		-- Au dernier tick d'un coup, la simulation n'en a plus que le nom : son dessin tient jusqu'à la suite
		return finished or at(set, STAND_INS[name], 1)
	end
	-- Petit coup du maintien : il a son propre compteur
	if name == States.Pummel then
		return at(set, name, view.pummelTick)
	elseif name == States.Rebound then
		local length = #tracks[REBOUND_TRACK].frames
		return at(set, REBOUND_TRACK, math.floor(memory.ticks * length / math.max(view.rebound or length, 1)) + 1)
	end

	local track = if tracks[name] then name else States.Idle
	local ticks = memory.ticks
	local ground = if tracks[name] then nil else GROUND_TRACKS[name]
	if ground then
		if name == States.Turn and memory.origin ~= States.Dash then
			-- Depuis le repos ou la marche, il pivote sans se retenir
			return at(set, States.Idle, 1)
		elseif ground.second then
			local split = if view.late then 0 else groundSplit(name, stats)
			if ticks >= split then
				return at(set, ground.second, ticks - split + 1)
			end
		end
		return at(set, ground.first, ticks + 1)
	end
	if name == States.ShieldDrop then
		-- Sa piste s'étire sur la baisse
		ticks = math.floor(ticks * #tracks[name].frames / ShieldConfig.STATS.dropLag)
	elseif name == States.LedgeClimb and view.ledgeAttack then
		-- Avant l'attaque du rebord, la montée est plus courte : la piste entière y tient
		ticks = math.floor(ticks * LedgeConfig.LEDGE.climbTicks / LedgeConfig.LEDGE.attackClimbTicks)
	elseif name == States.Shield and memory.origin == States.ShieldStun then
		-- Le bouclier était déjà levé avant le coup bloqué
		ticks += #tracks[name].frames
	elseif name == States.AirDodge and ticks >= #tracks[name].frames then
		-- Esquive dirigée, plus longue que sa piste : il finit en chute
		ticks -= #tracks[name].frames
		track = States.Fall
	elseif STRUCK[name] then
		local length = if memory.hit == HEAVY and name == States.Tumble
			then HEAVY_AIR_TICKS
			else #tracks[memory.hit].frames
		if ticks < length then
			return at(set, memory.hit, ticks + 1)
		end
		ticks -= length
	end
	local leads = set.leads[name]
	-- Un départ allé à son terme finit en freinant : il se redresse pareil
	local origin = if name == States.Idle and memory.origin == States.Dash then States.Skid else memory.origin
	local lead = leads and (leads[origin or ""] or leads["*"])
	if lead then
		local length = #tracks[lead].frames
		if ticks < length then
			return at(set, lead, ticks + 1)
		end
		ticks -= length
	end
	if memory.backwards and JUMPS[name] then
		track ..= BACK_SUFFIX
	end
	local length = #tracks[track].frames
	return at(set, track, if tracks[track].loop then ticks % length + 1 else ticks + 1)
end

-- Cette méthode permet de savoir si une pièce du dessin choisi se montre lorsqu'elle dépend de la charge du smash ou de
-- l'hameçon de celui qui le tient (`hooked`).
function Choice.isVisible(set: Types.Set, owner: string, shown: Shown, hooked: boolean): boolean
	if owner == set.hookPart and not hooked then
		return false
	end
	local charge = shown.charge
	if charge then
		for _, level in set.chargeLevels do
			if level.part == owner then
				return charge >= level.fromTick and charge < (level.untilTick or math.huge)
			end
		end
	end
	return true
end

-- Cette méthode permet de donner le numéro du dessin choisi lorsqu'on l'affiche.
function Choice.poseOf(set: Types.Set, shown: Shown): number
	return set.tracks[shown.track].frames[shown.frame]
end

-- Cette méthode permet de trouver le dessin d'une explosion, `ticks` ticks après son début, et si son titre se montre ; nil
-- une fois finie.
function Choice.blastAt(objects: Types.Objects, ticks: number): (string?, boolean)
	local title = objects.title
	local titled = ticks >= title.frames[1] and ticks <= title.frames[2]
	local first = 0
	for _, step in objects.blast do
		first += step.frames
		if ticks < first then
			return step.part, titled
		end
	end
	return nil, false
end

return Choice
