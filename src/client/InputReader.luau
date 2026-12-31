-- Lecture des entrées du joueur, clavier et première manette, vers les entrées abstraites de la simulation
-- (Shared.Movement.Input, Shared.Combat.Fighter.Input). Les touches sont dans Shared.InputConfig. Les impulsions de
-- direction (smash) sont repérées ici : touche de direction fraîchement pressée sans la touche de marche, croix,
-- stick gauche donné d'un coup, stick droit. Voir docs/combat.md, « Entrées ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Fighter = require(Shared.Combat.Fighter)
local InputConfig = require(Shared.InputConfig)
local KeyDirection = require(Shared.KeyDirection)
local Nudge = require(Shared.Combat.Nudge)

-- Entrées d'un tick : celles du combattant (déplacement, haut, attaque, spécial, bouclier, saisie, impulsions).
export type Input = Fighter.Input

local InputReader = {}

local GAMEPAD = Enum.UserInputType.Gamepad1
local KEYBOARD_KEYS = InputConfig.KEYBOARD
local GAMEPAD_BUTTONS = InputConfig.GAMEPAD

-- Appuis survenus depuis la dernière lecture : un appui plus court qu'un tick, ou fait sur une seconde touche de
-- saut alors que la première est tenue, n'est ainsi jamais perdu. `tapX`, `tapUp`, `tapDown` : impulsions de
-- direction faites au clavier ou à la croix ; `side` : dernier côté pressé, touche de marche tenue ou non
local pressed = {
	jump = false,
	down = false,
	attack = false,
	grab = false,
	special = false,
	shield = false,
	tapX = 0,
	tapUp = false,
	tapDown = false,
	side = 0,
}
local stickWasDown = false
-- Vrai pendant qu'un écran ou un panneau a les touches : elles ne doivent pas aussi faire bouger le combattant. `blockers` : qui les a ;
-- `releasing` : tout est fermé, mais la touche qui l'a fait est encore tenue
local blocked, releasing = false, false
local blockers: { [string]: boolean } = {}
-- Direction que donnent les touches de côté
local sideKeys = KeyDirection.new()

