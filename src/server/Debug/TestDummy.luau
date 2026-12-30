-- Mannequin de test (Studio seulement) : un deuxième combattant sans entrées, simulé par le serveur avec la même
-- machine à états que les joueurs (Shared.Combat.Fighter). Il encaisse les coups, est éjecté, sort des limites et
-- réapparaît ; la caméra le cadre. On le pilote par ses attributs (PlanePosition, Enabled, DebugPercent,
-- Participant, DebugShield, DebugBehavior, DebugRecovery, DebugNudge) ou par les touches de debug du client. Il peut aussi attaquer de
-- lui-même (DebugBehavior, issue #29) : ses coups et ses objets sont simulés et appliqués par le serveur. Voir
-- docs/stage-camera.md et docs/combat.md. Pour essayer le contre (issue #75), il sait aussi tirer son spécial neutre, et
-- contrer lui-même (il joue alors le personnage qui a un contre). Pour les attaques qui se croisent (issue #97), il répond aux
-- coups au sol du joueur pour que les deux frappent en même temps.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AnimationPlayback = require(ReplicatedStorage.Shared.AnimationPlayback)
local Animations = require(ReplicatedStorage.Shared.Animations)
local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Characters = require(ReplicatedStorage.Shared.Characters)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CombatTuning = require(ReplicatedStorage.Shared.CombatTuning)
local DebugConfig = require(ReplicatedStorage.Shared.DebugConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local EffectEvents = require(ReplicatedStorage.Shared.EffectEvents)
local EjectionMeter = require(ReplicatedStorage.Shared.Combat.EjectionMeter)
local Fighter = require(ReplicatedStorage.Shared.Combat.Fighter)
local FixedTimestep = require(ReplicatedStorage.Shared.FixedTimestep)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Knockback = require(ReplicatedStorage.Shared.Combat.Knockback)
local Movement = require(ReplicatedStorage.Shared.Movement)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Projectile = require(ReplicatedStorage.Shared.Combat.Projectile)
local RebirthConfig = require(ReplicatedStorage.Shared.RebirthConfig)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local Staleness = require(ReplicatedStorage.Shared.Combat.Staleness)
local StageGeometry = require(ReplicatedStorage.Shared.StageGeometry)
local TrackPlayer = require(ReplicatedStorage.Shared.TrackPlayer)
local Types = require(ReplicatedStorage.Shared.Stages.Types)

local CombatService = require(script.Parent.Parent.CombatService)
local EffectsService = require(script.Parent.Parent.EffectsService)
local MatchService = require(script.Parent.Parent.MatchService)
local RebirthService = require(script.Parent.Parent.RebirthService)
local RigBuilder = require(script.Parent.Parent.RigBuilder)

local TestDummy = {}

local COMBATANT_ID = "Dummy"
local DISPLAY_NAME = "Mannequin"
local BODY_COLOR = Color3.fromRGB(226, 88, 88)
-- Couleur du mannequin pendant la fenêtre de son contre
local COUNTER_COLOR = Color3.fromRGB(255, 255, 255)
-- Rang du mannequin au HUD : après les joueurs
local HUD_ORDER = 1000
-- Le mannequin ne tient aucune touche, sauf le bouclier quand on le lui demande (attribut DebugShield)
local NO_INPUT = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false, shield = false }
local SHIELD_INPUT = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false, shield = true }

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

-- Cette méthode permet de créer le corps du mannequin lorsque le serveur démarre dans Studio : le même rig que les joueurs, habillé
-- comme le personnage par défaut, haut du corps rouge. Le chargement demande le réseau : nil s'il échoue.
local function createModel(character: CharacterTypes.Character): (Model?, BasePart?, Humanoid?)
	local appearance = character.appearance
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(
			RigBuilder.description(appearance),
			Enum.HumanoidRigType.R15
		)
	end)
	local humanoid = if ok then model:FindFirstChildOfClass("Humanoid") else nil
	local root = if ok then model:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or not root or not root:IsA("BasePart") then
		warn("[mannequin] corps non chargé : " .. tostring(model))
		return nil, nil, nil
	end
	model.Name = DebugConfig.DUMMY_NAME
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	RigBuilder.dress(model, appearance, BODY_COLOR)
	return model, root, humanoid
end

-- Cette méthode permet de créer le mannequin, de le faire entrer dans la partie et de simuler son combattant à
-- chaque image serveur lorsque le serveur démarre dans Studio.
function TestDummy.start(stage: Types.Stage)
	local character = Characters[GameConfig.DEFAULT_CHARACTER]
	-- Deuxième point d'apparition : face au premier joueur, près du centre du stage
	local spawn = stage.spawnPoints[math.min(2, #stage.spawnPoints)]
	local model, root, humanoid = createModel(character)
	if not model or not root or not humanoid then
		return
	end
	-- Hauteur du centre du corps au-dessus des pieds (studs)
	local ROOT_HEIGHT = humanoid.HipHeight + root.Size.Y / 2
	-- Pistes de déplacement, jouées par le serveur : les clients posent coups et gestes par-dessus, comme pour un joueur
	local tracks: TrackPlayer.Session? = nil
	local movement: TrackPlayer.Movement = { backward = false, age = 0 }
	local state = Fighter.newState(spawn.x, spawn.y, spawn.facing, character, stage, CombatTuning.current())
	local accumulator = 0
	-- Ticks simulés depuis le départ : cadence des actions de son comportement de debug
	local simulated = 0
	-- Vrai tant que les clients jouent le coup annoncé
	local moveAnnounced = false
	-- Dernier état du bouclier annoncé aux clients ("up", "break" ou nil)
	local announcedShield: string? = nil
	-- Exécution de son coup en cours, pour l'usure (issue #104)
	local use: Staleness.Use? = nil
	-- Objets qu'il a lancés, avec leur coup ; couleur affichée
	local projectiles: { CombatService.Flying } = {}
	local shownColor = BODY_COLOR
	local meter = EjectionMeter.new()
	-- Hors du jeu : en attente de réapparition, ou éliminé jusqu'à la partie suivante
	local down = false
	local eliminated = false
	-- Dernier coup du joueur auquel il a répondu, et ticks de préparation à sauter pour rattraper son retard sur lui
	local answered = 0
	local catchUp = 0
	-- Combattant déclaré au combat (le rebord lui est annoncé comme pour un joueur)
	local combatant: CombatService.Combatant? = nil

	model:SetAttribute(DebugConfig.DUMMY_POSITION_ATTRIBUTE, Vector2.new(spawn.x, spawn.y + ROOT_HEIGHT))
	model:SetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE, true)
	model:SetAttribute(DebugConfig.DUMMY_PARTICIPANT_ATTRIBUTE, true)
	model:SetAttribute(DebugConfig.DUMMY_PERCENT_ATTRIBUTE, 0)
	model:SetAttribute(DebugConfig.DUMMY_SHIELD_ATTRIBUTE, false)
	model:SetAttribute(DebugConfig.DUMMY_BEHAVIOR_ATTRIBUTE, "")
	model:SetAttribute(DebugConfig.DUMMY_RECOVERY_ATTRIBUTE, "")
	model:SetAttribute(DebugConfig.DUMMY_NUDGE_ATTRIBUTE, "")
	model:SetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE, ROOT_HEIGHT)
	model:SetAttribute(CombatConfig.CHARACTER_ATTRIBUTE, character.id)
	model:SetAttribute(CombatConfig.COMBATANT_ATTRIBUTE, COMBATANT_ID)

	-- Cette méthode permet de savoir si le mannequin est demandé en jeu par son attribut.
	local function isEnabled(): boolean
		return model:GetAttribute(DebugConfig.DUMMY_ENABLED_ATTRIBUTE) == true
	end

	-- Transparence de chaque pièce quand il est en jeu : la tête du rig est cachée sous une tête classique
	local shownTransparency: { [BasePart | Decal]: number } = {}
	for _, part in model:GetDescendants() do
		if (part:IsA("BasePart") and part ~= root) or part:IsA("Decal") then
			shownTransparency[part] = part.Transparency
		end
	end

	-- Cette méthode permet de montrer ou cacher le mannequin lorsque sa présence en jeu change : hors du jeu il est
	-- invisible et la caméra ne le cadre plus.
	local function refreshPresence()
		local present = isEnabled() and not down and not eliminated
		for part, transparency in shownTransparency do
			part.Transparency = if present then transparency else 1
		end
		if present then
			CollectionService:AddTag(model, GameConfig.FIGHTER_TAG)
		else
			CollectionService:RemoveTag(model, GameConfig.FIGHTER_TAG)
		end
	end

	-- Cette méthode permet de poser le modèle sur la position de la simulation lorsqu'une image serveur passe ; la
	-- vitesse est donnée au moteur physique pour que les clients interpolent le mouvement.
	local function render()
		local body = state.body
		local position = Vector3.new(body.x, body.y + ROOT_HEIGHT, GameConfig.PLANE_Z)
		root.CFrame =
			CFrame.lookAt(position, position + Vector3.new(Movement.shownFacing(body, character.movement), 0, 0))
		local vx, vy = Movement.velocity(body)
		root.AssemblyLinearVelocity = if state.hitlag > 0 then Vector3.zero else Vector3.new(vx, vy, 0)
		root.AssemblyAngularVelocity = Vector3.zero
		if model:GetAttribute(MovementConfig.STATE_ATTRIBUTE) ~= state.name then
			model:SetAttribute(MovementConfig.STATE_ATTRIBUTE, state.name)
		end
		tracks = tracks or TrackPlayer.begin(model, Animations[character.animationSet])
		if tracks then
			TrackPlayer.update(tracks, state.name, movement)
		end
	end

	-- Cette méthode permet de remettre le mannequin sur son point d'apparition lorsqu'une partie commence, ou sur un socle lorsqu'il
	-- revient après une vie perdue (`reborn`) : il y reste jusqu'au bout, sauf s'il agit.
	local function respawn(reborn: boolean)
		RebirthService.forget(COMBATANT_ID)
		model:SetAttribute(RebirthConfig.ATTRIBUTE, nil)
		if reborn and isEnabled() then
			local x = RebirthService.begin(COMBATANT_ID, model, stage)
			RebirthService.drive(COMBATANT_ID)
			state = Fighter.newRebirth(x, state.body.facing, character, stage, CombatTuning.current())
		else
			state = Fighter.newState(spawn.x, spawn.y, spawn.facing, character, stage, CombatTuning.current())
			model:SetAttribute(GameConfig.EXIT_ATTRIBUTE, nil)
		end
		meter.record = nil
		table.clear(projectiles)
		if combatant then
			CombatService.standUp(combatant)
		end
		down = false
		refreshPresence()
		render()
	end

	-- Cette méthode permet de traiter la sortie des limites du mannequin : il perd une vie s'il compte dans la
	-- partie, puis réapparaît après le délai prévu, ou reste hors du jeu jusqu'à la partie suivante s'il est éliminé.
	local function knockOut()
		if down or eliminated then
			return
		end
		down = true
		model:SetAttribute(GameConfig.EXIT_ATTRIBUTE, Vector2.new(state.body.x, state.body.y + ROOT_HEIGHT))
		refreshPresence()
		EffectsService.knockOut(state.body.x, state.body.y + ROOT_HEIGHT, BODY_COLOR)
		local respawns = MatchService.knockOut(COMBATANT_ID)
		task.delay(GameConfig.RESPAWN_DELAY, function()
			if respawns then
				respawn(true)
			else
				eliminated = true
				down = false
			end
		end)
	end

	-- Cette méthode permet de faire entrer le mannequin dans la partie et le combat lorsqu'il est mis en jeu ou que
	-- son mode change : avec des vies comme un joueur, ou hors partie (réapparition sans fin, pour les mesures).
	local function join()
		local participant = model:GetAttribute(DebugConfig.DUMMY_PARTICIPANT_ATTRIBUTE) == true
		MatchService.join(COMBATANT_ID, DISPLAY_NAME, BODY_COLOR, participant, HUD_ORDER)
		combatant = {
			id = COMBATANT_ID,
			name = DISPLAY_NAME,
			character = character,
			model = function()
				return model
			end,
			position = function()
				return state.body.x, state.body.y
			end,
			launch = function(launch, label)
				if Workspace:GetAttribute(DebugConfig.COMBAT_PROBE_ATTRIBUTE) == true then
					EjectionMeter.begin(meter, state.body.x, state.body.y, launch, label)
				end
				state = Fighter.applyHit(state, launch, CombatTuning.current())
			end,
			block = function(block)
				state = Fighter.applyBlock(state, block)
			end,
			grabbed = function(x, y, facing, limit)
				state = Fighter.applyHeld(state, x, y, facing, limit)
			end,
			release = function(vx, lag)
				state = Fighter.applyRelease(state, vx, lag)
			end,
			guard = function()
				return Fighter.isShielding(state), state.shield
			end,
			intangible = function()
				return Fighter.isIntangible(state, character, CombatTuning.current())
			end,
			ledgeRefused = function(platform, side)
				state = Fighter.applyLedgeRefused(state, platform, side)
			end,
			countering = function()
				return if Fighter.isCountering(state, character) then state.moveId else nil
			end,
			countered = function(slot, facing, damage, hitlag)
				state = Fighter.applyCounter(state, character, slot, facing, damage, hitlag)
				use = CombatService.newUse(COMBATANT_ID, Staleness.riposteSlot(slot))
			end,
			swing = function()
				local move = Fighter.currentMove(state, character)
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
					factor = if use then CombatService.factorOf(use) else nil,
				}
			end,
			rebound = function(opponent, rebound)
				state = Fighter.applyRebound(state, character, if opponent then opponent.id else nil, rebound)
			end,
			flying = function()
				return projectiles
			end,
			objectCancelled = function(slot, age)
				local index = Projectile.nearestAge(projectiles :: { any }, slot, age)
				if index then
					table.remove(projectiles, index)
					state = Fighter.objectGone(state, slot)
				end
			end,
		}
		CombatService.register(combatant :: CombatService.Combatant)
		eliminated = false
		respawn(false)
	end

	-- Cette méthode permet de retirer le mannequin de la partie et du combat lorsqu'il est retiré du jeu.
	local function leave()
		RebirthService.forget(COMBATANT_ID)
		model:SetAttribute(RebirthConfig.ATTRIBUTE, nil)
		CombatService.unregister(COMBATANT_ID)
		MatchService.leave(COMBATANT_ID)
		refreshPresence()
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
			local following = steps[1]
			for _, step in steps do
				if step > current then
					following = step
					break
				end
			end
			model:SetAttribute(DebugConfig.DUMMY_PERCENT_ATTRIBUTE, nil)
			model:SetAttribute(DebugConfig.DUMMY_PERCENT_ATTRIBUTE, following)
		elseif action == "shield" then
			model:SetAttribute(
				DebugConfig.DUMMY_SHIELD_ATTRIBUTE,
				model:GetAttribute(DebugConfig.DUMMY_SHIELD_ATTRIBUTE) ~= true
			)
		elseif action == "behavior" then
			local behaviors = DebugConfig.DUMMY_BEHAVIORS
			local index = table.find(behaviors, model:GetAttribute(DebugConfig.DUMMY_BEHAVIOR_ATTRIBUTE)) or 1
			local following = behaviors[index % #behaviors + 1]
			model:SetAttribute(DebugConfig.DUMMY_BEHAVIOR_ATTRIBUTE, following)
			print(string.format("[mannequin] comportement : %s", if following == "" then "rien" else following))
		elseif action == "recovery" then
			local recoveries = DebugConfig.DUMMY_RECOVERIES
			local index = table.find(recoveries, model:GetAttribute(DebugConfig.DUMMY_RECOVERY_ATTRIBUTE)) or 1
			local following = recoveries[index % #recoveries + 1]
			model:SetAttribute(DebugConfig.DUMMY_RECOVERY_ATTRIBUTE, following)
			print(string.format("[mannequin] à terre : %s", if following == "" then "se relève seul" else following))
		elseif action == "nudge" then
			local nudges = DebugConfig.DUMMY_NUDGES
			local index = table.find(nudges, model:GetAttribute(DebugConfig.DUMMY_NUDGE_ATTRIBUTE)) or 1
			local following = nudges[index % #nudges + 1]
			model:SetAttribute(DebugConfig.DUMMY_NUDGE_ATTRIBUTE, following)
			print(string.format("[mannequin] décalage : %s", if following == "" then "aucun" else following))
		end
	end

	-- Cette méthode permet de faire répondre le mannequin au coup au sol du joueur le plus proche (`jab` : par un Direct, sinon
	-- par le même coup) : il part quand il faut pour que les deux fenêtres tombent ensemble, tourné vers lui.
	local function answer(input: any, jab: boolean)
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
		local startup = character.moves[slot].startup
		local late = tick - (seen.move.startup - startup)
		if late < 0 then
			return
		end
		answered = seen.key
		-- Le tick où il part est déjà le premier du coup
		catchUp = math.clamp(math.floor(late) - 1, 0, startup - 1)
		local side = if seen.x >= state.body.x then 1 else -1
		if state.body.grounded and not state.moveId then
			state = table.clone(state)
			state.body = table.clone(state.body)
			state.body.facing = side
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
			input.specialPressed = state.moveId == nil
		elseif behavior == "mirror" or behavior == "jab" then
			answer(input, behavior == "jab")
		elseif tick % DebugConfig.DUMMY_ACTION_PERIOD_TICKS ~= 0 then
			return
		elseif behavior == "attack" or behavior == "projectile" then
			local nearest, best = nil, math.huge
			for _, target in CombatService.targetsFor(COMBATANT_ID) do
				local distance = math.abs(target.x - state.body.x)
				if distance < best then
					nearest, best = target, distance
				end
			end
			input.attack = behavior == "attack"
			input.attackPressed = behavior == "attack"
			input.special = behavior == "projectile"
			input.specialPressed = behavior == "projectile"
			if nearest then
				input.moveX = if nearest.x >= state.body.x then 1 else -1
			end
		end
	end

	-- Cette méthode permet d'ajouter aux entrées du mannequin sa façon de quitter le sol (attribut de debug) lorsqu'il est mis à
	-- terre : bouclier pressé juste avant le sol (rattrapage), ou une action après un court moment allongé.
	local function addRecovery(input: any)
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

	-- Cette méthode permet de donner le combattant en jeu le plus proche du mannequin lorsqu'il agit vers lui ; nil s'il est seul.
	local function nearestTarget(): Fighter.Target?
		local nearest, best = nil, math.huge
		for _, target in CombatService.targetsFor(COMBATANT_ID) do
			local distance = math.abs(target.x - state.body.x)
			if distance < best then
				nearest, best = target, distance
			end
		end
		return nearest
	end

	-- Cette méthode permet d'ajouter aux entrées du mannequin le coup sec qui le décale (attribut de debug) lorsqu'il est figé par un
	-- coup reçu.
	local function addNudge(input: any)
		local kind = model:GetAttribute(DebugConfig.DUMMY_NUDGE_ATTRIBUTE)
		local since = state.ticksInState + 1 - DebugConfig.DUMMY_NUDGE_FIRST_TICK
		if not state.pending or since < 0 or since % DebugConfig.DUMMY_NUDGE_PERIOD_TICKS ~= 0 then
			return
		end
		local attacker = nearestTarget()
		local side = if attacker and attacker.x < state.body.x then -1 else 1
		if kind == "up" or kind == "down" then
			input.nudge = { x = 0, y = if kind == "up" then 1 else -1, age = 1 }
		elseif kind == "toward" or kind == "away" then
			input.nudge = { x = if kind == "toward" then side else -side, y = 0, age = 1 }
		end
	end

	-- Cette méthode permet de faire porter au mannequin les coups que sa simulation voit toucher lorsqu'un tick est simulé : le
	-- serveur les applique, il se fige. Annulée par l'attaque de la cible, jugée avant, la sienne s'arrête là.
	local function strike(tuning)
		local move = Fighter.currentMove(state, character)
		if not move or not combatant or not use then
			return
		end
		local shapes = {}
		for _, entry in Fighter.activeShapes(state, character) do
			shapes[entry.index] = entry.shape
		end
		if next(shapes) then
			CombatService.freezeUse(use)
		end
		local label = string.format("%s de %s", move.label, DISPLAY_NAME)
		for _, hit in Fighter.detectHits(state, character, CombatService.targetsFor(COMBATANT_ID)) do
			local facing, shape = state.body.facing, shapes[hit.hitbox]
			local hitlag = CombatService.serverHit(combatant, hit.id, hit.hit, use, facing, label, shape)
			local struck = state.struck[hit.id]
			if not state.moveId then
				break
			elseif not (struck and struck[hit.group]) then
				state =
					Fighter.registerHit(state, hit.id, hitlag or Knockback.hitlag(hit.hit.damage, tuning), hit.group)
			end
		end
	end

	-- Cette méthode permet de faire voler les objets du mannequin lorsqu'un tick est simulé : le nouveau part devant lui, un
	-- objet de contact finit sur le premier combattant touché, et à sa fin le serveur applique son explosion.
	local function fly(previous: Fighter.State, tuning)
		local slot, def = Fighter.projectileLaunch(previous, state, character, tuning)
		if slot and def and use then
			local body = state.body
			CombatService.freezeUse(use)
			table.insert(
				projectiles,
				{ p = Projectile.spawn(def, body.x, body.y, body.facing), slot = slot, use = use }
			)
		end
		if combatant and #projectiles > 0 then
			CombatService.judgeObjects(combatant)
		end
		if #projectiles == 0 then
			return
		end
		local targets = CombatService.targetsFor(COMBATANT_ID)
		for index = #projectiles, 1, -1 do
			local entry = projectiles[index]
			local p = Projectile.step(entry.p, stage)
			local contactId: string? = nil
			for _, target in targets do
				if Projectile.touches(p, Hitboxes.hurtRect(target.x, target.y, target.hurtbox)) then
					p = Projectile.finish(p, Projectile.Ends.Hit)
					contactId = target.id
					break
				end
			end
			entry.p = p
			if p.ended then
				table.remove(projectiles, index)
				state = Fighter.objectGone(state, entry.slot)
				if combatant and Projectile.explodes(p) then
					CombatService.serverExplosion(combatant, entry.slot, p, entry.use, contactId)
				end
			end
		end
	end

	-- Cette méthode permet de blanchir le mannequin pendant la fenêtre de son contre lorsqu'une image est rendue.
	local function showCounter()
		local color = if Fighter.isCountering(state, character) then COUNTER_COLOR else BODY_COLOR
		if color == shownColor then
			return
		end
		shownColor = color
		for _, name in character.appearance.playerColorParts do
			local part = model:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				part.Color = color
			end
		end
	end

	-- Cette méthode permet d'annoncer aux clients l'état du bouclier du mannequin lorsqu'il change (levé, cassé,
	-- baissé), comme le serveur le fait pour un joueur : ils dessinent la bulle et jouent la pose.
	local function announceShield()
		local kind = if Fighter.isShielding(state)
			then ShieldConfig.KIND_UP
			elseif state.name == Fighter.States.ShieldBreak then ShieldConfig.KIND_BREAK
			else nil
		if kind == announcedShield then
			return
		end
		announcedShield = kind
		if kind == ShieldConfig.KIND_UP then
			CombatService.announceShield(model, kind, state.shield)
		elseif kind == ShieldConfig.KIND_BREAK then
			CombatService.announceShield(model, kind, state.shieldBreak + state.hitlag)
		else
			CombatService.announceShield(model, nil)
		end
	end

	model:GetAttributeChangedSignal(DebugConfig.DUMMY_ENABLED_ATTRIBUTE):Connect(function()
		if isEnabled() then
			join()
		else
			leave()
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
		local played = Characters[if behavior == "counter"
			then DebugConfig.DUMMY_COUNTER_CHARACTER
			else GameConfig.DEFAULT_CHARACTER]
		if played == character then
			return
		end
		character = played
		tracks = nil
		model:SetAttribute(CombatConfig.CHARACTER_ATTRIBUTE, character.id)
		if isEnabled() then
			-- Il repart de zéro là où il est : prise, coup et objets de l'ancien personnage sont oubliés
			CombatService.reset(COMBATANT_ID)
			if combatant then
				CombatService.setCharacter(combatant, character)
			end
			local body = state.body
			state = Fighter.newState(body.x, body.y, body.facing, character, stage, CombatTuning.current())
			table.clear(projectiles)
		end
	end)
	model:GetAttributeChangedSignal(DebugConfig.DUMMY_POSITION_ATTRIBUTE):Connect(function()
		-- Téléportation : le mannequin repart au repos (ou en chute) du point demandé, centre du corps
		local position = model:GetAttribute(DebugConfig.DUMMY_POSITION_ATTRIBUTE)
		if typeof(position) == "Vector2" then
			state = Fighter.newState(
				position.X,
				position.Y - ROOT_HEIGHT,
				state.body.facing,
				character,
				stage,
				CombatTuning.current()
			)
			meter.record = nil
			if combatant then
				CombatService.standUp(combatant)
			end
		end
	end)
	model:GetAttributeChangedSignal(DebugConfig.DUMMY_PERCENT_ATTRIBUTE):Connect(function()
		local percent = model:GetAttribute(DebugConfig.DUMMY_PERCENT_ATTRIBUTE)
		if typeof(percent) == "number" and percent == percent then
			MatchService.setPercent(COMBATANT_ID, percent)
		end
	end)

	model.Parent = Workspace
	-- Dans l'espace de travail : la force qui annule la gravité dépend de la masse assemblée
	RigBuilder.prepare(model, humanoid, root)
	-- Le serveur garde la main sur la physique du mannequin : sans cela elle serait confiée au client le plus proche
	root:SetNetworkOwner(nil)
	join()
	MatchService.onRestart(function()
		eliminated = false
		respawn(false)
	end)

	local remote = Instance.new("RemoteEvent")
	remote.Name = DebugConfig.DUMMY_REMOTE
	remote.OnServerEvent:Connect(function(_player, action, x, y)
		onRequest(action, x, y)
	end)
	remote.Parent = ReplicatedStorage

	RunService.Heartbeat:Connect(function(dt: number)
		if not isEnabled() or down or eliminated then
			return
		end
		-- Parti de son socle, ou déplacé par un outil : la caméra n'a plus à garder son point de sortie
		if not state.rebirthTick then
			RebirthService.leave(COMBATANT_ID)
			model:SetAttribute(GameConfig.EXIT_ATTRIBUTE, nil)
		end
		local ticks
		ticks, accumulator =
			FixedTimestep.advance(accumulator, dt, MovementConfig.TICK_DURATION, MovementConfig.MAX_TICKS_PER_FRAME)
		local tuning = CombatTuning.current()
		local held = if model:GetAttribute(DebugConfig.DUMMY_SHIELD_ATTRIBUTE) == true then SHIELD_INPUT else NO_INPUT
		-- Un rebord tenu par un joueur ne s'attrape pas (un seul combattant par rebord)
		local blocked = CombatService.blockedLedges(COMBATANT_ID)
		for _ = 1, ticks do
			local previous = state
			simulated += 1
			local input = table.clone(held) :: any
			input.blockedLedges = blocked
			addBehavior(input, simulated)
			addRecovery(input)
			addNudge(input)
			state = Fighter.step(state, input, character, stage, tuning)
			if catchUp > 0 and state.moveSeq ~= previous.moveSeq then
				state.moveTick += catchUp
			end
			catchUp = 0
			-- Coup lancé : annoncé aux clients (poses), puis ses coups portés
			if state.moveId and state.moveSeq ~= previous.moveSeq then
				use = CombatService.newUse(COMBATANT_ID, state.moveId)
				CombatService.announceMove(model, state.moveId)
				moveAnnounced = true
			elseif moveAnnounced and not state.moveId then
				-- Fini, ou interrompu par un coup reçu ou l'atterrissage : les clients cessent de le jouer
				CombatService.announceMoveEnd(model, state.landingLag)
				moveAnnounced = false
			end
			if Fighter.recoveredEarly(previous, state) then
				CombatService.announceRecovered(model)
			end
			strike(tuning)
			fly(previous, tuning)
			-- Déplacement montré : relevé à son premier tick, comme le fait le client d'un joueur
			local body = state.body
			if body.name ~= previous.body.name or body.ticksInState == 0 then
				movement.backward = AnimationPlayback.isBackward(body.vx, body.facing)
			end
			movement.age = if body.name == state.name then body.ticksInState * MovementConfig.TICK_DURATION else 0
			-- Mis à terre : annoncé au combat, comme le ferait un joueur
			local downKind, prone = Fighter.downEvent(previous, state)
			if downKind and combatant then
				CombatService.down(combatant, downKind, prone)
			end
			-- Rebord : accroche et lâcher annoncés au combat, qui tient l'occupant de chaque rebord
			local kind, platform, side = Fighter.ledgeEvent(previous, state)
			if kind and combatant then
				CombatService.ledge(combatant, kind, platform, side)
			end
			announceShield()
			-- Poussière de ses déplacements : la même règle que pour un joueur, annoncée à tous les clients
			for _, motion in EffectEvents.motion(previous, state, character.movement) do
				EffectsService.motion(motion)
			end
			local outside = not state.rebirthTick
				and StageGeometry.isOutsideBlastZone(stage, state.body.x, state.body.y)
			local record = EjectionMeter.push(meter, state, outside)
			if record then
				print("[éjection] " .. EjectionMeter.describe(record, MovementConfig.TICK_DURATION))
			end
			if outside then
				knockOut()
				return
			end
		end
		render()
		showCounter()
	end)
end

return TestDummy
