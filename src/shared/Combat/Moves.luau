-- Déroulé des coups en fonctions pures : emplacements du kit, choix du coup selon les entrées, phases image par
-- image, zones actives, contrôle de cohérence des données. Aucun accès à workspace. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Move = Types.Move
type Hitbox = Types.Hitbox

local Moves = {}

-- Emplacements du moveset, communs à tous les personnages : mêmes catégories pour tout le monde, seules les valeurs
-- changent d'un personnage à l'autre (animation, zones, dégâts, portée, timings, éjection, propriétés). Les
-- emplacements sont tous réservés ici, mais tous ne sont pas encore implémentés : `Moves.REQUIRED` dit lesquels un
-- kit doit remplir aujourd'hui. Pas de spécial latéral, pas de projection haute ni basse. Voir docs/combat.md.
Moves.Slots = table.freeze({
	-- Attaques au sol
	GroundNeutral = "GroundNeutral",
	TiltForward = "TiltForward",
	TiltUp = "TiltUp",
	TiltDown = "TiltDown",
	DashAttack = "DashAttack",
	SmashForward = "SmashForward",
	SmashUp = "SmashUp",
	SmashDown = "SmashDown",
	-- Attaques aériennes
	AirNeutral = "AirNeutral",
	AirForward = "AirForward",
	AirBack = "AirBack",
	AirUp = "AirUp",
	AirDown = "AirDown",
	-- Attaques spéciales : même emplacement pour tous, fonctionnement propre à chaque personnage
	SpecialNeutral = "SpecialNeutral",
	SpecialUp = "SpecialUp",
	SpecialDown = "SpecialDown",
	-- Actions défensives et prises
	Shield = "Shield",
	DodgeRoll = "DodgeRoll",
	Grab = "Grab",
	ThrowForward = "ThrowForward",
	ThrowBack = "ThrowBack",
})
local Slots = Moves.Slots

-- Catégories du moveset : elles disent à quoi sert un emplacement, pas comment il se déclenche
Moves.Categories = table.freeze({
	Ground = "Ground",
	Air = "Air",
	Special = "Special",
	Defense = "Defense",
})

-- Phases d'un coup
Moves.Phases = table.freeze({
	Startup = "Startup",
	Active = "Active",
	Recovery = "Recovery",
})

-- Emplacements par catégorie, dans l'ordre d'affichage (documentation, outil de mesure)
Moves.BY_CATEGORY = table.freeze({
	Ground = table.freeze({
		Slots.GroundNeutral,
		Slots.TiltForward,
		Slots.TiltUp,
		Slots.TiltDown,
		Slots.DashAttack,
		Slots.SmashForward,
		Slots.SmashUp,
		Slots.SmashDown,
	}),
	Air = table.freeze({
		Slots.AirNeutral,
		Slots.AirForward,
		Slots.AirBack,
		Slots.AirUp,
		Slots.AirDown,
	}),
	Special = table.freeze({
		Slots.SpecialNeutral,
		Slots.SpecialUp,
		Slots.SpecialDown,
	}),
	Defense = table.freeze({
		Slots.Shield,
		Slots.DodgeRoll,
		Slots.Grab,
		Slots.ThrowForward,
		Slots.ThrowBack,
	}),
})

-- Ordre des catégories, puis tous les emplacements à plat dans cet ordre, et la catégorie de chacun
Moves.CATEGORY_ORDER = table.freeze({
	Moves.Categories.Ground,
	Moves.Categories.Air,
	Moves.Categories.Special,
	Moves.Categories.Defense,
})

local order = {}
local categoryOf = {}
for _, category in Moves.CATEGORY_ORDER do
	for _, slot in Moves.BY_CATEGORY[category] do
		table.insert(order, slot)
		categoryOf[slot] = category
	end
end
Moves.ORDER = table.freeze(order)
Moves.CATEGORY_OF = table.freeze(categoryOf)

-- Emplacements qu'un kit doit remplir aujourd'hui : les coups de base, sans coup chargé, dash attack, spécial, prise
-- ni action défensive. Les autres emplacements sont réservés mais encore vides ; les remplir est le travail des
-- issues #28 (dash attack et smashes), #29 (spéciaux) et #30 (esquive, prises). Le bouclier (`Shield`) n'est pas un
-- coup du kit : c'est une action commune du moteur (Shared.Combat.Fighter, réglages dans Shared.ShieldConfig).
Moves.REQUIRED = table.freeze({
	Slots.GroundNeutral,
	Slots.TiltForward,
	Slots.TiltUp,
	Slots.TiltDown,
	Slots.AirNeutral,
	Slots.AirForward,
	Slots.AirBack,
	Slots.AirUp,
	Slots.AirDown,
})

