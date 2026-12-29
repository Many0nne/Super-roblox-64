-- Registre des personnages dessinés : un personnage désigne le sien par `drawings`. Les fichiers JSON sont fabriqués par
-- tools/blender/bake_chud.py (dessins) et tools/publish (identifiants des maillages) : ne pas les modifier à la main.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Folder = ReplicatedStorage.Shared.Drawings
local Types = require(Folder.Types)

local chud = require(Folder.Chud.Tracks) :: any

local Drawings: { [string]: Types.Set } = {
	Chud = {
		pieces = require(Folder.Chud.Pieces) :: any,
		poses = require(Folder.Chud.Poses) :: any,
		meshes = require(Folder.Chud.Meshes) :: any,
		tracks = chud.tracks,
		leads = chud.leads,
		chargeLevels = chud.chargeLevels,
		objects = chud.objects,
		hook = chud.hook,
		hookPart = "LineUp",
		bubbleRadius = chud.bubbleRadius,
	},
}

return Drawings
