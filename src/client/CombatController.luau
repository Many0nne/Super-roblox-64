-- Combat du joueur local : annonce au serveur les coups lancés et le bouclier (levé, baissé, cassé), cherche les
-- cibles touchées à chaque tick de la simulation et les lui signale, et applique au combattant local les éjections
-- et les coups bloqués que le serveur lui envoie. Le serveur reste la référence des pourcentages, des vies, de la
-- réserve du bouclier et de l'éjection appliquée. Voir docs/combat.md, « Réseau ».
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Characters = require(Shared.Characters)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local DebugConfig = require(Shared.DebugConfig)
local EjectionMeter = require(Shared.Combat.EjectionMeter)
local Fighter = require(Shared.Combat.Fighter)
local GameConfig = require(Shared.GameConfig)
local Knockback = require(Shared.Combat.Knockback)
local MovementConfig = require(Shared.MovementConfig)
local Moves = require(Shared.Combat.Moves)
local StageGeometry = require(Shared.StageGeometry)
local StageTypes = require(Shared.Stages.Types)
local Types = require(Shared.Combat.Types)

local MovementController = require(script.Parent.MovementController)

local CombatController = {}

-- Cette méthode permet de retrouver le personnage joué par un modèle de combattant lorsqu'on a besoin de sa boîte
-- ou de son kit : l'attribut écrit par le serveur, sinon le personnage par défaut.
local function characterOf(model: Instance)
	local id = model:GetAttribute(CombatConfig.CHARACTER_ATTRIBUTE)
	return (if typeof(id) == "string" then Characters[id] else nil) or Characters[GameConfig.DEFAULT_CHARACTER]
end

-- Cette méthode permet de savoir si la partie accepte les coups lorsqu'on cherche des cibles : pas entre deux
-- parties.
local function matchIsPlaying(): boolean
	local folder = ReplicatedStorage:FindFirstChild(CombatConfig.MATCH_FOLDER)
	return folder ~= nil and folder:GetAttribute(CombatConfig.PHASE_ATTRIBUTE) == CombatConfig.PHASE_PLAYING
end

-- Cette méthode permet de lister les combattants que le joueur local peut toucher lorsqu'un de ses coups est
-- actif : les autres modèles en jeu, là où ce client les voit, sauf ceux que protège l'invulnérabilité.
local function collectTargets(own: Model): { Fighter.Target }
	local targets = {}
	if not matchIsPlaying() then
		return targets
	end
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		local root = model:FindFirstChild("HumanoidRootPart")
		local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
		if
			model ~= own
			and root
			and root:IsA("BasePart")
			and typeof(rootHeight) == "number"
			and not model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME)
		then
			table.insert(targets, {
				id = model,
				x = root.Position.X,
				y = root.Position.Y - rootHeight,
				hurtbox = characterOf(model).hurtbox,
			})
		end
	end
	return targets
end

