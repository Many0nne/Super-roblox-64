-- Effets visuels : poussière des déplacements, éclats des coups, traînée des combattants éjectés, perte de vie. Des
-- blocs éphémères tirés d'une réserve bornée (EffectsConfig.MAX_PARTS), placés à chaque image par des fonctions pures
-- (Shared.EffectMotion). Ce que fait le joueur local s'affiche tout de suite, d'après sa simulation, et s'annonce au
-- serveur ; ce que font les autres vient du serveur. Voir docs/effects.md.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local EffectEvents = require(Shared.EffectEvents)
local EffectMotion = require(Shared.EffectMotion)
local EffectsConfig = require(Shared.EffectsConfig)
local DownConfig = require(Shared.DownConfig)
local Fighter = require(Shared.Combat.Fighter)
local GameConfig = require(Shared.GameConfig)
local Hitboxes = require(Shared.Combat.Hitboxes)
local Knockback = require(Shared.Combat.Knockback)
local Ledge = require(Shared.Combat.Ledge)
local MovementConfig = require(Shared.MovementConfig)
local Quake = require(Shared.Quake)
local QuakeConfig = require(Shared.QuakeConfig)
local ShieldConfig = require(Shared.ShieldConfig)
local StageTypes = require(Shared.Stages.Types)

local CameraController = require(script.Parent.CameraController)
local CombatController = require(script.Parent.CombatController)
local MovementController = require(script.Parent.MovementController)
local ShieldDisplay = require(script.Parent.ShieldDisplay)

local EffectsController = {}

local RENDER_STEP_NAME = "Effects"
local FOLDER_NAME = "Effects"

-- Bloc affiché : sa pièce, son mouvement, l'heure locale (os.clock) de son départ, et pour un effet accroché à
-- l'écran le cadre visible à ce moment
type Live = { part: Part, particle: EffectMotion.Particle, at: number, view: StageTypes.Rect? }

-- Traînée d'un combattant : dernier point vu et distance parcourue depuis la dernière bouffée ; étourdissement
-- annoncé par le serveur (valeur brute, heure locale de réception, ticks) pour un combattant distant
type Trail = { x: number, y: number, travelled: number, stamp: unknown, at: number, ticks: number }

-- Blocs affichés, du plus ancien au plus récent, et pièces au repos
local live: { Live } = {}
local idle: { Part } = {}
local created = 0
local folder: Folder? = nil
-- Plan (z) des effets accrochés à l'écran : devant la face avant du stage
local screenZ = GameConfig.PLANE_Z
local trails: { [Model]: Trail } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de créer une pièce de la réserve lorsqu'il en manque : ancrée, sans collision ni ombre.
local function createPart(): Part
	local part = Instance.new("Part")
	part.Name = "Effect"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	created += 1
	return part
end

-- Cette méthode permet d'obtenir une pièce lorsqu'un bloc est lancé : une pièce au repos, une nouvelle tant que le
-- plafond n'est pas atteint, sinon celle du plus ancien bloc affiché.
local function acquire(): Part
	local part = table.remove(idle)
	if part then
		return part
	elseif created < EffectsConfig.MAX_PARTS then
		return createPart()
	end
	local oldest = table.remove(live, 1) :: Live
	return oldest.part
end

-- Cette méthode permet de donner le cadre visible à l'écran, dans le plan des effets qui y sont accrochés, lorsqu'une
-- perte de vie est placée ou dessinée.
local function visibleRect(): StageTypes.Rect
	local camera = Workspace.CurrentCamera
	local position = camera.CFrame.Position
	local halfHeight = (position.Z - screenZ) * math.tan(math.rad(camera.FieldOfView) / 2)
	local halfWidth = halfHeight * camera.ViewportSize.X / math.max(camera.ViewportSize.Y, 1)
	return {
		left = position.X - halfWidth,
		right = position.X + halfWidth,
		bottom = position.Y - halfHeight,
		top = position.Y + halfHeight,
	}
