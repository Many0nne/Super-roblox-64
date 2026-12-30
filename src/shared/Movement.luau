-- Simulation du déplacement d'un combattant en fonctions pures : état + entrées + stats du personnage + table du
-- stage -> nouvel état, un tick (1/60 s) à la fois. Aucun accès à workspace ni raycast : les collisions sont
-- calculées sur les rectangles du stage. Rejouable à l'identique par le client, le serveur et les tests Lune.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Ejection = require(ReplicatedStorage.Shared.Combat.Ejection)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)

type Stats = CharacterTypes.MovementStats
type Stage = StageTypes.Stage

-- Entrées d'un tick. `moveX` : direction horizontale de -1 à 1 (son amplitude dose la marche et le contrôle aérien) ;
-- `run` : course plutôt que marche ; `jump` et `down` : touches tenues. `jumpPressed` et `downPressed` signalent un
-- nouvel appui depuis le tick précédent : sans eux, l'appui est déduit du passage de relâché à tenu.
-- Au sol, `moveX` est le stick de la référence rapporté à 1 (80 unités) : ses seuils sont dans MovementConfig.STICK ; `run`
-- faux (touche de marche) interdit départ et course. `heldX` : côté encore tenu pour tenu à fond alors que sa touche vient
-- d'être relâchée (clavier, Shared.KeyDirection). `locked` : le combat l'occupe, il glisse sans rien commander.
-- `prepared` : l'appelant a déjà lu le stick et fait avancer l'état au sol (Movement.readStick, Movement.advance).
export type Input = {
	moveX: number,
	run: boolean,
	jump: boolean,
	down: boolean,
	jumpPressed: boolean?,
	downPressed: boolean?,
	heldX: number?,
	locked: boolean?,
	prepared: boolean?,
}

