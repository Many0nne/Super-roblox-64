-- Affiche les personnages dessinés (Shared.Drawings) à la place de leur rig, pour tous les combattants : le joueur local d'après
-- sa simulation, les autres d'après ce qui est déjà répliqué (Shared.Drawn.Remote). À chaque tick un dessin est choisi
-- (Shared.Drawn.Choice), à chaque image ses pièces sont posées aux pieds du combattant, sans rien interpoler. Tant que les
-- maillages chargent, le rig en blocs reste visible. Voir docs/characters.md, « Du modèle au jeu ».
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Animations = require(Shared.Animations)
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local Choice = require(Shared.Drawn.Choice)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local DefenseConfig = require(Shared.DefenseConfig)
local DrawingTypes = require(Shared.Drawings.Types)
local Drawings = require(Shared.Drawings)
local DownConfig = require(Shared.DownConfig)
local DrawnConfig = require(Shared.DrawnConfig)
local Fighter = require(Shared.Combat.Fighter)
local FixedTimestep = require(Shared.FixedTimestep)
local GameConfig = require(Shared.GameConfig)
local LedgeConfig = require(Shared.LedgeConfig)
local MovementConfig = require(Shared.MovementConfig)
local Moves = require(Shared.Combat.Moves)
local NeonColor = require(Shared.Drawn.NeonColor)
local Placement = require(Shared.Drawn.Placement)
local Remote = require(Shared.Drawn.Remote)
local ShieldConfig = require(Shared.ShieldConfig)
local StageGeometry = require(Shared.StageGeometry)
local StageTypes = require(Shared.Stages.Types)

local DrawnMeshes = require(script.Parent.DrawnMeshes)
local HookedPrey = require(script.Parent.HookedPrey)
local PoseController = require(script.Parent.PoseController)
local MovementController = require(script.Parent.MovementController)
local RebirthDisplay = require(script.Parent.RebirthDisplay)

local DrawnFighters = {}

local RENDER_STEP_NAME = "DrawnFighters"
local FOLDER_NAME = "DrawnFighters"
local PARKED = CFrame.new(0, DrawnConfig.PARK_HEIGHT, 0)

-- Exemplaire des pièces d'un personnage, son ombre et la couleur de joueur qu'il porte ; rendu à la réserve quand son
-- combattant quitte le jeu
type Copy = { id: string, parts: { BasePart }, shadow: Part, color: Color3? }

-- Combattant affiché : modèle répliqué, personnage, pièces du rig à cacher, dessin en cours et ce qu'il faut retenir
type Shown = {
	model: Model,
	character: CharacterTypes.Character,
	set: DrawingTypes.Set,
	copy: Copy,
	plane: number,
	rig: { any },
	watcher: RBXScriptConnection,
	memory: Choice.Memory,
	remote: Remote.State,
	drawing: Choice.Shown,
	-- Regard d'un autre joueur au début de sa projection arrière : son modèle se retourne un peu avant ou après son dessin
	thrown: number?,
	-- Pièces montrées en ce moment (rang -> place dans le repère du personnage)
	placed: { [number]: CFrame },
	key: string,
}

local shown: { [Model]: Shown } = {}
local spares: { Copy } = {}
-- Pistes de déplacement par jeu d'animations : ce que montre l'Animator d'un autre joueur
local movementTracks: { [string]: { [string]: Remote.Movement } } = {}
-- États du joueur local simulés depuis la dernière image
local localTicks: { Fighter.State } = {}

-- Cette méthode permet de créer l'ombre d'un personnage lorsqu'il en faut un exemplaire de plus : un disque plat, hors de la
-- physique.
local function createShadow(): Part
	local part = Instance.new("Part")
	part.Name = "Shadow"
	part.Shape = Enum.PartType.Cylinder
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = DrawnConfig.SHADOW_COLOR
	part.CFrame = PARKED
	return part
end

-- Cette méthode permet de fournir un exemplaire des pièces lorsqu'un combattant dessiné arrive : un rendu, sinon un nouveau.
local function takeCopy(id: string, bank: DrawnMeshes.Bank, folder: Folder): Copy
	for index, spare in spares do
		if spare.id == id then
			table.remove(spares, index)
			return spare
		end
	end
	local parts = {}
	for index, template in bank.body do
		local part = template.part:Clone()
		part.CFrame = PARKED
		part.Parent = folder
		parts[index] = part
	end
	local shadow = createShadow()
	shadow.Parent = folder
	return { id = id, parts = parts, shadow = shadow, color = nil }
end

