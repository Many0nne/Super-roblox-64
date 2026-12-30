-- Touches de debug du mannequin de test (Studio seulement) : T le téléporte sous la souris, Y le retire ou le
-- remet en jeu, U fait défiler son pourcentage de dégâts (0, 50, 100, 150 %), G lui fait tenir ou relâcher son
-- bouclier, F fait défiler ce qu'il fait de lui-même (rien, attaque, spécial neutre, contre, même coup que le joueur, Direct en
-- réponse), N comment il quitte le sol quand il est mis à terre, B où il se décale pendant la pause d'un coup reçu. Le serveur applique la demande (Server.Debug.TestDummy).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DebugConfig = require(Shared.DebugConfig)
local GameConfig = require(Shared.GameConfig)

local DummyControls = {}

local MOVE_KEY = Enum.KeyCode.T
local TOGGLE_KEY = Enum.KeyCode.Y
local PERCENT_KEY = Enum.KeyCode.U
local SHIELD_KEY = Enum.KeyCode.G
local BEHAVIOR_KEY = Enum.KeyCode.F
local RECOVERY_KEY = Enum.KeyCode.N
local NUDGE_KEY = Enum.KeyCode.B

-- Cette méthode permet de trouver le point du plan de combat situé sous la souris lorsque le joueur demande
-- de déplacer le mannequin ; retourne nil si le rayon de la souris ne croise pas le plan.
local function mousePointOnPlane(): Vector3?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end
	local mouse = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
	if math.abs(ray.Direction.Z) < 1e-6 then
		return nil
	end
	local t = (GameConfig.PLANE_Z - ray.Origin.Z) / ray.Direction.Z
	return if t > 0 then ray.Origin + ray.Direction * t else nil
end

-- Cette méthode permet de brancher les touches de debug du mannequin lorsque le client démarre dans Studio.
function DummyControls.start()
	local remote = ReplicatedStorage:WaitForChild(DebugConfig.DUMMY_REMOTE) :: RemoteEvent
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then
			return
		end
		if input.KeyCode == MOVE_KEY then
			local point = mousePointOnPlane()
			if point then
				remote:FireServer("move", point.X, point.Y)
			end
		elseif input.KeyCode == TOGGLE_KEY then
			remote:FireServer("toggle")
		elseif input.KeyCode == PERCENT_KEY then
			remote:FireServer("percent")
		elseif input.KeyCode == SHIELD_KEY then
			remote:FireServer("shield")
		elseif input.KeyCode == BEHAVIOR_KEY then
			remote:FireServer("behavior")
		elseif input.KeyCode == RECOVERY_KEY then
			remote:FireServer("recovery")
		elseif input.KeyCode == NUDGE_KEY then
			remote:FireServer("nudge")
		end
	end)
end

return DummyControls
