-- Rendu du bouclier : la bulle de chaque combattant qui tient le sien, à la place et à la taille où elle arrête les coups (Shared.Combat.
-- Shield.bubble) : ce qui en dépasse se touche. Sa couleur suit la réserve, du bleu plein au rouge vide, plus claire pendant le figement d'un
-- coup bloqué ; et une boule jaune au-dessus de la tête de celui qui est sonné après une casse. Celle du joueur local suit sa simulation, celles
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
local GameConfig = require(Shared.GameConfig)
local MovementConfig = require(Shared.MovementConfig)
local Shield = require(Shared.Combat.Shield)
local ShieldConfig = require(Shared.ShieldConfig)

local MovementController = require(script.Parent.MovementController)

local ShieldDisplay = {}

local RENDER_STEP_NAME = "ShieldDisplay"
local FOLDER_NAME = "ShieldDisplay"

-- Pièces dessinées pour un combattant : bulle et repère de celui qui est sonné
type Visual = { bubble: Part, mark: Part }

local announcements: { [Model]: Shield.Seen } = setmetatable({}, { __mode = "k" }) :: any
local visuals: { [Model]: Visual } = {}

-- Cette méthode permet de lire l'état du bouclier d'un combattant distant lorsqu'on le dessine ou qu'on le pose : "up", sa réserve et
-- ses ticks de figement restants ; "break", les ticks avant la fin et ceux avant qu'il soit sonné ; ou nil (Shield.shown).
function ShieldDisplay.remoteStatus(model: Model, now: number): (string?, number, number)
	local raw = model:GetAttribute(ShieldConfig.ATTRIBUTE)
	local seen, kind, value, more = Shield.follow(announcements[model], raw, now, CombatTuning.current().shield)
	announcements[model] = seen
	return kind, value, more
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

-- Cette méthode permet de dessiner le bouclier d'un combattant lorsqu'une image est rendue : `kind` "up" (la bulle qui arrête les coups, à
-- sa vraie place et à sa vraie taille, plus claire si `struck`) ou "break" (repère au-dessus de la tête), nil pour rien.
local function draw(model: Model, folder: Folder, kind: string?, reserve: number, struck: boolean)
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not kind or not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		hide(model)
		return
	end
	local x, feet = root.Position.X, root.Position.Y - rootHeight
	local visual = visualOf(model)
	if kind == ShieldConfig.KIND_UP then
		local stats = CombatTuning.current().shield
		local facing = if root.CFrame.LookVector.X < 0 then -1 else 1
		local shape = Shield.bubble(x, feet, facing, reserve, stats)
		local diameter = shape.radius * 2
		local bubble = visual.bubble
		bubble.Size = Vector3.new(diameter, diameter, diameter)
		bubble.Position = Vector3.new(shape.x, shape.y, GameConfig.PLANE_Z)
		bubble.Color =
			ShieldConfig.BUBBLE_EMPTY_COLOR:Lerp(ShieldConfig.BUBBLE_FULL_COLOR, Shield.fraction(reserve, stats))
		bubble.Transparency = if struck then ShieldConfig.BUBBLE_HIT_TRANSPARENCY else ShieldConfig.BUBBLE_TRANSPARENCY
		bubble.Parent = folder
		visual.mark.Parent = nil
	else
		local size = ShieldConfig.BREAK_MARK_SIZE
		local height = CharacterRegistry.of(model).movement.bodyHeight + ShieldConfig.BREAK_MARK_HEIGHT
		local mark = visual.mark
		mark.Size = Vector3.new(size, size, size)
		mark.Position = Vector3.new(x, feet + height, GameConfig.PLANE_Z)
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
				local kind, value, more = ShieldDisplay.remoteStatus(model, now)
				if kind == ShieldConfig.KIND_BREAK and more > 0 then
					-- Encore en l'air ou au sol : pas sonné
					kind = nil
				end
				draw(model, folder, kind, value, more > 0)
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
