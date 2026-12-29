-- Range les identifiants rendus par Publisher.run dans src/shared/Drawings/<jeu>/Meshes.json, triés, et retire les pièces qui
-- n'existent plus. Usage : lune run tools/publish/record.luau <jeu> <fichier JSON : { "pièce": { "id": …, "hash": … } }>
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local set, source = process.args[1], process.args[2]
assert(set and source, "usage : lune run tools/publish/record.luau <jeu> <fichier JSON>")
local folder = "src/shared/Drawings/" .. set .. "/"
local meshes = serde.decode("json", fs.readFile(folder .. "Meshes.json"))
for name, mesh in serde.decode("json", fs.readFile(source)) do
	meshes[name] = mesh
end

local lines, missing = {}, {}
for _, piece in serde.decode("json", fs.readFile(folder .. "Pieces.json")) do
	local mesh = meshes[piece.name]
	if mesh then
		-- %d : un identifiant dépasse ce que l'écriture par défaut garde de chiffres
		table.insert(lines, string.format('"%s":{"id":%d,"hash":"%s"}', piece.name, mesh.id, mesh.hash))
	else
		table.insert(missing, piece.name)
	end
end
table.sort(lines)
fs.writeFile(folder .. "Meshes.json", "{\n" .. table.concat(lines, ",\n") .. "\n}\n")
print(string.format("%d pièces rangées, %d sans maillage publié %s", #lines, #missing, table.concat(missing, " ")))
