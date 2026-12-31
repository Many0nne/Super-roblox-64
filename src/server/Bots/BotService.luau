-- Bots d'entraînement (issue #145), dans le jeu publié comme dans Studio : le serveur reçoit les demandes du joueur, les juge
-- (Shared.Bots.BotRules), retient les bots choisis, les met en jeu tant que leur joueur est dans la partie (Server.ServerFighter), et publie
-- l'état que l'interface affiche. Un bot ne fait que
-- remplir des entrées (Shared.Bots.Drills, Shared.Bots.Brain) : le reste est la simulation de tout le monde. Voir docs/bots.md.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AttendanceConfig = require(ReplicatedStorage.Shared.AttendanceConfig)
local BotConfig = require(ReplicatedStorage.Shared.Bots.BotConfig)
local BotRules = require(ReplicatedStorage.Shared.Bots.BotRules)
local Brain = require(ReplicatedStorage.Shared.Bots.Brain)
local CharacterRegistry = require(ReplicatedStorage.Shared.CharacterRegistry)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)
local Drills = require(ReplicatedStorage.Shared.Bots.Drills)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Bots.Types)

local BotSight = require(script.Parent.BotSight)
local FighterSpawner = require(script.Parent.Parent.FighterSpawner)
local MatchService = require(script.Parent.Parent.MatchService)
local ServerFighter = require(script.Parent.Parent.ServerFighter)

local BotService = {}

local Actions, Behaviors, Modes = BotConfig.Actions, BotConfig.Behaviors, BotRules.Modes

-- Bot choisi par un joueur : sa place, son nom, son personnage, son niveau, son entrée publiée. `fighter` : son combattant, absent tant
-- que son corps se charge ou que le joueur est au menu ; `body` : numéro du corps attendu ; et ce qu'il retient pour décider
type Bot = {
	id: string,
	slot: number,
	name: string,
	character: CharacterTypes.Character,
	level: string,
	entry: Configuration,
	fighter: ServerFighter.ServerFighter?,
	body: number,
	drill: Drills.Memory,
	brain: Brain.Memory,
}

local folder: Folder? = nil
local currentStage: StageTypes.Stage? = nil
local bots: { [string]: Bot } = {}
-- Joueur qui les a choisis : ils ne sont en jeu que tant qu'il y est
local owner: Player? = nil
-- Joueur seul dans la partie qui a choisi « Entraînement »
local trainee: Player? = nil
-- Ce que chaque joueur a choisi au menu, et celui dont le choix règle la partie en ce moment
local intents: { [Player]: string } = {}
local host: Player? = nil
local behavior: string = BotConfig.DEFAULT_BEHAVIOR
-- Niveau du prochain bot : le dernier choisi
local level: string = BotConfig.DEFAULT_LEVEL
-- Pourcentage rendu aux bots à chaque réapparition, à l'entraînement
local chosenPercent = 0
local mode: string = Modes.Solo
local allowances: { [Player]: BotRules.Allowance } = {}
-- Combattants vus à cette image, relevés une fois pour tous les bots
local sights: { Types.Sight } = {}
-- Sonde de debug : temps passé (secondes) et images depuis le dernier relevé écrit
local spent, frames, worst = 0, 0, 0

-- Cette méthode permet de compter les bots choisis lorsqu'on juge une demande ou qu'on cherche quelle partie se joue.
local function count(): number
	local total = 0
	for _ in bots do
		total += 1
	end
	return total
end

-- Cette méthode permet de savoir si un joueur peut avoir des bots lorsqu'il en demande : aucun autre n'est dans la partie, ni n'a
-- déjà préparé les siens.
local function isAlone(player: Player): boolean
	return FighterSpawner.othersInside(player) == 0 and (owner == nil or owner == player)
end

-- Cette méthode permet de savoir si les bots choisis doivent être en jeu : leur joueur est dans la partie.
local function areWanted(): boolean
	return owner ~= nil and FighterSpawner.isPlaying(owner)
end

-- Cette méthode permet de publier les réglages en cours lorsqu'ils changent : l'interface ne lit que ces attributs.
local function publish()
	local state = folder :: Folder
	state:SetAttribute(BotConfig.COUNT_ATTRIBUTE, count())
	state:SetAttribute(BotConfig.BEHAVIOR_ATTRIBUTE, behavior)
	state:SetAttribute(BotConfig.PERCENT_ATTRIBUTE, chosenPercent)
	for _, player in Players:GetPlayers() do
		player:SetAttribute(BotConfig.ALLOWED_ATTRIBUTE, isAlone(player))
	end
end

