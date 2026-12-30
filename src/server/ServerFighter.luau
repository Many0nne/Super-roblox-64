-- Combattant simulé par le serveur : même corps, même machine à états (Shared.Combat.Fighter) et mêmes annonces qu'un joueur, mais
-- ses entrées viennent du code (`think`). Sert au mannequin de Studio (Server.Debug.TestDummy) et aux bots d'entraînement
-- (Server.Bots.BotService), plusieurs à la fois. Rien ici ne dépend de Studio. Voir docs/bots.md, « Combattant simulé par le serveur ».
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local AnimationPlayback = require(ReplicatedStorage.Shared.AnimationPlayback)
local Animations = require(ReplicatedStorage.Shared.Animations)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CombatTuning = require(ReplicatedStorage.Shared.CombatTuning)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Downed = require(ReplicatedStorage.Shared.Combat.Downed)
local EffectEvents = require(ReplicatedStorage.Shared.EffectEvents)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local FixedTimestep = require(ReplicatedStorage.Shared.FixedTimestep)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Knockback = require(ReplicatedStorage.Shared.Combat.Knockback)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local Movement = require(ReplicatedStorage.Shared.Movement)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Projectile = require(ReplicatedStorage.Shared.Combat.Projectile)
local Shield = require(ReplicatedStorage.Shared.Combat.Shield)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local Staleness = require(ReplicatedStorage.Shared.Combat.Staleness)
local TrackPlayer = require(ReplicatedStorage.Shared.TrackPlayer)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local CombatService = require(script.Parent.CombatService)
local EffectsService = require(script.Parent.EffectsService)
local MatchService = require(script.Parent.MatchService)
local RebirthService = require(script.Parent.RebirthService)
local RigBuilder = require(script.Parent.RigBuilder)

-- Ce qu'il faut pour créer un combattant. `order` : rang au HUD ; `think` : complète les entrées d'un tick (`tick` : ticks simulés depuis sa création). `onLaunch` : une éjection va être
-- appliquée ; `onTick` : un tick vient d'être simulé, vrai s'il est sorti des limites ; `onPlaced` : il vient d'être posé ailleurs.
-- `leavesBare` : vrai, sa protection finit avec son socle au lieu de durer encore 2 s.
export type Options = {
	id: string,
	name: string,
	modelName: string,
	color: Color3,
	order: number,
	stage: Types.Stage,
	spawn: Types.SpawnPoint,
	character: CharacterTypes.Character,
	think: (ServerFighter, any, number) -> (),
	onLaunch: ((any, string) -> ())?,
	onTick: ((boolean) -> ())?,
	onPlaced: (() -> ())?,
	leavesBare: (() -> boolean)?,
}

-- Combattant en cours. `state` : sa simulation ; `inGame` : demandé en jeu ; `down` : en attente de réapparition ; `eliminated` :
-- hors du jeu jusqu'à la partie suivante ;
-- `skip` : ticks de préparation à sauter au prochain coup lancé ; `projectiles` : objets qu'il a lancés, avec leur coup.
export type ServerFighter = {
	options: Options,
	id: string,
	character: CharacterTypes.Character,
	model: Model,
	root: BasePart,
	rootHeight: number,
	state: Fighter.State,
	inGame: boolean,
	down: boolean,
	eliminated: boolean,
	skip: number,
	accumulator: number,
	ticks: number,
	projectiles: { CombatService.Flying },
	use: Staleness.Use?,
	combatant: CombatService.Combatant?,
	tracks: TrackPlayer.Session?,
	shownMovement: TrackPlayer.Movement,
	shownColor: Color3,
	shownTransparency: { [BasePart | Decal]: number },
	moveAnnounced: boolean,
	-- Bouclier annoncé, et temps annoncé de sa casse (DownConfig.Kinds)
	announcedShield: string?,
	announcedBreak: string?,
	announcedHelpless: boolean,
}

local ServerFighter = {}

