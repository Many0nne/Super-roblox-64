-- Sonde d'animation (Studio seulement) : mesure le glissement des pieds en marche et en course, sur le personnage
-- tel qu'il est animé, et l'écrit dans la console chaque seconde. Active tant que Workspace porte l'attribut
-- DebugConfig.ANIMATION_PROBE_ATTRIBUTE à vrai. Sert aussi à mesurer la vitesse au sol d'une nouvelle piste
-- (`groundSpeed` d'un jeu d'animations). Voir docs/animations.md.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AnimationConfig = require(Shared.AnimationConfig)
local CharacterRegistry = require(Shared.CharacterRegistry)
local DebugConfig = require(Shared.DebugConfig)
local Movement = require(Shared.Movement)
local MovementConfig = require(Shared.MovementConfig)

local AnimationProbe = {}

local TRACK_PRIORITY = Enum.AnimationPriority[AnimationConfig.TRACK_PRIORITY]

-- Durée (secondes) de chaque relevé
local WINDOW = 1
-- Un pied est en appui quand son point le plus bas est à moins de cette hauteur (studs) du sol
local STANCE_HEIGHT = 0.08
-- Milieu d'appui : pied à moins de cette distance (studs) de l'aplomb du corps, là où un glissement se voit le plus
local MID_STANCE_REACH = 0.5
local FEET = { "LeftFoot", "RightFoot" }
local MEASURED_STATES = {
	[Movement.States.Walk] = true,
	[Movement.States.Run] = true,
}

-- Relevé d'une fenêtre : recul du pied d'appui par rapport au corps (studs/s), cumulé sur les images où un pied est
-- en appui, et sur celles où il est en plus à l'aplomb du corps.
type Tally = {
	elapsed: number,
	speed: number,
	frames: number,
	stance: number,
	stanceFrames: number,
	mid: number,
	midFrames: number,
}

-- Cette méthode permet de repartir d'un relevé vide lorsqu'une fenêtre se termine ou que l'état change.
local function newTally(): Tally
	return { elapsed = 0, speed = 0, frames = 0, stance = 0, stanceFrames = 0, mid = 0, midFrames = 0 }
end

-- Point d'un pied par rapport au corps : avance (studs devant la racine), hauteur par rapport au centre de la racine
type Point = { forward: number, height: number }

-- Cette méthode permet de situer un pied par rapport au corps lorsqu'une image est mesurée. Pied d'un modèle 3D (`sole`
-- donné) : chaque point de sa semelle, qui se déroule du talon à la pointe. Bloc : un point, l'avance de son centre et la
-- hauteur de son coin le plus bas.
local function footPoints(root: BasePart, foot: BasePart, sole: { { number } }?): { Point }
	local relative = root.CFrame:ToObjectSpace(foot.CFrame)
	if sole then
		local ankle = foot:FindFirstChild(string.gsub(foot.Name, "Foot", "Ankle") .. "RigAttachment")
		local base = if ankle and ankle:IsA("Attachment") then relative * ankle.CFrame else relative
		local points = {}
		for index, point in sole do
			local position = (base * CFrame.new(0, point[2], -point[1])).Position
			points[index] = { forward = -position.Z, height = position.Y }
		end
		return points
	end
	local half = foot.Size / 2
	local lowest = math.huge
	for _, x in { -half.X, half.X } do
		for _, y in { -half.Y, half.Y } do
			for _, z in { -half.Z, half.Z } do
				lowest = math.min(lowest, (relative * Vector3.new(x, y, z)).Y)
			end
		end
	end
	return { { forward = -relative.Position.Z, height = lowest } }
end

