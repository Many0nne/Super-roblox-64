-- Dessine les pièces sans corps des personnages dessinés : bombe en vol, explosion, titre. Client.SpecialDisplay dit quoi et
-- où à chaque image ; les exemplaires sont réutilisés d'une image à l'autre.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Choice = require(Shared.Drawn.Choice)
local Drawings = require(Shared.Drawings)
local DrawnConfig = require(Shared.DrawnConfig)

local DrawnMeshes = require(script.Parent.DrawnMeshes)

local DrawnObjects = {}

-- Exemplaire d'un dessin : ses pièces et leur centre
type Copy = { { part: BasePart, center: CFrame } }

local pools: { [string]: { Copy } } = {}
local used: { [string]: number } = {}

-- Cette méthode permet de savoir si les dessins d'un personnage sont prêts lorsqu'on choisit entre eux et le rendu en blocs.
function DrawnObjects.isReady(id: string?): boolean
	return DrawnMeshes.get(id) ~= nil
end

-- Cette méthode permet d'oublier ce qui a été dessiné à l'image précédente lorsqu'une nouvelle image commence.
function DrawnObjects.begin()
	table.clear(used)
end

-- Cette méthode permet de poser un dessin lorsqu'une image est rendue : `facing`, sens où il regarde (1 : vers +X).
local function draw(id: string, name: string, position: Vector3, facing: number, folder: Folder)
	local bank = DrawnMeshes.get(id)
	if not bank then
		return
	end
	local key = id .. "/" .. name
	local index = (used[key] or 0) + 1
	used[key] = index
	local pool = pools[key] or {}
	pools[key] = pool
	local copy = pool[index]
	if not copy then
		copy = {}
		for _, template in bank.free[name] do
			local center = template.piece.center
			table.insert(copy, { part = template.part:Clone(), center = CFrame.new(center[1], center[2], center[3]) })
		end
		pool[index] = copy
	end
	local at = CFrame.lookAt(position, position + Vector3.new(facing, 0, 0))
	for _, piece in copy do
		piece.part.CFrame = at * piece.center
		piece.part.Parent = folder
	end
end

-- Cette méthode permet de dessiner la bombe en vol d'un personnage lorsqu'une image est rendue.
function DrawnObjects.bomb(id: string, position: Vector3, facing: number, folder: Folder)
	draw(id, Drawings[id].objects.bomb, position, facing, folder)
end

-- Cette méthode permet de dessiner une explosion, `ticks` ticks après son début, lorsqu'une image est rendue. Ni elle ni son
-- titre ne se retournent avec le lanceur : le texte se lit à l'endroit pour tout le monde. Rend faux une fois finie.
function DrawnObjects.blast(id: string, position: Vector3, ticks: number, folder: Folder): boolean
	local objects = Drawings[id].objects
	local name, titled = Choice.blastAt(objects, ticks)
	if not name then
		return false
	end
	local front = position + Vector3.new(0, 0, DrawnConfig.BLAST_DEPTH)
	draw(id, name, front, 1, folder)
	if titled then
		draw(id, objects.title.part, front + Vector3.new(0, objects.title.above, 0), 1, folder)
	end
	return true
end

-- Cette méthode permet de ranger les exemplaires qui n'ont pas servi lorsqu'une image est finie.
function DrawnObjects.finish()
	for key, pool in pools do
		for index = (used[key] or 0) + 1, #pool do
			for _, piece in pool[index] do
				piece.part.Parent = nil
			end
		end
	end
end

return DrawnObjects