-- Couleur du corps pendant la fenêtre de son contre
local COUNTER_COLOR = Color3.fromRGB(255, 255, 255)
-- Un tick sans aucune touche tenue
local NO_INPUT = table.freeze({
	moveX = 0,
	run = false,
	jump = false,
	down = false,
	up = false,
	attack = false,
	shield = false,
})

-- Cette méthode permet de créer le corps d'un combattant lorsqu'il entre en jeu : le même rig que les joueurs, habillé comme son
-- personnage, à sa couleur. Le chargement demande le réseau : nil s'il échoue.
local function createModel(options: Options): (Model?, BasePart?, Humanoid?)
	local appearance = options.character.appearance
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(
			RigBuilder.description(appearance),
			Enum.HumanoidRigType.R15
		)
	end)
	local humanoid = if ok then model:FindFirstChildOfClass("Humanoid") else nil
	local root = if ok then model:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or not root or not root:IsA("BasePart") then
		warn(string.format("[%s] corps non chargé : %s", options.name, tostring(model)))
		return nil, nil, nil
	end
	model.Name = options.modelName
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	RigBuilder.dress(model, appearance, options.color)
	return model, root, humanoid
end

-- Cette méthode permet de créer un combattant lorsque le serveur en a besoin : son corps est placé dans le monde, mais il n'entre
-- dans la partie qu'à ServerFighter.join. Attend le chargement du corps ; nil s'il échoue.
function ServerFighter.new(options: Options): ServerFighter?
	local model, root, humanoid = createModel(options)
	if not model or not root or not humanoid then
		return nil
	end
	local spawn, character = options.spawn, options.character
	-- Hauteur du centre du corps au-dessus des pieds (studs)
	local rootHeight = humanoid.HipHeight + root.Size.Y / 2
	model:SetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE, rootHeight)
	model:SetAttribute(CombatConfig.CHARACTER_ATTRIBUTE, character.id)
	model:SetAttribute(CombatConfig.COMBATANT_ATTRIBUTE, options.id)

	-- Transparence de chaque pièce quand il est en jeu : la tête du rig est cachée sous une tête classique
	local shownTransparency: { [BasePart | Decal]: number } = {}
	for _, part in model:GetDescendants() do
		if (part:IsA("BasePart") and part ~= root) or part:IsA("Decal") then
			shownTransparency[part] = part.Transparency
		end
	end

	local fighter: ServerFighter = {
		options = options,
		id = options.id,
		character = character,
		model = model,
		root = root,
		rootHeight = rootHeight,
		state = Fighter.newState(spawn.x, spawn.y, spawn.facing, character, options.stage, CombatTuning.current()),
		inGame = false,
		down = false,
		eliminated = false,
		skip = 0,
		accumulator = 0,
		ticks = 0,
		projectiles = {},
		use = nil,
		combatant = nil,
		tracks = nil,
		shownMovement = { backward = false, age = 0 },
		shownColor = options.color,
		shownTransparency = shownTransparency,
		moveAnnounced = false,
		announcedShield = nil,
		announcedBreak = nil,
		announcedHelpless = false,
	}
	model.Parent = Workspace
	-- Dans l'espace de travail : la force qui annule la gravité dépend de la masse assemblée
	RigBuilder.prepare(model, humanoid, root)
	-- Le serveur garde la main sur sa physique : sans cela elle serait confiée au client le plus proche
	root:SetNetworkOwner(nil)
	return fighter
end

-- Cette méthode permet de montrer ou cacher un combattant lorsque sa présence en jeu change : hors du jeu il est invisible et la
-- caméra ne le cadre plus.
local function refreshPresence(self: ServerFighter)
	local present = self.inGame and not self.down and not self.eliminated
	for part, transparency in self.shownTransparency do
		part.Transparency = if present then transparency else 1
	end
	if present then
		CollectionService:AddTag(self.model, GameConfig.FIGHTER_TAG)
	else
		CollectionService:RemoveTag(self.model, GameConfig.FIGHTER_TAG)
	end