-- Stick gauche : numéro de la lecture en cours, dernière lecture où chaque axe était dans la zone morte, et axe déjà
-- sorti au-delà du seuil d'impulsion (une impulsion par sortie). Stick droit : sorti au-delà de son seuil.
local readCount = 0
local stickNeutralX, stickNeutralY = 0, 0
local stickFlickedX, stickFlickedY = false, false
local aimWasOut = false
-- Coup sec du stick gauche qui décale une cible pendant son arrêt sur image (issue #105)
local nudgeStick = Nudge.newStick()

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

-- Cette méthode permet de lire la position d'un stick (x et y de -1 à 1) lorsqu'une manette est branchée ; sans
-- manette elle retourne 0, 0.
local function readStick(keyCode: Enum.KeyCode): (number, number)
	if not UserInputService:GetGamepadConnected(GAMEPAD) then
		return 0, 0
	end
	for _, input in UserInputService:GetGamepadState(GAMEPAD) do
		if input.KeyCode == keyCode then
			return input.Position.X, input.Position.Y
		end
	end
	return 0, 0
end

-- Cette méthode permet de savoir si un axe du stick gauche vient d'être donné d'un coup lorsque les entrées sont
-- lues : passé de la zone morte au seuil d'impulsion en au plus STICK_FLICK_TICKS lectures. Retourne vrai à la
-- lecture où le seuil est franchi, puis la dernière lecture neutre et l'état « déjà sorti » mis à jour.
local function flicked(value: number, lastNeutral: number, wasOut: boolean): (boolean, number, boolean)
	local magnitude = math.abs(value)
	if magnitude < InputConfig.STICK_DEADZONE then
		return false, readCount, false
	elseif magnitude < InputConfig.STICK_FLICK_THRESHOLD then
		return false, lastNeutral, false
	end
	local fresh = not wasOut and readCount - lastNeutral <= InputConfig.STICK_FLICK_TICKS
	return fresh, lastNeutral, true
end

-- Cette méthode permet de savoir si une direction est tenue, au clavier ou à la croix, lorsque les entrées sont lues.
local function isHeld(name: string): boolean
	return anyKeyDown(KEYBOARD_KEYS[name]) or anyButtonDown(GAMEPAD_BUTTONS[name])
end

-- Cette méthode permet de donner le sens de deux directions opposées lorsqu'elles sont tenues : -1, 0 ou 1.
local function heldAxis(positive: string, negative: string): number
	return (if isHeld(positive) then 1 else 0) - (if isHeld(negative) then 1 else 0)
end

-- Cette méthode permet d'oublier les appuis retenus lorsqu'aucun personnage n'est en jeu : un appui fait pendant
-- la réapparition ne doit pas faire sauter le personnage dès qu'il apparaît.
function InputReader.clear()
	pressed.jump, pressed.down, pressed.attack, pressed.grab = false, false, false, false
	pressed.special, pressed.shield = false, false
	pressed.tapX, pressed.tapUp, pressed.tapDown, pressed.side = 0, false, false, 0
end

-- Cette méthode permet de rendre le combattant sourd aux touches lorsqu'un écran ou un panneau les prend (`source` : lequel), puis de les
-- lui rendre une fois toutes relâchées : celle qui le ferme ne lance rien.
function InputReader.setBlocked(value: boolean, source: string?)
	blockers[source or ""] = value or nil :: any
	local before = blocked
	blocked = next(blockers) ~= nil
	releasing = not blocked and (before or releasing)
end

-- Cette méthode permet de savoir si une touche de combat est encore tenue lorsqu'un écran ou un panneau vient de se fermer.
local function anyCombatButtonDown(): boolean
	for _, keys in KEYBOARD_KEYS do
		if anyKeyDown(keys) then
			return true
		end
	end
	for _, buttons in GAMEPAD_BUTTONS do
		if anyButtonDown(buttons) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de retenir une impulsion de direction lorsqu'une touche de direction du clavier ou de la
-- croix vient d'être pressée : au clavier, pas si la touche de marche est tenue (direction douce, donc tilt).
local function noteTap(keyCode: Enum.KeyCode, keyboard: boolean)
	local keys = if keyboard then KEYBOARD_KEYS else GAMEPAD_BUTTONS
	if contains(keys.right, keyCode) then
		pressed.side = 1
	elseif contains(keys.left, keyCode) then
		pressed.side = -1
	end
	if keyboard and anyKeyDown(KEYBOARD_KEYS.walk) then
		return
	end
	if contains(keys.up, keyCode) then
		pressed.tapUp = true
	elseif contains(keys.down, keyCode) then
		pressed.tapDown = true
	elseif contains(keys.right, keyCode) then
		pressed.tapX = 1
	elseif contains(keys.left, keyCode) then
		pressed.tapX = -1
	end
end

-- Cette méthode permet de retenir les appuis sur saut, bas, attaque, saisie, bouclier et les impulsions de direction lorsque
-- le client démarre, pour les servir au prochain tick de simulation même s'ils sont très courts ; les appuis pris
-- par l'interface (chat) sont ignorés.
function InputReader.start()
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		-- Seuls le clavier et la manette lue par ce module comptent : pas une seconde manette
		local source = input.UserInputType
		if gameProcessed or blocked or releasing or (source ~= Enum.UserInputType.Keyboard and source ~= GAMEPAD) then
			return
		end
		local keyCode = input.KeyCode
		noteTap(keyCode, source == Enum.UserInputType.Keyboard)
		if contains(KEYBOARD_KEYS.jump, keyCode) or contains(GAMEPAD_BUTTONS.jump, keyCode) then
			pressed.jump = true
		elseif contains(KEYBOARD_KEYS.down, keyCode) or contains(GAMEPAD_BUTTONS.down, keyCode) then
			pressed.down = true
		elseif contains(KEYBOARD_KEYS.attack, keyCode) or contains(GAMEPAD_BUTTONS.attack, keyCode) then
			pressed.attack = true
		elseif contains(KEYBOARD_KEYS.grab, keyCode) or contains(GAMEPAD_BUTTONS.grab, keyCode) then
			pressed.grab = true
		elseif contains(KEYBOARD_KEYS.special, keyCode) or contains(GAMEPAD_BUTTONS.special, keyCode) then
			pressed.special = true
		elseif contains(KEYBOARD_KEYS.shield, keyCode) or contains(GAMEPAD_BUTTONS.shield, keyCode) then
			pressed.shield = true
		end
	end)
end

