-- Mesure les attaques spéciales d'un personnage (issue #29, révision du kit) en rejouant la simulation de combat
-- (Shared.Combat) sur le stage du jeu : hauteur, flottement et distance de retour du spécial haut (préréglages des
-- groupes « coilHeight » et « coilFloat »), sa frappe au départ, portée, vitesse et durée de vol de l'objet du spécial
-- neutre (groupe « rocketSpeed »), minuterie de l'objet du spécial bas, et rayon et éjection de leurs explosions.
-- Usage, depuis la racine du dépôt :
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
local Explosion = loader:require("src/shared/Combat/Explosion")
local Hitboxes = loader:require("src/shared/Combat/Hitboxes")
local Special = loader:require("src/shared/Combat/Special")
local StageGeometry = loader:require("src/shared/StageGeometry")
local Stages = loader:require("src/shared/Stages")

local id = process.args[1] or "Novice"
local character = Characters[id]
if not character then
	print("Personnage inconnu : " .. id)
	process.exit(1)
end

local STAGE = Stages.Main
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
local up = MOVES[Slots.SpecialUp]

-- Cette méthode permet de rejouer le spécial haut depuis `start` (état), direction `moveX` tenue tout du long ;
-- retourne la hauteur gagnée au sommet, le tick du sommet, le déplacement horizontal à la fin du saut imposé, le
-- tick où commence la chute impuissante, la vitesse de chute la plus forte et la durée de la redescente du sommet
-- jusqu'à la hauteur de départ (ticks, nil si elle n'est pas atteinte).
local function upRun(start, moveX: number, tuning)
	-- Un premier tick sans rien : à l'apparition, la touche spéciale compte pour déjà tenue. La hauteur et le
	-- déplacement se comptent depuis le tick de l'appui
	local state = Fighter.step(start, input({ moveX = moveX }), character, STAGE, tuning)
	local startY, startX = state.body.y, state.body.x
	state = Fighter.step(state, input({ up = true, special = true, moveX = moveX }), character, STAGE, tuning)
	local apex, apexTick = state.body.y, 1
	local motionEnd = up.motion[#up.motion].to
	local drift = 0
	local helplessAt, backAt = nil, nil
	local fastest = 0
	local airborne = not state.body.grounded
	for tick = 2, 900 do
		state = Fighter.step(state, input({ moveX = moveX }), character, STAGE, tuning)
		if state.body.y > apex then
			apex, apexTick = state.body.y, tick
		end
		if tick == motionEnd then
			drift = state.body.x - startX
		end
		if not helplessAt and state.name == States.Helpless then
			helplessAt = tick
		end
		fastest = math.min(fastest, state.body.vy)
		if not backAt and helplessAt and tick > apexTick and state.body.y <= startY then
			backAt = tick
		end
		-- Fin de la mesure au retour au sol, ou une fois revenu à la hauteur de départ
		if (state.body.grounded and airborne) or backAt then
			break
		end
		airborne = airborne or not state.body.grounded
	end
	return apex - startY, apexTick, drift, helplessAt, fastest, if backAt then backAt - apexTick else nil
end

-- Cette méthode permet de lister les préréglages d'un groupe du coil, l'autre groupe à son réglage en place.
local function coilConfigs(): { { name: string, tuning: any } }
	local list = {}
	for _, groupId in { "coilHeight", "coilFloat" } do
		local group = CombatPresets.group(groupId)
		if group then
			for _, preset in group.presets do
				if preset.id ~= group.default or groupId == "coilHeight" then
					table.insert(list, {
						name = string.format("%s %s", groupId, preset.id),
						tuning = CombatPresets.tuning({ [groupId] = preset.id }),
					})
				end
			end
		end
	end
	if #list == 0 then
		table.insert(list, { name = "Réglage en place", tuning = CombatPresets.tuning({}) })
	end
	return list
end

-- Cette méthode permet de créer un combattant au repos en l'air, loin du stage, lorsqu'une mesure part de là.
local function inAir(tuning)
	local air = Fighter.newState(0, 60, 1, character, STAGE, tuning)
	air.body.grounded = false
	air.body.platform = nil
	return air
end

print(string.format("Spéciaux de %s", id))
print("")
local airJump = character.movement.airJumpSpeed ^ 2 / (2 * character.movement.gravity) - character.movement.airJumpSpeed * DT / 2
print(string.format("Spécial haut (%s) : saut en l'air pour comparer, +%.1f studs :", up.label, airJump))
print("")
print(
	"| Préréglage | Hauteur en l'air | Depuis le sol | Sommet | Direction tenue : déplacement à la fin du saut imposé | Chute impuissante à partir de | Chute la plus rapide | Redescente du sommet à la hauteur de départ |"
)
print("|---|---|---|---|---|---|---|---|")
for _, config in coilConfigs() do
	local airHeight, airApex, _, helplessAt, fastest, back = upRun(inAir(config.tuning), 0, config.tuning)
	local groundHeight = upRun(Fighter.newState(0, 0, 1, character, STAGE, config.tuning), 0, config.tuning)
	local _, _, drift = upRun(inAir(config.tuning), 1, config.tuning)
	print(
		string.format(
			"| %s | +%.2f studs | +%.2f studs | %.2f s | %.2f studs | %.2f s | %.1f studs/s | %s |",
			config.name,
			airHeight,
			groundHeight,
			airApex * DT,
			drift,
			(helplessAt or 0) * DT,
			-fastest,
			if back then string.format("%.2f s", back * DT) else "?"
		)
	)
end

-- Retour vers le stage : comme tools/measure-ledge.luau, parti au repos en l'air à `d` studs du bord droit, direction
-- du stage tenue ; saut en l'air au tick `jumpAt` (nil : sans, saut en l'air déjà pris), spécial haut au tick `upAt`
-- (nil : sans). Revient s'il se pose sur le stage ou s'accroche.
local MAX_TICKS = 900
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
	table.insert(header, string.format("%+d : coil seul", height))
	table.insert(header, string.format("%+d : saut + coil", height))