end

-- Cette méthode permet de poser le modèle sur la position de la simulation lorsqu'une image serveur passe ; la vitesse est donnée
-- au moteur physique pour que les clients interpolent le mouvement.
local function render(self: ServerFighter)
	local state, character, root = self.state, self.character, self.root
	local body = state.body
	local position = Vector3.new(body.x, body.y + self.rootHeight, GameConfig.PLANE_Z)
	root.CFrame = CFrame.lookAt(position, position + Vector3.new(Movement.shownFacing(body, character.movement), 0, 0))
	local vx, vy = Movement.velocity(body)
	root.AssemblyLinearVelocity = if state.hitlag > 0 then Vector3.zero else Vector3.new(vx, vy, 0)
	root.AssemblyAngularVelocity = Vector3.zero
	if self.model:GetAttribute(MovementConfig.STATE_ATTRIBUTE) ~= state.name then
		self.model:SetAttribute(MovementConfig.STATE_ATTRIBUTE, state.name)
	end
	-- Pistes de déplacement, jouées par le serveur : les clients posent coups et gestes par-dessus, comme pour un joueur
	self.tracks = self.tracks or TrackPlayer.begin(self.model, Animations[character.animationSet])
	if self.tracks then
		TrackPlayer.update(self.tracks, state.name, self.shownMovement)
	end
end

-- Cette méthode permet de remplacer la simulation d'un combattant lorsqu'il est posé quelque part (`state`), sans rien de ce qu'il
-- faisait. Le combat l'oublie d'abord : rebord qu'il tenait, prise, mise à terre.
local function restState(self: ServerFighter, state: Fighter.State)
	if self.combatant then
		CombatService.reset(self.id)
		self.model:SetAttribute(LedgeConfig.ATTRIBUTE, "")
	end
	self.state = state
	local placed = self.options.onPlaced
	if placed then
		placed()
	end
end

-- Cette méthode permet de remettre un combattant sur son point d'apparition lorsqu'une partie commence, sans protection, ou sur un
-- socle lorsqu'il revient après une vie perdue (`reborn`).
function ServerFighter.respawn(self: ServerFighter, reborn: boolean)
	local spawn, stage, tuning = self.options.spawn, self.options.stage, CombatTuning.current()
	-- Retour prévu, socle et protection en cours : tout est oublié
	RebirthService.forget(self.id)
	if reborn and self.inGame then
		local x = RebirthService.begin(self.id, self.model, stage)
		RebirthService.drive(self.id)
		restState(self, Fighter.newRebirth(x, self.state.body.facing, self.character, stage, tuning))
	else
		restState(self, Fighter.newState(spawn.x, spawn.y, spawn.facing, self.character, stage, tuning))
		self.model:SetAttribute(GameConfig.EXIT_ATTRIBUTE, nil)
	end
	table.clear(self.projectiles)
	self.down = false
	self.eliminated = false
	refreshPresence(self)
	render(self)
end

-- Cette méthode permet de noter qu'un combattant n'est plus sur son socle lorsqu'une image serveur passe : sa protection s'écoule, ou
-- finit là (`leavesBare`), et la caméra n'a plus à garder son point de sortie.
local function leaveRebirth(self: ServerFighter)
	local bare = self.options.leavesBare
	if bare and bare() then
		RebirthService.forget(self.id)
	else
		RebirthService.leave(self.id)
	end
	self.model:SetAttribute(GameConfig.EXIT_ATTRIBUTE, nil)
end

-- Cette méthode permet de téléporter un combattant (pieds en `x`, `y`) lorsqu'un outil le demande : il repart au repos ou en chute.
function ServerFighter.place(self: ServerFighter, x: number, y: number)
	local facing, stage = self.state.body.facing, self.options.stage
	restState(self, Fighter.newState(x, y, facing, self.character, stage, CombatTuning.current()))
end

