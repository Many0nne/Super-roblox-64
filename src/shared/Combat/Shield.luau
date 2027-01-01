-- Bouclier en fonctions pures : coup bloqué (usure, recul, figement, casse), usure et recharge, bulle et ce qu'elle arrête, casse,
-- et réserve tenue par le serveur à partir des annonces d'un client (Guard). Une seule règle pour le client, le serveur, les
-- objets et l'affichage. La simulation tick par tick du combattant qui tient son bouclier est dans Shared.Combat.Fighter. Voir
-- docs/combat.md, « Bouclier ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterTypes = require(ReplicatedStorage.Shared.Characters.Types)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local DownConfig = require(ReplicatedStorage.Shared.DownConfig)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Knockback = require(ReplicatedStorage.Shared.Combat.Knockback)
local Movement = require(ReplicatedStorage.Shared.Movement)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local MovementConfig = require(ReplicatedStorage.Shared.MovementConfig)
local ShieldConfig = require(ReplicatedStorage.Shared.ShieldConfig)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

type Stats = Types.ShieldStats
type HurtRect = Types.HurtRect

-- Réserve d'un combattant vue par le serveur. Heures en ticks (horloge du serveur × TICK_RATE) : `at` dernière mise à jour ; `held` :
-- ticks d'usure depuis la levée ; `rest` : ticks de recharge déjà faits vers le prochain point ; `frozenUntil` : fin du figement
-- d'un coup bloqué, pendant lequel rien ne s'use ; `struckAt` : ce coup ; `crossed` : son client avait déjà lâché le bouclier quand il
-- l'a appris ; `emptyAt` : réserve vidée en le tenant, à cette heure-là ; `stunnedUntil` : fin d'une éjection reçue. Casse :
-- `brokenUntil` sa fin, `dizzyFrom` quand il est relevé et sonné, `landAt` quand il touche le sol, `mashes` appuis comptés,
-- `trusted` : le serveur y croit, il est donc intangible jusqu'à `dizzyFrom`
export type Guard = {
	reserve: number,
	up: boolean,
	at: number,
	held: number,
	rest: number,
	frozenUntil: number,
	struckAt: number,
	crossed: boolean,
	emptyAt: number?,
	stunnedUntil: number,
	brokenUntil: number,
	dizzyFrom: number,
	landAt: number,
	mashes: number,
	trusted: boolean,
}

local Shield = {}

-- Ce que devient un coup qui vise un combattant : arrêté par la bulle, ou il touche ce qui en dépasse
Shield.Outcomes = table.freeze({ Blocked = "blocked", Struck = "struck" })
local Outcomes = Shield.Outcomes

-- Cette méthode permet de donner combien de ticks un combattant reste sonné, une fois relevé d'une casse, lorsque son pourcentage est
-- connu : plus il est abîmé, moins cela dure.
function Shield.dizzyTicks(percent: number, stats: Stats): number
	return math.max(stats.dizzyBase - math.floor(percent), 0) + stats.dizzyMin
end

-- Cette méthode permet de calculer ce que fait un coup qui frappe un bouclier lorsque le serveur le résout : la réserve perd ses
-- dégâts et ce qu'il a en plus contre un bouclier ; le défenseur recule à l'opposé de l'attaquant (`side` : côté où il se
-- trouve, 1 vers +X), figé. Réserve à zéro : il casse, et `stun` dit combien de temps il sera sonné (`percent` : le sien).
function Shield.block(
	hit: Types.Hit,
	reserve: number,
	side: number,
	tuning: Types.Tuning,
	percent: number?
): Types.Block
	local stats = tuning.shield
	local after = reserve - (hit.damage + (hit.shieldDamage or 0))
	local hitlag = Knockback.hitlag(hit.damage, tuning)
	if after <= 0 then
		local stun = Shield.dizzyTicks(percent or 0, stats)
		return { vx = 0, stun = stun, hitlag = hitlag, shield = stats.breakReserve, broken = true }
	end
	local frozen = stats.stunBase + stats.stunPerDamage * hit.damage
	return {
		vx = side * stats.pushPerTick * frozen,
		stun = math.ceil(frozen - 1e-6),
		hitlag = hitlag,
		shield = after,
		broken = false,
	}
end

-- Cette méthode permet d'user une réserve lorsqu'elle est tenue `ticks` ticks de plus (`held` : ceux déjà tenus depuis la levée) : un
-- point tous les drainTicks. Retourne la réserve et les ticks tenus.
function Shield.drain(reserve: number, held: number, ticks: number, stats: Stats): (number, number)
	local total = held + ticks
	return reserve - (math.floor(total / stats.drainTicks) - math.floor(held / stats.drainTicks)), total
