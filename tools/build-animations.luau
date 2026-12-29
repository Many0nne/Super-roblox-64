-- Fabrique les pistes d'un jeu d'animations original en fichiers .rbxm (une KeyframeSequence par piste), à publier
-- ensuite comme assets Animation. Usage, depuis la racine du dépôt :
--   lune run tools/build-animations.luau [jeu]        (Novice par défaut)
-- Un personnage en modèle 3D (PizzaCourier) est animé dans Blender : ses pistes viennent de clips.json, écrit par son
-- script tools/blender/build_*.py, à lancer d'abord (tools/animations/Baked.luau).
-- Sources des pistes : tools/animations/<jeu>.luau. Sortie : assets/animations/<jeu>/<piste>.rbxm. Le rapport
-- imprimé donne, par piste, l'allonge maximale des jambes et, pour la marche et la course, le recul du pied d'appui
-- (la `groundSpeed` à reporter dans src/shared/Animations/<jeu>.luau). Voir docs/animations.md.
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Baked = require("./animations/Baked")
local Builder = require("./animations/Builder")

-- Jeux d'animations originaux, par nom (le même que dans src/shared/Animations)
local SETS = {
	Novice = require("./animations/Novice"),
}

-- Personnages en modèle 3D, animés dans Blender
local BAKED = { PizzaCourier = true }

local setName = process.args[1] or "Novice"
if BAKED[setName] then
	local folder = "assets/animations/" .. setName
	fs.writeDir(folder)
	for _, sequence in Baked.sequences(setName) do
		fs.writeFile(folder .. "/" .. sequence.Name .. ".rbxm", roblox.serializeModel({ sequence }))
		print(string.format("%-20s %3d images clés", sequence.Name, #sequence:GetChildren()))
	end
	print("Pistes écrites dans " .. folder)
	process.exit(0)
end
local set = SETS[setName]
if not set then
	print("Jeu inconnu : " .. setName)
	process.exit(1)
end

local outDir = "assets/animations/" .. setName
fs.writeDir(outDir)

-- Cette méthode permet de mesurer le recul du pied posé lorsqu'une piste de déplacement est fabriquée : vitesse de
-- la cheville vers l'arrière, à vitesse de lecture 1, sur les échantillons où le pied est au sol des deux côtés.
local function stanceSpeeds(report: Builder.Report): (number, number, number)
	local low, high, total, count = math.huge, -math.huge, 0, 0
	for index = 2, #report.ankles do
		local a, b = report.ankles[index - 1], report.ankles[index]
		local dt = b.t - a.t
		for _, side in { "left", "right" } do
			local onGround = (a :: any)[side .. "Low"] == 0 and (b :: any)[side .. "Low"] == 0
			local moving = (a :: any)[side] - (b :: any)[side]
			if onGround and moving > 0 then
				local speed = moving / dt
				low, high = math.min(low, speed), math.max(high, speed)
				total += speed
				count += 1
			end
		end
	end
	return low, high, if count > 0 then total / count else 0
end

local failed = false
for _, clip in set.clips do
	local sequence, report = Builder.sequence(clip)
	fs.writeFile(outDir .. "/" .. clip.name .. ".rbxm", roblox.serializeModel({ sequence }))
	local line = string.format(
		"%-10s %5.3f s  %-6s %3d images clés",
		clip.name,
		clip.length,
		if clip.loop then "boucle" else "",
		report.keyframes
	)
	if clip.legs == "ik" then
		line ..= string.format("  allonge max %.3f", report.reach)
		if report.reach > 0.999 then
			line ..= "  ÉCHEC : pied hors d'atteinte"
			failed = true
		end
	end
	local expected = set.groundSpeeds and set.groundSpeeds[clip.name]
	if expected then
		local low, high, mean = stanceSpeeds(report)
		line ..= string.format(
			"\n           recul du pied posé %.2f à %.2f studs/s (moyenne %.2f), groundSpeed %.2f",
			low,
			high,
			mean,
			expected
		)
	end
	print(line)
end
print("Pistes écrites dans " .. outDir)
process.exit(if failed then 1 else 0)