-- Cette méthode permet de traiter la sortie des limites d'un combattant : il perd une vie s'il compte dans la partie, puis réapparaît
-- après le délai prévu, ou reste hors du jeu jusqu'à la partie suivante s'il est éliminé.
local function knockOut(self: ServerFighter)
	if self.down or self.eliminated then
		return
	end
	self.down = true
	local body = self.state.body
	self.model:SetAttribute(GameConfig.EXIT_ATTRIBUTE, Vector2.new(body.x, body.y + self.rootHeight))
	refreshPresence(self)
	EffectsService.knockOut(body.x, body.y + self.rootHeight, self.options.color)
	local respawns = MatchService.knockOut(self.id)
	-- Oublié si une partie est relancée ou s'il quitte le jeu entre-temps
	RebirthService.later(self.id, function()
		if respawns then
			ServerFighter.respawn(self, true)
		else
			self.eliminated = true
			self.down = false
		end
	end)
end

-- Cette méthode permet de décrire un combattant au combat lorsqu'il y entre : le serveur juge ses coups et sa boîte sur sa propre
-- simulation, et lui applique directement ce qu'un client recevrait par le réseau.
local function describe(self: ServerFighter): CombatService.Combatant
	return {
		id = self.id,
		name = self.options.name,
		character = self.character,
		model = function()
			return self.model
		end,
		position = function()
			return self.state.body.x, self.state.body.y
		end,
		launch = function(launch, label)
			local onLaunch = self.options.onLaunch
			if onLaunch then
				onLaunch(launch, label)
			end
			self.state = Fighter.applyHit(self.state, launch, CombatTuning.current())
		end,
		block = function(block)
			self.state = Fighter.applyBlock(self.state, block, CombatTuning.current())
			-- Toujours levé, mais frappé : à annoncer de nouveau
			self.announcedShield = nil
		end,
		grabbed = function(x, y, facing, limit)
			self.state = Fighter.applyHeld(self.state, x, y, facing, limit)
		end,
		release = function(vx, lag)
			self.state = Fighter.applyRelease(self.state, vx, lag)
		end,
		guard = function()
			return Fighter.isShielding(self.state), self.state.shield
		end,
		intangible = function()
			return Fighter.isIntangible(self.state, self.character, CombatTuning.current())
		end,
		hurtbox = function()
			return Fighter.hurtbox(self.state, self.character)
		end,
		ledgeRefused = function(platform, side)
			self.state = Fighter.applyLedgeRefused(self.state, platform, side)
		end,
		countering = function()
			return if Fighter.isCountering(self.state, self.character) then self.state.moveId else nil
		end,
		countered = function(slot, facing, damage, hitlag)
			self.state = Fighter.applyCounter(self.state, self.character, slot, facing, damage, hitlag)
			self.use = CombatService.newUse(self.id, Staleness.riposteSlot(slot))
		end,
		swing = function()
			local state = self.state
			local move = Fighter.currentMove(state, self.character)
			if not move or not Moves.strikes(move) or state.riposte or state.charging then
				return nil
			end
			return {
				move = move,
				tick = state.moveTick - state.charge,
				charge = state.charge,
				facing = state.body.facing,
				x = state.body.x,
				y = state.body.y,
				struck = state.struck,
				factor = if self.use then CombatService.factorOf(self.use) else nil,
			}
		end,
		rebound = function(opponent, rebound)
			self.state =
				Fighter.applyRebound(self.state, self.character, if opponent then opponent.id else nil, rebound)
		end,
		flying = function()
			return self.projectiles
		end,
		objectCancelled = function(slot, age)
			local index = Projectile.nearestAge(self.projectiles :: { any }, slot, age)
			if index then
				table.remove(self.projectiles, index)
				self.state = Fighter.objectGone(self.state, slot)
			end
		end,
	}
end