end

-- Cette méthode permet de recharger une réserve lorsque le bouclier est baissé depuis `ticks` ticks de plus (`rest` : ceux déjà faits
-- vers le prochain point) : un point tous les regenTicks. Retourne la réserve et le reste.
function Shield.regen(reserve: number, rest: number, ticks: number, stats: Stats): (number, number)
	if reserve >= stats.max then
		return stats.max, rest
	end
	local total = rest + ticks
	local filled = reserve + math.floor(total / stats.regenTicks)
	if filled >= stats.max then
		return stats.max, 0
	end
	return filled, total % stats.regenTicks
end

-- Cette méthode permet de donner la part de réserve restante (0 à 1) lorsqu'on dessine la bulle.
function Shield.fraction(reserve: number, stats: Stats): number
	return math.clamp(reserve / stats.max, 0, 1)
end

-- Cette méthode permet de donner le rayon de la bulle (studs) lorsqu'on la place : il suit la réserve.
function Shield.radius(reserve: number, stats: Stats): number
	local bubble = ShieldConfig.BUBBLE
	return bubble.radius * (bubble.fixed + bubble.scaled * Shield.fraction(reserve, stats))
end

-- Cette méthode permet de placer la bulle d'un combattant lorsque ses pieds, son regard (1 ou -1) et sa réserve sont connus.
function Shield.bubble(x: number, y: number, facing: number, reserve: number, stats: Stats): Hitboxes.Shape
	local bubble = ShieldConfig.BUBBLE
	return {
		shape = "circle",
		x = x + (if facing < 0 then -bubble.forward else bubble.forward),
		y = y + bubble.height,
		radius = Shield.radius(reserve, stats),
		halfWidth = 0,
		halfHeight = 0,
	}
end

-- Cette méthode permet de donner la bulle comme une boîte autour des pieds (`x`, `y`) lorsqu'on juge une portée ou qu'on place l'éclat
-- d'un coup arrêté par elle.
function Shield.boxOf(bubble: Hitboxes.Shape, x: number, y: number): Types.Hurtbox
	local bounds = Hitboxes.bounds(bubble)
	return { left = bounds.left - x, right = bounds.right - x, bottom = bounds.bottom - y, height = bounds.top - y }
end

-- Cette méthode permet de savoir si une zone touche la bulle lorsqu'un coup vise un bouclier levé. La zone d'un membre y est une boule de son
-- rayon, pas un cube : là-bas, seules les boîtes du corps se testent en cube.
local function reaches(shape: Hitboxes.Shape, bubble: Hitboxes.Shape): boolean
	if shape.shape == Hitboxes.BOX then
		return Hitboxes.overlaps(bubble, Hitboxes.bounds(shape))
	end
	local reach = shape.radius + bubble.radius
	return (shape.x - bubble.x) ^ 2 + (shape.y - bubble.y) ^ 2 <= reach * reach
end

-- Cette méthode permet de dire ce que deviennent des zones actives lorsqu'elles visent un combattant : si l'une d'elles touche sa bulle,
-- tout le coup est bloqué ; sinon il touche s'il atteint ce qui en dépasse (`rects`). Sans bulle, le corps seul compte.
-- Retourne le résultat et le rang de la zone, ou nil. `margin` agrandit la bulle.
function Shield.judge(
	shapes: { Hitboxes.Shape },
	rects: { HurtRect },
	bubble: Hitboxes.Shape?,
	margin: number?
): (string?, number?)
	if bubble then
		local grown = table.clone(bubble)
		grown.radius += margin or 0
		for index, shape in shapes do
			if reaches(shape, grown) then
				return Outcomes.Blocked, index
			end
		end
	end
	for index, shape in shapes do
		if Hitboxes.struck(shape, rects) then
			return Outcomes.Struck, index
		end
	end
	return nil, nil
end

-- Cette méthode permet de savoir si un coup perce un bouclier levé lorsque le serveur le juge : il atteint ce qui dépasse sans qu'aucune
-- zone ne touche la bulle, un peu agrandie. Le doute profite au bouclier.
function Shield.pierces(shapes: { Hitboxes.Shape }, rects: { HurtRect }, bubble: Hitboxes.Shape): boolean
	return Shield.judge(shapes, rects, bubble, ShieldConfig.PIERCE_MARGIN) == Outcomes.Struck