-- Cette méthode permet de brancher le combat du joueur local lorsque le client démarre : elle suit sa simulation
-- tick par tick pour annoncer ses coups, signaler ceux qui touchent et lui faire encaisser ceux qu'il reçoit.
function CombatController.start(stage: StageTypes.Stage)
	local remote = ReplicatedStorage:WaitForChild(CombatConfig.REMOTE) :: RemoteEvent
	-- Éjections et coups bloqués envoyés par le serveur, appliqués au tick suivant de la simulation
	local launches: { Types.Launch } = {}
	local blocks: { Types.Block } = {}
	-- Dernier coup annoncé, et modèle pour lequel il l'a été (un nouveau personnage repart de zéro)
	local announcedSeq = 0
	local announcedChargeSeq = 0
	local announcedModel: Model? = nil
	local meter = EjectionMeter.new()

	remote.OnClientEvent:Connect(function(action, first, second, third, fourth, fifth)
		if
			action == CombatConfig.ACTION_LAUNCH
			and typeof(first) == "number"
			and typeof(second) == "number"
			and typeof(third) == "number"
			and typeof(fourth) == "number"
		then
			table.insert(launches, { vx = first, vy = second, hitstun = third, hitlag = fourth })
		elseif
			action == CombatConfig.ACTION_BLOCK
			and typeof(first) == "number"
			and typeof(second) == "number"
			and typeof(third) == "number"
			and typeof(fourth) == "number"
			and typeof(fifth) == "boolean"
		then
			table.insert(blocks, { vx = first, stun = second, hitlag = third, shield = fourth, broken = fifth })
		end
	end)

	MovementController.onFighterTick(function(previous: Fighter.State, current: Fighter.State, model: Model)
		local state = current
		local character = characterOf(model)
		local probing = RunService:IsStudio() and Workspace:GetAttribute(DebugConfig.COMBAT_PROBE_ATTRIBUTE) == true
		if model ~= announcedModel then
			announcedModel = model
			announcedSeq = 0
			announcedChargeSeq = 0
			table.clear(launches)
			table.clear(blocks)
			meter.record = nil
		end

		-- Coups reçus, bloqués puis non bloqués : le dernier l'emporte s'il y en a plusieurs dans le même tick
		local tuning = CombatTuning.current()
		for _, block in blocks do
			state = Fighter.applyBlock(state, block)
		end
		table.clear(blocks)
		for _, launch in launches do
			if probing then
				EjectionMeter.begin(meter, state.body.x, state.body.y, launch, "joueur local")
			end
			state = Fighter.applyHit(state, launch, tuning)
		end
		table.clear(launches)

		-- Bouclier : levé, baissé, ou cassé en le tenant (une casse par un coup bloqué vient du serveur, qui la connaît)
		local wasShielding, isShielding = Fighter.isShielding(previous), Fighter.isShielding(state)
		if isShielding and not wasShielding then
			remote:FireServer(CombatConfig.ACTION_SHIELD, CombatConfig.SHIELD_UP)
		elseif wasShielding and not isShielding then
			local broken = state.name == Fighter.States.ShieldBreak and state.hitlag == 0
			remote:FireServer(
				CombatConfig.ACTION_SHIELD,
				if broken then CombatConfig.SHIELD_BREAK else CombatConfig.SHIELD_DOWN
			)
		end

		-- Annonces : départ d'un coup, et fin quand il est interrompu avant son terme (atterrissage, coup reçu)
		if state.moveId and state.moveSeq ~= announcedSeq then
			announcedSeq = state.moveSeq
			remote:FireServer(CombatConfig.ACTION_START, state.moveId, state.body.facing)
		elseif previous.moveId and not state.moveId then
			local move = character.moves[previous.moveId]
			if move and previous.moveTick + 1 < Moves.duration(move, previous.charge) then
				remote:FireServer(CombatConfig.ACTION_END)
			end
		end
		-- Smash : sa charge, une fois, au tick où elle cesse (0 s'il est sorti aussitôt). Le serveur la compare à
		-- la durée qu'il a mesurée depuis le départ du coup
		local ongoing = if state.moveId then character.moves[state.moveId] else nil
		if ongoing and ongoing.chargeable and not state.charging and state.moveSeq ~= announcedChargeSeq then
			announcedChargeSeq = state.moveSeq
			remote:FireServer(CombatConfig.ACTION_CHARGE, state.charge)
		end

		-- Coups portés : l'attaquant se fige tout de suite, le serveur décide des dégâts et de l'éjection
		if state.moveId then
			for _, strike in Fighter.detectHits(state, character, collectTargets(model)) do
				state = Fighter.registerHit(state, strike.id, Knockback.hitlag(strike.hit, tuning))
				remote:FireServer(CombatConfig.ACTION_HIT, strike.id, strike.hitbox)
			end
		end

		if meter.record then
			local outside = StageGeometry.isOutsideBlastZone(stage, state.body.x, state.body.y)
			local record = EjectionMeter.push(meter, state, outside)
			if record then
				print("[éjection] " .. EjectionMeter.describe(record, MovementConfig.TICK_DURATION))
			end
		end
		return state
	end)
end

return CombatController
