-- Rendu provisoire des attaques spéciales (issue #29). Chaque sorte d'objet lancé (`visual.kind` du kit) a son dessin,
-- chaque accessoire tenu (`prop`) aussi. Thème du Novice (équipement des parties classiques de
-- combat à coups de briques) : la fusée en vol (corps blanc, nez et ailerons bleus, flamme et fumée derrière), la
-- bombe posée (boule noire à mèche qui clignote de plus en plus vite), les explosions (sphère qui grandit et
-- s'efface, plus l'explosion classique de Roblox, sans effet physique) et le gravity coil tenu dans la main droite
-- pendant le spécial haut et sa redescente. Chud : la bombe du Truth Nuke et son champignon, dessinés
-- (Client.DrawnObjects), en blocs le temps de les charger. Ce qui vient du joueur local suit sa simulation ; ce qui vient des autres
-- combattants suit les annonces du serveur (coup en cours, explosion), minutées sur l'horloge locale ; leurs objets
-- sont rejoués ici en fonctions pures (Shared.Combat.Projectile). Voir docs/combat.md, « Attaques spéciales ».
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterTypes = require(Shared.Characters.Types)
local CharacterRegistry = require(Shared.CharacterRegistry)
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
local DrawnObjects = require(script.Parent.DrawnObjects)
local MovementController = require(script.Parent.MovementController)

local SpecialDisplay = {}

local RENDER_STEP_NAME = "SpecialDisplay"
local FOLDER_NAME = "SpecialDisplay"
local COIL_NAME = "GravityCoil"

-- Ce qu'un autre combattant fait, d'après les dernières annonces lues : valeur brute du coup en cours, emplacement
-- annoncé, heure locale de réception ; objets en attente de départ (heure locale, emplacement) et en jeu (avec leur
-- emplacement), dernière explosion et dernière annulation lues.
type Remote = {
	stamp: unknown,
	slot: string?,
	at: number,
	pending: { { at: number, slot: string } },
	flying: { { p: Projectile.State, slot: string } },
	blastStamp: unknown,
	cancelStamp: unknown,
}

-- Taille et couleur d'un objet lancé, données par le kit
type Visual = { size: { number }, color: { number } }

-- Explosion dessinée : sphère, heure locale de départ, durée et rayon
type Burst = { part: Part, at: number, duration: number, radius: number }
-- Explosion d'un personnage dessiné : centre, heure locale de départ, et ses dessins
type DrawnBurst = { position: Vector3, at: number, drawings: string }

local remotes: { [Model]: Remote } = setmetatable({}, { __mode = "k" }) :: any
-- Gravity coil de chaque combattant (ressort visible entre deux points de sa main droite)
local coils: { [Model]: SpringConstraint } = setmetatable({}, { __mode = "k" }) :: any
-- Objets dessinés, par sorte, réutilisés d'une image à l'autre ; explosions en cours
local pools: { [string]: { Model } } = {}
local bursts: { Burst } = {}
local drawnBursts: { DrawnBurst } = {}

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

-- Cette méthode permet de convertir une couleur du kit (RVB 0-255) lorsqu'on dessine un objet.
local function rgb(color: { number }): Color3
	return Color3.fromRGB(color[1], color[2], color[3])
end

-- Cette méthode permet de souder une pièce à la pièce principale d'un objet, à `offset` de son centre, lorsqu'on le
-- construit : l'objet se déplace ensuite d'un bloc (PivotTo).
local function attach(model: Model, part: Part, offset: CFrame)
	part.CFrame = (model.PrimaryPart :: Part).CFrame * offset
	part.Parent = model
end

-- Cette méthode permet de construire une fusée (taille et couleur du kit) lorsqu'il faut en dessiner une de plus :
-- corps cylindrique couché sur l'axe x (vers l'avant), nez rond et ailerons bleus, flamme orange qui sort de
-- l'arrière, fumée qui reste derrière elle en vol.
local function createRocket(visual: Visual): Model
	local model = Instance.new("Model")
	model.Name = "Rocket"
	local length, diameter = visual.size[1], visual.size[2]
	local body = createPart("Body", rgb(visual.color), Enum.Material.SmoothPlastic)
	body.Shape = Enum.PartType.Cylinder
	body.Size = Vector3.new(length, diameter, diameter)
	body.CFrame = CFrame.new()
	body.Parent = model
	model.PrimaryPart = body
	local nose = createPart("Nose", SpecialConfig.ROCKET_TRIM_COLOR, Enum.Material.SmoothPlastic)
	nose.Shape = Enum.PartType.Ball
	nose.Size = Vector3.new(diameter, diameter, diameter)
	attach(model, nose, CFrame.new(length / 2, 0, 0))
	for index, angle in { 0, math.pi / 2 } do
		local fin = createPart("Fin" .. index, SpecialConfig.ROCKET_TRIM_COLOR, Enum.Material.SmoothPlastic)
		fin.Size = Vector3.new(length * 0.3, diameter * 2, 0.08)
		attach(model, fin, CFrame.new(-length * 0.38, 0, 0) * CFrame.Angles(angle, 0, 0))
	end
	local flame = createPart("Flame", SpecialConfig.ROCKET_FLAME_COLOR, Enum.Material.Neon)
	flame.Shape = Enum.PartType.Cylinder
	flame.Size = Vector3.new(length * 0.45, diameter * 0.7, diameter * 0.7)
	attach(model, flame, CFrame.new(-length * 0.7, 0, 0))
	local smoke = Instance.new("Smoke")
	smoke.Color = SpecialConfig.ROCKET_SMOKE_COLOR
	smoke.Opacity = 0.35
	smoke.Size = 0.6
	smoke.RiseVelocity = 1
	smoke.Parent = flame
	return model