-- Cette méthode permet de publier l'entrée d'un bot lorsqu'il est choisi ou modifié.
local function publishBot(bot: Bot)
	bot.entry:SetAttribute(BotConfig.NAME_ATTRIBUTE, bot.name)
	bot.entry:SetAttribute(BotConfig.CHARACTER_ATTRIBUTE, bot.character.id)
	bot.entry:SetAttribute(BotConfig.SEAT_ATTRIBUTE, bot.slot)
	bot.entry:SetAttribute(BotConfig.LEVEL_ATTRIBUTE, bot.level)
end

-- Cette méthode permet de changer de partie lorsque les bots choisis, leur comportement ou la présence de leur joueur changent : à
-- l'entraînement personne ne perd de vie ; contre des bots qui se battent, une vraie partie commence, vies pleines.
local function applyMode()
	local following = BotRules.modeOf(if areWanted() then count() else 0, behavior, trainee ~= nil)
	if following == mode then
		return
	end
	mode = following
	MatchService.setTraining(mode == Modes.Training)
	if mode == Modes.Match then
		chosenPercent = 0
		MatchService.startOver()
	elseif mode == Modes.Training then
		-- De retour d'une vraie partie, leurs dégâts ne sont pas ceux que montre le panneau
		for id in bots do
			MatchService.setPercent(id, chosenPercent)
		end
	end
end

-- Cette méthode permet de remplir les entrées d'un bot lorsqu'un tick va être simulé.
local function think(bot: Bot, fighter: ServerFighter.ServerFighter, input: Types.Input, tick: number)
	local world = { character = fighter.character, stage = currentStage :: StageTypes.Stage, tick = tick }
	local others = BotSight.others(sights, fighter.id)
	if behavior == Behaviors.Fight then
		Brain.think(bot.brain, fighter.state, input, others, world, BotConfig.LEVELS[bot.level])
	else
		Drills.think(behavior, bot.drill, fighter.state, input, others, world)
	end
end

-- Cette méthode permet de donner les points d'apparition déjà pris lorsqu'un bot en cherche un : celui du joueur et ceux des bots.
local function usedSlots(player: Player): { [number]: boolean }
	local used = { [FighterSpawner.slotOf(player) or 1] = true }
	for _, bot in bots do
		used[bot.slot] = true
	end
	return used
end

-- Cette méthode permet de donner les noms déjà portés lorsqu'on nomme un bot.
local function takenNames(): { [string]: boolean }
	local taken = {}
	for _, bot in bots do
		taken[bot.name] = true
	end
	return taken
end

-- Cette méthode permet de mettre un bot en jeu lorsque son joueur est dans la partie. Le chargement de son corps attend le réseau : s'il
-- a été retiré ou changé entre-temps, ou que son joueur est parti, ce corps n'entre pas.
local function deploy(bot: Bot)
	local stage = currentStage :: StageTypes.Stage
	bot.body += 1
	local body = bot.body
	local fighter: ServerFighter.ServerFighter?
	fighter = ServerFighter.new({
		id = bot.id,
		name = bot.name,
		modelName = bot.id,
		color = FighterSpawner.slotColor(bot.slot),
		order = BotConfig.HUD_ORDER + bot.slot,
		stage = stage,
		spawn = stage.spawnPoints[bot.slot],
		character = bot.character,
		think = function(self, input, tick)
			think(bot, self, input, tick)
		end,
		-- À l'entraînement, le joueur peut le frapper dès qu'il quitte son socle
		leavesBare = function()
			return mode == Modes.Training
		end,
		onPlaced = function()
			local seed = os.clock() * 1000 + bot.slot
			bot.drill, bot.brain = Drills.newMemory(seed), Brain.newMemory(seed)
			if mode ~= Modes.Match then
				MatchService.setPercent(bot.id, chosenPercent)
			end
		end,
	})
	if bots[bot.id] ~= bot or bot.body ~= body then
		if fighter then
			ServerFighter.destroy(fighter)
		end
		return
	elseif not fighter then
		bots[bot.id] = nil
		bot.entry:Destroy()
		if count() == 0 then
			owner = nil
		end
		applyMode()
		publish()
		return
	end
	bot.fighter = fighter
	-- Il a des vies comme un joueur ; l'entraînement les met de côté pour tout le monde
	ServerFighter.join(fighter, true)
end

-- Cette méthode permet de retirer un bot du jeu lorsqu'il n'est plus voulu ou que son joueur est sorti ; un corps en chargement est
-- oublié.
local function withdraw(bot: Bot)
	bot.body += 1
	local fighter = bot.fighter
	if fighter then
		bot.fighter = nil
		ServerFighter.destroy(fighter)
	end
end

-- Cette méthode permet de sortir tous les bots du jeu lorsque leur joueur le quitte ou n'est plus seul : ils restent choisis.
local function withdrawAll()
	-- D'abord l'entraînement : retirer les bots un à un ne doit pas désigner un vainqueur
	local training, before = mode == Modes.Training, mode
	for _, bot in bots do
		if bot.fighter and not training then
			training = true
			MatchService.setTraining(true)
		end
		withdraw(bot)
	end
	mode = Modes.Solo
	if training or before ~= Modes.Solo then
		MatchService.setTraining(false)
	end