-- Cette méthode permet de donner la durée totale d'un coup en ticks lorsqu'on déroule ou valide ce coup.
function Moves.duration(move: Move): number
	return move.startup + move.active + move.recovery
end

-- Cette méthode permet de savoir dans quelle phase se trouve un coup lorsque son tick est connu (1 = premier
-- tick) ; retourne nil avant le début ou après la fin.
function Moves.phase(move: Move, tick: number): string?
	if tick < 1 or tick > Moves.duration(move) then
		return nil
	elseif tick <= move.startup then
		return Moves.Phases.Startup
	elseif tick <= move.startup + move.active then
		return Moves.Phases.Active
	end
	return Moves.Phases.Recovery
end

-- Cette méthode permet de donner les ticks (premier et dernier) pendant lesquels une zone touche lorsqu'on déroule
-- un coup : ceux de la zone si elle les précise, sinon toute la fenêtre active.
function Moves.window(move: Move, hitbox: Hitbox): (number, number)
	return hitbox.from or (move.startup + 1), hitbox.to or (move.startup + move.active)
end

-- Cette méthode permet de lister les zones qui touchent à un tick donné du coup lorsqu'on cherche des cibles ;
-- retourne leurs index dans move.hitboxes, dans l'ordre de priorité.
function Moves.activeHitboxes(move: Move, tick: number): { number }
	local indexes = {}
	for index, hitbox in move.hitboxes do
		local from, to = Moves.window(move, hitbox)
		if tick >= from and tick <= to then
			table.insert(indexes, index)
		end
	end
	return indexes
end

-- Cette méthode permet de donner ce qu'inflige une zone lorsqu'elle touche : son propre coup si elle en porte un,
-- sinon celui du coup.
function Moves.hitOf(move: Move, hitbox: Hitbox): Types.Hit
	return hitbox.hit or move.hit
end

-- Cette méthode permet de donner le temps minimal (ticks) avant le coup suivant lorsque le serveur valide un
-- enchaînement : la durée du coup au sol ; en l'air, l'atterrissage peut l'écourter jusqu'à sa récupération au sol.
function Moves.minimumInterval(move: Move): number
	local duration = Moves.duration(move)
	if move.air then
		return math.min(duration, move.landingLag or 0)
	end
	return duration
end

-- Cette méthode permet de choisir le coup et le sens du regard lorsque l'attaque est pressée : au sol ou en l'air,
-- haut et bas l'emportent sur la direction horizontale. `turnedRecently` : le combattant vient de se retourner en
-- l'air ; la direction était alors pressée dans son dos, ce qui donne le coup arrière en reprenant l'ancien regard.
-- Ne choisit que parmi les emplacements implémentés (`Moves.REQUIRED`) : la dash attack, les smashes et les spéciaux
-- demandent des entrées qui n'existent pas encore (course, attaque forte, bouton spécial), traitées avec leur issue.
function Moves.select(
	grounded: boolean,
	moveX: number,
	up: boolean,
	down: boolean,
	facing: number,
	turnedRecently: boolean
): (string, number)
	local direction = if moveX > 0 then 1 elseif moveX < 0 then -1 else 0
	if grounded then
		local turned = if direction ~= 0 then direction else facing
		if up then
			return Slots.TiltUp, turned
		elseif down then
			return Slots.TiltDown, turned
		elseif direction ~= 0 then
			return Slots.TiltForward, direction
		end
		return Slots.GroundNeutral, facing
	end
	if up then
		return Slots.AirUp, facing
	elseif down then
		return Slots.AirDown, facing
	elseif direction == 0 then
		return Slots.AirNeutral, facing
	elseif direction ~= facing then
		return Slots.AirBack, facing
	elseif turnedRecently then
		return Slots.AirBack, -direction
	end
	return Slots.AirForward, facing
end

-- Cette méthode permet de noter les incohérences de ce qu'inflige un coup lorsqu'un kit est contrôlé.
local function validateHit(problems: { string }, name: string, hit: Types.Hit)
	if hit.damage < 0 then
		table.insert(problems, name .. " : dégâts négatifs")
	end
	if hit.angle < 0 or hit.angle >= 360 then
		table.insert(problems, name .. " : angle hors de 0 à 360 degrés")
	end
	if hit.baseKnockback < 0 or hit.knockbackGrowth < 0 then
		table.insert(problems, name .. " : éjection négative")
	end
	if hit.hitlag < 0 or (hit.stun or 0) < 0 then
		table.insert(problems, name .. " : arrêt sur image ou étourdissement négatif")
	end