-- Cette méthode permet de faire entrer un combattant dans la partie et le combat lorsqu'il est mis en jeu ou que son mode change
-- (`counted`) : avec des vies comme un joueur, ou hors partie (réapparition sans fin).
function ServerFighter.join(self: ServerFighter, counted: boolean)
	local options = self.options
	self.inGame = true
	MatchService.join(self.id, options.name, options.color, counted, options.order)
	local combatant = describe(self)
	self.combatant = combatant
	CombatService.register(combatant)
	ServerFighter.respawn(self, false)
end

-- Cette méthode permet de retirer un combattant de la partie et du combat lorsqu'il quitte le jeu ; son corps reste, caché.
function ServerFighter.leave(self: ServerFighter)
	self.inGame = false
	RebirthService.forget(self.id)
	CombatService.unregister(self.id)
	MatchService.leave(self.id)
	self.combatant = nil
	refreshPresence(self)
end

-- Cette méthode permet de supprimer un combattant lorsqu'on n'en a plus besoin : retiré du jeu s'il y est, puis son corps détruit.
function ServerFighter.destroy(self: ServerFighter)
	if self.inGame then
		ServerFighter.leave(self)
	end
	self.model:Destroy()
end

-- Cette méthode permet de changer de personnage sans changer de corps lorsqu'un outil le demande : il repart de zéro là où il est ;
-- prise, coup et objets de l'ancien personnage sont oubliés.
function ServerFighter.setCharacter(self: ServerFighter, character: CharacterTypes.Character)
	if character == self.character then
		return
	end
	self.character = character
	self.tracks = nil
	self.model:SetAttribute(CombatConfig.CHARACTER_ATTRIBUTE, character.id)
	if self.inGame then
		CombatService.reset(self.id)
		if self.combatant then
			CombatService.setCharacter(self.combatant, character)
		end
		local body = self.state.body
		self.state =
			Fighter.newState(body.x, body.y, body.facing, character, self.options.stage, CombatTuning.current())
		table.clear(self.projectiles)
	end
end

-- Cette méthode permet de donner l'adversaire en jeu le plus proche d'un combattant lorsqu'il agit vers lui ; nil s'il est seul.
function ServerFighter.nearestTarget(self: ServerFighter): Fighter.Target?
	local nearest, best = nil, math.huge
	for _, target in CombatService.targetsFor(self.id) do
		local distance = math.abs(target.x - self.state.body.x)
		if distance < best then
			nearest, best = target, distance
		end
	end
	return nearest
end

-- Cette méthode permet de faire porter à un combattant les coups que sa simulation voit toucher lorsqu'un tick est simulé : le
-- serveur les applique, il se fige. Annulée par l'attaque de la cible, jugée avant, la sienne s'arrête là.
local function strike(self: ServerFighter, tuning)
	local character, combatant, use = self.character, self.combatant, self.use
	local move = Fighter.currentMove(self.state, character)
	if not move or not combatant or not use then
		return
	end
	local shapes = {}
	for _, entry in Fighter.activeShapes(self.state, character) do
		shapes[entry.index] = entry.shape
	end
	if next(shapes) == nil then
		return
	end
	CombatService.freezeUse(use)
	local label = string.format("%s de %s", move.label, self.options.name)
	for _, hit in Fighter.detectHits(self.state, character, CombatService.targetsFor(self.id)) do
		local facing, shape = self.state.body.facing, shapes[hit.hitbox]
		local pierces = not hit.blocked
		local hitlag = CombatService.serverHit(combatant, hit.id, hit.hit, use, facing, label, shape, pierces)
		local struck = self.state.struck[hit.id]
		if not self.state.moveId then
			break
		elseif not (struck and struck[hit.group]) then
			self.state =
				Fighter.registerHit(self.state, hit.id, hitlag or Knockback.hitlag(hit.hit.damage, tuning), hit.group)
		end
	end
end