end

-- Cette méthode permet de choisir un bot de plus lorsque le joueur le demande, à la place `wanted` si elle est libre ; il entre en jeu si
-- le joueur y est.
local function add(player: Player, character: CharacterTypes.Character, wanted: number?)
	local slot = BotRules.freeSlot(usedSlots(player), #(currentStage :: StageTypes.Stage).spawnPoints, wanted)
	if not slot then
		return
	end
	local id = BotConfig.ID_PREFIX .. slot
	local entry = Instance.new("Configuration")
	entry.Name = id
	local bot: Bot = {
		id = id,
		slot = slot,
		name = BotRules.nameOf(character.id, takenNames()),
		character = character,
		level = level,
		entry = entry,
		body = 0,
		drill = Drills.newMemory(slot),
		brain = Brain.newMemory(slot),
	}
	bots[id] = bot
	owner = player
	publishBot(bot)
	entry.Parent = folder
	applyMode()
	if areWanted() then
		task.spawn(deploy, bot)
	end
end

-- Cette méthode permet d'oublier tous les bots lorsque le joueur le demande, s'en va ou n'est plus seul.
local function clear()
	withdrawAll()
	for id, bot in table.clone(bots) do
		bots[id] = nil
		bot.entry:Destroy()
	end
	owner = nil
	chosenPercent = 0
	applyMode()
end

-- Cette méthode permet de retirer un bot lorsque le joueur le demande.
local function drop(id: string)
	local bot = bots[id]
	if not bot then
		return
	end
	bots[id] = nil
	withdraw(bot)
	bot.entry:Destroy()
	if count() == 0 then
		clear()
	end
end

-- Cette méthode permet de changer le personnage d'un bot lorsque le joueur le demande. En pleine partie, une autre commence : un
-- adversaire neuf n'arrive pas au milieu.
local function change(id: string, character: CharacterTypes.Character)
	local bot = bots[id]
	if not bot or bot.character == character then
		return
	end
	bot.character = character
	bots[id] = nil
	bot.name = BotRules.nameOf(character.id, takenNames())
	bots[id] = bot
	publishBot(bot)
	if areWanted() then
		local fights = mode == Modes.Match
		if fights then
			MatchService.setTraining(true)
		end
		withdraw(bot)
		if fights then
			MatchService.setTraining(false)
			MatchService.startOver()
		end
		task.spawn(deploy, bot)
	end
end

-- Cette méthode permet de changer ce que font les bots lorsque le joueur le demande.
local function setBehavior(following: string)
	if following == behavior then
		return
	end
	behavior = following
	for _, bot in bots do
		bot.drill = Drills.newMemory(bot.slot)
		bot.brain = Brain.newMemory(os.clock() * 1000 + bot.slot)
	end
	-- Pas encore de bot : le premier entrera dans la bonne partie
	applyMode()
end

-- Cette méthode permet de donner un pourcentage à tous les bots lorsque le joueur le demande ; à l'entraînement, ils le retrouvent à
-- chaque réapparition.
local function setPercent(percent: number)
	chosenPercent = if mode == Modes.Match then 0 else percent
	for id in bots do
		MatchService.setPercent(id, percent)
	end
end

-- Cette méthode permet d'appliquer ce qu'un joueur a choisi au menu lorsqu'il est seul dans la partie : ses bots se battront, ou non, et
-- l'entraînement ne compte pas les vies. Une fois par joueur : le panneau peut ensuite changer ce qu'ils font.
local function follow(player: Player)
	if host == player then
		return
	end
	host = player
	local trains = intents[player] == AttendanceConfig.Intents.Training
	trainee = if trains then player else nil
	setBehavior(BotRules.behaviorFor(trains, behavior))
	applyMode()
end

-- Cette méthode permet de rendre la partie à celui qui s'y retrouve seul lorsqu'une nouvelle commence ou qu'il choisit un bot.
local function followRemaining()
	for _, player in Players:GetPlayers() do
		if FighterSpawner.isPlaying(player) and FighterSpawner.othersInside(player) == 0 then
			follow(player)
		end
	end
end

-- Cette méthode permet de traiter la demande d'un client lorsqu'elle arrive : trop nombreuse, insensée ou interdite, elle est ignorée.
local function onRequest(player: Player, action: unknown, value: unknown, detail: unknown)
	local allowance, passes = BotRules.spend(allowances[player], os.clock())
	allowances[player] = allowance
	if not passes or not BotRules.isValid(action, value, detail) then
		return
	end
	if not BotRules.isAllowed(action :: string, { alone = isAlone(player), bots = count() }) then
		return
	end
	if action == Actions.Add then
		if not FighterSpawner.slotOf(player) then
			-- Son jeu charge encore : sa place n'est pas connue, un bot pourrait la prendre
			return
		end
		followRemaining()
		add(player, CharacterRegistry.find(value) :: CharacterTypes.Character, detail :: number?)
	elseif action == Actions.Character then
		change(detail :: string, CharacterRegistry.find(value) :: CharacterTypes.Character)
	elseif action == Actions.Remove then
		drop(value :: string)
	elseif action == Actions.Clear then
		clear()
	elseif action == Actions.Behavior then
		setBehavior(value :: string)
	elseif action == Actions.Level then
		local bot = bots[detail :: string]
		level = value :: string
		if bot then
			bot.level = level
			publishBot(bot)
		end
	elseif action == Actions.Percent then
		setPercent(value :: number)
	elseif action == Actions.Reset then
		chosenPercent = 0
		MatchService.resetPercents()
	end
	publish()
end

-- Cette méthode permet de rendre la place aux joueurs lorsqu'un autre entre dans la partie : les bots partent, avec un message.
local function evict()
	local had = count() > 0
	trainee, host = nil, nil
	clear()
	if had then
		local state = folder :: Folder
		state:SetAttribute(BotConfig.EVICTED_ATTRIBUTE, (state:GetAttribute(BotConfig.EVICTED_ATTRIBUTE) :: number) + 1)
	end
end

-- Cette méthode permet de suivre un joueur qui entre dans la partie ou s'y inscrit (`intent`), avant qu'il y soit, ou qui vient d'en
-- sortir (nil). Il entre seul : la partie de son choix. Il n'est pas seul : plus de bots, ni les siens, ni ceux d'un autre.
local function onCrowd(player: Player, intent: string?)
	if not intent then
		if host == player then
			trainee, host = nil, nil
		end
		if owner == player then
			withdrawAll()
		end
		applyMode()
	else
		intents[player] = intent
		if not isAlone(player) then
			evict()
		end
		if FighterSpawner.othersInside(player) == 0 then
			follow(player)
		end
	end
	publish()
end

-- Cette méthode permet de mettre en jeu les bots d'un joueur lorsqu'il vient d'entrer dans la partie.
local function onEntered(player: Player)
	applyMode()
	if owner == player then
		for _, bot in table.clone(bots) do
			if not bot.fighter then
				task.spawn(deploy, bot)
			end
		end
	end
	publish()
end

-- Cette méthode permet d'écrire dans la console le temps que prennent les bots lorsque la sonde de debug est active : moyenne et pire
-- image des dix dernières secondes.
local function probe(elapsed: number)
	if Workspace:GetAttribute(DebugConfig.BOT_PROBE_ATTRIBUTE) ~= true then
		return
	end
	spent += elapsed
	frames += 1
	worst = math.max(worst, elapsed)
	if frames >= 600 then
		print(
			string.format(
				"[bots] %d en jeu : %.3f ms par image, pire %.2f ms",
				count(),
				spent / frames * 1000,
				worst * 1000
			)
		)
		spent, frames, worst = 0, 0, 0
	end
end

-- Cette méthode permet d'ouvrir l'entraînement lorsque le serveur démarre, dans le jeu publié comme dans Studio.
function BotService.start(stage: StageTypes.Stage)
	currentStage = stage
	local state = Instance.new("Folder")
	state.Name = BotConfig.FOLDER
	state:SetAttribute(BotConfig.EVICTED_ATTRIBUTE, 0)
	folder = state
	publish()
	state.Parent = ReplicatedStorage

	local remote = Instance.new("RemoteEvent")
	remote.Name = BotConfig.REMOTE
	remote.OnServerEvent:Connect(onRequest)
	remote.Parent = ReplicatedStorage

	FighterSpawner.onCrowd(onCrowd)
	FighterSpawner.onEntered(onEntered)
	Players.PlayerAdded:Connect(publish)
	Players.PlayerRemoving:Connect(function(player)
		allowances[player] = nil
		intents[player] = nil
		if owner == player then
			clear()
		end
		publish()
	end)

	MatchService.onRestart(function()
		followRemaining()
		for _, bot in bots do
			if bot.fighter then
				ServerFighter.respawn(bot.fighter, false)
			end
		end
	end)

	RunService.Heartbeat:Connect(function(dt: number)
		if next(bots) == nil then
			return
		end
		debug.profilebegin("Bots")
		local started = os.clock()
		sights = BotSight.all()
		for _, bot in bots do
			if bot.fighter then
				ServerFighter.update(bot.fighter, dt)
			end
		end
		probe(os.clock() - started)
		debug.profileend()
	end)
end

return BotService
