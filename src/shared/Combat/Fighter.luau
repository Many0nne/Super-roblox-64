-- Machine à états d'un combattant en fonctions pures : elle enveloppe la simulation du déplacement (Shared.Movement)
-- et y ajoute les coups, l'arrêt sur image, l'étourdissement et le vol d'éjection. État + entrées + personnage +
-- stage -> nouvel état, un tick (1/60 s) à la fois. Rejouable à l'identique par le client, le serveur (mannequin) et
-- les tests Lune. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Knockback = require(ReplicatedStorage.Shared.Combat.Knockback)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Character = CharacterTypes.Character
type Stage = StageTypes.Stage

-- Entrées d'un tick : celles du déplacement, plus `up` (haut tenu), `attack` (attaque tenue) et `attackPressed`
-- (nouvel appui depuis le tick précédent ; absent, il est déduit du passage de relâché à tenu).
export type Input = Movement.Input & {
	up: boolean?,
	attack: boolean?,
	attackPressed: boolean?,
}

-- État d'un combattant. `body` : état du déplacement (position des pieds, vitesse, regard) ; `name` : état nommé
-- (Fighter.States), celui du déplacement quand aucun état de combat ne s'applique.
export type State = {
	body: Movement.State,
	name: string,
	ticksInState: number,
	-- Coup en cours (emplacement du kit) et son tick (1 = premier tick) ; `moveSeq` compte les coups lancés
	moveId: string?,
	moveTick: number,
	moveSeq: number,
	-- Cibles déjà touchées par le coup en cours : un coup ne touche qu'une fois chaque cible
	struck: { [any]: boolean },
	-- Ticks d'arrêt sur image restants : rien ne bouge, ni le coup ni le corps
	hitlag: number,
	-- Éjection reçue, appliquée à la fin de l'arrêt sur image
	pending: Types.Launch?,
	-- Ticks d'étourdissement restants : aucun contrôle
	hitstun: number,
	-- Vrai tant que le combattant vole sur l'élan d'une éjection, contrôle repris : l'élan se perd au rythme de
	-- l'éjection jusqu'à retomber sous sa vitesse en l'air, ou jusqu'à l'atterrissage
	launched: boolean,
	-- Ticks restants de la récupération d'un coup aérien interrompu par l'atterrissage
	landingLag: number,
	-- Ticks pendant lesquels un appui sur attaque reste à servir
	attackBuffer: number,
	attackHeld: boolean,
	-- Ticks écoulés depuis le dernier demi-tour fait en l'air (plafonnés à la fenêtre du coup arrière)
	airTurnTicks: number,
	-- Vrai depuis un coup lancé bas tenu, jusqu'à ce que bas soit relâché : ce bas-là a servi à choisir le coup, il
	-- ne déclenche ni chute rapide ni descente de plateforme
	downLock: boolean,
}

-- Cible possible d'un coup : identifiant libre (modèle, nom), position des pieds et boîte.
export type Target = {
	id: any,
	x: number,
	y: number,
	hurtbox: Types.Hurtbox,
}

-- Coup porté : cible, index de la zone dans le coup, et ce qu'elle inflige.
export type Strike = {
	id: any,
	hitbox: number,
	hit: Types.Hit,
}

local Fighter = {}

-- États nommés : ceux du déplacement, plus coup au sol, coup aérien, récupération d'un coup aérien à
-- l'atterrissage, vol d'éjection (étourdi en l'air, ou figé par l'arrêt sur image d'un coup reçu) et étourdi au sol.
local states = table.clone(Movement.States) :: { [string]: string }
states.Attack = "Attack"
states.AirAttack = "AirAttack"
states.AttackLand = "AttackLand"
states.Tumble = "Tumble"
states.Stunned = "Stunned"
Fighter.States = table.freeze(states)
local States = Fighter.States

-- Cette méthode permet de donner au déplacement les entrées d'un combattant qui ne peut pas bouger (coup au sol,
-- récupération) : aucune direction, aucun nouvel appui ; les touches tenues le restent pour ne rien déclencher ensuite.
local function lockedInput(input: Input): Movement.Input
	return {
		moveX = 0,
		run = false,
		jump = input.jump,
		down = input.down,
		jumpPressed = false,
		downPressed = false,
	}
end

