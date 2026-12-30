-- Sonde de mouvement (Studio seulement) : mesure le personnage tel qu'il est affiché (position du
-- HumanoidRootPart, image par image) et écrit les valeurs dans la console, pour les comparer aux tests de la
-- simulation. Elle relève aussi l'inertie tick par tick sur la simulation du joueur (Shared.InertiaMeter) : mise
-- en vitesse, arrêt, demi-tour, élan gardé par un saut, contrôle aérien.
-- Active tant que Workspace porte l'attribut DebugConfig.MOVEMENT_PROBE_ATTRIBUTE à vrai.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DebugConfig = require(Shared.DebugConfig)
local Fighter = require(Shared.Combat.Fighter)
local GameConfig = require(Shared.GameConfig)
local InertiaMeter = require(Shared.InertiaMeter)
local Movement = require(Shared.Movement)
local MovementConfig = require(Shared.MovementConfig)

local MovementController = require(script.Parent.Parent.MovementController)

local MovementProbe = {}

local RENDER_STEP_NAME = "MovementProbe"
-- Durée (secondes) de chaque relevé de vitesses
local WINDOW = 1

local AIR_STATES = {
	[Movement.States.Jump] = true,
	[Movement.States.AirJump] = true,
	[Movement.States.Fall] = true,
	[Movement.States.FastFall] = true,
	-- États de combat en l'air : un coup aérien ou une éjection ne coupent pas le relevé d'un passage en l'air
	[Fighter.States.AirAttack] = true,
	[Fighter.States.Tumble] = true,
	[Fighter.States.TumbleFall] = true,
}

-- Cette méthode permet de brancher le relevé d'inertie lorsque la sonde démarre : chaque changement de vitesse et
-- chaque passage en l'air de la simulation est écrit dans la console, avec la lettre du préréglage en cours.
local function startInertia()
	local meter = InertiaMeter.new(DebugConfig.INERTIA_QUIET_TICKS)
	MovementController.onTick(function(previous: Movement.State, current: Movement.State)
		if Workspace:GetAttribute(DebugConfig.MOVEMENT_PROBE_ATTRIBUTE) ~= true then
			InertiaMeter.reset(meter)
			return
		end
		for _, event in InertiaMeter.push(meter, previous, current) do
			local preset = Workspace:GetAttribute(DebugConfig.MOVEMENT_PRESET_ATTRIBUTE)
			print(
				string.format(
					"[inertie%s] %s",
					if typeof(preset) == "string" then " " .. preset else "",
					InertiaMeter.describe(event, MovementConfig.TICK_DURATION)
				)
			)
		end
	end)
end

-- Cette méthode permet de brancher la sonde lorsque le client démarre dans Studio : elle relève hauteur et durée
-- de chaque passage en l'air et, par fenêtre d'une seconde, les vitesses extrêmes et l'écart au plan de combat.
function MovementProbe.start()
	startInertia()
	local player = Players.LocalPlayer
	local lastPosition: Vector3? = nil
	local lastRoot: Instance? = nil
	local airborne = false
	local takeoffY, apexY, airTime = 0, 0, 0
	local elapsed, maxSpeedX, minSpeedY, maxSpeedY, maxOffPlane = 0, 0, 0, 0, 0

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Last.Value, function(dt: number)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local state = character and character:GetAttribute(MovementConfig.STATE_ATTRIBUTE)
		if
			Workspace:GetAttribute(DebugConfig.MOVEMENT_PROBE_ATTRIBUTE) ~= true
			or not root
			or not root:IsA("BasePart")
			or typeof(state) ~= "string"
		then
			lastPosition = nil
			airborne = false
			return
		end

		local position = root.Position
		-- Nouveau personnage (réapparition) : le saut d'un personnage à l'autre n'est pas un déplacement
		local previous = if root == lastRoot then lastPosition else nil
		lastPosition = position
		lastRoot = root
		if not previous or dt <= 0 then
			airborne = false
			return
		end

		local inAir = AIR_STATES[state] == true
		if inAir and not airborne then
			takeoffY, apexY, airTime = previous.Y, previous.Y, 0
		end
		if inAir then
			apexY = math.max(apexY, position.Y)
			airTime += dt
		elseif airborne then
			print(
				string.format(
					"[sonde] en l'air %.2f s, sommet +%.2f studs au-dessus du départ",
					airTime,
					apexY - takeoffY
				)
			)
		end
		airborne = inAir

		local velocity = (position - previous) / dt
		maxSpeedX = math.max(maxSpeedX, math.abs(velocity.X))
		minSpeedY = math.min(minSpeedY, velocity.Y)
		maxSpeedY = math.max(maxSpeedY, velocity.Y)
		maxOffPlane = math.max(maxOffPlane, math.abs(position.Z - GameConfig.PLANE_Z))
		elapsed += dt
		if elapsed >= WINDOW then
			if maxSpeedX > 0.5 or maxSpeedY > 0.5 or minSpeedY < -0.5 then
				print(
					string.format(
						"[sonde] %.1f s : |vx| max %.1f, vy de %.1f à %.1f studs/s, écart au plan max %.4f studs, état %s",
						elapsed,
						maxSpeedX,
						minSpeedY,
						maxSpeedY,
						maxOffPlane,
						state
					)
				)
			end
			elapsed, maxSpeedX, minSpeedY, maxSpeedY, maxOffPlane = 0, 0, 0, 0, 0
		end
	end)
end

return MovementProbe
