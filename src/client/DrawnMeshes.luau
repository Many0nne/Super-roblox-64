-- Charge les maillages publiés des personnages dessinés (Shared.Drawings) et en garde un modèle par pièce, à copier. Tant qu'un
-- jeu n'est pas complet (chargement, maillage refusé, réseau coupé), rien n'en est montré : le rig en blocs reste à l'écran.
local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DrawingTypes = require(Shared.Drawings.Types)
local Drawings = require(Shared.Drawings)
local DrawnConfig = require(Shared.DrawnConfig)
local NeonColor = require(Shared.Drawn.NeonColor)

local DrawnMeshes = {}

local FOLDER_NAME = "DrawnMeshes"

-- Pièce prête : son modèle, à copier, et ce qu'en disent les données
export type Template = { part: MeshPart, piece: DrawingTypes.Piece }
-- Jeu complet : pièces du corps dans l'ordre des données, et pièces sans corps par dessin (bombe, explosion, titre)
export type Bank = { body: { Template }, free: { [string]: { Template } } }

local banks: { [string]: Bank } = {}

-- Cette méthode permet d'obtenir le maillage d'une pièce lorsqu'on charge son jeu : quelques essais, puis nil.
local function loadPart(id: number): MeshPart?
	local content = Content.fromUri("rbxassetid://" .. id)
	for try = 1, DrawnConfig.LOAD_TRIES do
		local ok, result = pcall(function()
			return (AssetService :: any):CreateMeshPartAsync(content, {
				CollisionFidelity = Enum.CollisionFidelity.Box,
				RenderFidelity = Enum.RenderFidelity.Precise,
			})
		end)
		if ok then
			return result
		end
		warn(string.format("[dessins] maillage %d, essai %d : %s", id, try, tostring(result)))
		if try < DrawnConfig.LOAD_TRIES then
			task.wait(DrawnConfig.LOAD_RETRY_DELAY)
		end
	end
	return nil
end

-- Cette méthode permet de préparer une pièce lorsque son maillage est arrivé : hors de la physique, sans ombre, et garée dans
-- le monde pour que le moteur en garde l'image prête.
local function prepare(part: MeshPart, piece: DrawingTypes.Piece, folder: Folder)
	part.Name = piece.name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = DrawnConfig.MATERIAL
	-- Couleurs dans les sommets ; ce qui prend celle du joueur est blanc, sans halo, le temps de la connaître
	part.Color = if piece.tint then NeonColor.of(Color3.new(1, 1, 1)) else Color3.new(1, 1, 1)
	part.CFrame = CFrame.new(0, DrawnConfig.PARK_HEIGHT, 0)
	part.Parent = folder
end

-- Cette méthode permet de charger un jeu de dessins lorsque le client démarre : plusieurs maillages à la fois. Une seule pièce
-- manquante, et le jeu entier reste absent.
local function load(id: string, set: DrawingTypes.Set, folder: Folder)
	local started = os.clock()
	local parts: { MeshPart } = {}
	local nextIndex, working, complete = 1, 0, true
	-- Cette méthode permet de prendre les pièces l'une après l'autre lorsqu'un chargeur est libre.
	local function work()
		while complete and nextIndex <= #set.pieces do
			local index = nextIndex
			nextIndex += 1
			local piece = set.pieces[index]
			local mesh = set.meshes[piece.name]
			local part = if mesh then loadPart(mesh.id) else nil
			if part then
				prepare(part, piece, folder)
				parts[index] = part
			else
				complete = false
				warn(string.format("[dessins] %s reste en blocs : pièce %s absente", id, piece.name))
			end
		end
		working -= 1
	end
	for _ = 1, DrawnConfig.LOADERS do
		working += 1
		task.spawn(work)
	end
	while working > 0 do
		task.wait()
	end
	if not complete then
		return
	end
	local bank: Bank = { body = {}, free = {} }
	for index, piece in set.pieces do
		local template = { part = parts[index], piece = piece }
		if piece.free then
			bank.free[piece.owner] = bank.free[piece.owner] or {}
			table.insert(bank.free[piece.owner], template)
		else
			table.insert(bank.body, template)
		end
	end
	banks[id] = bank
	folder:SetAttribute(id, os.clock() - started)
end

-- Cette méthode permet d'obtenir un jeu de dessins lorsqu'il est entièrement chargé ; nil d'ici là.
function DrawnMeshes.get(id: string?): Bank?
	return if id then banks[id] else nil
end

-- Cette méthode permet de lancer le chargement de tous les jeux de dessins lorsque le client démarre, sans l'attendre. La durée
-- de chacun est écrite en attribut du dossier, dans Workspace.
function DrawnMeshes.start()
	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = Workspace
	for id, set in Drawings do
		task.spawn(load, id, set, folder)
	end
end

return DrawnMeshes
