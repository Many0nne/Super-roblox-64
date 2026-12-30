-- Mesure le taux de croisements bien jugés par le serveur selon la latence (issue #135) : deux clients simulés (Shared.Combat.Fighter)
-- et le vrai Server.CombatService, reliés par un réseau simulé (retard, irrégularité, corps vu en retard et par paliers). La vérité est
-- où sont vraiment les corps quand un premier écran voit un contact ; une rencontre que la tolérance du serveur (3 ticks, 0,5 stud)
-- suffit à faire basculer est indécise, elle ne compte pas comme un tort. Usage, depuis la racine du dépôt (30 s environ) :
--   lune run tools/measure-clash-network.luau [rencontres par ligne, 60 par défaut]
-- Les valeurs imprimées sont celles à reporter dans docs/combat.md et dans la PR.
local process = require("@lune/process")

local Loader = require("../tests/lib/Loader")

local TRIALS = tonumber(process.args[1]) or 60
local TICK = 1 / 60
-- Corps vu par le serveur : retard propre au moteur, et ticks entre deux places reçues (relevés en Studio à deux joueurs)
local BODY_LAG, BODY_STEP = 8, 3
-- Irrégularité du réseau : retard ajouté à chaque message, en ticks au plus
local JITTER = 1.5
local LENGTH = 75
local NONE = { moveX = 0, run = false, jump = false, down = false, up = false, attack = false, shield = false }

local loader = Loader.new()
local server = loader:require("tests/lib/CombatServer")(Loader)()
local Characters = loader:require("src/shared/Characters")
local Clash = loader:require("src/shared/Combat/Clash")
local Fighter = loader:require("src/shared/Combat/Fighter")
local Moves = loader:require("src/shared/Combat/Moves")
local NOVICE, STAGE = Characters.Novice, loader:require("src/shared/Stages").Main
local RUN_TICKS = 15

-- Rencontres : coup de chacun, écart des pieds à l'appui, et écart entre les deux appuis tiré entre deux bornes (ticks, B après A)
local MEETINGS = {
	{
		label = "Direct contre Direct",
		a = "GroundNeutral",
		b = "GroundNeutral",
		gap = { 4.5, 6.5 },
		late = { -10, 10 },
	},
	{ label = "Ruée contre Direct", a = "DashAttack", b = "GroundNeutral", gap = { 10, 13 }, late = { 0, 18 } },
	{ label = "Ruée contre Ruée", a = "DashAttack", b = "DashAttack", gap = { 12, 17 }, late = { -9, 9 } },
	{
		-- Pas contre le Coup d'élan : la zone au ras du sol passe sous le coup de pied haut (issue #144)
		label = "Grand balayage contre Balayage",
		a = "SmashDown",
		b = "TiltDown",
		gap = { 5, 11 },
		late = { -9, 6 },
	},
	{
		label = "Frappe lourde contre Coup d'élan",
		a = "SmashForward",
		b = "TiltForward",
		gap = { 6, 13 },
		late = { -6, 22 },
	},
}

-- Touches de chaque coup, au tick de l'appui, en plus de l'attaque ; attaque relâchée aussitôt : un smash part sans charge
local KEYS: { [string]: { [string]: any } } = {
	SmashDown = { tapDown = true, down = true, attack = false },
	SmashForward = { tapX = 1, attack = false },
	TiltForward = { moveX = 1 },
	TiltDown = { down = true },
}

local random = 20261230
-- Cette méthode permet de tirer un nombre entre deux bornes lorsqu'on varie une rencontre : même suite à chaque lancement.
local function draw(from: number, to: number): number
	random = (random * 48271) % 2147483647
	return from + (to - from) * random / 2147483647
end

-- Cette méthode permet de donner les entrées d'un combattant lorsqu'il court (`press` - RUN_TICKS à `press`) puis appuie.
local function inputAt(slot: string, side: number, tick: number, press: number)
	local input = table.clone(NONE) :: any
	if slot == "DashAttack" and tick >= press - RUN_TICKS and tick <= press then
		input.moveX, input.run = side, true
	end
	if tick == press then
		input.attack, input.attackPressed = true, true
		for key, value in KEYS[slot] or {} do
			input[key] = if key == "moveX" or key == "tapX" then value * side else value
		end
	end
	return input
end

-- Cette méthode permet de placer un combattant pour qu'il soit en `x` à son appui.
local function placed(slot: string, side: number, x: number)
	local state = Fighter.newState(0, 0, side, NOVICE, STAGE)
	local from = 0
	if slot == "DashAttack" then
		-- Posé d'abord, comme dans la rencontre
		for tick = 1, 2 * RUN_TICKS do
			state = Fighter.step(state, inputAt(slot, side, tick, 2 * RUN_TICKS), NOVICE, STAGE)
		end
		from = state.body.x
	end
	return Fighter.newState(x - from, 0, side, NOVICE, STAGE)
end

-- Cette méthode permet de dire de combien de ticks un client voit l'autre en retard : relayé par le serveur, donc deux fois `delay`.
local function seenBehind(delay: number): number
	return math.ceil(2 * delay + BODY_LAG / 2)
end

-- Cette méthode permet de décrire l'attaque d'une simulation comme le serveur la décrit.
local function swingOf(state): any
	local move = Fighter.currentMove(state, NOVICE)
	return if move
		then {
			move = move,
			tick = state.moveTick - state.charge,
			charge = state.charge,
			facing = state.body.facing,
			x = state.body.x,
			y = state.body.y,
			struck = {},
		}
		else nil
end

-- Cette méthode permet de dire ce qui se passe vraiment dans une rencontre, sans serveur : vrai si les deux attaques se croisent, là où
-- sont les corps, avant que l'un des deux écrans ait vu un contact ; puis la même chose à la tolérance du serveur près. Chacun voit
-- l'autre en retard de `behind` ticks.
local function truth(meeting, first, second, pressA: number, pressB: number, behind: number): (boolean, boolean)
	local trailA, trailB = { [0] = first }, { [0] = second }
	local near = false
	for tick = 1, LENGTH do
		local a = Fighter.step(trailA[tick - 1], inputAt(meeting.a, 1, tick, pressA), NOVICE, STAGE)
		local b = Fighter.step(trailB[tick - 1], inputAt(meeting.b, -1, tick, pressB), NOVICE, STAGE)
		trailA[tick], trailB[tick] = a, b
		local one, two = swingOf(a), swingOf(b)
		if one and two then
			near = near or Clash.meet(Clash.zones(one, "B", 0.5, 3), Clash.zones(two, "A", 0, 3)) ~= nil
			if Clash.meet(Clash.zones(one, "B"), Clash.zones(two, "A")) then
				return true, true
			end
		end
		for _, pair in { { a, trailB }, { b, trailA } } do
			local seen = (pair[2] :: any)[math.max(tick - behind, 0)]
			local target = { id = "x", x = seen.body.x, y = seen.body.y, hurtbox = Fighter.hurtbox(seen, NOVICE) }
			if #Fighter.detectHits(pair[1] :: any, NOVICE, { target }) > 0 then
				return false, near
			end
		end
	end
	return false, near
end

-- Cette méthode permet de jouer la même rencontre à travers le réseau et le serveur : vrai s'il l'a jugée croisée, et le nombre de
-- coups vus justes qu'il a refusés pour leur portée.
local function played(meeting, first, second, pressA: number, pressB: number, delay: number, a, b): boolean
	server.now += 5
	server.percents.A, server.percents.B = 0, 0
	server.service.reset("A", a)
	server.service.reset("B", b)
	local queue = {}
	local sides = {
		{
			fighter = a,
			state = first,
			slot = meeting.a,
			side = 1,
			press = pressA,
			trail = {},
			last = 0,
			seq = 0,
			inbox = {},
		},
		{
			fighter = b,
			state = second,
			slot = meeting.b,
			side = -1,
			press = pressB,
			trail = {},
			last = 0,
			seq = 0,
			inbox = {},
		},
	}
	local crossed = false
	for index, own in sides do
		local other = sides[3 - index]
		own.other = other
		own.fighter.facing = own.side
		own.fighter.x = own.state.body.x
		own.fighter.combatant.ping = function()
			return 2 * delay * TICK
		end
		own.fighter.combatant.launch = function(launch)
			table.insert(own.inbox, { at = own.now + delay + draw(0, JITTER), launch = launch })
		end
		own.fighter.combatant.rebound = function(_, rebound)
			crossed = true
			table.insert(own.inbox, { at = own.now + delay + draw(0, JITTER), rebound = rebound })
		end
	end
	-- Cette méthode permet d'envoyer un message au serveur : dans l'ordre, avec le retard du réseau.
	local function send(own, tick: number, ...)
		-- Jamais au même instant : le réseau garde l'ordre des messages d'un joueur
		own.last = math.max(own.last + 1e-6, tick + delay + draw(0, JITTER))
		table.insert(queue, { at = own.last, fighter = own.fighter, args = { ... } })
	end
	for tick = -20, LENGTH + 2 * delay do
		for _, own in sides do
			own.now = tick
			local state = own.state
			if tick >= 1 then
				state = Fighter.step(state, inputAt(own.slot, own.side, tick, own.press), NOVICE, STAGE)
			end
			for index = #own.inbox, 1, -1 do
				local message = own.inbox[index]
				if message.at <= tick then
					table.remove(own.inbox, index)
					state = if message.launch
						then Fighter.applyHit(state, message.launch)
						else Fighter.applyRebound(state, NOVICE, "x", message.rebound)
				end
			end
			if state.moveId and state.moveSeq ~= own.seq then
				own.seq = state.moveSeq
				send(own, tick, "start", state.moveId, state.body.facing, state.body.x)
				if NOVICE.moves[state.moveId].chargeable then
					send(own, tick, "charge", state.charge)
				end
			elseif own.state.moveId and not state.moveId and own.state.moveTick < 15 then
				send(own, tick, "end", 0, own.state.moveTick)
			end
			own.state = state
			own.trail[tick] = state
		end
		for _, own in sides do
			local seen = own.other.trail[math.max(tick - seenBehind(delay), -20)] or own.other.trail[tick]
			local target = { id = "x", x = seen.body.x, y = seen.body.y, hurtbox = Fighter.hurtbox(seen, NOVICE) }
			for _, strike in Fighter.detectHits(own.state, NOVICE, { target }) do
				own.state = Fighter.registerHit(own.state, "x", 5, strike.group)
				send(own, tick, "hit", own.other.fighter.model, strike.hitbox, 1)
			end
			local from = math.floor((tick - delay - BODY_LAG) / BODY_STEP) * BODY_STEP
			local body = own.trail[math.max(from, -20)]
			own.fighter.x = body.body.x
			own.fighter.y = body.body.y
		end
		table.sort(queue, function(one, two)
			return one.at < two.at
		end)
		while queue[1] and queue[1].at <= tick do
			local message = table.remove(queue, 1) :: any
			message.fighter.send(table.unpack(message.args))
		end
		server.run(1)
	end
	return crossed and (server.percents.A or 0) == 0 and (server.percents.B or 0) == 0
end

local a, b = server.join("A", "Novice", 0), server.join("B", "Novice", 0)
print("Croisements bien jugés par le serveur, " .. TRIALS .. " rencontres par ligne")
print(
	"rencontre, aller-retour           croisées : jugées croisées    nettement pas croisées : jugées croisées à tort"
)
for _, meeting in MEETINGS do
	for _, trip in { 0, 100, 200 } do
		local real, right, apart, wrong = 0, 0, 0, 0
		for _ = 1, TRIALS do
			local gap, late =
				draw(meeting.gap[1], meeting.gap[2]), math.floor(draw(meeting.late[1], meeting.late[2]) + 0.5)
			local pressA = 24
			local pressB = pressA + late
			local first, second = placed(meeting.a, 1, -gap / 2), placed(meeting.b, -1, gap / 2)
			local delay = trip / 2000 / TICK
			local crosses, near = truth(meeting, first, second, pressA, pressB, seenBehind(delay))
			for shift = -3, 3 do
				near = near or (truth(meeting, first, second, pressA, pressB + shift, seenBehind(delay)))
			end
			local judged = played(meeting, first, second, pressA, pressB, delay, a, b)
			if crosses then
				real += 1
				right += if judged then 1 else 0
			elseif not near then
				apart += 1
				wrong += if judged then 1 else 0
			end
		end
		local name = string.format("%s, %d ms", meeting.label, trip)
		print(
			string.format(
				"%s%s %3d sur %3d (%3.0f %%)              %3d sur %3d",
				name,
				string.rep(" ", 42 - utf8.len(name)),
				right,
				real,
				100 * right / math.max(real, 1),
				wrong,
				apart
			)
		)
	end
end