end

-- Cette méthode permet de jouer un effet (nom de EffectsConfig.RECIPES) lorsqu'un évènement le demande ; avec
-- `view` (cadre visible), il reste accroché à l'écran au lieu du décor.
local function play(name: string, at: EffectMotion.Placement, view: StageTypes.Rect?)
	local now = os.clock()
	for _, particle in EffectMotion.build(EffectsConfig.RECIPES[name], at, math.random) do
		local part = acquire()
		part.Color = particle.color
		part.Material = if particle.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		part.Parent = folder
		table.insert(live, { part = part, particle = particle, at = now, view = view })
	end
end

-- Cette méthode permet de placer les blocs affichés lorsqu'une image est rendue, et de ranger ceux dont la durée est
-- écoulée.
local function draw(now: number)
	local kept: { Live } = {}
	local parts: { BasePart } = {}
	local cframes: { CFrame } = {}
	local view: StageTypes.Rect? = nil
	for _, entry in live do
		local pose = EffectMotion.sample(entry.particle, now - entry.at)
		if pose then
			if entry.view then
				local current = view or visibleRect()
				view = current
				pose = EffectMotion.reframe(pose, entry.view, current)
			end
			local part = entry.part
			part.Size = Vector3.new(pose.length, pose.thickness, pose.thickness)
			table.insert(parts, part)
			table.insert(
				cframes,
				CFrame.new(pose.x, pose.y, pose.z)
					* CFrame.Angles(0, 0, pose.roll)
					* CFrame.Angles(pose.tilt, pose.tilt * 0.7, 0)
			)
			table.insert(kept, entry)
		else
			entry.part.Parent = nil
			table.insert(idle, entry.part)
		end
	end
	live = kept
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- Cette méthode permet de jouer un effet de déplacement lorsque la simulation locale le produit ou que le serveur
-- l'annonce pour un autre combattant.
local function playMotion(motion: EffectEvents.Motion)
	play(motion.kind, {
		x = motion.x,
		y = motion.y,
		z = GameConfig.PLANE_Z,
		direction = motion.direction,
		strength = motion.strength,
	})
end

-- Cette méthode permet de trouver les pieds d'un combattant là où ce client le voit ; nil sans racine.
local function feetOf(model: Model): (number?, number?)
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		return nil, nil
	end
	return root.Position.X, root.Position.Y - rootHeight
end

-- Cette méthode permet de jouer l'éclat d'un coup lorsqu'il touche un combattant : éclat ou cadre du bouclier, au
-- point (`dx`, `dy`) par rapport à ses pieds.
local function playStrike(model: Model, dx: number, dy: number, angle: number, strength: number, blocked: boolean)
	local x, y = feetOf(model)
	if x and y then
		play(if blocked then "Block" else "Strike", {
			x = x + dx,
			y = y + dy,
			z = GameConfig.PLANE_Z,
			angle = angle,
			strength = strength,
		})
	end
end

-- Cette méthode permet de lire le pourcentage d'un combattant dans l'état publié de la partie lorsqu'on estime la
-- force d'un coup avant la réponse du serveur ; 0 s'il est inconnu.
local function percentOf(model: Model): number
	local id = model:GetAttribute(CombatConfig.COMBATANT_ATTRIBUTE)
	local match = ReplicatedStorage:FindFirstChild(CombatConfig.MATCH_FOLDER)
	local entry = if match and typeof(id) == "string" then match:FindFirstChild(id) else nil
	local percent = if entry then entry:GetAttribute(CombatConfig.PERCENT_ATTRIBUTE) else nil
	return if typeof(percent) == "number" then percent else 0
end

