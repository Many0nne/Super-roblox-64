-- Règles des attaques spéciales en fonctions pures (issue #29), partagées par la simulation du combattant, la
-- validation du serveur, le rendu et l'outil de mesure : réglages en vigueur appliqués au kit (montée et redescente
-- flottante du spécial haut, vitesse de l'objet du spécial neutre). Aucun accès à workspace. Voir docs/combat.md,
-- « Attaques spéciales ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Stats = CharacterTypes.MovementStats

local Special = {}

-- Cette méthode permet de donner la vitesse verticale d'un segment de déplacement imposé lorsque son auteur avance :
-- celle du coup, multipliée par le réglage de hauteur pour les segments qui montent du spécial haut.
function Special.motionVy(slot: string, segment: Types.Motion, stats: Types.SpecialStats): number?
	local vy = segment.vy
	if vy and vy > 0 and slot == Moves.Slots.SpecialUp then
		return vy * stats.upRiseScale
	end
	return vy
end

-- Stats de la redescente flottante, par stats du personnage, redescente et réglage
local floatCache: { [Stats]: { [Types.Float]: { [number]: Stats } } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de donner les stats de mouvement d'une redescente flottante (`float`, réglage de flottement
-- `stats`) lorsque le combattant redescend d'un spécial haut : gravité et chute maximale réduites, contrôle en l'air
-- multiplié ; murs, plafonds et sols arrêtent comme d'habitude.
function Special.floatStats(base: Stats, float: Types.Float, stats: Types.SpecialStats): Stats
	local scale = stats.floatFallScale
	local byFloat = floatCache[base]
	if not byFloat then
		byFloat = setmetatable({}, { __mode = "k" }) :: any
		floatCache[base] = byFloat
	end
	local byScale = byFloat[float]
	if not byScale then
		byScale = {}
		byFloat[float] = byScale
	end
	local cached = byScale[scale]
	if cached then
		return cached
	end
	local floating = table.clone(base)
	floating.gravity = base.gravity * float.gravityScale * scale
	floating.maxFallSpeed = float.maxFallSpeed * scale
	floating.airMaxSpeed = base.airMaxSpeed * float.driftScale
	floating.airAcceleration = base.airAcceleration * float.driftScale
	byScale[scale] = floating
	return floating
end

-- Objets du spécial neutre au réglage de vitesse en vigueur, par définition et réglage
local projectileCache: { [Types.ProjectileDef]: { [number]: Types.ProjectileDef } } = setmetatable({}, { __mode = "k" }) :: any

-- Cette méthode permet de donner l'objet d'un coup au réglage en vigueur lorsqu'il part, que le serveur le rejoue ou
-- qu'on le dessine : celui du spécial neutre va plus ou moins vite, sa durée de vie compense (même portée) ; les
-- autres restent tels quels.
function Special.projectileDef(slot: string, def: Types.ProjectileDef, stats: Types.SpecialStats): Types.ProjectileDef
	local scale = stats.neutralSpeedScale
	if slot ~= Moves.Slots.SpecialNeutral or scale == 1 then
		return def
	end
	local byScale = projectileCache[def]
	if not byScale then
		byScale = {}
		projectileCache[def] = byScale
	end
	local cached = byScale[scale]
	if cached then
		return cached
	end
	local scaled = table.clone(def)
	scaled.vx = def.vx * scale
	scaled.vy = def.vy * scale
	scaled.lifetime = math.max(math.floor(def.lifetime / scale + 0.5), 1)
	byScale[scale] = scaled
	return scaled
end

return Special
