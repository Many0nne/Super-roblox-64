-- Combat du joueur local : annonce au serveur les coups lancés, le bouclier (levé, baissé, cassé), les esquives
-- aériennes, la saisie qui attrape, les petits coups du maintien, le matraquage et le rebord (accroche, façon de le
-- quitter) ; cherche les cibles touchées à chaque tick de la simulation et les lui signale ; applique au combattant
-- local les éjections, les coups bloqués, les prises (confirmée, refusée, tenu, libéré) et le rebord refusé que le
-- serveur lui envoie ; donne à la simulation les rebords tenus par les autres (on ne s'y accroche pas). Spéciaux
-- (issue #29) : il fait voler les objets que lance le joueur local, les fait exploser et signale au serveur les
-- combattants pris dans l'explosion (lui compris si elle touche aussi son lanceur). Le serveur reste la référence des
-- pourcentages, des vies, de la réserve du bouclier, des prises et de l'éjection appliquée. Voir docs/combat.md,
-- « Réseau ».
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CharacterRegistry = require(Shared.CharacterRegistry)
local CharacterTypes = require(Shared.Characters.Types)
local CombatConfig = require(Shared.CombatConfig)
local CombatTuning = require(Shared.CombatTuning)
local Counter = require(Shared.Combat.Counter)
local DebugConfig = require(Shared.DebugConfig)
local Defense = require(Shared.Combat.Defense)
local DefenseConfig = require(Shared.DefenseConfig)
local DownConfig = require(Shared.DownConfig)
local Downed = require(Shared.Combat.Downed)
local Ejection = require(Shared.Combat.Ejection)
local EjectionMeter = require(Shared.Combat.EjectionMeter)
local Explosion = require(Shared.Combat.Explosion)
local Fighter = require(Shared.Combat.Fighter)
local GameConfig = require(Shared.GameConfig)
local Hitboxes = require(Shared.Combat.Hitboxes)
local Hurtbox = require(Shared.Combat.Hurtbox)
local Knockback = require(Shared.Combat.Knockback)
local LedgeConfig = require(Shared.LedgeConfig)
local MovementConfig = require(Shared.MovementConfig)
local Moves = require(Shared.Combat.Moves)
local Projectile = require(Shared.Combat.Projectile)
local Shield = require(Shared.Combat.Shield)
local ShieldConfig = require(Shared.ShieldConfig)
local StageGeometry = require(Shared.StageGeometry)
local StageTypes = require(Shared.Stages.Types)
local StrikePause = require(Shared.Combat.StrikePause)
local Types = require(Shared.Combat.Types)

local MovementController = require(script.Parent.MovementController)

local CombatController = {}

-- Explosion vue par ce client : centre, définition, heure locale (os.clock) où elle a eu lieu
export type Blast = {
	x: number,
	y: number,
	def: Types.ExplosionDef,
	at: number,
}

-- Objets lancés par le joueur local et encore en jeu (issue #29), simulés tick par tick par ce client, avec
-- l'emplacement du coup qui les a lancés ; explosions récentes à dessiner
local projectiles: { Projectile.State } = {}
local projectileSlots: { string } = {}
local blasts: { Blast } = {}

-- Cette méthode permet de lister les objets en jeu du joueur local lorsqu'on les dessine (Client.SpecialDisplay).
function CombatController.projectiles(): { Projectile.State }
	return projectiles
end

-- Cette méthode permet de récupérer les explosions du joueur local survenues depuis le dernier appel lorsqu'on les
-- dessine (Client.SpecialDisplay) : la liste est vidée.
function CombatController.takeBlasts(): { Blast }
	local taken = table.clone(blasts)
	table.clear(blasts)
	return taken
end

-- Fonctions appelées à chaque coup porté par le joueur local, au tick où il touche (effets visuels)
type StrikeListener = (Fighter.State, CharacterTypes.Character, Fighter.Strike) -> ()
local strikeListeners: { StrikeListener } = {}

-- Cette méthode permet de suivre les coups portés par le joueur local lorsqu'un autre module les affiche : `listener`
-- reçoit l'état de l'attaquant, son personnage et le coup, avant toute réponse du serveur.
function CombatController.onStrike(listener: StrikeListener)
	table.insert(strikeListeners, listener)
end

-- Cette méthode permet de savoir si la partie accepte les coups lorsqu'on cherche des cibles : pas entre deux
-- parties.
local function matchIsPlaying(): boolean
	local folder = ReplicatedStorage:FindFirstChild(CombatConfig.MATCH_FOLDER)
	return folder ~= nil and folder:GetAttribute(CombatConfig.PHASE_ATTRIBUTE) == CombatConfig.PHASE_PLAYING
end

-- Coup ou esquive annoncé par le serveur sur le modèle d'un autre combattant (attribut du coup en cours) : numéro de
-- l'annonce, emplacement ou nom de l'esquive, ce qui le suit (riposte d'un contre), heure locale de sa réception. `charge` : ticks de
-- charge faits par un smash avant de partir ; `look` : son regard affiché quand le coup a commencé ; `stun` : son dernier coup reçu quand il a commencé ; `freeze` : dernier arrêt sur image
-- lu, `paused` : temps passé figé (secondes), `pausedTill` : fin de l'arrêt en cours
type Announced = {
	stamp: unknown,
	slot: string?,
	suffix: string?,
	at: number,
	charge: number,
	look: number,
	stun: unknown,
	freeze: unknown,
	paused: number,
	pausedTill: number,
}
local moveSeen: { [Model]: Announced } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de lire le coup annoncé d'un autre combattant lorsqu'on le vise : relevé à sa réception.
local function announcedMove(model: Model, now: number): Announced
	local value = model:GetAttribute(CombatConfig.MOVE_ATTRIBUTE)
	local seen = moveSeen[model]
	if not seen or seen.stamp ~= value then
		local slot, suffix = nil, nil
		if typeof(value) == "string" then
			slot, suffix = string.match(value, "^%d+:([^:]+):?(.*)$")
		end
		local charge = 0
		if seen and seen.suffix == CombatConfig.MOVE_CHARGE_SUFFIX and seen.slot == slot then
			local ticks = math.floor((now - seen.at) * MovementConfig.TICK_RATE)
			charge = math.clamp(ticks, 0, CombatConfig.SMASH_CHARGE_MAX_TICKS)
		end
		seen = {
			stamp = value,
			slot = slot,
			suffix = suffix,
			at = now,
			charge = charge,
			look = if model:GetPivot().LookVector.X < 0 then -1 else 1,
			stun = model:GetAttribute(CombatConfig.STUN_ATTRIBUTE),
			freeze = model:GetAttribute(CombatConfig.FREEZE_ATTRIBUTE),
			paused = 0,
			pausedTill = now,
		}
		moveSeen[model] = seen
	end
	local freeze = model:GetAttribute(CombatConfig.FREEZE_ATTRIBUTE)
	if freeze ~= seen.freeze then
		seen.freeze = freeze
		local ticks = if typeof(freeze) == "string" then tonumber(string.match(freeze, "^%d+:(%d+)$")) else nil
		local from = math.max(seen.pausedTill, now)
		seen.pausedTill = math.max(from, now + (ticks or 0) * MovementConfig.TICK_DURATION)
		seen.paused += seen.pausedTill - from
	end
	return seen
end

-- Cette méthode permet de savoir si un autre combattant contre, vu par ce client, lorsqu'un coup du joueur le touche :
-- son éclat se montre alors comme un coup arrêté. Le serveur reste seul juge.
function CombatController.seemsCountering(model: Model, now: number): boolean
	local seen = announcedMove(model, now)
	local ticks = (now - seen.at) * MovementConfig.TICK_RATE
	return (Counter.remoteStatus(CharacterRegistry.of(model).moves, seen.slot, seen.suffix, ticks))
end

-- Cette méthode permet de savoir si un autre combattant est intangible, vu par ce client, lorsqu'on cherche des
-- cibles : sa roulade, son esquive aérienne, le début de sa projection ou la riposte de son contre, minutée depuis la réception de l'annonce.
-- Sans cela l'attaquant se figerait sur un coup que le serveur refusera.
local function seemsIntangible(model: Model, now: number): boolean
	local seen = announcedMove(model, now)
	local slot = seen.slot
	local character = CharacterRegistry.of(model)
	local ticks = (now - seen.at) * MovementConfig.TICK_RATE
	local _, riposting = Counter.remoteStatus(character.moves, slot, seen.suffix, ticks)
	if riposting then
		return true
	end
	local airDodge = slot == DefenseConfig.AIR_DODGE_MOVE or slot == DefenseConfig.AIR_DODGE_DIRECTED_MOVE
	local move = if slot then character.moves[slot] else nil
	if slot ~= Moves.Slots.DodgeRoll and not airDodge and not (move and move.intangible) then
		return false
	end
	local from, to = Defense.intangibleWindow(move, CombatTuning.current().dodge)
	return ticks + 1 >= from and ticks + 1 <= to
end

-- Rebord annoncé par le serveur sur le modèle d'un autre combattant : numéro de l'annonce, sorte, ticks intangibles,
-- rebord (Ledge.key), heure locale de sa réception
local ledgeSeen: { [Model]: { stamp: unknown, kind: string?, ticks: number, key: string?, at: number } } = setmetatable(
	{},
	{ __mode = "k" }
) :: any

-- Cette méthode permet de lire ce qu'un autre combattant fait au rebord, vu par ce client, lorsqu'on cherche des
-- cibles : la sorte annoncée par le serveur (nil : rien) et s'il est encore intangible, minuté depuis la réception.
local function ledgeStatus(model: Model, now: number): (string?, boolean)
	local value = model:GetAttribute(LedgeConfig.ATTRIBUTE)
	local seen = ledgeSeen[model]
	if not seen or seen.stamp ~= value then
		local kind, ticks, key = nil, 0, nil
		if typeof(value) == "string" then
			local parsedKind, parsedTicks, parsedKey = string.match(value, "^%d+:(%a+):(%d+):(.*)$")
			kind, ticks, key = parsedKind, tonumber(parsedTicks) or 0, parsedKey
		end
		seen = { stamp = value, kind = kind, ticks = ticks, key = key, at = now }
		ledgeSeen[model] = seen
	end
	return seen.kind, (now - seen.at) * MovementConfig.TICK_RATE < seen.ticks
end

-- Situation au sol annoncée par le serveur sur le modèle d'un autre combattant (issue #103), et heure locale de sa réception
type DownSeen = { stamp: unknown, kind: string?, prone: boolean, at: number }
local downSeen: { [Model]: DownSeen } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de lire la situation au sol annoncée d'un autre combattant lorsqu'on le vise : relevée à sa réception.
local function announcedDown(model: Model, now: number): DownSeen
	local value = model:GetAttribute(DownConfig.ATTRIBUTE)
	local seen = downSeen[model]
	if not seen or seen.stamp ~= value then
		local kind, prone = Downed.parse(value)
		-- Annoncé avant que ce client voie le modèle : commencé on ne sait quand, il n'est plus tenu pour intangible
		seen = { stamp = value, kind = kind, prone = prone, at = if seen then now else -math.huge }
		downSeen[model] = seen
	end
	return seen
end

-- Stage en cours : dit si le corps affiché d'un combattant est en l'air
local currentStage: StageTypes.Stage? = nil

-- Cette méthode permet de savoir si un autre combattant est affiché en l'air lorsqu'on place son corps.
local function seemsAirborne(model: Model, character: CharacterTypes.Character): boolean
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	if not currentStage or not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		return false
	end
	local x, y = root.Position.X, root.Position.Y - rootHeight
	return StageGeometry.heightAbove(currentStage, x, y, character.movement.bodyHalfWidth)
		> CombatConfig.AIRBORNE_HEIGHT
end

-- Cette méthode permet de donner le coup en cours d'un autre combattant, vu par ce client, lorsqu'on place sa boîte : au tick que
-- montre son corps, minuté depuis l'annonce. Nil sans coup, ou s'il a été interrompu (coup reçu, prise).
local function seenMoment(model: Model, character: CharacterTypes.Character, now: number): Hurtbox.Moment?
	local seen = announcedMove(model, now)
	local base = if seen.slot then character.moves[seen.slot] else nil
	local grab = model:GetAttribute(DefenseConfig.GRAB_ATTRIBUTE)
	if not base or seen.stun ~= model:GetAttribute(CombatConfig.STUN_ATTRIBUTE) then
		return nil
	elseif typeof(grab) == "string" and grab ~= "" and not Moves.THROWS[seen.slot :: string] then
		-- Pris, ou il tient sa cible debout ; une projection, elle, a son geste
		return nil
	end
	local lag = Counter.parseSuffix(seen.suffix)
	local riposte = if lag then Counter.riposteOf(base) else nil
	local charging = seen.suffix == CombatConfig.MOVE_CHARGE_SUFFIX
	-- Son geste ou son dessin se fige pendant chaque arrêt sur image (issue #78) ; celui d'une riposte est déjà compté par `lag`
	local paused = if lag or charging then 0 else seen.paused - math.max(seen.pausedTill - now, 0)
	local ticks = (now - seen.at - paused) * MovementConfig.TICK_RATE - (lag or 0)
	local down = announcedDown(model, now)
	return {
		move = riposte or base,
		tick = if charging then math.max(ticks, 1) else seen.charge + ticks + 1,
		charge = if charging then math.max(math.floor(ticks), 0) else seen.charge,
		charging = charging,
		riposting = riposte ~= nil,
		look = seen.look,
		flags = { air = seemsAirborne(model, character), prone = down.prone },
	}
end

-- Bouclier annoncé de chaque autre combattant
local shieldSeen: { [Model]: Shield.Seen } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de placer la bulle d'un autre combattant, vue par ce client, lorsqu'on le vise : là où il l'affiche, à la taille de
-- la réserve annoncée par le serveur, usée depuis. Nil sans bouclier levé.
function CombatController.seenBubble(model: Model): Hitboxes.Shape?
	local root = model:FindFirstChild("HumanoidRootPart")
	local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
	local stats = CombatTuning.current().shield
	local raw = model:GetAttribute(ShieldConfig.ATTRIBUTE)
	local seen, kind, reserve = Shield.follow(shieldSeen[model], raw, os.clock(), stats)
	shieldSeen[model] = seen
	if kind ~= ShieldConfig.KIND_UP or not root or not root:IsA("BasePart") or typeof(rootHeight) ~= "number" then
		return nil
	end
	local facing = if model:GetPivot().LookVector.X < 0 then -1 else 1
	return Shield.bubble(root.Position.X, root.Position.Y - rootHeight, facing, reserve, stats)
end

-- Cette méthode permet de donner la boîte touchée d'un autre combattant, vue par ce client, lorsqu'on le vise, qu'on place l'éclat
-- d'un coup ou qu'on la dessine : posture et coup annoncés par le serveur, regard du corps affiché.
function CombatController.seenHurtbox(model: Model): Types.Hurtbox
	local now = os.clock()
	local seen = announcedDown(model, now)
	local character = CharacterRegistry.of(model)
	local facing = if model:GetPivot().LookVector.X < 0 then -1 else 1
	if CombatController.seenBubble(model) then
		return Hurtbox.of(character, Hitboxes.Postures.Guarding, facing, nil)
	end
	return Hurtbox.of(character, Downed.posture(seen.kind, seen.prone), facing, seenMoment(model, character, now))
end

-- Cette méthode permet de lire si un autre combattant mis à terre est intangible, et s'il est allongé, vus par ce client, lorsqu'on
-- cherche des cibles.
local function downStatus(model: Model, now: number): (boolean, boolean)
	local seen = announcedDown(model, now)
	local ticks = (now - seen.at) * MovementConfig.TICK_RATE
	local _, intangible = Downed.timing(seen.kind)
	return ticks < intangible, seen.kind == DownConfig.Kinds.Crash and ticks >= DownConfig.CRASH_TICKS
end

-- Cette méthode permet de lister les rebords que tiennent les autres combattants, d'après les annonces du serveur,
-- lorsque la simulation du joueur local avance d'un tick : un rebord tenu ne s'attrape pas.
local function blockedLedges(own: Model): { [string]: boolean }
	local blocked = {}
	local now = os.clock()
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		if model ~= own then
			local kind = ledgeStatus(model, now)
			local seen = ledgeSeen[model]
			if kind == LedgeConfig.Kinds.Hang and seen and seen.key then
				blocked[seen.key] = true
			end
		end
	end
	return blocked
end

-- Cette méthode permet de relever, à chaque tick, les annonces d'esquive et de rebord des autres combattants lorsque
-- le client simule : leur intangibilité est ainsi minutée depuis leur réception, et non depuis la première fois qu'un
-- coup du joueur les lit (sinon un combattant paraît intangible bien après la fin de sa fenêtre).
local function watchAnnouncements(own: Model)
	local now = os.clock()
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		if model ~= own then
			seemsIntangible(model, now)
			ledgeStatus(model, now)
			downStatus(model, now)
			announcedMove(model, now)
			CombatController.seenBubble(model)
		end
	end
end

-- Cette méthode permet de lister les combattants que le joueur local peut toucher lorsqu'un de ses coups est
-- actif : les autres modèles en jeu, là où ce client les voit, sauf ceux que protège l'invulnérabilité ou une
-- esquive (ou une accroche au rebord). Ceux qui sont déjà dans une prise, ou accrochés à un rebord, ne peuvent pas
-- être saisis. `report` (sonde des cibles) reçoit une ligne par combattant : gardé, ou la raison qui l'écarte.
local function collectTargets(own: Model, report: { string }?): { Fighter.Target }
	local targets = {}
	if not matchIsPlaying() then
		if report then
			table.insert(report, "aucune cible : partie pas en cours")
		end
		return targets
	end
	local now = os.clock()
	for _, model in CollectionService:GetTagged(GameConfig.FIGHTER_TAG) do
		if model == own then
			continue
		end
		local root = model:FindFirstChild("HumanoidRootPart")
		local rootHeight = model:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
		-- Pieds là où ce client voit le combattant (NaN s'il n'a pas de racine ou de hauteur de racine)
		local x, y = 0 / 0, 0 / 0
		local excluded = nil
		if not root or not root:IsA("BasePart") then
			excluded = "sans racine"
		elseif typeof(rootHeight) ~= "number" then
			excluded = "sans hauteur de racine"
		else
			x, y = root.Position.X, root.Position.Y - rootHeight
			if model:FindFirstChild(CombatConfig.SPAWN_SHIELD_NAME) then
				excluded = "invulnérable (réapparition)"
			elseif seemsIntangible(model, now) then
				excluded = "esquive ou riposte intangible"
			end
		end
		local ledgeKind, ledgeIntangible = ledgeStatus(model, now)
		if not excluded and ledgeIntangible then
			excluded = "rebord intangible"
		end
		local downIntangible, lying = downStatus(model, now)
		if not excluded and downIntangible then
			excluded = "relevé, rattrapage ou casse intangible"
		end
		if report then
			local seen = ledgeSeen[model]
			table.insert(
				report,
				string.format(
					"%s (%.2f ; %.2f) %s, rebord %s depuis %.0f ticks (%d intangibles)",
					model.Name,
					x,
					y,
					excluded or "gardé",
					ledgeKind or "-",
					if seen then (now - seen.at) * MovementConfig.TICK_RATE else -1,
					if seen then seen.ticks else 0
				)
			)
		end
		if not excluded then
			local grab = model:GetAttribute(DefenseConfig.GRAB_ATTRIBUTE)
			table.insert(targets, {
				id = model,
				x = x,
				y = y,
				hurtbox = CombatController.seenHurtbox(model),
				bubble = CombatController.seenBubble(model),
				grabbable = not (typeof(grab) == "string" and grab ~= "")
					and ledgeKind ~= LedgeConfig.Kinds.Hang
					and not lying,
			})
		end
	end
	return targets
end

-- Cette méthode permet d'écrire dans la console la ligne de la sonde des cibles (issue #45) lorsqu'un coup du joueur
-- local a une zone active : tick, position du joueur, zones placées, chaque autre combattant gardé ou écarté.
local function printTargetProbe(
	state: Fighter.State,
	shapes: { { index: number, shape: Hitboxes.Shape } },
	report: { string },
	strikes: number
)
	local zones = {}
	for _, entry in shapes do
		local s = entry.shape
		local halfWidth = if s.shape == "circle" then s.radius else s.halfWidth
		local halfHeight = if s.shape == "circle" then s.radius else s.halfHeight
		table.insert(
			zones,
			string.format(
				"zone %d x %.2f..%.2f y %.2f..%.2f",
				entry.index,
				s.x - halfWidth,
				s.x + halfWidth,
				s.y - halfHeight,
				s.y + halfHeight
			)
		)
	end
	print(
		string.format(
			"[cibles] %s tick %d charge %d, joueur (%.2f ; %.2f) regard %d, %s ; %s ; %d coup(s) porté(s)",
			tostring(state.moveId),
			state.moveTick,
			state.charge,
			state.body.x,
			state.body.y,
			state.body.facing,
			table.concat(zones, ", "),
			if #report > 0 then table.concat(report, " | ") else "aucun autre combattant",
			strikes
		)
	)
end

-- Cette méthode permet de brancher le combat du joueur local lorsque le client démarre : elle suit sa simulation
-- tick par tick pour annoncer ses coups, signaler ceux qui touchent et lui faire encaisser ceux qu'il reçoit.
function CombatController.start(stage: StageTypes.Stage)
	local remote = ReplicatedStorage:WaitForChild(CombatConfig.REMOTE) :: RemoteEvent
	currentStage = stage
	-- Éjections, coups bloqués et messages des prises envoyés par le serveur, appliqués au tick suivant de la
	-- simulation (prises d'abord, puis coups bloqués, puis éjections)
	local launches: { { impulse: Types.Impulse, hitlag: number } } = {}
	local blocks: { Types.Block } = {}
	local grabEvents: { { any } } = {}
	-- Contres jugés par le serveur (emplacement, regard, dégâts à rendre, arrêt sur image), appliqués avant les éjections
	local counters: { { any } } = {}
	-- Attaques annulées par celle d'un adversaire (issue #97 : son modèle, le recul), appliquées avant tout le reste : une prise
	-- ou un coup reçu l'emporte ; objets annulés (emplacement, âge)
	local rebounds: { { opponent: Model?, rebound: Types.Rebound } } = {}
	local cancelled: { { slot: string, age: number } } = {}
	-- Pause des coups portés (issue #105) : ticks vus par ce client, coups annoncés (le numéro du dernier, qui les distingue), causes de
	-- la pause en cours, vraies durées données par le serveur (numéro du coup, ticks)
	local tick, strikeCount = 0, 0
	local pause: StrikePause.Pause = {}
	local granted: { { number: number, hitlag: number } } = {}
	-- Rebords refusés par le serveur (bloc, côté) : déjà tenus, appliqués au tick suivant
	local refusals: { { number } } = {}
	MovementController.setLedgeBlocker(blockedLedges)
	-- Dernier coup annoncé, et modèle pour lequel il l'a été (un nouveau personnage repart de zéro)
	local announcedSeq = 0
	local announcedChargeSeq = 0
	local announcedModel: Model? = nil
	local meter = EjectionMeter.new()

	remote.OnClientEvent:Connect(function(action, first, second, third, fourth, fifth, sixth)
		if
			action == CombatConfig.ACTION_LAUNCH
			and typeof(first) == "number"
			and typeof(second) == "number"
			and typeof(third) == "number"
			and typeof(fourth) == "number"
		then
			local impulse = { force = first, angle = second, direction = third }
			table.insert(launches, { impulse = impulse, hitlag = fourth })
		elseif
			action == CombatConfig.ACTION_BLOCK
			and typeof(first) == "number"
			and typeof(second) == "number"
			and typeof(third) == "number"
			and typeof(fourth) == "number"
			and typeof(fifth) == "boolean"
		then
			table.insert(blocks, { vx = first, stun = second, hitlag = third, shield = fourth, broken = fifth })
		elseif action == CombatConfig.ACTION_PAUSE and typeof(first) == "number" and typeof(second) == "number" then
			table.insert(granted, { number = first, hitlag = second })
		elseif action == CombatConfig.ACTION_HOLD and typeof(first) == "number" then
			table.insert(grabEvents, { action, first })
		elseif action == CombatConfig.ACTION_GRAB_REFUSED then
			table.insert(grabEvents, { action })
		elseif
			action == CombatConfig.ACTION_HELD
			and typeof(first) == "number"
			and typeof(second) == "number"
			and typeof(third) == "number"
			and typeof(fourth) == "number"
		then
			table.insert(grabEvents, { action, first, second, third, fourth })
		elseif action == CombatConfig.ACTION_RELEASE and typeof(first) == "number" and typeof(second) == "number" then
			table.insert(grabEvents, { action, first, second })
		elseif
			action == CombatConfig.ACTION_LEDGE_REFUSED
			and typeof(first) == "number"
			and typeof(second) == "number"
		then
			table.insert(refusals, { first, second })
		elseif
			action == CombatConfig.ACTION_COUNTER
			and typeof(first) == "string"
			and typeof(second) == "number"
			and typeof(third) == "number"
			and typeof(fourth) == "number"
		then
			table.insert(counters, { first, second, third, fourth } :: { any })
		elseif
			action == CombatConfig.ACTION_REBOUND
			and typeof(second) == "number"
			and typeof(third) == "number"
			and typeof(fourth) == "number"
		then
			local slot = if typeof(fifth) == "string" then fifth else nil
			local undo = if sixth == 1 or sixth == -1 then sixth :: number else nil
			local rebound = { hitlag = second, ticks = third, vx = fourth, slot = slot, undo = undo }
			if rebound.undo and #launches > 0 then
				-- Le coup repris est le dernier reçu : arrivé dans la même image, il n'est pas encore appliqué, rien à défaire
				table.remove(launches)
				rebound.undo = nil
			end
			table.insert(rebounds, { opponent = first, rebound = rebound })
		elseif
			action == CombatConfig.ACTION_OBJECT_CANCELLED
			and typeof(first) == "string"
			and typeof(second) == "number"
		then
			table.insert(cancelled, { slot = first, age = second })
		end
	end)

	MovementController.onFighterTick(function(previous: Fighter.State, current: Fighter.State, model: Model)
		local state = current
		tick += 1
		local character = CharacterRegistry.of(model)
		local probing = RunService:IsStudio() and Workspace:GetAttribute(DebugConfig.COMBAT_PROBE_ATTRIBUTE) == true
		local targetProbing = RunService:IsStudio()
			and Workspace:GetAttribute(DebugConfig.TARGET_PROBE_ATTRIBUTE) == true
		if model ~= announcedModel then
			announcedModel = model
			announcedSeq = 0
			announcedChargeSeq = 0
			table.clear(launches)
			table.clear(blocks)
			table.clear(grabEvents)
			table.clear(refusals)
			table.clear(counters)
			table.clear(rebounds)
			table.clear(cancelled)
			table.clear(pause)
			table.clear(granted)
			table.clear(projectiles)
			table.clear(projectileSlots)
			meter.record = nil
		end

		watchAnnouncements(model)

		-- Rebord : accroche, façon de le quitter ou lâcher, d'après le tick simulé (avant les messages du serveur)
		local ledgeKind, ledgePlatform, ledgeSide = Fighter.ledgeEvent(previous, current)
		if ledgeKind then
			remote:FireServer(CombatConfig.ACTION_LEDGE, ledgeKind, ledgePlatform, ledgeSide)
		end
		-- Mis à terre : écrasement, rattrapage, relevé, ou fin de la culbute ; avant le coup qui l'en sort
		local downKind, prone = Fighter.downEvent(previous, current)
		if downKind then
			remote:FireServer(CombatConfig.ACTION_DOWN, downKind, prone)
		end
		-- Chute impuissante : entrée ou sortie, annoncée pour que les autres clients en jouent la pose
		if state.helpless ~= previous.helpless then
			remote:FireServer(CombatConfig.ACTION_HELPLESS, state.helpless)
		end
		-- Rebord refusé par le serveur : un autre le tenait déjà
		for _, refusal in refusals do
			state = Fighter.applyLedgeRefused(state, refusal[1], refusal[2])
		end
		table.clear(refusals)

		-- Coup usé, chargé moins longtemps pour le serveur, ou sur une cible à terre : il fige moins longtemps que prévu
		for _, entry in granted do
			local remaining = StrikePause.grant(pause, entry.number, entry.hitlag, tick)
			if remaining and state.moveId then
				state = Fighter.shortenHitlag(state, remaining)
			end
		end
		table.clear(granted)

		-- Attaque annulée par celle d'un adversaire, ou par un objet : pause, puis recul au sol
		for _, entry in rebounds do
			local before = state
			state = Fighter.applyRebound(state, character, entry.opponent, entry.rebound)
			if state ~= before then
				-- Cette pause-ci va à son terme, même si un coup porté fige moins longtemps
				StrikePause.add(pause, before.hitlag, nil, tick, entry.rebound.hitlag)
			end
		end
		table.clear(rebounds)

		-- Prises : saisie confirmée (durée du maintien) ou refusée, saisi par un autre, libéré
		for _, event in grabEvents do
			local kind = event[1]
			if kind == CombatConfig.ACTION_HOLD then
				state = Fighter.confirmHold(state, event[2])
			elseif kind == CombatConfig.ACTION_GRAB_REFUSED then
				state = Fighter.cancelHold(state, character)
			elseif kind == CombatConfig.ACTION_HELD then
				state = Fighter.applyHeld(state, event[2], event[3], event[4], event[5])
			elseif kind == CombatConfig.ACTION_RELEASE then
				state = Fighter.applyRelease(state, event[2], event[3])
			end
		end
		table.clear(grabEvents)

		-- Coups reçus, bloqués puis non bloqués : le dernier l'emporte s'il y en a plusieurs dans le même tick
		local tuning = CombatTuning.current()
		for _, block in blocks do
			state = Fighter.applyBlock(state, block, tuning)
		end
		table.clear(blocks)
		-- Contre réussi : la riposte part, sans annonce (le serveur l'a lancée)
		for _, counter in counters do
			state = Fighter.applyCounter(state, character, counter[1], counter[2], counter[3], counter[4])
		end
		table.clear(counters)
		for _, entry in launches do
			local launch = Ejection.launch(entry.impulse, state.body.grounded, entry.hitlag)
			if probing then
				EjectionMeter.begin(meter, state.body.x, state.body.y, launch, "joueur local")
			end
			state = Fighter.applyHit(state, launch, tuning)
		end
		table.clear(launches)

		-- Bouclier : levé, baissé, ou cassé en le tenant (une casse par un coup bloqué vient du serveur, qui la
		-- connaît). Quitté pour une roulade ou une saisie, c'est l'annonce du coup qui le baisse : le serveur contrôle
		-- que la roulade part bien du bouclier levé
		local wasShielding, isShielding = Fighter.isShielding(previous), Fighter.isShielding(state)
		local startsMove = state.moveId ~= nil and state.moveSeq ~= announcedSeq
		if isShielding and not wasShielding then
			remote:FireServer(CombatConfig.ACTION_SHIELD, CombatConfig.SHIELD_UP, state.shield)
		elseif wasShielding and not isShielding and not startsMove then
			local broken = state.shieldBreak > 0 and state.hitlag == 0
			remote:FireServer(
				CombatConfig.ACTION_SHIELD,
				if broken then CombatConfig.SHIELD_BREAK else CombatConfig.SHIELD_DOWN
			)
		end

		-- Annonces : départ d'un coup, et fin quand il est interrompu avant son terme (atterrissage, coup reçu), avec la
		-- récupération que cet atterrissage lui coûte (0 : aucune) et le tick du coup où il a eu lieu
		if state.moveId and state.moveSeq ~= announcedSeq then
			announcedSeq = state.moveSeq
			-- Sa place : le serveur voit encore un coureur là où il était il y a quelques ticks (issue #135)
			remote:FireServer(CombatConfig.ACTION_START, state.moveId, state.body.facing, state.body.x)
		elseif previous.moveId and not state.moveId then
			local move = Fighter.currentMove(previous, character)
			if move and previous.moveTick + 1 < Moves.duration(move, previous.charge) then
				remote:FireServer(CombatConfig.ACTION_END, state.landingLag, previous.moveTick + 1)
				if probing and move.air and state.body.grounded then
					print(
						string.format(
							"[combat] %s : posé au tick %d, récupération %d ticks (bouclier pressé il y a %d ticks)",
							move.label,
							previous.moveTick + 1,
							state.landingLag,
							state.shieldAge
						)
					)
				end
			end
		end
		-- Récupération d'une attaque aérienne écourtée (arrêté au bord, ou tombé) : il est déjà libre
		if Fighter.recoveredEarly(previous, state) then
			remote:FireServer(CombatConfig.ACTION_RECOVERED)
		end
		-- Smash : sa charge, une fois, au tick où elle cesse (0 s'il est sorti aussitôt). Le serveur la compare à
		-- la durée qu'il a mesurée depuis le départ du coup
		local ongoing = if state.moveId then character.moves[state.moveId] else nil
		if ongoing and ongoing.chargeable and not state.charging and state.moveSeq ~= announcedChargeSeq then
			announcedChargeSeq = state.moveSeq
			remote:FireServer(CombatConfig.ACTION_CHARGE, state.charge)
		end

		-- Esquive aérienne lancée, appui de matraquage compté (le serveur en décide la portée)
		if state.airDodgeSeq ~= previous.airDodgeSeq then
			remote:FireServer(CombatConfig.ACTION_AIR_DODGE, state.airDodgeX ~= 0 or state.airDodgeY ~= 0)
		end
		if state.held and state.mashSeq ~= previous.mashSeq then
			remote:FireServer(CombatConfig.ACTION_MASH)
		elseif previous.shieldBreak > 0 then
			-- Sonné : chaque appui l'écourte, deux au plus par tick
			for _ = previous.mashSeq + 1, state.mashSeq do
				remote:FireServer(CombatConfig.ACTION_MASH)
			end
		end

		-- Coups portés : l'attaquant se fige tout de suite, le serveur décide des dégâts et de l'éjection
		if state.moveId == Moves.Slots.Grab then
			local targetId, hitbox = Fighter.detectGrab(state, character, collectTargets(model), tuning)
			if targetId then
				state = Fighter.beginHold(state, targetId)
				remote:FireServer(CombatConfig.ACTION_GRAB, targetId, hitbox)
			end
		elseif state.moveId then
			local shapes = if targetProbing then Fighter.activeShapes(state, character) else {}
			local report = if #shapes > 0 then {} else nil
			local targets = collectTargets(model, report)
			local strikes = Fighter.detectHits(state, character, targets)
			if report then
				printTargetProbe(state, shapes, report, #strikes)
			end
			for _, strike in strikes do
				local hitlag = Knockback.hitlag(strike.hit.damage, tuning)
				strikeCount += 1
				StrikePause.add(pause, state.hitlag, strikeCount, tick, hitlag)
				state = Fighter.registerHit(state, strike.id, hitlag, strike.group)
				-- Où il se voit par rapport à sa cible, et à quel tick du coup : le serveur s'en sert contre un bouclier entamé
				local offsetX, offsetY = 0, 0
				for _, target in targets do
					if target.id == strike.id then
						offsetX, offsetY = state.body.x - target.x, state.body.y - target.y
					end
				end
				local own = state.moveTick - state.charge
				remote:FireServer(CombatConfig.ACTION_HIT, strike.id, strike.hitbox, strikeCount, offsetX, offsetY, own)
				for _, listener in strikeListeners do
					listener(state, character, strike)
				end
			end
		end

		-- Objets lancés (issue #29) : le nouveau part devant le joueur ; chacun avance, un objet de contact finit sur le
		-- premier combattant qu'il touche, et à sa fin (sauf hors des limites) il explose : le client signale au
		-- serveur l'explosion et les combattants pris dedans, le serveur juge et applique (le lanceur n'est pas figé)
		local launchedSlot, def = Fighter.projectileLaunch(previous, state, character, tuning)
		if launchedSlot and def then
			table.insert(projectiles, Projectile.spawn(def, state.body.x, state.body.y, state.body.facing))
			table.insert(projectileSlots, launchedSlot)
		end
		-- Objets annulés par une attaque (issue #97) : retirés, sans explosion
		for _, entry in cancelled do
			local flying = {}
			for index, p in projectiles do
				table.insert(flying, { p = p, slot = projectileSlots[index] })
			end
			local index = Projectile.nearestAge(flying, entry.slot, entry.age)
			if index then
				table.remove(projectiles, index)
				table.remove(projectileSlots, index)
				state = Fighter.objectGone(state, entry.slot)
			end
		end
		table.clear(cancelled)
		if #projectiles > 0 then
			local targets = collectTargets(model)
			for index = #projectiles, 1, -1 do
				local p = Projectile.step(projectiles[index], stage)
				local contact: Model? = nil
				for _, target in targets do
					local rects = Hitboxes.hurtRects(target.x, target.y, target.hurtbox)
					if Projectile.meets(p, rects, target.bubble) then
						p = Projectile.finish(p, Projectile.Ends.Hit)
						contact = target.id
						break
					end
				end
				local slot = projectileSlots[index]
				if not p.ended then
					projectiles[index] = p
				else
					table.remove(projectiles, index)
					table.remove(projectileSlots, index)
					if Projectile.explodes(p) then
						local candidates: { Explosion.Candidate } = {
							{
								id = model,
								rects = Hitboxes.hurtRects(
									state.body.x,
									state.body.y,
									Fighter.hurtbox(state, character)
								),
								bubble = Fighter.bubble(state, tuning),
							},
						}
						for _, target in targets do
							table.insert(candidates, {
								id = target.id,
								rects = Hitboxes.hurtRects(target.x, target.y, target.hurtbox),
								bubble = target.bubble,
							})
						end
						local explosion = p.def.explosion
						local hit = Explosion.targets(explosion, p.x, p.y, candidates, model)
						remote:FireServer(CombatConfig.ACTION_EXPLODE, slot, p.age, hit, contact)
						table.insert(blasts, { x = p.x, y = p.y, def = explosion, at = os.clock() })
					end
					-- Fini (même avant sa durée de vie, sorti des limites) : le spécial qui le lance redevient disponible
					state = Fighter.objectGone(state, slot)
				end
			end
		end
		-- Petit coup du maintien : le serveur l'applique à la cible tenue, le teneur se fige. Une projection ne fige personne
		if Fighter.pummelLands(previous, state, character) then
			local pummel = (character.moves[Moves.Slots.Grab] :: Types.Move).pummel :: Types.Pummel
			remote:FireServer(CombatConfig.ACTION_PUMMEL)
			state = Fighter.freeze(state, math.floor(pummel.hitlag * tuning.hitlagScale + 0.5))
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
