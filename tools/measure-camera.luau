-- Mesure le cadre de la caméra : hauteur (studs) et taille d'un combattant à l'écran, dans des situations types et sur
-- plusieurs écrans. `lune run tools/measure-camera.luau`
local loader = require("../tests/lib/Loader").new()
local CameraFraming = loader:require("src/shared/CameraFraming")
local CameraConfig = loader:require("src/shared/CameraConfig")
local HudConfig = loader:require("src/shared/HudConfig")
local HudLayout = loader:require("src/shared/HudLayout")
local stage = loader:require("src/shared/Stages/MainStage")

local BODY = loader:require("src/shared/ReferenceScale").BODY_STUDS
-- Écrans : largeur et hauteur de l'image en points ; au téléphone, marge de sécurité du bas, puis largeur et hauteur de la place sûre
-- (relevées sur le simulateur d'appareil)
local SCREENS = {
	{ "référence 15:11", 1473, 1080 },
	{ "tablette 4:3", 1024, 768 },
	{ "16:9", 1920, 1080 },
	{ "téléphone 2,23", 799, 359, 21, 705, 338 },
	{ "fenêtre 2,40", 1289, 536 },
}

-- Cette méthode permet de décrire un combattant lorsqu'une situation en place un.
local function at(x: number, y: number, facing: number, resting: boolean?)
	return { x = x, y = y, facing = facing, resting = resting == true }
end

-- Cette méthode permet de placer un combattant debout sur un point d'apparition lorsqu'une situation part du début d'une partie.
local function spawned(index: number)
	local spawn = stage.spawnPoints[index]
	return at(spawn.x, spawn.y + 2.9, spawn.facing)
end

local FLOOR = stage.platforms[1].rect
local CASES = {
	{ "seul, au repos", { at(0, 2.9, 1, true) } },
	{ "seul, en action", { at(0, 2.9, 1) } },
	{ "côte à côte (image 440)", { at(0, 2.9, 1), at(5, 2.9, -1, true) } },
	{ "un en hauteur (image 543)", { at(0, 13.2, 1, true), at(7, 2.9, -1) } },
	{ "aux deux bouts (image 212)", { at(-16.7, 12.8, -1, true), at(16.7, 2.9, 1) } },
	{ "départ à deux joueurs", { spawned(1), spawned(2) } },
	{ "quatre joueurs au départ", { spawned(1), spawned(2), spawned(3), spawned(4) } },
	{ "aux deux bords du sol", { at(FLOOR.left + 1, 2.9, 1), at(FLOOR.right - 1, 2.9, -1) } },
	{ "un au centre, un au bord de la zone suivie", { at(0, 2.9, 1), at(stage.cameraBounds.right, 2.9, -1) } },
	{ "un au centre, un en haut de la zone suivie", { at(0, 2.9, 1), at(0, stage.cameraBounds.top, -1) } },
	{ "un au centre, un en bas de la zone suivie", { at(0, 2.9, 1), at(35, stage.cameraBounds.bottom, -1) } },
}

-- Cette méthode permet de donner la hauteur que couvre le HUD lorsqu'un écran est mesuré.
local function covered(screen): number
	local layout = HudLayout.fit(screen[5] or screen[2], screen[6] or screen[3], HudConfig.SEATS)
	local style = HudConfig.Styles[layout.style]
	return (style.height + style.bottom) * layout.scale + (screen[4] or 0)
end

for _, screen in SCREENS do
	print(screen[1])
	for _, case in CASES do
		local aspect, share = screen[2] / screen[3], covered(screen) / screen[3]
		local frame = CameraFraming.computeTarget(case[2], stage.cameraBounds, aspect, CameraConfig, share)
		local height = frame.halfHeight * 2
		print(
			string.format("  %5.1f studs  %4.1f %%  centre y %5.1f  %s", height, BODY / height * 100, frame.y, case[1])
		)
	end
end
