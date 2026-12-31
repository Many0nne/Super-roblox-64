-- Affichage des zones de combat (Studio seulement) : les boîtes où chaque combattant peut être touché, posées sur les parties de son
-- corps (issue #164), et
-- les zones actives du coup du joueur local (saisie comprise, à la portée en vigueur), dessinées devant le plan de
-- combat. La boîte est bleue pendant l'invulnérabilité, et pour le joueur local pendant l'intangibilité d'une esquive ou
-- d'une riposte ; jaune pendant la fenêtre de son contre. La touche H l'allume ou l'éteint ;
-- c'est l'attribut DebugConfig.HITBOX_DISPLAY_ATTRIBUTE de Workspace, côté client. Voir docs/combat.md.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local DebugConfig = require(Shared.DebugConfig)
local Fighter = require(Shared.Combat.Fighter)
local GameConfig = require(Shared.GameConfig)
local Hitboxes = require(Shared.Combat.Hitboxes)
local MovementConfig = require(Shared.MovementConfig)

local CombatController = require(script.Parent.Parent.CombatController)
local MovementController = require(script.Parent.Parent.MovementController)

local HitboxDisplay = {}

local RENDER_STEP_NAME = "HitboxDisplay"
local FOLDER_NAME = "HitboxDebug"
local TOGGLE_KEY = Enum.KeyCode.H
-- Les zones sont dessinées entre le combattant et la caméra : décalage en Z (studs) et épaisseur des pièces
local Z_OFFSET = 1.6
local THICKNESS = 0.1
local TRANSPARENCY = 0.6
local HURT_COLOR = Color3.fromRGB(80, 220, 120)
local SHIELDED_COLOR = Color3.fromRGB(90, 160, 255)
local COUNTER_COLOR = Color3.fromRGB(255, 220, 60)
local HIT_COLOR = Color3.fromRGB(255, 60, 60)

-- Cette méthode permet de créer une pièce de dessin (boîte ou disque) lorsque la réserve n'en a plus : ancrée,
-- sans collision, sans ombre.
local function createPart(shape: Enum.PartType, parent: Instance): Part
	local part = Instance.new("Part")
	part.Shape = shape
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Transparency = TRANSPARENCY
	part.Parent = parent
	return part
end

-- Cette méthode permet de brancher l'affichage lorsque le client démarre dans Studio : à chaque image, après le
-- déplacement, les boîtes et les zones actives sont redessinées avec une réserve de pièces.
function HitboxDisplay.start()
	local attribute = DebugConfig.HITBOX_DISPLAY_ATTRIBUTE
	if Workspace:GetAttribute(attribute) == nil then
		Workspace:SetAttribute(attribute, true)
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = Workspace

	local boxes: { Part } = {}
	local discs: { Part } = {}
	local usedBoxes, usedDiscs = 0, 0
	local z = GameConfig.PLANE_Z + Z_OFFSET

	-- Cette méthode permet de donner où dessiner un point du plan de combat, et à quelle échelle, pour qu'il se superpose au corps à l'écran :
	-- les zones sont dessinées plus près de la caméra, la perspective les écarterait.
	local function onScreen(x: number, y: number): (number, number, number)
		local camera = Workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else nil
		if not eye or eye.Z <= z then
			return x, y, 1
		end
		local scale = (eye.Z - z) / (eye.Z - GameConfig.PLANE_Z)
		return eye.X + (x - eye.X) * scale, eye.Y + (y - eye.Y) * scale, scale
	end

	-- Cette méthode permet de dessiner un rectangle du plan de combat lorsqu'une boîte est à afficher ; `angle` : son inclinaison (radians).
	local function drawBox(x: number, y: number, halfWidth: number, halfHeight: number, color: Color3, angle: number?)
		usedBoxes += 1
		local part = boxes[usedBoxes]
		if not part then
			part = createPart(Enum.PartType.Block, folder)
			boxes[usedBoxes] = part
		end
		local shownX, shownY, scale = onScreen(x, y)
		part.Size = Vector3.new(halfWidth * 2 * scale, halfHeight * 2 * scale, THICKNESS)
		part.CFrame = CFrame.new(shownX, shownY, z) * CFrame.Angles(0, 0, angle or 0)
		part.Color = color
		part.Transparency = TRANSPARENCY
	end

	-- Cette méthode permet de dessiner un disque du plan de combat lorsqu'une zone circulaire est à afficher.
	local function drawDisc(x: number, y: number, radius: number, color: Color3)
		usedDiscs += 1
		local part = discs[usedDiscs]
		if not part then
			part = createPart(Enum.PartType.Cylinder, folder)
			discs[usedDiscs] = part
		end
		local shownX, shownY, scale = onScreen(x, y)
		part.Size = Vector3.new(THICKNESS, radius * 2 * scale, radius * 2 * scale)
		-- L'axe du cylindre (X) est tourné vers la caméra
		part.CFrame = CFrame.new(shownX, shownY, z) * CFrame.Angles(0, math.rad(90), 0)
		part.Color = color
		part.Transparency = TRANSPARENCY
	end

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not gameProcessed and input.KeyCode == TOGGLE_KEY then
			Workspace:SetAttribute(attribute, Workspace:GetAttribute(attribute) ~= true)
		end
	end)

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value - 1, function()
		usedBoxes, usedDiscs = 0, 0
		if Workspace:GetAttribute(attribute) == true then
			local tuning = CombatTuning.current()
			local localState, localModel = MovementController.getState()
			for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
				local root = model:FindFirstChild("HumanoidRootPart")
				local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
				if root and root:IsA("BasePart") and typeof(rootHeight) == "number" then
					local hurtbox = if model == localModel and localState
						then Fighter.hurtbox(localState, CharacterRegistry.of(model))
						else CombatController.seenHurtbox(model)
					local shielded = model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) ~= nil
						or (
							model == localModel
							and localState ~= nil
							and Fighter.isIntangible(localState, CharacterRegistry.of(model), tuning)
						)
					local countering = model == localModel
						and localState ~= nil
						and Fighter.isCountering(localState, CharacterRegistry.of(model))
					local color = if shielded then SHIELDED_COLOR elseif countering then COUNTER_COLOR else HURT_COLOR
					for _, rect in Hitboxes.hurtRects(root.Position.X, root.Position.Y - rootHeight, hurtbox) do
						local tilt = rect.tilt
						drawBox(
							(rect.left + rect.right) / 2,
							(rect.bottom + rect.top) / 2,
							if tilt then tilt.halfWidth else (rect.right - rect.left) / 2,
							if tilt then tilt.halfHeight else (rect.top - rect.bottom) / 2,
							color,
							if tilt then math.atan2(tilt.sin, tilt.cos) else 0
						)
					end
				end
			end
			if localState and localModel then
				for _, entry in Fighter.activeShapes(localState, CharacterRegistry.of(localModel), nil, tuning) do
					local shape: Hitboxes.Shape = entry.shape
					if shape.shape == "circle" then
						drawDisc(shape.x, shape.y, shape.radius, HIT_COLOR)
					elseif shape.shape == "cube" then
						drawBox(shape.x, shape.y, shape.radius, shape.radius, HIT_COLOR)
					else
						drawBox(shape.x, shape.y, shape.halfWidth, shape.halfHeight, HIT_COLOR)
					end
				end
			end
		end
		-- Les pièces de la réserve non utilisées à cette image sont cachées
		for index = usedBoxes + 1, #boxes do
			boxes[index].Transparency = 1
		end
		for index = usedDiscs + 1, #discs do
			discs[index].Transparency = 1
		end
	end)
end

return HitboxDisplay
