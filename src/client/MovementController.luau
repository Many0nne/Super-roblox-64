-- Contrôleur de déplacement du joueur local : fait tourner la simulation (Shared.Movement) à pas fixe avec les
-- entrées du joueur, puis pose le personnage sur la position calculée. Les autres joueurs le voient par la
-- réplication : le client est propriétaire réseau de son personnage. Voir docs/movement.md.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Characters = require(Shared.Characters)
local CharacterTypes = require(Shared.Characters.Types)
local FixedTimestep = require(Shared.FixedTimestep)
local GameConfig = require(Shared.GameConfig)
local Movement = require(Shared.Movement)
local MovementConfig = require(Shared.MovementConfig)
local StageTypes = require(Shared.Stages.Types)

local InputReader = require(script.Parent.InputReader)

local MovementController = {}

local RENDER_STEP_NAME = "FighterMovement"

-- Outils de debug : stats qui remplacent celles du personnage (préréglage à comparer), et fonctions appelées à
-- chaque tick simulé avec l'état d'avant et l'état d'après (sonde)
local statsOverride: CharacterTypes.MovementStats? = nil
local tickListeners: { (Movement.State, Movement.State) -> () } = {}

-- Personnage en cours de simulation : son modèle, ses pièces, les deux derniers états de la simulation (la
-- position affichée est interpolée entre eux) et l'avancement du demi-tour affiché (0 : vers +X, 1 : vers -X).
type Session = {
	model: Model,
	root: BasePart,
	rootHeight: number,
	previous: Movement.State,
	current: Movement.State,
	accumulator: number,
	turn: number,
}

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
	local stats = statsOverride or Characters[GameConfig.DEFAULT_CHARACTER].movement
	local state = Movement.newState(spawn.X, spawn.Y, spawn.Z, stats, stage)
	return {
		model = model,
		root = root,
		rootHeight = rootHeight,
		previous = state,
		current = state,
		accumulator = 0,
		turn = if state.facing > 0 then 0 else 1,
	}
end

-- Cette méthode permet de poser le personnage sur la position de la simulation lorsqu'une image est rendue :
-- position interpolée entre les deux derniers ticks, dans le plan de combat, tourné vers son sens de regard.
local function render(session: Session, alpha: number, dt: number)
	local current = session.current
	local x, y = Movement.interpolate(session.previous, current, alpha)
	local position = Vector3.new(x, y + session.rootHeight, GameConfig.PLANE_Z)

	-- Demi-tour affiché : le personnage pivote en passant face à la caméra (+Z), en TURN_TIME secondes
	local target = if current.facing > 0 then 0 else 1
	local maxDelta = if MovementConfig.TURN_TIME > 0 then dt / MovementConfig.TURN_TIME else 1
	session.turn = if session.turn < target
		then math.min(session.turn + maxDelta, target)
		else math.max(session.turn - maxDelta, target)
	local angle = session.turn * math.pi
	local look = Vector3.new(math.cos(angle), 0, math.sin(angle))

	local root = session.root
	root.CFrame = CFrame.lookAt(position, position + look)
	-- La vitesse de la simulation est donnée au moteur physique : c'est elle que la réplication transmet, les
	-- autres clients extrapolent le mouvement avec. Le moteur n'a pas d'autre effet : la position est reposée à
	-- chaque image.
	root.AssemblyLinearVelocity = Vector3.new(current.vx, current.vy, 0)
	root.AssemblyAngularVelocity = Vector3.zero

	local model = session.model
	if model:GetAttribute(MovementConfig.STATE_ATTRIBUTE) ~= current.name then
		model:SetAttribute(MovementConfig.STATE_ATTRIBUTE, current.name)
	end
	if model:GetAttribute(MovementConfig.FACING_ATTRIBUTE) ~= current.facing then
		model:SetAttribute(MovementConfig.FACING_ATTRIBUTE, current.facing)
	end
end

-- Cette méthode permet de remplacer à chaud les stats de mouvement du personnage local lorsqu'un outil de debug
-- compare des réglages ; nil rend les stats du personnage. L'état en cours est gardé.
function MovementController.setStatsOverride(stats: CharacterTypes.MovementStats?)
	statsOverride = stats
end

-- Cette méthode permet de suivre la simulation tick par tick lorsqu'un outil de debug la mesure : `listener` reçoit
-- l'état d'avant et l'état d'après chaque tick simulé.
function MovementController.onTick(listener: (Movement.State, Movement.State) -> ())
	table.insert(tickListeners, listener)
end

-- Cette méthode permet de prendre le contrôle du personnage du joueur lorsque le client a reçu le stage : à
-- chaque image, avant la caméra, elle simule les ticks dus et place le personnage.
function MovementController.start(stage: StageTypes.Stage)
	local player = Players.LocalPlayer
	local stats = Characters[GameConfig.DEFAULT_CHARACTER].movement
	local session: Session? = nil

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
		local activeStats = statsOverride or stats
		for _ = 1, ticks do
			active.previous = active.current
			active.current = Movement.step(active.current, InputReader.read(), activeStats, stage)
			for _, listener in tickListeners do
				listener(active.previous, active.current)
			end
		end
		render(active, FixedTimestep.alpha(accumulator, MovementConfig.TICK_DURATION), dt)
	end)
end

return MovementController
