-- Animations du personnage du joueur local : lit l'état du contrôleur de déplacement (attribut MoveState) et la
-- vitesse au sol, demande à Shared.AnimationPlayback quoi jouer, et l'applique à l'Animator du personnage. Un coup qui a
-- sa piste la joue calée sur les ticks de la simulation. Les
-- autres joueurs voient ces animations par la réplication de l'Animator. Voir docs/animations.md.
local CollectionService = game:GetService("CollectionService")
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnimationConfig = require(Shared.AnimationConfig)
local AnimationPlayback = require(Shared.AnimationPlayback)
local AnimationTypes = require(Shared.Animations.Types)
local Animations = require(Shared.Animations)
local CharacterRegistry = require(Shared.CharacterRegistry)
local Characters = require(Shared.Characters)
local Fighter = require(Shared.Combat.Fighter)
local GameConfig = require(Shared.GameConfig)
local MovementConfig = require(Shared.MovementConfig)

local MovementController = require(script.Parent.MovementController)

local AnimationController = {}

local RENDER_STEP_NAME = "FighterAnimation"
local PRIORITY = Enum.AnimationPriority[AnimationConfig.TRACK_PRIORITY]

-- Personnage en cours d'animation : ses pistes chargées (par nom de piste du jeu d'animations), la piste en cours,
-- l'état du mouvement à l'image précédente, l'état d'où il venait et l'heure (os.clock) d'entrée dans l'état en cours
-- (pistes d'entrée), la vitesse de lecture, si la piste est figée sur sa dernière pose, et l'état pendant lequel la
-- piste d'un coup joue (nil sinon).
type Session = {
	model: Model,
	root: BasePart,
	set: AnimationTypes.AnimationSet,
	tracks: { [string]: AnimationTrack },
	playing: string?,
	state: string?,
	from: string?,
	since: number,
	rate: number,
	held: boolean,
	moveState: string?,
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
	return {
		model = model,
		root = root,
		set = set,
		tracks = tracks,
		playing = nil,
		state = nil,
		from = nil,
		since = os.clock(),
		rate = 1,
		held = false,
		moveState = nil,
	}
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

-- Cette méthode permet de relancer du début la piste en cours lorsqu'un état qui l'exige recommence alors qu'elle
-- joue encore (nouveau saut enchaîné sur le précédent).
local function restartTrack(session: Session, step: AnimationPlayback.Step)
	local track = session.tracks[step.clip]
	if track.IsPlaying then
		track:AdjustSpeed(step.rate)
	else
		track:Play(0, 1, step.rate)
	end
	track.TimePosition = 0
	session.rate = step.rate
	session.held = false
end

-- Cette méthode permet de figer une piste non bouclée sur sa dernière pose lorsqu'elle arrive au bout alors que
-- l'état dure : sans cela elle s'arrêterait et le personnage reprendrait la pose neutre du rig.
local function holdLastPose(session: Session, track: AnimationTrack)
	if session.held or track.Looped or track.Length <= 0 then
		return
	end
	local holdAt = math.max(track.Length - AnimationConfig.HOLD_MARGIN, 0)
	if not track.IsPlaying then
		-- Une image longue a laissé la piste aller au bout et s'arrêter : elle est reposée sur sa dernière pose
		track:Play(0, 1, 0)
		track.TimePosition = holdAt
		session.held = true
	elseif track.TimePosition >= holdAt then
		track:AdjustSpeed(0)
		session.held = true
	end
end

-- Cette méthode permet de donner le tick d'un coup sans sa charge lorsqu'on cale sa piste ; 0 si `state` porte un autre
-- coup que `current` ou charge encore.
local function strikeTick(state: Fighter.State, current: Fighter.State): number
	if state.moveSeq ~= current.moveSeq or state.moveId ~= current.moveId or state.charging then
		return 0
	end
	return state.moveTick - state.charge
end

-- Cette méthode permet de jouer la piste du coup en cours lorsqu'il en a une : lue à vitesse 1, figée pendant l'arrêt
-- sur image, recalée sur la simulation si elle s'en écarte de plus d'un tick. Rend faux si le coup n'a pas de piste.
local function updateMove(session: Session, stateName: string, dt: number): boolean
	local previous, current, alpha = MovementController.getMotion(session.model)
	if not previous or not current then
		return false
	end
	local name, fade = AnimationPlayback.moveClip(session.set, current.moveId, current.charging)
	if not name then
		-- Coup fini, mais l'état ne change qu'au tick suivant : la dernière pose tient jusque-là
		local finishing = current.moveId == nil and session.moveState == stateName
		if not finishing then
			session.moveState = nil
		end
		return finishing
	end
	session.moveState = stateName
	local track = session.tracks[name]
	local frozen = current.hitlag > 0
	local rate = if frozen then 0 else 1
	local switched = name ~= session.playing
	if switched then
		local last = if session.playing then session.tracks[session.playing] else nil
		if last then
			last:Stop(fade)
		end
		track:Play(fade, 1, rate)
		session.playing = name
		session.held = false
	elseif rate ~= session.rate then
		track:AdjustSpeed(rate)
	end
	if not current.charging then
		-- Figé, le corps est affiché au tick de l'impact ; sinon l'Animator avance encore de `dt` avant l'affichage
		local tick = strikeTick(current, current)
		local expected = AnimationPlayback.moveTime(if frozen then tick else strikeTick(previous, current), tick, alpha)
			- (if frozen then 0 else dt)
		local drift = math.abs(track.TimePosition - expected)
		if switched or rate ~= session.rate or drift > AnimationConfig.MOVE_DRIFT then
			track.TimePosition = math.max(expected, 0)
		end
	end
	session.rate = rate
	return true
end

-- Cette méthode permet de mettre à jour l'animation du personnage lorsqu'une image est rendue : piste du coup en cours
-- s'il en a une, sinon changement ou relance de piste si l'état le demande, ou ajustement de la vitesse de lecture sur
-- la vitesse au sol.
local function update(session: Session, dt: number)
	local stateName = session.model:GetAttribute(MovementConfig.STATE_ATTRIBUTE)
	if typeof(stateName) ~= "string" then
		return
	end
	local entered = stateName ~= session.state
	if entered then
		session.from = session.state
		session.since = os.clock()
	end
	session.state = stateName
	if updateMove(session, stateName, dt) then
		return
	end
	-- Vitesse de la simulation, posée sur la racine par MovementController juste avant dans la même image
	local groundSpeed = math.abs(session.root.AssemblyLinearVelocity.X)
	local elapsed = os.clock() - session.since
	local step =
		AnimationPlayback.next(session.set, session.playing, stateName, groundSpeed, entered, session.from, elapsed)
	if not step then
		return
	end
	local track = session.tracks[step.clip]
	if step.switch then
		switchTrack(session, step)
	elseif step.restart then
		restartTrack(session, step)
	elseif not session.held and math.abs(step.rate - session.rate) > AnimationConfig.RATE_EPSILON then
		track:AdjustSpeed(step.rate)
		session.rate = step.rate
	end
	holdLastPose(session, track)
end

-- Cette méthode permet de télécharger d'avance les pistes de tous les personnages lorsque le client démarre : sans cela,
-- la première lecture d'une piste par un autre joueur se voit environ 0,25 s trop tard. Elle attend leur arrivée.
local function preloadClips()
	local animations = {}
	for _, character in Characters do
		for _, clip in Animations[character.animationSet].clips do
			local animation = Instance.new("Animation")
			animation.AnimationId = clip.id
			table.insert(animations, animation)
		end
	end
	ContentProvider:PreloadAsync(animations)
end

-- Cette méthode permet d'animer le personnage du joueur lorsque le client démarre : à chaque image, juste après le
-- contrôleur de déplacement, elle joue la piste de l'état en cours.
function AnimationController.start()
	local player = Players.LocalPlayer
	local session: Session? = nil
	task.spawn(preloadClips)

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Input.Value + 2, function(dt: number)
		-- Seul le personnage en jeu (tag Fighter) est animé ; sorti des limites, il garde sa dernière piste
		local model = player.Character
		if not model or not CollectionService:HasTag(model, GameConfig.FIGHTER_TAG) then
			session = nil
			return
		end
		local active = session
		if not active or active.model ~= model then
			active = beginSession(model, Animations[CharacterRegistry.of(model).animationSet])
			session = active
			if not active then
				return
			end
		end
		update(active, dt)
	end)
end

return AnimationController