end

-- Cette méthode permet de noter les incohérences d'une zone (forme, taille, fenêtre) lorsqu'un kit est contrôlé.
local function validateHitbox(problems: { string }, name: string, move: Move, hitbox: Hitbox)
	if hitbox.shape == "circle" then
		if not hitbox.radius or hitbox.radius <= 0 then
			table.insert(problems, name .. " : cercle sans rayon")
		end
	elseif hitbox.shape == "box" then
		if not hitbox.halfWidth or not hitbox.halfHeight or hitbox.halfWidth <= 0 or hitbox.halfHeight <= 0 then
			table.insert(problems, name .. " : boîte sans demi-largeur ou demi-hauteur")
		end
	else
		table.insert(problems, name .. " : forme inconnue " .. tostring(hitbox.shape))
	end
	local from, to = Moves.window(move, hitbox)
	if from > to or from <= move.startup or to > move.startup + move.active then
		table.insert(problems, name .. " : fenêtre hors de la fenêtre active du coup")
	end
	if hitbox.hit then
		validateHit(problems, name, hitbox.hit)
	end
end

-- Cette méthode permet de noter les incohérences d'une pose (articulation inconnue, nombre de valeurs) lorsqu'un
-- kit est contrôlé.
local function validatePose(problems: { string }, name: string, pose: Types.Pose)
	for joint, values in pose do
		if not table.find(CombatConfig.JOINTS, joint) then
			table.insert(problems, name .. " : articulation inconnue " .. tostring(joint))
		elseif #values ~= 3 and #values ~= 6 then
			table.insert(problems, name .. " : la pose de " .. joint .. " attend 3 ou 6 nombres")
		end
	end
end

-- Cette méthode permet de lister les emplacements qu'un kit remplit lorsqu'on le parcourt (doc, outil de mesure) :
-- l'ordre du moveset, en sautant les emplacements réservés mais encore vides.
function Moves.filledSlots(moves: Types.MoveSet): { string }
	local filled = {}
	for _, slot in Moves.ORDER do
		if moves[slot] then
			table.insert(filled, slot)
		end
	end
	return filled
end

-- Cette méthode permet de lister les incohérences d'un kit lorsqu'un personnage est enregistré : emplacement exigé
-- manquant, durées, zones, valeurs d'éjection, articulations inconnues dans une pose. Un emplacement réservé mais
-- pas encore implémenté peut rester vide. Liste vide : kit valide.
function Moves.validate(moves: Types.MoveSet): { string }
	local problems = {}
	for _, slot in Moves.REQUIRED do
		if not moves[slot] then
			table.insert(problems, slot .. " : coup manquant")
		end
	end
	for key, move in moves do
		local name = tostring(key)
		if not Slots[key] then
			table.insert(problems, name .. " : emplacement inconnu")
		end
		if move.id ~= key then
			table.insert(problems, name .. " : id différent de la clé")
		end
		if move.air ~= (string.sub(name, 1, 3) == "Air") then
			table.insert(problems, name .. " : air ne correspond pas à l'emplacement")
		end
		if move.startup < 1 or move.active < 1 or move.recovery < 0 then
			table.insert(problems, name .. " : durées invalides")
		end
		if move.air and (move.landingLag or 0) < 0 then
			table.insert(problems, name .. " : récupération d'atterrissage négative")
		end
		if #move.hitboxes == 0 then
			table.insert(problems, name .. " : aucune zone")
		end
		validateHit(problems, name, move.hit)
		for index, hitbox in move.hitboxes do
			validateHitbox(problems, string.format("%s zone %d", name, index), move, hitbox)
		end
		validatePose(problems, name, move.pose)
	end
	table.sort(problems)
	return problems
end

-- Cette méthode permet de lister les incohérences des poses d'états d'un personnage (éjecté, étourdi) lorsqu'il
-- est enregistré. Liste vide : poses valides.
function Moves.validatePoses(poses: { [string]: Types.Pose }): { string }
	local problems = {}
	for name, pose in poses do
		validatePose(problems, "pose " .. tostring(name), pose)
	end
	table.sort(problems)
	return problems
end

return Moves
