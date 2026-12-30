-- Bots d'entraînement (issue #145), dans le jeu publié comme dans Studio : le serveur reçoit les demandes du joueur, les juge
-- (Shared.Bots.BotRules), crée et retire les bots (Server.ServerFighter), et publie l'état que l'interface affiche. Un bot ne fait que
-- remplir des entrées (Shared.Bots.Drills, Shared.Bots.Brain) : le reste est la simulation de tout le monde. Voir docs/bots.md.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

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

-- Bot en jeu : son combattant, son point d'apparition, son entrée publiée, et ce qu'il retient pour décider
type Bot = {
	fighter: ServerFighter.ServerFighter,
	slot: number,
	name: string,
	entry: Configuration,
	drill: Drills.Memory,
	brain: Brain.Memory,
}

local folder: Folder? = nil
local currentStage: StageTypes.Stage? = nil
local bots: { [string]: Bot } = {}
-- Points d'apparition réservés aux bots en cours de création, et noms qu'ils porteront
local reserved: { [number]: string } = {}
-- Change quand tous les bots sont retirés : un bot dont la création avait commencé avant n'entre pas en jeu
local session = 0
local behavior: string = BotConfig.DEFAULT_BEHAVIOR
local level: string = BotConfig.DEFAULT_LEVEL
-- Pourcentage rendu aux bots à chaque réapparition, à l'entraînement
local chosenPercent = 0
local mode: string = Modes.Solo
local allowances: { [Player]: BotRules.Allowance } = {}
-- Combattants vus à cette image, relevés une fois pour tous les bots
local sights: { Types.Sight } = {}
-- Sonde de debug : temps passé (secondes) et images depuis le dernier relevé écrit
local spent, frames, worst = 0, 0, 0

-- Cette méthode permet de compter les entrées d'une table lorsqu'on cherche combien de bots sont en jeu ou en création.
local function countOf(entries: { [any]: any }): number
	local count = 0
	for _ in entries do
		count += 1
	end
	return count
end