end

-- Cette méthode permet de construire une bombe (taille et couleur du kit) lorsqu'il faut en dessiner une de plus :
-- boule noire, mèche sur le dessus et étincelle au bout.
local function createBomb(visual: Visual): Model
	local model = Instance.new("Model")
	model.Name = "Bomb"
	local diameter = visual.size[1]
	local body = createPart("Body", rgb(visual.color), Enum.Material.SmoothPlastic)
	body.Shape = Enum.PartType.Ball
	body.Size = Vector3.new(diameter, diameter, diameter)
	body.CFrame = CFrame.new()
	body.Parent = model
	model.PrimaryPart = body
	local fuse = createPart("Fuse", Color3.fromRGB(124, 92, 70), Enum.Material.SmoothPlastic)
	fuse.Shape = Enum.PartType.Cylinder
	fuse.Size = Vector3.new(diameter * 0.35, 0.15, 0.15)
	attach(model, fuse, CFrame.new(0, diameter * 0.55, 0) * CFrame.Angles(0, 0, math.pi / 2))
	local spark = createPart("Spark", Color3.fromRGB(255, 230, 90), Enum.Material.Neon)
	spark.Shape = Enum.PartType.Ball
	spark.Size = Vector3.new(0.3, 0.3, 0.3)
	attach(model, spark, CFrame.new(0, diameter * 0.75, 0))
	return model
end

-- Cette méthode permet de construire la bombe du Truth Nuke (taille et couleur du kit) lorsqu'il faut en dessiner une de
-- plus : corps trapu couché dans le sens du vol, nez jaune, quatre ailerons à l'arrière.
local function createNuke(visual: Visual): Model
	local model = Instance.new("Model")
	model.Name = "Nuke"
	local length, diameter = visual.size[1], visual.size[2]
	local body = createPart("Body", rgb(visual.color), Enum.Material.SmoothPlastic)
	body.Shape = Enum.PartType.Cylinder
	body.Size = Vector3.new(length * 0.6, diameter, diameter)
	body.CFrame = CFrame.new()
	body.Parent = model
	model.PrimaryPart = body
	local nose = createPart("Nose", SpecialConfig.NUKE_TRIM_COLOR, Enum.Material.SmoothPlastic)
	nose.Shape = Enum.PartType.Ball
	nose.Size = Vector3.new(diameter, diameter, diameter)
	attach(model, nose, CFrame.new(length * 0.3, 0, 0))
	for index, angle in { 0, math.pi / 2 } do
		local fin = createPart("Fin" .. index, rgb(visual.color), Enum.Material.SmoothPlastic)
		fin.Size = Vector3.new(length * 0.25, diameter * 1.3, 0.1)
		attach(model, fin, CFrame.new(-length * 0.38, 0, 0) * CFrame.Angles(angle, 0, 0))
	end
	return model
