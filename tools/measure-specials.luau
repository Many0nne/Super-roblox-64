-- Mesure les attaques spéciales d'un personnage (issue #29) en rejouant la simulation de combat (Shared.Combat) sur le
-- stage de test : hauteur, contrôle horizontal et distance de récupération du spécial haut (pour chaque préréglage du
-- groupe « upHeight »), coups multiples du spécial haut sur une cible, portée et durée de vie de l'objet du spécial
-- neutre, fenêtre du contre (pour chaque préréglage du groupe « counterWindow ») et force de sa riposte. Usage, depuis
-- la racine du dépôt :
--   lune run tools/measure-specials.luau [id]
-- Les valeurs imprimées sont celles à reporter dans docs/combat.md et dans la PR.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local loader = Loader.new()
local Characters = loader:require("src/shared/Characters")
local CombatPresets = loader:require("src/shared/CombatPresets")
local EjectionMeter = loader:require("src/shared/Combat/EjectionMeter")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Knockback = loader:require("src/shared/Combat/Knockback")
local MovementConfig = loader:require("src/shared/MovementConfig")
local Moves = loader:require("src/shared/Combat/Moves")
local Projectile = loader:require("src/shared/Combat/Projectile")
local Special = loader:require("src/shared/Combat/Special")
local StageGeometry = loader:require("src/shared/StageGeometry")
local Stages = loader:require("src/shared/Stages")

local id = process.args[1] or "Novice"
local character = Characters[id]
if not character then
	print("Personnage inconnu : " .. id)
	process.exit(1)
end

local STAGE = Stages.Test
local EDGE = STAGE.platforms[1].rect.right
local TOP = STAGE.platforms[1].rect.top
local DT = MovementConfig.TICK_DURATION
local States = Fighter.States
local Slots = Moves.Slots
local MOVES = character.moves
local STATS = character.movement
local PERCENTS = { 0, 50, 100 }

-- Cette méthode permet de composer les entrées d'un tick lorsqu'un scénario est rejoué : tout est relâché sauf ce
-- que `held` précise.
local function input(held: { [string]: any }?)
	local result = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false, special = false }
	for key, value in held or {} do
		result[key] = value
	end
	return result
end

local NEUTRAL = input()

-- Cette méthode permet de lister les préréglages d'un groupe (ou le réglage en place s'il n'y en a pas) avec les
-- réglages qu'ils donnent.
local function configs(groupId: string): { { name: string, tuning: any } }
	local list = {}
	local group = CombatPresets.group(groupId)
	if group then
		for _, preset in group.presets do
			table.insert(list, {
				name = string.format("%s (%s)", preset.id, preset.label),
				tuning = CombatPresets.tuning({ [groupId] = preset.id }),
			})
		end
	else
		table.insert(list, { name = "Réglage en place", tuning = CombatPresets.tuning({}) })
	end
	return list
end

-- Cette méthode permet de suivre l'éjection d'une cible inerte au centre du sol lorsqu'elle reçoit `hit` à
-- `percent` % (avant le coup), l'attaquant regardant vers +X ; retourne le relevé de la sonde.
local function ejection(hit, percent: number, tuning)
	local target = Fighter.step(Fighter.newState(0, 0, -1, character, STAGE), NEUTRAL, character, STAGE)
	local launch = Knockback.launch(hit, Knockback.percentAfter(percent, hit), STATS.weight, 1, 1, tuning)
	local meter = EjectionMeter.new()
	EjectionMeter.begin(meter, target.body.x, target.body.y, launch, "")
	target = Fighter.applyHit(target, launch)
	while true do
		target = Fighter.step(target, NEUTRAL, character, STAGE, tuning)
		local outside = StageGeometry.isOutsideBlastZone(STAGE, target.body.x, target.body.y)
		local record = EjectionMeter.push(meter, target, outside)
		if record then
			return record
		end
	end
end

-- Cette méthode permet d'écrire l'éloignement d'un relevé d'éjection dans une cellule de tableau.
local function ejectionCell(record): string
	if record.ko then
		return string.format("sorti (%.2f s)", record.ticks * DT)
	end
	return string.format("%.1f studs", record.distance)
end

-- Spécial haut ---------------------------------------------------------------------------------------------------