-- Cette méthode permet de publier les réglages en cours lorsqu'ils changent : l'interface ne lit que ces attributs.
local function publish()
	local state = folder :: Folder
	state:SetAttribute(BotConfig.COUNT_ATTRIBUTE, countOf(bots))
	state:SetAttribute(BotConfig.BEHAVIOR_ATTRIBUTE, behavior)
	state:SetAttribute(BotConfig.LEVEL_ATTRIBUTE, level)
	state:SetAttribute(BotConfig.PERCENT_ATTRIBUTE, chosenPercent)
	state:SetAttribute(BotConfig.AVAILABLE_ATTRIBUTE, #Players:GetPlayers() == 1)
end

-- Cette méthode permet de changer de partie lorsque les bots en jeu ou leur comportement changent : à l'entraînement personne ne perd
-- de vie ; contre des bots qui se battent, une vraie partie commence, vies pleines.
local function applyMode()
	local following = BotRules.modeOf(countOf(bots), behavior)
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
local function think(bot: Bot, input: Types.Input, tick: number)
	local fighter = bot.fighter
	local world = { character = fighter.character, stage = currentStage :: StageTypes.Stage, tick = tick }
	local others = BotSight.others(sights, fighter.id)
	if behavior == Behaviors.Fight then
		Brain.think(bot.brain, fighter.state, input, others, world, BotConfig.LEVELS[level])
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
	for slot in reserved do
		used[slot] = true
	end
	return used
end

-- Cette méthode permet de donner les noms déjà portés lorsqu'on nomme un bot.
local function takenNames(): { [string]: boolean }
	local taken = {}
	for _, bot in bots do
		taken[bot.name] = true
	end
	for _, name in reserved do
		taken[name] = true
	end
	return taken
end

-- Cette méthode permet de faire entrer un bot en jeu lorsque le joueur en demande un. Le chargement de son corps attend le réseau : si
-- tout a été retiré ou qu'un autre joueur est arrivé entre-temps, il n'entre pas.
local function add(player: Player, character: CharacterTypes.Character)
	local stage = currentStage :: StageTypes.Stage
	local slot = BotRules.freeSlot(usedSlots(player), #stage.spawnPoints)
	if not slot then
		return
	end
	local id, name = BotConfig.ID_PREFIX .. slot, BotRules.nameOf(character.id, takenNames())
	local color, started = FighterSpawner.slotColor(slot), session
	reserved[slot] = name
	local bot: Bot
	local fighter = ServerFighter.new({
		id = id,
		name = name,
		modelName = id,
		color = color,
		order = BotConfig.HUD_ORDER + slot,
		stage = stage,
		spawn = stage.spawnPoints[slot],
		character = character,
		think = function(_, input, tick)
			think(bot, input, tick)
		end,
		-- À l'entraînement, le joueur peut le frapper dès qu'il quitte son socle
		leavesBare = function()
			return mode == Modes.Training
		end,
		onPlaced = function()
			local seed = os.clock() * 1000 + slot
			bot.drill, bot.brain = Drills.newMemory(seed), Brain.newMemory(seed)
			if mode ~= Modes.Match then
				MatchService.setPercent(id, chosenPercent)
			end
		end,
	})
	if started ~= session then
		-- Sa place a déjà été rendue, et peut servir à un autre
		if fighter then
			ServerFighter.destroy(fighter)
		end
		return
	end
	reserved[slot] = nil
	if not fighter then
		return
	end
	local entry = Instance.new("Configuration")
	entry.Name = id
	entry:SetAttribute(BotConfig.CHARACTER_ATTRIBUTE, character.id)
	entry:SetAttribute(BotConfig.COLOR_ATTRIBUTE, color)
	bot = {
		fighter = fighter,
		slot = slot,
		name = name,
		entry = entry,
		drill = Drills.newMemory(slot),
		brain = Brain.newMemory(slot),
	}
	bots[id] = bot
	-- Il a des vies comme un joueur ; l'entraînement les met de côté pour tout le monde
	ServerFighter.join(fighter, true)
	entry.Parent = folder
	applyMode()
	publish()
end

-- Cette méthode permet de retirer un bot du jeu lorsqu'on le demande.
local function drop(id: string)
	local bot = bots[id]
	if bot then
		bots[id] = nil
		ServerFighter.destroy(bot.fighter)
		bot.entry:Destroy()
	end
end

-- Cette méthode permet de retirer tous les bots lorsque le joueur le demande ou n'est plus seul, ceux en création compris.
local function clear()
	if mode == Modes.Solo and countOf(reserved) == 0 then
		return
	end
	session += 1
	table.clear(reserved)
	-- D'abord l'entraînement : retirer les bots un à un ne doit pas désigner un vainqueur
	if countOf(bots) > 0 then
		MatchService.setTraining(true)
	end
	for id in table.clone(bots) do
		drop(id)
	end
	mode = Modes.Solo
	chosenPercent = 0
	MatchService.setTraining(false)
	publish()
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

-- Cette méthode permet de traiter la demande d'un client lorsqu'elle arrive : trop nombreuse, insensée ou interdite, elle est ignorée.
local function onRequest(player: Player, action: unknown, value: unknown)
	local allowance, passes = BotRules.spend(allowances[player], os.clock())
	allowances[player] = allowance
	if not passes or not BotRules.isValid(action, value) then
		return
	end
	local situation = { players = #Players:GetPlayers(), bots = countOf(bots), loading = countOf(reserved) }
	if not BotRules.isAllowed(action :: string, situation) then
		return
	end
	if action == Actions.Add then
		add(player, CharacterRegistry.find(value) :: CharacterTypes.Character)
		return
	elseif action == Actions.Remove then
		drop(value :: string)
		-- Un autre se charge encore : il entrera, seule la partie change en attendant
		if countOf(bots) == 0 and countOf(reserved) == 0 then
			clear()
		else
			applyMode()
		end
	elseif action == Actions.Clear then
		clear()
	elseif action == Actions.Behavior then
		setBehavior(value :: string)
	elseif action == Actions.Level then
		level = value :: string
	elseif action == Actions.Percent then
		setPercent(value :: number)
	elseif action == Actions.Reset then
		chosenPercent = 0
		MatchService.resetPercents()
	end
	publish()
end

-- Cette méthode permet de rendre la place aux joueurs lorsqu'un autre arrive : les bots partent, avec un message.
local function onPlayerAdded()
	if #Players:GetPlayers() > 1 and countOf(bots) + countOf(reserved) > 0 then
		clear()
		local state = folder :: Folder
		state:SetAttribute(BotConfig.EVICTED_ATTRIBUTE, (state:GetAttribute(BotConfig.EVICTED_ATTRIBUTE) :: number) + 1)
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
				countOf(bots),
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

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player)
		allowances[player] = nil
		-- Il compte encore pendant cet événement
		task.defer(function()
			if #Players:GetPlayers() == 0 then
				clear()
			end
			publish()
		end)
	end)

	MatchService.onRestart(function()
		for _, bot in bots do
			ServerFighter.respawn(bot.fighter, false)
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
			ServerFighter.update(bot.fighter, dt)
		end
		probe(os.clock() - started)
		debug.profileend()
	end)
end

return BotService