-- Cette méthode permet de trouver un plan libre lorsqu'un combattant dessiné arrive : le joueur local devant, les autres
-- derrière, un chacun.
local function freePlane(isLocal: boolean): number
	if isLocal then
		return 0
	end
	local taken = {}
	for _, entry in shown do
		taken[entry.plane] = true
	end
	local plane = 1
	while taken[plane] do
		plane += 1
	end
	return plane
end

-- Cette méthode permet de noter une pièce du rig à cacher lorsqu'elle est là ou qu'elle arrive.
local function noteRig(rig: { any }, instance: Instance)
	if instance:IsA("BasePart") or instance:IsA("Decal") then
		table.insert(rig, instance)
	end
end

-- Cette méthode permet de commencer à dessiner un combattant lorsque ses dessins sont prêts.
local function begin(model: Model, character: CharacterTypes.Character, isLocal: boolean, folder: Folder): Shown?
	local id = character.drawings
	local bank = DrawnMeshes.get(id)
	if not id or not bank then
		return nil
	end
	local rig = {}
	for _, descendant in model:GetDescendants() do
		noteRig(rig, descendant)
	end
	local watcher = model.DescendantAdded:Connect(function(instance)
		noteRig(rig, instance)
	end)
	local entry: Shown = {
		model = model,
		character = character,
		set = Drawings[id],
		copy = takeCopy(id, bank, folder),
		plane = freePlane(isLocal),
		rig = rig,
		watcher = watcher,
		memory = Choice.newMemory(),
		remote = Remote.new(),
		drawing = { track = Fighter.States.Idle, frame = 1 },
		placed = {},
		key = "",
	}
	shown[model] = entry
	return entry
end

-- Cette méthode permet d'arrêter de dessiner un combattant lorsqu'il quitte le jeu ou change de personnage (`reveal` : son rig
-- se montre à nouveau) ; ses pièces retournent à la réserve.
local function finish(entry: Shown, reveal: boolean)
	entry.watcher:Disconnect()
	if reveal then
		for _, instance in entry.rig do
			instance.LocalTransparencyModifier = 0
		end
	end
	for index in entry.placed do
		entry.copy.parts[index].CFrame = PARKED
	end
	entry.copy.shadow.CFrame = PARKED
	table.insert(spares, entry.copy)
	shown[entry.model] = nil
end

-- Cette méthode permet de lire le déplacement que montre l'Animator d'un autre joueur lorsqu'un tick passe : la piste vers
-- laquelle il va (la plus lourde à terme), et sa position de lecture si elle ne boucle pas ; nil sans Animator ou sans piste connue.
local function movementOf(model: Model, character: CharacterTypes.Character): (Remote.Movement?, number?)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return nil, nil
	end
	local setId = character.animationSet
	local known = movementTracks[setId]
	if not known then
		known = Remote.movementTracks(Animations[setId])
		movementTracks[setId] = known
	end
	local best, weight, position = nil, 0, nil
	for _, track in animator:GetPlayingAnimationTracks() do
		local animation = track.Animation
		local found = if animation then known[animation.AnimationId] else nil
		if found and track.WeightTarget > weight then
			best, weight = found, track.WeightTarget
			position = if track.Looped then nil else track.TimePosition
		end
	end
	return best, position
end

-- Cette méthode permet de réunir ce qui est répliqué d'un autre combattant lorsqu'une image est rendue.
local function signalsOf(entry: Shown, height: number, rise: number): Remote.Signals
	local model = entry.model
	local movement, position = movementOf(model, entry.character)
	return {
		move = model:GetAttribute(CombatConfig.MOVE_ATTRIBUTE),
		stun = model:GetAttribute(CombatConfig.STUN_ATTRIBUTE),
		shield = model:GetAttribute(ShieldConfig.ATTRIBUTE),
		ledge = model:GetAttribute(LedgeConfig.ATTRIBUTE),
		grab = model:GetAttribute(DefenseConfig.GRAB_ATTRIBUTE),
		helpless = model:GetAttribute(CombatConfig.HELPLESS_ATTRIBUTE),
		freeze = model:GetAttribute(CombatConfig.FREEZE_ATTRIBUTE),
		rebound = model:GetAttribute(CombatConfig.REBOUND_ATTRIBUTE),
		landing = model:GetAttribute(CombatConfig.LANDING_ATTRIBUTE),
		down = model:GetAttribute(DownConfig.ATTRIBUTE),
		base = if movement then movement.state else nil,
		via = if movement then movement.via else nil,
		late = movement ~= nil and movement.late == true,
		position = position,
		backwards = movement ~= nil and movement.backwards,
		grounded = height <= DrawnConfig.GROUND_TOLERANCE and rise <= DrawnConfig.GROUND_MAX_RISE,
	}
end