end

-- Cette méthode permet de savoir si une bombe d'âge `age` (ticks) est dans un éclat de son clignotement lorsqu'on la
-- dessine : la période passe de BOMB_BLINK_SLOW à BOMB_BLINK_FAST au fil de la minuterie (le nombre d'éclats suit
-- l'intégrale de 1 / période).
local function bombFlashing(age: number, lifetime: number): boolean
	local total = lifetime * MovementConfig.TICK_DURATION
	local slow, fast = SpecialConfig.BOMB_BLINK_SLOW, SpecialConfig.BOMB_BLINK_FAST
	local t = math.clamp(age * MovementConfig.TICK_DURATION, 0, total)
	local period = slow + (fast - slow) * t / total
	local cycles = total / (fast - slow) * math.log(period / slow)
	return cycles % 1 >= 0.5
end

-- Cette méthode permet de donner l'avancée (0 à 1) d'un changement d'aspect entre deux âges d'un objet lorsqu'on le dessine.
local function progress(age: number, span: { number }): number
	local t = math.clamp((age - span[1]) / (span[2] - span[1]), 0, 1)
	return t * t * (3 - 2 * t)
end

-- Cette méthode permet d'ouvrir les ailerons d'une fusée lorsqu'elle est sortie du tube : repliés, ils tiennent dans son corps.
local function openFins(rocket: Model, p: Projectile.State)
	local diameter = p.def.visual.size[2]
	local width = diameter * (0.9 + 1.1 * progress(p.age, SpecialConfig.ROCKET_FIN_TICKS))
	for _, name in { "Fin1", "Fin2" } do
		local fin = rocket:FindFirstChild(name) :: Part?
		if fin then
			fin.Size = Vector3.new(fin.Size.X, width, fin.Size.Z)
		end
	end
end

-- Cette méthode permet d'animer la flamme d'une fusée lorsqu'une image est rendue : elle vacille ; tirée
-- d'un tube, la fusée y tient ailerons repliés, puis les ouvre.
local function animateRocket(rocket: Model, p: Projectile.State, now: number)
	local flame = rocket:FindFirstChild("Flame") :: Part?
	if flame then
		flame.Transparency = 0.15 + 0.2 * math.abs(math.sin(now * 40))
	end
	if p.def.visual.side then
		openFins(rocket, p)
	end
end

-- Cette méthode permet de faire clignoter une bombe lorsqu'une image est rendue, de plus en plus vite.
local function animateBomb(bomb: Model, p: Projectile.State)
	local body = bomb.PrimaryPart :: Part
	local flashing = bombFlashing(p.age, p.def.lifetime)
	body.Color = if flashing then SpecialConfig.BOMB_FLASH_COLOR else rgb(p.def.visual.color)
	body.Material = if flashing then Enum.Material.Neon else Enum.Material.SmoothPlastic
end

-- Dessin de chaque sorte d'objet (`visual.kind` du kit) : construction, et animation à chaque image s'il en a une
type Look = { create: (Visual) -> Model, animate: ((Model, Projectile.State, number) -> ())? }
local LOOKS: { [string]: Look } = {
	Rocket = { create = createRocket, animate = animateRocket },
	Bomb = { create = createBomb, animate = animateBomb },
	Nuke = { create = createNuke },
}

-- Cette méthode permet de dessiner les objets en jeu lorsqu'une image est rendue : chacun suit son objet, tourné dans
-- son sens de vol ; les modèles de trop sont rangés. Une sorte sans dessin ne se voit pas.
local function drawProjectiles(folder: Folder, objects: { Projectile.State }, now: number)
	local used: { [string]: number } = {}
	for _, p in objects do
		local kind = p.def.visual.kind
		local look = LOOKS[kind]
		local drawings = p.def.visual.drawings
		if drawings and DrawnObjects.isReady(drawings) then
			DrawnObjects.bomb(drawings, Vector3.new(p.x, p.y, GameConfig.PLANE_Z), p.facing, folder)
		elseif look then
			local pool = pools[kind] or {}
			pools[kind] = pool
			local index = (used[kind] or 0) + 1
			used[kind] = index
			local model = pool[index]
			if not model then
				model = look.create(p.def.visual)
				pool[index] = model
			end
			local turned = if p.facing < 0 then CFrame.Angles(0, math.pi, 0) else CFrame.identity
			-- Tiré d'un accessoire tenu à droite du lanceur, il en sort, puis rejoint le plan de combat (rendu seul)
			local side = (p.def.visual.side or 0) * (1 - progress(p.age, SpecialConfig.ROCKET_SIDE_TICKS))
			model:PivotTo(CFrame.new(p.x, p.y, GameConfig.PLANE_Z) * turned * CFrame.new(0, 0, side))
			if look.animate then
				look.animate(model, p, now)
			end
			model.Parent = folder
		end
	end
	for kind, pool in pools do
		for index = (used[kind] or 0) + 1, #pool do
			pool[index].Parent = nil
		end
	end
end

-- Cette méthode permet de lancer le dessin d'une explosion (centre `x`, `y`, définition du kit) lorsqu'un objet
-- explose : une sphère qui grandit jusqu'au rayon de la zone et s'efface, et l'explosion classique de Roblox (pression
-- nulle, aucune jointure cassée : rien que l'image).
local function startBurst(folder: Folder, x: number, y: number, def: Types.ExplosionDef, now: number)
	local drawings = def.visual.drawings
	if drawings and DrawnObjects.isReady(drawings) then
		table.insert(drawnBursts, { position = Vector3.new(x, y, GameConfig.PLANE_Z), at = now, drawings = drawings })
		return
	end
	local sphere = createPart("Blast", rgb(def.visual.color), Enum.Material.Neon)
	sphere.Shape = Enum.PartType.Ball
	sphere.Position = Vector3.new(x, y, GameConfig.PLANE_Z)
	sphere.Parent = folder
	table.insert(bursts, { part = sphere, at = now, duration = def.visual.duration, radius = def.radius })
	local classic = Instance.new("Explosion")
	classic.Position = Vector3.new(x, y, GameConfig.PLANE_Z)
	classic.BlastRadius = def.radius
	classic.BlastPressure = 0
	classic.DestroyJointRadiusPercent = 0
	classic.ExplosionType = Enum.ExplosionType.NoCraters
	classic.Parent = Workspace
end

-- Cette méthode permet d'animer les explosions en cours lorsqu'une image est rendue : la sphère grandit vite jusqu'au
-- double du rayon de la zone (son diamètre), devient transparente, puis disparaît. Celle d'un personnage dessiné suit ses
-- dessins.
local function drawBursts(folder: Folder, now: number)
	for index = #bursts, 1, -1 do
		local burst = bursts[index]
		local t = (now - burst.at) / burst.duration
		if t >= 1 then
			burst.part:Destroy()
			table.remove(bursts, index)
		else
			local diameter = burst.radius * 2 * (0.35 + 0.65 * math.sqrt(t))
			burst.part.Size = Vector3.new(diameter, diameter, diameter)
			burst.part.Transparency = 0.15 + 0.85 * t
		end
	end
	for index = #drawnBursts, 1, -1 do
		local burst = drawnBursts[index]
		local ticks = math.floor((now - burst.at) * MovementConfig.TICK_RATE)
		if not DrawnObjects.blast(burst.drawings, burst.position, ticks, folder) then
			table.remove(drawnBursts, index)
		end
	end
end

-- Cette méthode permet de retrouver (ou créer) le gravity coil d'un combattant lorsqu'on le montre : un ressort
-- visible (sans raideur ni amortissement : aucun effet physique) entre la paume de la main droite et un point plus
-- loin dans l'axe de la main. Nil si le modèle n'a pas de main droite.
local function coilOf(model: Model): SpringConstraint?
	local existing = coils[model]
	if existing and existing.Parent then
		return existing
	end
	local hand = model:FindFirstChild("RightHand")
	if not hand or not hand:IsA("BasePart") then
		return nil
	end
	local palm = hand.Size.Y / 2
	local grip = Instance.new("Attachment")
	grip.Name = COIL_NAME .. "Grip"
	grip.Position = Vector3.new(0, -palm, 0)
	grip.Parent = hand
	local tip = Instance.new("Attachment")
	tip.Name = COIL_NAME .. "Tip"
	tip.Position = Vector3.new(0, -palm - SpecialConfig.COIL_LENGTH, 0)
	tip.Parent = hand
	local spring = Instance.new("SpringConstraint")
	spring.Name = COIL_NAME
	spring.Attachment0 = grip
	spring.Attachment1 = tip
	spring.Stiffness = 0
	spring.Damping = 0
	spring.FreeLength = SpecialConfig.COIL_LENGTH
	spring.Coils = SpecialConfig.COIL_TURNS
	spring.Radius = SpecialConfig.COIL_RADIUS
	spring.Thickness = SpecialConfig.COIL_THICKNESS
	spring.Color = BrickColor.new(SpecialConfig.COIL_COLOR)
	spring.Visible = false
	spring.Parent = hand
	coils[model] = spring
	return spring
end

-- Cette méthode permet de montrer ou cacher le gravity coil d'un combattant lorsqu'une image est rendue.
local function showCoil(model: Model, shown: boolean)
	local spring = if shown then coilOf(model) else coils[model]
	if spring then
		spring.Visible = shown
	end
end

-- Cette méthode permet de savoir si le joueur local tient le gravity coil lorsqu'une image est rendue, d'après sa
-- simulation : pendant le coup qui le porte, et pendant la chute impuissante qui le suit.
local function localCoil(state: Fighter.State, character: CharacterTypes.Character): boolean
	local slot = state.moveId or (if state.helpless then state.helplessSlot else nil)
	local move = if slot then character.moves[slot] else nil
	return move ~= nil and move.prop == COIL_NAME
end

-- Cette méthode permet de retirer le plus ancien objet d'un coup (`slot`) lorsqu'il vient d'exploser ; faux s'il n'y en a pas.
local function removeOldest(objects: { any }, slot: string): boolean
	for index, entry in objects do
		if entry.slot == slot then
			table.remove(objects, index)
			return true
		end
	end
	return false
end

-- Cette méthode permet de lire les annonces d'un autre combattant lorsqu'une image est rendue : un coup qui lance un
-- objet le met en attente de son départ ; une explosion retire le plus ancien de ses objets de ce coup et se dessine
-- là où le serveur l'a vue.
local function readRemote(model: Model, character: CharacterTypes.Character, folder: Folder, now: number): Remote
	local remote = remotes[model]
	if not remote then
		remote = { stamp = nil, slot = nil, at = now, pending = {}, flying = {}, blastStamp = nil, cancelStamp = nil }
		remotes[model] = remote
	end
	local value = model:GetAttribute(CombatConfig.MOVE_ATTRIBUTE)
	if value ~= remote.stamp then
		remote.stamp = value
		remote.slot = if typeof(value) == "string" then string.match(value, "^%d+:([^:]+)") else nil
		remote.at = now
		local slot = remote.slot
		local move = if slot then character.moves[slot] else nil
		if slot and move and move.projectile then
			local at = now + (move.projectile.spawnTick - 1) * MovementConfig.TICK_DURATION
			table.insert(remote.pending, { at = at, slot = slot })
		end
	end
	local blast = model:GetAttribute(SpecialConfig.EXPLOSION_ATTRIBUTE)
	if blast ~= remote.blastStamp then
		remote.blastStamp = blast
		local slot, x, y
		if typeof(blast) == "string" then
			local parsedSlot, parsedX, parsedY = string.match(blast, "^%d+:([^:]+):([%-%d%.]+):([%-%d%.]+)$")
			slot, x, y = parsedSlot, tonumber(parsedX), tonumber(parsedY)
		end
		local move = if slot then character.moves[slot] else nil
		if slot and x and y and move and move.projectile then
			if not removeOldest(remote.flying, slot) then
				-- À bout portant, l'explosion est annoncée avant que l'objet ne parte ici : il ne part plus
				removeOldest(remote.pending, slot)
			end
			startBurst(folder, x, y, move.projectile.explosion, now)
		end
	end
	local cancel = model:GetAttribute(SpecialConfig.CANCEL_ATTRIBUTE)
	if cancel ~= remote.cancelStamp then
		remote.cancelStamp = cancel
		-- Annulé par une attaque (issue #97) : il disparaît sans explosion, l'éclat vient de Client.EffectsController
		local slot, age = string.match(tostring(cancel), "^%d+:([^:]+):(%d+)$")
		local index = if slot then Projectile.nearestAge(remote.flying, slot, tonumber(age) :: number) else nil
		if index then
			table.remove(remote.flying, index)
		elseif slot and (tonumber(age) :: number) <= CombatConfig.CLASH.objectAgeBehind then
			-- Annulé à bout portant, avant de partir ici
			removeOldest(remote.pending, slot)
		end
	end
	return remote
end

-- Cette méthode permet de faire avancer les objets d'un autre combattant lorsqu'une image est rendue : ceux dont
-- l'heure de départ est venue partent de devant son modèle (position et regard affichés), puis chacun avance de
-- `ticks` ticks ; à leur fin ils disparaissent (l'explosion vient de l'annonce du serveur).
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
	local stats = CombatTuning.current().special
	for index = #remote.pending, 1, -1 do
		local entry = remote.pending[index]
		if now >= entry.at then
			table.remove(remote.pending, index)
			local move = character.moves[entry.slot]
			local base = move and move.projectile
			if base and root and root:IsA("BasePart") and typeof(rootHeight) == "number" then
				local def = Special.projectileDef(entry.slot, base, stats)
				local facing = if root.CFrame.LookVector.X < 0 then -1 else 1
				local p = Projectile.spawn(def, root.Position.X, root.Position.Y - rootHeight, facing)
				table.insert(remote.flying, { p = p, slot = entry.slot })
			end
		end
	end
	for _ = 1, ticks do
		for index = #remote.flying, 1, -1 do
			local entry = remote.flying[index]
			local p = Projectile.step(entry.p, stage)
			if p.ended then
				table.remove(remote.flying, index)
			else
				entry.p = p
			end
		end
	end
end

-- Cette méthode permet de savoir si un autre combattant tient le gravity coil lorsqu'une image est rendue, d'après
-- l'annonce de son coup en cours : pendant la durée du coup qui le porte, puis la chute impuissante annoncée
-- (CombatHelpless).
local function remoteCoil(model: Model, remote: Remote, character: CharacterTypes.Character, now: number): boolean
	local move = if remote.slot then character.moves[remote.slot] else nil
	if not move or move.prop ~= COIL_NAME then
		return false
	end
	return (now - remote.at) * MovementConfig.TICK_RATE < Moves.duration(move)
		or model:GetAttribute(CombatConfig.HELPLESS_ATTRIBUTE) == true
end

-- Cette méthode permet de dessiner les effets des spéciaux lorsque le client démarre : à chaque image, après le
-- déplacement et la caméra, pour tous les combattants en jeu, tous les objets en jeu et toutes les explosions.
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
		local objects = table.clone(CombatController.projectiles())
		for _, blast in CombatController.takeBlasts() do
			startBurst(folder, blast.x, blast.y, blast.def, now)
		end
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			local character = CharacterRegistry.of(model)
			if model == localModel and localState then
				showCoil(model, localCoil(localState, character))
			else
				local remote = readRemote(model, character, folder, now)
				advanceRemote(model, remote, character, stage, now, ticks)
				for _, entry in remote.flying do
					table.insert(objects, entry.p)
				end
				showCoil(model, remoteCoil(model, remote, character, now))
			end
		end
		DrawnObjects.begin()
		drawProjectiles(folder, objects, now)
		drawBursts(folder, now)
		DrawnObjects.finish()
	end)
end

return SpecialDisplay
