-- Effets visuels côté serveur : il n'en dessine aucun, il les annonce. Coups et pertes de vie, qu'il décide, partent
-- vers les clients ; les effets de déplacement viennent du client qui simule le combattant (ou du mannequin, simulé
-- ici), sont contrôlés puis relayés aux autres clients. Voir docs/effects.md.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EffectEvents = require(ReplicatedStorage.Shared.EffectEvents)
local EffectsConfig = require(ReplicatedStorage.Shared.EffectsConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)

local EffectsService = {}

local remote: RemoteEvent? = nil
local motionRemote: UnreliableRemoteEvent? = nil
local buckets: { [Player]: EffectEvents.Bucket } = {}

-- Cette méthode permet d'envoyer un message à tous les clients, sauf `except` (celui qui a déjà affiché l'effet).
local function broadcast(event: RemoteEvent | UnreliableRemoteEvent, except: Player?, ...: any)
	for _, player in Players:GetPlayers() do
		if player ~= except then
			(event :: RemoteEvent):FireClient(player, ...)
		end
	end
end

-- Cette méthode permet d'annoncer l'éclat d'un coup lorsque le serveur l'applique : cible, point touché par rapport à
-- ses pieds, direction (radians) et force, bloqué ou non. `except` : le client de l'attaquant, qui l'a déjà affiché.
function EffectsService.strike(
	except: Player?,
	model: Model,
	dx: number,
	dy: number,
	angle: number,
	strength: number,
	blocked: boolean
)
	if remote then
		broadcast(remote, except, EffectsConfig.ACTION_STRIKE, model, dx, dy, angle, strength, blocked)
	end
end

-- Cette méthode permet d'annoncer l'éclat de deux attaques qui se croisent lorsque le serveur l'a jugé : point du plan, dégâts
-- de ce qui est annulé. Personne ne l'a prédit : tous les clients le reçoivent.
function EffectsService.clash(x: number, y: number, damage: number)
	if remote then
		broadcast(remote, nil, EffectsConfig.ACTION_CLASH, x, y, damage)
	end
end

-- Cette méthode permet d'annoncer la perte d'une vie lorsqu'un combattant sort des limites : point de sortie et
-- couleur du combattant.
function EffectsService.knockOut(x: number, y: number, color: Color3)
	if remote then
		broadcast(remote, nil, EffectsConfig.ACTION_KNOCK_OUT, x, y, color)
	end
end

-- Cette méthode permet de faire trembler l'image de tous les joueurs lorsqu'un évènement le demande (`force` : QuakeConfig.Forces).
-- `except` : celui dont la simulation l'a déjà montré.
function EffectsService.quake(force: number, except: Player?)
	if remote then
		broadcast(remote, except, EffectsConfig.ACTION_QUAKE, force)
	end
end

-- Cette méthode permet d'annoncer un effet de déplacement lorsqu'un combattant simulé par le serveur (mannequin) le
-- produit, ou de relayer celui d'un joueur aux autres (`except` : ce joueur).
function EffectsService.motion(motion: EffectEvents.Motion, except: Player?)
	if motionRemote then
		broadcast(motionRemote, except, motion.kind, motion.x, motion.y, motion.direction, motion.strength)
	end
end

-- Cette méthode permet de trouver les pieds du combattant d'un joueur, vus par le serveur, lorsqu'il annonce un
-- effet ; nil s'il n'est pas en jeu.
local function feetOf(player: Player): (number?, number?)
	local character = player.Character
	if not character or not CollectionService:HasTag(character, GameConfig.FIGHTER_TAG) then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local rootHeight = character:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		return nil, nil
	end
	return root.Position.X, root.Position.Y - rootHeight
end

-- Cette méthode permet de créer les RemoteEvent des effets et de relayer ceux des joueurs lorsque le serveur démarre.
function EffectsService.start()
	local event = Instance.new("RemoteEvent")
	event.Name = EffectsConfig.REMOTE
	event.Parent = ReplicatedStorage
	remote = event

	local motionEvent = Instance.new("UnreliableRemoteEvent")
	motionEvent.Name = EffectsConfig.MOTION_REMOTE
	motionEvent.OnServerEvent:Connect(function(player, kind, x, y, direction, strength)
		local bucket = buckets[player]
		if not bucket then
			bucket = { tokens = EffectsConfig.MOTION_BURST, at = os.clock() }
			buckets[player] = bucket
		end
		if not EffectEvents.take(bucket, os.clock()) then
			return
		end
		local fromX, fromY = feetOf(player)
		if not fromX or not fromY then
			return
		end
		local motion = EffectEvents.checkMotion(kind, x, y, direction, strength, fromX, fromY)
		if motion then
			EffectsService.motion(motion, player)
		end
	end)
	motionEvent.Parent = ReplicatedStorage
	motionRemote = motionEvent

	Players.PlayerRemoving:Connect(function(player)
		buckets[player] = nil
	end)
end

return EffectsService
