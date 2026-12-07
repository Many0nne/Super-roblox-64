-- Rendu provisoire des attaques spéciales (issue #29), dans le thème du Novice : les objets lancés (brique 2x4 à
-- tenons qui tourne en vol), la bulle bleue du contre (matière ForceField, comme la bulle d'apparition de Roblox) et
-- le ressort sous les pieds pendant le spécial haut. Ceux du joueur local suivent sa simulation ; ceux des autres
-- combattants, les annonces du serveur (attribut du coup en cours), minutées sur l'horloge locale ; leurs objets sont
-- rejoués ici en fonctions pures (Shared.Combat.Projectile). Voir docs/combat.md, « Attaques spéciales ».
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterTypes = require(Shared.Characters.Types)
local Characters = require(Shared.Characters)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local Fighter = require(Shared.Combat.Fighter)
local FixedTimestep = require(Shared.FixedTimestep)
local GameConfig = require(Shared.GameConfig)
local MovementConfig = require(Shared.MovementConfig)
local Moves = require(Shared.Combat.Moves)
local Projectile = require(Shared.Combat.Projectile)
local Special = require(Shared.Combat.Special)
local SpecialConfig = require(Shared.SpecialConfig)
local StageTypes = require(Shared.Stages.Types)
local Types = require(Shared.Combat.Types)

local CombatController = require(script.Parent.CombatController)
local MovementController = require(script.Parent.MovementController)

local SpecialDisplay = {}

local RENDER_STEP_NAME = "SpecialDisplay"
local FOLDER_NAME = "SpecialDisplay"
-- Tenons d'une brique : diamètre et hauteur (studs), un par stud de dessus
local STUD_DIAMETER = 0.6
local STUD_HEIGHT = 0.2

-- Ce qu'un autre combattant fait, d'après la dernière annonce lue : valeur brute, emplacement annoncé, heure locale
-- de réception ; objets lancés en attente de départ (heure locale) et en vol, dernier « objet touché » lu.
type Remote = {
	stamp: unknown,
	slot: string?,
	at: number,
	pending: { number },
	flying: { Projectile.State },
	hitStamp: unknown,
}

-- Pièces d'un combattant : bulle du contre (enveloppe ForceField et voile bleu à l'intérieur), spires du ressort
type Visual = { bubble: Part, glow: Part, coils: { Part } }

local remotes: { [Model]: Remote } = setmetatable({}, { __mode = "k" }) :: any
local visuals: { [Model]: Visual } = {}
-- Briques dessinées, réutilisées d'une image à l'autre
local bricks: { Model } = {}

-- Cette méthode permet de retrouver le personnage d'un modèle de combattant lorsqu'on dessine ses effets.
local function characterOf(model: Model): CharacterTypes.Character
	local id = model:GetAttribute(CombatConfig.CHARACTER_ATTRIBUTE)
	return (if typeof(id) == "string" then Characters[id] else nil) or Characters[GameConfig.DEFAULT_CHARACTER]
end

