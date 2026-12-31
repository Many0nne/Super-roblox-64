-- Deux attaques qui se croisent (issue #97), en fonctions pures : quelles attaques peuvent se croiser, si leurs zones se
-- touchent et où, laquelle est annulée, et le recul de son auteur. Jugé par le serveur seul (Server.CombatService), avant
-- que les coups touchent les corps. Règles relevées dans la référence, valeurs dans CombatConfig.CLASH. Aucun accès à
-- workspace. Voir docs/combat.md, « Attaques qui se croisent ».
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local Hitboxes = require(ReplicatedStorage.Shared.Combat.Hitboxes)
local Moves = require(ReplicatedStorage.Shared.Combat.Moves)
local Staleness = require(ReplicatedStorage.Shared.Combat.Staleness)
local StageTypes = require(ReplicatedStorage.Shared.Stages.Types)
local Types = require(ReplicatedStorage.Shared.Combat.Types)

local Clash = {}

-- Attaque en cours, vue par le serveur. `tick` : son tick sans la charge (1 : le premier, fractionnaire pour un joueur) ;
-- `x`, `y` : pieds de son auteur ; `struck` : adversaires déjà touchés ou croisés, par groupe de zones ; `factor` : son usure
-- (nil : frais).
export type Swing = {
	move: Types.Move,
	tick: number,
	charge: number,
	facing: number,
	x: number,
	y: number,
	struck: { [any]: { [number]: boolean } },
	factor: number?,
}

-- Zone d'attaque placée, et les dégâts qu'elle inflige (charge et usure comprises)
export type Zone = { shape: Hitboxes.Shape, damage: number }

-- Point où deux attaques se croisent, et les dégâts de chacune à cet endroit
export type Meeting = { x: number, y: number, first: number, second: number }

-- Cette méthode permet de savoir si une attaque peut en croiser une autre lorsque son auteur est au sol : un coup qui
-- frappe, ni aérien, ni une projection, ni un spécial qui décolle en frappant.
function Clash.isGrounded(move: Types.Move): boolean
	if move.air or Moves.THROWS[move.id] or not Moves.strikes(move) then
		return false
	end
	for _, segment in move.motion or {} :: { Types.Motion } do
		if (segment.vy or 0) > 0 then
			return false
		end
	end
	return true
end

-- Cette méthode permet de lister les zones actives d'une attaque lorsqu'on cherche ce qu'elle croise : pas celles d'un
-- groupe qui a déjà touché ou croisé `opponent`. `margin` les agrandit, `tolerance` (ticks) allonge leurs fenêtres, et compte aussi les
-- places qu'une zone qui suit son membre avait ou aura à ces ticks-là, la plus proche dans le temps d'abord.
function Clash.zones(swing: Swing, opponent: any, margin: number?, tolerance: number?): { Zone }
	local zones = {}
	local extra = tolerance or 0
	local move = swing.move
	local struck = swing.struck[opponent]
	for _, hitbox in move.hitboxes do
		local from, to = Moves.window(move, hitbox)
		local active = swing.tick >= from - extra and swing.tick < to + 1 + extra
		if active and not (struck and struck[Moves.groupOf(hitbox)]) then
			local full = Moves.chargedHit(Moves.hitOf(move, hitbox), swing.charge).damage
			local damage = Staleness.damage(full, swing.factor or 1)
			local now, moves = math.floor(swing.tick), hitbox.path ~= nil
			for gap = 0, if moves then extra else 0 do
				local ticks: { number } = if gap == 0 then { now } else { now - gap, now + gap }
				for _, tick in ticks do
					if not moves or (tick >= from and tick <= to) then
						local shape = Hitboxes.place(hitbox, swing.x, swing.y, swing.facing, margin, tick)
						table.insert(zones, { shape = shape, damage = damage })
					end
				end
			end
		end
	end
	return zones
end

-- Cette méthode permet de trouver où deux attaques se croisent lorsque leurs zones sont placées : la première paire qui se
-- touche, dans l'ordre de priorité des zones ; nil si aucune.
function Clash.meet(first: { Zone }, second: { Zone }): Meeting?
	for _, a in first do
		for _, b in second do
			if Hitboxes.crosses(a.shape, b.shape) then
				local x, y = Hitboxes.between(Hitboxes.bounds(a.shape), Hitboxes.bounds(b.shape))
				return { x = x, y = y, first = a.damage, second = b.damage }
			end
		end
	end
	return nil
end

-- Cette méthode permet de trouver où deux attaques se croisent lorsque leurs auteurs, au sol, sont placés : l'une frappe vraiment,
-- l'autre à CLASH.windowTolerance près. Rien n'est donc jugé tant qu'aucune des deux ne frappe ; nil si elles ne se croisent pas.
function Clash.between(first: Swing, firstId: any, second: Swing, secondId: any): Meeting?
	if not Clash.isGrounded(first.move) or not Clash.isGrounded(second.move) then
		return nil
	end
	local margin, tolerance = CombatConfig.CLASH.rangeTolerance, CombatConfig.CLASH.windowTolerance
	return Clash.meet(Clash.zones(first, secondId, margin), Clash.zones(second, firstId, 0, tolerance))
		or Clash.meet(Clash.zones(first, secondId, margin, tolerance), Clash.zones(second, firstId))
end

-- Cette méthode permet de placer un attaquant au contact de sa cible (`rects`) lorsque son coup porté est plausible : la zone
-- annoncée y touchait, quel que soit le retard avec lequel le serveur voit son corps. `seen` : autres boîtes qu'il a pu voir d'elle ; s'il
-- en touchait une, il était bien là. Rend l'attaque, avancée ou reculée d'autant.
function Clash.touching(swing: Swing, hitboxIndex: number, rects: { Types.HurtRect }, seen: { Types.HurtRect }?): Swing
	local hitbox = swing.move.hitboxes[hitboxIndex]
	local shape = Hitboxes.place(hitbox, swing.x, swing.y, swing.facing, 0, swing.tick)
	-- Un rien de marge : posée bord à bord par un appel précédent, elle y touche encore
	local edged = Hitboxes.place(hitbox, swing.x, swing.y, swing.facing, 1e-6, swing.tick)
	if Hitboxes.struck(edged, rects) or Hitboxes.struck(edged, seen or {}) then
		return swing
	end
	local bounds = Hitboxes.bounds(shape)
	local shift = math.huge
	for _, rect in rects do
		local gap = if bounds.right < rect.left
			then rect.left - bounds.right
			elseif bounds.left > rect.right then rect.right - bounds.left
			else 0
		if math.abs(gap) < math.abs(shift) then
			shift = gap
		end
	end
	local moved = table.clone(swing)
	moved.x += shift
	return moved
end

-- Cette méthode permet de donner le tick où en était une attaque quand elle a encaissé un coup, lorsque son départ arrive `delay` ticks
-- après lui (issue #135). `ping`, `otherPing` : allers-retours (ticks) de son auteur et de celui qui l'a frappé ; le retard propre au
-- plus lent des deux ne compte pas, CLASH.lateCredit ticks au plus.
function Clash.lateTick(delay: number, ping: number, otherPing: number): number
	return 1 - delay + math.clamp((ping - otherPing) / 2, 0, CombatConfig.CLASH.lateCredit)
end

-- Cette méthode permet de trouver où une attaque croise un objet lancé (`rect` : sa boîte) lorsqu'il passe dans une de ses
-- zones ; `damage` : dégâts de l'objet, rendus en second.
function Clash.meetObject(zones: { Zone }, rect: StageTypes.Rect, damage: number): Meeting?
	for _, zone in zones do
		if Hitboxes.overlaps(zone.shape, rect :: any) then
			local x, y = Hitboxes.between(Hitboxes.bounds(zone.shape), rect)
			return { x = x, y = y, first = zone.damage, second = damage }
		end
	end
	return nil
end

-- Cette méthode permet de savoir si une attaque est annulée par celle qu'elle croise lorsque les dégâts des deux sont
-- connus : elle n'est épargnée qu'avec au moins CLASH.threshold points de plus. Chacune se juge séparément.
function Clash.isCancelled(damage: number, other: number): boolean
	return damage - CombatConfig.CLASH.threshold < other
end

-- Cette méthode permet de calculer le recul de l'auteur d'une attaque annulée lorsque ses propres dégâts sont connus :
-- pause, durée, et vitesse de départ dans le sens `direction` (1 vers +X, -1 vers -X).
function Clash.rebound(damage: number, direction: number): Types.Rebound
	local clash = CombatConfig.CLASH
	local duration = clash.reboundBase + clash.reboundPerDamage * damage
	return {
		hitlag = math.floor(clash.hitlagBase + clash.hitlagPerDamage * damage + 1e-6),
		ticks = math.ceil(duration - 1e-6),
		vx = direction * clash.reboundSpeedPerTick * duration,
	}
end

-- Cette méthode permet de donner le sens du recul lorsqu'une attaque est annulée : à l'opposé de ce qu'elle a croisé (en
-- `otherX`) ; pile à la même place, dans le dos de son auteur.
function Clash.away(x: number, otherX: number, facing: number): number
	if x == otherX then
		return -facing
	end
	return if x > otherX then 1 else -1
end

-- Cette méthode permet de marquer un adversaire comme touché par toutes les zones d'un coup lorsque ce coup est annulé
-- contre lui : il ne le touchera plus. Retourne une nouvelle table.
function Clash.mark(
	struck: { [any]: { [number]: boolean } },
	move: Types.Move,
	opponent: any
): { [any]: { [number]: boolean } }
	local marked = table.clone(struck)
	local groups = table.clone(marked[opponent] or {})
	for _, hitbox in move.hitboxes do
		groups[Moves.groupOf(hitbox)] = true
	end
	marked[opponent] = groups
	return marked
end

return Clash