end

-- Coup porté que le serveur juge contre un bouclier : où son auteur se voyait à ce tick (pieds), son regard, la zone annoncée, le tick
-- annoncé (1 : le premier) et celui de l'horloge du serveur ; `onGround` : il frappait au sol
export type Blow = {
	move: Types.Move,
	hitbox: number,
	tick: unknown,
	clock: number,
	x: number,
	y: number,
	facing: number,
	onGround: boolean,
}

-- Cette méthode permet de savoir si un coup annoncé perce un bouclier levé lorsque le serveur le juge. Ses zones suivent un membre : elles sont
-- placées au tick annoncé, ramené à la tolérance d'un coup porté autour de l'horloge du serveur. Au sol, son auteur ne va qu'où son coup
-- le mène : si une de ses zones avait touché la bulle à un tick d'avant, il aurait été bloqué là, il l'est donc.
function Shield.isPierced(blow: Blow, rects: { HurtRect }, bubble: Hitboxes.Shape): boolean
	local move, hitbox = blow.move, blow.move.hitboxes[blow.hitbox]
	local group = Moves.groupOf(hitbox)
	local from, to = Moves.window(move, hitbox)
	local tolerance = CombatConfig.WINDOW_TOLERANCE_TICKS
	local claimed = blow.tick
	local seen = if type(claimed) == "number" and claimed == claimed then claimed else blow.clock
	seen = math.clamp(seen, blow.clock - tolerance, blow.clock + tolerance)
	local tick = math.floor(math.clamp(seen, from, to))
	-- Cette méthode permet de placer les zones du même groupe à un tick du coup.
	local function zonesAt(at: number): { Hitboxes.Shape }
		local shapes = {}
		local x = blow.x - blow.facing * (Moves.advance(move, tick) - Moves.advance(move, at))
		for _, index in Moves.activeHitboxes(move, at) do
			if Moves.groupOf(move.hitboxes[index]) == group then
				table.insert(shapes, Hitboxes.place(move.hitboxes[index], x, blow.y, blow.facing, 0, at))
			end
		end
		return shapes
	end
	if not Shield.pierces(zonesAt(tick), rects, bubble) then
		return false
	end
	for before = if blow.onGround then 1 else tick, tick - 1 do
		if Shield.judge(zonesAt(before), {}, bubble, ShieldConfig.PIERCE_MARGIN) then
			return false
		end
	end
	return true
end

-- Cette méthode permet de ramener la place annoncée d'un attaquant par rapport à sa cible (`claimed`) près de ce que voit le serveur
-- lorsqu'il juge si son coup perce : entre la place vue et celle où la suite de son chemin l'a mené, à `slack` studs près.
function Shield.seenOffset(claimed: unknown, seen: number, ahead: number, slack: number): number
	if type(claimed) ~= "number" or claimed ~= claimed then
		return ahead
	end
	return math.clamp(claimed, math.min(seen, ahead) - slack, math.max(seen, ahead) + slack)
end

-- Cette méthode permet de prévoir combien de ticks dure le vol d'une casse lorsque le serveur en tient le déroulé : projeté tout droit,
-- il retombe sur le bloc d'où il part, ou sur une plateforme traversable au-dessus de lui.
function Shield.flightTicks(
	stats: Stats,
	movement: CharacterTypes.MovementStats,
	stage: StageTypes.Stage,
	x: number,
	y: number
): number
	local input = { moveX = 0, run = false, jump = false, down = false, locked = true }
	local body = Movement.launch(Movement.newState(x, y, 1, movement, stage), 0, stats.breakSpeed)
	for tick = 1, 600 do
		body = Movement.step(body, input, movement, stage)
		if body.grounded then
			return tick
		end
	end
	return 600
end

-- Cette méthode permet de créer la réserve vue par le serveur lorsqu'un combattant entre en jeu : pleine, baissée.
function Shield.newGuard(stats: Stats, now: number): Guard
	return {
		reserve = stats.max,
		up = false,
		at = now,
		held = 0,
		rest = 0,
		frozenUntil = -math.huge,
		struckAt = -math.huge,
		crossed = false,
		emptyAt = nil,
		stunnedUntil = -math.huge,
		brokenUntil = -math.huge,
		dizzyFrom = -math.huge,
		landAt = -math.huge,
		mashes = 0,
		trusted = false,
	}
end