-- État d'un combattant. `x`, `y` : position des pieds dans le plan ; `facing` : 1 vers +X, -1 vers -X ;
-- `platform` : index dans stage.platforms du bloc qui le porte ; `name` : état nommé (Movement.States).
export type State = {
	x: number,
	y: number,
	vx: number,
	vy: number,
	-- Poussée d'une éjection (issue #112) : elle s'ajoute à sa vitesse et s'use à part (0 : aucune)
	pushX: number,
	pushY: number,
	facing: number,
	grounded: boolean,
	platform: number?,
	airJumpsLeft: number,
	name: string,
	ticksInState: number,
	-- Ticks restants avant l'impulsion du saut (0 : pas de saut en préparation)
	jumpSquat: number,
	-- Ticks pendant lesquels un appui sur saut reste à servir
	jumpBuffer: number,
	-- Ticks restants de l'état « atterrissage », qui bloque toute action
	landing: number,
	-- Ce qu'il fait au sol (Idle, Walk, Dash, Turn, Run, TurnRun ou Skid) et tick dans cet état (1 : le premier)
	ground: string,
	groundTick: number,
	-- Départ : lancé de l'arrêt, pas par un demi-tour. Demi-tour : commandé d'un coup sec, un départ le suit. Freinage : né de
	-- la course, il peut encore devenir un demi-tour
	groundFlag: boolean,
	-- Côté où penche le stick (0 : relâché ; nil : pas encore lu) et ticks depuis qu'il y est : un départ demande un coup sec
	stickSide: number?,
	stickTicks: number,
	-- Montée d'un saut du sol que relâcher la touche peut encore écourter
	jumpCut: boolean,
	-- Hauteur des pieds au décollage du dernier saut du sol
	jumpStartY: number,
	-- Montée d'un saut en l'air (pour nommer l'état)
	airJumping: boolean,
	fastFalling: boolean,
	-- Bas appuyé en l'air et toujours tenu : la chute rapide part dès que le personnage descend
	fastFallArmed: boolean,
	-- Plateforme traversable que l'on est en train de descendre : elle ne retient plus tant que les pieds sont dedans
	dropPlatform: number?,
	-- Touches tenues au tick précédent
	jumpHeld: boolean,
	downHeld: boolean,
}

local Movement = {}

-- États nommés, exposés aux animations : repos, marche, départ de course, demi-tour, course, demi-tour de course, freinage
-- de course, préparation du saut, montée d'un saut du sol, montée d'un saut en l'air, chute, chute rapide, atterrissage.
Movement.States = table.freeze({
	Idle = "Idle",
	Walk = "Walk",
	Dash = "Dash",
	Turn = "Turn",
	Run = "Run",
	TurnRun = "TurnRun",
	Skid = "Skid",
	JumpSquat = "JumpSquat",
	Jump = "Jump",
	AirJump = "AirJump",
	Fall = "Fall",
	FastFall = "FastFall",
	Land = "Land",
})
local States = Movement.States

-- Tolérance (studs) des comparaisons de contact : un corps posé contre un bord y est à un arrondi près
local EPSILON = 1e-6
local STICK = MovementConfig.STICK
-- Valeur de `stickTicks` quand le stick n'a plus rien d'un coup sec
local STICK_OLD = 254

-- Cette méthode permet de rapprocher une valeur de sa cible d'au plus maxDelta, sans la dépasser, lorsqu'une
-- vitesse accélère ou freine.
local function approach(value: number, target: number, maxDelta: number): number
	if value < target then
		return math.min(value + maxDelta, target)
	end
	return math.max(value - maxDelta, target)
end

-- Cette méthode permet de réduire une direction analogique à son sens (-1, 0 ou 1) lorsque seul le côté compte.
local function directionOf(moveX: number): number
	if moveX > 0 then
		return 1
	elseif moveX < 0 then
		return -1
	end
	return 0
end

-- Cette méthode permet de trouver le bloc qui porte un corps (pieds sur le dessus, boîte au-dessus du bloc)
-- lorsqu'un combattant apparaît ou quitte le bloc sur lequel il marchait ; retourne son index, ou nil dans le vide.
local function findSupport(stage: Stage, x: number, y: number, halfWidth: number): number?
	for index, platform in stage.platforms do
		local rect = platform.rect
		if math.abs(y - rect.top) <= EPSILON and x + halfWidth >= rect.left and x - halfWidth <= rect.right then
			return index
		end
	end
	return nil
end

-- Cette méthode permet de changer ce qu'un combattant fait au sol lorsqu'une règle le décide ; ce tick en est le premier.
local function setGround(s: State, name: string, flag: boolean?)
	s.ground = name
	s.groundTick = 1
	s.groundFlag = flag == true
end

-- Cette méthode permet de faire quitter le sol à un combattant lorsqu'il saute, descend d'une plateforme ou
-- marche dans le vide : ce qui était en cours au sol (préparation du saut, atterrissage) est abandonné.
local function leaveGround(s: State)
	s.grounded = false
	s.platform = nil
	s.jumpSquat = 0
	s.landing = 0
	setGround(s, States.Idle)
end

-- Cette méthode permet de donner l'impulsion du saut lorsque sa préparation se termine : saut haut si la touche
-- est encore tenue (relâcher pendant la montée l'écourtera), saut court sinon. L'élan est gardé, ou remplacé par la
-- vitesse de saut dans la direction tenue si le personnage en a une.
local function launch(s: State, input: Input, stats: Stats)
	s.vy = if input.jump then stats.jumpSpeed else stats.shortHopSpeed
	s.jumpCut = input.jump
	s.jumpStartY = s.y
	if stats.jumpDriftSpeed > 0 then
		s.vx = stats.jumpDriftSpeed * math.clamp(input.moveX, -1, 1)
	end
	-- Un second appui pendant la préparation ne déclenche pas le saut en l'air dès le décollage
	s.jumpBuffer = 0
	leaveGround(s)
end

-- Cette méthode permet de lancer la préparation d'un saut lorsqu'un appui est servi au sol : ce qu'il faisait s'arrête et le
-- regard ne change plus. Pendant un demi-tour qui ne l'a pas encore retourné, il saute donc en arrière.
local function prepareJump(s: State, input: Input, stats: Stats)
	setGround(s, States.Idle)
	if stats.jumpSquatTicks > 0 then
		s.jumpSquat = stats.jumpSquatTicks
	else
		launch(s, input, stats)
	end
end

-- Cette méthode permet de traiter les actions d'un combattant au sol lorsqu'un tick commence : descendre de la
-- plateforme traversable (bas), préparer un saut puis décoller. Rien tant que l'atterrissage le bloque.
local function groundControls(s: State, input: Input, stats: Stats, stage: Stage, downPressed: boolean)
	if s.jumpSquat > 0 then
		s.jumpSquat -= 1
		if s.jumpSquat == 0 then
			launch(s, input, stats)
		end
		return
	elseif s.landing > 0 then
		return
	end
	if downPressed and stage.platforms[s.platform :: number].passThrough then
		s.dropPlatform = s.platform
		s.vy = 0
		leaveGround(s)
	elseif s.jumpBuffer > 0 and not input.locked then
		s.jumpBuffer = 0
		prepareJump(s, input, stats)
	end
end

-- Cette méthode permet de lancer un départ de course vers un côté lorsqu'un coup sec le demande : pleine vitesse aussitôt, même
-- si l'élan contraire n'est pas perdu. Le coup sec est consommé.
local function beginDash(s: State, side: number, stats: Stats, fresh: boolean)
	setGround(s, States.Dash, fresh)
	s.facing = side
	s.vx = side * stats.dashSpeed
	s.stickTicks = STICK_OLD
end

-- Cette méthode permet de changer d'état au sol lorsque la direction tenue le demande : départ, demi-tour, course, demi-tour de
-- course, freinage, marche. Chaque état n'a que ses propres sorties (docs/movement.md, « Déplacement au sol »).
local function steer(s: State, input: Input, stats: Stats)
	local side = directionOf(input.moveX)
	local ahead = input.moveX * s.facing
	local tapped = input.run and math.abs(input.moveX) >= STICK.DASH and s.stickTicks < STICK.TAP_TICKS
	local running = input.run and math.abs(input.moveX) >= STICK.RUN
	local ground, tick = s.ground, s.groundTick
	if ground == States.Dash then
		-- Lancé de l'arrêt, ses premiers ticks ne se retournent pas ; à la fin, il peut aussi repartir du même côté
		local early = s.groundFlag and tick <= stats.dashFirmTicks
		if tapped and ((ahead < 0 and not early) or tick > stats.dashActionTicks) then
			if ahead < 0 then
				setGround(s, States.Turn, true)
			else
				beginDash(s, side, stats, true)
			end
		elseif tick == stats.dashTicks and running and ahead > 0 then
			setGround(s, States.Run)
		end
	elseif ground == States.Turn then
		local turned = tick >= stats.turnFlipTick
		local target = if turned then s.facing else -s.facing
		if tapped and side == target then
			s.groundFlag = true
		end
		local held = (input.run and input.moveX * target >= STICK.DASH) or input.heldX == target
		if tick == stats.turnFlipTick and s.groundFlag and held then
			beginDash(s, target, stats, false)
		end
	elseif ground == States.Run then
		if ahead <= -STICK.TURN_RUN then
			setGround(s, States.TurnRun)
		elseif not running then
			setGround(s, States.Skid, true)
		end
	elseif ground == States.TurnRun then
		if tick >= stats.turnRunFlipTick and not running then
			setGround(s, States.Skid)
			s.vx = math.clamp(s.vx, -stats.runSpeed, stats.runSpeed)
		end
	elseif ground == States.Skid then
		if s.groundFlag and tick <= stats.brakeTurnTick and ahead <= -STICK.TURN_RUN then
			setGround(s, States.TurnRun)
		end
	elseif tapped then
		if ahead < 0 then
			setGround(s, States.Turn, true)
		else
			beginDash(s, side, stats, true)
		end
	elseif ground == States.Walk then
		-- Le demi-tour attend le tick suivant, une fois au repos
		if ahead < STICK.WALK then
			setGround(s, States.Idle)
		end
	elseif ahead <= -STICK.TURN then
		setGround(s, States.Turn)
	elseif ahead >= STICK.WALK then
		setGround(s, States.Walk)
	end
end

-- Cette méthode permet de traiter les actions d'un combattant en l'air lorsqu'un tick commence : saut en l'air
-- (avec changement de direction, sans demi-tour), saut écourté quand la touche est relâchée, chute rapide.
local function airControls(s: State, input: Input, stats: Stats, downPressed: boolean)
	if s.jumpBuffer > 0 and s.airJumpsLeft > 0 then
		s.jumpBuffer = 0
		s.airJumpsLeft -= 1
		s.vy = stats.airJumpSpeed
		s.airJumping = true
		s.jumpCut = false
		s.fastFalling = false
		s.fastFallArmed = false
		-- Le saut en l'air permet de repartir dans la direction tenue, à la vitesse que dose l'inclinaison, sans
		-- ralentir un élan plus fort ; à contresens, l'élan contraire est toujours annulé
		local direction = directionOf(input.moveX)
		local relaunch = stats.airJumpRelaunchSpeed * math.min(1, math.abs(input.moveX))
		-- Personnage dont les sauts ne gardent pas l'élan (jumpDriftSpeed) : la direction tenue donne toute la vitesse
		if stats.jumpDriftSpeed > 0 or (direction ~= 0 and s.vx * direction < relaunch) then
			s.vx = direction * relaunch
		end
	end

	if s.jumpCut and not input.jump then
		s.jumpCut = false
		-- Relâché tôt : on reprend la vitesse qu'aurait un saut court à cette hauteur, le sommet est donc celui du
		-- saut court quelle que soit la durée de l'appui bref. Relâché plus haut : il reste un petit élan.
		local risen = s.y - s.jumpStartY
		local shortHop = math.sqrt(math.max(stats.shortHopSpeed ^ 2 - 2 * stats.gravity * risen, 0))
		s.vy = math.min(s.vy, math.max(shortHop, stats.jumpReleaseSpeed))
	end

	-- La chute rapide demande un appui fait en l'air : le bas qui a fait descendre d'une plateforme, encore tenu,
	-- ne la déclenche pas
	if downPressed then
		s.fastFallArmed = true
	elseif not input.down then
		s.fastFallArmed = false
	end
end

-- Cette méthode permet de donner l'avance (studs) d'un demi-tour de course à une image de son animation : il glisse jusqu'à
-- turnRunPeak, puis revient d'où il est parti. C'est elle qui donne la vitesse, comme dans la référence.
local function turnRunOffset(stats: Stats, frame: number): number
	local peak, last = stats.turnRunPeak, stats.turnRunTicks - 1
	local u = if frame <= peak then frame / peak else (last - frame) / (last - peak)
	u = math.clamp(u, 0, 1)
	return stats.turnRunDistance * u * u * (3 - 2 * u)
end

-- Cette méthode permet de calculer la vitesse horizontale d'un tick lorsque le combattant est au sol : chaque état a la sienne
-- (départ tenu puis freiné, course constante, demi-tour de course mené par l'animation), les autres freinent.
local function groundVelocity(s: State, input: Input, stats: Stats, dt: number)
	local ground, tick = s.ground, s.groundTick
	if s.jumpSquat > 0 then
		s.vx = approach(s.vx, 0, stats.jumpSquatDeceleration * dt)
	elseif ground == States.Walk then
		local speed = s.vx * s.facing
		local target = stats.walkSpeed * math.min(1, math.abs(input.moveX))
		s.vx = s.facing * (if speed < target then target else approach(speed, target, stats.walkDeceleration * dt))
	elseif ground == States.Dash then
		if tick > stats.dashHoldTicks then
			s.vx = approach(s.vx, 0, stats.dashDeceleration * dt)
		end
	elseif ground == States.Run then
		s.vx = s.facing * stats.runSpeed
	elseif ground == States.TurnRun then
		local side = if tick >= stats.turnRunFlipTick then -s.facing else s.facing
		s.vx = if tick < 2 then 0 else side * (turnRunOffset(stats, tick - 1) - turnRunOffset(stats, tick - 2)) / dt
	elseif ground == States.Skid then
		s.vx = approach(s.vx, 0, stats.brakeDeceleration * dt)
	else
		s.vx = approach(s.vx, 0, stats.groundDeceleration * dt)
	end
end

-- Cette méthode permet de calculer la vitesse horizontale d'un tick lorsque le combattant est en l'air : contrôle
-- limité vers airMaxSpeed, et freinage doux (jamais de coupure) de l'élan qui dépasse cette vitesse.
local function airVelocity(s: State, input: Input, stats: Stats, dt: number)
	local direction = directionOf(input.moveX)
	if direction == 0 then
		s.vx = approach(s.vx, 0, stats.airDeceleration * dt)
		return
	end
	local target = direction * stats.airMaxSpeed * math.min(1, math.abs(input.moveX))
	local rate = if s.vx * direction > math.abs(target) then stats.airDeceleration else stats.airAcceleration
	s.vx = approach(s.vx, target, rate * dt)
end

-- Cette méthode permet de déplacer le corps en x lorsque la vitesse du tick est connue : les côtés des blocs pleins
-- l'arrêtent (test balayé : il n'est jamais repoussé de plus que son déplacement), les plateformes traversables non.
local function moveHorizontally(s: State, stats: Stats, stage: Stage, dt: number)
	local halfWidth = stats.bodyHalfWidth
	local newX = s.x + s.vx * dt
	local feet, head = s.y, s.y + stats.bodyHeight
	for _, platform in stage.platforms do
		local rect = platform.rect
		if not platform.passThrough and feet < rect.top - EPSILON and head > rect.bottom + EPSILON then
			if s.vx > 0 and s.x + halfWidth <= rect.left + EPSILON and newX + halfWidth > rect.left then
				newX = rect.left - halfWidth
				s.vx = 0
			elseif s.vx < 0 and s.x - halfWidth >= rect.right - EPSILON and newX - halfWidth < rect.right then
				newX = rect.right + halfWidth
				s.vx = 0
			end
		end
	end
	s.x = newX
end

-- Cette méthode permet d'arrêter un combattant au bord de son bloc lorsque son état ne l'en fait pas tomber : repos, marche,
-- freinage, atterrissage et fin d'un départ, tourné vers le vide sans y pousser à fond. Départ, demi-tours et course tombent.
-- Son élan s'arrête, pas la poussée d'une éjection.
local function stopAtEdge(s: State, fromX: number, input: Input, stats: Stats, stage: Stage)
	local ground = s.ground
	local holds = ground == States.Idle
		or ground == States.Walk
		or ground == States.Skid
		or (ground == States.Dash and s.groundTick >= stats.dashTicks)
	if input.locked or s.jumpSquat > 0 or not holds or input.moveX * s.facing >= STICK.EDGE then
		return
	end
	local rect = stage.platforms[s.platform :: number].rect
	local edge = if s.facing > 0 then rect.right else rect.left
	local over = (fromX - edge) * s.facing
	-- Déjà arrêté sur le bord, la poussée d'une éjection qui l'entraîne encore l'en fait tomber
	if over >= -EPSILON and s.pushX * s.facing > 0 then
		return
	end
	-- Déjà à cheval sur le bord (il s'y est posé) : il reste où il est
	local limit = if over > 0 then fromX else edge
	if (s.x - limit) * s.facing <= EPSILON or findSupport(stage, s.x, s.y, 0) then
		return
	end
	s.x = limit
	s.vx = 0
	setGround(s, States.Idle)
end

-- Cette méthode permet de poser un combattant sur un bloc lorsque sa descente en croise le dessus : vitesse
-- verticale annulée, sauts en l'air rechargés, état « atterrissage » lancé.
local function land(s: State, stats: Stats, stage: Stage, index: number)
	s.y = stage.platforms[index].rect.top
	s.vy = 0
	s.grounded = true
	s.platform = index
	s.airJumpsLeft = stats.airJumps
	-- Posé en chute rapide, il est bloqué plus longtemps
	s.landing = if s.fastFalling then stats.fastLandingTicks else stats.landingTicks
	s.jumpCut = false
	s.airJumping = false
	s.fastFalling = false
	s.fastFallArmed = false
	s.dropPlatform = nil
end

-- Cette méthode permet de déplacer le corps en y lorsqu'il est en l'air : en descente il se pose sur le plus haut
-- dessus de bloc croisé, en montée seul le dessous d'un bloc plein l'arrête.
local function moveVertically(s: State, stats: Stats, stage: Stage, dt: number)
	local halfWidth = stats.bodyHalfWidth
	local newY = s.y + s.vy * dt

	-- Descente : blocs pleins et plateformes traversables retiennent, sauf celle dont on est en train de descendre
	if s.vy <= 0 then
		local landing: number? = nil
		for index, platform in stage.platforms do
			local rect = platform.rect
			local over = s.x + halfWidth >= rect.left and s.x - halfWidth <= rect.right
			-- Les pieds étaient au-dessus (ou posés) avant le tick, et arrivent au niveau du dessus ou plus bas
			if over and index ~= s.dropPlatform and s.y >= rect.top - EPSILON and newY <= rect.top then
				if landing == nil or rect.top > stage.platforms[landing].rect.top then
					landing = index
				end
			end
		end
		if landing then
			land(s, stats, stage, landing)
			return
		end
	else
		local height = stats.bodyHeight
		for _, platform in stage.platforms do
			local rect = platform.rect
			local under = s.x + halfWidth > rect.left + EPSILON and s.x - halfWidth < rect.right - EPSILON
			if not platform.passThrough and under and s.y + height <= rect.bottom + EPSILON then
				if newY + height > rect.bottom then
					newY = rect.bottom - height
					s.vy = 0
				end
			end
		end
	end

	s.y = newY
	local dropping = s.dropPlatform
	if dropping and newY < stage.platforms[dropping].rect.top - EPSILON then
		s.dropPlatform = nil
	end
end

-- Cette méthode permet de déplacer le corps en x lorsqu'une poussée s'ajoute à sa vitesse : un mur arrête les deux, sauf une
-- vitesse qui l'en éloigne.
local function pushHorizontally(s: State, stats: Stats, stage: Stage, dt: number)
	local own = s.vx
	local total = own + s.pushX
	s.vx = total
	moveHorizontally(s, stats, stage, dt)
	if s.vx == total then
		s.vx = own
	else
		s.vx = if own * total > 0 then 0 else own
		s.pushX = 0
	end
end

-- Cette méthode permet de déplacer le corps en y lorsqu'une poussée s'ajoute à sa vitesse : un plafond annule la montée, et du
-- sol touché il ne reste que la poussée horizontale.
local function pushVertically(s: State, stats: Stats, stage: Stage, dt: number)
	local own = s.vy
	local total = own + s.pushY
	s.vy = total
	moveVertically(s, stats, stage, dt)
	if s.grounded then
		s.pushX, s.pushY = Ejection.landed(s.pushX), 0
	elseif s.vy == total then
		s.vy = own
	else
		s.vy = math.min(own, 0)
		s.pushY = 0
	end
end

-- Cette méthode permet de nommer l'état d'un combattant lorsqu'un tick se termine, à partir de sa situation
-- (au sol ou en l'air, vitesse verticale) et de ce qu'il fait au sol.
local function nameState(s: State): string
	if not s.grounded then
		if s.fastFalling then
			return States.FastFall
		elseif s.vy > 0 then
			return if s.airJumping then States.AirJump else States.Jump
		end
		return States.Fall
	elseif s.jumpSquat > 0 then
		return States.JumpSquat
	elseif s.landing > 0 then
		return States.Land
	end
	return s.ground
end

-- Cette méthode permet de suivre le stick lorsqu'un tick commence : côté où il penche et ticks depuis qu'il y est (coup sec). À
-- appeler à chaque tick, même occupé ou figé : une direction déjà tenue ne redevient pas un coup sec. Retourne un nouvel état.
function Movement.readStick(state: State, input: Input): State
	local s = table.clone(state)
	local side = if math.abs(input.moveX) >= STICK.TURN then directionOf(input.moveX) else 0
	-- Première lecture (nil) : une direction déjà tenue à l'apparition n'est pas un coup sec
	if side == 0 or state.stickSide == nil then
		s.stickTicks = STICK_OLD
	else
		s.stickTicks = if side == state.stickSide then math.min(state.stickTicks + 1, STICK_OLD) else 1
	end
	s.stickSide = side
	return s
end

-- Cette méthode permet de faire avancer d'un tick ce qu'un combattant fait au sol, avant de lire ses commandes : fin d'un état,
-- regard qui se retourne, atterrissage qui s'écoule. Retourne un nouvel état.
function Movement.advance(state: State, stats: Stats): State
	local s = table.clone(state)
	s.landing = math.max(s.landing - 1, 0)
	s.groundTick += 1
	local ground, tick = s.ground, s.groundTick
	if ground == States.Dash and tick >= stats.dashEndTick then
		s.vx *= stats.dashCarry
		setGround(s, States.Idle)
	elseif ground == States.Turn then
		if tick == stats.turnFlipTick then
			s.facing = -s.facing
		elseif tick >= stats.turnTicks then
			setGround(s, States.Idle)
		end
	elseif ground == States.TurnRun then
		if tick == stats.turnRunFlipTick then
			s.facing = -s.facing
		elseif tick >= stats.turnRunTicks then
			setGround(s, States.Run)
			s.vx = s.facing * stats.runSpeed
		end
	elseif ground == States.Skid and tick >= stats.brakeTicks then
		setGround(s, States.Idle)
	end
	return s
end

-- Cette méthode permet de donner le regard à afficher lorsqu'un demi-tour est en cours : le pivot commence un peu avant que le
-- regard ne se retourne, pour finir avec lui et ne pas montrer un corps qui repart à reculons.
function Movement.shownFacing(state: State, stats: Stats): number
	local flip = if state.ground == States.Turn
		then stats.turnFlipTick
		elseif state.ground == States.TurnRun then stats.turnRunFlipTick
		else nil
	if flip and state.groundTick < flip and state.groundTick >= flip - MovementConfig.TURN_LEAD_TICKS then
		return -state.facing
	end
	return state.facing
end

-- Cette méthode permet de créer l'état d'un combattant immobile lorsqu'il apparaît : posé sur le bloc qui se
-- trouve sous ses pieds, ou en chute s'il n'y en a pas. Les touches déjà tenues ne déclenchent rien.
function Movement.newState(x: number, y: number, facing: number, stats: Stats, stage: Stage): State
	local platform = findSupport(stage, x, y, stats.bodyHalfWidth)
	return {
		x = x,
		y = y,
		vx = 0,
		vy = 0,
		pushX = 0,
		pushY = 0,
		facing = if facing < 0 then -1 else 1,
		grounded = platform ~= nil,
		platform = platform,
		airJumpsLeft = stats.airJumps,
		name = if platform then States.Idle else States.Fall,
		ticksInState = 0,
		jumpSquat = 0,
		jumpBuffer = 0,
		landing = 0,
		ground = States.Idle,
		groundTick = 1,
		groundFlag = false,
		stickSide = nil,
		stickTicks = STICK_OLD,
		jumpCut = false,
		jumpStartY = y,
		airJumping = false,
		fastFalling = false,
		fastFallArmed = false,
		dropPlatform = nil,
		jumpHeld = true,
		downHeld = true,
	}
end

-- Cette méthode permet d'avancer un combattant d'un tick (MovementConfig.TICK_DURATION) lorsque ses entrées sont
-- connues ; elle retourne un nouvel état sans modifier celui qu'elle reçoit.
function Movement.step(state: State, input: Input, stats: Stats, stage: Stage): State
	local dt = MovementConfig.TICK_DURATION
	local s = if input.prepared then table.clone(state) else Movement.readStick(state, input)
	if s.grounded then
		if input.locked then
			-- Occupé par le combat : ce qu'il faisait au sol est fini
			s.landing = math.max(s.landing - 1, 0)
			setGround(s, States.Idle)
		elseif not input.prepared then
			s = Movement.advance(s, stats)
		end
	end

	-- Appuis : ceux que signalent les entrées quand elles les donnent (un appui pris par l'interface n'en est pas
	-- un, même si la touche est tenue), sinon le passage de relâché à tenu
	local jumpPressed = input.jump and not state.jumpHeld
	if input.jumpPressed ~= nil then
		jumpPressed = input.jumpPressed
	end
	local downPressed = input.down and not state.downHeld
	if input.downPressed ~= nil then
		downPressed = input.downPressed
	end
	s.jumpHeld = input.jump
	s.downHeld = input.down
	if jumpPressed then
		s.jumpBuffer = MovementConfig.JUMP_BUFFER_TICKS
	end

	if s.grounded then
		groundControls(s, input, stats, stage, downPressed)
	else
		airControls(s, input, stats, downPressed)
	end

	if s.grounded then
		-- Le regard ne change qu'au sol, et plus dès que le saut se prépare
		if s.jumpSquat == 0 and s.landing == 0 and not input.locked then
			steer(s, input, stats)
		end
		groundVelocity(s, input, stats, dt)
	else
		airVelocity(s, input, stats, dt)
		if not s.fastFalling then
			s.vy = math.max(s.vy - stats.gravity * dt, -stats.maxFallSpeed)
			-- Bas appuyé en l'air et tenu : la chute rapide part au tick où la descente commence
			s.fastFalling = s.fastFallArmed and s.vy <= 0
		end
		if s.fastFalling then
			s.vy = -stats.fastFallSpeed
		end
		if s.vy <= 0 then
			s.jumpCut = false
			s.airJumping = false
		end
	end

	-- Poussée d'une éjection : usée, puis ajoutée au déplacement du tick
	local pushed = s.pushX ~= 0 or s.pushY ~= 0
	if pushed then
		s.pushX, s.pushY = Ejection.wear(s.pushX, s.pushY, s.grounded)
		pushHorizontally(s, stats, stage, dt)
	else
		moveHorizontally(s, stats, stage, dt)
	end
	if s.grounded then
		stopAtEdge(s, state.x, input, stats, stage)
		-- Le bloc ne porte plus le corps : on passe sur un bloc voisin de même hauteur, sinon on tombe (la chute
		-- commence au tick suivant, à vitesse verticale nulle)
		local rect = stage.platforms[s.platform :: number].rect
		if s.x - stats.bodyHalfWidth > rect.right or s.x + stats.bodyHalfWidth < rect.left then
			local support = findSupport(stage, s.x, s.y, stats.bodyHalfWidth)
			if support then
				s.platform = support
			elseif s.jumpSquat > 0 then
				-- Un saut en préparation part du bord au lieu d'être perdu
				launch(s, input, stats)
			else
				leaveGround(s)
			end
		end
	elseif pushed then
		pushVertically(s, stats, stage, dt)
	else
		moveVertically(s, stats, stage, dt)
	end

	-- Un appui fait juste avant le sol attend la fin de l'atterrissage qui le bloque
	if s.jumpBuffer > 0 and (s.landing == 0 or input.locked) then
		s.jumpBuffer -= 1
	end
	local name = nameState(s)
	local restarted = name == States.Dash and s.groundTick == 1
	s.ticksInState = if name == state.name and not restarted then state.ticksInState + 1 else 0
	s.name = name
	return s
end

-- Cette méthode permet d'arracher un combattant à ce qu'il faisait et de lui donner une vitesse (saut depuis le rebord, prise
-- lâchée) : il quitte le sol, et saut en cours, chute rapide, descente de plateforme et poussée sont abandonnés. Retourne
-- un nouvel état sans modifier celui qu'elle reçoit.
function Movement.launch(state: State, vx: number, vy: number): State
	local s = table.clone(state)
	leaveGround(s)
	s.vx = vx
	s.vy = vy
	s.pushX = 0
	s.pushY = 0
	s.jumpBuffer = 0
	s.jumpCut = false
	s.airJumping = false
	s.fastFalling = false
	s.fastFallArmed = false
	s.dropPlatform = nil
	return s
end

-- Cette méthode permet de donner une poussée à un combattant lorsqu'une éjection l'arrache à ce qu'il faisait :
-- son élan est effacé. `lifts` faux : trop faible pour le soulever, elle le fait glisser au sol.
function Movement.push(state: State, x: number, y: number, lifts: boolean): State
	local s = Movement.launch(state, 0, 0)
	s.pushX = x
	s.pushY = y
	if state.grounded and not lifts then
		s.grounded = true
		s.platform = state.platform
		s.pushY = 0
	end
	return s
end

-- Cette méthode permet de tourner un combattant en un tick lorsqu'un coup le frappe : le départ, le demi-tour ou le freinage en cours
-- est abandonné, sinon son regard affiché pourrait encore s'inverser.
function Movement.face(state: State, facing: number): State
	local s = table.clone(state)
	s.facing = facing
	setGround(s, States.Idle)
	return s
end

-- Cette méthode permet de déplacer un combattant d'un coup (studs) lorsqu'il se décale pendant un arrêt sur image : le stage
-- l'arrête, sa vitesse et ses sauts ne changent pas. `lands` : arrivé sur un bloc en descendant, il s'y pose. Retourne un nouvel
-- état, en l'air s'il quitte le bloc qui le portait.
function Movement.displace(state: State, dx: number, dy: number, stats: Stats, stage: Stage, lands: boolean?): State
	local dt = MovementConfig.TICK_DURATION
	local probe = table.clone(state)
	probe.vx, probe.vy = dx / dt, dy / dt
	moveHorizontally(probe, stats, stage, dt)
	if not state.grounded or dy > 0 then
		moveVertically(probe, stats, stage, dt)
	end
	local s = table.clone(state)
	s.x, s.y = probe.x, probe.y
	if s.grounded and findSupport(stage, s.x, s.y, stats.bodyHalfWidth) == nil then
		leaveGround(s)
	elseif lands and not s.grounded and probe.grounded then
		land(s, stats, stage, probe.platform :: number)
	end
	return s
end

-- Cette méthode permet de donner la vitesse réelle d'un combattant lorsqu'on l'affiche ou la mesure : la sienne et sa poussée.
function Movement.velocity(state: State): (number, number)
	return state.vx + state.pushX, state.vy + state.pushY
end

-- Cette méthode permet de donner la position affichée entre deux ticks lorsqu'une image est rendue : alpha vaut 0
-- sur l'état précédent et 1 sur l'état courant.
function Movement.interpolate(previous: State, current: State, alpha: number): (number, number)
	return previous.x + (current.x - previous.x) * alpha, previous.y + (current.y - previous.y) * alpha
end

return Movement
