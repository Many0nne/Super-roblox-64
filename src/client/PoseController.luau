-- Rendu des coups, par-dessus l'animation en cours : une animation en poses clés calées sur les ticks du coup
-- (Shared.Combat.MoveAnimation), ou à défaut une pose provisoire par coup, et une pose par état de combat (éjecté,
-- étourdi). Chaque client les joue pour tous les combattants : le joueur local d'après sa simulation, les autres d'après
-- les attributs que le serveur écrit sur leur modèle. Voir docs/combat.md, « Animations des coups ».
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BodyPose = require(Shared.Combat.BodyPose)
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local Counter = require(Shared.Combat.Counter)
local DefenseConfig = require(Shared.DefenseConfig)
local Fighter = require(Shared.Combat.Fighter)
local GameConfig = require(Shared.GameConfig)
local Ledge = require(Shared.Combat.Ledge)
local LedgeConfig = require(Shared.LedgeConfig)
local MoveAnimation = require(Shared.Combat.MoveAnimation)
local MovementConfig = require(Shared.MovementConfig)
local Moves = require(Shared.Combat.Moves)
local ShieldConfig = require(Shared.ShieldConfig)
local StageGeometry = require(Shared.StageGeometry)
local StageTypes = require(Shared.Stages.Types)
local Types = require(Shared.Combat.Types)

local MovementController = require(script.Parent.MovementController)
local PropDisplay = require(script.Parent.PropDisplay)
local RigJoints = require(script.Parent.RigJoints)
local ShieldDisplay = require(script.Parent.ShieldDisplay)

local PoseController = {}

-- Durée (secondes) du fondu d'une pose : entrée, sortie, et lissage du poids pendant un coup
local BLEND_TIME = 0.06
-- Écart maximal (secondes) entre deux images dessinées dont on tient compte pour prévoir une chute
local MAX_RENDER_STEP = 0.1
-- Hauteur (studs) au-dessus du sol à partir de laquelle un combattant distant est montré en l'air
local AIRBORNE_HEIGHT = 0.25

local RENDER_STEP_NAME = "FighterGroundClearance"

-- Pose en cours d'un modèle : ses articulations (par nom), la pose jouée et son poids (0 : animation seule, 1 :
-- pose seule), et pour un combattant distant le coup et l'étourdissement annoncés par le serveur avec l'heure
-- locale de leur arrivée.
type Rig = {
	joints: { [string]: Instance },
	pose: { [string]: CFrame }?,
	weight: number,
	move: string?,
	-- Vrai tant que le coup annoncé est un smash en charge ; `charge` : ticks de charge faits quand il est parti
	charging: boolean,
	charge: number,
	-- Arrêt sur image (ticks) de la riposte annoncée par un contre, nil sinon
	riposteLag: number?,
	-- Fondu entre une animation de coup et ce que le corps faisait avant ou fera après
	fade: MoveAnimation.Fade,
	-- Vrai : la dernière animation jouée est celle d'un coup aérien, ses pieds ne doivent pas entrer dans le sol
	aerial: boolean,
	-- Hauteur prévue au-dessus du sol à la prochaine image dessinée
	clearance: number,
	moveStamp: unknown,
	-- Annonce qui a commencé le coup : la charge d'un smash et le coup qui la suit sont le même geste
	moveSource: unknown,
	moveStart: number,
	stunTicks: number,
	stunStamp: unknown,
	stunStart: number,
	-- Rebord annoncé par le serveur : sorte (LedgeConfig.Kinds) et heure locale de sa réception
	ledgeStamp: unknown,
	ledgeKind: string?,
	ledgeStart: number,
}