-- Cette méthode permet de faire avancer la réserve vue par le serveur jusqu'à l'heure `now` (ticks) lorsqu'une annonce, un coup ou une
-- image arrive : elle s'use levée, sauf pendant un figement, attend cassée et se recharge baissée. Vidée, elle retient quand
-- (`emptyAt`) et reste levée : au serveur de la casser. Retourne un nouvel état.
function Shield.advance(guard: Guard, now: number, stats: Stats): Guard
	local g = table.clone(guard)
	if now <= g.at then
		return g
	end
	local from = g.at
	g.at = now
	if from < g.brokenUntil then
		g.reserve = stats.breakReserve
		g.rest = 0
		if now < g.brokenUntil then
			return g
		end
		from = g.brokenUntil
	end
	if not g.up then
		g.reserve, g.rest = Shield.regen(g.reserve, g.rest, now - from, stats)
	elseif not g.emptyAt then
		from = math.max(from, math.min(g.frozenUntil, now))
		-- Ticks à tenir encore pour perdre le dernier point
		local left = (math.floor(g.held / stats.drainTicks) + math.ceil(g.reserve)) * stats.drainTicks - g.held
		if now - from >= left then
			g.emptyAt = from + left
			g.reserve = 0
		else
			g.reserve, g.held = Shield.drain(g.reserve, g.held, now - from, stats)
		end
	end
	return g
end

-- Cette méthode permet de lever la garde vue par le serveur lorsqu'il accepte l'annonce d'un client : le compte de l'usure repart. À
-- appeler sur une garde avancée. `claimed` : la réserve que dit avoir ce client. Un poste lent recharge la sienne moins vite : la plus
-- basse des deux est retenue, un client modifié n'y gagne rien.
function Shield.raise(guard: Guard, claimed: unknown)
	if not guard.up then
		if type(claimed) == "number" and claimed < guard.reserve then
			guard.reserve = math.max(claimed, 1)
		end
		guard.up = true
		guard.held = 0
		guard.emptyAt = nil
	end
end

-- Cette méthode permet de baisser la garde vue par le serveur lorsqu'elle l'est, ou qu'une autre action la remplace. Vidée à l'instant,
-- il lui reste un point : son client l'a lâchée à temps.
function Shield.lower(guard: Guard)
	guard.up = false
	if guard.emptyAt then
		guard.emptyAt = nil
		guard.reserve = 1
	end
end

-- Cette méthode permet de retenir un coup bloqué dans la garde vue par le serveur lorsqu'il l'applique sans casser.
function Shield.freeze(guard: Guard, block: Types.Block)
	guard.reserve = block.shield
	guard.emptyAt = nil
	guard.struckAt = guard.at
	guard.crossed = false
	guard.frozenUntil = guard.at + block.hitlag + block.stun
end

-- Cette méthode permet de casser la garde vue par le serveur lorsqu'un coup la vide ou qu'elle s'est usée : le déroulé est fixé d'avance,
-- depuis `from` (ticks), pause `hitlag`, vol `flight`, puis sonné `dizzy` ticks. `trusted` : il y croit, donc intangible jusque-là.
function Shield.shatter(
	guard: Guard,
	from: number,
	hitlag: number,
	flight: number,
	dizzy: number,
	trusted: boolean,
	stats: Stats
)
	local actions = DownConfig.ACTIONS
	guard.up = false
	guard.emptyAt = nil
	guard.reserve = stats.breakReserve
	guard.rest = 0
	guard.frozenUntil = -math.huge
	guard.landAt = from + hitlag + flight
	guard.dizzyFrom = guard.landAt + actions.BreakCrash.ticks + actions.BreakStand.ticks
	guard.brokenUntil = guard.dizzyFrom + dizzy
	guard.mashes = 0
	guard.trusted = trusted
end

-- Cette méthode permet de mettre fin à une casse vue par le serveur lorsqu'un coup ou une saisie l'interrompt.
function Shield.mend(guard: Guard, stats: Stats)
	if guard.brokenUntil > guard.at then
		guard.brokenUntil = guard.at
		guard.dizzyFrom = math.min(guard.dizzyFrom, guard.at)
		guard.reserve = stats.breakReserve
		guard.rest = 0
	end
end