-- Cette méthode permet de rejouer le spécial haut depuis `start` (état), direction `moveX` tenue tout du long ;
-- retourne la hauteur gagnée au sommet, le tick du sommet, le déplacement horizontal jusqu'au sommet et le tick où
-- commence la chute impuissante.
local function upRun(start, moveX: number, tuning)
	-- Un premier tick sans rien : à l'apparition, la touche spéciale compte pour déjà tenue. La hauteur et le
	-- déplacement se comptent depuis le tick de l'appui
	local state = Fighter.step(start, input({ moveX = moveX }), character, STAGE, tuning)
	local startY, startX = state.body.y, state.body.x
	state = Fighter.step(state, input({ up = true, special = true, moveX = moveX }), character, STAGE, tuning)
	local apex, apexTick, apexX = state.body.y, 1, state.body.x
	local helplessAt = nil
	local airborne = not state.body.grounded
	for tick = 2, 240 do
		state = Fighter.step(state, input({ moveX = moveX }), character, STAGE, tuning)
		if state.body.y > apex then
			apex, apexTick, apexX = state.body.y, tick, state.body.x
		end
		if not helplessAt and state.name == States.Helpless then
			helplessAt = tick
		end
		-- Fin de la mesure au retour au sol (un départ du sol attend d'avoir décollé)
		if state.body.grounded and airborne then
			break
		end
		airborne = airborne or not state.body.grounded
	end
	return apex - startY, apexTick, apexX - startX, helplessAt
end

print(string.format("Spéciaux de %s", id))
print("")
print(string.format("Spécial haut (%s) : hauteur gagnée au sommet (saut en l'air : +11,44 studs) :", MOVES[Slots.SpecialUp].label))
print("")
print("| Préréglage | En l'air, au repos | Depuis le sol | Sommet | Direction tenue : déplacement au sommet | Chute impuissante à partir de |")
print("|---|---|---|---|---|---|")
for _, config in configs("upHeight") do
	local air = Fighter.newState(0, 60, 1, character, STAGE, config.tuning)
	air.body.grounded = false
	air.body.platform = nil
	local airHeight, airApex = upRun(air, 0, config.tuning)
	local ground = Fighter.newState(0, 0, 1, character, STAGE, config.tuning)
	local groundHeight = upRun(ground, 0, config.tuning)
	local _, _, drift = upRun(air, 1, config.tuning)
	local _, _, _, helplessAt = upRun(air, 0, config.tuning)
	print(
		string.format(
			"| %s | +%.2f studs | +%.2f studs | %.2f s | %.2f studs | %.2f s |",
			config.name,
			airHeight,
			groundHeight,
			airApex * DT,
			drift,
			(helplessAt or 0) * DT
		)
	)
end

-- Retour vers le stage : comme tools/measure-ledge.luau, parti au repos en l'air à `d` studs du bord droit, direction
-- du stage tenue ; saut en l'air au tick `jumpAt` (nil : sans, saut en l'air déjà pris), spécial haut au tick `upAt`
-- (nil : sans). Revient s'il se pose sur le stage ou s'accroche.
local MAX_TICKS = 600
local LOST_BELOW = TOP - 40
local JUMP_TICKS = {}
for tick = 0, 90, 6 do
	table.insert(JUMP_TICKS, tick)
end
local UP_DELAYS = { 0, 6, 12, 18, 24, 30, 40 }
local HEIGHTS = { 10, 0, -10 }

-- Cette méthode permet de rejouer un retour et de dire s'il réussit (pieds posés sur le stage, ou accroché).
local function returns(d: number, height: number, jumpAt: number?, upAt: number?, tuning): boolean
	local state = Fighter.newState(EDGE + d, TOP + height, -1, character, STAGE, tuning)
	if not jumpAt then
		state.body.airJumpsLeft = 0
	end
	for tick = 0, MAX_TICKS do
		local up = tick == upAt
		state = Fighter.step(
			state,
			input({ moveX = -1, jump = tick == jumpAt, up = up, special = up }),
			character,
			STAGE,
			tuning
		)
		if state.name == States.LedgeHang or (state.body.grounded and state.body.platform ~= nil) then
			return true
		end
		local spent = (jumpAt == nil or tick > jumpAt) and (upAt == nil or tick > upAt)
		if spent and state.body.y < LOST_BELOW then
			return false
		end
	end
	return false
end

-- Cette méthode permet de savoir si un retour réussit au meilleur moment pour le saut et le spécial haut (`mode` :
-- "jump" saut seul, "up" spécial haut seul, "both" saut puis spécial haut).
local function canReturn(d: number, height: number, mode: string, tuning): boolean
	if mode == "up" then
		for _, upAt in JUMP_TICKS do
			if returns(d, height, nil, upAt, tuning) then
				return true
			end
		end
		return false
	end
	for _, jumpAt in JUMP_TICKS do
		if mode == "jump" then
			if returns(d, height, jumpAt, nil, tuning) then
				return true
			end
		else
			for _, delay in UP_DELAYS do
				if returns(d, height, jumpAt, jumpAt + delay, tuning) then
					return true
				end
			end
		end
	end
	return false
end

