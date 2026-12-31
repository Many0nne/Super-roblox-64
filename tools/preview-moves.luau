-- Exporte les coups d'un personnage en positions de pièces, tick par tick, pour les voir sans Studio : la pose provisoire
-- d'avant et l'animation (Shared.Combat.MoveAnimation) sur la même animation de fond, avec les zones qui touchent.
-- tools/blender/preview_novice.py en rend les images, tools/preview-moves-montage.py monte vidéos et planches. Usage :
--   lune run tools/preview-moves.luau <sortie.json> [kit d'avant.luau, ou ""] [coups séparés par des virgules]
-- Le kit d'avant sert de comparaison : `git show <commit>:src/shared/Characters/Novice/Moves.luau`. Imprime aussi, par
-- coup, ce que le corps couvre des zones pendant la fenêtre active (docs/combat.md, « Animations des coups »).
-- La sortie porte `moves` (chaque coup seul, sans charge et à pleine charge) et `reel` (un enchaînement joué par la vraie
-- simulation, avec les pistes de déplacement). Un coup utilisable partout (spécial) sort au sol et en l'air, tourné à droite
-- et à gauche, avec son accessoire (Shared.Combat.Props) et l'objet qu'il lance.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Builder = require("./animations/Builder")
local Loader = require("../tests/lib/Loader")
local sources = require("./animations/Novice")

local CFrame, Vector3 = roblox.CFrame, roblox.Vector3

local out = process.args[1] or error("sortie manquante")
local beforePath = if process.args[2] ~= "" then process.args[2] else nil
local only = process.args[3]

local loader = Loader.new()
local AnimationPlayback = loader:require("src/shared/AnimationPlayback")
local Body = loader:require("tests/lib/Body")
local BodyPose = loader:require("src/shared/Combat/BodyPose")
local Characters = loader:require("src/shared/Characters")
local CombatConfig = loader:require("src/shared/CombatConfig")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
local MoveAnimation = loader:require("src/shared/Combat/MoveAnimation")
local MovementConfig = loader:require("src/shared/MovementConfig")
local Moves = loader:require("src/shared/Combat/Moves")
local Props = loader:require("src/shared/Combat/Props")
local SET = loader:require("src/shared/Animations/Novice")
local SpecialConfig = loader:require("src/shared/SpecialConfig")
local StageGeometry = loader:require("src/shared/StageGeometry")

local NOVICE = Characters.Novice
local DT = MovementConfig.TICK_DURATION
-- Fondu des poses provisoires (Client.PoseController), en ticks
local LEGACY_BLEND = 0.06 / DT

-- Kit d'avant : le même module, lu depuis une version passée
local oldMoves = NOVICE.moves
if beforePath then
	local env = { game = loader.game, require = function(target)
		return loader:require(target)
	end }
	oldMoves = luau.load(fs.readFile(beforePath), { debugName = beforePath, environment = env })()
end

local TOWARDS_X = Body.ROOT
local TOWARDS_LEFT = CFrame.new(0, 3, 0) * CFrame.Angles(0, math.pi / 2, 0)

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

-- Cette méthode permet d'arrondir une valeur lorsqu'on l'écrit : le fichier reste petit.
local function round(value: number): number
	return math.round(value * 1e4) / 1e4
end

-- Cette méthode permet de mettre des pièces à plat (12 nombres chacune, ordre de Body.JOINTS) lorsqu'on les écrit.
local function flat(frames: { any }): { number }
	local result = {}
	for _, frame in frames do
		for _, value in { frame:GetComponents() } do
			table.insert(result, round(value))
		end
	end
	return result
end

-- Cette méthode permet de décrire une pièce hors du corps (forme, taille, couleur, place) lorsqu'on l'écrit après lui.
local function extra(shape: string, size: any, color: { number }, frame: any): { any }
	local values = { round(size.X), round(size.Y), round(size.Z) }
	for _, value in { frame:GetComponents() } do
		table.insert(values, round(value))
	end
	return { shape, color, values }
end

-- Cette méthode permet d'ajouter l'accessoire d'un coup aux pièces écrites lorsqu'il en tient un à ce tick.
local function addProp(list: { any }, frames: { any }, move: any, tick: number)
	local prop = Props.get(move.prop)
	if not prop then
		return
	end
	local limb
	for index, joint in Body.JOINTS :: { any } do
		limb = if joint[2] == prop.limb then frames[index] else limb
	end
	for _, placed in Props.layout(prop, tick, Moves.duration(move)) do
		if placed.visible then
			table.insert(list, extra(placed.part.shape, placed.size, placed.part.color, limb * placed.offset))
		end
	end
end

-- Cette méthode permet de donner l'avancée d'un changement d'aspect de la fusée (Client.SpecialDisplay) lorsqu'on la dessine.
local function progress(age: number, span: { number }): number
	local t = math.clamp((age - span[1]) / (span[2] - span[1]), 0, 1)
	return t * t * (3 - 2 * t)
end

-- Cette méthode permet d'ajouter la fusée lancée par un coup lorsqu'elle est en vol, comme Client.SpecialDisplay ; le kit
-- d'avant la dessinait dans le plan de combat, ailerons ouverts.
local function addRocket(list: { any }, move: any, tick: number, facing: number)
	local def = move.projectile
	local age = tick - (def and def.spawnTick or math.huge) + 1
	if not def or def.visual.kind ~= "Rocket" or age < 1 then
		return
	end
	local length, diameter = def.visual.size[1], def.visual.size[2]
	local side = def.visual.side or 0
	local at = CFrame.new(facing * (def.x + def.vx * DT * age), def.y, 0)
		* CFrame.Angles(0, if facing < 0 then math.pi else 0, 0)
		* CFrame.new(0, 0, side * (1 - progress(age, SpecialConfig.ROCKET_SIDE_TICKS)))
	local spread = if def.visual.side then 0.9 + 1.1 * progress(age, SpecialConfig.ROCKET_FIN_TICKS) else 2
	local blue = { 13, 105, 172 }
	table.insert(list, extra("Cylinder", Vector3.new(length, diameter, diameter), def.visual.color, at))
	table.insert(list, extra("Ball", Vector3.one * diameter, blue, at * CFrame.new(length / 2, 0, 0)))
	for _, angle in { 0, math.pi / 2 } do
		local fin = at * CFrame.new(-length * 0.38, 0, 0) * CFrame.Angles(angle, 0, 0)
		table.insert(list, extra("Block", Vector3.new(length * 0.3, diameter * spread, 0.08), blue, fin))
	end
	local flame = Vector3.new(length * 0.45, diameter * 0.7, diameter * 0.7)
	table.insert(list, extra("Cylinder", flame, { 255, 150, 40 }, at * CFrame.new(-length * 0.7, 0, 0)))
end

-- Cette méthode permet de donner le poids d'une pose provisoire à un tick (charge non comprise) lorsqu'on rejoue l'ancien
-- rendu (Client.PoseController, moveWeight).
local function legacyWeight(move: any, tick: number): number
	if tick <= move.startup then
		return tick / move.startup
	elseif tick <= move.startup + move.active then
		return 1
	end
	return math.max(1 - (tick - move.startup - move.active) / math.max(move.recovery, 1), 0)
end

-- Cette méthode permet de poser une pose provisoire sur un fond lorsqu'on rejoue l'ancien rendu.
local function overlay(background: { [string]: any }, pose: any, weight: number): { [string]: any }
	local joints = table.clone(background)
	for joint, v in pose do
		local target = CFrame.new(v[4] or 0, v[5] or 0, v[6] or 0)
			* CFrame.Angles(math.rad(v[1]), math.rad(v[2]), math.rad(v[3]))
		joints[joint] = (background[joint] or CFrame.new()):Lerp(target, weight)
	end
	return joints
end

-- Rendu d'un combattant au fil des images : ancien (poids des poses) et nouveau (fondu)
local function newRender()
	return { weight = 0, pose = nil :: any, fade = MoveAnimation.newFade() }
end

-- Cette méthode permet de rejouer Client.PoseController pour une image (un tick) lorsqu'on l'exporte. `kit` : celui dont on
-- montre le rendu ; `ticks` : ticks du coup, charge comprise ; `source` : identifie le coup en cours.
local function render(
	state: any,
	background: { [string]: any },
	move: any,
	source: any,
	tick: number,
	charge: number,
	charging: boolean,
	statePose: any,
	airborne: boolean?
): { [string]: any }
	local animation = move and move.animation and MoveAnimation.pick(move.animation, { air = airborne == true })
	local target, weight = nil, 0
	if animation then
		state.weight, state.pose = 0, nil
	else
		if move and charging then
			target, weight = move.chargePose or move.pose, 1
		elseif move then
			target, weight = move.pose, legacyWeight(move, tick - charge)
		elseif statePose then
			target, weight = statePose, 1
		end
		if target then
			state.pose = target
		end
		local delta = 1 / LEGACY_BLEND
		state.weight = if state.weight < weight
			then math.min(state.weight + delta, weight)
			else math.max(state.weight - delta, weight)
	end
	local result = background
	if animation then
		local pose = BodyPose.solve(MoveAnimation.sample(animation, tick, charge, charging), animation.legs)
		if animation.contact then
			-- Corps couché ou en appui sur les mains : posé sur le sol, comme en jeu
			pose = MoveAnimation.onGround(pose, 0, animation.contact)
		end
		local share = MoveAnimation.weight(animation, tick, Moves.duration(move, charge))
		result = {}
		for joint, transform in pose do
			result[joint] = (background[joint] or CFrame.new()):Lerp(transform, if charging then 1 else share)
		end
	elseif state.pose and state.weight > 0 then
		result = overlay(background, state.pose, state.weight)
	end
	local length = if animation
		then animation.enter or MoveAnimation.ENTER_TICKS
		else MoveAnimation.INTERRUPT_TICKS
	return MoveAnimation.fade(state.fade, if animation then source else nil, result, length, 1)
end

local LEAD, TAIL = 12, 14
local exported = { moves = {}, reel = {} }
local wanted = {}
for slot in string.gmatch(only or "", "%w+") do
	wanted[slot] = true
end

-- Cette méthode permet de choisir les ticks montrés sur la planche d'un coup : fond, armé, dernière image avant la frappe,
-- frappe, fin de fenêtre, fin de tenue, retour, garde ; et le début, le milieu et la fin d'une charge.
local function keyTicks(move: any, charge: number): { [number]: boolean }
	local own = { 0, math.max(math.floor(move.startup * 0.6), 1), move.startup, move.startup + 1 }
	local ended = move.startup + move.active
	local rest = { ended, ended + math.ceil(move.recovery * 0.2), ended + math.ceil(move.recovery * 0.5) }
	table.move(rest, 1, #rest, #own + 1, own)
	table.insert(own, ended + math.ceil(move.recovery * 0.75))
	table.insert(own, ended + move.recovery + 8)
	if move.active >= 8 then
		table.insert(own, move.startup + move.active // 2 + 1)
	end
	local ticks = {}
	for _, tick in own do
		ticks[if tick > 0 then tick + charge else 0] = true
	end
	if charge > 0 then
		ticks[1], ticks[charge // 2], ticks[charge] = true, true, true
	end
	return ticks
end

-- Cette méthode permet d'exporter un coup seul lorsqu'on le juge : un peu de fond, le coup, puis le fond.
-- `airborne`, `facing` : coup utilisable partout, montré en l'air ou tourné à gauche (-1).
local function exportMove(slot: string, charge: number, airborne: boolean?, facing: number?)
	local move, old = NOVICE.moves[slot], oldMoves[slot]
	local duration = Moves.duration(move, charge)
	local clip = if move.air or airborne then "Fall" else "Idle"
	local root = if facing == -1 then TOWARDS_LEFT else TOWARDS_X
	local before, after = newRender(), newRender()
	local frames = {}
	local keys = keyTicks(move, charge)
	local worst = { before = { 0, -math.huge }, after = { 0, -math.huge } }
	local advance = 0
	local statePose = if slot == "LedgeAttack" then NOVICE.poses.LedgeClimb else nil
	for index = -LEAD, duration + TAIL do
		local background = track(clip, (index + LEAD) * DT)
		local playing = index >= 1 and index < duration
		local charging = playing and index <= charge
		local done = if charging then index else charge
		local pose = if index < 1 then statePose else nil
		local a = render(before, background, if playing then old else nil, slot, index, done, charging, pose, airborne)
		local b = render(after, background, if playing then move else nil, slot, index, done, charging, pose, airborne)
		local framesA, framesB = Body.place(a, root), Body.place(b, root)
		local zones = {}
		-- Avance du corps depuis l'appui (studs) : les pièces et les zones restent données depuis ses pieds
		local segment = if playing and not charging then Moves.motionAt(move, index - done) else nil
		advance += if segment then (segment.vx or 0) * DT else 0
		if playing and not charging then
			for _, number in Moves.activeHitboxes(move, index, charge) do
				local hitbox = move.hitboxes[number]
				local centerX, centerY = Hitboxes.center(hitbox, index - charge)
				table.insert(zones, {
					x = centerX,
					y = centerY,
					w = hitbox.radius or hitbox.halfWidth,
					h = hitbox.radius or hitbox.halfHeight,
					circle = hitbox.shape == "circle",
				})
				-- Seule la première zone compte : les suivantes, plus proches, sont traversées par le même membre
				if #zones == 1 then
					for key, set in { before = framesA, after = framesB } do
						local gap, missing = Body.cover(set, Hitboxes.place(hitbox, 0, 0, 1, 0, index - charge), slot)
						worst[key][1] = math.max(worst[key][1], gap)
						worst[key][2] = math.max(worst[key][2], missing)
					end
				end
			end
		end
		local partsA: { any }, partsB: { any } = flat(framesA), flat(framesB)
		if playing then
			addProp(partsA, framesA, old, index - done)
			addProp(partsB, framesB, move, index - done)
		end
		addRocket(partsA, old, index, facing or 1)
		addRocket(partsB, move, index, facing or 1)
		table.insert(frames, {
			tick = index,
			key = keys[index] == true,
			phase = if playing then Moves.phase(move, index, charge) or "" else "",
			zones = zones,
			before = partsA,
			after = partsB,
			advance = round(advance),
		})
	end
	table.insert(exported.moves, {
		slot = slot,
		label = move.label,
		charge = charge,
		air = move.air or airborne == true,
		facing = facing or 1,
		startup = move.startup,
		active = move.active,
		recovery = move.recovery,
		lead = LEAD,
		frames = frames,
		cover = worst,
	})
	if charge == 0 and #move.hitboxes > 0 then
		print(
			string.format(
				"%-14s %-20s centre de la zone %.2f -> %.2f   manque au bord %.2f -> %.2f",
				slot,
				move.label,
				worst.before[1],
				worst.after[1],
				worst.before[2],
				worst.after[2]
			)
		)
	end
end

for _, slot in Moves.ORDER do
	local move = NOVICE.moves[slot]
	if move and move.animation and (not only or wanted[slot]) then
		if move.anywhere then
			for _, airborne in { false, true } do
				for _, facing in { 1, -1 } do
					exportMove(slot, 0, airborne, facing)
				end
			end
			continue
		end
		exportMove(slot, 0)
		if move.chargeable then
			exportMove(slot, CombatConfig.SMASH_CHARGE_MAX_TICKS)
		end
	end
end

-- Enchaînement : coups et déplacements joués par la vraie simulation sur un sol plat. `press` : attaque pressée au premier
-- tick de l'étape ; `hold` : attaque tenue (charge)
local STAGE = {
	id = "Plat",
	platforms = {
		{ name = "Sol", rect = { left = -500, right = 500, bottom = -10, top = 0 }, passThrough = false },
	},
}
local SCRIPT = {
	{ "Repos", 30 },
	{ "Direct", 14, press = true },
	{ "Direct", 22, press = true },
	{ "Coup d'élan", 6, x = 1, walk = true },
	{ "Coup d'élan", 46, x = 1, walk = true, press = true },
	{ "Montant", 34, up = true, press = true },
	{ "Balayage", 32, down = true, press = true },
	{ "Course puis Ruée", 30, x = 1 },
	{ "Course puis Ruée", 1, x = 1, press = true },
	{ "Course puis Ruée", 45, x = 1 },
	{ "Course puis arrêt", 30 },
	{ "Frappe lourde", 62, tapX = -1, x = -1, press = true },
	{ "Frappe lourde chargée", 45, tapX = 1, x = 1, press = true, hold = true },
	{ "Frappe lourde chargée", 60 },
	{ "Coup de bélier", 55, tapUp = true, up = true, press = true },
	{ "Grand balayage", 56, tapDown = true, down = true, press = true },
	{ "Saut puis Toupie", 14, x = 1, jump = true },
	{ "Saut puis Toupie", 46, x = 1, press = true, neutral = true },
	{ "Saut puis Fauchée", 16, x = 1, jump = true },
	{ "Saut puis Fauchée", 50, x = 1, press = true },
	{ "Saut puis Ruade", 16, jump = true },
	{ "Saut puis Ruade", 50, x = -1, press = true },
	{ "Saut puis Percée", 14, jump = true },
	{ "Saut puis Percée", 48, up = true, press = true },
	{ "Saut puis Talon plongeant", 18, jump = true },
	{ "Saut puis Talon plongeant", 60, down = true, press = true },
	{ "Fauchée coupée par le sol", 12, x = 1 },
	{ "Fauchée coupée par le sol", 5, x = 1, jump = true },
	{ "Fauchée coupée par le sol", 24, x = 1 },
	{ "Fauchée coupée par le sol", 40, x = 1, press = true },
	{ "Repos", 40 },
}

-- Cette méthode permet de mélanger les pistes de déplacement en cours lorsqu'un fondu croisé est en route.
local function mix(tracks: { any }): { [string]: any }
	local result: { [string]: any } = {}
	local total = 0
	for _, playing in tracks do
		if playing.weight > 0 then
			total += playing.weight
			for joint, transform in track(playing.clip, playing.time) do
				local current = result[joint]
				result[joint] = if current then current:Lerp(transform, playing.weight / total) else transform
			end
		end
	end
	return result
end

-- Cette méthode permet d'exporter l'enchaînement joué par la simulation lorsqu'on juge les raccords : pistes de déplacement,
-- coups et sol compris.
local function exportReel()
	local state = Fighter.newState(0, 0, 1, NOVICE, STAGE)
	local tracks: { any } = {}
	local playing: string?, from: string?, backward = nil, nil, false
	local ticks, turn = 0, 0
	local before, after = newRender(), newRender()
	local aerial = false
	for _, item in SCRIPT :: { any } do
		for index = 1, item[2] do
			local first = index == 1
			local name, movement = state.name, state.body.name
			local press = item.press == true and first
			state = Fighter.step(state, {
				moveX = if item.neutral and first then 0 else item.x or 0,
				run = not item.walk,
				jump = item.jump or false,
				down = item.down or false,
				up = item.up or false,
				attack = press or item.hold or false,
				attackPressed = press,
				tapX = if first then item.tapX else nil,
				tapUp = if first then item.tapUp else nil,
				tapDown = if first then item.tapDown else nil,
			}, NOVICE, STAGE)
			local body = state.body
			local entered = state.name ~= name or playing == nil
			if entered then
				from, ticks = name, 0
			end
			-- Comme Client.AnimationController : le sens se lit au début du déplacement, qu'un coup le recouvre ou non
			if body.name ~= movement or body.ticksInState == 0 then
				backward = AnimationPlayback.isBackward(body.vx, body.facing)
			end
			local current = nil
			for _, each in tracks do
				if each.clip == playing and each.target == 1 then
					current = each
				end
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
			local background = mix(tracks)
			local slot = state.moveId
			local move = if slot then NOVICE.moves[slot] else nil
			local old = if slot then oldMoves[slot] else nil
			local statePose = NOVICE.poses[state.name]
			if move then
				aerial = move.air
			end
			local a = render(before, background, old, state.moveSeq, state.moveTick, state.charge, state.charging, statePose)
			local b = render(after, background, move, state.moveSeq, state.moveTick, state.charge, state.charging, statePose)
			-- Comme en jeu : pendant le coup et le fondu qui le suit, pas au-delà
			if aerial and (move or after.fade.from) then
				b = MoveAnimation.aboveGround(b, StageGeometry.heightAbove(STAGE, body.x, body.y, 0.5))
			end
			local maxDelta = DT / MovementConfig.TURN_TIME
			local goal = if body.facing > 0 then 0 else 1
			turn = if turn < goal then math.min(turn + maxDelta, goal) else math.max(turn - maxDelta, goal)
			local root = CFrame.new(0, 3, 0) * CFrame.Angles(0, -math.pi / 2 - turn * math.pi, 0)
			local zones = {}
			if move and not state.charging then
				for _, number in Moves.activeHitboxes(move, state.moveTick, state.charge) do
					local hitbox = move.hitboxes[number]
					local centerX, centerY = Hitboxes.center(hitbox, state.moveTick - state.charge)
					table.insert(zones, {
						x = centerX * body.facing,
						y = centerY,
						w = hitbox.radius or hitbox.halfWidth,
						h = hitbox.radius or hitbox.halfHeight,
						circle = hitbox.shape == "circle",
					})
				end
			end
			table.insert(exported.reel, {
				label = item[1],
				state = state.name,
				move = slot or "",
				tick = state.moveTick,
				x = round(body.x),
				y = round(body.y),
				zones = zones,
				before = flat(Body.place(a, root)),
				after = flat(Body.place(b, root)),
			})
		end
	end
end

if not only then
	exportReel()
end
fs.writeFile(out, serde.encode("json", exported))
print(string.format("%s : %d coups, %d images d'enchaînement", out, #exported.moves, #exported.reel))
