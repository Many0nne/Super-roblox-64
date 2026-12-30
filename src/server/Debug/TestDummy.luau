-- Mannequin de test (Studio seulement) : un combattant simulé par le serveur (Server.ServerFighter), sans entrées. Il encaisse les
-- coups, est éjecté, sort des limites et réapparaît ; la caméra le cadre. On le pilote par ses attributs (PlanePosition, Enabled,
-- DebugPercent, Participant, DebugShield, DebugBehavior, DebugRecovery, DebugNudge) ou par les touches de debug du client. Il peut
-- aussi attaquer de lui-même (DebugBehavior, issue #29). Il se retire quand des bots d'entraînement entrent en jeu. Voir
-- docs/stage-camera.md et docs/combat.md. Pour essayer le contre (issue #75), il sait aussi tirer son spécial neutre, et
-- contrer lui-même (il joue alors le personnage qui a un contre). Pour les attaques qui se croisent (issue #97), il répond aux
-- coups au sol du joueur pour que les deux frappent en même temps.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BotConfig = require(ReplicatedStorage.Shared.Bots.BotConfig)
local Characters = require(ReplicatedStorage.Shared.Characters)
local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local EjectionMeter = require(ReplicatedStorage.Shared.Combat.EjectionMeter)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local CombatService = require(script.Parent.Parent.CombatService)
local MatchService = require(script.Parent.Parent.MatchService)
local ServerFighter = require(script.Parent.Parent.ServerFighter)

local TestDummy = {}

local COMBATANT_ID = "Dummy"
local DISPLAY_NAME = "Mannequin"
local BODY_COLOR = Color3.fromRGB(226, 88, 88)
-- Rang du mannequin au HUD : après les joueurs
local HUD_ORDER = 1000
-- Directions qui donnent chaque coup au sol à celui qui répond au joueur ; `side` et `tapSide` : tenue ou impulsion vers lui
local ANSWERS: { [string]: { [string]: any } } = {
	GroundNeutral = {},
	TiltForward = { side = true },
	TiltUp = { up = true },
	TiltDown = { down = true },
	SmashForward = { tapSide = true },
	SmashUp = { tapUp = true },
	SmashDown = { tapDown = true },
}

-- Façon de quitter le sol de chaque réglage de debug (attribut DebugRecovery) : ticks depuis l'écrasement où il agit, et touches
local RECOVERIES: { [string]: { [string]: any } } = {
	stand = { up = true },
	forward = { side = 1 },
	back = { side = -1 },
	attack = { attackPressed = true },
}
-- Ticks qu'il reste allongé avant d'agir
local RECOVERY_DELAY_TICKS = 20

-- Cette méthode permet de donner la valeur qui suit dans une liste lorsqu'une touche de debug fait défiler un attribut.
local function following(values: { string }, current: unknown): string
	return values[(table.find(values, current :: any) or 1) % #values + 1]
end

-- Cette méthode permet de créer le mannequin, de le faire entrer dans la partie et de simuler son combattant à
-- chaque image serveur lorsque le serveur démarre dans Studio.
function TestDummy.start(stage: Types.Stage)
	local meter = EjectionMeter.new()
	-- Dernier coup du joueur auquel il a répondu
	local answered = 0
	local dummy: ServerFighter.ServerFighter
	local model: Model

	-- Cette méthode permet de faire répondre le mannequin au coup au sol du joueur le plus proche (`jab` : par un Direct, sinon
	-- par le même coup) : il part quand il faut pour que les deux fenêtres tombent ensemble, tourné vers lui.
	local function answer(input: any, jab: boolean)
		local state = dummy.state
		local seen = CombatService.attackNear(state.body.x)
		if not seen or seen.key == answered or (seen.move.chargeable and not seen.charge) then
			return
		end
		local slot = if jab then Moves.Slots.GroundNeutral else seen.move.id
		if slot == Moves.Slots.DashAttack then
			slot = Moves.Slots.TiltForward
		end
		local keys = ANSWERS[slot]
		local tick = seen.tick - (seen.charge or 0)
		local ground = Moves.CATEGORY_OF[seen.move.id] == Moves.Categories.Ground
		if not keys or not ground or tick > seen.move.startup + seen.move.active then
			answered = seen.key
			return
		end
		local startup = dummy.character.moves[slot].startup
		local late = tick - (seen.move.startup - startup)
		if late < 0 then
			return
		end
		answered = seen.key
		-- Le tick où il part est déjà le premier du coup
		dummy.skip = math.clamp(math.floor(late) - 1, 0, startup - 1)
		local side = if seen.x >= state.body.x then 1 else -1
		if state.body.grounded and not state.moveId then
			state = table.clone(state)
			state.body = table.clone(state.body)
			state.body.facing = side
			dummy.state = state
		end
		input.attackPressed = true
		input.moveX = if keys.side then side else 0
		input.tapX = if keys.tapSide then side else nil
		for _, key in { "up", "down", "tapUp", "tapDown" } do
			input[key] = keys[key] == true
		end
	end

	-- Cette méthode permet d'ajouter aux entrées du mannequin l'action de son comportement de debug lorsque son
	-- intervalle est écoulé (`tick` : ticks simulés depuis le départ) : un Coup d'élan ou un spécial neutre vers le joueur
	-- le plus proche (direction tenue le tick de l'appui seulement). Le contre, lui, est relancé dès qu'il est fini.
	local function addBehavior(input: any, tick: number)
		local behavior = model:GetAttribute(DebugConfig.DUMMY_BEHAVIOR_ATTRIBUTE)
		if behavior == "counter" then
			input.down = true
			input.special = true
			input.specialPressed = dummy.state.moveId == nil
		elseif behavior == "mirror" or behavior == "jab" then
			answer(input, behavior == "jab")
		elseif tick % DebugConfig.DUMMY_ACTION_PERIOD_TICKS ~= 0 then
			return
		elseif behavior == "attack" or behavior == "projectile" then
			local nearest = ServerFighter.nearestTarget(dummy)
			input.attack = behavior == "attack"
			input.attackPressed = behavior == "attack"
			input.special = behavior == "projectile"
			input.specialPressed = behavior == "projectile"
			if nearest then
				input.moveX = if nearest.x >= dummy.state.body.x then 1 else -1
			end
		end
	end

	-- Cette méthode permet d'ajouter aux entrées du mannequin sa façon de quitter le sol (attribut de debug) lorsqu'il est mis à
	-- terre : bouclier pressé juste avant le sol (rattrapage), ou une action après un court moment allongé.
	local function addRecovery(input: any)
		local state = dummy.state
		local recovery = model:GetAttribute(DebugConfig.DUMMY_RECOVERY_ATTRIBUTE)
		local kind = state.downKind
		if not kind or typeof(recovery) ~= "string" or recovery == "" then
			return
		end
		local facing = state.body.facing
		local tech = string.match(recovery, "^tech(%a*)$")
		if tech and kind == DownConfig.Kinds.Tumble then
			input.shieldTapped = true
			input.moveX = if tech == "forward" then facing elseif tech == "back" then -facing else 0
			return
		end
		local keys = RECOVERIES[recovery]
		if keys and state.name == Fighter.States.Downed and state.ticksInState >= RECOVERY_DELAY_TICKS then
			input.up = keys.up == true
			input.attackPressed = keys.attackPressed == true
			input.moveX = (keys.side or 0) * facing
		end
	end

	-- Cette méthode permet d'ajouter aux entrées du mannequin le coup sec qui le décale (attribut de debug) lorsqu'il est figé par un
	-- coup reçu.
	local function addNudge(input: any)
		local state = dummy.state
		local kind = model:GetAttribute(DebugConfig.DUMMY_NUDGE_ATTRIBUTE)
		local since = state.ticksInState + 1 - DebugConfig.DUMMY_NUDGE_FIRST_TICK
		if not state.pending or since < 0 or since % DebugConfig.DUMMY_NUDGE_PERIOD_TICKS ~= 0 then
			return
		end
		local attacker = ServerFighter.nearestTarget(dummy)
		local side = if attacker and attacker.x < state.body.x then -1 else 1
		if kind == "up" or kind == "down" then
			input.nudge = { x = 0, y = if kind == "up" then 1 else -1, age = 1 }
		elseif kind == "toward" or kind == "away" then
			input.nudge = { x = if kind == "toward" then side else -side, y = 0, age = 1 }
		end
	end

	-- Deuxième point d'apparition : face au premier joueur, près du centre du stage
	local spawn = stage.spawnPoints[math.min(2, #stage.spawnPoints)]
	local created = ServerFighter.new({
		id = COMBATANT_ID,
		name = DISPLAY_NAME,
		modelName = DebugConfig.DUMMY_NAME,
		color = BODY_COLOR,
		order = HUD_ORDER,
		stage = stage,
		spawn = spawn,
		character = Characters[GameConfig.DEFAULT_CHARACTER],
		think = function(_, input, tick)
			-- Aucune touche tenue, sauf le bouclier quand on le lui demande
			input.shield = model:GetAttribute(DebugConfig.DUMMY_SHIELD_ATTRIBUTE) == true
			addBehavior(input, tick)
			addRecovery(input)
			addNudge(input)
		end,
		onLaunch = function(launch, label)
			if Workspace:GetAttribute(DebugConfig.COMBAT_PROBE_ATTRIBUTE) == true then
				EjectionMeter.begin(meter, dummy.state.body.x, dummy.state.body.y, launch, label)
			end
		end,
		onTick = function(outside)
			local record = EjectionMeter.push(meter, dummy.state, outside)
			if record then
				print("[éjection] " .. EjectionMeter.describe(record, MovementConfig.TICK_DURATION))
			end
		end,
		onPlaced = function()
			meter.record = nil
		end,
	})
	if not created then
		return
	end
	dummy = created
	model = dummy.model

	model:SetAttribute(DebugConfig.DUMMY_POSITION_ATTRIBUTE, Vector2.new(spawn.x, spawn.y + dummy.rootHeight))
	model:SetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE, true)
	model:SetAttribute(DebugConfig.DUMMY_PARTICIPANT_ATTRIBUTE, true)
	model:SetAttribute(DebugConfig.DUMMY_PERCENT_ATTRIBUTE, 0)
	model:SetAttribute(DebugConfig.DUMMY_SHIELD_ATTRIBUTE, false)
	model:SetAttribute(DebugConfig.DUMMY_BEHAVIOR_ATTRIBUTE, "")
	model:SetAttribute(DebugConfig.DUMMY_RECOVERY_ATTRIBUTE, "")
	model:SetAttribute(DebugConfig.DUMMY_NUDGE_ATTRIBUTE, "")

	-- Cette méthode permet de savoir si le mannequin est demandé en jeu par son attribut.
	local function isEnabled(): boolean
		return model:GetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE) == true
	end

	-- Cette méthode permet de faire entrer le mannequin dans la partie lorsqu'il est mis en jeu ou que son mode change : avec des
	-- vies comme un joueur, ou hors partie (réapparition sans fin, pour les mesures).
	local function join()
		ServerFighter.join(dummy, model:GetAttribute(DebugConfig.DUMMY_PARTICIPANT_ATTRIBUTE) == true)
	end

	-- Cette méthode permet de traiter une demande de debug du client lorsqu'elle arrive par le RemoteEvent :
	-- "move" vers un point du plan (borné aux limites d'éjection), "toggle", ou "percent" (pourcentage suivant).
	local function onRequest(action: unknown, x: unknown, y: unknown)
		if action == "toggle" then
			model:SetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE, not isEnabled())
		elseif action == "move" and typeof(x) == "number" and typeof(y) == "number" and x == x and y == y then
			local zone = stage.blastZone
			-- Écrit en deux temps : redemander le même point doit aussi téléporter
			model:SetAttribute(DebugConfig.DUMMY_POSITION_ATTRIBUTE, nil)
			model:SetAttribute(
				DebugConfig.DUMMY_POSITION_ATTRIBUTE,
				Vector2.new(math.clamp(x, zone.left, zone.right), math.clamp(y, zone.bottom, zone.top))
			)
		elseif action == "percent" then
			local steps = DebugConfig.DUMMY_PERCENT_STEPS
			local current = MatchService.percent(COMBATANT_ID)
			local percent = steps[1]
			for _, step in steps do
				if step > current then
					percent = step
					break
				end
			end
			model:SetAttribute(DebugConfig.DUMMY_PERCENT_ATTRIBUTE, nil)
			model:SetAttribute(DebugConfig.DUMMY_PERCENT_ATTRIBUTE, percent)
		elseif action == "shield" then
			model:SetAttribute(
				DebugConfig.DUMMY_SHIELD_ATTRIBUTE,
				model:GetAttribute(DebugConfig.DUMMY_SHIELD_ATTRIBUTE) ~= true
			)
		elseif action == "behavior" then
			local behavior =
				following(DebugConfig.DUMMY_BEHAVIORS, model:GetAttribute(DebugConfig.DUMMY_BEHAVIOR_ATTRIBUTE))
			model:SetAttribute(DebugConfig.DUMMY_BEHAVIOR_ATTRIBUTE, behavior)
			print(string.format("[mannequin] comportement : %s", if behavior == "" then "rien" else behavior))
		elseif action == "recovery" then
			local recovery =
				following(DebugConfig.DUMMY_RECOVERIES, model:GetAttribute(DebugConfig.DUMMY_RECOVERY_ATTRIBUTE))
			model:SetAttribute(DebugConfig.DUMMY_RECOVERY_ATTRIBUTE, recovery)
			print(string.format("[mannequin] à terre : %s", if recovery == "" then "se relève seul" else recovery))
		elseif action == "nudge" then
			local nudge = following(DebugConfig.DUMMY_NUDGES, model:GetAttribute(DebugConfig.DUMMY_NUDGE_ATTRIBUTE))
			model:SetAttribute(DebugConfig.DUMMY_NUDGE_ATTRIBUTE, nudge)
			print(string.format("[mannequin] décalage : %s", if nudge == "" then "aucun" else nudge))
		end
	end

	model:GetAttributeChangedSignal(DebugConfig.DUMMY_ENABLED_ATTRIBUTE):Connect(function()
		if isEnabled() then
			join()
		else
			ServerFighter.leave(dummy)
		end
	end)
	model:GetAttributeChangedSignal(DebugConfig.DUMMY_PARTICIPANT_ATTRIBUTE):Connect(function()
		if isEnabled() then
			join()
		end
	end)
	model:GetAttributeChangedSignal(DebugConfig.DUMMY_BEHAVIOR_ATTRIBUTE):Connect(function()
		-- Contrer demande un personnage qui a un contre ; les autres comportements gardent celui par défaut
		local behavior = model:GetAttribute(DebugConfig.DUMMY_BEHAVIOR_ATTRIBUTE)
		ServerFighter.setCharacter(
			dummy,
			Characters[if behavior == "counter"
				then DebugConfig.DUMMY_COUNTER_CHARACTER
				else GameConfig.DEFAULT_CHARACTER]
		)
	end)
	model:GetAttributeChangedSignal(DebugConfig.DUMMY_POSITION_ATTRIBUTE):Connect(function()
		-- Téléportation : le mannequin repart au repos (ou en chute) du point demandé, centre du corps
		local position = model:GetAttribute(DebugConfig.DUMMY_POSITION_ATTRIBUTE)
		if typeof(position) == "Vector2" then
			ServerFighter.place(dummy, position.X, position.Y - dummy.rootHeight)
		end
	end)
	model:GetAttributeChangedSignal(DebugConfig.DUMMY_PERCENT_ATTRIBUTE):Connect(function()
		local percent = model:GetAttribute(DebugConfig.DUMMY_PERCENT_ATTRIBUTE)
		if typeof(percent) == "number" and percent == percent then
			MatchService.setPercent(COMBATANT_ID, percent)
		end
	end)

	join()
	MatchService.onRestart(function()
		ServerFighter.respawn(dummy, false)
	end)

	-- Des bots entrent en jeu : il leur laisse la place, et revient avec leur départ si c'est ce qui l'avait retiré
	local bots = ReplicatedStorage:WaitForChild(BotConfig.FOLDER)
	local withdrawn = false
	bots:GetAttributeChangedSignal(BotConfig.COUNT_ATTRIBUTE):Connect(function()
		local count = bots:GetAttribute(BotConfig.COUNT_ATTRIBUTE)
		if count > 0 and isEnabled() and not withdrawn then
			withdrawn = true
			model:SetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE, false)
		elseif count == 0 and withdrawn then
			withdrawn = false
			model:SetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE, true)
		end
	end)

	local remote = Instance.new("RemoteEvent")
	remote.Name = DebugConfig.DUMMY_REMOTE
	remote.OnServerEvent:Connect(function(_player, action, x, y)
		onRequest(action, x, y)
	end)
	remote.Parent = ReplicatedStorage

	RunService.Heartbeat:Connect(function(dt: number)
		ServerFighter.update(dummy, dt)
	end)
end

return TestDummy