-- Cette méthode permet de peindre un personnage à la couleur du joueur lorsqu'elle change : celle du rig qu'il remplace, ou du
-- torse du mannequin.
local function paint(entry: Shown, bank: DrawnMeshes.Bank)
	local torso = entry.model:FindFirstChild("UpperTorso") or entry.model:FindFirstChild("Torso")
	if not torso or not torso:IsA("BasePart") or torso.Color == entry.copy.color then
		return
	end
	entry.copy.color = torso.Color
	for index, template in bank.body do
		if template.piece.tint then
			entry.copy.parts[index].Color = NeonColor.of(torso.Color)
		end
	end
end

-- Cette méthode permet de changer les pièces montrées lorsque le dessin change : celles qui n'en sont plus sont garées.
local function place(entry: Shown, bank: DrawnMeshes.Bank, hooked: boolean)
	local drawing = entry.drawing
	local number = Choice.poseOf(entry.set, drawing)
	local key = string.format("%d:%d:%s", number, drawing.charge or -1, tostring(hooked))
	if key == entry.key then
		return
	end
	entry.key = key
	local pose = entry.set.poses[number]
	for index, template in bank.body do
		local piece = template.piece
		local at = Placement.piece(pose, piece)
		if at and Choice.isVisible(entry.set, piece.owner, drawing, hooked) then
			entry.placed[index] = at
			local size = template.part.Size
			local wanted = Vector3.new(size.X, size.Y, size.Z * Placement.stretch(pose, piece))
			if entry.copy.parts[index].Size ~= wanted then
				entry.copy.parts[index].Size = wanted
			end
		elseif entry.placed[index] then
			entry.placed[index] = nil
			entry.copy.parts[index].CFrame = PARKED
		end
	end
end

-- Cette méthode permet de donner le regard d'un autre joueur pendant sa projection arrière lorsqu'on place son dessin : il se retourne avec
-- lui, pas avec son modèle, dont la rotation arrive un peu avant ou après.
local function throwFacing(entry: Shown, facing: number): number
	local slot = Moves.Slots.ThrowBack
	if entry.drawing.track ~= slot then
		entry.thrown = nil
		return facing
	end
	local before = entry.thrown or facing
	entry.thrown = before
	return if entry.drawing.frame > entry.character.moves[slot].startup then -before else before
end

-- Cette méthode permet de placer un combattant dessiné qu'un corps articulé projette lorsqu'une image est rendue : son dessin suit la place et
-- l'inclinaison que le geste de son teneur donne à sa cible (Client.PoseController), à plat dans le plan. Nil hors d'une projection.
local function carriedFeet(model: Model, x: number, y: number, z: number, facing: number): CFrame?
	local forward, height, axisForward, axisUp, apart = PoseController.thrownBody(model)
	if not forward then
		return nil
	end
	-- Tourné vers son teneur, qui est à la distance du maintien devant lui
	local side = if forward > DrawnConfig.HOOK_BEYOND then -facing else facing
	local turn = math.atan2(-axisForward * facing, axisUp)
	local hips = CFrame.new(x + apart.X + facing * forward, y + apart.Y + height, z) * CFrame.Angles(0, 0, turn)
	return hips * CFrame.new(0, -DrawnConfig.HOOK_HIP_HEIGHT, 0) * CFrame.lookAt(Vector3.zero, Vector3.new(side, 0, 0))
end

-- Cette méthode permet de poser l'ombre d'un personnage lorsqu'une image est rendue : sur le bloc sous lui, `height` studs plus
-- bas que ses pieds.
local function placeShadow(shadow: Part, x: number, y: number, z: number, height: number)
	local scale, transparency = Placement.shadow(height)
	if not scale then
		shadow.CFrame = PARKED
		return
	end
	local thickness = DrawnConfig.SHADOW_THICKNESS
	shadow.Size = Vector3.new(thickness, DrawnConfig.SHADOW_DEPTH * scale, DrawnConfig.SHADOW_WIDTH * scale)
	-- L'axe d'un cylindre est X : couché, sa hauteur devient la profondeur du disque
	shadow.CFrame = CFrame.new(x, y - height + thickness / 2, z)
		* CFrame.fromMatrix(Vector3.zero, Vector3.yAxis, Vector3.zAxis, Vector3.xAxis)
	shadow.Transparency = transparency
end

-- Cette méthode permet de donner les pièces dessinées en ce moment pour un combattant lorsqu'on le montre ailleurs (Client.
-- BubbleDisplay) ; nil s'il se montre par son rig.
function DrawnFighters.partsOf(model: Model): { BasePart }?
	local entry = shown[model]
	if not entry then
		return nil
	end
	local parts = {}
	for index in entry.placed do
		table.insert(parts, entry.copy.parts[index])
	end
	return parts