-- Cette méthode permet de faire voler les objets d'un combattant lorsqu'un tick est simulé : le nouveau part devant lui, un objet de
-- contact finit sur le premier combattant touché, et à sa fin le serveur applique son explosion.
local function fly(self: ServerFighter, previous: Fighter.State, tuning)
	local projectiles, combatant = self.projectiles, self.combatant
	local slot, def = Fighter.projectileLaunch(previous, self.state, self.character, tuning)
	if slot and def and self.use then
		local body = self.state.body
		CombatService.freezeUse(self.use)
		table.insert(
			projectiles,
			{ p = Projectile.spawn(def, body.x, body.y, body.facing), slot = slot, use = self.use }
		)
	end
	if combatant and #projectiles > 0 then
		CombatService.judgeObjects(combatant)
	end
	if #projectiles == 0 then
		return
	end
	local targets = CombatService.targetsFor(self.id)
	for index = #projectiles, 1, -1 do
		local entry = projectiles[index]
		local p = Projectile.step(entry.p, self.options.stage)
		local contactId: string? = nil
		for _, target in targets do
			if Projectile.meets(p, Hitboxes.hurtRects(target.x, target.y, target.hurtbox), target.bubble) then
				p = Projectile.finish(p, Projectile.Ends.Hit)
				contactId = target.id
				break
			end
		end
		entry.p = p
		if p.ended then
			table.remove(projectiles, index)
			self.state = Fighter.objectGone(self.state, entry.slot)
			if combatant and Projectile.explodes(p) then
				CombatService.serverExplosion(combatant, entry.slot, p, entry.use, contactId)
			end
		end
	end
end

-- Cette méthode permet de blanchir un combattant pendant la fenêtre de son contre lorsqu'une image est rendue.
local function showCounter(self: ServerFighter)
	local color = if Fighter.isCountering(self.state, self.character) then COUNTER_COLOR else self.options.color
	if color == self.shownColor then
		return
	end
	self.shownColor = color
	for _, name in self.character.appearance.playerColorParts do
		local part = self.model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part.Color = color
		end
	end
end

-- Cette méthode permet d'annoncer aux clients l'état du bouclier d'un combattant lorsqu'il change (levé, cassé, baissé), comme le
-- serveur le fait pour un joueur : ils dessinent la bulle et jouent la pose.
local function announceShield(self: ServerFighter)
	local state = self.state
	local stats = CombatTuning.current().shield
	local kind = if Fighter.isShielding(state)
		then ShieldConfig.KIND_UP
		elseif state.shieldBreak > 0 then ShieldConfig.KIND_BREAK
		else nil
	if kind ~= self.announcedShield then
		self.announcedShield = kind
		if kind == ShieldConfig.KIND_UP then
			local reserve = Shield.announcedReserve(state.shield, state.shieldUp - 1, stats)
			local frozen = if state.shieldStun > 0 then state.hitlag + state.shieldStun else 0
			CombatService.announceShield(self.model, kind, reserve, frozen)
		elseif kind == ShieldConfig.KIND_BREAK then
			local body, actions = state.body, DownConfig.ACTIONS
			local flight = Shield.flightTicks(stats, self.character.movement, self.options.stage, body.x, body.y)
			local dizzyAt = state.hitlag + flight + actions.BreakCrash.ticks + actions.BreakStand.ticks
			CombatService.announceShield(self.model, kind, dizzyAt + state.shieldBreak, dizzyAt)
		else
			CombatService.announceShield(self.model, nil)
		end
	end
	local broken = if Downed.isBreak(state.downKind) then state.downKind else nil
	if broken ~= self.announcedBreak then
		self.announcedBreak = broken
		CombatService.announceBreak(self.model, broken, state.prone)
	end
end

