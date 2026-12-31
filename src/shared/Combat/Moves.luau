-- Déroulé des coups en fonctions pures : emplacements du kit, choix du coup selon les entrées, phases image par
-- image, zones actives, contrôle de cohérence des données. Aucun accès à workspace. Voir docs/combat.md.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BodyPose = require(ReplicatedStorage.Shared.Combat.BodyPose)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local EjectionConfig = require(ReplicatedStorage.Shared.EjectionConfig)
local MoveAnimation = require(ReplicatedStorage.Shared.Combat.MoveAnimation)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Move = Types.Move
type Hitbox = Types.Hitbox

local Moves = {}

-- Emplacements du moveset, communs à tous les personnages : mêmes catégories pour tout le monde, seules les valeurs
-- changent d'un personnage à l'autre (animation, zones, dégâts, portée, timings, éjection, propriétés). Les
-- emplacements sont tous réservés ici, mais tous ne sont pas encore implémentés : `Moves.REQUIRED` dit lesquels un
-- kit doit remplir aujourd'hui. Pas de spécial latéral, pas de projection haute ni basse. L'attaque de remontée
-- (issue #22) est le 22e : lancée depuis le rebord, pas par Moves.select. Voir docs/combat.md.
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
	-- Rebord : attaque de remontée (issue #22), donnée par le moteur à la fin de la remontée
	LedgeAttack = "LedgeAttack",
	-- Allongé : attaque de relevé (issue #103), donnée par le moteur
	GetUpAttack = "GetUpAttack",
})
local Slots = Moves.Slots

-- Catégories du moveset : elles disent à quoi sert un emplacement, pas comment il se déclenche
Moves.Categories = table.freeze({
	Ground = "Ground",
	Air = "Air",
	Special = "Special",
	Defense = "Defense",
	Ledge = "Ledge",
	Down = "Down",
})

-- Phases d'un coup. `Charge` précède la préparation des coups chargeables (smashes) : sa durée dépend du joueur
-- (de 0 à CombatConfig.SMASH_CHARGE_MAX_TICKS), les trois autres sont fixées par le coup.
Moves.Phases = table.freeze({
	Charge = "Charge",
	Startup = "Startup",
	Active = "Active",
	Recovery = "Recovery",
})

-- Sortes d'impulsion de direction (Types.Tap)
Moves.TapKinds = table.freeze({
	Side = "Side",
	Up = "Up",
	Down = "Down",
})

-- Smash donné au sol par chaque sorte d'impulsion
Moves.SMASH_OF_TAP = table.freeze({
	Side = Slots.SmashForward,
	Up = Slots.SmashUp,
	Down = Slots.SmashDown,
})

-- Emplacements des coups chargeables : les smashes, et eux seuls
Moves.CHARGEABLE = table.freeze({
	[Slots.SmashForward] = true,
	[Slots.SmashUp] = true,
	[Slots.SmashDown] = true,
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
	Ledge = table.freeze({
		Slots.LedgeAttack,
	}),
	Down = table.freeze({
		Slots.GetUpAttack,
	}),
})

-- Ordre des catégories, puis tous les emplacements à plat dans cet ordre, et la catégorie de chacun
Moves.CATEGORY_ORDER = table.freeze({
	Moves.Categories.Ground,
	Moves.Categories.Air,
	Moves.Categories.Special,
	Moves.Categories.Defense,
	Moves.Categories.Ledge,
	Moves.Categories.Down,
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

-- Projections : la cible tenue est projetée sans zone, au tick qui suit la préparation (issue #30)
Moves.THROWS = table.freeze({
	[Slots.ThrowForward] = true,
	[Slots.ThrowBack] = true,
})

-- Emplacements qu'un kit doit remplir aujourd'hui : les attaques au sol (dash attack et smashes compris, issue #28)
-- et aériennes, les trois spéciaux (issue #29), la roulade, la saisie et les deux projections (issue #30). Le bouclier (`Shield`) n'est pas un coup du kit : c'est une action commune du
-- moteur (Shared.Combat.Fighter, réglages dans Shared.ShieldConfig), comme l'esquive aérienne
-- (Shared.DefenseConfig), qui n'a pas d'emplacement. L'attaque de remontée (issue #22) est exigée : chaque
-- personnage peut s'accrocher au rebord. L'attaque de relevé (issue #103) aussi : chacun peut être mis à terre.
Moves.REQUIRED = table.freeze({
	Slots.GroundNeutral,
	Slots.TiltForward,
	Slots.TiltUp,
	Slots.TiltDown,
	Slots.DashAttack,
	Slots.SmashForward,
	Slots.SmashUp,
	Slots.SmashDown,
	Slots.AirNeutral,
	Slots.AirForward,
	Slots.AirBack,
	Slots.AirUp,
	Slots.AirDown,
	Slots.SpecialNeutral,
	Slots.SpecialUp,
	Slots.SpecialDown,
	Slots.DodgeRoll,
	Slots.Grab,
	Slots.ThrowForward,
	Slots.ThrowBack,
	Slots.LedgeAttack,
	Slots.GetUpAttack,
})

-- Cette méthode permet de savoir si un coup frappe avec ses zones lorsqu'on cherche des cibles ou qu'on le mesure :
-- il a de quoi infliger et au moins une zone (pas la roulade, la saisie ni un objet lancé ; une projection dont la cible en
-- frappe d'autres, si).
function Moves.strikes(move: Move): boolean
	return move.hit ~= nil and #move.hitboxes > 0
end

-- Cette méthode permet de donner la durée totale d'un coup en ticks lorsqu'on déroule ou valide ce coup ;
-- `charge` : ticks de charge de cette fois-ci (0 par défaut), qui précèdent la préparation.
function Moves.duration(move: Move, charge: number?): number
	return (charge or 0) + move.startup + move.active + move.recovery
end

-- Cette méthode permet de savoir dans quelle phase se trouve un coup lorsque son tick est connu (1 = premier
-- tick, charge comprise) ; `charge` : ticks de charge, ceux déjà faits pendant qu'elle dure. Retourne nil avant le
-- début ou après la fin.
function Moves.phase(move: Move, tick: number, charge: number?): string?
	local charged = charge or 0
	if tick < 1 or tick > Moves.duration(move, charged) then
		return nil
	elseif tick <= charged then
		return Moves.Phases.Charge
	end
	local own = tick - charged
	if own <= move.startup then
		return Moves.Phases.Startup
	elseif own <= move.startup + move.active then
		return Moves.Phases.Active
	end
	return Moves.Phases.Recovery
end

-- Cette méthode permet de donner les ticks (premier et dernier) pendant lesquels une zone touche lorsqu'on déroule
-- un coup : ceux de la zone si elle les précise, sinon toute la fenêtre active, décalés de la charge (`charge`
-- ticks, 0 par défaut).
function Moves.window(move: Move, hitbox: Hitbox, charge: number?): (number, number)
	local offset = charge or 0
	return (hitbox.from or (move.startup + 1)) + offset, (hitbox.to or (move.startup + move.active)) + offset
end

-- Cette méthode permet de donner le tick où la première zone d'un coup apparaît (charge comprise) lorsque le serveur lit son
-- usure ; infini s'il n'a pas de zone.
function Moves.strikesFrom(move: Move, charge: number?): number
	local first = math.huge
	for _, hitbox in move.hitboxes do
		first = math.min(first, (Moves.window(move, hitbox, charge)))
	end
	return first
end

-- Cette méthode permet de lister les zones qui touchent à un tick donné du coup (charge comprise, `charge` ticks)
-- lorsqu'on cherche des cibles ; retourne leurs index dans move.hitboxes, dans l'ordre de priorité.
function Moves.activeHitboxes(move: Move, tick: number, charge: number?): { number }
	local indexes = {}
	for index, hitbox in move.hitboxes do
		local from, to = Moves.window(move, hitbox, charge)
		if tick >= from and tick <= to then
			table.insert(indexes, index)
		end
	end
	return indexes
end

-- Cette méthode permet de donner ce qu'inflige une zone lorsqu'elle touche : son propre coup si elle en porte un,
-- sinon celui du coup.
function Moves.hitOf(move: Move, hitbox: Hitbox): Types.Hit
	return (hitbox.hit or move.hit) :: Types.Hit
end

-- Cette méthode permet de donner le multiplicateur de dégâts d'une charge lorsqu'un smash touche : 1 sans charge,
-- CombatConfig.SMASH_CHARGE_MAX_DAMAGE_SCALE à charge pleine, linéaire entre les deux ; la charge est bornée. Toujours 1 quand la charge
-- est retirée (plafond à 0).
function Moves.chargeScale(charge: number): number
	local maximum = CombatConfig.SMASH_CHARGE_MAX_TICKS
	local ratio = if maximum > 0 then math.clamp(charge, 0, maximum) / maximum else 0
	return 1 + (CombatConfig.SMASH_CHARGE_MAX_DAMAGE_SCALE - 1) * ratio
end

-- Cette méthode permet de donner ce qu'inflige un coup chargé lorsqu'il touche : seuls les dégâts sont multipliés,
-- l'éjection en découle par la formule (pourcentage plus haut), sans second facteur. Sans charge, le coup tel quel.
function Moves.chargedHit(hit: Types.Hit, charge: number?): Types.Hit
	if not charge or charge <= 0 then
		return hit
	end
	local charged = table.clone(hit)
	charged.damage = hit.damage * Moves.chargeScale(charge)
	return charged
end

-- Cette méthode permet de savoir si un coup déjà lancé peut être remplacé par un autre lorsqu'une impulsion de
-- direction arrive juste après l'attaque : le Direct, tout juste parti et qui n'a rien touché, devient le smash de cette direction ;
-- le spécial neutre devient le spécial haut ou bas (issue #29 : au clavier, haut est aussi le saut).
function Moves.canUpgrade(fromSlot: string, toSlot: string): boolean
	if fromSlot == Slots.SpecialNeutral then
		return toSlot == Slots.SpecialUp or toSlot == Slots.SpecialDown
	end
	return fromSlot == Slots.GroundNeutral and Moves.CHARGEABLE[toSlot] == true
end

-- Cette méthode permet de donner la récupération (ticks) que coûte un atterrissage au tick `tick` d'un coup
-- lorsqu'il l'interrompt : celle du coup pendant sa fenêtre (toujours, s'il n'en a pas), rien en dehors.
function Moves.landingLagAt(move: Move, tick: number): number
	local window = move.landingWindow
	if window and (tick < window.from or tick > window.to) then
		return 0
	end
	return move.landingLag or 0
end

-- Cette méthode permet de donner le temps minimal (ticks) avant le coup suivant lorsque le serveur valide un
-- enchaînement : la durée du coup (charge comprise, `charge` ticks). Un coup aérien que l'atterrissage écourte est
-- jugé sur sa fin annoncée (HitValidation.landingEnd).
function Moves.minimumInterval(move: Move, charge: number?): number
	local duration = Moves.duration(move, charge)
	if move.anywhere and move.landingLag then
		-- Spécial arrêté par l'atterrissage (spécial haut sur une plateforme) : sa récupération au sol
		return math.min(duration, move.landingLag)
	end
	return duration
end

-- Cette méthode permet de donner le groupe d'une zone lorsqu'on retient les cibles déjà touchées : une cible n'est
-- touchée qu'une fois par groupe (coups multiples), 1 par défaut.
function Moves.groupOf(hitbox: Hitbox): number
	return hitbox.group or 1
end

-- Cette méthode permet de savoir si un coup peut toucher plusieurs fois la même cible lorsqu'on suit ses pauses (coup multiple).
function Moves.isMultiple(move: Move): boolean
	for _, hitbox in move.hitboxes do
		if Moves.groupOf(hitbox) ~= Moves.groupOf(move.hitboxes[1]) then
			return true
		end
	end
	return false
end

-- Cette méthode permet de trouver le segment de déplacement imposé d'un coup à un tick donné (charge non comprise)
-- lorsque son auteur avance d'un tick ; nil s'il n'y en a pas.
function Moves.motionAt(move: Move, tick: number): Types.Motion?
	local motion = move.motion
	if not motion then
		return nil
	end
	for _, segment in motion do
		if tick >= segment.from and tick <= segment.to then
			return segment
		end
	end
	return nil
end

-- Cette méthode permet de donner où un coup a mené son auteur depuis son départ (studs, vers son regard) au tick `tick` (charge non
-- comprise) lorsqu'on compare sa place à celle que voit le serveur.
function Moves.advance(move: Move, tick: number): number
	local total = 0
	for _, segment in move.motion or {} :: { Types.Motion } do
		local ticks = math.floor(math.min(segment.to, tick)) - segment.from + 1
		if ticks > 0 then
			total += (segment.vx or 0) * ticks * MovementConfig.TICK_DURATION
		end
	end
	return total
end

-- Cette méthode permet de choisir le spécial et le sens du regard lorsque la touche spéciale est pressée, au sol
-- comme en l'air : haut tenu le spécial haut, bas tenu le spécial bas, sinon le spécial neutre. Il n'y a pas de
-- spécial latéral : une direction de côté tourne le combattant vers elle (neutre et haut), le spécial neutre part
-- donc dans la direction tenue.
function Moves.selectSpecial(moveX: number, up: boolean, down: boolean, facing: number): (string, number)
	local direction = if moveX > 0 then 1 elseif moveX < 0 then -1 else 0
	local turned = if direction ~= 0 then direction else facing
	if up then
		return Slots.SpecialUp, turned
	elseif down then
		return Slots.SpecialDown, facing
	end
	return Slots.SpecialNeutral, turned
end

-- Cette méthode permet de choisir le coup et le sens du regard lorsque l'attaque est pressée : au sol ou en l'air,
-- haut et bas l'emportent sur la direction horizontale. En l'air le regard ne change pas : direction devant soi le coup
-- avant, dans le dos le coup arrière, quelle que soit la durée d'appui.
-- `running` : départ ou course en cours, c'est toujours la dash attack. `tap` :
-- impulsion de direction faite avec l'attaque (dans la fenêtre du smash) ; au sol elle donne le smash de sa
-- direction, quelles que soient les directions tenues ; en l'air, celle du stick d'attaque dirige le coup aérien.
-- Les spéciaux ont leur bouton (Moves.selectSpecial).
function Moves.select(
	grounded: boolean,
	moveX: number,
	up: boolean,
	down: boolean,
	facing: number,
	running: boolean?,
	tap: Types.Tap?
): (string, number)
	if running and grounded then
		return Slots.DashAttack, facing
	elseif tap and grounded then
		local slot = Moves.SMASH_OF_TAP[tap.kind]
		return slot, if tap.kind == Moves.TapKinds.Side then tap.sign else facing
	elseif tap and tap.aim then
		-- Stick d'attaque en l'air : il dirige le coup sans retourner le combattant
		moveX = if tap.kind == Moves.TapKinds.Side then tap.sign else 0
		up = tap.kind == Moves.TapKinds.Up
		down = tap.kind == Moves.TapKinds.Down
	end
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
	end
	return Slots.AirForward, facing
end

-- Cette méthode permet de noter les incohérences de ce qu'inflige un coup lorsqu'un kit est contrôlé.
local function validateHit(problems: { string }, name: string, hit: Types.Hit)
	if hit.damage < 0 or (hit.shieldDamage or 0) < 0 then
		table.insert(problems, name .. " : dégâts négatifs")
	end
	local push = hit.push
	if push.angle ~= EjectionConfig.AUTO_ANGLE and math.abs(push.angle) > 180 then
		table.insert(problems, name .. " : angle hors de -180 à 180 degrés")
	end
	if push.growth < 0 or push.base < 0 or (push.fixed or 0) < 0 then
		table.insert(problems, name .. " : éjection négative")
	end
end

-- Cette méthode permet de noter les incohérences d'une zone (forme, taille, fenêtre) lorsqu'un kit est contrôlé.
local function validateHitbox(problems: { string }, name: string, move: Move, hitbox: Hitbox)
	if hitbox.shape == "circle" or hitbox.shape == "cube" then
		if not hitbox.radius or hitbox.radius <= 0 then
			table.insert(problems, name .. " : cube ou cercle sans rayon")
		end
	elseif hitbox.shape == "box" then
		if not hitbox.halfWidth or not hitbox.halfHeight or hitbox.halfWidth <= 0 or hitbox.halfHeight <= 0 then
			table.insert(problems, name .. " : boîte sans demi-largeur ou demi-hauteur")
		end
	else
		table.insert(problems, name .. " : forme inconnue " .. tostring(hitbox.shape))
	end
	local from, to = Moves.window(move, hitbox)
	if hitbox.limb and (not hitbox.path or #hitbox.path ~= to - from + 1) then
		table.insert(problems, name .. " : zone sur un membre sans place à chaque tick (LimbZones.settle)")
	end
	if Moves.THROWS[move.id] then
		-- Le corps de la cible frappe avant qu'elle parte
		if from > to or from < 1 or to > move.startup or not hitbox.hit then
			table.insert(problems, name .. " : le corps lancé frappe avant son départ, avec son propre coup")
		end
	elseif from > to or from <= move.startup or to > move.startup + move.active then
		table.insert(problems, name .. " : fenêtre hors de la fenêtre active du coup")
	end
	if hitbox.hit then
		validateHit(problems, name, hitbox.hit)
	end
	if hitbox.group and (hitbox.group < 1 or hitbox.group ~= math.floor(hitbox.group)) then
		table.insert(problems, name .. " : groupe de coups multiples invalide")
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

-- Cette méthode permet de noter les incohérences d'une suite de poses clés lorsqu'un kit est contrôlé : ticks croissants et
-- dans la durée prévue, clés et arrivées connues.
local function validateKeys(problems: { string }, name: string, keys: { Types.PoseKey }, last: number)
	local previous = -math.huge
	for _, key in keys do
		if key.at < 0 or key.at > last or key.at <= previous then
			table.insert(
				problems,
				string.format("%s : pose clé au tick %g hors de l'ordre ou de la durée", name, key.at)
			)
		end
		previous = key.at
		if key.ease and not MoveAnimation.EASES[key.ease] then
			table.insert(problems, name .. " : arrivée inconnue " .. key.ease)
		end
		for channel in key.pose do
			if not BodyPose.CHANNELS[channel] then
				table.insert(problems, name .. " : clé de pose inconnue " .. tostring(channel))
			end
		end
	end
	if #keys == 0 then
		table.insert(problems, name .. " : aucune pose clé")
	end
end

-- Cette méthode permet de noter les incohérences d'un geste (jambes, poses clés, boucle, geste de la cible) lorsqu'un kit ou un
-- personnage est contrôlé. `last` : dernier tick permis.
local function validateGesture(problems: { string }, name: string, animation: Types.MoveAnimation, last: number)
	if animation.legs ~= BodyPose.Legs.Ground and animation.legs ~= BodyPose.Legs.Air then
		table.insert(problems, name .. " : jambes inconnues " .. tostring(animation.legs))
	end
	local contact = animation.contact
	if contact and contact ~= MoveAnimation.Contacts.Clear and contact ~= MoveAnimation.Contacts.Laid then
		table.insert(problems, name .. " : contact inconnu " .. contact)
	end
	validateKeys(problems, name .. " animation", animation.keys, last)
	local keys = animation.keys
	if animation.loop and #keys > 0 and (animation.loop < 0 or animation.loop >= keys[#keys].at) then
		table.insert(problems, name .. " : boucle hors de ses poses clés")
	end
	if animation.victim then
		validateGesture(problems, name .. " cible", animation.victim, last)
	end
end

-- Cette méthode permet de lister les incohérences des gestes d'états d'un personnage lorsqu'on le contrôle : comme ceux d'un
-- coup, sans durée imposée ni charge.
function Moves.validateGestures(animations: { [string]: Types.MoveAnimation }): { string }
	local problems = {}
	for state, animation in animations do
		validateGesture(problems, state, animation, math.huge)
		if animation.charge then
			table.insert(problems, state .. " : un état ne se charge pas")
		end
		for index, case in animation.cases or {} :: { Types.GestureCase } do
			local name = string.format("%s variante %d", state, index)
			validateGesture(problems, name, case.animation, math.huge)
			if case.animation.cases then
				table.insert(problems, name .. " : variante dans une variante")
			end
			for _, need in case.needs do
				if not MoveAnimation.FLAGS[need] then
					table.insert(problems, name .. " : circonstance inconnue " .. need)
				end
			end
		end
	end
	return problems
end

-- Cette méthode permet de noter les incohérences du rendu d'un coup lorsqu'un kit est contrôlé : une animation ou une pose
-- provisoire, et de quoi montrer la charge d'un coup chargeable, et de lui seul.
local function validateRender(problems: { string }, name: string, move: Move)
	local animation = move.animation
	local charge = if animation then animation.charge else move.chargePose
	if (charge ~= nil) ~= (move.chargeable == true) then
		table.insert(problems, name .. " : pose de charge attendue pour un coup chargeable, et pour lui seul")
	end
	if animation then
		validateGesture(problems, name, animation, Moves.duration(move))
		for index, case in animation.cases or {} :: { Types.GestureCase } do
			local caseName = string.format("%s variante %d", name, index)
			if case.animation.charge or case.animation.cases then
				table.insert(problems, caseName .. " : ni charge ni variante attendue")
			end
			validateGesture(problems, caseName, case.animation, Moves.duration(move))
			for _, need in case.needs do
				if not MoveAnimation.FLAGS[need] then
					table.insert(problems, caseName .. " : circonstance inconnue " .. need)
				end
				if need == "air" and not move.anywhere then
					table.insert(problems, caseName .. " : en l'air, réservée à un coup utilisable partout")
				end
			end
		end
		-- Charge retirée (plafond à 0) : ses poses restent dans le kit, sans servir
		if animation.charge and CombatConfig.SMASH_CHARGE_MAX_TICKS > 0 then
			validateKeys(problems, name .. " charge", animation.charge, CombatConfig.SMASH_CHARGE_MAX_TICKS)
		end
	elseif move.pose then
		validatePose(problems, name, move.pose)
		if move.chargePose then
			validatePose(problems, name .. " charge", move.chargePose)
		end
	else
		table.insert(problems, name .. " : ni animation ni pose")
	end
end

-- Cette méthode permet de noter les incohérences des propriétés des spéciaux (déplacement imposé, redescente
-- flottante, objet lancé et son explosion) lorsqu'un kit est contrôlé : segments dans la durée du coup, redescente
-- qui flotte vraiment, objet qui part pendant le coup, explosion qui a une zone et de quoi infliger.
local function validateSpecial(problems: { string }, name: string, move: Move)
	local duration = Moves.duration(move)
	local motion: { Types.Motion } = move.motion or {}
	for index, segment in motion do
		if segment.from < 1 or segment.from > segment.to or segment.to > duration then
			table.insert(problems, string.format("%s segment %d : hors de la durée du coup", name, index))
		end
		if segment.drift and (segment.drift < 0 or (segment.driftAcceleration or 0) <= 0) then
			table.insert(problems, string.format("%s segment %d : dérive sans accélération", name, index))
		end
	end
	local float = move.float
	if float and (float.gravityScale <= 0 or float.maxFallSpeed <= 0 or float.driftScale < 0) then
		table.insert(problems, name .. " : redescente flottante invalide")
	end
	local projectile = move.projectile
	if projectile then
		if projectile.spawnTick < 1 or projectile.spawnTick > duration then
			table.insert(problems, name .. " : l'objet part hors de la durée du coup")
		end
		if projectile.halfWidth <= 0 or projectile.halfHeight <= 0 or projectile.lifetime < 1 then
			table.insert(problems, name .. " : objet sans taille ou sans durée de vie")
		end
		if projectile.contact and projectile.ignoresClash then
			table.insert(problems, name .. " : un objet qui finit au contact se croise")
		end
		local explosion = projectile.explosion
		if not explosion or explosion.radius <= 0 then
			table.insert(problems, name .. " : objet sans explosion")
		else
			validateHit(problems, name .. " explosion", explosion.hit)
		end
	end
end

-- Cette méthode permet de noter les incohérences d'un contre lorsqu'un kit est contrôlé : il encaisse sans frapper ni se
-- déplacer, rend au moins ce qu'il reçoit entre deux bornes, ralentit la chute sans l'annuler, et sa riposte est un coup
-- ordinaire qui frappe.
local function validateCounter(problems: { string }, name: string, slot: string, move: Move)
	local counter = move.counter :: Types.CounterDef
	if Moves.CATEGORY_OF[slot] ~= Moves.Categories.Special then
		table.insert(problems, name .. " : contre réservé aux spéciaux")
	end
	if move.hit or #move.hitboxes > 0 or move.projectile or move.motion or move.helpless then
		table.insert(problems, name .. " : un contre n'a ni coup, ni zone, ni objet, ni déplacement")
	end
	if counter.damageScale < 1 or counter.minDamage < 0 or counter.maxDamage < counter.minDamage then
		table.insert(problems, name .. " : dégâts rendus invalides")
	end
	local air = counter.air
	if air.gravityScale <= 0 or air.gravityScale > 1 or air.maxFallSpeed <= 0 or air.brake < 0 then
		table.insert(problems, name .. " : ralentissement en l'air invalide")
	end
	local riposte = counter.riposte
	local riposteName = name .. " riposte"
	if riposte.id ~= slot or riposte.counter or riposte.projectile or riposte.chargeable or riposte.motion then
		table.insert(problems, riposteName .. " : attendue comme un coup simple du même emplacement")
	end
	if riposte.air or riposte.anywhere ~= move.anywhere then
		table.insert(problems, riposteName .. " : utilisable là où l'est le contre")
	end
	if riposte.startup < 1 or riposte.active < 1 or riposte.recovery < 0 then
		table.insert(problems, riposteName .. " : durées invalides")
	end
	if not Moves.strikes(riposte) then
		table.insert(problems, riposteName .. " : elle ne frappe pas")
	else
		validateHit(problems, riposteName, riposte.hit :: Types.Hit)
	end
	for index, hitbox in riposte.hitboxes do
		validateHitbox(problems, string.format("%s zone %d", riposteName, index), riposte, hitbox)
	end
	validatePose(problems, riposteName, riposte.pose)
end

-- Cette méthode permet de noter ce qui manque ou est de trop à un coup selon son emplacement lorsqu'un kit est
-- contrôlé : un coup frappe (de quoi infliger, au moins une zone), la roulade se déplace sans frapper, la saisie
-- attrape avec sa zone et porte son petit coup, une projection inflige à sa cible sans zone, un contre rend ce qu'il reçoit.
local function validateShape(problems: { string }, name: string, slot: string, move: Move)
	local zones = #move.hitboxes
	if slot == Slots.DodgeRoll then
		if move.hit or zones > 0 then
			table.insert(problems, name .. " : la roulade ne frappe pas (ni coup ni zone)")
		end
		if not move.travel or move.travel < 0 then
			table.insert(problems, name .. " : distance de la roulade manquante ou négative")
		end
	elseif slot == Slots.Grab then
		if move.hit then
			table.insert(problems, name .. " : la saisie n'inflige rien elle-même")
		end
		if zones == 0 then
			table.insert(problems, name .. " : aucune zone de saisie")
		end
		if not move.holdDistance or move.holdDistance <= 0 then
			table.insert(problems, name .. " : distance de maintien manquante")
		end
		local pummel = move.pummel
		if not pummel then
			table.insert(problems, name .. " : petit coup du maintien manquant")
		else
			if pummel.startup < 1 or pummel.active < 1 or pummel.recovery < 0 then
				table.insert(problems, name .. " : durées du petit coup invalides")
			end
			if pummel.damage < 0 or pummel.hitlag < 0 then
				table.insert(problems, name .. " : petit coup négatif")
			end
			validatePose(problems, name .. " petit coup", pummel.pose)
			if pummel.animation then
				local length = pummel.startup + pummel.active + pummel.recovery
				validateGesture(problems, name .. " petit coup", pummel.animation, length)
			end
		end
	elseif Moves.THROWS[slot] then
		if not move.hit then
			table.insert(problems, name .. " : la projection n'inflige rien")
		end
	elseif move.counter then
		validateCounter(problems, name, slot, move)
	elseif move.projectile then
		-- Objet lancé : c'est son explosion qui inflige, pas le coup
		if move.hit or zones > 0 then
			table.insert(problems, name .. " : un coup qui lance un objet n'a ni coup ni zone")
		end
	else
		if not move.hit then
			table.insert(problems, name .. " : le coup n'inflige rien")
		end
		if zones == 0 then
			table.insert(problems, name .. " : aucune zone")
		end
	end
	if slot ~= Slots.Grab and (move.pummel or move.holdDistance) then
		table.insert(problems, name .. " : maintien réservé à la saisie")
	end
	if slot ~= Slots.DodgeRoll and move.travel then
		table.insert(problems, name .. " : distance réservée à la roulade")
	end
	local window = move.intangible
	if window and not Moves.THROWS[slot] then
		table.insert(problems, name .. " : intangibilité réservée aux projections")
	elseif window and (window.from < 1 or window.to < window.from or window.to > Moves.duration(move)) then
		table.insert(problems, name .. " : intangibilité hors du coup")
	end
	if move.steady and (move.air or not Moves.strikes(move)) then
		table.insert(problems, name .. " : « sans recul » réservé à un coup au sol qui frappe")
	end
	-- Au sol comme en l'air : réservé aux spéciaux (les autres emplacements disent par leur nom où ils servent)
	if move.anywhere and Moves.CATEGORY_OF[slot] ~= Moves.Categories.Special then
		table.insert(problems, name .. " : au sol comme en l'air réservé aux spéciaux")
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
		if (move.chargeable == true) ~= (Moves.CHARGEABLE[key] == true) then
			table.insert(problems, name .. " : chargeable ne correspond pas à l'emplacement (les smashes, eux seuls)")
		end
		if move.air and (move.landingLag or 0) < 0 then
			table.insert(problems, name .. " : récupération d'atterrissage négative")
		end
		local window = move.landingWindow
		if (move.air and (move.landingLag or 0) > 0) ~= (window ~= nil) then
			table.insert(
				problems,
				name .. " : fenêtre d'atterrissage absente ou inutile (coups aériens qui récupèrent)"
			)
		elseif window and (window.from < 1 or window.to < window.from or window.to > Moves.duration(move)) then
			table.insert(problems, name .. " : fenêtre d'atterrissage hors du coup")
		end
		validateShape(problems, name, key, move)
		validateSpecial(problems, name, move)
		if move.hit then
			validateHit(problems, name, move.hit)
		end
		for index, hitbox in move.hitboxes do
			validateHitbox(problems, string.format("%s zone %d", name, index), move, hitbox)
		end
		validateRender(problems, name, move)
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