-- Cette méthode permet de lire les entrées du joueur lorsqu'un tick de simulation va être calculé ; les appuis
-- retenus sont consommés. Rien n'est lu pendant la saisie d'un texte (chat) ni pendant qu'un écran ou un panneau a les touches.
function InputReader.read(): Input
	local jumpPressed, downPressed, attackPressed, grabPressed =
		pressed.jump, pressed.down, pressed.attack, pressed.grab
	local specialPressed, shieldTapped = pressed.special, pressed.shield
	local tapX, tapUp, tapDown, side = pressed.tapX, pressed.tapUp, pressed.tapDown, pressed.side
	InputReader.clear()
	readCount += 1
	releasing = releasing and anyCombatButtonDown()
	if blocked or releasing or UserInputService:GetFocusedTextBox() then
		stickWasDown = false
		return {
			moveX = 0,
			run = false,
			jump = false,
			down = false,
			up = false,
			attack = false,
			attackPressed = false,
			special = false,
			specialPressed = false,
			shield = false,
			grab = false,
			grabPressed = false,
		}
	end

	local stickX, stickY = readStick(Enum.KeyCode.Thumbstick1)
	-- Coup sec d'une direction, avant que le stick droit n'ajoute ses impulsions : lui ne déplace pas. Espace n'est pas une direction
	local tapY = if tapUp then 1 elseif tapDown then -1 else 0
	local nudge = Nudge.fromStick(nudgeStick, stickX, stickY)
		or Nudge.fromKeys(tapX, tapY, heldAxis("right", "left"), heldAxis("up", "down"))
	local stickDown = stickY < -InputConfig.STICK_DOWN_THRESHOLD
	if stickDown and not stickWasDown then
		downPressed = true
	end
	stickWasDown = stickDown

	-- Stick gauche donné d'un coup : impulsion, comme une touche fraîchement pressée
	local flickX, flickY
	flickX, stickNeutralX, stickFlickedX = flicked(stickX, stickNeutralX, stickFlickedX)
	flickY, stickNeutralY, stickFlickedY = flicked(stickY, stickNeutralY, stickFlickedY)
	if flickY and stickY > 0 then
		tapUp = true
	elseif flickY then
		tapDown = true
	elseif flickX then
		tapX = math.sign(stickX)
	end

	-- Stick droit : sorti de la zone morte, il attaque dans sa direction (impulsion dirigée) ; tenu, il charge
	local aimX, aimY = readStick(Enum.KeyCode.Thumbstick2)
	local aimOut = math.max(math.abs(aimX), math.abs(aimY)) >= InputConfig.AIM_STICK_THRESHOLD
	local aimHeld = math.max(math.abs(aimX), math.abs(aimY)) >= InputConfig.STICK_DEADZONE
	local aim = false
	if aimOut and not aimWasOut then
		aim, attackPressed = true, true
		if math.abs(aimY) > math.abs(aimX) then
			tapUp, tapDown, tapX = aimY > 0, aimY < 0, 0
		else
			tapUp, tapDown, tapX = false, false, math.sign(aimX)
		end
	end
	aimWasOut = aimOut or (aimWasOut and aimHeld)

	-- Clavier et croix : une touche vaut le stick à fond, la touche de marche tenue interdit de courir ; sinon le stick, dont
	-- la simulation lit l'inclinaison telle quelle
	local keyDirection, heldX = KeyDirection.read(sideKeys, isHeld("left"), isHeld("right"), side)
	local walking = anyKeyDown(KEYBOARD_KEYS.walk)
	local moveX, run = if math.abs(stickX) < InputConfig.STICK_DEADZONE then 0 else stickX, true
	if keyDirection ~= 0 then
		moveX, run = keyDirection, not walking
	elseif moveX ~= 0 then
		heldX = 0
	end

	return {
		moveX = moveX,
		run = run,
		heldX = if walking then 0 else heldX,
		jump = anyKeyDown(KEYBOARD_KEYS.jump) or anyButtonDown(GAMEPAD_BUTTONS.jump),
		down = anyKeyDown(KEYBOARD_KEYS.down) or anyButtonDown(GAMEPAD_BUTTONS.down) or stickDown,
		jumpPressed = jumpPressed,
		downPressed = downPressed,
		up = anyKeyDown(KEYBOARD_KEYS.up)
			or anyButtonDown(GAMEPAD_BUTTONS.up)
			or stickY > InputConfig.STICK_UP_THRESHOLD,
		attack = anyKeyDown(KEYBOARD_KEYS.attack) or anyButtonDown(GAMEPAD_BUTTONS.attack) or aimHeld,
		attackPressed = attackPressed,
		special = anyKeyDown(KEYBOARD_KEYS.special) or anyButtonDown(GAMEPAD_BUTTONS.special),
		specialPressed = specialPressed,
		shield = anyKeyDown(KEYBOARD_KEYS.shield) or anyButtonDown(GAMEPAD_BUTTONS.shield),
		shieldTapped = shieldTapped,
		grab = anyKeyDown(KEYBOARD_KEYS.grab) or anyButtonDown(GAMEPAD_BUTTONS.grab),
		grabPressed = grabPressed,
		tapX = tapX,
		tapUp = tapUp,
		tapDown = tapDown,
		aim = aim,
		nudge = nudge,
	}
end

return InputReader
