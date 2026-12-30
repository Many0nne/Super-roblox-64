-- Ce que les bots voient des autres combattants (issue #145) : seulement ce que le serveur publie à tous les clients (place du corps,
-- attributs du modèle, pourcentage du HUD), jamais les entrées ni la simulation d'un joueur. Voir docs/bots.md.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterRegistry = require(ReplicatedStorage.Shared.CharacterRegistry)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Downed = require(ReplicatedStorage.Shared.Combat.Downed)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LedgeConfig = require(ReplicatedStorage.Shared.LedgeConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Shield = require(ReplicatedStorage.Shared.Combat.Shield)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local Types = require(ReplicatedStorage.Shared.Bots.Types)

local MatchService = require(script.Parent.Parent.MatchService)

local BotSight = {}

-- Annonces du rebord qui disent qu'un combattant y pend encore
local HANGING = ":" .. LedgeConfig.Kinds.Hang

-- Cette méthode permet de décrire un combattant tel qu'on le voit lorsqu'une image serveur passe ; nil s'il n'a pas de corps.
local function see(model: Model): Types.Sight?
	local id = model:GetAttribute(CombatConfig.COMBATANT_ATTRIBUTE)
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if typeof(id) ~= "string" or typeof(rootHeight) ~= "number" or not root or not root:IsA("BasePart") then
		return nil
	end
	local moveValue = model:GetAttribute(CombatConfig.MOVE_ATTRIBUTE)
	local seq, move = string.match(if typeof(moveValue) == "string" then moveValue else "", "^(%d+):(%a+)")
	local shield = Shield.parseAnnouncement(model:GetAttribute(ShieldConfig.ATTRIBUTE))
	local ledge = model:GetAttribute(LedgeConfig.ATTRIBUTE)
	local downKind = Downed.parse(model:GetAttribute(DownConfig.ATTRIBUTE))
	return {
		id = id,
		x = root.Position.X,
		y = root.Position.Y - rootHeight,
		facing = if root.CFrame.LookVector.X < 0 then -1 else 1,
		character = CharacterRegistry.of(model),
		moveSeq = tonumber(seq) or 0,
		move = move,
		shielding = shield == ShieldConfig.KIND_UP,
		-- Son bouclier vient de casser : rien ne le touche avant qu'il soit relevé
		invulnerable = model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) ~= nil or Downed.isBreak(downKind),
		dizzy = shield == ShieldConfig.KIND_BREAK and not Downed.isBreak(downKind),
		down = downKind == DownConfig.Kinds.Crash,
		hanging = typeof(ledge) == "string" and string.find(ledge, HANGING, 1, true) ~= nil,
		percent = MatchService.percent(id),
	}
end

-- Cette méthode permet de relever tous les combattants en jeu lorsqu'une image serveur passe : un seul relevé sert à tous les bots.
function BotSight.all(): { Types.Sight }
	local sights = {}
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		local sight = if model:IsA("Model") then see(model) else nil
		if sight then
			table.insert(sights, sight)
		end
	end
	-- Ordre fixe : deux adversaires à égale distance ne s'échangent pas la place de cible
	table.sort(sights, function(first, second)
		return first.id < second.id
	end)
	return sights
end

-- Cette méthode permet d'ôter un bot de ce qui est vu lorsqu'il décide : il ne se vise pas lui-même.
function BotSight.others(sights: { Types.Sight }, id: string): { Types.Sight }
	local others = {}
	for _, sight in sights do
		if sight.id ~= id then
			table.insert(others, sight)
		end
	end
	return others
end

return BotSight
