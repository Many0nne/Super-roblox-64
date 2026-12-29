-- Rendu provisoire des coups : une pose par coup (rotations d'articulations en données, Characters.*.moves) et une
-- pose par état de combat (éjecté, étourdi), appliquées par-dessus l'animation en cours. Chaque client joue les
-- poses de tous les combattants : celles du joueur local d'après sa simulation, celles des autres d'après les
-- attributs que le serveur écrit sur leur modèle. Un coup qui a sa piste (`moves` du jeu d'animations) n'a pas de
-- pose : Client.AnimationController la joue, et l'Animator la réplique (issues #12 et #61).
-- Voir docs/combat.md, « Poses ».
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnimationPlayback = require(Shared.AnimationPlayback)
local Animations = require(Shared.Animations)
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local DefenseConfig = require(Shared.DefenseConfig)
local Fighter = require(Shared.Combat.Fighter)
local FootPlant = require(Shared.FootPlant)
local GameConfig = require(Shared.GameConfig)
local Ledge = require(Shared.Combat.Ledge)
local LedgeConfig = require(Shared.LedgeConfig)
local MovementConfig = require(Shared.MovementConfig)
local Moves = require(Shared.Combat.Moves)
local ShieldConfig = require(Shared.ShieldConfig)
local Types = require(Shared.Combat.Types)

local MovementController = require(script.Parent.MovementController)
local ShieldDisplay = require(script.Parent.ShieldDisplay)

local PoseController = {}

-- Durée (secondes) du fondu d'une pose : entrée, sortie, et lissage du poids pendant un coup
local BLEND_TIME = 0.06

-- Pose en cours d'un modèle : ses articulations (par nom), la pose jouée et son poids (0 : animation seule, 1 :
-- pose seule), et pour un combattant distant le coup et l'étourdissement annoncés par le serveur avec l'heure
-- locale de leur arrivée.
type Rig = {
	joints: { [string]: Instance },
	pose: { [string]: CFrame }?,
	weight: number,
	move: string?,
	-- Vrai tant que le coup annoncé est un smash en charge
	charging: boolean,
	moveStamp: unknown,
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

-- Cette méthode permet de retrouver les articulations d'un modèle lorsqu'il est posé pour la première fois : les
-- AnimationConstraint du rig R15 (ou des Motor6D sur un ancien rig), par nom.
local function rigOf(model: Model): Rig
	local rig = rigs[model]
	if rig then
		return rig
	end
	local joints = {}
	-- Cette méthode permet de retenir une pièce du modèle lorsque c'est une articulation.
	local function keep(descendant: Instance)
		if descendant:IsA("AnimationConstraint") or descendant:IsA("Motor6D") then
			joints[descendant.Name] = descendant
		end
	end
	for _, descendant in model:GetDescendants() do
		keep(descendant)
	end
	local created: Rig = {
		joints = joints,
		pose = nil,
		weight = 0,
		move = nil,
		charging = false,
		moveStamp = nil,
		moveStart = 0,
		stunTicks = 0,
		stunStamp = nil,
		stunStart = 0,
		ledgeStamp = nil,
		ledgeKind = nil,
		ledgeStart = 0,
	}
	-- Un modèle sans articulation (mannequin, ou rig pas encore arrivé chez le client) n'est pas retenu : il sera
	-- relu à l'image suivante
	if next(joints) ~= nil then
		rigs[model] = created
		-- Le modèle peut n'être arrivé qu'en partie chez le client : les articulations suivantes complètent la liste
		model.DescendantAdded:Connect(keep)
	end
	return created
end

-- Déroulé minimal d'une pose minutée : préparation, fenêtre active, récupération (ticks), et la pose
type Timed = {
	startup: number,
	active: number,
	recovery: number,
	pose: Types.Pose,
}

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

-- Cette méthode permet de savoir si un coup a sa piste lorsqu'on choisirait sa pose provisoire.
local function hasTrack(character: CharacterTypes.Character, slot: string?): boolean
	return AnimationPlayback.moveClip(Animations[character.animationSet], slot) ~= nil
end

-- Cette méthode permet de choisir la pose du joueur local et son poids lorsqu'une image est rendue, d'après l'état
-- de sa simulation : coup en cours, petit coup du maintien, sinon état de combat (il tient, il est tenu, esquive
-- aérienne, chute impuissante...).
local function localPose(state: Fighter.State, character: CharacterTypes.Character): (Types.Pose?, number)
	local move = if state.moveId then character.moves[state.moveId] else nil
	local pummel = pummelOf(character)
	if hasTrack(character, state.moveId) then
		return nil, 0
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

-- Cette méthode permet de choisir la pose d'un combattant distant et son poids lorsqu'une image est rendue,
-- d'après les annonces du serveur : étourdissement en cours, sinon bouclier (cassé ou levé), sinon rebord
-- (accroché, ou la façon de le quitter), sinon coup en cours (petit coup du maintien et esquive aérienne compris),
-- sinon prise (il tient, il est tenu), sinon chute impuissante, minutés sur l'horloge locale.
local function remotePose(
	model: Model,
	rig: Rig,
	character: CharacterTypes.Character,
	now: number
): (Types.Pose?, number)
	local tickRate = MovementConfig.TICK_RATE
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

	local onLedge = ledgePose(model, rig, character, now)
	if onLedge then
		return onLedge, 1
	end

	local moveStamp = model:GetAttribute(CombatConfig.MOVE_ATTRIBUTE)
	if moveStamp ~= rig.moveStamp then
		rig.moveStamp = moveStamp
		local announced = parse(moveStamp)
		local slot, suffix = string.match(announced or "", "^([^:]+):?(.*)$")
		rig.move = slot
		rig.charging = suffix == CombatConfig.MOVE_CHARGE_SUFFIX
		rig.moveStart = now
	end
	local move = if hasTrack(character, rig.move) then nil else announcedMove(character, rig.move)
	-- Smash en charge : sa pose tient jusqu'à l'annonce du départ du coup (au plus la charge pleine, marge comprise)
	local chargeLimit = CombatConfig.SMASH_CHARGE_MAX_TICKS + CombatConfig.CHARGE_TOLERANCE_TICKS
	local chargePose = if move and rig.move then (character.moves[rig.move] or {} :: any).chargePose else nil
	if move and rig.charging and (now - rig.moveStart) * tickRate < chargeLimit then
		return chargePose or move.pose, 1
	elseif move and not rig.charging then
		local tick = (now - rig.moveStart) * tickRate + 1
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

-- Cette méthode permet d'appliquer la pose d'un modèle lorsqu'une image est rendue, après l'Animator : chaque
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

-- Cette méthode permet de relever le corps d'un modèle 3D lorsque la piste ou la pose affichée, réglée sur un autre
-- squelette, enfonce ses pieds dans le sol. En l'air aussi : les pieds restent au bas de la boîte touchée, et la
-- réception ne les enfonce pas. Accroché au rebord (`pose`), ce sont les mains qui comptent : rien n'est relevé.
local function plantFeet(rig: Rig, character: CharacterTypes.Character, pose: Types.Pose?)
	local model = character.model
	local root = rig.joints.Root :: any
	if not model or not root or (pose and pose == character.poses[Fighter.States.LedgeHang]) then
		return
	end
	local lift = FootPlant.lift(model.rig, function(name)
		local joint = rig.joints[name] :: any
		return if joint then joint.Transform else nil
	end)
	if lift > 0 then
		root.Transform = CFrame.new(0, lift, 0) * root.Transform
	end
end

-- Cette méthode permet de jouer les poses de combat lorsque le client démarre : à chaque image, juste après
-- l'Animator et avant la physique, pour tous les combattants en jeu qui ont un rig articulé.
function PoseController.start()
	local player = Players.LocalPlayer
	RunService.PreSimulation:Connect(function(dt: number)
		local localState, localModel = MovementController.getState()
		local now = os.clock()
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			local rig = rigOf(model)
			if next(rig.joints) ~= nil then
				local character = CharacterRegistry.of(model)
				local pose: Types.Pose?, weight = nil, 0
				if model == localModel and localState then
					pose, weight = localPose(localState, character)
					apply(rig, pose, weight, dt)
				elseif model ~= player.Character then
					pose, weight = remotePose(model, rig, character, now)
					apply(rig, pose, weight, dt)
				end
				plantFeet(rig, character, pose)
			end
		end
	end)
end

return PoseController