end
print("| " .. table.concat(header, " | ") .. " |")
print("|" .. string.rep("---|", #header))
for _, config in coilConfigs() do
	local cells = { config.name }
	for _, height in HEIGHTS do
		table.insert(cells, distanceCell(maxDistance(height, "jump", config.tuning)))
		table.insert(cells, distanceCell(maxDistance(height, "up", config.tuning)))
		table.insert(cells, distanceCell(maxDistance(height, "both", config.tuning)))
	end
	print("| " .. table.concat(cells, " | ") .. " |")
end

-- Frappe au départ : l'attaquant lance le spécial haut depuis le sol, la cible debout devant lui
local baseTuning = CombatPresets.tuning({})
print("")
print("Frappe du spécial haut au départ, depuis le sol, cible debout à 1,2 stud devant :")
print("")
print("| Cible à | Frappes | Tick | Dégâts | Éloignement de la cible |")
print("|---|---|---|---|---|")
for _, percent in PERCENTS do
	local attacker = Fighter.newState(0, 0, 1, character, STAGE, baseTuning)
	local hits, at, damage, record = 0, 0, 0, nil
	for tick = 1, Moves.duration(up) + 2 do
		local held = if tick == 2 then input({ up = true, special = true }) else NEUTRAL
		attacker = Fighter.step(attacker, held, character, STAGE, baseTuning)
		local strikes =
			Fighter.detectHits(attacker, character, { { id = "cible", x = 1.2, y = 0, hurtbox = Hitboxes.hurtbox(character.hurtboxes) } })
		for _, strike in strikes do
			hits += 1
			at = tick - 1
			damage += strike.hit.damage
			attacker = Fighter.registerHit(attacker, strike.id, 0, strike.group)
			record = ejection(strike.hit, percent, baseTuning)
		end
	end
	print(
		string.format(
			"| %d %% | %d | %d (%.2f s) | %g | %s |",
			percent,
			hits,
			at,
			at * DT,
			damage,
			if record then ejectionCell(record) else "sans objet"
		)
	)
end

-- Objets lancés et explosions -----------------------------------------------------------------------------------

-- Cette méthode permet de mesurer quand l'objet d'un coup part, compté depuis l'appui (lanceur debout sur le sol).
local function launchDelay(slot: string, held): number?
	local thrower = Fighter.newState(0, 0, 1, character, STAGE)
	for tick = 1, Moves.duration(MOVES[slot]) + 1 do
		local before = thrower
		thrower = Fighter.step(thrower, if tick == 2 then held else NEUTRAL, character, STAGE)
		if Fighter.projectileLaunch(before, thrower, character) then
			return tick - 1
		end
	end
	return nil
end

-- Cette méthode permet d'écrire l'éjection d'une explosion sur une cible inerte à 0, 50 et 100 %.
local function explosionCells(hit): string
	local cells = {}
	for _, percent in PERCENTS do
		local record = ejection(hit, percent, baseTuning)
		table.insert(cells, string.format("%s (%.0f studs/s)", ejectionCell(record), record.speed))
	end
	return table.concat(cells, " | ")
end

local neutral = MOVES[Slots.SpecialNeutral]
local rocket = neutral and neutral.projectile
if rocket then
	print("")
	print(
		string.format("Spécial neutre (%s) : tiré debout sur le sol, vers +X, rien sur son chemin :", neutral.label)
	)
	print("")
	print(
		"| Préréglage | Vitesse | Portée (pieds du tireur -> explosion) | Durée de vol | Hauteur du vol | Part après | Durée du coup |"
	)
	print("|---|---|---|---|---|---|---|")
	local delay = launchDelay(Slots.SpecialNeutral, input({ special = true }))
	for _, config in configs("rocketSpeed") do
		local def = Special.projectileDef(Slots.SpecialNeutral, rocket, config.tuning.special)
		local p = Projectile.spawn(def, 0, 0, 1)
		while not p.ended do
			p = Projectile.step(p, STAGE)
		end
		print(
			string.format(
				"| %s | %.1f studs/s | %.1f studs (%s) | %.2f s | %.1f studs | %.2f s | %.2f s |",
				config.name,
				def.vx,
				p.x,
				p.ended,
				p.age * DT,
				def.y,
				(delay or 0) * DT,
				Moves.duration(neutral) * DT
			)
		)
	end
end

local down = MOVES[Slots.SpecialDown]
local bomb = down and down.projectile
if bomb then
	print("")
	print(string.format("Spécial bas (%s) :", down.label))
	print("")
	local delay = launchDelay(Slots.SpecialDown, input({ down = true, special = true }))
	local p = Projectile.spawn(bomb, 0, 0, 1)
	while not p.ended do
		p = Projectile.step(p, STAGE)
	end
	-- Au-dessus du sol nu, à côté des plateformes
	local dropped = Projectile.spawn(bomb, STAGE.platforms[1].rect.right - 2, 20, 1)
	while not dropped.resting do
		dropped = Projectile.step(dropped, STAGE)
	end
	print(
		"| Posée à | Part après | Durée du coup | Minuterie | Lâchée à 20 studs du sol : posée après | Une seule à la fois |"
	)
	print("|---|---|---|---|---|---|")
	print(
		string.format(
			"| %.1f stud devant les pieds | %.2f s | %.2f s | %.2f s (%d ticks, %s) | %.2f s | %s |",
			p.x,
			(delay or 0) * DT,
			Moves.duration(down) * DT,
			p.age * DT,
			p.age,
			p.ended,
			dropped.age * DT,
			if bomb.single then "oui" else "non"
		)
	)
end

print("")
print("Explosions (cible inerte au centre du sol, éjectée loin du centre ; éloignement ou sortie) :")
print("")
print("| Objet | Rayon | Touche son lanceur | Dégâts | Angle | 0 % | 50 % | 100 % |")
print("|---|---|---|---|---|---|---|---|")
for _, def in { rocket, bomb } do
	if def then
		local explosion = def.explosion
		print(
			string.format(
				"| %s | %.1f studs | %s | %g | %d° | %s |",
				def.label,
				explosion.radius,
				if explosion.hurtsOwner then "oui" else "non",
				explosion.hit.damage,
				explosion.hit.push.angle,
				explosionCells(explosion.hit)
			)
		)
	end
end

if bomb then
	-- Portée de la bombe sur son poseur resté sur place : distance maximale (pieds) à laquelle il est encore touché
	local reach = 0
	for step = 0, 200 do
		local x = step * 0.05
		local candidates = { { id = "poseur", rects = Hitboxes.hurtRects(x, 0, Hitboxes.hurtbox(character.hurtboxes)) } }
		local bx, by = bomb.x, bomb.halfHeight
		if #Explosion.targets(bomb.explosion, bx, by, candidates, "poseur") > 0 then
			reach = x - bx
		end
	end
	print("")
	print(
		string.format(
			"Bombe posée au sol : touche un combattant dont les pieds sont à %.2f studs au plus de son centre (de chaque côté)",
			reach
		)
	)
end