-- Cette méthode permet d'écourter une casse lorsque son client annonce un appui : une fois sonné seulement, à un rythme qu'une main peut
-- tenir. Retourne vrai s'il compte.
function Shield.mash(guard: Guard, now: number, tolerance: number, stats: Stats): boolean
	if now >= guard.brokenUntil or now < guard.dizzyFrom - tolerance then
		return false
	elseif
		guard.mashes >= math.max(now - guard.dizzyFrom, 0) / ShieldConfig.MASH_MIN_TICKS + ShieldConfig.MASH_BURST
	then
		return false
	end
	guard.mashes += 1
	guard.brokenUntil -= stats.mashTicks
	return true
end

-- Cette méthode permet de savoir si le serveur tient un combattant pour intangible lorsqu'un coup le vise pendant sa casse : jusqu'à ce
-- qu'il soit relevé.
function Shield.isShattering(guard: Guard, now: number): boolean
	return guard.trusted and now < guard.dizzyFrom and now < guard.brokenUntil
end

-- Cette méthode permet de donner ce que montre une casse à l'heure `now` (ticks) lorsque le serveur l'annonce aux autres clients : la
-- sorte au sol (DownConfig.Kinds), nil une fois relevé.
function Shield.breakKind(guard: Guard, now: number): string?
	local kinds, crash = DownConfig.Kinds, DownConfig.ACTIONS.BreakCrash.ticks
	if now >= guard.dizzyFrom or now >= guard.brokenUntil then
		return nil
	elseif now < guard.landAt then
		return kinds.BreakFly
	end
	return if now < guard.landAt + crash then kinds.BreakCrash else kinds.BreakStand
end

-- Cette méthode permet de donner la réserve à annoncer lorsqu'un autre client doit la suivre : le prochain point déjà entamé compte pour
-- sa part, il tombera donc chez lui au bon moment.
function Shield.announcedReserve(reserve: number, held: number, stats: Stats): number
	return reserve - (held % stats.drainTicks) / stats.drainTicks
end

-- Cette méthode permet de lire l'annonce d'un bouclier écrite sur un modèle (« numéro:genre:valeur:suite ») lorsqu'un client dessine ou
-- vise un autre combattant : genre (levé ou casse), valeur, numéro et suite (ShieldConfig.ATTRIBUTE), ou nil si elle est vide
-- ou mal formée.
function Shield.parseAnnouncement(value: unknown): (string?, number?, string?, number)
	if typeof(value) ~= "string" then
		return nil, nil, nil, 0
	end
	local stamp, kind, number, more = string.match(value, "^(%d+):(%a+):(%-?[%d%.]+):?(%d*)$")
	local parsed = tonumber(number)
	if not stamp or not parsed then
		return nil, nil, nil, 0
	end
	return kind, parsed, stamp, tonumber(more) or 0
end

-- Cette méthode permet de donner ce que montre un bouclier annoncé `elapsed` ticks plus tôt lorsqu'un autre client le dessine ou le
-- vise. Levé : sa réserve, et les ticks de figement restants. Cassé : les ticks restants, et ceux avant qu'il soit sonné. Nil
-- une fois la casse finie.
function Shield.shown(
	kind: string?,
	value: number,
	more: number,
	elapsed: number,
	stats: Stats
): (string?, number, number)
	if kind == ShieldConfig.KIND_UP then
		local worn = math.max(elapsed - more, 0) / stats.drainTicks
		return kind, math.max(math.ceil(value - worn - 1e-6), 0), math.max(more - elapsed, 0)
	elseif kind == ShieldConfig.KIND_BREAK and elapsed < value then
		return kind, value - elapsed, math.max(more - elapsed, 0)
	end
	return nil, 0, 0
end

-- Dernière annonce lue sur un combattant : valeur brute de l'attribut, ce qu'elle dit, et quand elle a été reçue (secondes)
export type Seen = { raw: unknown, kind: string?, value: number, more: number, at: number }

-- Cette méthode permet de suivre le bouclier annoncé d'un combattant lorsqu'un client le dessine ou le vise (`now`, secondes) : `seen`,
-- ce qu'il en avait lu, se relit quand l'annonce change. Retourne ce qu'il faut retenir, puis Shield.shown.
function Shield.follow(seen: Seen?, raw: unknown, now: number, stats: Stats): (Seen, string?, number, number)
	local entry = seen
	if not entry or entry.raw ~= raw then
		local kind, value, _, more = Shield.parseAnnouncement(raw)
		entry = { raw = raw, kind = kind, value = value or 0, more = more, at = now }
	end
	local read = entry :: Seen
	local elapsed = (now - read.at) * MovementConfig.TICK_RATE
	return read, Shield.shown(read.kind, read.value, read.more, elapsed, stats)
end

return Shield
