-- Animations du personnage du joueur local : lit l'état du contrôleur de déplacement (attribut MoveState) et la
-- vitesse au sol, demande à Shared.AnimationPlayback quoi jouer, et l'applique à l'Animator du personnage. Les
-- autres joueurs voient ces animations par la réplication de l'Animator. Voir docs/animations.md.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnimationPlayback = require(Shared.AnimationPlayback)
local AnimationTypes = require(Shared.Animations.Types)
local Animations = require(Shared.Animations)
local Characters = require(Shared.Characters)
local GameConfig = require(Shared.GameConfig)
local MovementConfig = require(Shared.MovementConfig)

local AnimationController = {}

local RENDER_STEP_NAME = "FighterAnimation"
-- Toutes les pistes au même niveau de priorité : un fondu entre deux pistes est alors un vrai mélange des poses
-- (les assets par défaut ne sont pas tous au même niveau)
local PRIORITY = Enum.AnimationPriority.Movement
AnimationController.PRIORITY = PRIORITY
-- Écart de vitesse de lecture en dessous duquel la piste n'est pas réajustée (chaque réglage est répliqué)
local RATE_EPSILON = 0.02
-- Marge (secondes) avant la fin d'une piste non bouclée : elle y est figée sur sa dernière pose
local HOLD_MARGIN = 0.05

-- Personnage en cours d'animation : ses pistes chargées (par nom de piste du jeu d'animations), la piste en cours,
-- sa vitesse de lecture, et si elle est figée sur sa dernière pose.
type Session = {
	model: Model,
	root: BasePart,
	set: AnimationTypes.AnimationSet,
	tracks: { [string]: AnimationTrack },
	playing: string?,
	rate: number,
	held: boolean,
}

-- Cette méthode permet de charger les pistes d'un personnage lorsqu'il vient d'apparaître ; retourne nil tant que
-- son Animator n'est pas arrivé chez le client.
local function beginSession(model: Model, set: AnimationTypes.AnimationSet): Session?
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not animator or not root or not root:IsA("BasePart") then
		return nil
	end
	-- Rien d'autre ne doit animer le personnage (script Animate de Roblox, piste d'une session précédente)
	for _, track in animator:GetPlayingAnimationTracks() do
		track:Stop(0)
	end
	local tracks = {}
	for name, clip in set.clips do
		local animation = Instance.new("Animation")
		animation.Name = name
		animation.AnimationId = clip.id
		local track = animator:LoadAnimation(animation)
		track.Priority = PRIORITY
		tracks[name] = track
	end
	return { model = model, root = root, set = set, tracks = tracks, playing = nil, rate = 1, held = false }
end

-- Cette méthode permet de passer d'une piste à une autre lorsque l'état du mouvement l'exige : fondu croisé, et
-- reprise du cycle en cours quand les deux pistes sont en phase (marche et course).
local function switchTrack(session: Session, step: AnimationPlayback.Step)
	local track = session.tracks[step.clip]
	local previous = if session.playing then session.tracks[session.playing] else nil
	local phase = 0
	if step.syncPhase and previous and previous.Length > 0 then
		phase = previous.TimePosition / previous.Length
	end
	if previous then
		previous:Stop(step.fade)
	end
	track:Play(step.fade, 1, step.rate)
	track.TimePosition = phase * track.Length
	session.playing = step.clip
	session.rate = step.rate
	session.held = false
end

-- Cette méthode permet de mettre à jour l'animation du personnage lorsqu'une image est rendue : changement de
-- piste si l'état le demande, sinon ajustement de la vitesse de lecture sur la vitesse au sol.
local function update(session: Session)
	local stateName = session.model:GetAttribute(MovementConfig.STATE_ATTRIBUTE)
	if typeof(stateName) ~= "string" then
		return
	end
	-- Vitesse de la simulation, posée sur la racine par MovementController juste avant dans la même image
	local groundSpeed = math.abs(session.root.AssemblyLinearVelocity.X)
	local step = AnimationPlayback.next(session.set, session.playing, stateName, groundSpeed)
	if not step then
		return
	end
	local track = session.tracks[step.clip]
	if step.switch then
		switchTrack(session, step)
	elseif not session.held and math.abs(step.rate - session.rate) > RATE_EPSILON then
		track:AdjustSpeed(step.rate)
		session.rate = step.rate
	end
	-- Une piste non bouclée qui arrive au bout s'arrêterait et rendrait la pose neutre du rig : elle est figée sur
	-- sa dernière pose tant que l'état dure
	if not session.held and not track.Looped and track.Length > 0 then
		if track.TimePosition >= track.Length - HOLD_MARGIN then
			track:AdjustSpeed(0)
			session.held = true
		end
	end
end

-- Cette méthode permet d'animer le personnage du joueur lorsque le client démarre : à chaque image, juste après le
-- contrôleur de déplacement, elle joue la piste de l'état en cours.
function AnimationController.start()
	local player = Players.LocalPlayer
	local set = Animations[Characters[GameConfig.DEFAULT_CHARACTER].animationSet]
	local session: Session? = nil

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Input.Value + 2, function()
		-- Seul le personnage en jeu (tag Fighter) est animé ; sorti des limites, il garde sa dernière piste
		local model = player.Character
		if not model or not CollectionService:HasTag(model, GameConfig.FIGHTER_TAG) then
			session = nil
			return
		end
		local active = session
		if not active or active.model ~= model then
			active = beginSession(model, set)
			session = active
			if not active then
				return
			end
		end
		update(active)
	end)
end

return AnimationController