-- Cette méthode permet de donner au déplacement les entrées d'un combattant pendant un coup aérien : il garde son
-- élan, dérive et peut lancer la chute rapide, mais ne saute pas. `downLock` : bas a servi à choisir le coup, il
-- est ignoré.
local function driftInput(input: Input, downLock: boolean): Movement.Input
	return {
		moveX = input.moveX,
		run = input.run,
		jump = input.jump,
		down = input.down and not downLock,
		jumpPressed = false,
		downPressed = if downLock then false else input.downPressed,
	}
end

-- Cette méthode permet de donner au déplacement les entrées d'un combattant libre lorsque bas est encore tenu
-- depuis un coup lancé avec lui : tout passe, sauf ce bas-là.
local function freeInput(input: Input, downLock: boolean): Movement.Input
	if not downLock then
		return input
	end
	return {
		moveX = input.moveX,
		run = input.run,
		jump = input.jump,
		down = false,
		jumpPressed = input.jumpPressed,
		downPressed = false,
	}
end

-- Cette méthode permet de donner au déplacement les entrées d'un combattant étourdi : seule la direction tenue
-- compte, et seulement en l'air (influence légère sur le vol).
local function tumbleInput(input: Input, grounded: boolean): Movement.Input
	return {
		moveX = if grounded then 0 else input.moveX,
		run = false,
		jump = false,
		down = false,
		jumpPressed = false,
		downPressed = false,
	}
end

-- Cette méthode permet de choisir les stats de mouvement d'un combattant qui a le contrôle lorsqu'un tick est
-- simulé : celles de la reprise de contrôle tant qu'il vole sur l'élan d'une éjection, les siennes sinon.
local function controlStats(s: State, character: Character): CharacterTypes.MovementStats
	local stats = character.movement
	local body = s.body
	if s.launched and (body.grounded or math.abs(body.vx) <= stats.airMaxSpeed) then
		s.launched = false
	end
	return if s.launched then Knockback.recoveryStats(stats) else stats
end

-- Cette méthode permet de terminer le coup en cours lorsqu'il arrive au bout ou qu'il est interrompu.
local function endMove(s: State)
	s.moveId = nil
	s.moveTick = 0
end

-- Cette méthode permet de lancer le coup demandé lorsqu'un appui sur attaque est à servir : elle choisit le coup
-- selon la situation et les directions tenues, et oriente le combattant. Pendant la préparation d'un saut, haut
-- tenu annule le saut pour donner le coup haut au sol ; sinon l'appui attend le décollage. Lancé bas tenu, le coup
-- annule la chute rapide que ce bas vient de déclencher : bas + attaque donne le coup bas, pas une chute rapide.
local function tryStartMove(s: State, input: Input, character: Character)
	local body = s.body
	local up = input.up == true
	if body.grounded and body.jumpSquat > 0 and not up then
		return
	end
	local turnedRecently = s.airTurnTicks < CombatConfig.AIR_BACK_WINDOW_TICKS
	local slot, facing = Moves.select(body.grounded, input.moveX, up, input.down, body.facing, turnedRecently)
	if not character.moves[slot] then
		return
	end
	body = table.clone(body)
	body.facing = facing
	body.jumpSquat = 0
	body.jumpBuffer = 0
	s.downLock = input.down == true
	if s.downLock and not body.grounded then
		body.fastFalling = false
		body.fastFallArmed = false
		body.vy = math.max(body.vy, -character.movement.maxFallSpeed)
	end
	s.body = body
	s.moveId = slot
	s.moveTick = 0
	s.moveSeq += 1
	s.struck = {}
	s.attackBuffer = 0
end

-- Cette méthode permet d'avancer d'un tick un combattant qui porte un coup : au sol il ne se déplace plus (il
-- glisse sur son élan), en l'air il garde son élan et son regard ; l'atterrissage interrompt un coup aérien.
local function stepMove(s: State, input: Input, character: Character, stage: Stage)
	local move = character.moves[s.moveId :: string]
	local before = s.body
	s.moveTick += 1
	if move.air then
		local body = Movement.step(before, driftInput(input, s.downLock), controlStats(s, character), stage)
		body.facing = before.facing
		s.body = body
		if body.grounded then
			endMove(s)
			s.landingLag = move.landingLag or 0
			return
		end
	else
		local body = Movement.step(before, lockedInput(input), character.movement, stage)
		s.body = body
		-- Glissé hors du bord : le coup au sol est abandonné, le combattant tombe
		if not body.grounded then
			endMove(s)
			return
		end
	end
	if s.moveTick >= Moves.duration(move) then
		endMove(s)
	end
