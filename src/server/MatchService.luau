-- Partie en cours, côté serveur : vies et pourcentage de chaque combattant, élimination, fin de partie et relance.
-- Les règles sont dans Shared.Combat.Match (fonctions pures) ; ce module les applique et publie l'état de la partie
-- dans ReplicatedStorage (CombatConfig.MATCH_FOLDER), que le HUD des clients affiche. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CharacterChoice = require(ReplicatedStorage.Shared.CharacterChoice)
local Match = require(ReplicatedStorage.Shared.Combat.Match)

local MatchService = {}

-- Valeur de l'attribut « vies » d'un combattant hors partie (mannequin de mesure, entraînement) : il réapparaît sans fin
local UNCOUNTED_LIVES = -1

local match = Match.new(CombatConfig.LIVES)
local folder: Folder? = nil
-- Entrée publiée de chaque combattant, et ceux qui comptent dans la partie (les autres n'ont pas de vies)
local entries: { [string]: Instance } = {}
local counted: { [string]: boolean } = {}
local ended = false
-- Entraînement (issue #145) : personne ne perd de vie et la partie ne finit pas
local training = false
-- Compte les relances : une relance prévue qu'une autre a devancée ne compte plus
local round = 0
local joinCount = 0
local restartCallbacks: { () -> () } = {}

-- Cette méthode permet de publier les vies d'un combattant lorsqu'elles changent.
local function publishLives(id: string)
	local entry = entries[id]
	if entry then
		local lives = if counted[id] and not training then Match.livesOf(match, id) else UNCOUNTED_LIVES
		entry:SetAttribute(CombatConfig.LIVES_ATTRIBUTE, lives)
	end
end

-- Cette méthode permet de relancer la partie lorsque le délai de fin est écoulé : tout le monde retrouve ses vies
-- et un pourcentage nul, puis les modules abonnés font réapparaître leurs combattants.
local function restart()
	local state = folder :: Folder
	match = Match.restart(match)
	ended = false
	round += 1
	for id, entry in entries do
		entry:SetAttribute(CombatConfig.PERCENT_ATTRIBUTE, 0)
		publishLives(id)
	end
	state:SetAttribute(CombatConfig.WINNER_ATTRIBUTE, "")
	state:SetAttribute(CombatConfig.PHASE_ATTRIBUTE, CombatConfig.PHASE_PLAYING)
	for _, callback in restartCallbacks do
		task.spawn(callback)
	end
end

-- Cette méthode permet de terminer la partie lorsque les règles la disent finie (`forfeit` : issue d'un abandon) : le vainqueur est
-- publié, les coups ne comptent plus, et la relance est programmée.
local function checkOutcome(forfeit: Match.Outcome?)
	local state = folder
	if ended or training or not state then
		return
	end
	local outcome = Match.outcome(match) or forfeit
	if not outcome then
		return
	end
	ended = true
	local winner = if outcome.winner then entries[outcome.winner] else nil
	local name = if winner then winner:GetAttribute(CombatConfig.NAME_ATTRIBUTE) else nil
	state:SetAttribute(CombatConfig.WINNER_ATTRIBUTE, if typeof(name) == "string" then name else "")
	state:SetAttribute(
		CombatConfig.RESTART_AT_ATTRIBUTE,
		Workspace:GetServerTimeNow() + CombatConfig.MATCH_RESTART_DELAY
	)
	state:SetAttribute(CombatConfig.PHASE_ATTRIBUTE, CombatConfig.PHASE_ENDED)
	local current = round
	task.delay(CombatConfig.MATCH_RESTART_DELAY, function()
		if round == current then
			restart()
		end
	end)
end

-- Cette méthode permet de faire entrer un combattant dans la partie lorsqu'il rejoint le jeu. `isCounted` faux :
-- il a un pourcentage et une entrée au HUD, mais ni vies ni part à la victoire (mannequin de mesure). `order` :
-- rang au HUD, par défaut l'ordre d'arrivée.
function MatchService.join(id: string, name: string, color: Color3, isCounted: boolean, order: number?)
	local state = folder :: Folder
	if entries[id] then
		MatchService.leave(id)
	end
	joinCount += 1
	counted[id] = isCounted
	if isCounted then
		match = Match.join(match, id)
	end
	local entry = Instance.new("Configuration")
	entry.Name = id
	entry:SetAttribute(CombatConfig.NAME_ATTRIBUTE, name)
	entry:SetAttribute(CombatConfig.COLOR_ATTRIBUTE, color)
	entry:SetAttribute(CombatConfig.ORDER_ATTRIBUTE, order or joinCount)
	entry:SetAttribute(CombatConfig.PERCENT_ATTRIBUTE, 0)
	entries[id] = entry
	publishLives(id)
	entry.Parent = state
end

-- Cette méthode permet de retirer un combattant de la partie lorsqu'il la quitte ; s'il ne reste qu'un combattant en jeu, la partie se
-- termine. `forfeits` : un joueur abandonne, le dernier qui reste d'une partie disputée la gagne.
function MatchService.leave(id: string, forfeits: boolean?)
	local entry = entries[id]
	if not entry then
		return
	end
	local contested = MatchService.phase() == CharacterChoice.Phases.Contested
	entries[id] = nil
	counted[id] = nil
	match = Match.leave(match, id)
	entry:Destroy()
	checkOutcome(if forfeits and contested then Match.forfeited(match) else nil)
end

-- Cette méthode permet de donner le numéro de la partie en cours lorsqu'on retient qui l'a quittée : il change à chaque relance.
function MatchService.round(): number
	return round
end

-- Cette méthode permet de savoir si les coups comptent : vrai pendant une partie, faux entre deux parties.
function MatchService.isPlaying(): boolean
	return not ended
end

-- Cette méthode permet de donner l'enjeu de la partie lorsqu'un joueur demande un autre personnage : finie, pas commencée
-- (un seul combattant compte, ou entraînement), ou disputée.
function MatchService.phase(): string
	local count = 0
	for _, isCounted in counted do
		count += if isCounted then 1 else 0
	end
	local Phases = CharacterChoice.Phases
	return if ended then Phases.Ended elseif training or count < 2 then Phases.Alone else Phases.Contested
end

-- Cette méthode permet de savoir si un combattant peut donner et recevoir des coups : il est dans la partie et il
-- lui reste une vie (ou il est hors partie, comme le mannequin de mesure).
function MatchService.isActive(id: string): boolean
	if not entries[id] then
		return false
	end
	return not counted[id] or Match.isAlive(match, id)
end

-- Cette méthode permet de lire le pourcentage de dégâts d'un combattant lorsqu'un coup le touche.
function MatchService.percent(id: string): number
	local entry = entries[id]
	local percent = if entry then entry:GetAttribute(CombatConfig.PERCENT_ATTRIBUTE) else nil
	return if typeof(percent) == "number" then percent else 0
end

-- Cette méthode permet de fixer le pourcentage de dégâts d'un combattant lorsqu'un coup le touche ou qu'un outil
-- de debug le règle ; il est borné de 0 au plafond.
function MatchService.setPercent(id: string, percent: number)
	local entry = entries[id]
	if entry then
		entry:SetAttribute(CombatConfig.PERCENT_ATTRIBUTE, math.clamp(percent, 0, CombatConfig.MAX_PERCENT))
	end
end

-- Cette méthode permet de traiter la sortie des limites d'un combattant : son pourcentage revient à zéro et,
-- pendant une partie, il perd une vie. Retourne vrai s'il réapparaît, faux s'il est éliminé.
function MatchService.knockOut(id: string): boolean
	if not entries[id] then
		return false
	end
	MatchService.setPercent(id, 0)
	if ended or training or not counted[id] then
		return true
	end
	match = Match.loseLife(match, id)
	publishLives(id)
	local alive = Match.isAlive(match, id)
	checkOutcome()
	return alive
end

-- Cette méthode permet de commencer une partie tout de suite lorsque ceux qui la jouent viennent de changer : vies pleines,
-- pourcentages à zéro, tout le monde réapparaît.
function MatchService.startOver()
	restart()
end

-- Cette méthode permet d'entrer dans l'entraînement ou d'en sortir lorsque les bots en jeu ou leur comportement changent : chacun
-- retrouve ses vies, sans réapparaître, sauf si la partie était finie ou quelqu'un éliminé.
function MatchService.setTraining(active: boolean)
	training = active
	local stuck = ended
	for id, isCounted in counted do
		stuck = stuck or (isCounted and not Match.isAlive(match, id))
	end
	if folder then
		folder:SetAttribute(CombatConfig.TRAINING_ATTRIBUTE, if active then true else nil)
	end
	if stuck then
		restart()
		return
	end
	match = Match.restart(match)
	for id in entries do
		publishLives(id)
	end
end

-- Cette méthode permet de remettre tous les pourcentages à zéro lorsqu'un joueur qui s'entraîne le demande.
function MatchService.resetPercents()
	for id in entries do
		MatchService.setPercent(id, 0)
	end
end

-- Cette méthode permet à un module de faire réapparaître ses combattants lorsqu'une nouvelle partie commence.
function MatchService.onRestart(callback: () -> ())
	table.insert(restartCallbacks, callback)
end

-- Cette méthode permet de créer l'état publié de la partie lorsque le serveur démarre, avant l'arrivée des
-- combattants.
function MatchService.start()
	local state = Instance.new("Folder")
	state.Name = CombatConfig.MATCH_FOLDER
	state:SetAttribute(CombatConfig.PHASE_ATTRIBUTE, CombatConfig.PHASE_PLAYING)
	state:SetAttribute(CombatConfig.WINNER_ATTRIBUTE, "")
	state:SetAttribute(CombatConfig.RESTART_AT_ATTRIBUTE, 0)
	state.Parent = ReplicatedStorage
	folder = state
end

return MatchService