-- Cette méthode permet d'afficher l'éclat d'un coup du joueur local au tick même où il touche, sans attendre le
-- serveur : force et sens sont calculés comme il le fera, d'après ce que ce client sait de la cible. Sauf l'usure (issue #104),
-- que le serveur seul connaît : l'éclat d'un coup répété est un peu plus fort ici que chez les autres.
local function predictStrike(
	stage: StageTypes.Stage,
	state: Fighter.State,
	character: CharacterTypes.Character,
	strike: Fighter.Strike
)
	local model = strike.id :: Model
	local move = Fighter.currentMove(state, character)
	local x, y = feetOf(model)
	if not move or not x or not y then
		return
	end
	local target = CharacterRegistry.of(model)
	local body = state.body
	local side = if x > body.x then 1 elseif x < body.x then -1 else body.facing
	local tick = state.moveTick - state.charge
	local shape = Hitboxes.place(move.hitboxes[strike.hitbox], body.x, body.y, body.facing, 0, tick)
	local dx, dy = EffectEvents.contact(shape, x, y, CombatController.seenHurtbox(model), side)
	local percent = Knockback.percentAfter(percentOf(model), strike.hit)
	local grounded = Ledge.isGrounded(stage, x, y, target.movement)
	local tuning = CombatTuning.current()
	local launch = Knockback.launch(strike.hit, percent, target.movement.weight, body.facing, side, tuning, grounded)
	local now = os.clock()
	local blocked = ShieldDisplay.remoteStatus(model, now) == ShieldConfig.KIND_UP
		or CombatController.seemsCountering(model, now)
	local angle, strength = EffectEvents.strikeAim(launch.vx, launch.vy, side, blocked)
	playStrike(model, dx, dy, angle, strength, blocked)
end

-- Cette méthode permet de jouer la perte d'une vie lorsque le serveur l'annonce : le combattant est sorti hors champ,
-- les blocs partent donc du bord de l'écran le plus proche, à la taille du cadre en cours.
local function playKnockOut(x: number, y: number, color: Color3)
	local view = visibleRect()
	-- Point de sortie ramené du plan de combat à celui de l'effet, au même endroit de l'écran
	local eye = Workspace.CurrentCamera.CFrame.Position
	local ratio = (eye.Z - screenZ) / (eye.Z - GameConfig.PLANE_Z)
	local px, py, angle = EffectEvents.knockOutPoint(view, eye.X + (x - eye.X) * ratio, eye.Y + (y - eye.Y) * ratio)
	play("KnockOut", {
		x = px,
		y = py,
		z = screenZ,
		angle = angle,
		strength = 1,
		scale = (view.top - view.bottom) / EffectsConfig.KNOCK_OUT_FRAME_HEIGHT,
		color = color,
	}, view)
end

-- Cette méthode permet de savoir si un combattant vole sur une éjection lorsqu'une image est rendue : d'après la
-- simulation pour le joueur local, d'après l'étourdissement annoncé par le serveur pour les autres.
local function isEjected(model: Model, trail: Trail, localState: Fighter.State?, now: number): boolean
	if localState then
		return localState.hitstun > 0 and localState.hitlag == 0
	end
	local value = model:GetAttribute(CombatConfig.STUN_ATTRIBUTE)
	if value ~= trail.stamp then
		trail.stamp = value
		trail.at = now
		trail.ticks = if typeof(value) == "string" then tonumber(string.match(value, "^%d+:(%d+)")) or 0 else 0
	end
	return (now - trail.at) * MovementConfig.TICK_RATE < trail.ticks
end

-- Cette méthode permet de semer la traînée des combattants éjectés vite lorsqu'une image est rendue : une bouffée
-- tous les TRAIL_SPACING studs, sur le trajet parcouru depuis l'image d'avant.
local function drawTrails(now: number, dt: number)
	local localState, localModel = MovementController.getState()
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		local root = model:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			continue
		end
		local x, y = root.Position.X, root.Position.Y
		local trail = trails[model]
		if not trail then
			trail = {
				x = x,
				y = y,
				travelled = 0,
				stamp = model:GetAttribute(CombatConfig.STUN_ATTRIBUTE),
				at = now,
				ticks = 0,
			}
			trails[model] = trail
		end
		local dx, dy = x - trail.x, y - trail.y
		local distance = math.sqrt(dx * dx + dy * dy)
		local ejected = isEjected(model, trail, if model == localModel then localState else nil, now)
		local strength = if ejected and dt > 0 then EffectEvents.trailStrength(distance / dt) else nil
		if strength then
			local spacing = EffectsConfig.TRAIL_SPACING
			local reach = spacing - trail.travelled
			local puffs = 0
			while reach <= distance and puffs < EffectsConfig.TRAIL_MAX_PER_FRAME do
				play("Trail", {
					x = trail.x + dx * reach / distance,
					y = trail.y + dy * reach / distance,
					z = GameConfig.PLANE_Z,
					angle = math.atan2(dy, dx),
					strength = strength,
				})
				reach += spacing
				puffs += 1
			end
			trail.travelled = (trail.travelled + distance) % spacing
		else
			trail.travelled = 0
		end
		trail.x, trail.y = x, y
	end
end

-- Cette méthode permet de brancher les effets lorsque le client démarre : effets du joueur local sur sa simulation,
-- effets des autres sur les annonces du serveur, dessin à chaque image après le déplacement et la caméra.
function EffectsController.start(stage: StageTypes.Stage)
	screenZ = GameConfig.PLANE_Z + stage.visual.front + EffectsConfig.KNOCK_OUT_FRONT
	local container = Instance.new("Folder")
	container.Name = FOLDER_NAME
	container.Parent = Workspace
	folder = container

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		local now = os.clock()
		drawTrails(now, dt)
		draw(now)
	end)
	CombatController.onStrike(function(state, character, strike)
		predictStrike(stage, state, character, strike)
	end)

	local remote = ReplicatedStorage:WaitForChild(EffectsConfig.REMOTE) :: RemoteEvent
	local motionRemote = ReplicatedStorage:WaitForChild(EffectsConfig.MOTION_REMOTE) :: UnreliableRemoteEvent
	MovementController.onFighterTick(function(previous: Fighter.State, current: Fighter.State, model: Model)
		for _, motion in EffectEvents.motion(previous, current, CharacterRegistry.of(model).movement) do
			playMotion(motion)
			motionRemote:FireServer(motion.kind, motion.x, motion.y, motion.direction, motion.strength)
		end
		-- Ses propres tremblements, sans attendre le serveur, qui les annonce aux autres
		if Fighter.downEvent(previous, current) == DownConfig.Kinds.Crash then
			CameraController.quake(QuakeConfig.Forces.Crash)
		elseif current.shieldBreak > 0 and previous.shieldBreak == 0 then
			CameraController.quake(QuakeConfig.Forces.ShieldBreak)
		end
		return nil
	end)
	motionRemote.OnClientEvent:Connect(function(kind, x, y, direction, strength)
		playMotion({ kind = kind, x = x, y = y, direction = direction, strength = strength })
	end)
	remote.OnClientEvent:Connect(function(action, first, second, third, fourth, fifth, sixth)
		if action == EffectsConfig.ACTION_STRIKE and typeof(first) == "Instance" and first:IsA("Model") then
			playStrike(first, second, third, fourth, fifth, sixth)
		elseif action == EffectsConfig.ACTION_KNOCK_OUT then
			playKnockOut(first, second, third)
			CameraController.quake(Quake.ofExit(stage, first, second))
		elseif action == EffectsConfig.ACTION_QUAKE then
			CameraController.quake(first)
		elseif action == EffectsConfig.ACTION_CLASH then
			play("Clash", { x = first, y = second, z = GameConfig.PLANE_Z, scale = EffectEvents.clashScale(third) })
		end
	end)
end

return EffectsController
