-- Publie les maillages d'un personnage dessiné, depuis Studio en mode Edit : une pièce n'est envoyée que si l'empreinte de sa
-- géométrie diffère de celle déjà publiée (Shared.Drawings.<jeu>.Meshes). Roblox ne sait pas mettre à jour un asset Mesh : une
-- pièce changée reçoit un nouvel identifiant, les autres gardent le leur. Au premier refus, tout s'arrête.
-- Mode d'emploi : docs/characters.md, « Publier les pièces ».
local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local NeonColor = require(ReplicatedStorage.Shared.Drawn.NeonColor)

local Publisher = {}

-- Envois par appel, au plus : un appel reste court, on le répète jusqu'à ce qu'il ne reste rien
local DEFAULT_LIMIT = 20
local DESCRIPTION = "Piece of a flat drawn character"

-- Géométrie cuite par tools/blender/bake_chud.py
type Baked = {
	name: string,
	hash: string,
	vertices: { number },
	colors: { number },
	palette: { { number } },
	triangles: { number },
}
type Published = { [string]: { id: number, hash: string } }

-- Cette méthode permet de construire le maillage modifiable d'une pièce lorsqu'on va l'envoyer ou la regarder : chaque sommet
-- porte sa couleur, convertie pour la matière Neon ; la partie à la couleur du joueur est blanche, le jeu la peint.
function Publisher.build(baked: Baked, tinted: boolean): EditableMesh
	local mesh = (AssetService :: any):CreateEditableMesh()
	local colors = {}
	for index, rgb in baked.palette do
		local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		colors[index] = mesh:AddColor(if tinted then Color3.new(1, 1, 1) else NeonColor.of(color), 1)
	end
	local vertices = {}
	for index = 1, #baked.vertices, 3 do
		local v = baked.vertices
		table.insert(vertices, mesh:AddVertex(Vector3.new(v[index], v[index + 1], v[index + 2])))
	end
	for index = 1, #baked.triangles, 3 do
		local a, b, c = baked.triangles[index], baked.triangles[index + 1], baked.triangles[index + 2]
		local face = mesh:AddTriangle(vertices[a], vertices[b], vertices[c])
		mesh:SetFaceColors(face, { colors[baked.colors[a]], colors[baked.colors[b]], colors[baked.colors[c]] })
	end
	return mesh
end

-- Cette méthode permet de comparer les pièces cuites à celles déjà publiées lorsqu'on prépare un envoi : à envoyer (triées), et
-- nombre de pièces inchangées.
function Publisher.pending(set: string): ({ Baked }, number)
	local published = require(ReplicatedStorage.Shared.Drawings[set].Meshes) :: Published
	local pending, unchanged = {}, 0
	for _, module in ServerStorage.DrawingMeshes[set]:GetChildren() do
		local baked = require(module) :: Baked
		local known = published[baked.name]
		if known and known.hash == baked.hash then
			unchanged += 1
		else
			table.insert(pending, baked)
		end
	end
	table.sort(pending, function(a, b)
		return a.name < b.name
	end)
	return pending, unchanged
end

-- Cette méthode permet d'envoyer les pièces qui ont changé lorsqu'on publie : `only`, seulement celles-ci ; `done`, noms déjà
-- envoyés dans cette session (Meshes n'est pas encore à jour) ; `limit`, envois au plus. Rend les identifiants obtenus, ce qui
-- reste, et le message exact du premier refus : ne pas renvoyer une pièce refusée.
function Publisher.run(set: string, options: { only: { string }?, done: { [string]: any }?, limit: number? }?)
	local settings = options or {}
	local limit = settings.limit or DEFAULT_LIMIT
	local pending, unchanged = Publisher.pending(set)
	local result = { published = {}, unchanged = unchanged, remaining = 0, refused = nil :: string? }
	for _, baked in pending do
		local wanted = not settings.only or table.find(settings.only, baked.name) ~= nil
		if not wanted or (settings.done and settings.done[baked.name]) then
			continue
		elseif limit <= 0 or result.refused then
			result.remaining += 1
			continue
		end
		limit -= 1
		local mesh = Publisher.build(baked, string.match(baked.name, "_player$") ~= nil)
		local ok, status, id = pcall(function()
			return (AssetService :: any):CreateAssetAsync(mesh, Enum.AssetType.Mesh, {
				Name = set .. "_" .. baked.name,
				Description = DESCRIPTION,
				CreatorId = game.CreatorId,
				CreatorType = if game.CreatorType == Enum.CreatorType.Group
					then Enum.AssetCreatorType.Group
					else Enum.AssetCreatorType.User,
			})
		end)
		mesh:Destroy()
		if ok and status == Enum.CreateAssetResult.Success then
			result.published[baked.name] = { id = id, hash = baked.hash }
		else
			result.refused = string.format("%s : %s %s", baked.name, tostring(status), tostring(id))
			result.remaining += 1
		end
	end
	return result
end

return Publisher
