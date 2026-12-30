-- Proie d'un personnage qui saisit à l'hameçon (Shared.Drawings, `hook`) : elle pend par la poitrine, quel que soit son
-- personnage. Affichage seulement : la place du combattant tenu reste celle du serveur. Client.PoseController incline un corps
-- articulé ; un corps d'une pièce (le mannequin) est déplacé ici par ses soudures.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local DefenseConfig = require(Shared.DefenseConfig)
local Drawings = require(Shared.Drawings)
local DrawnConfig = require(Shared.DrawnConfig)
local GameConfig = require(Shared.GameConfig)
local MovementConfig = require(Shared.MovementConfig)
local Placement = require(Shared.Drawn.Placement)

local DrawnMeshes = require(script.Parent.DrawnMeshes)

local HookedPrey = {}

local RENDER_STEP_NAME = "HookedPrey"

-- Soudures d'un corps d'une pièce et leur place d'origine ; `hung` : il pend en ce moment
type Body = { welds: { { weld: Weld, rest: CFrame } }, hung: boolean }
local bodies: { [Model]: Body } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de lire la part d'un combattant dans une prise lorsqu'on cherche qui tient qui.
local function grabKind(model: Model): string?
	local value = model:GetAttribute(DefenseConfig.GRAB_ATTRIBUTE)
	return if typeof(value) == "string" then string.match(value, "^%d+:(%a+)$") else nil
end

-- Cette méthode permet de donner les pieds d'un combattant (x, y) et son regard, là où ce client le voit, lorsqu'on le mesure.
local function feetOf(model: Model): (number?, number, number)
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		return nil, 0, 1
	end
	return root.Position.X, root.Position.Y - rootHeight, if root.CFrame.LookVector.X < 0 then -1 else 1
end

-- Hameçon de chaque personnage dessiné en ce moment : place par rapport à ses pieds (`x` vers +X, `y`), et côté où sa proie est posée
type Hook = { x: number, y: number, side: number }
local hooks: { [Model]: Hook } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de dire où un personnage dessiné tient son hameçon lorsqu'on le dessine : d'après son dessin, pas son modèle, qui se
-- retourne un peu avant ou après lui.
function HookedPrey.setHook(model: Model, x: number, y: number, side: number)
	hooks[model] = { x = x, y = y, side = side }
end

-- Cette méthode permet de trouver l'hameçon qui tient un combattant lorsqu'il est saisi : sa place devant les pieds de la proie
-- (avance, hauteur). Nil s'il n'est pas tenu, ou par quelqu'un sans hameçon (ou pas encore dessiné).
-- Au-delà de son teneur, il l'a fait passer de l'autre côté (`isBeyond`).
function HookedPrey.hookOf(model: Model): (number?, number)
	if grabKind(model) ~= DefenseConfig.KIND_HELD then
		return nil, 0
	end
	local x, y, facing = feetOf(model)
	if not x then
		return nil, 0
	end
	for _, holder in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		local id = if holder ~= model then CharacterRegistry.of(holder).drawings else nil
		if id and DrawnMeshes.get(id) and grabKind(holder) == DefenseConfig.KIND_HOLD then
			local holderX, holderY, holderFacing = feetOf(holder)
			local usual = Drawings[id].hook
			local hook = hooks[holder] or { x = usual[1] * holderFacing, y = usual[2], side = holderFacing }
			local gap = if holderX then (x - holderX) * hook.side else math.huge
			if gap > 0 and gap < DrawnConfig.HOOK_REACH then
				return ((holderX :: number) + hook.x - x) * facing, holderY + hook.y - y
			end
		end
	end
	return nil, 0
end

-- Cette méthode permet de savoir si une proie est passée de l'autre côté de son teneur lorsqu'il la fait tourner : elle lui fait encore face.
-- `forward` : avance de l'hameçon devant elle ; son teneur est à la distance du maintien.
function HookedPrey.isBeyond(forward: number): boolean
	return forward > DrawnConfig.HOOK_BEYOND
end

-- Cette méthode permet de pendre un corps à l'hameçon lorsqu'on le pose, retourné s'il est passé derrière son teneur.
function HookedPrey.hang(forward: number, height: number, lean: number): CFrame
	if HookedPrey.isBeyond(forward) then
		return CFrame.new(0, 0, -forward) * CFrame.Angles(0, math.pi, 0) * Placement.hang(0, height, lean)
	end
	return Placement.hang(forward, height, lean)
end

-- Cette méthode permet de donner le mouvement du bassin d'un corps articulé lorsqu'il pend à un hameçon ; nil sinon.
function HookedPrey.rootOf(model: Model): CFrame?
	local forward, height = HookedPrey.hookOf(model)
	return if forward then HookedPrey.hang(forward, height, DrawnConfig.HOOK_LEAN) else nil
end

-- Cette méthode permet de relever les soudures d'un corps d'une pièce lorsqu'on le voit pour la première fois ; aucune pour un
-- rig, dont les pièces sont articulées.
local function bodyOf(model: Model): Body
	local body = bodies[model]
	if not body then
		body = { welds = {}, hung = false }
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("Weld") and descendant.Part0 == model.PrimaryPart then
				table.insert(body.welds, { weld = descendant, rest = descendant.C0 })
			end
		end
		bodies[model] = body
	end
	return body
end

-- Cette méthode permet de pendre à l'hameçon les corps d'une pièce lorsque le client démarre : à chaque image, tant qu'ils sont
-- tenus, puis de les remettre droits.
function HookedPrey.start()
	local hips = CFrame.new(0, DrawnConfig.HOOK_HIP_HEIGHT, 0)
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Character.Value + 1, function()
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
			if model:FindFirstChildOfClass("Humanoid") or typeof(rootHeight) ~= "number" then
				continue
			end
			local body = bodyOf(model)
			local forward, height = HookedPrey.hookOf(model)
			if forward then
				-- Le mouvement se donne autour des hanches, les soudures partent du centre du corps
				local pivot = CFrame.new(0, -rootHeight, 0) * hips
				local hang = HookedPrey.hang(forward, height, DrawnConfig.HOOK_LEAN_RIGID)
				for _, entry in body.welds do
					entry.weld.C0 = pivot * hang * pivot:Inverse() * entry.rest
				end
				body.hung = true
			elseif body.hung then
				for _, entry in body.welds do
					entry.weld.C0 = entry.rest
				end
				body.hung = false
			end
		end
	end)
end

return HookedPrey