-- Cette méthode permet d'annoncer ce qui vient de changer lorsqu'un tick est simulé, comme le ferait le client d'un joueur : coup
-- lancé ou fini, bouclier, chute impuissante, mise à terre, rebord, poussière de ses déplacements.
local function announce(self: ServerFighter, previous: Fighter.State)
	local state, combatant, model = self.state, self.combatant, self.model
	if Fighter.recoveredEarly(previous, state) then
		CombatService.announceRecovered(model)
	end
	-- Déplacement montré : relevé à son premier tick
	local body = state.body
	if body.name ~= previous.body.name or body.ticksInState == 0 then
		self.shownMovement.backward = AnimationPlayback.isBackward(body.vx, body.facing)
	end
	self.shownMovement.age = if body.name == state.name then body.ticksInState * MovementConfig.TICK_DURATION else 0
	if combatant then
		-- Le combat tient la mise à terre, et l'occupant de chaque rebord
		local downKind, prone = Fighter.downEvent(previous, state)
		if downKind then
			CombatService.down(combatant, downKind, prone)
		end
		local kind, platform, side = Fighter.ledgeEvent(previous, state)
		if kind then
			CombatService.ledge(combatant, kind, platform, side)
		end
	end
	announceShield(self)
	local helpless = state.name == Fighter.States.Helpless
	if helpless ~= self.announcedHelpless then
		self.announcedHelpless = helpless
		model:SetAttribute(CombatConfig.HELPLESS_ATTRIBUTE, if helpless then true else nil)
	end
	for _, motion in EffectEvents.motion(previous, state, self.character.movement) do
		EffectsService.motion(motion)
	end
end

-- Cette méthode permet de simuler un tick d'un combattant lorsque ses entrées sont décidées ; `blocked` : rebords tenus par un autre,
-- qui ne s'attrapent pas. Retourne vrai s'il est sorti des limites.
local function step(self: ServerFighter, blocked: { [string]: boolean }, tuning): boolean
	self.ticks += 1
	local input = table.clone(NO_INPUT) :: any
	input.blockedLedges = blocked
	self.options.think(self, input, self.ticks)
	local previous = self.state
	if previous.shield <= 1 then
		input.percent = MatchService.percent(self.id)
	end
	self.state = Fighter.step(previous, input, self.character, self.options.stage, tuning)
	local state = self.state
	if state.moveId and state.moveSeq ~= previous.moveSeq then
		-- Coup lancé : annoncé aux clients (poses), puis ses coups portés
		state.moveTick += self.skip
		self.use = CombatService.newUse(self.id, state.moveId)
		CombatService.announceMove(self.model, state.moveId)
		self.moveAnnounced = true
	elseif self.moveAnnounced and not state.moveId then
		-- Fini, ou interrompu par un coup reçu ou l'atterrissage : les clients cessent de le jouer
		CombatService.announceMoveEnd(self.model, state.landingLag)
		self.moveAnnounced = false
	end
	self.skip = 0
	strike(self, tuning)
	fly(self, previous, tuning)
	announce(self, previous)
	-- Son socle part du bord même des limites : il n'y est pas jugé
	local body = self.state.body
	local outside = not self.state.rebirthTick and StageGeometry.isOutsideBlastZone(self.options.stage, body.x, body.y)
	local onTick = self.options.onTick
	if onTick then
		onTick(outside)
	end
	return outside
end

-- Cette méthode permet d'avancer un combattant lorsqu'une image serveur de `dt` secondes passe : autant de ticks qu'il en tient,
-- puis son corps est posé. Rien tant qu'il est hors du jeu.
function ServerFighter.update(self: ServerFighter, dt: number)
	if not self.inGame or self.down or self.eliminated then
		return
	end
	if not self.state.rebirthTick then
		leaveRebirth(self)
	end
	local ticks
	ticks, self.accumulator =
		FixedTimestep.advance(self.accumulator, dt, MovementConfig.TICK_DURATION, MovementConfig.MAX_TICKS_PER_FRAME)
	local tuning = CombatTuning.current()
	-- Un rebord tenu par un autre ne s'attrape pas (un seul combattant par rebord)
	local blocked = CombatService.blockedLedges(self.id)
	for _ = 1, ticks do
		if step(self, blocked, tuning) then
			knockOut(self)
			return
		end
	end
	render(self)
	showCounter(self)
end

return ServerFighter