local rigs: { [Model]: Rig } = setmetatable({}, { __mode = "k" }) :: any
-- Poses déjà converties en CFrame, par table de pose
local compiled: { [Types.Pose]: { [string]: CFrame } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de convertir une pose en données (degrés, studs) en transformations d'articulations
-- lorsqu'elle est jouée pour la première fois.
local function compile(pose: Types.Pose): { [string]: CFrame }
	local cached = compiled[pose]
	if cached then
		return cached
	end
	local result = {}
	for joint, values in pose do
		local rotation = CFrame.Angles(math.rad(values[1]), math.rad(values[2]), math.rad(values[3]))
		result[joint] = CFrame.new(values[4] or 0, values[5] or 0, values[6] or 0) * rotation
	end
	compiled[pose] = result
	return result
end

-- Cette méthode permet de retrouver ce qu'un modèle affiche lorsqu'on le pose : ses articulations, complétées à mesure
-- qu'elles arrivent chez le client (aucune pour le mannequin), et ses poses en cours.
local function rigOf(model: Model): Rig
	local rig = rigs[model]
	if rig then
		return rig
	end
	local created: Rig = {
		joints = RigJoints.track(model),
		pose = nil,
		weight = 0,
		move = nil,
		charging = false,
		charge = 0,
		riposteLag = nil,
		fade = MoveAnimation.newFade(),
		aerial = false,
		clearance = math.huge,
		moveStamp = nil,
		moveSource = nil,
		moveStart = 0,
		stunTicks = 0,
		stunStamp = nil,
		stunStart = 0,
		ledgeStamp = nil,
		ledgeKind = nil,
		ledgeStart = 0,
	}
	rigs[model] = created
	return created
end

-- Déroulé minimal d'une pose minutée : préparation, fenêtre active, récupération (ticks), et la pose
type Timed = {
	startup: number,
	active: number,
	recovery: number,
	pose: Types.Pose?,
}

-- Animation de coup à montrer : son tick (charge comprise), sa charge, sa durée, et ce qui identifie ce coup-ci (une
-- autre valeur : un nouveau coup, le corps y passe par un fondu)
type Playing = {
	animation: Types.MoveAnimation,
	tick: number,
	charge: number,
	charging: boolean,
	duration: number,
	source: unknown,
	-- Accessoire tenu pendant le coup (Types.Move.prop)
	prop: string?,
}

-- Cette méthode permet de décrire l'animation à montrer lorsqu'un coup est en cours : au sol ou en l'air, un coup qui a une
-- animation pour chacun passe de l'une à l'autre par un fondu, comme d'un geste à un autre.
local function play(
	move: Types.Move,
	animation: Types.MoveAnimation,
	airborne: boolean,
	tick: number,
	charge: number,
	charging: boolean,
	source: unknown
): Playing
	local variant = MoveAnimation.variant(animation, airborne)
	return {
		animation = variant,
		tick = tick,
		charge = charge,
		charging = charging,
		duration = Moves.duration(move, charge),
		source = if variant == animation then source else tostring(source) .. " en l'air",
		prop = move.prop,
	}
end

-- Cette méthode permet de calculer le poids de la pose d'un coup lorsque son tick est connu (charge non comprise) :
-- elle se met en place pendant la préparation, tient pendant la fenêtre active et se défait pendant la récupération.
local function moveWeight(move: Timed, tick: number): number
	if tick <= move.startup then
		return tick / move.startup
	elseif tick <= move.startup + move.active then
		return 1
	end
	return math.max(1 - (tick - move.startup - move.active) / math.max(move.recovery, 1), 0)
end

-- Cette méthode permet de lire une annonce du serveur ("numéro:valeur") lorsqu'un attribut de combat change ;
-- retourne la valeur, ou nil si l'attribut est vide ou mal formé.
local function parse(value: unknown): string?
	if typeof(value) ~= "string" then
		return nil
	end
	return string.match(value, "^%d+:(.+)$")
end

-- Cette méthode permet de donner le petit coup du maintien d'un personnage lorsqu'on le pose ; nil s'il n'en a pas.
local function pummelOf(character: CharacterTypes.Character): Types.Pummel?
	local grab = character.moves[Moves.Slots.Grab]
	return grab and grab.pummel
end

-- Cette méthode permet de choisir la pose du joueur local et son poids lorsqu'une image est rendue, d'après l'état
-- de sa simulation : coup en cours (son animation s'il en a une ; la riposte d'un contre compte comme un coup), petit
-- coup du maintien, sinon état de combat (il tient, il est tenu, esquive aérienne, chute impuissante...).
local function localPose(state: Fighter.State, character: CharacterTypes.Character): (Types.Pose?, number, Playing?)
	local move = Fighter.currentMove(state, character)
	local pummel = pummelOf(character)
	if move and move.animation then
		return nil,
			0,
			play(
				move,
				move.animation,
				not state.body.grounded,
				state.moveTick,
				state.charge,
				state.charging,
				state.moveSeq
			)
	elseif move and state.charging then
		return move.chargePose or move.pose, 1
	elseif move then
		return move.pose, moveWeight(move, state.moveTick - state.charge)
	elseif state.pummelTick > 0 and pummel then
		return pummel.pose, moveWeight(pummel, state.pummelTick)
	end
	return character.poses[state.name], 1
end

-- Cette méthode permet de retrouver le déroulé d'un coup annoncé par le serveur pour un autre combattant lorsqu'on
-- le pose : un emplacement du kit, le petit coup du maintien, ou l'esquive aérienne (sa pose, sur sa durée, plus
-- longue dirigée que sur place).
local function announcedMove(character: CharacterTypes.Character, slot: string?): Timed?
	if not slot then
		return nil
	elseif slot == DefenseConfig.PUMMEL_MOVE then
		return pummelOf(character)
	elseif slot == DefenseConfig.AIR_DODGE_MOVE or slot == DefenseConfig.AIR_DODGE_DIRECTED_MOVE then
		local pose = character.poses[Fighter.States.AirDodge]
		local stats = CombatTuning.current().dodge
		local duration = if slot == DefenseConfig.AIR_DODGE_DIRECTED_MOVE
			then stats.airDirectedDuration
			else stats.airDuration
		return if pose then { startup = 2, active = math.max(duration - 4, 1), recovery = 2, pose = pose } else nil
	end
	return character.moves[slot]
