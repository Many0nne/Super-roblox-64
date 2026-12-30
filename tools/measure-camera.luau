-- Mesure le cadre de la caméra : hauteur (studs) et taille d'un combattant à l'écran, dans des situations types et sur
-- plusieurs écrans. `lune run tools/measure-camera.luau`
local loader = require("../tests/lib/Loader").new()
local CameraFraming = loader:require("src/shared/CameraFraming")
local CameraConfig = loader:require("src/shared/CameraConfig")
local stage = loader:require("src/shared/Stages/TestStage")

local BODY = 5.2
-- Hauteur (points) que couvrent les panneaux de vies : HudController
local HUD = 102
-- Écrans : largeur et hauteur en points, et marge de sécurité du bas (relevée sur le simulateur d'appareil)
local SCREENS = {
	{ "référence 15:11", 1473, 1080 },
	{ "tablette 4:3", 1024, 768 },
	{ "16:9", 1920, 1080 },
	{ "téléphone 2,09", 705, 338, 23 },
	{ "fenêtre 2,40", 1289, 536 },
}

-- Cette méthode permet de décrire un combattant lorsqu'une situation en place un.
local function at(x: number, y: number, facing: number, resting: boolean?)
	return { x = x, y = y, facing = facing, resting = resting == true }
end

local CASES = {
	{ "seul, au repos", { at(0, 2.9, 1, true) } },
	{ "seul, en action", { at(0, 2.9, 1) } },
	{ "côte à côte (image 440)", { at(0, 2.9, 1), at(5, 2.9, -1, true) } },
	{ "un en hauteur (image 543)", { at(0, 13.2, 1, true), at(7, 2.9, -1) } },
	{ "aux deux bouts (image 212)", { at(-16.7, 12.8, -1, true), at(16.7, 2.9, 1) } },
	{ "bords d'un sol de 54 studs", { at(-26, 2.9, 1), at(26, 2.9, -1) } },
	{ "bords du sol de 80 studs", { at(-39, 2.9, 1), at(39, 2.9, -1) } },
}

for _, screen in SCREENS do
	print(screen[1])
	for _, case in CASES do
		local aspect, share = screen[2] / screen[3], (HUD + (screen[4] or 0)) / (screen[3] + (screen[4] or 0))
		local frame = CameraFraming.computeTarget(case[2], stage.cameraBounds, aspect, CameraConfig, share)
		local height = frame.halfHeight * 2
		print(
			string.format("  %5.1f studs  %4.1f %%  centre y %5.1f  %s", height, BODY / height * 100, frame.y, case[1])
		)
	end
end
