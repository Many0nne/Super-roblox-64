-- Contrôleur du combattant du joueur local : fait tourner sa simulation (Shared.Combat.Fighter, qui enveloppe
-- Shared.Movement) à pas fixe avec les entrées du joueur, puis pose le personnage sur la position calculée. Les
-- autres joueurs le voient par la réplication : le client est propriétaire réseau de son personnage.
-- Voir docs/movement.md et docs/combat.md.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local Fighter = require(Shared.Combat.Fighter)
local FixedTimestep = require(Shared.FixedTimestep)
local GameConfig = require(Shared.GameConfig)
local Movement = require(Shared.Movement)
local MovementConfig = require(Shared.MovementConfig)
local RebirthConfig = require(Shared.RebirthConfig)
local StageTypes = require(Shared.Stages.Types)

local InputReader = require(script.Parent.InputReader)

local MovementController = {}

local RENDER_STEP_NAME = "FighterMovement"

-- Fonction appelée à chaque tick simulé avec l'état d'avant, l'état d'après et le modèle du personnage ; l'état
-- qu'elle retourne, s'il y en a un, remplace l'état d'après (coup reçu, coup porté).
export type TickHook = (Fighter.State, Fighter.State, Model) -> Fighter.State?

-- Outils de debug : stats du personnage remplacées (préréglage à comparer), sa copie qui les porte, et fonctions
-- appelées à chaque tick simulé avec l'état du déplacement d'avant et d'après (sonde)
local statsOverride: ((CharacterTypes.MovementStats) -> CharacterTypes.MovementStats)? = nil
local overridden: { source: CharacterTypes.Character, copy: CharacterTypes.Character }? = nil
local tickListeners: { (Movement.State, Movement.State) -> () } = {}
local tickHooks: { TickHook } = {}
-- Rebords tenus par les autres combattants (Ledge.key -> vrai), donnés par le combat : on ne s'y accroche pas
local ledgeBlocker: ((Model) -> { [string]: boolean })? = nil

-- Personnage en cours de simulation : son modèle, ses pièces, les deux derniers états de la simulation (la
-- position affichée est interpolée entre eux), l'avancement du demi-tour affiché (0 : vers +X, 1 : vers -X), si le serveur
-- sait que ce client le pilote, et s'il lui a dit de quitter son socle de réapparition.
type Session = {
	model: Model,
	root: BasePart,
	rootHeight: number,
	previous: Fighter.State,
	current: Fighter.State,
	accumulator: number,
	turn: number,
	announced: boolean,
	evicted: boolean,
}

local session: Session? = nil
-- Annonces au serveur (GameConfig.DRIVEN_REMOTE), nil tant qu'il n'est pas arrivé
local drivenRemote: RemoteEvent? = nil

-- Cette méthode permet de lire le pourcentage d'un combattant dans l'état publié de la partie lorsqu'on estime la
-- force d'un coup avant la réponse du serveur, ou qu'il casse son bouclier ; 0 s'il est inconnu.
function MovementController.percentOf(model: Model): number
	local id = model:GetAttribute(CombatConfig.COMBATANT_ATTRIBUTE)
	local match = ReplicatedStorage:FindFirstChild(CombatConfig.MATCH_FOLDER)
	local entry = if match and typeof(id) == "string" then match:FindFirstChild(id) else nil
	local percent = if entry then entry:GetAttribute(CombatConfig.PERCENT_ATTRIBUTE) else nil
	return if typeof(percent) == "number" then percent else 0
end

-- Cette méthode permet de donner le personnage simulé lorsqu'un tick ou une session en a besoin : celui que le serveur
-- a donné au modèle, ou sa copie aux stats remplacées par un outil de debug.
local function activeCharacter(model: Model): CharacterTypes.Character
	local character = CharacterRegistry.of(model)
	local override = statsOverride
	if not override then
		return character
	end
	local cached = overridden
	if not cached or cached.source ~= character then
		local copy = table.clone(character)
		copy.movement = override(character.movement)
		cached = { source = character, copy = copy }
		overridden = cached
	end
	return (cached :: any).copy
end

