-- Sonde de mouvement (Studio seulement) : mesure le personnage tel qu'il est affiché (position du
-- HumanoidRootPart, image par image) et écrit les valeurs dans la console, pour les comparer aux tests de la
-- simulation. Active tant que Workspace porte l'attribut DebugConfig.MOVEMENT_PROBE_ATTRIBUTE à vrai.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DebugConfig = require(Shared.DebugConfig)
local GameConfig = require(Shared.GameConfig)
local Movement = require(Shared.Movement)
local MovementConfig = require(Shared.MovementConfig)

local MovementProbe = {}

local RENDER_STEP_NAME = "MovementProbe"
-- Durée (secondes) de chaque relevé de vitesses
local WINDOW = 1

local AIR_STATES = {
	[Movement.States.Jump] = true,
	[Movement.States.AirJump] = true,
	[Movement.States.Fall] = true,
	[Movement.States.FastFall] = true,
}

-- Cette méthode permet de brancher la sonde lorsque le client démarre dans Studio : à chaque image, après le
-- placement du personnage, elle relève hauteur et durée de chaque passage en l'air, et par fenêtre d'une seconde
-- les vitesses extrêmes et l'écart au plan de combat.
function MovementProbe.start()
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