end

-- Cette méthode permet d'avancer d'un tick un combattant étourdi : son vol suit les stats d'éjection ; s'il touche
-- le sol assez vite il rebondit, sinon il s'y pose et finit son étourdissement en glissant.
local function stepTumble(s: State, input: Input, character: Character, stage: Stage)
	local before = s.body
	local stats = Knockback.tumbleStats(character.movement)
	local body = Movement.step(before, tumbleInput(input, before.grounded), stats, stage)
	body.facing = before.facing
	if not before.grounded and body.grounded and -before.vy >= CombatConfig.BOUNCE_MIN_SPEED then
		body =
			Movement.launch(body, body.vx * CombatConfig.BOUNCE_FRICTION, -before.vy * CombatConfig.BOUNCE_RESTITUTION)
	end
	s.body = body
	s.hitstun -= 1
end

-- Cette méthode permet d'avancer d'un tick un combattant libre de ses mouvements, et de retenir depuis combien de
-- ticks il s'est retourné en l'air (fenêtre du coup arrière).
local function stepFree(s: State, input: Input, character: Character, stage: Stage)
	local before = s.body
	local body = Movement.step(before, freeInput(input, s.downLock), controlStats(s, character), stage)
	s.body = body
	local window = CombatConfig.AIR_BACK_WINDOW_TICKS
	if body.grounded then
		s.airTurnTicks = window
	elseif not before.grounded and body.facing ~= before.facing then
		s.airTurnTicks = 0
	else
		s.airTurnTicks = math.min(s.airTurnTicks + 1, window)
	end
end

-- Cette méthode permet de nommer l'état d'un combattant éjecté ou étourdi lorsqu'un tick se termine : en vol (ou
-- figé par l'arrêt sur image du coup reçu), ou étourdi au sol.
local function stunName(s: State): string
	return if s.pending or not s.body.grounded then States.Tumble else States.Stunned
end

-- Cette méthode permet de créer l'état d'un combattant lorsqu'il apparaît : immobile, sans coup en cours. Une
-- attaque déjà tenue ne déclenche rien.
function Fighter.newState(x: number, y: number, facing: number, character: Character, stage: Stage): State
	local body = Movement.newState(x, y, facing, character.movement, stage)
	return {
		body = body,
		name = body.name,
		ticksInState = 0,
		moveId = nil,
		moveTick = 0,
		moveSeq = 0,
		struck = {},
		hitlag = 0,
		pending = nil,
		hitstun = 0,
		launched = false,
		landingLag = 0,
		attackBuffer = 0,
		attackHeld = true,
		airTurnTicks = CombatConfig.AIR_BACK_WINDOW_TICKS,
		downLock = false,
	}
end

