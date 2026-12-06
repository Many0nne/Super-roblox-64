-- Lecture des entrées du joueur, clavier et première manette, vers les entrées abstraites de la simulation
-- (Shared.Movement.Input). Les touches sont dans Shared.InputConfig.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InputConfig = require(Shared.InputConfig)
local Movement = require(Shared.Movement)

-- Entrées d'un tick : celles du mouvement, plus les touches de combat (lues, sans effet pour l'instant).
export type Input = Movement.Input & {
	attack: boolean,
	special: boolean,
	shield: boolean,
}

local InputReader = {}

local GAMEPAD = Enum.UserInputType.Gamepad1
local KEYBOARD_KEYS = InputConfig.KEYBOARD
local GAMEPAD_BUTTONS = InputConfig.GAMEPAD

-- Appuis survenus depuis la dernière lecture : un appui plus court qu'un tick, ou fait sur une seconde touche de
-- saut alors que la première est tenue, n'est ainsi jamais perdu
local pressed = { jump = false, down = false }
local stickWasDown = false

-- Cette méthode permet de savoir si une touche fait partie d'une liste lorsqu'un appui est reçu.
local function contains(keys: { Enum.KeyCode }, keyCode: Enum.KeyCode): boolean
	return table.find(keys, keyCode) ~= nil
end

-- Cette méthode permet de savoir si l'une des touches du clavier d'une action est tenue lorsque les entrées sont lues.
local function anyKeyDown(keys: { Enum.KeyCode }): boolean
	for _, key in keys do
		if UserInputService:IsKeyDown(key) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de savoir si l'un des boutons de la manette d'une action est tenu lorsque les entrées sont lues.
local function anyButtonDown(buttons: { Enum.KeyCode }): boolean
	for _, button in buttons do
		if UserInputService:IsGamepadButtonDown(GAMEPAD, button) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de lire la position du stick gauche (x et y de -1 à 1) lorsqu'une manette est branchée ;
-- sans manette elle retourne 0, 0.
local function readStick(): (number, number)
	if not UserInputService:GetGamepadConnected(GAMEPAD) then
		return 0, 0
	end
	for _, input in UserInputService:GetGamepadState(GAMEPAD) do
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			return input.Position.X, input.Position.Y
		end
	end
	return 0, 0
end

-- Cette méthode permet de convertir l'inclinaison du stick en direction et en marche ou course lorsque les entrées
-- sont lues : sous la zone morte rien, puis une marche dosée par l'inclinaison, puis la course.
local function stickMove(x: number): (number, boolean)
	local tilt = math.abs(x)
	if tilt < InputConfig.STICK_DEADZONE then
		return 0, false
	elseif tilt >= InputConfig.STICK_RUN_THRESHOLD then
		return math.sign(x), true
	end
	local walk = (tilt - InputConfig.STICK_DEADZONE) / (InputConfig.STICK_RUN_THRESHOLD - InputConfig.STICK_DEADZONE)
	-- Plancher : une inclinaison juste au-dessus de la zone morte fait déjà avancer
	return math.sign(x) * math.max(walk, InputConfig.STICK_WALK_MIN), false
end

-- Cette méthode permet d'oublier les appuis retenus lorsqu'aucun personnage n'est en jeu : un appui fait pendant
-- la réapparition ne doit pas faire sauter le personnage dès qu'il apparaît.
function InputReader.clear()
	pressed.jump, pressed.down = false, false
end

-- Cette méthode permet de retenir les appuis sur saut et sur bas lorsque le client démarre, pour les servir au
-- prochain tick de simulation même s'ils sont très courts ; les appuis pris par l'interface (chat) sont ignorés.
function InputReader.start()
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		-- Seuls le clavier et la manette lue par ce module comptent : pas une seconde manette
		local source = input.UserInputType
		if gameProcessed or (source ~= Enum.UserInputType.Keyboard and source ~= GAMEPAD) then
			return
		end
		local keyCode = input.KeyCode
		if contains(KEYBOARD_KEYS.jump, keyCode) or contains(GAMEPAD_BUTTONS.jump, keyCode) then
			pressed.jump = true
		elseif contains(KEYBOARD_KEYS.down, keyCode) or contains(GAMEPAD_BUTTONS.down, keyCode) then
			pressed.down = true
		end
	end)
end

-- Cette méthode permet de lire les entrées du joueur lorsqu'un tick de simulation va être calculé ; les appuis
-- retenus sont consommés. Rien n'est lu pendant la saisie d'un texte (chat).
function InputReader.read(): Input
	local jumpPressed, downPressed = pressed.jump, pressed.down
	pressed.jump, pressed.down = false, false
	if UserInputService:GetFocusedTextBox() then
		stickWasDown = false
		return {
			moveX = 0,
			run = false,
			jump = false,
			down = false,
			attack = false,
			special = false,
			shield = false,
		}
	end

	local stickX, stickY = readStick()
	local stickDown = stickY < -InputConfig.STICK_DOWN_THRESHOLD
	if stickDown and not stickWasDown then
		downPressed = true
	end
	stickWasDown = stickDown

	-- Clavier et croix : la direction fait courir, la touche de marche tenue fait marcher ; sinon le stick décide
	local keyDirection = (if anyKeyDown(KEYBOARD_KEYS.right) or anyButtonDown(GAMEPAD_BUTTONS.right) then 1 else 0)
		- (if anyKeyDown(KEYBOARD_KEYS.left) or anyButtonDown(GAMEPAD_BUTTONS.left) then 1 else 0)
	local moveX, run = stickMove(stickX)
	if keyDirection ~= 0 then
		moveX, run = keyDirection, not anyKeyDown(KEYBOARD_KEYS.walk)
	end

	return {
		moveX = moveX,
		run = run,
		jump = anyKeyDown(KEYBOARD_KEYS.jump) or anyButtonDown(GAMEPAD_BUTTONS.jump),
		down = anyKeyDown(KEYBOARD_KEYS.down) or anyButtonDown(GAMEPAD_BUTTONS.down) or stickDown,
		jumpPressed = jumpPressed,
		downPressed = downPressed,
		attack = anyKeyDown(KEYBOARD_KEYS.attack) or anyButtonDown(GAMEPAD_BUTTONS.attack),
		special = anyKeyDown(KEYBOARD_KEYS.special) or anyButtonDown(GAMEPAD_BUTTONS.special),
		shield = anyKeyDown(KEYBOARD_KEYS.shield) or anyButtonDown(GAMEPAD_BUTTONS.shield),
	}
end

return InputReader