-- Cette méthode permet de créer une pièce de rendu ancrée, sans collision ni ombre, hors de la physique, lorsqu'un
-- effet est dessiné pour la première fois.
local function createPart(name: string, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = material
	part.Color = color
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

-- Cette méthode permet de construire une brique à tenons (taille et couleur de l'objet) lorsqu'il faut en dessiner
-- une de plus : un bloc, et un tenon par stud du dessus, soudés en un modèle que l'on déplace d'un bloc.
local function createBrick(visual: { size: { number }, color: { number } }): Model
	local model = Instance.new("Model")
	model.Name = "Brick"
	local color = Color3.fromRGB(visual.color[1], visual.color[2], visual.color[3])
	local size = Vector3.new(visual.size[1], visual.size[2], visual.size[3])
	local body = createPart("Body", color, Enum.Material.SmoothPlastic)
	body.Size = size
	body.Parent = model
	model.PrimaryPart = body
	local across, deep = math.max(math.floor(size.X + 0.5), 1), math.max(math.floor(size.Z + 0.5), 1)
	for i = 1, across do
		for j = 1, deep do
			local stud = createPart("Stud", color, Enum.Material.SmoothPlastic)
			stud.Shape = Enum.PartType.Cylinder
			-- Cylindre couché sur l'axe X : tourné pour se dresser sur le dessus
			stud.Size = Vector3.new(STUD_HEIGHT, STUD_DIAMETER, STUD_DIAMETER)
			stud.CFrame = CFrame.new(
				-size.X / 2 + (i - 0.5) * size.X / across,
				size.Y / 2 + STUD_HEIGHT / 2,
				-size.Z / 2 + (j - 0.5) * size.Z / deep
			) * CFrame.Angles(0, 0, math.pi / 2)
			stud.Parent = model
		end
	end
	return model
end

-- Cette méthode permet de dessiner les objets en vol lorsqu'une image est rendue : chaque brique suit son objet (centre,
-- rotation dans le plan selon son âge), les briques de trop sont rangées.
local function drawProjectiles(folder: Folder, flying: { Projectile.State })
	for index, p in flying do
		local brick = bricks[index]
		if not brick then
			brick = createBrick(p.def.visual)
			bricks[index] = brick
		end
		local angle = math.rad(p.def.visual.spin) * p.age * MovementConfig.TICK_DURATION * -p.facing
		brick:PivotTo(CFrame.new(p.x, p.y, GameConfig.PLANE_Z) * CFrame.Angles(0, 0, angle))
		brick.Parent = folder
	end
	for index = #flying + 1, #bricks do
		bricks[index].Parent = nil
	end
end

-- Cette méthode permet de retrouver (ou créer) les pièces d'un combattant lorsqu'on dessine ses effets.
local function visualOf(model: Model): Visual
	local visual = visuals[model]
	if not visual then
		local bubble = createPart("CounterBubble", SpecialConfig.COUNTER_BUBBLE_COLOR, Enum.Material.ForceField)
		bubble.Shape = Enum.PartType.Ball
		-- Vue de profil, la matière ForceField ne montre qu'un contour : un voile bleu translucide la rend lisible
		local glow = createPart("CounterGlow", SpecialConfig.COUNTER_BUBBLE_COLOR, Enum.Material.SmoothPlastic)
		glow.Shape = Enum.PartType.Ball
		local coils = {}
		for index = 1, SpecialConfig.SPRING_COILS do
			local coil = createPart("SpringCoil" .. index, SpecialConfig.SPRING_COLOR, Enum.Material.Metal)
			coil.Shape = Enum.PartType.Cylinder
			coil.Size = Vector3.new(
				SpecialConfig.SPRING_THICKNESS,
				SpecialConfig.SPRING_RADIUS * 2,
				SpecialConfig.SPRING_RADIUS * 2
			)
			table.insert(coils, coil)
		end
		visual = { bubble = bubble, glow = glow, coils = coils }
		visuals[model] = visual
	end
	return visual
end

-- Cette méthode permet de dessiner les effets d'un combattant lorsqu'une image est rendue : bulle du contre
-- (`bubble` : 0 rien, 1 pleine, plus clair pendant la riposte), ressort sous les pieds (`spring` : nil rien, sinon
-- de 0 comprimé à 1 détendu).
local function drawFighter(model: Model, folder: Folder, bubble: number, spring: number?)
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		return
	end
	local visual = visualOf(model)
	local feet = root.Position.Y - rootHeight
	local x = root.Position.X
	if bubble > 0 then
		local diameter = SpecialConfig.COUNTER_BUBBLE_RADIUS * 2
		local center = Vector3.new(x, feet + characterOf(model).hurtbox.height / 2, GameConfig.PLANE_Z)
		visual.bubble.Size = Vector3.new(diameter, diameter, diameter)
		visual.bubble.Position = center
		visual.bubble.Transparency = 1 - bubble
		visual.bubble.Parent = folder
		local inner = diameter * 0.96
		visual.glow.Size = Vector3.new(inner, inner, inner)
		visual.glow.Position = center
		visual.glow.Transparency = 1 - (1 - SpecialConfig.COUNTER_GLOW_TRANSPARENCY) * bubble
		visual.glow.Parent = folder
	else
		visual.bubble.Parent = nil
		visual.glow.Parent = nil
	end
	for index, coil in visual.coils do
		if spring then
			local length = SpecialConfig.SPRING_COMPRESSED
				+ (SpecialConfig.SPRING_EXTENDED - SpecialConfig.SPRING_COMPRESSED) * spring
			local y = feet - length * (index - 0.5) / #visual.coils
			-- Disque couché à plat (axe du cylindre vertical), décalé en spirale d'une spire à l'autre
			local offset = if index % 2 == 0 then 0.12 else -0.12
			coil.CFrame = CFrame.new(x + offset, y, GameConfig.PLANE_Z) * CFrame.Angles(0, 0, math.pi / 2)
			coil.Parent = folder
		else
			coil.Parent = nil
		end
	end
end

-- Cette méthode permet de calculer les effets du joueur local lorsqu'une image est rendue, d'après sa simulation :
-- bulle pendant la fenêtre du contre (et la riposte), ressort pendant la préparation et la montée du spécial haut.
local function localEffects(state: Fighter.State, character: CharacterTypes.Character): (number, number?)
	local move = if state.moveId then character.moves[state.moveId] else nil
	local tuning = CombatTuning.current()
	local bubble = 0
	if state.riposteSlot then
		bubble = 0.6
	elseif move and move.counter and Fighter.isCountering(state, character, tuning) then
		bubble = 1
	end
	local spring = nil
	if move and move.motion and state.moveId == Moves.Slots.SpecialUp then
		local tick = state.moveTick - state.charge
		if tick <= move.startup then
			spring = 0
		elseif tick <= move.startup + move.active then
			spring = (tick - move.startup) / move.active
		end
	end
	return bubble, spring
end

-- Cette méthode permet de lire l'annonce du coup en cours d'un autre combattant lorsqu'une image est rendue : un
-- nouvel objet lancé est mis en attente de son départ, et l'annonce est retenue avec son heure de réception.
local function readRemote(model: Model, character: CharacterTypes.Character, now: number): Remote
	local remote = remotes[model]
	if not remote then
		remote = { stamp = nil, slot = nil, at = now, pending = {}, flying = {}, hitStamp = nil }
		remotes[model] = remote
	end
	local value = model:GetAttribute(CombatConfig.MOVE_ATTRIBUTE)
	if value ~= remote.stamp then
		remote.stamp = value
		remote.slot = if typeof(value) == "string" then string.match(value, "^%d+:([^:]+)") else nil
		remote.at = now
		local move = if remote.slot then character.moves[remote.slot] else nil
		if move and move.projectile then
			table.insert(remote.pending, now + (move.projectile.spawnTick - 1) * MovementConfig.TICK_DURATION)
		end
	end
	-- Un objet de ce lanceur a touché : le plus ancien en vol disparaît
	local hit = model:GetAttribute(SpecialConfig.PROJECTILE_HIT_ATTRIBUTE)
	if hit ~= remote.hitStamp then
		if remote.hitStamp ~= nil and #remote.flying > 0 then
			table.remove(remote.flying, 1)
		end
		remote.hitStamp = hit
	end
	return remote
end

-- Cette méthode permet de calculer les effets d'un autre combattant lorsqu'une image est rendue, d'après l'annonce
-- de son coup en cours : bulle pendant la fenêtre de son contre (ou sa riposte), ressort pendant son spécial haut.
local function remoteEffects(remote: Remote, character: CharacterTypes.Character, now: number): (number, number?)
	local tick = (now - remote.at) * MovementConfig.TICK_RATE + 1
	if remote.slot == SpecialConfig.RIPOSTE_MOVE then
		for _, move in character.moves do
			if move.counter then
				return if tick <= move.counter.startup + move.counter.active then 0.6 else 0, nil
			end
		end
		return 0, nil
	end
	local move = if remote.slot then character.moves[remote.slot] else nil
	if not move then
		return 0, nil
	elseif move.counter then
		local from, to = Special.counterWindow(move, CombatTuning.current().special)
		return if tick >= from and tick <= to then 1 else 0, nil
	elseif move.motion and remote.slot == Moves.Slots.SpecialUp then
		if tick <= move.startup then
			return 0, 0
		elseif tick <= move.startup + move.active then
			return 0, (tick - move.startup) / move.active
		end
	end
	return 0, nil
end

-- Cette méthode permet de faire voler les objets d'un autre combattant lorsqu'une image est rendue : ceux dont
-- l'heure de départ est venue partent de devant son modèle (position et regard affichés), puis chacun avance de
-- `ticks` ticks et disparaît en touchant le stage.
local function advanceRemote(
	model: Model,
	remote: Remote,
	character: CharacterTypes.Character,
	stage: StageTypes.Stage,
	now: number,
	ticks: number
)
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	local move = character.moves[Moves.Slots.SpecialNeutral]
	local def: Types.ProjectileDef? = move and move.projectile
	for index = #remote.pending, 1, -1 do
		if now >= remote.pending[index] then
			table.remove(remote.pending, index)
			if def and root and root:IsA("BasePart") and typeof(rootHeight) == "number" then
				local facing = if root.CFrame.LookVector.X < 0 then -1 else 1
				table.insert(
					remote.flying,
					Projectile.spawn(def, root.Position.X, root.Position.Y - rootHeight, facing)
				)
			end
		end
	end
	for _ = 1, ticks do
		for index = #remote.flying, 1, -1 do
			local p = Projectile.step(remote.flying[index], stage)
			if p.ended then
				table.remove(remote.flying, index)
			else
				remote.flying[index] = p
			end
		end
	end
end

-- Cette méthode permet de dessiner les effets des spéciaux lorsque le client démarre : à chaque image, après le
-- déplacement et la caméra, pour tous les combattants en jeu et tous les objets en vol.
function SpecialDisplay.start(stage: StageTypes.Stage)
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = Workspace
	local accumulator = 0

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		local localState, localModel = MovementController.getState()
		local now = os.clock()
		local ticks
		ticks, accumulator =
			FixedTimestep.advance(accumulator, dt, MovementConfig.TICK_DURATION, MovementConfig.MAX_TICKS_PER_FRAME)
		local seen = {}
		local flying = table.clone(CombatController.projectiles())
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			seen[model] = true
			local character = characterOf(model)
			if model == localModel and localState then
				drawFighter(model, folder, localEffects(localState, character))
			else
				local remote = readRemote(model, character, now)
				advanceRemote(model, remote, character, stage, now, ticks)
				for _, p in remote.flying do
					table.insert(flying, p)
				end
				drawFighter(model, folder, remoteEffects(remote, character, now))
			end
		end
		drawProjectiles(folder, flying)
		-- Combattants sortis du jeu : plus rien à montrer
		for model, visual in visuals do
			if not seen[model] then
				visual.bubble:Destroy()
				visual.glow:Destroy()
				for _, coil in visual.coils do
					coil:Destroy()
				end
				visuals[model] = nil
			end
		end
	end)
end

return SpecialDisplay
