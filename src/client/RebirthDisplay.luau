-- Socle de réapparition (issue #124) : deux dalles à la couleur du joueur sous les pieds de qui revient après une vie perdue. Dit aussi
-- aux autres modules (caméra, bulle, poses, personnages dessinés) depuis quand un combattant y est. Voir docs/stage-camera.md,
-- « Réapparition ».
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CombatConfig = require(Shared.CombatConfig)
local GameConfig = require(Shared.GameConfig)
local MovementConfig = require(Shared.MovementConfig)
local RebirthConfig = require(Shared.RebirthConfig)

local MovementController = require(script.Parent.MovementController)

local RebirthDisplay = {}

local RENDER_STEP_NAME = "Rebirth"
local FOLDER_NAME = "Rebirth"

-- Annonce du serveur lue sur le modèle d'un autre combattant, et heure locale (os.clock) du départ de son socle
local seen: { [Model]: { value: unknown, at: number } } = setmetatable({}, { __mode = "k" }) :: any
-- Dalles de chaque combattant sur son socle
local slabs: { [Model]: { Part } } = {}

-- Cette méthode permet de savoir depuis combien de ticks un combattant est sur son socle lorsqu'on l'affiche (0 : il attend son
-- client) ; nil s'il n'y est pas. Le joueur local d'après sa simulation, les autres d'après l'annonce du serveur.
function RebirthDisplay.tickOf(model: Model): number?
	local state, own = MovementController.getState()
	if state and model == own then
		return state.rebirthTick
	end
	local value = model:GetAttribute(RebirthConfig.ATTRIBUTE)
	if value == nil then
		seen[model] = nil
		return nil
	end
	local entry = seen[model]
	if not entry or entry.value ~= value then
		-- Vu partir, son corps affiché part avec l'annonce ; déjà en route (ce client vient d'arriver), l'heure publiée dit depuis quand
		local late = if not entry and typeof(value) == "number" then Workspace:GetServerTimeNow() - value else 0
		entry = { value = value, at = os.clock() - math.max(late, 0) }
		seen[model] = entry
	end
	return if typeof(value) == "number" then (os.clock() - entry.at) * MovementConfig.TICK_RATE else 0
end

-- Cette méthode permet de donner la couleur du socle d'un combattant lorsqu'il apparaît : celle de son panneau de vies.
local function colorOf(model: Model): Color3
	local match = ReplicatedStorage:FindFirstChild(CombatConfig.MATCH_FOLDER)
	local id = model:GetAttribute(CombatConfig.COMBATANT_ATTRIBUTE)
	local entry = if match and typeof(id) == "string" then match:FindFirstChild(id) else nil
	local color = if entry then entry:GetAttribute(CombatConfig.COLOR_ATTRIBUTE) else nil
	return if typeof(color) == "Color3" then color else Color3.new(1, 1, 1)
end

-- Cette méthode permet de créer les dalles d'un socle lorsqu'un combattant y apparaît : rien ne s'y heurte.
local function createSlabs(model: Model, folder: Folder): { Part }
	local parts = {}
	local color = colorOf(model)
	for index, slab in RebirthConfig.SLABS do
		local part = Instance.new("Part")
		part.Name = "Slab"
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		part.Color = if index == 1 then color else color:Lerp(Color3.new(), RebirthConfig.UNDERSIDE_SHADE)
		part.Size = Vector3.new(slab.width, slab.height, slab.depth)
		part.Parent = folder
		parts[index] = part
	end
	return parts
end

-- Cette méthode permet de poser le socle sous les pieds d'un combattant lorsqu'une image est rendue ; faux s'il n'a pas de corps.
local function place(model: Model, folder: Folder): boolean
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		return false
	end
	local parts = slabs[model] or createSlabs(model, folder)
	slabs[model] = parts
	local top = root.Position.Y - rootHeight
	for index, slab in RebirthConfig.SLABS do
		parts[index].Position = Vector3.new(root.Position.X, top - slab.height / 2, GameConfig.PLANE_Z)
		top -= slab.height
	end
	return true
end

-- Cette méthode permet de dessiner les socles lorsque le client démarre : à chaque image, une fois les personnages placés. Un socle
-- disparaît d'un coup avec le départ de son occupant, comme dans la référence.
function RebirthDisplay.start()
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = Workspace
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function()
		local shown = {}
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			if RebirthDisplay.tickOf(model) and place(model, folder) then
				shown[model] = true
			end
		end
		for model, parts in slabs do
			if not shown[model] then
				for _, part in parts do
					part:Destroy()
				end
				slabs[model] = nil
			end
		end
	end)
end

return RebirthDisplay