-- Cette méthode permet de trouver au quart de stud près la distance maximale au bord depuis laquelle le retour
-- réussit, par dichotomie entre 0 et 80 studs ; nil s'il ne revient même pas depuis le bord.
local function maxDistance(height: number, mode: string, tuning): number?
	if not canReturn(0, height, mode, tuning) then
		return nil
	end
	local low, high = 0, 80
	while high - low > 0.25 do
		local middle = (low + high) / 2
		if canReturn(middle, height, mode, tuning) then
			low = middle
		else
			high = middle
		end
	end
	return low
end

-- Cette méthode permet d'écrire une distance de retour dans une cellule de tableau.
local function distanceCell(distance: number?): string
	return if distance then string.format("%.2f", distance) else "ne revient pas"
end

print("")
print("Distance maximale au bord (studs) depuis laquelle on revient, parti au repos, hauteur par rapport au sol :")
print("")
local header = { "Préréglage" }
for _, height in HEIGHTS do
	table.insert(header, string.format("%+d : saut seul", height))
	table.insert(header, string.format("%+d : Ressort seul", height))
	table.insert(header, string.format("%+d : saut + Ressort", height))
end
print("| " .. table.concat(header, " | ") .. " |")
print("|" .. string.rep("---|", #header))
for _, config in configs("upHeight") do
	local cells = { config.name }
	for _, height in HEIGHTS do
		table.insert(cells, distanceCell(maxDistance(height, "jump", config.tuning)))
		table.insert(cells, distanceCell(maxDistance(height, "up", config.tuning)))
		table.insert(cells, distanceCell(maxDistance(height, "both", config.tuning)))
	end
	print("| " .. table.concat(cells, " | ") .. " |")
end

-- Coups multiples : l'attaquant lance le spécial haut depuis le sol, la cible debout devant lui ; chaque coup est
-- appliqué à la cible comme le ferait le serveur (arrêt sur image des deux, éjection à la fin).
print("")
print("Coups multiples du spécial haut, depuis le sol, cible debout à 1,5 stud devant :")
print("")
print("| Cible à | Coups portés | Dégâts | Éloignement de la cible après le dernier coup |")
print("|---|---|---|---|")
local baseTuning = CombatPresets.tuning({})
for _, percent in PERCENTS do
	local attacker = Fighter.newState(0, 0, 1, character, STAGE, baseTuning)
	local target = Fighter.newState(1.5, 0, -1, character, STAGE, baseTuning)
	local current = percent
	local hits, damage = 0, 0
	local meter = EjectionMeter.new()
	local finished = nil
	for tick = 1, 90 do
		local held = if tick == 2 then input({ up = true, special = true }) else NEUTRAL
		attacker = Fighter.step(attacker, held, character, STAGE, baseTuning)
		target = Fighter.step(target, NEUTRAL, character, STAGE, baseTuning)
		local body = target.body
		local strikes = Fighter.detectHits(
			attacker,
			character,
			{ { id = "cible", x = body.x, y = body.y, hurtbox = character.hurtbox } }
		)
		for _, strike in strikes do
			current = Knockback.percentAfter(current, strike.hit)
			local side = if body.x >= attacker.body.x then 1 else -1
			local launch =
				Knockback.launch(strike.hit, current, STATS.weight, attacker.body.facing, side, baseTuning)
			attacker = Fighter.registerHit(attacker, strike.id, launch.hitlag, strike.group)
			target = Fighter.applyHit(target, launch, baseTuning)
			hits += 1
			damage += strike.hit.damage
			EjectionMeter.begin(meter, body.x, body.y, launch, "")
		end
		if meter.record then
			local outside = StageGeometry.isOutsideBlastZone(STAGE, target.body.x, target.body.y)
			finished = EjectionMeter.push(meter, target, outside) or finished
		end
	end
	local record = meter.record
	local distance = if finished then ejectionCell(finished) else "sans objet"
	if record then
		-- Relevé du dernier coup, prolongé jusqu'au repos
		while true do
			target = Fighter.step(target, NEUTRAL, character, STAGE, baseTuning)
			local outside = StageGeometry.isOutsideBlastZone(STAGE, target.body.x, target.body.y)
			local done = EjectionMeter.push(meter, target, outside)
			if done then
				distance = ejectionCell(done)
				break
			end
		end
	end
	print(string.format("| %d %% | %d sur 4 | %g | %s |", percent, hits, damage, distance))
end

-- Spécial neutre : objet lancé --------------------------------------------------------------------------------------
local neutral = MOVES[Slots.SpecialNeutral]
local def = neutral and neutral.projectile
if def then
	print("")
	print(string.format("Spécial neutre (%s) : objet lancé debout sur le sol, vers +X :", neutral.label))
	print("")
	local p = Projectile.spawn(def, 0, 0, 1)
	local apex = p.y
	while not p.ended do
		p = Projectile.step(p, STAGE)
		apex = math.max(apex, p.y)
	end
	local thrower = Fighter.newState(0, 0, 1, character, STAGE)
	local launchedAt = nil
	for tick = 1, Moves.duration(neutral) + 1 do
		local before = thrower
		thrower = Fighter.step(thrower, input({ special = tick == 2 }), character, STAGE)
		if not launchedAt and Fighter.projectileLaunch(before, thrower, character) then
			-- Compté depuis l'appui (tick 2)
			launchedAt = tick - 1
		end
	end
	print("| Portée (pieds du lanceur -> point de chute) | Sommet (centre, au-dessus du sol) | Durée de vie | Vitesse | Part après | Durée du coup |")
	print("|---|---|---|---|---|---|")
	print(
		string.format(
			"| %.1f studs | %.1f studs | %.2f s (%d ticks, %s) | %g studs/s vers l'avant, %g vers le haut | %.2f s | %.2f s |",
			p.x,
			apex,
			p.age * DT,
			p.age,
			p.ended,
			def.vx,
			def.vy,
			(launchedAt or 0) * DT,
			Moves.duration(neutral) * DT
		)
	)
	print("")
	print("| Objet sur une cible à | " .. table.concat({ "0 %", "50 %", "100 %" }, " | ") .. " |")
	print("|---|---|---|---|")
	local cells = {}
	for _, percent in PERCENTS do
		local record = ejection(def.hit, percent, baseTuning)
		table.insert(cells, string.format("%s, %.0f studs/s, étourdi %d ticks", ejectionCell(record), record.speed, record.hitstun))
	end
	print(string.format("| %g dégâts | %s |", def.hit.damage, table.concat(cells, " | ")))
end

-- Spécial bas : contre ----------------------------------------------------------------------------------------------
local down = MOVES[Slots.SpecialDown]
local counter = down and down.counter
if counter then
	print("")
	print(string.format("Spécial bas (%s) : fenêtre du contre et durée totale :", down.label))
	print("")
	print("| Préréglage | Fenêtre (ticks du coup) | Fenêtre | Durée du coup | Riposte : intangible, durée |")
	print("|---|---|---|---|---|")
	for _, config in configs("counterWindow") do
		local from, to = Special.counterWindow(down, config.tuning.special)
		-- Vérification par la simulation : premier et dernier tick où le combattant contre
		local state = Fighter.newState(0, 0, 1, character, STAGE, config.tuning)
		local first, last = nil, nil
		for tick = 1, Moves.duration(down) do
			state = Fighter.step(state, input({ down = true, special = tick == 2 }), character, STAGE, config.tuning)
			if Fighter.isCountering(state, character, config.tuning) then
				first = first or state.moveTick
				last = state.moveTick
			end
		end
		print(
			string.format(
				"| %s | %d à %d (simulé %s à %s) | %.2f s | %.2f s | %.2f s, %.2f s |",
				config.name,
				from,
				to,
				tostring(first),
				tostring(last),
				(to - from + 1) * DT,
				Moves.duration(down) * DT,
				(counter.startup + counter.active) * DT,
				Special.riposteDuration(counter) * DT
			)
		)
	end
	print("")
	print("Riposte selon le coup reçu (cible inerte au centre, éloignement ou sortie) :")
	print("")
	print("| Coup reçu | Dégâts reçus | Dégâts de la riposte | 0 % | 50 % | 100 % |")
	print("|---|---|---|---|---|---|")
	for _, slot in { Slots.GroundNeutral, Slots.TiltForward, Slots.SmashForward } do
		local move = MOVES[slot]
		local received = (move.hit :: any).damage
		local hit = Special.riposteHit(counter, received)
		local cells = {}
		for _, percent in PERCENTS do
			table.insert(cells, ejectionCell(ejection(hit, percent, baseTuning)))
		end
		print(
			string.format(
				"| %s | %g | %.1f | %s |",
				move.label,
				received,
				hit.damage,
				table.concat(cells, " | ")
			)
		)
	end
	local zone = counter.hitbox
	print("")
	print(
		string.format(
			"Zone de la riposte : centre à %.1f stud devant et %.1f au-dessus des pieds, %s (jugée par le serveur avec sa marge de portée)",
			zone.x,
			zone.y,
			if zone.shape == "box"
				then string.format("boîte de %.1f × %.1f studs", (zone.halfWidth or 0) * 2, (zone.halfHeight or 0) * 2)
				else string.format("cercle de %.1f studs de rayon", zone.radius or 0)
		)
	)
end
