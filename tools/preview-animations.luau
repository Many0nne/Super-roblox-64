-- Exporte les pistes d'un jeu original en positions de pièces, image par image, pour les voir sans Studio ni
-- publication : tools/blender/preview_novice.py en fait des vidéos et des planches. Usage, depuis la racine du dépôt :
--   lune run tools/preview-animations.luau <sortie.json> [sources des pistes] [jeu d'animations]
-- Par défaut : tools/animations/Novice et src/shared/Animations/Novice. Donner d'autres fichiers sert à comparer avec
-- une version passée (`git show`). La sortie contient quatre choses :
--   clips    chaque piste seule, à 60 images par seconde ;
--   reel     un enchaînement joué par la vraie simulation (Shared.Movement), le vrai choix de piste
--            (Shared.AnimationPlayback) et les fondus croisés de l'Animator, avec la trajectoire du jeu ;
--   poses    les poses provisoires de combat posées sur leur piste de fond (Client.PoseController) ;
--   cycles   vitesse au sol et vitesse de lecture de la marche et de la course, tirées du personnage et du jeu.
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Loader = require("../tests/lib/Loader")

local CFrame = roblox.CFrame

local out = process.args[1] or error("sortie manquante")
local source = process.args[2] or "tools/animations/Novice"
local setPath = process.args[3] or "src/shared/Animations/Novice"

local sources = require("../" .. source)
local Builder = require("../" .. string.gsub(source, "[^/]+$", "Builder"))

-- Le jeu d'animations et les sources ne passent pas par le même `require` : les sources sont un module Lune, le jeu un
-- module Roblox chargé comme dans les tests
local loader = Loader.new()
local AnimationPlayback = loader:require("src/shared/AnimationPlayback")
local AnimationConfig = loader:require("src/shared/AnimationConfig")
local Movement = loader:require("src/shared/Movement")
local MovementConfig = loader:require("src/shared/MovementConfig")
local Characters = loader:require("src/shared/Characters")
local SET = loader:require(setPath)
local STATS = Characters.Novice.movement
local DT = MovementConfig.TICK_DURATION

-- Articulations du R15 en blocs (attaches relevées sur le rig commun) : pièce portée, pièce parente, attache dans le
-- parent, attache dans la pièce. Parents avant enfants.
local JOINTS = {
	{ "Root", "LowerTorso", "HumanoidRootPart", { 0, -1, 0 }, { 0, -0.2, 0 } },
	{ "Waist", "UpperTorso", "LowerTorso", { 0, 0.2, 0 }, { 0, -0.8, 0 } },
	{ "Neck", "Head", "UpperTorso", { 0, 0.8, 0 }, { 0, -0.6, 0 } },
	{ "LeftShoulder", "LeftUpperArm", "UpperTorso", { -1, 0.563, 0 }, { 0.5, 0.394, 0 } },
	{ "LeftElbow", "LeftLowerArm", "LeftUpperArm", { 0, -0.334, 0 }, { 0, 0.259, 0 } },
	{ "LeftWrist", "LeftHand", "LeftLowerArm", { 0, -0.501, 0 }, { 0, 0.125, 0 } },
	{ "RightShoulder", "RightUpperArm", "UpperTorso", { 1, 0.563, 0 }, { -0.5, 0.394, 0 } },
	{ "RightElbow", "RightLowerArm", "RightUpperArm", { 0, -0.334, 0 }, { 0, 0.259, 0 } },
	{ "RightWrist", "RightHand", "RightLowerArm", { 0, -0.501, 0 }, { 0, 0.125, 0 } },
	{ "LeftHip", "LeftUpperLeg", "LowerTorso", { -0.5, -0.2, 0 }, { 0, 0.421, 0 } },
	{ "LeftKnee", "LeftLowerLeg", "LeftUpperLeg", { 0, -0.401, 0 }, { 0, 0.379, 0 } },
	{ "LeftAnkle", "LeftFoot", "LeftLowerLeg", { 0, -0.547, 0 }, { 0, 0.102, 0 } },
	{ "RightHip", "RightUpperLeg", "LowerTorso", { 0.5, -0.2, 0 }, { 0, 0.421, 0 } },
	{ "RightKnee", "RightLowerLeg", "RightUpperLeg", { 0, -0.401, 0 }, { 0, 0.379, 0 } },
	{ "RightAnkle", "RightFoot", "RightLowerLeg", { 0, -0.547, 0 }, { 0, 0.102, 0 } },
}

local clips = {}
for _, clip in sources.clips do
	clips[clip.name] = clip
end

-- Cette méthode permet de donner les transformations d'articulations d'une piste lorsqu'elle est lue à un instant ;
-- une piste non bouclée reste sur sa dernière pose.
local function sample(name: string, time: number): { [string]: any }
	local clip = clips[name]
	local t = if clip.loop then time % clip.length else math.min(time, clip.length)
	return (Builder.solve(clip.at(t), clip.legs))
end

-- Cette méthode permet d'arrondir une position ou une rotation lorsqu'on l'écrit : le fichier reste petit.
local function round(value: number): number
	return math.round(value * 1e4) / 1e4
end

-- Cette méthode permet de convertir des transformations d'articulations en positions de pièces lorsqu'une image est
-- exportée : 12 nombres par pièce, dans l'ordre de JOINTS, repère du monde.
local function parts(joints: { [string]: any }, root: any): { number }
	local placed = { HumanoidRootPart = root }
	local result = {}
	for _, joint in JOINTS do
		local name, part, parent, at, inside = table.unpack(joint :: { any })
		local frame = placed[parent]
			* CFrame.new(at[1], at[2], at[3])
			* (joints[name] or CFrame.new())
			* CFrame.new(-inside[1], -inside[2], -inside[3])
		placed[part] = frame
		for _, value in { frame:GetComponents() } do
			table.insert(result, round(value))
		end
	end
	return result
end

-- Le personnage regarde vers +X, la caméra est du côté +Z : son côté droit est vers elle
local TOWARDS_X = CFrame.new(0, 3, 0) * CFrame.Angles(0, -math.pi / 2, 0)

local exported = { clips = {}, reel = {}, poses = {} }
for name, clip in clips do
	local frames = {}
	for index = 0, math.round(clip.length * 60) - (if clip.loop then 1 else 0) do
		table.insert(frames, parts(sample(name, index / 60), TOWARDS_X))
	end
	exported.clips[name] = { loop = clip.loop, length = clip.length, frames = frames }
end

-- Enchaînement : sol plat, entrées en direction tenue (1 : vers +X), course, saut et bas, sur un nombre de ticks
local STAGE = {
	id = "Plat",
	platforms = {
		{ name = "Sol", rect = { left = -500, right = 500, bottom = -10, top = 0 }, passThrough = false },
	},
}
local SCRIPT = {
	{ "Repos", 50 },
	{ "Départ et course", 48, x = 1 },
	{ "Demi-tour", 40, x = -1 },
	{ "Demi-tour", 40, x = 1 },
	{ "Freinage", 60 },
	{ "Marche", 60, x = 1, walk = true },
	{ "Repos", 25 },
	{ "Saut avant", 40, x = 1, jump = true },
	{ "Saut avant", 60 },
	{ "Saut arrière", 40, x = -1, jump = true },
	{ "Saut arrière", 60 },
	{ "Saut court arrière", 4, x = -1, jump = true },
	{ "Saut court arrière", 70 },
	{ "Saut écourté arrière", 11, x = -1, jump = true },
	{ "Saut écourté arrière", 63 },
	{ "Double saut avant", 30, x = 1, jump = true },
	{ "Double saut avant", 1, x = 1 },
	{ "Double saut avant", 50, x = 1, jump = true },
	{ "Double saut avant", 65 },
	{ "Double saut arrière", 30, x = -1, jump = true },
	{ "Double saut arrière", 1, x = -1 },
	{ "Double saut arrière", 50, x = -1, jump = true },
	{ "Double saut arrière", 65 },
	{ "Chute rapide", 42, jump = true },
	{ "Chute rapide", 40, down = true },
	{ "Repos", 40 },
}

-- Cette méthode permet de mélanger les pistes en cours lorsqu'un fondu croisé est en route : moyenne des rotations
-- pondérée par leur poids, comme l'Animator pour des pistes de même priorité.
local function mix(tracks: { any }): { [string]: any }
	local result: { [string]: any } = {}
	local total = 0
	for _, track in tracks do
		if track.weight > 0 then
			total += track.weight
			for joint, transform in sample(track.clip, track.time) do
				local current = result[joint]
				result[joint] = if current then current:Lerp(transform, track.weight / total) else transform
			end
		end
	end
	return result
end

do
	local state = Movement.newState(0, 0, 1, STATS, STAGE)
	local tracks: { any } = {}
	local playing: string?, from: string?, backward = nil, nil, false
	local ticks, turn = 0, 0
	local entries = {}
	for _, item in SCRIPT :: { any } do
		for _ = 1, item[2] do
			local previousName = state.name
			state = Movement.step(state, {
				moveX = item.x or 0,
				run = not item.walk,
				jump = item.jump or false,
				down = item.down or false,
			}, STATS, STAGE)
			local entered = state.name ~= previousName or playing == nil
			if entered then
				from, ticks = previousName, 0
				backward = AnimationPlayback.isBackward(state.vx, state.facing)
			end
			local current = nil
			for _, track in tracks do
				if track.clip == playing and track.target == 1 then
					current = track
				end
			end
			local step = AnimationPlayback.next(
				SET,
				playing,
				state.name,
				math.abs(state.vx),
				entered,
				from,
				ticks * DT,
				backward,
				0,
				current and current.time
			)
			ticks += 1
			if step.switch then
				local phase = 0
				for _, track in tracks do
					if track.clip == playing and step.syncPhase then
						phase = track.time / clips[track.clip].length % 1
					end
					track.target, track.fade = 0, step.fade
				end
				table.insert(tracks, {
					clip = step.clip,
					time = phase * clips[step.clip].length,
					weight = if step.fade <= 0 then 1 else 0,
					target = 1,
					fade = step.fade,
				})
				playing = step.clip
			end
			for index = #tracks, 1, -1 do
				local track = tracks[index]
				local delta = if track.fade > 0 then DT / track.fade else 1
				track.weight = if track.weight < track.target
					then math.min(track.weight + delta, 1)
					else math.max(track.weight - delta, track.target)
				if track.clip == playing and track.target == 1 then
					track.time = if step.restart then 0 else track.time + DT * step.rate
				elseif track.weight <= 0 then
					table.remove(tracks, index)
				end
			end

			local maxDelta = DT / MovementConfig.TURN_TIME
			local target = if state.facing > 0 then 0 else 1
			turn = if turn < target then math.min(turn + maxDelta, target) else math.max(turn - maxDelta, target)
			-- Posé à l'origine : la trajectoire (x, y) est exportée à part, le montage déplace l'image
			-- Le pivot passe face à la caméra (+Z), comme MovementController. Pas de CFrame.lookAt : celui de Lune rend une
			-- orientation en miroir hors des axes
			local root = CFrame.new(0, 3, 0) * CFrame.Angles(0, -math.pi / 2 - turn * math.pi, 0)
			table.insert(entries, {
				label = item[1],
				state = state.name,
				clip = playing,
				x = round(state.x),
				y = round(state.y),
				parts = parts(mix(tracks), root),
			})
		end
	end
	exported.reel = entries
end

-- Poses provisoires de combat sur leur piste de fond, à un instant représentatif
local BACKGROUND_TIME = { Idle = 0, Fall = 0, Jump = 0.2 }

-- Cette méthode permet de poser une pose provisoire sur sa piste de fond lorsqu'on vérifie qu'elle reste lisible : les
-- articulations qu'elle ne nomme pas gardent la piste.
local function overlay(label: string, clipName: string, pose: any)
	local joints = table.clone(sample(clipName, BACKGROUND_TIME[clipName] or 0))
	for joint, v in pose do
		joints[joint] = CFrame.new(v[4] or 0, v[5] or 0, v[6] or 0)
			* CFrame.Angles(math.rad(v[1]), math.rad(v[2]), math.rad(v[3]))
	end
	table.insert(exported.poses, { label = label, background = clipName, parts = parts(joints, TOWARDS_X) })
end

for name, pose in Characters.Novice.poses do
	-- Une pose sans état (pendu à l'hameçon) n'a pas de piste de fond
	if SET.states[name] then
		overlay(name, SET.states[name].clip, pose)
	end
end
for name, move in Characters.Novice.moves do
	-- Un coup animé se voit avec tools/preview-moves.luau
	if move.pose then
		overlay(name, if move.air then "Fall" else "Idle", move.pose)
	end
end
table.sort(exported.poses, function(a, b)
	return a.background .. a.label < b.background .. b.label
end)

-- Cycles de déplacement : vitesse au sol du personnage (studs/s) et vitesse de lecture qu'elle donne, pour le montage
exported.cycles = {}
for name, speed in { Walk = STATS.walkSpeed, Run = STATS.runSpeed } do
	exported.cycles[name] = { speed = speed, rate = AnimationPlayback.rate(SET, SET.clips[name], SET.states[name], speed) }
end

fs.writeFile(out, serde.encode("json", exported))
print(string.format("%s : %d images d'enchaînement, %d poses", out, #exported.reel, #exported.poses))
