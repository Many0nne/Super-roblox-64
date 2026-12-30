-- Tourne aussitôt vers son attaquant tout combattant simulé ailleurs que le serveur dit frappé (issue #130). Le réseau livre ce
-- demi-tour plus tard, et le moteur l'étale sur plusieurs images : sans cela, le corps pivoterait pendant la pause ou en vol. Règles
-- dans Shared.Combat.StruckLook. Voir docs/combat.md, « Regard d'un combattant frappé ».
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CombatConfig = require(Shared.CombatConfig)
local DefenseConfig = require(Shared.DefenseConfig)
local DownConfig = require(Shared.DownConfig)
local GameConfig = require(Shared.GameConfig)
local LedgeConfig = require(Shared.LedgeConfig)
local MovementConfig = require(Shared.MovementConfig)
local StruckLook = require(Shared.Combat.StruckLook)

local StruckFacing = {}

local RENDER_STEP_NAME = "FighterStruckFacing"

-- Annonces qui disent qu'un combattant frappé a repris la main, a touché le sol ou a été saisi
local OTHERS = {
	CombatConfig.MOVE_ATTRIBUTE,
	LedgeConfig.ATTRIBUTE,
	DefenseConfig.GRAB_ATTRIBUTE,
	DownConfig.ATTRIBUTE,
}

-- Suivi de chaque combattant, et la place de sa racine à la fin de l'image d'avant : une autre place vient du réseau
type Tracked = { follow: StruckLook.Follow, last: CFrame }
local tracked: { [Model]: Tracked } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de tourner le corps affiché d'un combattant distant lorsqu'une image commence : seule sa rotation change.
local function turn(model: Model, root: BasePart, now: number)
	local stamp = model:GetAttribute(CombatConfig.STUN_ATTRIBUTE)
	local entry = tracked[model]
	if not entry then
		entry = { follow = StruckLook.newFollow(stamp), last = root.CFrame }
		tracked[model] = entry
	end
	local others = {}
	for _, name in OTHERS do
		others[name] = model:GetAttribute(name)
	end
	local current = root.CFrame
	local look = current.LookVector.X
	local delivered, vx = current ~= entry.last, root.AssemblyLinearVelocity.X
	local facing = StruckLook.follow(entry.follow, stamp, others, now, look, delivered, vx)
	if facing and look * facing < 1 - 1e-6 then
		local position = current.Position
		root.CFrame = CFrame.lookAt(position, position + Vector3.new(facing, 0, 0))
	end
	entry.last = root.CFrame
end

-- Cette méthode permet de suivre tous les combattants distants lorsque le client démarre : en tête d'image, avant la simulation, la
-- caméra et les dessins, qui lisent tous ce regard.
function StruckFacing.start()
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.First.Value, function()
		local own = Players.LocalPlayer.Character
		local now = os.clock() * MovementConfig.TICK_RATE
		for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
			local root = if model ~= own then model:FindFirstChild("HumanoidRootPart") else nil
			if root and root:IsA("BasePart") then
				turn(model, root, now)
			end
		end
	end)
end

return StruckFacing