end

-- Cette méthode permet de dessiner les personnages lorsque le client démarre : à chaque image, juste après le déplacement, pour
-- tous les combattants en jeu. `stage` : le stage en cours.
function DrawnFighters.start(stage: StageTypes.Stage)
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = Workspace
	local accumulator = 0
	local parts: { BasePart } = {}
	local cframes: { CFrame } = {}

	MovementController.onFighterTick(function(_, current: Fighter.State)
		table.insert(localTicks, current)
		return nil
	end)

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Input.Value + 3, function(dt: number)
		local localState, localModel = MovementController.getState()
		local ticks
		ticks, accumulator =
			FixedTimestep.advance(accumulator, dt, MovementConfig.TICK_DURATION, MovementConfig.MAX_TICKS_PER_FRAME)
		if localState and #localTicks > 0 then
			-- Le combat a pu remplacer le dernier état après nous (coup porté, coup reçu)
			localTicks[#localTicks] = localState
		end
		table.clear(parts)
		table.clear(cframes)
		local present = {}
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			local character = CharacterRegistry.of(model)
			local entry = shown[model]
			if entry and entry.character ~= character then
				finish(entry, true)
				entry = nil :: any
			end
			local bank = DrawnMeshes.get(character.drawings)
			local root = model:FindFirstChild("HumanoidRootPart")
			local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
			if not bank or not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
				continue
			end
			local isLocal = model == localModel and localState ~= nil
			entry = entry or begin(model, character, isLocal, folder) :: any
			present[model] = true

			local x, y = root.Position.X, root.Position.Y - rootHeight
			local reborn = RebirthDisplay.tickOf(model)
			local height = StageGeometry.heightAbove(stage, x, y, character.movement.bodyHalfWidth)
			local facing
			if isLocal and localState then
				-- Le regard de la simulation, pas la rotation du modèle : le demi-tour se fait en une image
				facing = localState.body.facing
				for _, state in localTicks do
					entry.drawing = Choice.next(entry.memory, Choice.viewOf(state), entry.set, character.movement)
				end
			else
				facing = if root.CFrame.LookVector.X < 0 then -1 else 1
				if ticks > 0 then
					local signals = signalsOf(entry, height, root.AssemblyLinearVelocity.Y)
					local tuning = CombatTuning.current()
					for _ = 1, ticks do
						-- Suivi même sur son socle : ce qu'il annonce en le quittant n'est pas manqué
						local view = Remote.step(entry.remote, signals, character, tuning)
						if reborn then
							view = Choice.onRebirth(view, reborn)
						end
						entry.drawing = Choice.next(entry.memory, view, entry.set, character.movement)
					end
				end
			end

			for _, instance in entry.rig do
				if instance.LocalTransparencyModifier ~= 1 then
					instance.LocalTransparencyModifier = 1
				end
			end
			if not isLocal then
				facing = throwFacing(entry, facing)
			end
			local hookAhead, hookUp = Choice.hookOf(entry.set, entry.drawing)
			local preySide = Choice.preySide(entry.drawing, character.moves) * facing
			HookedPrey.setHook(model, hookAhead * facing, hookUp, preySide)
			paint(entry, bank)
			-- Dessin d'une proie : il pend au point habituel ; emmenée ailleurs, elle le suit
			local hookForward, hookHeight = HookedPrey.hookOf(model)
			place(entry, bank, hookForward ~= nil)
			if hookForward then
				local beyond = HookedPrey.isBeyond(hookForward)
				local usual = DrawnConfig.HOOK_USUAL
				x += facing * (hookForward + (if beyond then usual[1] else -usual[1]))
				y += hookHeight - usual[2]
				facing = if beyond then -facing else facing
			end
			local z = GameConfig.PLANE_Z - entry.plane * DrawnConfig.DEPTH_STEP
			local position = Vector3.new(x, y - (entry.drawing.drop or 0), z)
			local side = if entry.drawing.mirrored then -facing else facing
			local feet = carriedFeet(model, x, y, z, facing)
				or CFrame.lookAt(position, position + Vector3.new(side, 0, 0))
			for index, at in entry.placed do
				table.insert(parts, entry.copy.parts[index])
				table.insert(cframes, feet * at)
			end
			-- Sur son socle, pas d'ombre sur le stage
			placeShadow(entry.copy.shadow, x, y, GameConfig.PLANE_Z, if reborn then math.huge else height)
		end
		table.clear(localTicks)
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		-- Combattants sortis du jeu (hors limites, éliminés, partis)
		for model, entry in shown do
			if not present[model] then
				finish(entry, false)
			end
		end
	end)
end

return DrawnFighters
