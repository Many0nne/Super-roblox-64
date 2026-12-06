-- Apparition des joueurs sur les points du stage, et réapparition après une sortie des limites ou une mort.
-- Les vies arrivent avec le combat : pour l'instant, sortir des limites fait simplement réapparaître.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local FighterSpawner = {}

-- Point d'apparition occupé par chaque joueur (index dans stage.spawnPoints)
local slots: { [Player]: number } = {}
-- Joueurs en attente de réapparition : ils ne sont plus cadrés ni contrôlés pour les limites
local respawning: { [Player]: boolean } = {}

-- Cette méthode permet d'attribuer à un joueur le premier point d'apparition libre lorsqu'il rejoint la partie ;
-- au-delà du nombre de points, les joueurs se partagent les points à tour de rôle.
local function claimSlot(player: Player, stage: Types.Stage): number
	local used = {}
	for _, slot in slots do
		used[slot] = true
	end
	local count = #stage.spawnPoints
	local slot = (#Players:GetPlayers() - 1) % count + 1
	for index = 1, count do
		if not used[index] then
			slot = index
			break
		end
	end
	slots[player] = slot
	return slot
end

-- Cette méthode permet de poser un personnage sur un point d'apparition (pieds sur le point, tourné dans le
-- sens prévu, dans le plan de combat) lorsqu'il vient d'être chargé.
local function placeOnSpawn(character: Model, spawn: Types.SpawnPoint)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	local position = Vector3.new(spawn.x, spawn.y + humanoid.HipHeight + root.Size.Y / 2, GameConfig.PLANE_Z)
	character:PivotTo(CFrame.lookAt(position, position + Vector3.new(spawn.facing, 0, 0)))
end

-- Cette méthode permet de retirer un combattant du jeu puis de le faire réapparaître après le délai prévu
-- lorsqu'il sort des limites ou meurt ; pendant ce délai la caméra ne le cadre plus.
local function knockOut(player: Player, stage: Types.Stage)
	if respawning[player] then
		return
	end
	respawning[player] = true
	if player.Character then
		CollectionService:RemoveTag(player.Character, GameConfig.FIGHTER_TAG)
	end
	task.delay(GameConfig.RESPAWN_DELAY, function()
		if player.Parent then
			FighterSpawner.spawn(player, stage)
		end
		-- Seulement après le chargement : tant qu'il dure, l'ancien personnage est encore hors limites et
		-- déclencherait une deuxième réapparition
		respawning[player] = nil
	end)
end

-- Cette méthode permet de charger le personnage d'un joueur et de le placer sur son point d'apparition
-- lorsqu'il rejoint la partie ou réapparaît.
function FighterSpawner.spawn(player: Player, stage: Types.Stage)
	-- LoadCharacterAsync échoue si le joueur part pendant le chargement
	local ok = pcall(player.LoadCharacterAsync, player)
	local character = player.Character
	if not ok or not character then
		return
	end
	local slot = slots[player] or claimSlot(player, stage)
	placeOnSpawn(character, stage.spawnPoints[slot])
	CollectionService:AddTag(character, GameConfig.FIGHTER_TAG)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.Died:Once(function()
			knockOut(player, stage)
		end)
	end
end

-- Cette méthode permet de faire réapparaître les combattants sortis des limites d'éjection lorsqu'une image
-- serveur passe.
local function checkBlastZone(stage: Types.Stage)
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and not respawning[player] then
			if StageGeometry.isOutsideBlastZone(stage, root.Position.X, root.Position.Y) then
				knockOut(player, stage)
			end
		end
	end
end

-- Cette méthode permet de prendre en charge l'apparition de tous les joueurs lorsque le serveur démarre :
-- le chargement automatique de Roblox est coupé, chaque personnage est placé sur un point du stage.
function FighterSpawner.start(stage: Types.Stage)
	Players.CharacterAutoLoads = false

	Players.PlayerAdded:Connect(function(player)
		FighterSpawner.spawn(player, stage)
	end)
	Players.PlayerRemoving:Connect(function(player)
		slots[player] = nil
		respawning[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(FighterSpawner.spawn, player, stage)
	end

	RunService.Heartbeat:Connect(function()
		checkBlastZone(stage)
	end)
end

return FighterSpawner
