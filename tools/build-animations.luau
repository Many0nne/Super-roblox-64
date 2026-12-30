-- Fabrique les pistes d'un jeu d'animations original en fichiers .rbxm (une KeyframeSequence par piste), à publier
-- ensuite comme assets Animation. Usage, depuis la racine du dépôt :
--   lune run tools/build-animations.luau [jeu]        (Novice par défaut)
-- Sources des pistes : tools/animations/<jeu>.luau. Sortie : assets/animations/<jeu>/<piste>.rbxm. Le rapport
-- imprimé donne, par piste, l'allonge maximale des jambes et, pour la marche et la course, la cadence, le recul du pied
-- d'appui et son glissement à la `groundSpeed` du jeu (src/shared/Animations/<jeu>.luau). Voir docs/animations.md.
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Loader = require("../tests/lib/Loader")
local Builder = require("./animations/Builder")

-- Jeux d'animations originaux, par nom (le même que dans src/shared/Animations)
local SETS = {
	Novice = require("./animations/Novice"),
}

local setName = process.args[1] or "Novice"
local set = SETS[setName]
if not set then
	print("Jeu inconnu : " .. setName)
	process.exit(1)
end

local played = Loader.new():require("src/shared/Animations/" .. setName).clips

local outDir = "assets/animations/" .. setName
fs.writeDir(outDir)

-- Cette méthode permet de mesurer le recul du pied posé lorsqu'une piste de déplacement est fabriquée : vitesse de
-- la semelle vers l'arrière, à vitesse de lecture 1, sur les échantillons où le pied est au sol des deux côtés ; un pied
-- incliné ne touche que par le talon ou la pointe.
local function stanceSpeeds(report: Builder.Report): (number, number, number)
	local low, high, total, count = math.huge, -math.huge, 0, 0
	for index = 2, #report.feet do
		local a, b = report.feet[index - 1], report.feet[index]
		local dt = b.t - a.t
		for _, side in { "left", "right" } do
			local before, after = (a :: any)[side], (b :: any)[side]
			local onGround = before[2] == 0 and after[2] == 0
			local contact = if before[3] + after[3] > 0 then -1 else 1
			local moving = Builder.soleEnd(before[1], before[3], contact) - Builder.soleEnd(after[1], after[3], contact)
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
	-- Vitesse au sol à laquelle le jeu lit ce cycle à vitesse 1
	local expected = played[clip.name] and played[clip.name].groundSpeed
	if expected then
		local low, high, mean = stanceSpeeds(report)
		line ..= string.format(
			"\n           %.1f pas/s à %.2f studs/s, recul du pied posé %.2f à %.2f (moyenne %.2f), glissement %.0f %%",
			2 / clip.length,
			expected,
			low,
			high,
			mean,
			(1 - mean / expected) * 100
		)
	end
	print(line)
end
print("Pistes écrites dans " .. outDir)
process.exit(if failed then 1 else 0)