-- Cette méthode permet d'avancer un combattant d'un tick lorsque ses entrées sont connues ; elle retourne un
-- nouvel état sans modifier celui qu'elle reçoit. Ordre : arrêt sur image, étourdissement, récupération
-- d'atterrissage, coup en cours ou nouveau coup, sinon déplacement libre. L'état porte le nom de ce que le tick a
-- simulé : un coup de N ticks est nommé « coup » pendant N ticks exactement.
function Fighter.step(state: State, input: Input, character: Character, stage: Stage): State
	local s = table.clone(state)
	local name = state.name

	local pressed = input.attack == true and not state.attackHeld
	if input.attackPressed ~= nil then
		pressed = input.attackPressed
	end
	s.attackHeld = input.attack == true
	if pressed then
		s.attackBuffer = CombatConfig.ATTACK_BUFFER_TICKS
	end
	if s.downLock and not input.down then
		s.downLock = false
	end

	if s.hitlag > 0 then
		-- Arrêt sur image : tout est figé (l'attaquant garde le nom de son coup), et l'éjection reçue part à la fin
		s.hitlag -= 1
		if s.pending then
			name = States.Tumble
			if s.hitlag == 0 then
				s.body = Movement.launch(s.body, s.pending.vx, s.pending.vy)
				s.hitstun = s.pending.hitstun
				s.launched = true
				s.pending = nil
			end
		end
	else
		if s.hitstun > 0 then
			stepTumble(s, input, character, stage)
			name = stunName(s)
		elseif s.landingLag > 0 then
			s.body = Movement.step(s.body, lockedInput(input), character.movement, stage)
			s.landingLag = if s.body.grounded then s.landingLag - 1 else 0
			name = States.AttackLand
		else
			if not s.moveId and s.attackBuffer > 0 then
				tryStartMove(s, input, character)
			end
			local move = if s.moveId then character.moves[s.moveId] else nil
			if move then
				stepMove(s, input, character, stage)
				name = if move.air then States.AirAttack else States.Attack
			else
				stepFree(s, input, character, stage)
				name = s.body.name
			end
		end
		if s.attackBuffer > 0 then
			s.attackBuffer -= 1
		end
	end

	s.ticksInState = if name == state.name then state.ticksInState + 1 else 0
	s.name = name
	return s
end

-- Cette méthode permet de faire encaisser une éjection à un combattant lorsqu'un coup le touche : ce qu'il faisait
-- est interrompu, il est figé le temps de l'arrêt sur image puis part étourdi. Reçu au sol, un coup vers le bas le
-- fait repartir vers le haut.
function Fighter.applyHit(state: State, launch: Types.Launch): State
	local s = table.clone(state)
	endMove(s)
	s.landingLag = 0
	s.attackBuffer = 0
	s.hitstun = 0
	local vy = launch.vy
	if s.body.grounded and vy < 0 then
		vy = -vy * CombatConfig.GROUND_REFLECT
	end
	local pending = { vx = launch.vx, vy = vy, hitstun = launch.hitstun, hitlag = launch.hitlag }
	if launch.hitlag > 0 then
		s.hitlag = launch.hitlag
		s.pending = pending
	else
		s.hitlag = 0
		s.pending = nil
		s.body = Movement.launch(s.body, pending.vx, pending.vy)
		s.hitstun = pending.hitstun
		s.launched = true
	end
	s.name = stunName(s)
	s.ticksInState = 0
	return s
end

-- Cette méthode permet de lister les zones du coup en cours placées dans le plan lorsqu'on cherche des cibles ou
-- qu'on les affiche (debug) ; `margin` les agrandit. Liste vide hors de la fenêtre active.
function Fighter.activeShapes(
	state: State,
	character: Character,
	margin: number?
): { { index: number, shape: Hitboxes.Shape } }
	local shapes = {}
	local move = if state.moveId then character.moves[state.moveId] else nil
	if not move then
		return shapes
	end
	local body = state.body
	for _, index in Moves.activeHitboxes(move, state.moveTick) do
		table.insert(shapes, {
			index = index,
			shape = Hitboxes.place(move.hitboxes[index], body.x, body.y, body.facing, margin),
		})
	end
	return shapes
end

-- Cette méthode permet de trouver les cibles que touche le coup en cours à ce tick : pour chaque cible pas encore
-- touchée par ce coup, la première zone active (ordre de priorité) qui recouvre sa boîte.
function Fighter.detectHits(state: State, character: Character, targets: { Target }): { Strike }
	local strikes = {}
	local shapes = Fighter.activeShapes(state, character)
	if #shapes == 0 then
		return strikes
	end
	local move = character.moves[state.moveId :: string]
	for _, target in targets do
		if not state.struck[target.id] then
			local rect = Hitboxes.hurtRect(target.x, target.y, target.hurtbox)
			for _, entry in shapes do
				if Hitboxes.overlaps(entry.shape, rect) then
					table.insert(strikes, {
						id = target.id,
						hitbox = entry.index,
						hit = Moves.hitOf(move, move.hitboxes[entry.index]),
					})
					break
				end
			end
		end
	end
	return strikes
end

-- Cette méthode permet de retenir qu'une cible a été touchée par le coup en cours et de figer l'attaquant le temps
-- de l'arrêt sur image ; retourne un nouvel état.
function Fighter.registerHit(state: State, id: any, hitlag: number): State
	local s = table.clone(state)
	s.struck = table.clone(state.struck)
	s.struck[id] = true
	s.hitlag = math.max(s.hitlag, hitlag)
	return s
end

return Fighter