end

-- État dont un combattant distant prend la pose pour chaque sorte d'annonce du rebord
local LEDGE_STATES = {
	[LedgeConfig.Kinds.Hang] = Fighter.States.LedgeHang,
	[LedgeConfig.Kinds.Climb] = Fighter.States.LedgeClimb,
	[LedgeConfig.Kinds.Attack] = Fighter.States.LedgeClimb,
	[LedgeConfig.Kinds.Roll] = Fighter.States.LedgeRoll,
	[LedgeConfig.Kinds.Jump] = Fighter.States.LedgeJump,
}

-- Cette méthode permet de choisir la pose d'un combattant distant au rebord lorsqu'une image est rendue, d'après
-- l'annonce du serveur : accroché tant que l'annonce dure, puis la façon de le quitter pendant sa durée (réglages en
-- vigueur). Nil sans rien au rebord.
local function ledgePose(model: Model, rig: Rig, character: CharacterTypes.Character, now: number): Types.Pose?
	local value = model:GetAttribute(LedgeConfig.ATTRIBUTE)
	if value ~= rig.ledgeStamp then
		rig.ledgeStamp = value
		rig.ledgeKind = if typeof(value) == "string" then string.match(value, "^%d+:(%a+)") else nil
		rig.ledgeStart = now
	end
	local kind = rig.ledgeKind
	local state = if kind then LEDGE_STATES[kind] else nil
	if not kind or not state then
		return nil
	end
	local duration = Ledge.actionTicks(kind, CombatTuning.current().ledge)
	if kind ~= LedgeConfig.Kinds.Hang and (now - rig.ledgeStart) * MovementConfig.TICK_RATE > duration then
		return nil
	end
	return character.poses[state]
end

