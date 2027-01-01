-- Personnage choisi par chaque joueur (issue #83) : le serveur reçoit les demandes de l'écran de sélection, les juge
-- (Shared.CharacterChoice), les applique ou les retient, et publie l'état en attributs du Player. Le choix dure tant que le
-- joueur reste connecté. Server.FighterSpawner lit ici le personnage à faire apparaître. Voir docs/combat.md, « Choix du
-- personnage ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CharacterChoice = require(ReplicatedStorage.Shared.CharacterChoice)
local CharacterRegistry = require(ReplicatedStorage.Shared.CharacterRegistry)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SelectionConfig = require(ReplicatedStorage.Shared.SelectionConfig)

local CharacterService = {}

-- Ce que l'apparition des joueurs (Server.FighterSpawner) apporte au choix : la situation d'un joueur, et sa réapparition
-- immédiate, sans vie perdue
export type Spawner = {
	situation: (Player) -> CharacterChoice.Situation,
	respawn: (Player) -> (),
}

local choices: { [Player]: CharacterChoice.Choice } = {}
local spawner: Spawner? = nil

-- Cette méthode permet de lire le choix d'un joueur lorsqu'il apparaît ou demande un personnage : celui par défaut au début.
local function choiceOf(player: Player): CharacterChoice.Choice
	return choices[player] or CharacterChoice.new(GameConfig.DEFAULT_CHARACTER)
end

-- Cette méthode permet de retenir un choix et de le publier lorsqu'il change : les boutons du joueur ne lisent que ces
-- attributs.
local function store(player: Player, choice: CharacterChoice.Choice)
	choices[player] = choice
	player:SetAttribute(SelectionConfig.PLAYED_ATTRIBUTE, choice.played)
	player:SetAttribute(SelectionConfig.REQUESTED_ATTRIBUTE, choice.requested)
	player:SetAttribute(SelectionConfig.HELD_ATTRIBUTE, if choice.requested and not choice.waiting then true else nil)
end

-- Cette méthode permet d'appliquer le résultat d'un jugement lorsqu'une demande arrive ou n'attend plus : le choix est
-- retenu, et le joueur réapparaît si c'est permis maintenant.
local function apply(player: Player, choice: CharacterChoice.Choice, now: boolean)
	if choice ~= choices[player] then
		store(player, choice)
	end
	if now and spawner then
		task.spawn(spawner.respawn, player)
	end
end

-- Cette méthode permet de donner le personnage d'un joueur lorsqu'il commence à apparaître : celui qu'il a demandé, qui
-- devient alors celui qu'il joue.
function CharacterService.take(player: Player): CharacterTypes.Character
	local choice = CharacterChoice.appear(choiceOf(player))
	store(player, choice)
	return CharacterRegistry.find(choice.played) :: CharacterTypes.Character
end

-- Cette méthode permet de publier le choix d'un joueur lorsqu'il arrive au menu ou y revient : rien ne le retient plus, sa demande en
-- attente devient son personnage.
function CharacterService.settle(player: Player)
	store(player, CharacterChoice.appear(choiceOf(player)))
end

-- Cette méthode permet d'oublier le choix d'un joueur lorsqu'il quitte le jeu.
function CharacterService.forget(player: Player)
	choices[player] = nil
end

-- Cette méthode permet de traiter la demande d'un client lorsqu'elle arrive : un identifiant inconnu ou d'un autre type est
-- ignoré, comme une demande d'un joueur déjà parti.
local function onRequest(player: Player, id: unknown)
	local character = CharacterRegistry.find(id)
	if character and player.Parent and spawner then
		apply(player, CharacterChoice.request(choiceOf(player), character.id, spawner.situation(player)))
	end
end

-- Cette méthode permet de rejuger les demandes qui attendaient un instant lorsqu'une image serveur passe.
local function settleAll()
	if not spawner then
		return
	end
	for player, choice in choices do
		if choice.waiting then
			-- Tant qu'elle attend, rien à retenir ni à publier
			local settled, now = CharacterChoice.settle(choice, spawner.situation(player))
			if now or not settled.waiting then
				apply(player, settled, now)
			end
		end
	end
end

-- Cette méthode permet d'ouvrir le choix du personnage lorsque le serveur démarre.
function CharacterService.start(source: Spawner)
	spawner = source
	local remote = Instance.new("RemoteEvent")
	remote.Name = SelectionConfig.REMOTE
	remote.OnServerEvent:Connect(onRequest)
	remote.Parent = ReplicatedStorage
	RunService.Heartbeat:Connect(settleAll)
end

return CharacterService
