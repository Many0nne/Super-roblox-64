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
export type Input = {
	moveX: number,
	run: boolean,
	jump: boolean,
	down: boolean,
	jumpPressed: boolean?,
	downPressed: boolean?,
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
	-- Ticks restants de l'état « atterrissage »
	landing: number,
	-- Ticks écoulés du départ de course en cours (0 : aucun)
	dash: number,
	-- Freinage retenu au relâchement d'un départ de course, jusqu'à l'arrêt ou une nouvelle direction (0 : aucun)
	releaseBraking: number,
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
	-- Ticks écoulés depuis un demi-tour au sol qu'un saut annulerait (plafonnés juste au-dessus de la fenêtre
	-- BACK_JUMP_TURN_TICKS : rien à annuler)
	turnTicks: number,
	-- Touches tenues au tick précédent
	jumpHeld: boolean,
	downHeld: boolean,
}

local Movement = {}

-- États nommés, exposés aux animations : repos, marche, course, freinage ou demi-tour, préparation du saut, montée
-- d'un saut du sol, montée d'un saut en l'air, chute, chute rapide, atterrissage.
Movement.States = table.freeze({
	Idle = "Idle",
	Walk = "Walk",
	Run = "Run",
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
-- Valeur de `turnTicks` quand aucun demi-tour n'est à annuler
local NO_TURN = MovementConfig.BACK_JUMP_TURN_TICKS + 1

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

-- Cette méthode permet de faire quitter le sol à un combattant lorsqu'il saute, descend d'une plateforme ou
-- marche dans le vide : ce qui était en cours au sol (préparation du saut, atterrissage) est abandonné.
local function leaveGround(s: State)
	s.grounded = false
	s.platform = nil
	s.jumpSquat = 0
	s.landing = 0
	s.dash = 0
	s.releaseBraking = 0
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

-- Cette méthode permet de tourner un combattant au sol vers la direction tenue, et de retenir ce demi-tour lorsqu'un
-- saut pressé juste après doit l'annuler (saut arrière) : fait à l'arrêt, en marchant ou dans le sens de l'élan, pas
-- contre l'élan d'une course. Revenir sur un demi-tour tout juste fait ne laisse rien à annuler.
local function turnOnGround(s: State, direction: number, stats: Stats)
	if direction == 0 or direction == s.facing then
		return
	end
	local undone = s.turnTicks < NO_TURN
	local againstRun = s.vx * direction < 0 and math.abs(s.vx) > stats.walkSpeed
	s.facing = direction
	s.turnTicks = if undone or againstRun then NO_TURN else 0
end

-- Cette méthode permet de lancer la préparation d'un saut lorsqu'un appui est servi au sol : un demi-tour fait juste
-- avant est annulé, le combattant saute alors en arrière.
local function prepareJump(s: State, input: Input, stats: Stats)
	if s.turnTicks < NO_TURN then
		s.facing = -s.facing
		s.turnTicks = NO_TURN
	end
	if stats.jumpSquatTicks > 0 then
		s.jumpSquat = stats.jumpSquatTicks
	else
		launch(s, input, stats)
	end
end

-- Cette méthode permet de traiter les actions d'un combattant au sol lorsqu'un tick commence : descendre de la
-- plateforme traversable (bas), préparer un saut puis décoller, écouler l'atterrissage.
local function groundControls(s: State, input: Input, stats: Stats, stage: Stage, downPressed: boolean)
	if s.landing > 0 then
		s.landing -= 1
	end
	local platform = stage.platforms[s.platform :: number]
	if downPressed and platform.passThrough and s.jumpSquat == 0 then
		s.dropPlatform = s.platform
		s.vy = 0
		leaveGround(s)
	elseif s.jumpSquat > 0 then
		s.jumpSquat -= 1
		if s.jumpSquat == 0 then
			launch(s, input, stats)
		end
	elseif s.jumpBuffer > 0 then
		s.jumpBuffer = 0
		s.landing = 0
		prepareJump(s, input, stats)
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

-- Cette méthode permet de jouer le départ de course lorsque la course est demandée depuis l'arrêt ou la marche :
-- pleine vitesse au premier tick, tenue, freinée, puis vitesse de course. Retourne vrai s'il a fixé la vitesse du tick ;
-- relâcher la direction, l'inverser ou préparer un saut l'interrompt.
local function dashVelocity(s: State, input: Input, stats: Stats, direction: number, dt: number): boolean
	local wanted = stats.dashSpeed > 0 and input.run and direction ~= 0 and s.jumpSquat == 0
	if not wanted or s.vx * direction < 0 then
		s.dash = 0
		return false
	end
	if s.dash == 0 then
		if math.abs(s.vx) > stats.walkSpeed then
			return false
		end
		s.dash = 1
		s.vx = direction * stats.dashSpeed
		return true
	end
	s.dash += 1
	if s.dash >= stats.dashTicks then
		s.dash = 0
		s.vx = direction * stats.runSpeed
	elseif s.dash > stats.dashHoldTicks then
		s.vx = approach(s.vx, 0, stats.dashDeceleration * dt)
	end
	return true
end

-- Cette méthode permet de donner le freinage d'un départ de course relâché après `held` ticks : plein tant que sa
-- vitesse est tenue, puis de plus en plus proche de la course lâchée (sans marche à la fin du départ).
local function dashReleaseBraking(stats: Stats, release: number, held: number): number
	local run = stats.groundDeceleration
	local progress = math.clamp((held - stats.dashHoldTicks) / (stats.dashTicks - stats.dashHoldTicks), 0, 1)
	return release * run / ((1 - progress) * run + progress * release)
end

-- Cette méthode permet de calculer la vitesse horizontale d'un tick lorsque le combattant est au sol : départ de
-- course, accélération vers la marche ou la course, freinage sans direction, freinage propre au demi-tour.
local function groundVelocity(s: State, input: Input, stats: Stats, dt: number)
	local direction = directionOf(input.moveX)
	-- Lu avant dashVelocity, qui remet le compteur à zéro en interrompant le départ
	local dashTick = s.dash
	if dashVelocity(s, input, stats, direction, dt) then
		s.releaseBraking = 0
		return
	end
	local release = stats.dashReleaseDeceleration or 0
	-- Marcher dans le sens d'un élan encore plus rapide que la marche n'est pas une nouvelle direction : un stick qui
	-- revient au centre passe par là
	local easing = direction ~= 0 and not input.run and s.vx * direction > 0 and math.abs(s.vx) > stats.walkSpeed
	if (direction ~= 0 and not easing) or s.jumpSquat > 0 or release <= 0 then
		s.releaseBraking = 0
	elseif dashTick > 0 and release ~= stats.groundDeceleration then
		s.releaseBraking = dashReleaseBraking(stats, release, dashTick)
	end
	-- Pendant la préparation du saut, le freinage est celui du décollage : il peut garder l'élan de la course, que
	-- la direction soit relâchée ou ramenée à la marche
	local braking = if s.jumpSquat > 0 then stats.jumpSquatDeceleration else stats.groundDeceleration
	if direction == 0 then
		s.vx = approach(s.vx, 0, (if s.releaseBraking > 0 then s.releaseBraking else braking) * dt)
		if s.vx == 0 then
			s.releaseBraking = 0
		end
		return
	end
	local speed = if input.run then stats.runSpeed else stats.walkSpeed * math.min(1, math.abs(input.moveX))
	local target = direction * speed
	local rate
	if s.vx * direction < 0 then
		rate = stats.turnDeceleration
	elseif math.abs(s.vx) > speed then
		rate = braking
	else
		rate = stats.groundAcceleration
	end
	s.vx = approach(s.vx, target, rate * dt)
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

-- Cette méthode permet de poser un combattant sur un bloc lorsque sa descente en croise le dessus : vitesse
-- verticale annulée, sauts en l'air rechargés, état « atterrissage » lancé.
local function land(s: State, stats: Stats, stage: Stage, index: number)
	s.y = stage.platforms[index].rect.top
	s.vy = 0
	s.grounded = true
	s.platform = index
	s.airJumpsLeft = stats.airJumps
	s.landing = stats.landingTicks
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
-- (au sol ou en l'air, vitesses) et de la direction tenue.
local function nameState(s: State, input: Input, stats: Stats): string
	if not s.grounded then
		if s.fastFalling then
			return States.FastFall
		elseif s.vy > 0 then
			return if s.airJumping then States.AirJump else States.Jump
		end
		return States.Fall
	end
	if s.jumpSquat > 0 then
		return States.JumpSquat
	elseif s.landing > 0 then
		return States.Land
	end
	local direction = directionOf(input.moveX)
	-- Freinage : on glisse plus vite que la marche sans direction tenue, ou à contresens de la direction tenue
	if math.abs(s.vx) > stats.walkSpeed and (direction == 0 or s.vx * direction < 0) then
		return States.Skid
	elseif direction == 0 then
		return States.Idle
	end
	return if input.run then States.Run else States.Walk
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
		dash = 0,
		releaseBraking = 0,
		jumpCut = false,
		jumpStartY = y,
		airJumping = false,
		fastFalling = false,
		fastFallArmed = false,
		dropPlatform = nil,
		turnTicks = NO_TURN,
		jumpHeld = true,
		downHeld = true,
	}
end

-- Cette méthode permet d'avancer un combattant d'un tick (MovementConfig.TICK_DURATION) lorsque ses entrées sont
-- connues ; elle retourne un nouvel état sans modifier celui qu'elle reçoit.
function Movement.step(state: State, input: Input, stats: Stats, stage: Stage): State
	local dt = MovementConfig.TICK_DURATION
	local s = table.clone(state)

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
	s.turnTicks = math.min(s.turnTicks + 1, NO_TURN)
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
		if s.jumpSquat == 0 then
			turnOnGround(s, directionOf(input.moveX), stats)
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

	if s.jumpBuffer > 0 then
		s.jumpBuffer -= 1
	end
	local name = nameState(s, input, stats)
	s.ticksInState = if name == state.name then state.ticksInState + 1 else 0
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
