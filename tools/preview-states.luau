-- Exporte des scènes à un ou deux combattants (coups reçus, bouclier, prises, esquives, rebord, spéciaux) pour les voir sans
-- Studio : la vraie simulation (Shared.Combat.Fighter) les joue, et le vrai Client.PoseController les pose, avec un moteur
-- simulé. tools/blender/preview_novice.py en rend les images (`NOVICE_PARTS=scenes`), tools/preview-states-montage.py monte
-- planches et vidéos. Usage :
--   lune run tools/preview-states.luau <sortie.json> [scènes séparées par des virgules] [remote]
-- « Avant » se fait avec le même outil lancé depuis une copie de l'ancienne arborescence (`git archive <commit> src tests/lib
-- tools/animations`). `remote` : montre chaque combattant comme l'autre joueur le voit, d'après les annonces du serveur.
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Builder = require("./animations/Builder")
local Loader = require("../tests/lib/Loader")
local sources = require("./animations/Novice")

local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
local out = process.args[1] or error("sortie manquante")
local only = process.args[2]
local remoteView = process.args[3] == "remote"
-- Studs couverts par l'image et hauteur de son centre : les mêmes que `NOVICE_VIEW` au rendu
local VIEW = string.split(process.env.NOVICE_VIEW or "480,15,3.3", ",")
local SPAN, CENTER = tonumber(VIEW[2]), tonumber(VIEW[3])

local clips = {}
for _, clip in sources.clips do
	clips[clip.name] = clip
end

-- Cette méthode permet de lire une piste de déplacement à un instant lorsqu'elle sert de fond.
local function track(name: string, time: number): { [string]: any }
	local clip = clips[name]
	local t = if clip.loop then time % clip.length else math.min(time, clip.length)
	return (Builder.solve(clip.at(t), clip.legs))
end

local lib = Loader.new()
local AnimationPlayback = lib:require("src/shared/AnimationPlayback")
local Body = lib:require("tests/lib/Body")
local Characters = lib:require("src/shared/Characters")
local Clash = lib:require("src/shared/Combat/Clash")
local CombatConfig = lib:require("src/shared/CombatConfig")
local DefenseConfig = lib:require("src/shared/DefenseConfig")
-- Absents d'une arborescence d'avant l'issue #103
local DownConfig = if fs.isFile("src/shared/DownConfig.luau") then lib:require("src/shared/DownConfig") else nil
local Downed = lib:require("src/shared/Combat/Downed")
local Ejection = lib:require("src/shared/Combat/Ejection")
local Fighter = lib:require("src/shared/Combat/Fighter")
local Hitboxes = lib:require("src/shared/Combat/Hitboxes")
local Knockback = lib:require("src/shared/Combat/Knockback")
local LedgeConfig = lib:require("src/shared/LedgeConfig")
local MovementConfig = lib:require("src/shared/MovementConfig")
local Moves = lib:require("src/shared/Combat/Moves")
local Projectile = lib:require("src/shared/Combat/Projectile")
local SET = lib:require("src/shared/Animations/Novice")
local Shield = lib:require("src/shared/Combat/Shield")
local ShieldConfig = lib:require("src/shared/ShieldConfig")
local StruckLook = lib:require("src/shared/Combat/StruckLook")

-- `STATES_CHARACTER=Chud` : les mêmes scènes jouées par un autre personnage
local CHARACTER = process.env.STATES_CHARACTER or "Novice"
local NOVICE = Characters[CHARACTER]
local TUNING = CombatConfig.TUNING
local DT = MovementConfig.TICK_DURATION
local STAGE = {
	id = "Scene",
	platforms = {
		{ name = "Sol", rect = { left = -14, right = 200, bottom = -12, top = 0 }, passThrough = false },
	},
	blastZone = { left = -400, right = 400, bottom = -400, top = 400 },
}

-- Cette méthode permet de créer un client simulé lorsqu'une scène commence : son horloge, ses modèles, et le vrai
-- PoseController. `localName` : combattant que ce client joue.
local function newClient(names: { string }, localName: string?)
	local client = { clock = 100, models = {}, props = {}, state = nil }
	local step
	local draws = {}
	local loader
	loader = Loader.new({
		Players = { LocalPlayer = {} },
		UserInputService = {},
		AssetService = {},
		Workspace = {},
		RunService = {
			PreSimulation = {
				Connect = function(_, callback)
					step = callback
				end,
			},
			BindToRenderStep = function(_, _, _, callback)
				table.insert(draws, callback)
			end,
			IsStudio = function()
				return false
			end,
		},
		CollectionService = {},
	}, {
		os = {
			clock = function()
				return client.clock
			end,
		},
		script = {},
	})
	loader.globals.script.Parent = loader.game:GetService("StarterPlayer").StarterPlayerScripts.Client
	for _, name in names do
		local model = { name = name, attributes = {}, joints = {} }
		local present = {}
		for _, joint in CombatConfig.JOINTS do
			local instance = { Name = joint, C0 = CFrame.new(), Transform = CFrame.new() }
			function instance.IsA(_, class: string)
				return class == "Motor6D"
			end
			model.joints[joint] = instance
			table.insert(present, instance)
		end
		model.root = {
			IsA = function()
				return true
			end,
			CFrame = CFrame.new(),
			Position = Vector3.new(),
			AssemblyLinearVelocity = Vector3.new(),
		}
		function model.GetAttribute(_, attribute: string)
			return model.attributes[attribute]
		end
		function model.GetDescendants()
			return present
		end
		model.DescendantAdded = { Connect = function() end }
		model.AncestryChanged = model.DescendantAdded
		function model.FindFirstChild(_, child: string)
			return if child == "HumanoidRootPart" then model.root else nil
		end
		client.models[name] = model
	end
	loader.cache["src/client/MovementController.luau"] = {
		getState = function()
			return client.state, if localName then client.models[localName] else nil
		end,
	}
	if fs.isFile("src/client/PropDisplay.luau") then
		loader.cache["src/client/PropDisplay.luau"] = {
			show = function(model, prop, tick, duration)
				client.props[model.name] = if prop then { prop, tick, duration } else nil
			end,
		}
	end
	loader.services.CollectionService.GetTagged = function()
		local list = {}
		for _, name in names do
			table.insert(list, client.models[name])
		end
		return list
	end
	loader:require("src/client/PoseController").start(STAGE)
	-- Cette méthode permet de faire passer une image chez ce client lorsque la scène avance d'un tick.
	function client.frame()
		step(DT)
		for _, draw in draws do
			draw(DT)
		end
		client.clock += DT
	end
	return client
end

-- Cette méthode permet de rejouer Client.AnimationController lorsqu'une scène avance : rend le mélange des pistes de fond.
local function newBackground()
	local tracks: { any } = {}
	local playing: string?, from: string?, backward = nil, nil, false
	local ticks, name, movement = 0, nil, nil
	return function(state: any): { [string]: any }
		local body = state.body
		local entered = state.name ~= name or playing == nil
		if entered then
			from, ticks = name, 0
		end
		if body.name ~= movement or body.ticksInState == 0 then
			backward = AnimationPlayback.isBackward(body.vx, body.facing)
		end
		name, movement = state.name, body.name
		local current = nil
		for _, each in tracks do
			current = if each.clip == playing and each.target == 1 then each else current
		end
		local step = AnimationPlayback.next(
			SET,
			playing,
			state.name,
			math.abs(body.vx),
			entered,
			from,
			ticks * DT,
			backward,
			if entered and body.name == state.name then body.ticksInState * DT else nil,
			if current then current.time else nil
		)
		ticks += 1
		if step.switch then
			local phase = 0
			for _, each in tracks do
				if each.clip == playing and step.syncPhase then
					phase = each.time / clips[each.clip].length % 1
				end
				each.target, each.fade = 0, step.fade
			end
			table.insert(tracks, {
				clip = step.clip,
				time = if step.offset > 0 and not clips[step.clip].loop
					then step.offset
					else phase * clips[step.clip].length,
				weight = if step.fade <= 0 then 1 else 0,
				target = 1,
				fade = step.fade,
			})
			playing = step.clip
		end
		for number = #tracks, 1, -1 do
			local each = tracks[number]
			local delta = if each.fade > 0 then DT / each.fade else 1
			each.weight = if each.weight < each.target
				then math.min(each.weight + delta, 1)
				else math.max(each.weight - delta, each.target)
			if each.clip == playing and each.target == 1 then
				each.time = if step.restart then 0 else each.time + DT * step.rate
			elseif each.weight <= 0 then
				table.remove(tracks, number)
			end
		end
		local result: { [string]: any } = {}
		local total = 0
		for _, each in tracks do
			if each.weight > 0 then
				total += each.weight
				for joint, transform in track(each.clip, each.time) do
					local under = result[joint]
					result[joint] = if under then under:Lerp(transform, each.weight / total) else transform
				end
			end
		end
		return result
	end
end

-- Cette méthode permet d'arrondir une valeur lorsqu'on l'écrit : le fichier reste petit.
local function round(value: number): number
	return math.round(value * 1e4) / 1e4
end

-- Cette méthode permet de décrire une pièce hors du corps (forme, couleur, taille et place) lorsqu'on l'écrit.
local function extra(shape: string, size: any, color: { number }, frame: any): { any }
	local values = { round(size.X), round(size.Y), round(size.Z) }
	for _, value in { frame:GetComponents() } do
		table.insert(values, round(value))
	end
	return { shape, color, values }
end

local SHIRTS = { A = { 74, 144, 226 }, B = { 214, 72, 62 } }

-- Cette méthode permet de poser les annonces du serveur sur un modèle lorsque son combattant change d'occupation.
local function announce(actor: any, attribute: string, value: string?)
	actor.stamp += 1
	actor.attributes[attribute] = if value then actor.stamp .. ":" .. value else ""
end

-- Cette méthode permet d'annoncer un bouclier levé, ou qui vient de bloquer, comme le fait le serveur.
local function announceGuard(actor: any)
	local state, stats = actor.state, TUNING.shield
	local reserve = Shield.announcedReserve(state.shield, math.max(state.shieldUp - 1, 0), stats)
	local frozen = if state.shieldStun > 0 then state.hitlag + state.shieldStun else 0
	announce(actor, ShieldConfig.ATTRIBUTE, string.format("%s:%.2f:%d", ShieldConfig.KIND_UP, reserve, frozen))
end

-- Cette méthode permet d'annoncer une casse, comme le fait le serveur : ticks jusqu'à sa fin, et jusqu'à ce qu'il soit sonné.
local function announceBreak(actor: any)
	local state, actions = actor.state, DownConfig.ACTIONS
	local flight = Shield.flightTicks(TUNING.shield, NOVICE.movement, STAGE, state.body.x, state.body.y)
	local dizzyAt = state.hitlag + flight + actions.BreakCrash.ticks + actions.BreakStand.ticks
	local value = string.format("%s:%d:%d", ShieldConfig.KIND_BREAK, dizzyAt + state.shieldBreak, dizzyAt)
	announce(actor, ShieldConfig.ATTRIBUTE, value)
end

-- Cette méthode permet de faire encaisser un coup bloqué à un combattant, et de l'annoncer.
local function block(actor: any, blocked: any)
	actor.state = Fighter.applyBlock(actor.state, blocked, TUNING)
	announce(actor, CombatConfig.FREEZE_ATTRIBUTE, tostring(blocked.hitlag))
	if blocked.broken then
		announceBreak(actor)
		announce(actor, DownConfig.ATTRIBUTE, DownConfig.Kinds.BreakFly .. ":0")
	else
		announceGuard(actor)
	end
end

-- Cette méthode permet d'annoncer comme le serveur ce qu'un combattant vient de faire lorsqu'un tick se termine.
local function broadcast(actor: any, previous: any)
	local state = actor.state
	if state.moveSeq ~= previous.moveSeq and state.moveId then
		announce(actor, CombatConfig.MOVE_ATTRIBUTE, state.moveId)
	elseif state.airDodgeSeq ~= previous.airDodgeSeq then
		local directed = state.airDodgeX ~= 0 or state.airDodgeY ~= 0
		announce(
			actor,
			CombatConfig.MOVE_ATTRIBUTE,
			if directed then DefenseConfig.AIR_DODGE_DIRECTED_MOVE else DefenseConfig.AIR_DODGE_MOVE
		)
	elseif state.pummelTick == 1 and previous.pummelTick ~= 1 then
		announce(actor, CombatConfig.MOVE_ATTRIBUTE, DefenseConfig.PUMMEL_MOVE)
	end
	-- Coup interrompu avant son terme (Client.CombatController) ; une saisie réussie n'en dit rien
	local cut = if previous.moveId and not state.moveId then NOVICE.moves[previous.moveId] else nil
	if cut and not state.holding and previous.moveTick + 1 < Moves.duration(cut) then
		if state.landingLag > 0 then
			announce(actor, CombatConfig.LANDING_ATTRIBUTE, tostring(state.landingLag))
		end
		announce(actor, CombatConfig.MOVE_ATTRIBUTE, nil)
	end
	if Fighter.recoveredEarly(previous, state) then
		announce(actor, CombatConfig.LANDING_ATTRIBUTE, "0")
	end
	local up, was = Fighter.isShielding(state), Fighter.isShielding(previous)
	if up and not was then
		announceGuard(actor)
	elseif state.shieldBreak > 0 and previous.shieldBreak == 0 then
		announceBreak(actor)
	elseif (was and not up and state.shieldBreak == 0) or (previous.shieldBreak > 0 and state.shieldBreak == 0) then
		announce(actor, ShieldConfig.ATTRIBUTE, nil)
	end
	local broken = Downed.isBreak(state.downKind)
	if state.downKind ~= previous.downKind and (broken or Downed.isBreak(previous.downKind)) then
		local prone = if state.prone then ":1" else ":0"
		announce(actor, DownConfig.ATTRIBUTE, if broken then state.downKind .. prone else nil)
	end
	if DownConfig then
		local down, prone = Fighter.downEvent(previous, state)
		if down then
			local free = down == DownConfig.Kinds.Free
			announce(actor, DownConfig.ATTRIBUTE, if free then nil else down .. ":" .. (if prone then 1 else 0))
		end
	end
	local kind = Fighter.ledgeEvent(previous, state)
	if kind then
		announce(actor, LedgeConfig.ATTRIBUTE, kind .. ":0:")
	end
	if state.helpless ~= previous.helpless then
		actor.attributes[CombatConfig.HELPLESS_ATTRIBUTE] = if state.helpless then true else nil
	end
	local holds, held = state.holding ~= nil, state.held
	if holds ~= (previous.holding ~= nil) or held ~= previous.held then
		local grab = if holds then DefenseConfig.KIND_HOLD elseif held then DefenseConfig.KIND_HELD else nil
		-- La cible projetée reste tenue jusqu'à son départ ; son teneur aussi, pour le serveur
		announce(actor, DefenseConfig.GRAB_ATTRIBUTE, grab)
	end
end

local scenes = require("./preview-scenes")

-- Cette méthode permet de jouer une scène et d'en écrire chaque image lorsqu'on l'exporte.
local function export(scene: any)
	local names = if scene.B then { "A", "B" } else { "A" }
	local actors = {}
	for _, name in names do
		local spec = scene[name]
		local state = Fighter.newState(spec.x or 0, spec.y or 0, spec.facing or 1, NOVICE, STAGE)
		if (spec.y or 0) > 0 then
			state.body.grounded = false
			state.body.name = "Fall"
		end
		actors[name] = {
			name = name,
			spec = spec,
			state = state,
			percent = spec.percent or 0,
			attributes = {},
			stamp = 0,
			turn = if (spec.facing or 1) > 0 then 0 else 1,
			background = newBackground(),
			client = newClient(names, if remoteView then nil else name),
		}
	end
	local objects = {}
	local frames = {}
	local camera = { x = scene.cx or 0, y = scene.cy or 0 }
	local hands = {}
	for index = 1, scene.ticks do
		local previous = {}
		for name, actor in actors do
			previous[name] = actor.state
			local input = { moveX = 0, run = true, jump = false, down = false }
			for key, value in (if actor.spec.input then actor.spec.input(index, actor.state, actors) or {} else {}) do
				input[key] = value
			end
			if actor.spec.set then
				actor.spec.set(index, actor.state)
			end
			actor.state = Fighter.step(actor.state, input, NOVICE, STAGE, TUNING)
			local slot, def = Fighter.projectileLaunch(previous[name], actor.state, NOVICE, TUNING)
			if slot and def then
				local body = actor.state.body
				table.insert(objects, Projectile.spawn(def, body.x, body.y, body.facing))
			end
		end
		for number = #objects, 1, -1 do
			objects[number] = Projectile.step(objects[number], STAGE)
			if objects[number].ended then
				table.remove(objects, number)
			end
		end
		-- Petit serveur : coups portés, coups bloqués, saisies, petits coups, projections, et événements de la scène
		for name, actor in actors do
			local other = actors[if name == "A" then "B" else "A"]
			-- Cette méthode permet de faire encaisser un coup lorsqu'il touche, avec ses annonces.
			-- `thrown` : projeté, il part sans pause.
			local function hurt(target: any, hit: any, facing: number, side: number, thrown: boolean?)
				target.percent = Knockback.percentAfter(target.percent, hit)
				local launch = Knockback.launch(hit, target.percent, NOVICE.movement.weight, facing, side, TUNING)
				if thrown then
					launch.hitlag = 0
				end
				target.state = Fighter.applyHit(target.state, launch, TUNING)
				if CombatConfig.FREEZE_ATTRIBUTE then
					announce(target, CombatConfig.FREEZE_ATTRIBUTE, tostring(launch.hitlag))
				end
				if DownConfig then
					local knocked = Ejection.knocksDown(launch.impulse)
					announce(target, DownConfig.ATTRIBUTE, if knocked then DownConfig.Kinds.Tumble .. ":0" else nil)
				end
				announce(
				target,
				CombatConfig.STUN_ATTRIBUTE,
				StruckLook.announcement(launch.hitlag + launch.hitstun, target.state.body.facing)
			)
				announce(target, CombatConfig.MOVE_ATTRIBUTE, nil)
			end
			local event = scene.events and scene.events[index] and scene.events[index][name]
			if event and event.release then
				actor.state = Fighter.applyRelease(actor.state, event.release, DefenseConfig.GRAB.releaseLag)
			elseif event and event.hit then
				hurt(actor, event.hit, event.from or 1, event.from or 1)
			elseif event and event.rebound then
				local rebound = Clash.rebound(event.rebound, event.from)
				actor.state = Fighter.applyRebound(actor.state, NOVICE, nil, rebound)
				announce(actor, CombatConfig.MOVE_ATTRIBUTE, nil)
				announce(actor, CombatConfig.REBOUND_ATTRIBUTE, rebound.hitlag .. ":" .. rebound.ticks)
			elseif event and event.block then
				local blocked = Shield.block(event.block, actor.state.shield, event.from or 1, TUNING)
				block(actor, blocked)
			end
			if other then
				local body, state = other.state.body, actor.state
				local target = {
					id = other.name,
					x = body.x,
					y = body.y,
					hurtbox = Fighter.hurtbox(other.state, NOVICE),
					bubble = Fighter.bubble(other.state, TUNING),
					grabbable = not other.state.held and other.state.holding == nil,
				}
				if not Fighter.isIntangible(other.state, NOVICE, TUNING) and not other.state.held then
					for _, strike in Fighter.detectHits(state, NOVICE, { target }) do
						actor.state = Fighter.registerHit(
							actor.state,
							strike.id,
							Knockback.hitlag(strike.hit.damage, TUNING),
							strike.group
						)
						local side = if body.x >= state.body.x then 1 else -1
						if strike.blocked then
							block(other, Shield.block(strike.hit, other.state.shield, side, TUNING))
						else
							hurt(other, strike.hit, state.body.facing, side)
						end
					end
					local grabbed = Fighter.detectGrab(state, NOVICE, { target }, TUNING)
					if grabbed then
						actor.state = Fighter.confirmHold(Fighter.beginHold(actor.state, other.name), 200)
						local facing = state.body.facing
						other.state = Fighter.applyHeld(
							other.state,
							state.body.x + facing * NOVICE.moves.Grab.holdDistance,
							state.body.y,
							-facing,
							200
						)
					end
				end
				if Fighter.pummelLands(previous[name], actor.state, NOVICE) then
					actor.state = Fighter.freeze(actor.state, NOVICE.moves.Grab.pummel.hitlag)
				elseif Fighter.throwLands(previous[name], actor.state, NOVICE) then
					local move = NOVICE.moves[actor.state.moveId]
					-- Une projection arrière vient de le retourner : elle part dans le dos de son regard d'avant
					local facing = actor.state.body.facing * (if move.hit.push.back then -1 else 1)
					hurt(other, move.hit, facing, facing, true)
				end
			end
		end
		for name, actor in actors do
			broadcast(actor, previous[name])
		end
		-- Images : chaque client voit son combattant d'après sa simulation, l'autre d'après ses annonces
		local places = {}
		for name, actor in actors do
			local body = actor.state.body
			local goal = if body.facing > 0 then 0 else 1
			local delta = DT / MovementConfig.TURN_TIME
			actor.turn = if Fighter.isStruck(actor.state)
				then goal
				elseif actor.turn < goal
				then math.min(actor.turn + delta, goal)
				else math.max(actor.turn - delta, goal)
			places[name] = CFrame.new(body.x, body.y + 3, 0) * CFrame.Angles(0, -math.pi / 2 - actor.turn * math.pi, 0)
			actor.pose = actor.background(actor.state)
		end
		local shown = {}
		for name, actor in actors do
			local client = actor.client
			client.state = actor.state
			for other, seen in actors do
				local model = client.models[other]
				local body = seen.state.body
				model.root.CFrame = places[other]
				model.root.Position = places[other].Position
				model.root.AssemblyLinearVelocity = if seen.state.hitlag > 0
					then Vector3.new()
					else Vector3.new(body.vx + body.pushX, body.vy + body.pushY, 0)
				table.clear(model.attributes)
				for key, value in seen.attributes do
					model.attributes[key] = value
				end
				model.attributes[MovementConfig.ROOT_HEIGHT_ATTRIBUTE] = 3
				model.attributes[CombatConfig.CHARACTER_ATTRIBUTE] = CHARACTER
				for joint, instance in model.joints do
					instance.Transform = seen.pose[joint] or CFrame.new()
				end
			end
			client.frame()
			local joints = {}
			for joint, instance in client.models[name].joints do
				joints[joint] = instance.C0 * instance.Transform
			end
			shown[name] = { joints = joints, prop = client.props[name] }
		end
		if scene.follow then
			local x, y, count = 0, 0, 0
			for _, actor in actors do
				x, y, count = x + actor.state.body.x, y + actor.state.body.y, count + 1
			end
			local rate = if index == 1 then 1 else 0.3
			camera.x += (x / count - camera.x) * rate
			camera.y += (math.max(y / count, scene.floor or 0) + (scene.lift or 0) - camera.y) * rate
		end
		local shift = CFrame.new(-camera.x, -camera.y, 0)
		local parts: { any } = {}
		local bubbles = {}
		local feet = {}
		for order, name in names do
			local actor = actors[name]
			local placed = Body.place(shown[name].joints, shift * places[name])
			local flat = {}
			for _, frame in placed do
				for _, value in { frame:GetComponents() } do
					table.insert(flat, round(value))
				end
			end
			if order == 1 then
				parts = flat
			else
				table.insert(parts, { "Body", SHIRTS[name], flat })
			end
			feet[name] = placed
			local prop = shown[name].prop
			if prop and prop[1] ~= "GravityCoil" then
				local Props = lib:require("src/shared/Combat/Props")
				for _, piece in Props.layout(Props.get(prop[1]), prop[2], prop[3]) do
					if piece.visible then
						table.insert(
							parts,
							extra(piece.part.shape, piece.size, piece.part.color, placed[9] * piece.offset)
						)
					end
				end
			end
			-- Gravity coil (Client.SpecialDisplay) : un ressort de 2,2 studs dans l'axe de la main droite
			local state = actor.state
			if state.moveId == "SpecialUp" or (state.helpless and state.helplessSlot == "SpecialUp") then
				for ring = 0, 7 do
					local at = placed[9] * CFrame.new(0, -0.15 - 2.2 * (ring + 0.5) / 8, 0)
					table.insert(
						parts,
						extra(
							"Cylinder",
							Vector3.new(0.13, 0.94, 0.94),
							{ 120, 80, 255 },
							at * CFrame.Angles(0, 0, math.pi / 2)
						)
					)
				end
			end
			if Fighter.isShielding(state) then
				local bubble = Fighter.bubble(state, TUNING)
				table.insert(bubbles, {
					x = round(bubble.x - camera.x),
					y = round(bubble.y - camera.y),
					r = round(bubble.radius),
				})
			end
		end
		for _, p in objects do
			local diameter = p.def.visual.size[2]
			table.insert(
				parts,
				extra("Ball", Vector3.one * diameter, p.def.visual.color, shift * CFrame.new(p.x, p.y, 0))
			)
		end
		-- Stage : ce qui tient dans le cadre
		local rect = STAGE.platforms[1].rect
		local half = SPAN / 2 - 0.05
		local left, right = math.max(rect.left - camera.x, -half), math.min(rect.right - camera.x, half)
		local bottom, top = math.max(rect.bottom - camera.y, CENTER - half), rect.top - camera.y
		if right > left and top > bottom then
			table.insert(
				parts,
				extra(
					"Block",
					Vector3.new(right - left, top - bottom, 4),
					{ 150, 140, 127 },
					CFrame.new((left + right) / 2, (bottom + top) / 2, 0)
				)
			)
		end
		-- Prise : écart entre chaque main du teneur et le corps de la cible (0 : elle la touche)
		if #names == 2 and (actors.B.state.held or actors.A.state.held) then
			local holder, target = "A", "B"
			if actors.A.state.held then
				holder, target = "B", "A"
			end
			local gaps = {}
			for _, hand in { 6, 9 } do
				local tip = (feet[holder][hand] * CFrame.new(0, -0.1, 0)).Position
				local best = math.huge
				for piece = 1, 15 do
					local size = Body.JOINTS[piece][6]
					local inside = feet[target][piece]:PointToObjectSpace(tip)
					local dx = math.max(math.abs(inside.X) - size[1] / 2, 0)
					local dy = math.max(math.abs(inside.Y) - size[2] / 2, 0)
					local dz = math.max(math.abs(inside.Z) - size[3] / 2, 0)
					best = math.min(best, math.sqrt(dx * dx + dy * dy + dz * dz))
				end
				table.insert(gaps, round(best))
			end
			table.insert(hands, { index, gaps[1], gaps[2] })
		end
		local lowest = math.huge
		for name, placed in feet do
			local body = actors[name].state.body
			if body.x > rect.left then
				lowest = math.min(lowest, Body.lowest(placed) + camera.y)
			end
		end
		table.insert(frames, {
			tick = index,
			parts = parts,
			bubbles = bubbles,
			label = actors.A.state.name .. (if actors.B then " / " .. actors.B.state.name else ""),
			lowest = round(lowest),
			x = round(actors.A.state.body.x),
			y = round(actors.A.state.body.y),
			other = if actors.B then { round(actors.B.state.body.x), round(actors.B.state.body.y) } else nil,
		})
	end
	return { name = scene.name, title = scene.title, keys = scene.keys, frames = frames, hands = hands }
end

local exported = { scenes = {}, span = SPAN }
for _, scene in scenes(Characters.Novice, Fighter) do
	if not only or only == "" or string.find("," .. only .. ",", "," .. scene.name .. ",", 1, true) then
		local result = export(scene)
		table.insert(exported.scenes, result)
		local worst, gap = 0, 0
		for _, frame in result.frames do
			worst = math.min(worst, frame.lowest)
		end
		for _, entry in result.hands do
			gap = math.max(gap, entry[2], entry[3])
		end
		print(
			string.format(
				"%-22s %3d images, sous le sol %.2f%s",
				scene.name,
				#result.frames,
				worst,
				if #result.hands > 0 then string.format(", main la plus loin de la cible %.2f", gap) else ""
			)
		)
	end
end
fs.writeFile(out, serde.encode("json", exported))
