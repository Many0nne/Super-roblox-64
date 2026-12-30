-- Lecture des pistes de déplacement d'un combattant sur son Animator : quelle piste, à quelle vitesse, d'après l'état qu'il montre
-- (Shared.AnimationPlayback décide, ce module applique). Sert au joueur local (Client.AnimationController) et, sur le
-- serveur, au mannequin de test (Server.Debug.TestDummy). Voir docs/animations.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimationConfig = require(ReplicatedStorage.Shared.AnimationConfig)
local AnimationPlayback = require(ReplicatedStorage.Shared.AnimationPlayback)
local AnimationTypes = require(ReplicatedStorage.Shared.Animations.Types)

local TrackPlayer = {}

local PRIORITY = Enum.AnimationPriority[AnimationConfig.TRACK_PRIORITY]

-- Personnage en cours d'animation : ses pistes chargées (par nom de piste du jeu d'animations), la piste en cours,
-- l'état du mouvement à l'image précédente, l'état d'où il venait et l'heure (os.clock) d'entrée dans l'état en cours
-- (pistes d'entrée), s'il y est entré dos à son regard (variante arrière) ou après un départ relâché tôt (variante
-- courte), la vitesse de lecture, et si la piste est figée sur sa dernière pose.
export type Session = {
	model: Model,
	root: BasePart,
	set: AnimationTypes.AnimationSet,
	tracks: { [string]: AnimationTrack },
	playing: string?,
	state: string?,
	from: string?,
	since: number,
	backward: boolean,
	brief: boolean,
	rate: number,
	held: boolean,
}

-- Déplacement en cours, relevé à son premier tick : commencé dos au regard, départ relâché tôt, et son âge (secondes) quand un
-- coup l'a recouvert
export type Movement = { backward: boolean, brief: boolean, age: number }

-- Cette méthode permet de charger les pistes d'un personnage lorsqu'il vient d'apparaître ; retourne nil tant que
-- son Animator n'est pas arrivé chez le client.
function TrackPlayer.begin(model: Model, set: AnimationTypes.AnimationSet): Session?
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
		backward = false,
		brief = false,
		rate = 1,
		held = false,
	}
end

-- Cette méthode permet de borner la position de départ d'une piste non bouclée lorsqu'elle n'est pas lue du début :
-- jamais au-delà de sa dernière pose.
local function startPosition(track: AnimationTrack, offset: number): number
	return math.min(offset, math.max(track.Length - AnimationConfig.HOLD_MARGIN, 0))
end

-- Cette méthode permet de passer d'une piste à une autre lorsque l'état du mouvement l'exige : fondu croisé, reprise du
-- cycle en cours quand les deux pistes sont en phase (marche et course), ou d'une piste non bouclée là où elle en serait.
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
	track.TimePosition = if step.offset > 0 and not track.Looped
		then startPosition(track, step.offset)
		else phase * track.Length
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
	track.TimePosition = if step.offset > 0 then startPosition(track, step.offset) else 0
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

-- Cette méthode permet de mettre à jour l'animation du personnage lorsqu'une image est rendue : changement ou
-- relance de piste si l'état (`stateName`) le demande, sinon ajustement de la vitesse de lecture sur la vitesse au sol.
function TrackPlayer.update(session: Session, stateName: string, movement: Movement)
	-- Vitesse de la simulation, posée sur la racine par MovementController juste avant dans la même image
	local velocityX = session.root.AssemblyLinearVelocity.X
	local entered = stateName ~= session.state
	if entered then
		session.from = session.state
		session.since = os.clock()
		session.backward = movement.backward
		session.brief = movement.brief
	end
	session.state = stateName
	local elapsed = os.clock() - session.since
	local current = if session.playing then session.tracks[session.playing] else nil
	local step = AnimationPlayback.next(
		session.set,
		session.playing,
		stateName,
		math.abs(velocityX),
		entered,
		session.from,
		elapsed,
		session.backward,
		if entered then movement.age else nil,
		if current then current.TimePosition else nil,
		session.brief
	)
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

return TrackPlayer