-- Cette méthode permet de retenir le coup annoncé par le serveur pour un combattant distant lorsqu'une image est rendue : son
-- heure est celle de l'arrivée de l'annonce, même si autre chose (la fin d'une remontée) l'empêche encore de se voir.
local function readMove(model: Model, rig: Rig, now: number)
	local tickRate = MovementConfig.TICK_RATE
	local moveStamp = model:GetAttribute(CombatConfig.MOVE_ATTRIBUTE)
	if moveStamp ~= rig.moveStamp then
		rig.moveStamp = moveStamp
		local announced = parse(moveStamp)
		local slot, suffix = string.match(announced or "", "^([^:]+):?(.*)$")
		local released = rig.charging and slot == rig.move and suffix ~= CombatConfig.MOVE_CHARGE_SUFFIX
		-- Le smash part de la pose où sa charge s'est arrêtée
		rig.charge = if released
			then math.clamp((now - rig.moveStart) * tickRate, 0, CombatConfig.SMASH_CHARGE_MAX_TICKS)
			else 0
		if not released then
			rig.moveSource = moveStamp
		end
		rig.move = slot
		rig.charging = suffix == CombatConfig.MOVE_CHARGE_SUFFIX
		rig.riposteLag = Counter.parseSuffix(suffix)
		rig.moveStart = now
	end
end

-- Cette méthode permet de choisir la pose d'un combattant distant et son poids lorsqu'une image est rendue,
-- d'après les annonces du serveur : étourdissement en cours, sinon bouclier (cassé ou levé), sinon rebord
-- (accroché, ou la façon de le quitter), sinon coup en cours (petit coup du maintien et esquive aérienne compris),
-- sinon prise (il tient, il est tenu), sinon chute impuissante, minutés sur l'horloge locale.
local function remotePose(
	model: Model,
	rig: Rig,
	character: CharacterTypes.Character,
	now: number
): (Types.Pose?, number, Playing?)
	local tickRate = MovementConfig.TICK_RATE
	readMove(model, rig, now)
	local stunStamp = model:GetAttribute(CombatConfig.STUN_ATTRIBUTE)
	if stunStamp ~= rig.stunStamp then
		rig.stunStamp = stunStamp
		rig.stunTicks = tonumber(parse(stunStamp)) or 0
		rig.stunStart = now
	end
	if rig.stunTicks > 0 and (now - rig.stunStart) * tickRate < rig.stunTicks then
		return character.poses[Fighter.States.Tumble], 1
	end

	local shield = ShieldDisplay.remoteStatus(model, now)
	if shield == ShieldConfig.KIND_BREAK then
		return character.poses[Fighter.States.ShieldBreak], 1
	elseif shield == ShieldConfig.KIND_UP then
		return character.poses[Fighter.States.Shield], 1
	end

	-- L'attaque de remontée est annoncée pendant que la remontée se termine : elle l'emporte
	local onLedge = ledgePose(model, rig, character, now)
	if onLedge and not (rig.move and rig.moveStart > rig.ledgeStart) then
		return onLedge, 1
	end

	-- Riposte d'un contre : sa pose, minutée depuis la fin de l'arrêt sur image
	local riposte = if rig.riposteLag and rig.move then Counter.riposteOf(character.moves[rig.move]) else nil
	local move = riposte or announcedMove(character, rig.move)
	-- Smash en charge : sa pose tient jusqu'à l'annonce du départ du coup (au plus la charge pleine, marge comprise)
	local chargeLimit = CombatConfig.SMASH_CHARGE_MAX_TICKS + CombatConfig.CHARGE_TOLERANCE_TICKS
	local kitMove = if rig.move then character.moves[rig.move] else nil
	local animation = if kitMove and not riposte then kitMove.animation else nil
	if kitMove and animation then
		local elapsed = (now - rig.moveStart) * tickRate
		local duration = Moves.duration(kitMove, rig.charge)
		local tick = if rig.charging then elapsed else rig.charge + elapsed + 1
		if (rig.charging and elapsed < chargeLimit) or (not rig.charging and tick < duration) then
			return nil,
				0,
				play(
					kitMove,
					animation,
					rig.clearance > AIRBORNE_HEIGHT,
					tick,
					if rig.charging then tick else rig.charge,
					rig.charging,
					rig.moveSource
				)
		end
		move = nil
	end
	local chargePose = if kitMove then kitMove.chargePose else nil
	if move and rig.charging and (now - rig.moveStart) * tickRate < chargeLimit then
		return chargePose or move.pose, 1
	elseif move and not rig.charging then
		local tick = math.max((now - rig.moveStart) * tickRate + 1 - (rig.riposteLag or 0), 0)
		if tick <= move.startup + move.active + move.recovery then
			return move.pose, moveWeight(move, tick)
		end
	end

	local grab = parse(model:GetAttribute(DefenseConfig.GRAB_ATTRIBUTE))
	if grab == DefenseConfig.KIND_HOLD then
		return character.poses[Fighter.States.Hold], 1
	elseif grab == DefenseConfig.KIND_HELD then
		return character.poses[Fighter.States.Held], 1
	end
	if model:GetAttribute(CombatConfig.HELPLESS_ATTRIBUTE) == true then
		return character.poses[Fighter.States.Helpless], 1
	end
	return nil, 0
end

-- Cette méthode permet de donner les transformations voulues lorsqu'une image est rendue : l'animation du coup, mêlée à
-- celle de fond selon son poids.
local function playingTarget(playing: Playing, shown: { [string]: CFrame }): { [string]: CFrame }
	local animation = playing.animation
	local pose = MoveAnimation.sample(animation, playing.tick, playing.charge, playing.charging)
	local weight = if playing.charging then 1 else MoveAnimation.weight(animation, playing.tick, playing.duration)
	local target = {}
	for name, transform in BodyPose.solve(pose, animation.legs) do
		local under = shown[name]
		target[name] = if under then under:Lerp(transform, weight) else transform
	end
	return target
end

-- Cette méthode permet de donner la hauteur d'un combattant au-dessus du bloc sous lui, là où ce client le verra à la prochaine
-- image dessinée (`step` : secondes entre deux images), lorsqu'un coup aérien descend vers le sol ; infinie dans le vide.
local function clearanceOf(model: Model, stage: StageTypes.Stage, step: number): number
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		return math.huge
	end
	local halfWidth = CharacterRegistry.of(model).movement.bodyHalfWidth
	local height = StageGeometry.heightAbove(stage, root.Position.X, root.Position.Y - rootHeight, halfWidth)
	return MoveAnimation.clearanceAhead(height, root.AssemblyLinearVelocity.Y, step)
end

-- Cette méthode permet de mener les fondus d'un modèle lorsqu'une image est rendue : une animation de coup remplace la pose
-- provisoire et part de la dernière image affichée, ce qui la suit aussi. Sans animation ni fondu en cours, rien n'est lu.
local function applyPlaying(rig: Rig, playing: Playing?, dt: number)
	local fade = rig.fade
	if not playing and fade.source == nil and not fade.from then
		return
	end
	local shown = {}
	for name, joint in rig.joints do
		shown[name] = (joint :: any).Transform
	end
	if playing then
		rig.pose, rig.weight = nil, 0
		rig.aerial = playing.animation.legs == BodyPose.Legs.Air
		if next(fade.shown) == nil then
			-- Rien n'a été posé à l'image précédente : le corps quitte l'animation de fond
			fade.shown = shown
		end
	end
	local target = if playing then playingTarget(playing, shown) else shown
	local length = if playing
		then playing.animation.enter or MoveAnimation.ENTER_TICKS
		else MoveAnimation.INTERRUPT_TICKS
	local source = if playing then playing.source else nil
	local image = MoveAnimation.fade(fade, source, target, length, dt * MovementConfig.TICK_RATE)
	if rig.aerial then
		image = MoveAnimation.aboveGround(image, rig.clearance)
	end
	for name, transform in image do
		local joint = rig.joints[name] :: any
		if joint then
			joint.Transform = transform
		end
	end
	if not playing and not fade.from then
		fade.shown = {}
	end
end

-- Cette méthode permet de montrer l'accessoire du coup en cours lorsqu'une image est rendue ; sans coup, il est rangé.
local function showProp(model: Model, playing: Playing?)
	if playing then
		PropDisplay.show(model, playing.prop, playing.tick - playing.charge, playing.duration - playing.charge)
	else
		PropDisplay.show(model, nil, 0, 0)
	end
end

-- Cette méthode permet d'appliquer la pose provisoire d'un modèle lorsqu'une image est rendue, après l'Animator : chaque
-- articulation de la pose est tournée vers elle selon le poids, les autres gardent l'animation.
local function apply(rig: Rig, pose: Types.Pose?, weight: number, dt: number)
	local target = if pose then weight else 0
	if pose then
		rig.pose = compile(pose)
	end
	local maxDelta = dt / BLEND_TIME
	rig.weight = if rig.weight < target
		then math.min(rig.weight + maxDelta, target)
		else math.max(rig.weight - maxDelta, target)
	local playing = rig.pose
	if not playing or rig.weight <= 0 then
		rig.pose = if pose then rig.pose else nil
		return
	end
	for name, transform in playing do
		local joint = rig.joints[name] :: any
		if joint then
			joint.Transform = (joint.Transform :: CFrame):Lerp(transform, rig.weight)
		end
	end
end

-- Cette méthode permet de jouer les poses de combat lorsque le client démarre : à chaque image, juste après
-- l'Animator et avant la physique, pour tous les combattants en jeu qui ont un rig articulé. `stage` : le stage en cours.
function PoseController.start(stage: StageTypes.Stage)
	local player = Players.LocalPlayer
	-- Lue quand l'image est dessinée, après MovementController : entre deux images, la physique fait encore descendre la
	-- racine, parfois sous le sol quand plusieurs pas de simulation les séparent (appareil lent, fenêtre en arrière-plan)
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Character.Value, function(dt: number)
		for model, rig in rigs do
			rig.clearance = clearanceOf(model, stage, math.min(dt, MAX_RENDER_STEP))
		end
	end)
	RunService.PreSimulation:Connect(function(dt: number)
		local localState, localModel = MovementController.getState()
		local now = os.clock()
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			local rig = rigOf(model)
			if next(rig.joints) ~= nil then
				local character = CharacterRegistry.of(model)
				if model == localModel and localState then
					local pose, weight, playing = localPose(localState, character)
					-- Une animation part de la pose provisoire telle qu'affichée : sans temps écoulé, elle ne faiblit pas
					apply(rig, pose, weight, if playing then 0 else dt)
					applyPlaying(rig, playing, dt)
					showProp(model, playing)
				elseif model ~= player.Character then
					local pose, weight, playing = remotePose(model, rig, character, now)
					apply(rig, pose, weight, if playing then 0 else dt)
					applyPlaying(rig, playing, dt)
					showProp(model, playing)
				end
			end
		end
	end)
end

return PoseController
