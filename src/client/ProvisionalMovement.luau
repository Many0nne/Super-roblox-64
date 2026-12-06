-- PROVISOIRE (issue #1) : déplacement de test avec le Humanoid de Roblox, contraint au plan de combat (gauche,
-- droite, saut, descente des plateformes traversables). Sert seulement à tester le stage et la caméra.
-- À retirer avec le contrôleur sur mesure (issue #2) : supprimer ce fichier et son appel dans Main.client.luau.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)

local ProvisionalMovement = {}

-- Réglages provisoires : faute de double saut, un seul saut depuis le sol doit atteindre la plateforme la plus
-- haute du stage de test (22 studs)
local WALK_SPEED = 24
local JUMP_HEIGHT = 24
-- Tolérance (studs) sous le dessus d'une plateforme traversable au-delà de laquelle elle laisse passer
local PASS_THROUGH_TOLERANCE = 0.3
local STICK_DEADZONE = 0.3

local LEFT_KEYS = { Enum.KeyCode.Q, Enum.KeyCode.A, Enum.KeyCode.Left }
local RIGHT_KEYS = { Enum.KeyCode.D, Enum.KeyCode.Right }
local JUMP_KEYS = { Enum.KeyCode.Space, Enum.KeyCode.Z, Enum.KeyCode.W, Enum.KeyCode.Up }
local DOWN_KEYS = { Enum.KeyCode.S, Enum.KeyCode.Down }

-- Cette méthode permet de savoir si l'une des touches d'une action est enfoncée lorsque les entrées sont lues ;
-- rien n'est lu pendant la saisie d'un texte (chat).
local function anyKeyDown(keys: { Enum.KeyCode }): boolean
	if UserInputService:GetFocusedTextBox() then
		return false
	end
	for _, key in keys do
		if UserInputService:IsKeyDown(key) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de lire les entrées du joueur (clavier et première manette) lorsqu'une image de physique
-- commence : direction horizontale (-1 à 1), saut et descente.
local function readInput(): (number, boolean, boolean)
	local direction = (if anyKeyDown(RIGHT_KEYS) then 1 else 0) - (if anyKeyDown(LEFT_KEYS) then 1 else 0)
	local jump = anyKeyDown(JUMP_KEYS)
	local down = anyKeyDown(DOWN_KEYS)
	if not UserInputService:GetGamepadConnected(Enum.UserInputType.Gamepad1) then
		return direction, jump, down
	end
	for _, input in UserInputService:GetGamepadState(Enum.UserInputType.Gamepad1) do
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			if math.abs(input.Position.X) > STICK_DEADZONE then
				direction = math.sign(input.Position.X)
			end
			down = down or input.Position.Y < -0.6
		elseif input.KeyCode == Enum.KeyCode.ButtonA then
			jump = jump or input.UserInputState == Enum.UserInputState.Begin
		end
	end
	return direction, jump, down
end

-- Cette méthode permet de ramener le personnage dans le plan de combat lorsqu'une collision l'en a écarté.
local function keepInPlane(root: BasePart)
	local offset = root.Position.Z - GameConfig.PLANE_Z
	if math.abs(offset) > 0.01 then
		root.CFrame -= Vector3.new(0, 0, offset)
	end
	local velocity = root.AssemblyLinearVelocity
	if math.abs(velocity.Z) > 0.01 then
		root.AssemblyLinearVelocity = Vector3.new(velocity.X, velocity.Y, 0)
	end
end

-- Cette méthode permet de rendre les plateformes traversables solides seulement quand le personnage retombe
-- dessus (pieds au-dessus, pas de touche bas) lorsqu'une image de physique commence ; le réglage reste local.
local function updatePassThrough(stageFolder: Instance, feetY: number, velocityY: number, down: boolean)
	for _, part in stageFolder:GetChildren() do
		if part:IsA("BasePart") and part:GetAttribute(GameConfig.PASS_THROUGH_ATTRIBUTE) == true then
			local top = part.Position.Y + part.Size.Y / 2
			local above = not down and feetY >= top - PASS_THROUGH_TOLERANCE
			-- Une plateforme déjà solide le reste tant qu'on est dessus : la suspension du Humanoid fait osciller
			-- la vitesse verticale, et la tester à chaque image ferait vibrer le personnage
			part.CanCollide = above and (part.CanCollide or velocityY <= 1)
		end
	end
end

-- Cette méthode permet de piloter le Humanoid du joueur dans le plan de combat lorsque le client démarre :
-- à chaque image de physique, elle lit les entrées, déplace le personnage et gère les plateformes traversables.
function ProvisionalMovement.start(stageFolder: Instance)
	local player = Players.LocalPlayer
	local configured: Humanoid? = nil

	RunService.PreSimulation:Connect(function()
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not humanoid or not root or not root:IsA("BasePart") or humanoid.Health <= 0 then
			return
		end
		if configured ~= humanoid then
			configured = humanoid
			humanoid.WalkSpeed = WALK_SPEED
			humanoid.UseJumpPower = false
			humanoid.JumpHeight = JUMP_HEIGHT
		end

		local direction, jump, down = readInput()
		humanoid:Move(Vector3.new(direction, 0, 0), false)
		if jump then
			humanoid.Jump = true
		end
		keepInPlane(root)

		local feetY = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
		updatePassThrough(stageFolder, feetY, root.AssemblyLinearVelocity.Y, down)
	end)
end

return ProvisionalMovement
