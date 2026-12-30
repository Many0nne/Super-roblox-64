-- Rendu provisoire du bouclier : une bulle autour de chaque combattant qui tient son bouclier, dont la taille suit
-- la réserve (et la couleur, du bleu plein au rouge vide), plus claire à l'impact d'un coup bloqué ; et une boule
-- jaune au-dessus de la tête pendant l'étourdissement d'une casse. Celle du joueur local suit sa simulation, celles
-- des autres l'annonce du serveur (ShieldConfig.ATTRIBUTE), extrapolée sur l'horloge locale. Voir docs/combat.md,
-- « Bouclier ».
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local CombatTuning = require(Shared.CombatTuning)
local Fighter = require(Shared.Combat.Fighter)
local Drawings = require(Shared.Drawings)
local GameConfig = require(Shared.GameConfig)
local MovementConfig = require(Shared.MovementConfig)
local Shield = require(Shared.Combat.Shield)
local ShieldConfig = require(Shared.ShieldConfig)

local MovementController = require(script.Parent.MovementController)

local ShieldDisplay = {}

local RENDER_STEP_NAME = "ShieldDisplay"
local FOLDER_NAME = "ShieldDisplay"

-- Dernière annonce lue sur un combattant distant : valeur brute de l'attribut, genre, valeur et heure locale de
-- réception
type Announcement = { raw: unknown, kind: string?, value: number, at: number }

-- Pièces dessinées pour un combattant : bulle et repère de casse
type Visual = { bubble: Part, mark: Part }

local announcements: { [Model]: Announcement } = setmetatable({}, { __mode = "k" }) :: any
local visuals: { [Model]: Visual } = {}

-- Cette méthode permet de lire l'état du bouclier d'un combattant distant lorsqu'on le dessine ou qu'on le pose :
-- "up" et la réserve restante (usée depuis l'annonce), "break" et les ticks d'étourdissement restants, ou nil.
function ShieldDisplay.remoteStatus(model: Model, now: number): (string?, number)
	local raw = model:GetAttribute(ShieldConfig.ATTRIBUTE)
	local entry = announcements[model]
	if not entry or entry.raw ~= raw then
		local kind, value = Shield.parseAnnouncement(raw)
		entry = { raw = raw, kind = kind, value = value or 0, at = now }
		announcements[model] = entry
	end
	local elapsed = (now - entry.at) * MovementConfig.TICK_RATE
	if entry.kind == ShieldConfig.KIND_UP then
		local stats = CombatTuning.current().shield
		return entry.kind, math.max(entry.value - stats.holdDrain * elapsed, 0)
	elseif entry.kind == ShieldConfig.KIND_BREAK and elapsed < entry.value then
		return entry.kind, entry.value - elapsed
	end
	return nil, 0
end

-- Cette méthode permet de créer une pièce de rendu lorsqu'un combattant montre son bouclier pour la première
-- fois : une boule ancrée, sans collision ni ombre, hors de la physique.
local function createBall(name: string, color: Color3, material: Enum.Material): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Ball
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = material
	part.Color = color
	return part
end

-- Cette méthode permet de retrouver (ou créer) les pièces d'un combattant lorsqu'on le dessine.
local function visualOf(model: Model): Visual
	local visual = visuals[model]
	if not visual then
		visual = {
			bubble = createBall("Bubble", ShieldConfig.BUBBLE_FULL_COLOR, Enum.Material.SmoothPlastic),
			mark = createBall("BreakMark", ShieldConfig.BREAK_MARK_COLOR, Enum.Material.Neon),
		}
		visuals[model] = visual
	end
	return visual
end

-- Cette méthode permet de retirer les pièces d'un combattant lorsqu'il n'a plus rien à montrer ou a disparu.
local function hide(model: Model)
	local visual = visuals[model]
	if visual then
		visual.bubble.Parent = nil
		visual.mark.Parent = nil
	end
end

-- Cette méthode permet de dessiner le bouclier d'un combattant lorsqu'une image est rendue : `kind` "up" (bulle à
-- la taille de la réserve, plus claire si `struck`) ou "break" (repère au-dessus de la tête), nil pour rien.
local function draw(model: Model, folder: Folder, kind: string?, reserve: number, struck: boolean)
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not kind or not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		hide(model)
		return
	end
	local feet = root.Position.Y - rootHeight
	local character = CharacterRegistry.of(model)
	-- Hauteur du corps, pas de la boîte touchée : la bulle ne dépend pas de la posture
	local height = character.movement.bodyHeight
	local visual = visualOf(model)
	if kind == ShieldConfig.KIND_UP then
		local stats = CombatTuning.current().shield
		-- Un personnage dessiné ne dépasse jamais de sa bulle, même presque vide
		local drawings = if character.drawings then Drawings[character.drawings] else nil
		local least = if drawings then drawings.bubbleRadius + ShieldConfig.BUBBLE_MARGIN else nil
		local diameter = Shield.radius(reserve, stats, least) * 2
		local bubble = visual.bubble
		bubble.Size = Vector3.new(diameter, diameter, diameter)
		bubble.Position = Vector3.new(root.Position.X, feet + height * ShieldConfig.BUBBLE_CENTER, GameConfig.PLANE_Z)
		bubble.Color =
			ShieldConfig.BUBBLE_EMPTY_COLOR:Lerp(ShieldConfig.BUBBLE_FULL_COLOR, Shield.fraction(reserve, stats))
		bubble.Transparency = if struck then ShieldConfig.BUBBLE_HIT_TRANSPARENCY else ShieldConfig.BUBBLE_TRANSPARENCY
		bubble.Parent = folder
		visual.mark.Parent = nil
	else
		local size = ShieldConfig.BREAK_MARK_SIZE
		local mark = visual.mark
		mark.Size = Vector3.new(size, size, size)
		mark.Position = Vector3.new(root.Position.X, feet + height + ShieldConfig.BREAK_MARK_HEIGHT, GameConfig.PLANE_Z)
		mark.Parent = folder
		visual.bubble.Parent = nil
	end
end

-- Cette méthode permet de dessiner les boucliers lorsque le client démarre : à chaque image, après le
-- déplacement et la caméra, pour tous les combattants en jeu.
function ShieldDisplay.start()
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = Workspace

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function()
		local localState, localModel = MovementController.getState()
		local now = os.clock()
		local seen = {}
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			seen[model] = true
			if model == localModel and localState then
				local kind = if Fighter.isShielding(localState)
					then ShieldConfig.KIND_UP
					elseif localState.name == Fighter.States.ShieldBreak then ShieldConfig.KIND_BREAK
					else nil
				draw(model, folder, kind, localState.shield, localState.name == Fighter.States.ShieldStun)
			else
				local kind, value = ShieldDisplay.remoteStatus(model, now)
				draw(model, folder, kind, value, false)
			end
		end
		-- Combattants sortis du jeu (hors limites, éliminés, partis) : plus rien à montrer
		for model, visual in visuals do
			if not seen[model] then
				visual.bubble:Destroy()
				visual.mark:Destroy()
				visuals[model] = nil
			end
		end
	end)
end

return ShieldDisplay