-- Cette méthode permet de donner le recul du point d'appui entre deux images lorsqu'un pied touche le sol sur les deux :
-- celui de ses points qui reste le plus bas. Rend aussi l'avance du pied (son point du milieu) ; nil sans appui.
local function stanceRecoil(before: { Point }?, after: { Point }, ground: number): (number?, number)
	local reach = after[(#after + 1) // 2].forward
	if not before then
		return nil, reach
	end
	local best, bestHeight = nil, ground + STANCE_HEIGHT
	for index, point in after do
		local height = math.max(point.height, before[index].height)
		if height <= bestHeight then
			best, bestHeight = index, height
		end
	end
	return if best then before[best].forward - after[best].forward else nil, reach
end

-- Cette méthode permet de nommer la piste dominante d'un Animator et sa vitesse de lecture lorsqu'un relevé est
-- écrit dans la console.
local function dominantTrack(animator: Animator?): (string, number)
	local name, speed, weight = "aucune", 0, 0
	if animator then
		for _, track in animator:GetPlayingAnimationTracks() do
			-- Seulement les pistes du jeu : Roblox joue aussi une piste d'expression du visage, sans effet sur le corps
			if track.Priority == TRACK_PRIORITY and track.WeightCurrent > weight then
				name, speed, weight = track.Name, track.Speed, track.WeightCurrent
			end
		end
	end
	return name, speed
end

-- Cette méthode permet d'écrire un relevé dans la console lorsqu'une fenêtre se termine : vitesse au sol, recul du
-- pied d'appui, glissement (vitesse au sol moins recul), et vitesse au sol naturelle de la piste qui en découle.
local function report(state: string, tally: Tally, animator: Animator?)
	if tally.stanceFrames == 0 or tally.midFrames == 0 then
		return
	end
	local speed = tally.speed / tally.frames
	local stance = tally.stance / tally.stanceFrames
	local mid = tally.mid / tally.midFrames
	local name, rate = dominantTrack(animator)
	print(
		string.format(
			"[anim] %s : piste %s ×%.2f, sol %.1f studs/s ; appui : recul %.1f, glissement %+.1f ; "
				.. "milieu d'appui : recul %.1f, glissement %+.1f (%+.0f %%), vitesse naturelle %.2f",
			state,
			name,
			rate,
			speed,
			stance,
			speed - stance,
			mid,
			speed - mid,
			if speed > 0 then (speed - mid) / speed * 100 else 0,
			if rate > 0 then mid / rate else 0
		)
	)
end

-- Cette méthode permet de brancher la sonde lorsque le client démarre dans Studio : après chaque pas d'animation,
-- elle relève le recul des pieds en appui pendant la marche et la course.
function AnimationProbe.start()
	local player = Players.LocalPlayer
	local tally = newTally()
	local lastState: string? = nil
	-- Points de chaque pied à l'image précédente
	local lastPoints: { [string]: { Point } } = {}

	RunService.PostSimulation:Connect(function(dt: number)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local state = character and character:GetAttribute(MovementConfig.STATE_ATTRIBUTE)
		local rootHeight = character and character:GetAttribute(MovementConfig.ROOT_HEIGHT_ATTRIBUTE)
		if
			Workspace:GetAttribute(DebugConfig.ANIMATION_PROBE_ATTRIBUTE) ~= true
			or not character
			or not root
			or not root:IsA("BasePart")
			or typeof(state) ~= "string"
			or typeof(rootHeight) ~= "number"
			or not MEASURED_STATES[state]
			or dt <= 0
		then
			lastState = nil
			return
		end
		if state ~= lastState then
			lastState = state
			tally = newTally()
			table.clear(lastPoints)
		end

		tally.elapsed += dt
		tally.frames += 1
		tally.speed += math.abs(root.AssemblyLinearVelocity.X)
		local model = CharacterRegistry.of(character).model
		for _, name in FEET do
			local foot = character:FindFirstChild(name)
			if not foot or not foot:IsA("BasePart") then
				continue
			end
			local points = footPoints(root, foot, model and model.rig.sole)
			local moved, reach = stanceRecoil(lastPoints[name], points, -rootHeight)
			lastPoints[name] = points
			-- Un pied en appui recule sous le corps ; un pied bas qui avance est un pied qui traîne, pas un appui
			if moved and moved > 0 then
				local recoil = moved / dt
				tally.stance += recoil
				tally.stanceFrames += 1
				if math.abs(reach) <= MID_STANCE_REACH then
					tally.mid += recoil
					tally.midFrames += 1
				end
			end
		end

		if tally.elapsed >= WINDOW then
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			report(state, tally, humanoid and humanoid:FindFirstChildOfClass("Animator"))
			tally = newTally()
		end
	end)
end

return AnimationProbe