-- Cette méthode permet de démarrer la simulation d'un personnage lorsque le serveur vient de le faire apparaître
-- (tag Fighter et point d'apparition posés) ; retourne nil tant qu'il n'est pas prêt.
local function beginSession(model: Model, stage: StageTypes.Stage): Session?
	-- Tout vient des attributs écrits par le serveur, pas du Humanoid : il arrive quelques images après le tag, et
	-- l'attendre laisserait le personnage sans contrôle pendant ce temps
	local spawn = model:GetAttribute(MovementConfig.SPAWN_ATTRIBUTE)
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	local root = model:FindFirstChild("HumanoidRootPart")
	if typeof(spawn) ~= "Vector3" or typeof(rootHeight) ~= "number" or not root or not root:IsA("BasePart") then
		return nil
	end
	-- Revenu après une vie perdue, il commence sur son socle, en haut des limites
	local character, tuning = activeCharacter(model), CombatTuning.current()
	local state = if model:GetAttribute(RebirthConfig.ATTRIBUTE) ~= nil
		then Fighter.newRebirth(spawn.X, spawn.Z, character, stage, tuning)
		else Fighter.newState(spawn.X, spawn.Y, spawn.Z, character, stage, tuning)
	return {
		model = model,
		root = root,
		rootHeight = rootHeight,
		previous = state,
		current = state,
		accumulator = 0,
		turn = if state.body.facing > 0 then 0 else 1,
		announced = false,
		evicted = false,
	}
end

-- Cette méthode permet d'annoncer au serveur que ce client pilote son personnage lorsqu'il vient de le poser : le serveur le
-- tenait à son point d'apparition, il lui en donne alors la propriété réseau et contrôle ses sorties des limites.
local function announceDriven(active: Session)
	if not active.announced and drivenRemote then
		active.announced = true
		drivenRemote:FireServer(active.model)
	end
end

-- Cette méthode permet de poser le personnage sur la position de la simulation lorsqu'une image est rendue :
-- position interpolée entre les deux derniers ticks, dans le plan de combat, tourné vers son sens de regard.
local function render(active: Session, alpha: number, dt: number)
	local current = active.current
	local body = current.body
	local x, y = Movement.interpolate(active.previous.body, body, alpha)
	local position = Vector3.new(x, y + active.rootHeight, GameConfig.PLANE_Z)

	-- Demi-tour affiché : le personnage pivote en passant face à la caméra (+Z), en TURN_TIME secondes, un peu avant que le
	-- regard de la simulation ne se retourne. Frappé, il est tourné d'un coup : la pause et le vol ne le montrent pas pivoter
	local target = if Movement.shownFacing(body, activeCharacter(active.model).movement) > 0 then 0 else 1
	local maxDelta = if MovementConfig.TURN_TIME > 0 then dt / MovementConfig.TURN_TIME else 1
	active.turn = if Fighter.isStruck(current)
		then target
		elseif active.turn < target then math.min(active.turn + maxDelta, target)
		else math.max(active.turn - maxDelta, target)
	local angle = active.turn * math.pi
	local look = Vector3.new(math.cos(angle), 0, math.sin(angle))

	local root = active.root
	root.CFrame = CFrame.lookAt(position, position + look)
	-- La vitesse de la simulation est donnée au moteur physique : c'est elle que la réplication transmet, les
	-- autres clients extrapolent le mouvement avec. Le moteur n'a pas d'autre effet : la position est reposée à
	-- chaque image. Pendant un arrêt sur image, le corps est immobile.
	local frozen = current.hitlag > 0
	local vx, vy = Movement.velocity(body)
	root.AssemblyLinearVelocity = if frozen then Vector3.zero else Vector3.new(vx, vy, 0)
	root.AssemblyAngularVelocity = Vector3.zero

	local model = active.model
	if model:GetAttribute(MovementConfig.STATE_ATTRIBUTE) ~= current.name then
		model:SetAttribute(MovementConfig.STATE_ATTRIBUTE, current.name)
	end
	if model:GetAttribute(MovementConfig.FACING_ATTRIBUTE) ~= body.facing then
		model:SetAttribute(MovementConfig.FACING_ATTRIBUTE, body.facing)
	end
end

-- Cette méthode permet de remplacer à chaud les stats de mouvement du personnage local lorsqu'un outil de debug
-- compare des réglages : `override` reçoit les stats du personnage joué et rend celles à simuler ; nil les rend telles
-- quelles. L'état en cours est gardé.
function MovementController.setStatsOverride(
	override: ((CharacterTypes.MovementStats) -> CharacterTypes.MovementStats)?
)
	statsOverride = override
	overridden = nil
end

-- Cette méthode permet de suivre la simulation du déplacement tick par tick lorsqu'un outil de debug la mesure :
-- `listener` reçoit l'état du déplacement d'avant et d'après chaque tick simulé.
function MovementController.onTick(listener: (Movement.State, Movement.State) -> ())
	table.insert(tickListeners, listener)
end

-- Cette méthode permet de brancher le combat sur la simulation lorsque le client démarre : `hook` reçoit l'état du
-- combattant avant et après chaque tick, et peut rendre un état qui remplace le second (coup reçu, coup porté).
function MovementController.onFighterTick(hook: TickHook)
	table.insert(tickHooks, hook)
end

-- Cette méthode permet de brancher la liste des rebords tenus par les autres lorsque le combat démarre : `blocker`
-- la donne à chaque tick (le combattant local ne s'y accroche pas).
function MovementController.setLedgeBlocker(blocker: (Model) -> { [string]: boolean })
	ledgeBlocker = blocker
end

-- Cette méthode permet de lire l'état du combattant local et son modèle lorsqu'un autre module l'affiche (poses,
-- zones de debug) ; nil tant qu'aucun personnage n'est simulé.
function MovementController.getState(): (Fighter.State?, Model?)
	local active = session
	if active then
		return active.current, active.model
	end
	return nil, nil
end

-- Cette méthode permet de prendre le contrôle du personnage du joueur lorsque le client a reçu le stage : à
-- chaque image, avant la caméra, elle simule les ticks dus et place le personnage.
function MovementController.start(stage: StageTypes.Stage)
	local player = Players.LocalPlayer

	InputReader.start()

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Input.Value + 1, function(dt: number)
		-- Seul le personnage en jeu (tag Fighter) est piloté : sorti des limites, il est laissé au serveur jusqu'à
		-- sa réapparition, et les appuis faits entre-temps sont oubliés
		local model = player.Character
		if not model or not CollectionService:HasTag(model, GameConfig.FIGHTER_TAG) then
			session = nil
			InputReader.clear()
			return
		end
		local active = session
		if not active or active.model ~= model then
			InputReader.clear()
			active = beginSession(model, stage)
			session = active
			if not active then
				return
			end
		end

		local ticks, accumulator = FixedTimestep.advance(
			active.accumulator,
			dt,
			MovementConfig.TICK_DURATION,
			MovementConfig.MAX_TICKS_PER_FRAME
		)
		active.accumulator = accumulator
		local character = activeCharacter(model)
		local tuning = if ticks > 0 then CombatTuning.current() else nil
		for _ = 1, ticks do
			local previous = active.current
			local input = InputReader.read() :: Fighter.Input
			if ledgeBlocker then
				input.blockedLedges = ledgeBlocker(model)
			end
			if previous.shield <= 1 then
				input.percent = MovementController.percentOf(model)
			end
			local evicted = active.evicted and previous.rebirthTick ~= nil
			local from = if evicted then Fighter.leaveRebirth(previous) else previous
			local current = Fighter.step(from, input, character, stage, tuning)
			if previous.rebirthTick and not current.rebirthTick and drivenRemote then
				-- Avant ce qu'annonce le combat : le spécial qui l'en fait partir vient après
				drivenRemote:FireServer(model, RebirthConfig.LEFT)
			end
			for _, hook in tickHooks do
				current = hook(previous, current, model) or current
			end
			active.previous = previous
			active.current = current
			for _, listener in tickListeners do
				listener(previous.body, current.body)
			end
		end
		render(active, FixedTimestep.alpha(accumulator, MovementConfig.TICK_DURATION), dt)
		announceDriven(active)
	end)

	-- Prêt à piloter : le serveur attend cette annonce pour faire entrer le joueur dans la partie
	task.spawn(function()
		local remote = ReplicatedStorage:WaitForChild(GameConfig.DRIVEN_REMOTE) :: RemoteEvent
		drivenRemote = remote
		-- Temps du socle écoulé pour le serveur, pas encore ici (appareil lent ou figé)
		remote.OnClientEvent:Connect(function(model: unknown, event: unknown)
			local active = session
			if active and event == RebirthConfig.LEFT and model == (active.model :: unknown) then
				active.evicted = true
			end
		end)
		remote:FireServer()
	end)
end

return MovementController
